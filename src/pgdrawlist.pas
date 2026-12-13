{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgdrawlist;

{** The retained draw-list seam: record the GUI once, let any GPU driver replay it.

  The software path (pgcanvasmem) draws each primitive straight into a pixel
  buffer, which suits a CPU blitter and the native OS hosts. An explicit GPU API
  (Vulkan, Direct3D 12, Metal, and modern OpenGL too) wants the opposite: the
  whole frame gathered up first, then uploaded and drawn in a few batched calls,
  with no per-glyph texture and no state change mid-pass. This unit is that
  second seam.

  TDrawListCanvas is a TFontCanvas that records instead of rasterizing. Every
  FillRect, glyph, icon, and line becomes two triangles in one shared vertex
  buffer, indexed from one shared index buffer, split into a list of draw
  commands that break only where the clip rectangle changes. Glyph and icon
  coverage is packed into one single-channel (R8) atlas that carries a white
  texel, so a solid fill and a glyph run through the identical shader: the
  fragment colour is the vertex colour with its alpha scaled by the atlas
  coverage, and the white texel makes that scale 1 for a solid. There is no
  per-primitive texture bind and no branch in the shader.

  A backend is tiny. TPgDrawBackend has one method, RenderFrame, handed a
  TPgDrawData: the vertex, index, and command arrays, the atlas (with a version
  that only changes when the atlas content changed, so the backend re-uploads it
  rarely), and the surface size. A driver uploads the atlas on a version change,
  uploads the vertices and indices, sets one orthographic transform from the
  surface size, and for each command sets the scissor and draws its index range.
  That is the whole contract. See pgbackendgl for a worked ~150-line reference.

  Coordinates are PGUI surface pixels, origin top-left, the same space the widget
  tree lays out in. A command's Clip is a surface-pixel rectangle (right and
  bottom exclusive). Indices are 16-bit and relative to the command's BaseVertex,
  so a command addresses at most 65536 vertices; the recorder starts a fresh
  command before that limit, and every target supports a per-draw base-vertex
  offset (glDrawElementsBaseVertex, Vulkan vertexOffset, D3D12 BaseVertexLocation,
  Metal baseVertex), so there is no frame-wide vertex cap.

  The canvas borrows the face and the backend and frees neither. It owns its
  recorded arrays and its atlas. BeginFrame resets the arrays for a new frame but
  keeps the atlas, so glyphs pack once and stay. Codepoints at or above
  pgfontcanvas.GlyphCacheMax are not cached by the text layer; each draw of one
  re-packs it into the atlas, so a run heavy in such glyphs grows the atlas.
  Raise GlyphCacheMax for a UI in a script that needs it. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgfont, pgfontcanvas;

type
  {** One recorded vertex: a surface-pixel position, an atlas texture coordinate
    (0..1), and a straight (non-premultiplied) R8G8B8A8 colour. The layout is
    fixed and tightly packed so a backend can hand the array to the GPU as is:
    two floats, two floats, four bytes, 20 bytes in all. }
  TPgVertex = packed record
    X, Y:       Single;
    U, V:       Single;
    R, G, B, A: Byte;
  end;
  PPgVertex = ^TPgVertex;

  {** One draw command: a run of IdxCount indices starting at IdxOffset in the
    index array, each index relative to BaseVertex, all clipped to Clip (surface
    pixels, right and bottom exclusive). Commands share one vertex buffer, one
    index buffer, and one atlas, and differ only in clip and index range. }
  TPgDrawCmd = record
    Clip:       TRect;
    BaseVertex: LongInt;
    IdxOffset:  LongInt;
    IdxCount:   LongInt;
  end;
  PPgDrawCmd = ^TPgDrawCmd;

  {** A whole recorded frame, handed to a backend. The three arrays are owned by
    the canvas and valid until the next BeginFrame; a backend reads them within
    RenderFrame and does not keep the pointers. AtlasVersion changes only when
    the atlas pixels changed, so a backend compares it to the version it last
    uploaded and re-uploads only then. }
  TPgDrawData = record
    Verts:        PPgVertex;
    VertCount:    LongInt;
    Idx:          PWord;
    IdxCount:     LongInt;
    Cmds:         PPgDrawCmd;
    CmdCount:     LongInt;
    AtlasPixels:  PByte;       { AtlasW * AtlasH bytes, 8-bit coverage, row-major }
    AtlasW:       LongInt;
    AtlasH:       LongInt;
    AtlasVersion: LongInt;
    SurfW, SurfH: LongInt;
  end;

  {** The driver seam. A concrete backend replays one recorded frame onto its
    API. It is handed the frame in RenderFrame and owns nothing in it. See
    pgbackendgl for the reference implementation and the contract it meets. }
  TPgDrawBackend = class
  public
    procedure RenderFrame(const dd: TPgDrawData); virtual; abstract;
  end;

  { one packed glyph's position in the atlas, in pixels. Texture coordinates are
    derived at emit time against the current atlas size, so a later atlas growth
    (which changes the height a UV fraction divides by) does not stale them. }
  TPgSlot = record
    PX, PY, W, H: LongInt;
  end;

  TDrawListCanvas = class(TFontCanvas)
  private
    FBackend: TPgDrawBackend;
    FSurfW, FSurfH: LongInt;

    { recorded geometry, grown by doubling, reset each frame }
    FVerts:    array of TPgVertex;
    FVertCount: LongInt;
    FIdx:      array of Word;
    FIdxCount: LongInt;
    FCmds:     array of TPgDrawCmd;
    FCmdCount: LongInt;

    { the current clip and whether the open command still matches it }
    FClip:     TRect;
    FCmdOpen:  Boolean;

    { the R8 coverage atlas and its shelf packer }
    FAtlas:    array of Byte;
    FAtlasW, FAtlasH: LongInt;
    FAtlasVersion: LongInt;
    FShelfX, FShelfY, FShelfRowH: LongInt;

    { packed-glyph slots; Backend holds (slot index + 1). Slot 0 is the white
      texel every solid fill samples. }
    FSlots:    array of TPgSlot;
    FSlotCount: LongInt;

    procedure GrowAtlasTo(needH: LongInt);
    function  PackCoverage(w, h: LongInt; const cov: array of Byte): LongInt;
    procedure OpenCmd;
    procedure EmitSlot(x0, y0, x1, y1: Single; slot: LongInt; c: TColor);
  protected
    procedure DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor); override;
    procedure DoFreeGlyph(s: PGlyphSprite); override;
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    {** record through face and replay through backend. Frees neither; owns its
      recorded arrays and its atlas. }
    constructor Create(face: TFontFace; backend: TPgDrawBackend);

    procedure BeginFrame(surfW, surfH: LongInt); override;
    procedure EndFrame; override;
    procedure FillRect(const r: TRect; c: TColor); override;
  end;

