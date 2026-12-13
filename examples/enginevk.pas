{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program enginevk;

{** Driving PGUI through a Vulkan device, the second backend on the draw-list seam.

  Where enginedemo renders the GUI into a CPU buffer and enginegl renders it with
  OpenGL, this renders it with Vulkan, to prove the retained seam (pgdrawlist)
  carries to an explicit API with no change to PGUI itself. It is headless: it
  owns a Vulkan instance, device, and queue, renders one frame into an offscreen
  colour image through TVkBackend (pgbackendvk), reads the image back, and writes
  build/enginevk.ppm. A real engine would hand the backend its own device and the
  swapchain image it is drawing into instead.

  The frame is the engine's: the program records its own command buffer, begins
  its own render pass (clearing to a workspace colour that stands in for the 3D
  scene), tells the backend which command buffer and size to draw into with
  SetTarget, then drives the GUI through the pgembed facade. The GUI's windows
  record over the cleared scene in the same pass. The backend uploads its glyph
  atlas as a separate transfer before these draws, so no copy runs inside the
  render pass.

  No window and no SDL: Vulkan needs neither to render offscreen. Run it with
  `make run-enginevk`, or under the headless software driver for a deterministic
  check (see the enginevk target and `make check`). Pass `--theme system7|winxp`
  to choose the look. Exit 77 means the machine has no usable Vulkan device, a
  skip, matching the other backend tests. }

{$mode objfpc}{$H+}
{$pointermath on}

uses
  ctypes, Math, SysUtils,
  pgcanvas, pgdrawlist, pgbackendvk, pgvulkan,
  pgfont, pgfontembed, pgfontfind,
  pghost, pgwm, pghostembed, pgtheme, pgui, pgapp, pginput, pgembed;

const
  SurfW = 640;
  SurfH = 400;

var
  inst:   VkHandle = 0;
  phys:   VkHandle = 0;
  dev:    VkHandle = 0;
  queue:  VkHandle = 0;
  qfam:   LongWord = 0;
  rpass:  VkHandle = 0;
  memProps: VkPhysicalDeviceMemoryProperties;

  colImg, colMem, colView, fbuf: VkHandle;
  readBuf, readMem: VkHandle;
  cmdPool, cmd: VkHandle;

  face:  TFontFace;
  vk:    TVkBackend;
  cv:    TDrawListCanvas;
  theme: TTheme;
  ui:    TEmbeddedUI;
  clicks: LongInt = 0;
  countLabel: TLabel = nil;

procedure OnBump(sender: TWidget);
begin
  Inc(clicks);
  if countLabel <> nil then
    countLabel.Caption := 'Clicks: ' + IntToStr(clicks);
end;

procedure Die(const msg: String; code: LongInt);
begin
  WriteLn(StdErr, 'enginevk: ', msg);
  Halt(code);
end;

function FindMem(typeBits, props: LongWord): LongWord;
var
  i: LongWord;
begin
  for i := 0 to memProps.memoryTypeCount - 1 do
    if ((typeBits and (1 shl i)) <> 0) and
       ((memProps.memoryTypes[i].propertyFlags and props) = props) then begin
      FindMem := i;
      exit;
    end;
  FindMem := 0;
end;

{ ---- Vulkan setup ---- }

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
  props: VkPhysicalDeviceProperties;
begin
  InitVulkan := False;
  if not PgLoadVulkan then exit;

  FillChar(ai, SizeOf(ai), 0);
  ai.sType := VK_STRUCTURE_TYPE_APPLICATION_INFO;
  ai.pApplicationName := 'enginevk';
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

  { pick the first device with a graphics queue family }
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

  vkGetPhysicalDeviceProperties(phys, @props);
  WriteLn('enginevk: device ', PAnsiChar(@props.deviceName[0]));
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
  { the offscreen colour image, R8G8B8A8 for a straightforward readback }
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

  { render pass: clear the colour attachment, store it, leave it in
    COLOR_ATTACHMENT_OPTIMAL (an explicit barrier moves it to TRANSFER_SRC) }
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

  { host-visible buffer to read the rendered image back into }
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

  { a command pool and one primary command buffer for the frame }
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

{ record and submit one frame: clear to the workspace colour, draw the GUI over
  it, then copy the image into the readback buffer }
procedure RenderFrame;
var
  bi: VkCommandBufferBeginInfo;
  clear: VkClearValue;
  rbi: VkRenderPassBeginInfo;
  bar: VkImageMemoryBarrier;
  region: VkBufferImageCopy;
  si: VkSubmitInfo;
begin
  vkResetCommandBuffer(cmd, 0);
  FillChar(bi, SizeOf(bi), 0);
  bi.sType := VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
  bi.flags := VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
  vkBeginCommandBuffer(cmd, @bi);

  clear.color.float32[0] := 0.16;   { the workspace, standing in for the scene }
  clear.color.float32[1] := 0.18;
  clear.color.float32[2] := 0.22;
  clear.color.float32[3] := 1.0;
  FillChar(rbi, SizeOf(rbi), 0);
  rbi.sType := VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO;
  rbi.renderPass := rpass;
  rbi.framebuffer := fbuf;
  rbi.renderArea.extent.width := SurfW;
  rbi.renderArea.extent.height := SurfH;
  rbi.clearValueCount := 1;
  rbi.pClearValues := @clear;
  vkCmdBeginRenderPass(cmd, @rbi, VK_SUBPASS_CONTENTS_INLINE);

  { the engine's own scene would draw here, before the GUI }
  vk.SetTarget(cmd, SurfW, SurfH);
  ui.PaintOver;

  vkCmdEndRenderPass(cmd);

  { colour attachment -> transfer source, syncing the colour writes to the copy }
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
end;

procedure WriteShot(const path: String);
var
  f: file;
  hdr: AnsiString;
  p: Pointer;
  pix: PByte;
  rgb: array[0..2] of Byte;
  x, y, src: LongInt;
begin
  p := nil;
  vkMapMemory(dev, readMem, 0, SurfW * SurfH * 4, 0, @p);
  pix := PByte(p);
  Assign(f, path);
  Rewrite(f, 1);
  hdr := 'P6'#10 + IntToStr(SurfW) + ' ' + IntToStr(SurfH) + #10 + '255'#10;
  BlockWrite(f, hdr[1], Length(hdr));
  { R8G8B8A8 rows, top-to-bottom already (Vulkan image origin is top-left) }
  for y := 0 to SurfH - 1 do
    for x := 0 to SurfW - 1 do begin
      src := (y * SurfW + x) * 4;
      rgb[0] := pix[src];
      rgb[1] := pix[src + 1];
      rgb[2] := pix[src + 2];
      BlockWrite(f, rgb[0], 3);
    end;
  Close(f);
  vkUnmapMemory(dev, readMem);
  WriteLn('wrote ', path, ' (', clicks, ' click registered)');
end;

var
  themeName: String;
  fontPath: String;
  i: LongInt;
  ctx: TPgVkContext;
  w: TWindow;
  colBox: TBox;
  btn: TButton;
  id: TPgWindowId;
  bnd, r: TRect;
  cx, cy: LongInt;
begin
  themeName := 'system7';
  i := 1;
  while i <= ParamCount do begin
    if (ParamStr(i) = '--theme') and (i < ParamCount) then begin
      Inc(i); themeName := ParamStr(i);
    end;
    Inc(i);
  end;

  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);

  if not InitVulkan then Die('no usable Vulkan device', 77);
  MakeColorTarget;

  fontPath := PgFindFont('');
  if fontPath = '' then Die('no font found', 77);

  face := TFontFace.CreateFromFile(fontPath, 15);
  ctx.PhysicalDevice := phys;
  ctx.Device := dev;
  ctx.Queue := queue;
  ctx.QueueFamily := qfam;
  ctx.RenderPass := rpass;
  vk := TVkBackend.Create(ctx);
  cv := TDrawListCanvas.Create(face, vk);
  theme := PgMakeTheme(themeName);
  ui := TEmbeddedUI.Create(cv, theme, SurfW, SurfH);

  w := ui.App.NewWindow('About', [wfClose, wfDrag], 260, 110);
  colBox := TBox.Create(w.Content, bdColumn);
  colBox.AlignFill := True; colBox.Pad := 12; colBox.Gap := 4;
  TLabel.Create(colBox, 'PGUI drawn through Vulkan,', 0, 0);
  TLabel.Create(colBox, 'the same draw list the GL', 0, 0);
  TLabel.Create(colBox, 'and buffer backends replay.', 0, 0);
  ui.Host.SetWindowPosition(ui.App.HostId(w), 36, 36);

  w := ui.App.NewWindow('Counter', [wfClose, wfDrag, wfGrow, wfMinimize], 200, 120);
  colBox := TBox.Create(w.Content, bdColumn);
  colBox.AlignFill := True; colBox.Pad := 16; colBox.Gap := 12; colBox.Align := baCenter;
  countLabel := TLabel.Create(colBox, 'Clicks: 0', 0, 0);
  btn := TButton.Create(colBox, 'Bump', 0, 0, 80, 30);
  btn.SetPreferred(80, 30);
  btn.OnClick := @OnBump;
  id := ui.App.HostId(w);
  ui.Host.SetWindowPosition(id, 360, 150);

  { lay the windows out, land a click on the button, and capture the frame }
  RenderFrame;
  r := btn.AbsRect;
  if ui.Host.Wm.GetBounds(id, bnd) then begin
    cx := bnd.Left + (r.Left + r.Right) div 2;
    cy := bnd.Top + (r.Top + r.Bottom) div 2;
    ui.Feed(PgMouseDownEv(cx, cy, 0));
    ui.Feed(PgMouseUpEv(cx, cy, 0));
    ui.Pump;
  end;
  RenderFrame;
  WriteShot('build/enginevk.ppm');

  vkDeviceWaitIdle(dev);
  ui.Free;
  theme.Free;
  cv.Free;
  vk.Free;
  face.Free;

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
end.
