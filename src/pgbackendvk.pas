{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgbackendvk;

{** The Vulkan backend for the retained draw-list seam.

  This is the second worked driver, the proof that the seam carries to an explicit
  API. It replays a recorded frame (pgdrawlist.TPgDrawData) through a Vulkan
  device the game already owns, in the same shape as the OpenGL backend: one
  pipeline, one vertex buffer, one index buffer, one atlas image, and a loop over
  the commands, drawing with vkCmdDrawIndexed and the command's vertexOffset.

  The game owns everything Vulkan global: the instance, device, queue, and the
  render pass the GUI draws into. It hands those to the backend once, in a
  TPgVkContext, and each frame tells the backend which command buffer to record
  into and how big the target is, with SetTarget, before it drives the GUI. The
  backend owns only what is private to drawing the GUI: its pipeline, descriptor
  set, sampler, atlas image, and geometry buffers.

  Where the seam pays off on Vulkan. The recorder gathered the whole frame first,
  so the backend uploads the atlas as one transfer (a staging copy with the two
  layout transitions) before any drawing, which satisfies Vulkan's rule that a
  copy may not run inside a render pass: the atlas transfer is a self-contained
  submit the backend owns, done before the game's render-pass command buffer
  draws. There is no per-glyph image and no descriptor churn: one atlas image is
  bound once and every glyph is a sub-rectangle of it, so the command loop is
  pure draw calls. Clip rectangles are top-left with y down, which is Vulkan's
  own scissor and clip convention, so unlike OpenGL nothing is flipped.

  This frame path waits for the queue to idle (the headless example submits once
  and reads back), so the backend may freely recreate a grown buffer or atlas
  between frames. A real engine with frames in flight would ring-buffer the
  geometry and defer frees; that is the one change from this reference to
  production, and it does not touch the seam.

  Assumptions. Blending is straight (non-premultiplied) alpha into a linear
  (UNORM) colour attachment; an _SRGB render-pass format would blend the coverage
  in the wrong space. The GUI fills the target handed to SetTarget: the backend
  sets the viewport and scissor to that size and maps surface pixels straight to
  clip space, so a caller that wants the GUI in a sub-rectangle gives SetTarget
  its own target. Unlike a global API there is no shared device state to restore,
  but the backend records its pipeline, descriptor set, push constants, viewport,
  and scissor into the host's command buffer, so a host that records further draws
  into that same buffer after the GUI must re-bind its own state.

  64-bit only, through pgvulkan. The backend borrows the device and frees it not;
  it owns and frees its own objects in Destroy, with the device still valid. }

{$mode objfpc}{$H+}
{$pointermath on}

interface

uses
  ctypes, pgcanvas, pgdrawlist, pgvulkan;

type
  {** What the game hands the backend once: its Vulkan globals. RenderPass is the
    pass the GUI records into; the backend builds its pipeline against it. }
  TPgVkContext = record
    PhysicalDevice: VkHandle;
    Device:         VkHandle;
    Queue:          VkHandle;
    QueueFamily:    LongWord;
    RenderPass:     VkHandle;
  end;

  TVkBackend = class(TPgDrawBackend)
  private
    FCtx:      TPgVkContext;
    FMemProps: VkPhysicalDeviceMemoryProperties;
    FReady:    Boolean;

    FVertSM, FFragSM, FImgFragSM: VkHandle;
    FDSL, FPipeLayout, FPipe, FImgPipe: VkHandle;
    FDescPool, FDescSet: VkHandle;
    FImgPool:  VkHandle;     { descriptor pool for per-image sets }
    FSampler:  VkHandle;     { nearest, for the atlas and nearest images }
    FSamplerLinear: VkHandle;
    FImgResList: array of Pointer;   { PVkImgRes of each image, freed on destroy }
    FXferPool: VkHandle;
    FXferCmd:  VkHandle;

    FAtlasImg, FAtlasMem, FAtlasView: VkHandle;
    FAtlasW, FAtlasH: LongInt;
    FAtlasVersion: LongInt;
    FStageBuf, FStageMem: VkHandle;
    FStageCap: VkDeviceSize;

    FVbuf, FVmem: VkHandle; FVcap: VkDeviceSize;
    FIbuf, FImem: VkHandle; FIcap: VkDeviceSize;

    FCmd: VkHandle;
    FTargetW, FTargetH: LongInt;

    function  MemType(typeBits, props: LongWord): LongWord;
    procedure MakeBuffer(size: VkDeviceSize; usage, memProps: LongWord;
                         out buf, mem: VkHandle);
    procedure EnsureStage(bytes: VkDeviceSize);
    procedure EnsureGeom(const dd: TPgDrawData);
    procedure MakeAtlas(w, h: LongInt);
    procedure WriteDescriptor;
    procedure UploadAtlas(const dd: TPgDrawData);
    function  ImageRes(img: TImage): Pointer;
    procedure Build;
  public
    {** build the pipeline and fixed objects against ctx. The device, queue, and
      render pass in ctx must already exist. }
    constructor Create(const ctx: TPgVkContext);
    destructor Destroy; override;

    {** name the command buffer the next RenderFrame records its draws into, and
      the target size. The game calls this inside its render pass, before driving
      the GUI; the command buffer must be recording. }
    procedure SetTarget(cmd: VkHandle; w, h: LongInt);
    procedure RenderFrame(const dd: TPgDrawData); override;
  end;

implementation

{$i pgvkshaders.inc}

{ ---- small helpers ---- }

function TVkBackend.MemType(typeBits, props: LongWord): LongWord;
var
  i: LongWord;
begin
  for i := 0 to FMemProps.memoryTypeCount - 1 do
    if ((typeBits and (1 shl i)) <> 0) and
       ((FMemProps.memoryTypes[i].propertyFlags and props) = props) then begin
      MemType := i;
      exit;
    end;
  MemType := 0;
end;

procedure TVkBackend.MakeBuffer(size: VkDeviceSize; usage, memProps: LongWord;
  out buf, mem: VkHandle);
var
  bi:  VkBufferCreateInfo;
  req: VkMemoryRequirements;
  ai:  VkMemoryAllocateInfo;
begin
  FillChar(bi, SizeOf(bi), 0);
  bi.sType := VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
  bi.size := size;
  bi.usage := usage;
  bi.sharingMode := VK_SHARING_MODE_EXCLUSIVE;
  buf := 0; mem := 0;
  vkCreateBuffer(FCtx.Device, @bi, nil, @buf);
  FillChar(req, SizeOf(req), 0);
  vkGetBufferMemoryRequirements(FCtx.Device, buf, @req);
  FillChar(ai, SizeOf(ai), 0);
  ai.sType := VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
  ai.allocationSize := req.size;
  ai.memoryTypeIndex := MemType(req.memoryTypeBits, memProps);
  vkAllocateMemory(FCtx.Device, @ai, nil, @mem);
  vkBindBufferMemory(FCtx.Device, buf, mem, 0);
end;

procedure TVkBackend.EnsureStage(bytes: VkDeviceSize);
begin
  if bytes <= FStageCap then exit;
  if FStageBuf <> 0 then vkDestroyBuffer(FCtx.Device, FStageBuf, nil);
  if FStageMem <> 0 then vkFreeMemory(FCtx.Device, FStageMem, nil);
  MakeBuffer(bytes, VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
    VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT or VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
    FStageBuf, FStageMem);
  FStageCap := bytes;
end;

procedure TVkBackend.EnsureGeom(const dd: TPgDrawData);
var
  need: VkDeviceSize;
  p: Pointer;
begin
  need := VkDeviceSize(dd.VertCount) * SizeOf(TPgVertex);
  if need > FVcap then begin
    if FVbuf <> 0 then vkDestroyBuffer(FCtx.Device, FVbuf, nil);
    if FVmem <> 0 then vkFreeMemory(FCtx.Device, FVmem, nil);
    MakeBuffer(need, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT or VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
      FVbuf, FVmem);
    FVcap := need;
  end;
  p := nil;
  vkMapMemory(FCtx.Device, FVmem, 0, need, 0, @p);
  Move(dd.Verts^, p^, need);
  vkUnmapMemory(FCtx.Device, FVmem);

  need := VkDeviceSize(dd.IdxCount) * SizeOf(Word);
  if need > FIcap then begin
    if FIbuf <> 0 then vkDestroyBuffer(FCtx.Device, FIbuf, nil);
    if FImem <> 0 then vkFreeMemory(FCtx.Device, FImem, nil);
    MakeBuffer(need, VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT or VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
      FIbuf, FImem);
    FIcap := need;
  end;
  p := nil;
  vkMapMemory(FCtx.Device, FImem, 0, need, 0, @p);
  Move(dd.Idx^, p^, need);
  vkUnmapMemory(FCtx.Device, FImem);
end;

{ ---- atlas image ---- }

procedure TVkBackend.MakeAtlas(w, h: LongInt);
var
  ii:  VkImageCreateInfo;
  req: VkMemoryRequirements;
  ai:  VkMemoryAllocateInfo;
  vi:  VkImageViewCreateInfo;
begin
  if FAtlasView <> 0 then vkDestroyImageView(FCtx.Device, FAtlasView, nil);
  if FAtlasImg <> 0 then vkDestroyImage(FCtx.Device, FAtlasImg, nil);
  if FAtlasMem <> 0 then vkFreeMemory(FCtx.Device, FAtlasMem, nil);
  FAtlasView := 0; FAtlasImg := 0; FAtlasMem := 0;

  FillChar(ii, SizeOf(ii), 0);
  ii.sType := VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
  ii.imageType := VK_IMAGE_TYPE_2D;
  ii.format := VK_FORMAT_R8_UNORM;
  ii.extent.width := w; ii.extent.height := h; ii.extent.depth := 1;
  ii.mipLevels := 1; ii.arrayLayers := 1;
  ii.samples := VK_SAMPLE_COUNT_1_BIT;
  ii.tiling := VK_IMAGE_TILING_OPTIMAL;
  ii.usage := VK_IMAGE_USAGE_TRANSFER_DST_BIT or VK_IMAGE_USAGE_SAMPLED_BIT;
  ii.sharingMode := VK_SHARING_MODE_EXCLUSIVE;
  ii.initialLayout := VK_IMAGE_LAYOUT_UNDEFINED;
  vkCreateImage(FCtx.Device, @ii, nil, @FAtlasImg);

  FillChar(req, SizeOf(req), 0);
  vkGetImageMemoryRequirements(FCtx.Device, FAtlasImg, @req);
  FillChar(ai, SizeOf(ai), 0);
  ai.sType := VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
  ai.allocationSize := req.size;
  ai.memoryTypeIndex := MemType(req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
  vkAllocateMemory(FCtx.Device, @ai, nil, @FAtlasMem);
  vkBindImageMemory(FCtx.Device, FAtlasImg, FAtlasMem, 0);

  FillChar(vi, SizeOf(vi), 0);
  vi.sType := VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
  vi.image := FAtlasImg;
  vi.viewType := VK_IMAGE_VIEW_TYPE_2D;
  vi.format := VK_FORMAT_R8_UNORM;
  vi.subresourceRange.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  vi.subresourceRange.levelCount := 1;
  vi.subresourceRange.layerCount := 1;
  vkCreateImageView(FCtx.Device, @vi, nil, @FAtlasView);

  FAtlasW := w; FAtlasH := h;
end;

procedure TVkBackend.WriteDescriptor;
var
  img: VkDescriptorImageInfo;
  wr:  VkWriteDescriptorSet;
begin
  FillChar(img, SizeOf(img), 0);
  img.sampler := FSampler;
  img.imageView := FAtlasView;
  img.imageLayout := VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
  FillChar(wr, SizeOf(wr), 0);
  wr.sType := VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
  wr.dstSet := FDescSet;
  wr.dstBinding := 0;
  wr.descriptorCount := 1;
  wr.descriptorType := VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
  wr.pImageInfo := @img;
  vkUpdateDescriptorSets(FCtx.Device, 1, @wr, 0, nil);
end;

procedure TVkBackend.UploadAtlas(const dd: TPgDrawData);
var
  p: Pointer;
  bi: VkCommandBufferBeginInfo;
  bar: VkImageMemoryBarrier;
  region: VkBufferImageCopy;
  si: VkSubmitInfo;
begin
  if (dd.AtlasW <> FAtlasW) or (dd.AtlasH <> FAtlasH) then begin
    MakeAtlas(dd.AtlasW, dd.AtlasH);
    WriteDescriptor;
  end;

  EnsureStage(VkDeviceSize(dd.AtlasW) * dd.AtlasH);
  p := nil;
  vkMapMemory(FCtx.Device, FStageMem, 0, VkDeviceSize(dd.AtlasW) * dd.AtlasH, 0, @p);
  Move(dd.AtlasPixels^, p^, dd.AtlasW * dd.AtlasH);
  vkUnmapMemory(FCtx.Device, FStageMem);

  vkResetCommandBuffer(FXferCmd, 0);
  FillChar(bi, SizeOf(bi), 0);
  bi.sType := VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
  bi.flags := VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
  vkBeginCommandBuffer(FXferCmd, @bi);

  { UNDEFINED -> TRANSFER_DST for the copy }
  FillChar(bar, SizeOf(bar), 0);
  bar.sType := VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
  bar.oldLayout := VK_IMAGE_LAYOUT_UNDEFINED;
  bar.newLayout := VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
  bar.srcQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  bar.dstQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  bar.image := FAtlasImg;
  bar.subresourceRange.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  bar.subresourceRange.levelCount := 1;
  bar.subresourceRange.layerCount := 1;
  bar.srcAccessMask := 0;
  bar.dstAccessMask := VK_ACCESS_TRANSFER_WRITE_BIT;
  vkCmdPipelineBarrier(FXferCmd, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
    VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nil, 0, nil, 1, @bar);

  FillChar(region, SizeOf(region), 0);
  region.imageSubresource.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  region.imageSubresource.layerCount := 1;
  region.imageExtent.width := dd.AtlasW;
  region.imageExtent.height := dd.AtlasH;
  region.imageExtent.depth := 1;
  vkCmdCopyBufferToImage(FXferCmd, FStageBuf, FAtlasImg,
    VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, @region);

  { TRANSFER_DST -> SHADER_READ_ONLY for sampling }
  bar.oldLayout := VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
  bar.newLayout := VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
  bar.srcAccessMask := VK_ACCESS_TRANSFER_WRITE_BIT;
  bar.dstAccessMask := VK_ACCESS_SHADER_READ_BIT;
  vkCmdPipelineBarrier(FXferCmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
    VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, nil, 0, nil, 1, @bar);

  vkEndCommandBuffer(FXferCmd);
  FillChar(si, SizeOf(si), 0);
  si.sType := VK_STRUCTURE_TYPE_SUBMIT_INFO;
  si.commandBufferCount := 1;
  si.pCommandBuffers := @FXferCmd;
  vkQueueSubmit(FCtx.Queue, 1, @si, 0);
  vkQueueWaitIdle(FCtx.Queue);
end;

{ ---- colour images ---- }

type
  PVkImgRes = ^TVkImgRes;
  {** one colour image's Vulkan objects, held in the TImage's Backend slot: the
    sampled image, its memory and view, and the descriptor set that binds it. }
  TVkImgRes = record
    Img, Mem, View, DescSet: VkHandle;
  end;

{ the Vulkan objects for img, built and cached in img.Backend on first use. The
  pixels upload through the shared staging buffer as a self-contained transfer,
  the same shape as the atlas upload, so no copy runs in the game's render pass. }
function TVkBackend.ImageRes(img: TImage): Pointer;
var
  res: PVkImgRes;
  ii:  VkImageCreateInfo;
  req: VkMemoryRequirements;
  mai: VkMemoryAllocateInfo;
  vi:  VkImageViewCreateInfo;
  bytes: VkDeviceSize;
  p:   Pointer;
  bi:  VkCommandBufferBeginInfo;
  bar: VkImageMemoryBarrier;
  region: VkBufferImageCopy;
  si:  VkSubmitInfo;
  dsai: VkDescriptorSetAllocateInfo;
  di:  VkDescriptorImageInfo;
  wr:  VkWriteDescriptorSet;
begin
  if img.Backend <> nil then begin
    ImageRes := img.Backend;
    exit;
  end;
  New(res);
  FillChar(res^, SizeOf(res^), 0);

  { the RGBA image, device local, a transfer target and sampled }
  FillChar(ii, SizeOf(ii), 0);
  ii.sType := VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
  ii.imageType := VK_IMAGE_TYPE_2D;
  ii.format := VK_FORMAT_B8G8R8A8_UNORM;
  ii.extent.width := img.W; ii.extent.height := img.H; ii.extent.depth := 1;
  ii.mipLevels := 1; ii.arrayLayers := 1;
  ii.samples := VK_SAMPLE_COUNT_1_BIT;
  ii.tiling := VK_IMAGE_TILING_OPTIMAL;
  ii.usage := VK_IMAGE_USAGE_TRANSFER_DST_BIT or VK_IMAGE_USAGE_SAMPLED_BIT;
  ii.sharingMode := VK_SHARING_MODE_EXCLUSIVE;
  ii.initialLayout := VK_IMAGE_LAYOUT_UNDEFINED;
  vkCreateImage(FCtx.Device, @ii, nil, @res^.Img);
  vkGetImageMemoryRequirements(FCtx.Device, res^.Img, @req);
  FillChar(mai, SizeOf(mai), 0);
  mai.sType := VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
  mai.allocationSize := req.size;
  mai.memoryTypeIndex := MemType(req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
  vkAllocateMemory(FCtx.Device, @mai, nil, @res^.Mem);
  vkBindImageMemory(FCtx.Device, res^.Img, res^.Mem, 0);

  FillChar(vi, SizeOf(vi), 0);
  vi.sType := VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
  vi.image := res^.Img;
  vi.viewType := VK_IMAGE_VIEW_TYPE_2D;
  vi.format := VK_FORMAT_B8G8R8A8_UNORM;
  vi.subresourceRange.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  vi.subresourceRange.levelCount := 1;
  vi.subresourceRange.layerCount := 1;
  vkCreateImageView(FCtx.Device, @vi, nil, @res^.View);

  { stage the pixels and copy them in, with the two layout transitions }
  bytes := VkDeviceSize(img.W) * img.H * 4;
  EnsureStage(bytes);
  p := nil;
  vkMapMemory(FCtx.Device, FStageMem, 0, bytes, 0, @p);
  Move(img.Pixels[0], p^, bytes);
  vkUnmapMemory(FCtx.Device, FStageMem);

  vkResetCommandBuffer(FXferCmd, 0);
  FillChar(bi, SizeOf(bi), 0);
  bi.sType := VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
  bi.flags := VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
  vkBeginCommandBuffer(FXferCmd, @bi);

  FillChar(bar, SizeOf(bar), 0);
  bar.sType := VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
  bar.oldLayout := VK_IMAGE_LAYOUT_UNDEFINED;
  bar.newLayout := VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
  bar.srcQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  bar.dstQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  bar.image := res^.Img;
  bar.subresourceRange.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  bar.subresourceRange.levelCount := 1;
  bar.subresourceRange.layerCount := 1;
  bar.srcAccessMask := 0;
  bar.dstAccessMask := VK_ACCESS_TRANSFER_WRITE_BIT;
  vkCmdPipelineBarrier(FXferCmd, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
    VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nil, 0, nil, 1, @bar);

  FillChar(region, SizeOf(region), 0);
  region.imageSubresource.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  region.imageSubresource.layerCount := 1;
  region.imageExtent.width := img.W;
  region.imageExtent.height := img.H;
  region.imageExtent.depth := 1;
  vkCmdCopyBufferToImage(FXferCmd, FStageBuf, res^.Img,
    VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, @region);

  bar.oldLayout := VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
  bar.newLayout := VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
  bar.srcAccessMask := VK_ACCESS_TRANSFER_WRITE_BIT;
  bar.dstAccessMask := VK_ACCESS_SHADER_READ_BIT;
  vkCmdPipelineBarrier(FXferCmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
    VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, nil, 0, nil, 1, @bar);

  vkEndCommandBuffer(FXferCmd);
  FillChar(si, SizeOf(si), 0);
  si.sType := VK_STRUCTURE_TYPE_SUBMIT_INFO;
  si.commandBufferCount := 1;
  si.pCommandBuffers := @FXferCmd;
  vkQueueSubmit(FCtx.Queue, 1, @si, 0);
  vkQueueWaitIdle(FCtx.Queue);

  { a descriptor set from the image pool, bound to this image and a sampler
    chosen by the image's filter }
  FillChar(dsai, SizeOf(dsai), 0);
  dsai.sType := VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
  dsai.descriptorPool := FImgPool;
  dsai.descriptorSetCount := 1;
  dsai.pSetLayouts := @FDSL;
  vkAllocateDescriptorSets(FCtx.Device, @dsai, @res^.DescSet);

  FillChar(di, SizeOf(di), 0);
  if img.Filter = ifLinear then di.sampler := FSamplerLinear
  else di.sampler := FSampler;
  di.imageView := res^.View;
  di.imageLayout := VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
  FillChar(wr, SizeOf(wr), 0);
  wr.sType := VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
  wr.dstSet := res^.DescSet;
  wr.dstBinding := 0;
  wr.descriptorCount := 1;
  wr.descriptorType := VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
  wr.pImageInfo := @di;
  vkUpdateDescriptorSets(FCtx.Device, 1, @wr, 0, nil);

  img.Backend := res;
  SetLength(FImgResList, Length(FImgResList) + 1);
  FImgResList[High(FImgResList)] := res;
  ImageRes := res;
end;

{ ---- build the fixed pipeline objects ---- }

procedure TVkBackend.Build;
const
  ImgPoolMax = 256;   { most distinct images a theme is expected to bind }
var
  smi: VkShaderModuleCreateInfo;
  dslb: VkDescriptorSetLayoutBinding;
  dsli: VkDescriptorSetLayoutCreateInfo;
  pcr: VkPushConstantRange;
  pli: VkPipelineLayoutCreateInfo;
  sci: VkSamplerCreateInfo;
  dps: VkDescriptorPoolSize;
  dpi: VkDescriptorPoolCreateInfo;
  dsai: VkDescriptorSetAllocateInfo;
  cpi: VkCommandPoolCreateInfo;
  cbai: VkCommandBufferAllocateInfo;
  stages: array[0..1] of VkPipelineShaderStageCreateInfo;
  bind: VkVertexInputBindingDescription;
  attrs: array[0..2] of VkVertexInputAttributeDescription;
  vin: VkPipelineVertexInputStateCreateInfo;
  ia: VkPipelineInputAssemblyStateCreateInfo;
  vp: VkPipelineViewportStateCreateInfo;
  rs: VkPipelineRasterizationStateCreateInfo;
  ms: VkPipelineMultisampleStateCreateInfo;
  cba: VkPipelineColorBlendAttachmentState;
  cb: VkPipelineColorBlendStateCreateInfo;
  dyns: array[0..1] of cuint32;
  dyn: VkPipelineDynamicStateCreateInfo;
  gp: VkGraphicsPipelineCreateInfo;
begin
  vkGetPhysicalDeviceMemoryProperties(FCtx.PhysicalDevice, @FMemProps);

  { shader modules from the baked SPIR-V }
  FillChar(smi, SizeOf(smi), 0);
  smi.sType := VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
  smi.codeSize := SizeOf(PgVertSpv);
  smi.pCode := @PgVertSpv[0];
  vkCreateShaderModule(FCtx.Device, @smi, nil, @FVertSM);
  smi.codeSize := SizeOf(PgFragSpv);
  smi.pCode := @PgFragSpv[0];
  vkCreateShaderModule(FCtx.Device, @smi, nil, @FFragSM);
  smi.codeSize := SizeOf(PgImageFragSpv);
  smi.pCode := @PgImageFragSpv[0];
  vkCreateShaderModule(FCtx.Device, @smi, nil, @FImgFragSM);

  { descriptor set layout: binding 0, combined image sampler, fragment stage }
  FillChar(dslb, SizeOf(dslb), 0);
  dslb.binding := 0;
  dslb.descriptorType := VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
  dslb.descriptorCount := 1;
  dslb.stageFlags := VK_SHADER_STAGE_FRAGMENT_BIT;
  FillChar(dsli, SizeOf(dsli), 0);
  dsli.sType := VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
  dsli.bindingCount := 1;
  dsli.pBindings := @dslb;
  vkCreateDescriptorSetLayout(FCtx.Device, @dsli, nil, @FDSL);

  { pipeline layout: the descriptor set plus a 16-byte vertex push constant
    (scale.xy, translate.xy) that maps surface pixels to clip space }
  pcr.stageFlags := VK_SHADER_STAGE_VERTEX_BIT;
  pcr.offset := 0;
  pcr.size := 16;
  FillChar(pli, SizeOf(pli), 0);
  pli.sType := VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
  pli.setLayoutCount := 1;
  pli.pSetLayouts := @FDSL;
  pli.pushConstantRangeCount := 1;
  pli.pPushConstantRanges := @pcr;
  vkCreatePipelineLayout(FCtx.Device, @pli, nil, @FPipeLayout);

  { nearest sampler, clamp to edge }
  FillChar(sci, SizeOf(sci), 0);
  sci.sType := VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO;
  sci.magFilter := VK_FILTER_NEAREST;
  sci.minFilter := VK_FILTER_NEAREST;
  sci.mipmapMode := VK_SAMPLER_MIPMAP_MODE_NEAREST;
  sci.addressModeU := VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
  sci.addressModeV := VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
  sci.addressModeW := VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
  sci.maxAnisotropy := 1.0;
  sci.borderColor := VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK;
  vkCreateSampler(FCtx.Device, @sci, nil, @FSampler);

  { a linear twin of the sampler, for images whose filter is ifLinear }
  sci.magFilter := VK_FILTER_LINEAR;
  sci.minFilter := VK_FILTER_LINEAR;
  sci.mipmapMode := VK_SAMPLER_MIPMAP_MODE_LINEAR;
  vkCreateSampler(FCtx.Device, @sci, nil, @FSamplerLinear);

  { descriptor pool and a single set }
  dps.descriptorType := VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
  dps.descriptorCount := 1;
  FillChar(dpi, SizeOf(dpi), 0);
  dpi.sType := VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
  dpi.maxSets := 1;
  dpi.poolSizeCount := 1;
  dpi.pPoolSizes := @dps;
  vkCreateDescriptorPool(FCtx.Device, @dpi, nil, @FDescPool);
  FillChar(dsai, SizeOf(dsai), 0);
  dsai.sType := VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
  dsai.descriptorPool := FDescPool;
  dsai.descriptorSetCount := 1;
  dsai.pSetLayouts := @FDSL;
  vkAllocateDescriptorSets(FCtx.Device, @dsai, @FDescSet);

  { a larger pool for the per-image descriptor sets, one set per image }
  dps.descriptorType := VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
  dps.descriptorCount := ImgPoolMax;
  FillChar(dpi, SizeOf(dpi), 0);
  dpi.sType := VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
  dpi.maxSets := ImgPoolMax;
  dpi.poolSizeCount := 1;
  dpi.pPoolSizes := @dps;
  vkCreateDescriptorPool(FCtx.Device, @dpi, nil, @FImgPool);

  { a transfer command pool and one reusable buffer for atlas uploads }
  FillChar(cpi, SizeOf(cpi), 0);
  cpi.sType := VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
  cpi.flags := VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
  cpi.queueFamilyIndex := FCtx.QueueFamily;
  vkCreateCommandPool(FCtx.Device, @cpi, nil, @FXferPool);
  FillChar(cbai, SizeOf(cbai), 0);
  cbai.sType := VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
  cbai.commandPool := FXferPool;
  cbai.level := VK_COMMAND_BUFFER_LEVEL_PRIMARY;
  cbai.commandBufferCount := 1;
  vkAllocateCommandBuffers(FCtx.Device, @cbai, @FXferCmd);

  { the graphics pipeline }
  FillChar(stages, SizeOf(stages), 0);
  stages[0].sType := VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
  stages[0].stage := VK_SHADER_STAGE_VERTEX_BIT;
  stages[0].module := FVertSM;
  stages[0].pName := 'main';
  stages[1].sType := VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
  stages[1].stage := VK_SHADER_STAGE_FRAGMENT_BIT;
  stages[1].module := FFragSM;
  stages[1].pName := 'main';

  bind.binding := 0;
  bind.stride := SizeOf(TPgVertex);
  bind.inputRate := VK_VERTEX_INPUT_RATE_VERTEX;
  attrs[0].location := 0; attrs[0].binding := 0;
  attrs[0].format := VK_FORMAT_R32G32_SFLOAT; attrs[0].offset := 0;
  attrs[1].location := 1; attrs[1].binding := 0;
  attrs[1].format := VK_FORMAT_R32G32_SFLOAT; attrs[1].offset := 8;
  attrs[2].location := 2; attrs[2].binding := 0;
  attrs[2].format := VK_FORMAT_R8G8B8A8_UNORM; attrs[2].offset := 16;
  FillChar(vin, SizeOf(vin), 0);
  vin.sType := VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO;
  vin.vertexBindingDescriptionCount := 1;
  vin.pVertexBindingDescriptions := @bind;
  vin.vertexAttributeDescriptionCount := 3;
  vin.pVertexAttributeDescriptions := @attrs[0];

  FillChar(ia, SizeOf(ia), 0);
  ia.sType := VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO;
  ia.topology := VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;

  FillChar(vp, SizeOf(vp), 0);
  vp.sType := VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO;
  vp.viewportCount := 1;
  vp.scissorCount := 1;   { both dynamic; pointers stay nil }

  FillChar(rs, SizeOf(rs), 0);
  rs.sType := VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO;
  rs.polygonMode := VK_POLYGON_MODE_FILL;
  rs.cullMode := VK_CULL_MODE_NONE;
  rs.frontFace := VK_FRONT_FACE_COUNTER_CLOCKWISE;
  rs.lineWidth := 1.0;

  FillChar(ms, SizeOf(ms), 0);
  ms.sType := VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO;
  ms.rasterizationSamples := VK_SAMPLE_COUNT_1_BIT;

  FillChar(cba, SizeOf(cba), 0);
  cba.blendEnable := 1;
  cba.srcColorBlendFactor := VK_BLEND_FACTOR_SRC_ALPHA;
  cba.dstColorBlendFactor := VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
  cba.colorBlendOp := VK_BLEND_OP_ADD;
  cba.srcAlphaBlendFactor := VK_BLEND_FACTOR_ONE;
  cba.dstAlphaBlendFactor := VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
  cba.alphaBlendOp := VK_BLEND_OP_ADD;
  cba.colorWriteMask := VK_COLOR_COMPONENT_R_BIT or VK_COLOR_COMPONENT_G_BIT or
    VK_COLOR_COMPONENT_B_BIT or VK_COLOR_COMPONENT_A_BIT;
  FillChar(cb, SizeOf(cb), 0);
  cb.sType := VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO;
  cb.attachmentCount := 1;
  cb.pAttachments := @cba;

  dyns[0] := VK_DYNAMIC_STATE_VIEWPORT;
  dyns[1] := VK_DYNAMIC_STATE_SCISSOR;
  FillChar(dyn, SizeOf(dyn), 0);
  dyn.sType := VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO;
  dyn.dynamicStateCount := 2;
  dyn.pDynamicStates := @dyns[0];

  FillChar(gp, SizeOf(gp), 0);
  gp.sType := VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO;
  gp.stageCount := 2;
  gp.pStages := @stages[0];
  gp.pVertexInputState := @vin;
  gp.pInputAssemblyState := @ia;
  gp.pViewportState := @vp;
  gp.pRasterizationState := @rs;
  gp.pMultisampleState := @ms;
  gp.pColorBlendState := @cb;
  gp.pDynamicState := @dyn;
  gp.layout := FPipeLayout;
  gp.renderPass := FCtx.RenderPass;
  gp.subpass := 0;
  if vkCreateGraphicsPipelines(FCtx.Device, 0, 1, @gp, nil, @FPipe) <> VK_SUCCESS then
    exit;
  { the image pipeline: the same layout, vertex shader, and state, with the image
    fragment shader in place of the coverage one }
  stages[1].module := FImgFragSM;
  if vkCreateGraphicsPipelines(FCtx.Device, 0, 1, @gp, nil, @FImgPipe) <> VK_SUCCESS then
    exit;
  FReady := True;
end;

{ ---- lifetime ---- }

constructor TVkBackend.Create(const ctx: TPgVkContext);
begin
  inherited Create;
  FCtx := ctx;
  FReady := False;
  FAtlasVersion := -1;
  Build;
end;

destructor TVkBackend.Destroy;
var
  i: LongInt;
  res: PVkImgRes;
begin
  if FCtx.Device <> 0 then vkDeviceWaitIdle(FCtx.Device);
  { free the per-image objects; the descriptor sets go with the image pool. The
    records are tracked on their own, not through the images, so an image may be
    freed before the backend. }
  for i := 0 to High(FImgResList) do
    if FImgResList[i] <> nil then begin
      res := PVkImgRes(FImgResList[i]);
      if res^.View <> 0 then vkDestroyImageView(FCtx.Device, res^.View, nil);
      if res^.Img <> 0 then vkDestroyImage(FCtx.Device, res^.Img, nil);
      if res^.Mem <> 0 then vkFreeMemory(FCtx.Device, res^.Mem, nil);
      Dispose(res);
    end;
  if FImgPool <> 0 then vkDestroyDescriptorPool(FCtx.Device, FImgPool, nil);
  if FImgPipe <> 0 then vkDestroyPipeline(FCtx.Device, FImgPipe, nil);
  if FSamplerLinear <> 0 then vkDestroySampler(FCtx.Device, FSamplerLinear, nil);
  if FImgFragSM <> 0 then vkDestroyShaderModule(FCtx.Device, FImgFragSM, nil);
  if FVbuf <> 0 then vkDestroyBuffer(FCtx.Device, FVbuf, nil);
  if FVmem <> 0 then vkFreeMemory(FCtx.Device, FVmem, nil);
  if FIbuf <> 0 then vkDestroyBuffer(FCtx.Device, FIbuf, nil);
  if FImem <> 0 then vkFreeMemory(FCtx.Device, FImem, nil);
  if FStageBuf <> 0 then vkDestroyBuffer(FCtx.Device, FStageBuf, nil);
  if FStageMem <> 0 then vkFreeMemory(FCtx.Device, FStageMem, nil);
  if FAtlasView <> 0 then vkDestroyImageView(FCtx.Device, FAtlasView, nil);
  if FAtlasImg <> 0 then vkDestroyImage(FCtx.Device, FAtlasImg, nil);
  if FAtlasMem <> 0 then vkFreeMemory(FCtx.Device, FAtlasMem, nil);
  if FXferPool <> 0 then vkDestroyCommandPool(FCtx.Device, FXferPool, nil);
  if FDescPool <> 0 then vkDestroyDescriptorPool(FCtx.Device, FDescPool, nil);
  if FSampler <> 0 then vkDestroySampler(FCtx.Device, FSampler, nil);
  if FPipe <> 0 then vkDestroyPipeline(FCtx.Device, FPipe, nil);
  if FPipeLayout <> 0 then vkDestroyPipelineLayout(FCtx.Device, FPipeLayout, nil);
  if FDSL <> 0 then vkDestroyDescriptorSetLayout(FCtx.Device, FDSL, nil);
  if FFragSM <> 0 then vkDestroyShaderModule(FCtx.Device, FFragSM, nil);
  if FVertSM <> 0 then vkDestroyShaderModule(FCtx.Device, FVertSM, nil);
  inherited Destroy;
end;

{ ---- frame ---- }

procedure TVkBackend.SetTarget(cmd: VkHandle; w, h: LongInt);
begin
  FCmd := cmd;
  FTargetW := w;
  FTargetH := h;
end;

procedure TVkBackend.RenderFrame(const dd: TPgDrawData);
var
  i: LongInt;
  push: array[0..3] of cfloat;
  viewport: VkViewport;
  sc: VkRect2D;
  offset0: VkDeviceSize;
  cmd: TPgDrawCmd;
  l, t, r, b: LongInt;
  mode: LongInt;
  boundDesc: VkHandle;
  res: PVkImgRes;
begin
  if not FReady then exit;

  { upload the atlas before any drawing: a self-contained transfer, so no copy
    runs inside the game's render pass }
  if dd.AtlasVersion <> FAtlasVersion then begin
    UploadAtlas(dd);
    FAtlasVersion := dd.AtlasVersion;
  end;
  if (FCmd = 0) or (dd.VertCount = 0) or (dd.CmdCount = 0) then exit;

  EnsureGeom(dd);

  { upload any image a command references but that is not yet resident, before
    recording the draws, so every transfer stays out of the render pass }
  for i := 0 to dd.CmdCount - 1 do
    if (dd.Cmds[i].Img <> nil) and (dd.Cmds[i].Img.Backend = nil) then
      ImageRes(dd.Cmds[i].Img);

  FillChar(viewport, SizeOf(viewport), 0);
  viewport.width := FTargetW;
  viewport.height := FTargetH;
  viewport.maxDepth := 1.0;
  vkCmdSetViewport(FCmd, 0, 1, @viewport);

  vkCmdBindPipeline(FCmd, VK_PIPELINE_BIND_POINT_GRAPHICS, FPipe);

  { surface pixels (top-left, y down) to Vulkan clip space (top-left, y down):
    NDC = pos * scale + translate, no y flip }
  push[0] := 2.0 / dd.SurfW;
  push[1] := 2.0 / dd.SurfH;
  push[2] := -1.0;
  push[3] := -1.0;
  vkCmdPushConstants(FCmd, FPipeLayout, VK_SHADER_STAGE_VERTEX_BIT, 0, 16, @push[0]);

  offset0 := 0;
  vkCmdBindVertexBuffers(FCmd, 0, 1, @FVbuf, @offset0);
  vkCmdBindIndexBuffer(FCmd, FIbuf, 0, VK_INDEX_TYPE_UINT16);
  vkCmdBindDescriptorSets(FCmd, VK_PIPELINE_BIND_POINT_GRAPHICS, FPipeLayout,
    0, 1, @FDescSet, 0, nil);
  mode := 0;            { 0 coverage (atlas), 1 image }
  boundDesc := FDescSet;

  for i := 0 to dd.CmdCount - 1 do begin
    cmd := dd.Cmds[i];
    if cmd.IdxCount = 0 then continue;

    { pick the pipeline and descriptor for this command: the coverage atlas, or
      the command's own image. The layout is shared, so the vertex and index
      buffers and the push constants stay bound across a pipeline switch. }
    if cmd.Img = nil then begin
      if mode <> 0 then begin
        vkCmdBindPipeline(FCmd, VK_PIPELINE_BIND_POINT_GRAPHICS, FPipe);
        vkCmdBindDescriptorSets(FCmd, VK_PIPELINE_BIND_POINT_GRAPHICS,
          FPipeLayout, 0, 1, @FDescSet, 0, nil);
        boundDesc := FDescSet;
        mode := 0;
      end;
    end else begin
      res := PVkImgRes(cmd.Img.Backend);
      if res = nil then continue;
      if mode <> 1 then begin
        vkCmdBindPipeline(FCmd, VK_PIPELINE_BIND_POINT_GRAPHICS, FImgPipe);
        mode := 1;
        boundDesc := 0;   { force a descriptor rebind }
      end;
      if res^.DescSet <> boundDesc then begin
        vkCmdBindDescriptorSets(FCmd, VK_PIPELINE_BIND_POINT_GRAPHICS,
          FPipeLayout, 0, 1, @res^.DescSet, 0, nil);
        boundDesc := res^.DescSet;
      end;
    end;

    { clamp the clip into the target; a scissor must stay inside the render area }
    l := cmd.Clip.Left;   if l < 0 then l := 0;
    t := cmd.Clip.Top;    if t < 0 then t := 0;
    r := cmd.Clip.Right;  if r > FTargetW then r := FTargetW;
    b := cmd.Clip.Bottom; if b > FTargetH then b := FTargetH;
    if (r <= l) or (b <= t) then continue;
    sc.offset.x := l;
    sc.offset.y := t;
    sc.extent.width := r - l;
    sc.extent.height := b - t;
    vkCmdSetScissor(FCmd, 0, 1, @sc);
    vkCmdDrawIndexed(FCmd, cmd.IdxCount, 1, cmd.IdxOffset, cmd.BaseVertex, 0);
  end;
end;

end.