implementation

const
  AtlasWidth   = 512;   { fixed atlas width; height grows as glyphs pack }
  AtlasStartH  = 128;
  MaxVtxPerCmd = 65536; { a 16-bit index addresses this many from BaseVertex }

{ ---- lifetime ---- }

constructor TDrawListCanvas.Create(face: TFontFace; backend: TPgDrawBackend);
var
  white: array[0..0] of Byte;
begin
  inherited Create(face);
  FBackend := backend;
  FAtlasW := AtlasWidth;
  FAtlasH := AtlasStartH;
  SetLength(FAtlas, FAtlasW * FAtlasH);   { zero-filled: fully transparent }
  FShelfX := 0; FShelfY := 0; FShelfRowH := 0;
  FAtlasVersion := 1;
  FSlotCount := 0;

  { reserve slot 0 as a 1x1 white texel for solid fills; a solid quad samples it
    so the one shader (vertex colour, alpha scaled by coverage) yields the flat
    colour, with no second shader and no texture switch. }
  white[0] := 255;
  PackCoverage(1, 1, white);
end;

{ ---- atlas packing ---- }

procedure TDrawListCanvas.GrowAtlasTo(needH: LongInt);
var
  newH, y: LongInt;
  old: array of Byte;
begin
  newH := FAtlasH;
  while newH < needH do newH := newH * 2;
  if newH = FAtlasH then exit;
  old := FAtlas;
  SetLength(FAtlas, FAtlasW * newH);
  FillChar(FAtlas[0], FAtlasW * newH, 0);
  for y := 0 to FAtlasH - 1 do
    Move(old[y * FAtlasW], FAtlas[y * FAtlasW], FAtlasW);
  FAtlasH := newH;
