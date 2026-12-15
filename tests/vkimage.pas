{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program vkimage;

{** Render test for the Vulkan draw-list image path (pgdrawlist + pgbackendvk).

  It owns a headless Vulkan device, renders colour-image draws through a
  TDrawListCanvas and TVkBackend into an offscreen image, reads it back, and
  checks pixels, so a run proves the second image pipeline, the per-image
  descriptor and upload, the tint, and the coverage-to-image command switch on
  real Vulkan. Force the software driver (lavapipe) for a deterministic headless
  check. Exit 77 means no usable Vulkan device, a skip. }

{$mode objfpc}{$H+}
{$pointermath on}

uses
  ctypes, Math, SysUtils,
  pgcanvas, pgdrawlist, pgbackendvk, pgvulkan, pgfont, pgfontembed;

const
  SurfW = 64;
  SurfH = 64;
  cRed    = TColor($FFFF0000);
  cGreen  = TColor($FF00FF00);
  cBlue   = TColor($FF0000FF);
  cYellow = TColor($FFFFFF00);

type
  TSceneProc = procedure;

var
  inst: VkHandle = 0;
  phys: VkHandle = 0;
  dev:  VkHandle = 0;
  queue: VkHandle = 0;
  qfam: LongWord = 0;
  rpass: VkHandle = 0;
  memProps: VkPhysicalDeviceMemoryProperties;
  colImg, colMem, colView, fbuf: VkHandle;
  readBuf, readMem: VkHandle;
  cmdPool, cmd: VkHandle;

  vk: TVkBackend;
  cv: TDrawListCanvas;
  failures: LongInt = 0;
  pix: PByte = nil;

  quad, frame, solid: TImage;
  m: TNineMargins;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function FindMem(typeBits, props: LongWord): LongWord;
var
  i: LongWord;
begin
  for i := 0 to memProps.memoryTypeCount - 1 do
    if ((typeBits and (1 shl i)) <> 0) and
       ((memProps.memoryTypes[i].propertyFlags and props) = props) then begin
      FindMem := i; exit;
    end;
  FindMem := 0;
end;

function InitVulkan: Boolean;
var
  ai: VkApplicationInfo;
  ici: VkInstanceCreateInfo;
  count: cuint32;
  devs: array of VkHandle;
  qprops: array of VkQueueFamilyProperties;
  i, j: LongInt;
  found: Boolean;
  qci: VkDeviceQueueCreateInfo;
  dci: VkDeviceCreateInfo;
  prio: cfloat;
begin
  InitVulkan := False;
  if not PgLoadVulkan then exit;
  FillChar(ai, SizeOf(ai), 0);
  ai.sType := VK_STRUCTURE_TYPE_APPLICATION_INFO;
  ai.pApplicationName := 'vkimage';
  ai.apiVersion := VK_API_VERSION_1_0;
  FillChar(ici, SizeOf(ici), 0);
  ici.sType := VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
  ici.pApplicationInfo := @ai;
  if vkCreateInstance(@ici, nil, @inst) <> VK_SUCCESS then exit;
  if not PgLoadVulkanProcs(inst) then exit;
  count := 0;
  vkEnumeratePhysicalDevices(inst, @count, nil);
  if count = 0 then exit;
  SetLength(devs, count);
  vkEnumeratePhysicalDevices(inst, @count, @devs[0]);
  found := False;
  for i := 0 to High(devs) do begin
    vkGetPhysicalDeviceQueueFamilyProperties(devs[i], @count, nil);
    SetLength(qprops, count);
    vkGetPhysicalDeviceQueueFamilyProperties(devs[i], @count, @qprops[0]);
    for j := 0 to High(qprops) do
      if (qprops[j].queueFlags and VK_QUEUE_GRAPHICS_BIT) <> 0 then begin
        phys := devs[i]; qfam := j; found := True; break;
      end;
    if found then break;
  end;
  if not found then exit;
  vkGetPhysicalDeviceMemoryProperties(phys, @memProps);
  prio := 1.0;
  FillChar(qci, SizeOf(qci), 0);
  qci.sType := VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
  qci.queueFamilyIndex := qfam;
  qci.queueCount := 1;
  qci.pQueuePriorities := @prio;
  FillChar(dci, SizeOf(dci), 0);
  dci.sType := VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
  dci.queueCreateInfoCount := 1;
  dci.pQueueCreateInfos := @qci;
  if vkCreateDevice(phys, @dci, nil, @dev) <> VK_SUCCESS then exit;
  vkGetDeviceQueue(dev, qfam, 0, @queue);
  InitVulkan := True;
end;

procedure MakeColorTarget;
var
  ii: VkImageCreateInfo;
  req: VkMemoryRequirements;
  mai: VkMemoryAllocateInfo;
  vi: VkImageViewCreateInfo;
  ad: VkAttachmentDescription;
  ar: VkAttachmentReference;
  sp: VkSubpassDescription;
  rpi: VkRenderPassCreateInfo;
  fbi: VkFramebufferCreateInfo;
  bi: VkBufferCreateInfo;
  cpi: VkCommandPoolCreateInfo;
  cbai: VkCommandBufferAllocateInfo;
begin
  FillChar(ii, SizeOf(ii), 0);
  ii.sType := VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
  ii.imageType := VK_IMAGE_TYPE_2D;
  ii.format := VK_FORMAT_R8G8B8A8_UNORM;
  ii.extent.width := SurfW; ii.extent.height := SurfH; ii.extent.depth := 1;
  ii.mipLevels := 1; ii.arrayLayers := 1;
  ii.samples := VK_SAMPLE_COUNT_1_BIT;
  ii.tiling := VK_IMAGE_TILING_OPTIMAL;
  ii.usage := VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT or VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
  ii.sharingMode := VK_SHARING_MODE_EXCLUSIVE;
  ii.initialLayout := VK_IMAGE_LAYOUT_UNDEFINED;
  vkCreateImage(dev, @ii, nil, @colImg);
  vkGetImageMemoryRequirements(dev, colImg, @req);
  FillChar(mai, SizeOf(mai), 0);
  mai.sType := VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
  mai.allocationSize := req.size;
  mai.memoryTypeIndex := FindMem(req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
  vkAllocateMemory(dev, @mai, nil, @colMem);
  vkBindImageMemory(dev, colImg, colMem, 0);

  FillChar(vi, SizeOf(vi), 0);
  vi.sType := VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
  vi.image := colImg;
  vi.viewType := VK_IMAGE_VIEW_TYPE_2D;
  vi.format := VK_FORMAT_R8G8B8A8_UNORM;
  vi.subresourceRange.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  vi.subresourceRange.levelCount := 1;
  vi.subresourceRange.layerCount := 1;
  vkCreateImageView(dev, @vi, nil, @colView);

  FillChar(ad, SizeOf(ad), 0);
  ad.format := VK_FORMAT_R8G8B8A8_UNORM;
  ad.samples := VK_SAMPLE_COUNT_1_BIT;
  ad.loadOp := VK_ATTACHMENT_LOAD_OP_CLEAR;
  ad.storeOp := VK_ATTACHMENT_STORE_OP_STORE;
  ad.stencilLoadOp := VK_ATTACHMENT_LOAD_OP_DONT_CARE;
  ad.stencilStoreOp := VK_ATTACHMENT_STORE_OP_DONT_CARE;
  ad.initialLayout := VK_IMAGE_LAYOUT_UNDEFINED;
  ad.finalLayout := VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
  ar.attachment := 0;
  ar.layout := VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
  FillChar(sp, SizeOf(sp), 0);
  sp.pipelineBindPoint := VK_PIPELINE_BIND_POINT_GRAPHICS;
  sp.colorAttachmentCount := 1;
  sp.pColorAttachments := @ar;
  FillChar(rpi, SizeOf(rpi), 0);
  rpi.sType := VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO;
  rpi.attachmentCount := 1;
  rpi.pAttachments := @ad;
  rpi.subpassCount := 1;
  rpi.pSubpasses := @sp;
  vkCreateRenderPass(dev, @rpi, nil, @rpass);

  FillChar(fbi, SizeOf(fbi), 0);
  fbi.sType := VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
  fbi.renderPass := rpass;
  fbi.attachmentCount := 1;
  fbi.pAttachments := @colView;
  fbi.width := SurfW; fbi.height := SurfH; fbi.layers := 1;
  vkCreateFramebuffer(dev, @fbi, nil, @fbuf);

  FillChar(bi, SizeOf(bi), 0);
  bi.sType := VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
  bi.size := SurfW * SurfH * 4;
  bi.usage := VK_BUFFER_USAGE_TRANSFER_DST_BIT;
  bi.sharingMode := VK_SHARING_MODE_EXCLUSIVE;
  vkCreateBuffer(dev, @bi, nil, @readBuf);
  vkGetBufferMemoryRequirements(dev, readBuf, @req);
  mai.allocationSize := req.size;
  mai.memoryTypeIndex := FindMem(req.memoryTypeBits,
    VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT or VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
  vkAllocateMemory(dev, @mai, nil, @readMem);
  vkBindBufferMemory(dev, readBuf, readMem, 0);

  FillChar(cpi, SizeOf(cpi), 0);
  cpi.sType := VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
  cpi.flags := VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
  cpi.queueFamilyIndex := qfam;
  vkCreateCommandPool(dev, @cpi, nil, @cmdPool);
  FillChar(cbai, SizeOf(cbai), 0);
  cbai.sType := VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
  cbai.commandPool := cmdPool;
  cbai.level := VK_COMMAND_BUFFER_LEVEL_PRIMARY;
  cbai.commandBufferCount := 1;
  vkAllocateCommandBuffers(dev, @cbai, @cmd);
end;

{ record and submit one frame: clear black, run the draw-list scene over it, copy
  the image into the readback buffer, then map it into the global pix }
procedure RunScene(scene: TSceneProc);
var
  bi: VkCommandBufferBeginInfo;
  clear: VkClearValue;
  rbi: VkRenderPassBeginInfo;
  bar: VkImageMemoryBarrier;
  region: VkBufferImageCopy;
  si: VkSubmitInfo;
  p: Pointer;
begin
  vkResetCommandBuffer(cmd, 0);
  FillChar(bi, SizeOf(bi), 0);
  bi.sType := VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
  bi.flags := VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
  vkBeginCommandBuffer(cmd, @bi);

  clear.color.float32[0] := 0; clear.color.float32[1] := 0;
  clear.color.float32[2] := 0; clear.color.float32[3] := 1.0;
  FillChar(rbi, SizeOf(rbi), 0);
  rbi.sType := VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO;
  rbi.renderPass := rpass;
  rbi.framebuffer := fbuf;
  rbi.renderArea.extent.width := SurfW;
  rbi.renderArea.extent.height := SurfH;
  rbi.clearValueCount := 1;
  rbi.pClearValues := @clear;
  vkCmdBeginRenderPass(cmd, @rbi, VK_SUBPASS_CONTENTS_INLINE);

  vk.SetTarget(cmd, SurfW, SurfH);
  cv.BeginFrame(SurfW, SurfH);
  scene();
  cv.EndFrame;

  vkCmdEndRenderPass(cmd);

  FillChar(bar, SizeOf(bar), 0);
  bar.sType := VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
  bar.srcAccessMask := VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
  bar.dstAccessMask := VK_ACCESS_TRANSFER_READ_BIT;
  bar.oldLayout := VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
  bar.newLayout := VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
  bar.srcQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  bar.dstQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  bar.image := colImg;
  bar.subresourceRange.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  bar.subresourceRange.levelCount := 1;
  bar.subresourceRange.layerCount := 1;
  vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
    VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nil, 0, nil, 1, @bar);

  FillChar(region, SizeOf(region), 0);
  region.imageSubresource.aspectMask := VK_IMAGE_ASPECT_COLOR_BIT;
  region.imageSubresource.layerCount := 1;
  region.imageExtent.width := SurfW;
  region.imageExtent.height := SurfH;
  region.imageExtent.depth := 1;
  vkCmdCopyImageToBuffer(cmd, colImg, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
    readBuf, 1, @region);

  vkEndCommandBuffer(cmd);
  FillChar(si, SizeOf(si), 0);
  si.sType := VK_STRUCTURE_TYPE_SUBMIT_INFO;
  si.commandBufferCount := 1;
  si.pCommandBuffers := @cmd;
  vkQueueSubmit(queue, 1, @si, 0);
  vkQueueWaitIdle(queue);

  p := nil;
  vkMapMemory(dev, readMem, 0, SurfW * SurfH * 4, 0, @p);
  pix := PByte(p);   { left mapped for the checks, unmapped by the next RunScene }
end;

function PixNear(x, y, r, g, b, tol: LongInt): Boolean;
var
  idx: LongInt;
begin
  idx := (y * SurfW + x) * 4;   { Vulkan image origin is top-left, R8G8B8A8 }
  PixNear := (Abs(LongInt(pix[idx]) - r) <= tol) and
             (Abs(LongInt(pix[idx + 1]) - g) <= tol) and
             (Abs(LongInt(pix[idx + 2]) - b) <= tol);
end;

procedure Done;
begin
  if pix <> nil then begin vkUnmapMemory(dev, readMem); pix := nil; end;
end;

{ ---- the scenes ---- }

procedure SceneQuad;
begin
  cv.DrawImage(Rect(0, 0, 64, 64), quad, Rect(0, 0, 2, 2), clWhite);
end;

procedure SceneTint;
begin
  cv.DrawImage(Rect(0, 0, 64, 64), solid, Rect(0, 0, 1, 1), cRed);
end;

procedure SceneMix;
begin
  cv.FillRect(Rect(0, 0, 64, 64), cGreen);
  cv.DrawNineSlice(Rect(16, 16, 48, 48), frame, m, clWhite);
  cv.FillRect(Rect(0, 0, 64, 4), cBlue);
end;

var
  ctx: TPgVkContext;
  x, y: LongInt;
begin
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);
  if not InitVulkan then begin
    WriteLn('no usable Vulkan device; skipping'); Halt(77);
  end;
  MakeColorTarget;

  ctx.PhysicalDevice := phys;
  ctx.Device := dev;
  ctx.Queue := queue;
  ctx.QueueFamily := qfam;
  ctx.RenderPass := rpass;
  vk := TVkBackend.Create(ctx);
  cv := TDrawListCanvas.Create(nil, vk);

  quad := TImage.Create(2, 2);
  quad.Filter := ifNearest;
  quad.Pixels[0] := cRed;  quad.Pixels[1] := cGreen;
  quad.Pixels[2] := cBlue; quad.Pixels[3] := cYellow;

  solid := TImage.Create(1, 1);
  solid.Filter := ifNearest;
  solid.Pixels[0] := clWhite;

  frame := TImage.Create(4, 4);
  frame.Filter := ifNearest;
  for y := 0 to 3 do
    for x := 0 to 3 do
      if (x = 0) or (x = 3) or (y = 0) or (y = 3) then
        frame.Pixels[y * 4 + x] := cRed
      else
        frame.Pixels[y * 4 + x] := cBlue;
  m.L := 1; m.T := 1; m.R := 1; m.B := 1;

  { a 2x2 image scaled up with nearest: each source pixel a 32x32 quadrant }
  RunScene(@SceneQuad);
  Check(PixNear(10, 10, 255, 0, 0, 8),   'the top-left quadrant is red');
  Check(PixNear(54, 10, 0, 255, 0, 8),   'the top-right quadrant is green');
  Check(PixNear(10, 54, 0, 0, 255, 8),   'the bottom-left quadrant is blue');
  Check(PixNear(54, 54, 255, 255, 0, 8), 'the bottom-right quadrant is yellow');
  Done;

  { a white image tinted red draws red }
  RunScene(@SceneTint);
  Check(PixNear(32, 32, 255, 0, 0, 8), 'an opaque-white image tinted red draws red');
  Done;

  { a coverage fill, a 9-slice image, then another coverage fill: the pipeline
    switches coverage -> image -> coverage within one frame }
  RunScene(@SceneMix);
  Check(PixNear(2, 30, 0, 255, 0, 8),  'the coverage fill around the image is green');
  Check(PixNear(16, 16, 255, 0, 0, 8), 'the 9-slice corner keeps the border');
  Check(PixNear(32, 32, 0, 0, 255, 8), 'the 9-slice centre stretches the interior');
  Check(PixNear(32, 2, 0, 0, 255, 8),  'the coverage fill after the image still draws');
  Done;

  { free the backend before the images: its destructor reads each image's
    Backend slot to release the image's Vulkan objects }
  cv.Free;
  vk.Free;
  quad.Free; solid.Free; frame.Free;

  vkDestroyCommandPool(dev, cmdPool, nil);
  vkDestroyBuffer(dev, readBuf, nil);
  vkFreeMemory(dev, readMem, nil);
  vkDestroyFramebuffer(dev, fbuf, nil);
  vkDestroyRenderPass(dev, rpass, nil);
  vkDestroyImageView(dev, colView, nil);
  vkDestroyImage(dev, colImg, nil);
  vkFreeMemory(dev, colMem, nil);
  vkDestroyDevice(dev, nil);
  vkDestroyInstance(inst, nil);

  if failures = 0 then WriteLn('all vkimage checks passed')
  else WriteLn(failures, ' vkimage check(s) failed');
  Halt(Ord(failures <> 0));
end.