end;

{ pack a w by h coverage block into the atlas, return its slot index. A one-pixel
  gap after each block keeps a neighbour's coverage from bleeding under linear
  sampling. }
function TDrawListCanvas.PackCoverage(w, h: LongInt; const cov: array of Byte): LongInt;
var
  row, px, py: LongInt;
begin
  if w > FAtlasW then w := FAtlasW;
  if FShelfX + w > FAtlasW then begin
    FShelfX := 0;
    FShelfY := FShelfY + FShelfRowH + 1;
    FShelfRowH := 0;
  end;
  if FShelfY + h > FAtlasH then GrowAtlasTo(FShelfY + h);
  px := FShelfX;
  py := FShelfY;
  for row := 0 to h - 1 do
    Move(cov[row * w], FAtlas[(py + row) * FAtlasW + px], w);
  if h > FShelfRowH then FShelfRowH := h;
  FShelfX := FShelfX + w + 1;
  Inc(FAtlasVersion);

  if FSlotCount >= Length(FSlots) then
    SetLength(FSlots, (FSlotCount + 8) * 2);
  FSlots[FSlotCount].PX := px;
  FSlots[FSlotCount].PY := py;
  FSlots[FSlotCount].W := w;
  FSlots[FSlotCount].H := h;
  PackCoverage := FSlotCount;
  Inc(FSlotCount);
end;

{ ---- geometry recording ---- }

procedure TDrawListCanvas.OpenCmd;
begin
  if FCmdCount >= Length(FCmds) then
    SetLength(FCmds, (FCmdCount + 8) * 2);
  FCmds[FCmdCount].Clip := FClip;
  FCmds[FCmdCount].BaseVertex := FVertCount;
  FCmds[FCmdCount].IdxOffset := FIdxCount;
  FCmds[FCmdCount].IdxCount := 0;
  Inc(FCmdCount);
  FCmdOpen := True;
end;

procedure TDrawListCanvas.EmitSlot(x0, y0, x1, y1: Single; slot: LongInt; c: TColor);
var
  base, local: LongInt;
  rr, gg, bb, aa: Byte;
  u0, v0, u1, v1: Single;

  procedure PutVertex(x, y, u, v: Single);
  begin
    if FVertCount >= Length(FVerts) then
      SetLength(FVerts, (FVertCount + 64) * 2);
    FVerts[FVertCount].X := x; FVerts[FVertCount].Y := y;
    FVerts[FVertCount].U := u; FVerts[FVertCount].V := v;
    FVerts[FVertCount].R := rr; FVerts[FVertCount].G := gg;
    FVerts[FVertCount].B := bb; FVerts[FVertCount].A := aa;
    Inc(FVertCount);
  end;

  procedure PutIndex(i: Word);
  begin
    if FIdxCount >= Length(FIdx) then
      SetLength(FIdx, (FIdxCount + 96) * 2);
    FIdx[FIdxCount] := i;
    Inc(FIdxCount);
    Inc(FCmds[FCmdCount - 1].IdxCount);
  end;

begin
  rr := (c shr 16) and $FF;
  gg := (c shr 8) and $FF;
  bb := c and $FF;
  aa := (c shr 24) and $FF;

  { texture coordinates from the slot's pixel rect against the current atlas
    size, inset half a texel so NEAREST sampling stays inside the slot and never
    reaches the one-pixel gap. For the 1x1 white texel this collapses to its
    centre, so a solid fill samples pure white. }
  u0 := (FSlots[slot].PX + 0.5) / FAtlasW;
  v0 := (FSlots[slot].PY + 0.5) / FAtlasH;
  u1 := (FSlots[slot].PX + FSlots[slot].W - 0.5) / FAtlasW;
  v1 := (FSlots[slot].PY + FSlots[slot].H - 0.5) / FAtlasH;

  { open a command on a clip change, or before a 16-bit index would overflow the
    current command's base vertex }
  if (not FCmdOpen) or
     (FVertCount - FCmds[FCmdCount - 1].BaseVertex + 4 > MaxVtxPerCmd) then
    OpenCmd;

  base := FCmds[FCmdCount - 1].BaseVertex;
  local := FVertCount - base;   { index of the first vertex within this command }
  PutVertex(x0, y0, u0, v0);
  PutVertex(x1, y0, u1, v0);
  PutVertex(x1, y1, u1, v1);
  PutVertex(x0, y1, u0, v1);
  PutIndex(local + 0); PutIndex(local + 1); PutIndex(local + 2);
  PutIndex(local + 0); PutIndex(local + 2); PutIndex(local + 3);
end;

{ ---- canvas overrides ---- }

procedure TDrawListCanvas.FillRect(const r: TRect; c: TColor);
begin
  if (r.Right <= r.Left) or (r.Bottom <= r.Top) then exit;
  EmitSlot(r.Left, r.Top, r.Right, r.Bottom, 0, c);   { slot 0: the white texel }
end;

procedure TDrawListCanvas.DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor);
var
  slot: LongInt;
begin
  if (s^.W <= 0) or (s^.H <= 0) or (Length(s^.Cov) = 0) then exit;
  if s^.Backend = nil then begin
    slot := PackCoverage(s^.W, s^.H, s^.Cov);
    s^.Backend := Pointer(PtrUint(slot) + 1);
  end else
    slot := LongInt(PtrUint(s^.Backend) - 1);
  EmitSlot(dstX, dstY, dstX + s^.W, dstY + s^.H, slot, ink);
end;

procedure TDrawListCanvas.DoFreeGlyph(s: PGlyphSprite);
begin
  { the atlas keeps every packed glyph for the canvas's life, so nothing to free
    per glyph. s^.Backend is cleared only to mark a cached glyph unpacked again. }
  s^.Backend := nil;
end;

procedure TDrawListCanvas.DoApplyClip(const r: TRect);
begin
  FClip := r;
  FCmdOpen := False;   { force a new command with the new clip }
end;

procedure TDrawListCanvas.DoDisableClip;
begin
  FClip := Rect(0, 0, FSurfW, FSurfH);
  FCmdOpen := False;
end;

{ ---- frame ---- }

procedure TDrawListCanvas.BeginFrame(surfW, surfH: LongInt);
begin
  FSurfW := surfW;
  FSurfH := surfH;
  FVertCount := 0;
  FIdxCount := 0;
  FCmdCount := 0;
  FCmdOpen := False;
  FClip := Rect(0, 0, surfW, surfH);
end;

procedure TDrawListCanvas.EndFrame;
var
  dd: TPgDrawData;
begin
  if FBackend = nil then exit;
  FillChar(dd, SizeOf(dd), 0);
  if FVertCount > 0 then dd.Verts := @FVerts[0];
  dd.VertCount := FVertCount;
  if FIdxCount > 0 then dd.Idx := @FIdx[0];
  dd.IdxCount := FIdxCount;
  if FCmdCount > 0 then dd.Cmds := @FCmds[0];
  dd.CmdCount := FCmdCount;
  dd.AtlasPixels := @FAtlas[0];
  dd.AtlasW := FAtlasW;
  dd.AtlasH := FAtlasH;
  dd.AtlasVersion := FAtlasVersion;
  dd.SurfW := FSurfW;
  dd.SurfH := FSurfH;
  FBackend.RenderFrame(dd);
end;

end.
