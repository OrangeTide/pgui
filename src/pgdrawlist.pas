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

  The atlas is bounded. It is a stack of fixed-height pages (bands). A glyph
  shelf-packs into the current page; a full page moves to the next. The atlas
  grows a page at a time up to a soft cap, then recycles the least-recently-used
  page: that page is cleared, its generation bumped, and it is packed afresh. A
  cached glyph records the page, slot, and generation it was packed under, and on
  the next draw it is still resident only if the page's generation still matches;
  otherwise it re-packs from the coverage the text layer hands over. So a run
  heavy in distinct glyphs (CJK, dynamic text) keeps the atlas bounded instead of
  growing without end, at the cost of re-packing the glyphs a frame cannot keep
  resident. The bookkeeping is per page, not per glyph: a page carries a
  generation and a last-used frame, and eviction clears a whole page. Page 0,
  which holds the white texel every solid fill samples, is pinned and never
  evicts. Glyphs taller than one page (a font larger than the page height) are
  the one unsupported case and pack clamped.

  The canvas borrows the face and the backend and frees neither. It owns its
  recorded arrays and its atlas. BeginFrame resets the arrays for a new frame but
  keeps the atlas. }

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
    pixels, right and bottom exclusive). Commands share one vertex buffer and one
    index buffer. Img is nil for the common path, where the quads sample the
    coverage atlas (solids and glyphs) and the vertex colour tints them; when Img
    is set, the command's quads instead sample that image's own texture and the
    vertex colour is a per-channel tint. A command breaks on a change of clip, of
    Img, or at the 16-bit index limit. }
  TPgDrawCmd = record
    Clip:       TRect;
    BaseVertex: LongInt;
    IdxOffset:  LongInt;
    IdxCount:   LongInt;
    Img:        TImage;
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

  { one atlas page: a fixed-height band and the shelf cursor packing into it. Gen
    is bumped each time the page is recycled, so a glyph that recorded an older
    generation knows it was evicted. LastFrame is the frame index the page was
    last drawn from, for least-recently-used eviction. }
  TPgPage = record
    Y:         LongInt;        { band top, atlas pixels }
    Gen:       LongWord;
    LastFrame: LongWord;
    CurX, CurY, RowH: LongInt; { shelf cursor, relative to the band top }
    Pinned:    Boolean;        { page 0 (the white texel) never evicts }
    Slots:     array of TPgSlot;
    SlotCount: LongInt;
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
    FCurImg:   TImage;   { the image the open command samples, nil for the atlas }

    { the R8 coverage atlas, its pages, and the frame clock for LRU }
    FAtlas:    array of Byte;
    FAtlasW, FAtlasH: LongInt;
    FAtlasVersion: LongInt;
    FPages:    array of TPgPage;
    FPageCount: LongInt;
    FFillPage: LongInt;
    FFrame:    LongWord;
    FWhite:    TPgSlot;         { the 1x1 white texel, in pinned page 0 }

    procedure GrowAtlasPixels(toH: LongInt);
    function  NewPage: LongInt;
    procedure RecyclePage(p: LongInt);
    function  PickVictim: LongInt;
    function  AcquirePage: LongInt;
    function  FitsInPage(p, w, h: LongInt): Boolean;
    function  PackInto(p, w, h: LongInt; const cov: array of Byte): LongInt;
    procedure PackGlyph(w, h: LongInt; const cov: array of Byte;
                out page, local: LongInt);
    procedure OpenCmd;
    procedure EmitQuad(x0, y0, x1, y1, u0, v0, u1, v1: Single; c: TColor;
                       img: TImage);
    procedure EmitSlot(x0, y0, x1, y1: Single; const sl: TPgSlot; c: TColor);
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
    procedure DrawImage(const dst: TRect; img: TImage; const src: TRect;
                        tint: TColor); override;
  end;

implementation

const
  AtlasWidth   = 512;   { fixed atlas width; height grows a page at a time }
  PageHeight   = 128;   { one page's band height; holds many shelf rows }
  SoftCapPages = 16;    { grow to this many pages before evicting (2048 px tall) }
  MaxVtxPerCmd = 65536; { a 16-bit index addresses this many from BaseVertex }

  { glyph handle packed into PGlyphSprite.Backend: page, slot, and the page
    generation it was packed under. Page and slot are generous for a 512-wide,
    paged atlas; the generation takes the rest of a pointer word. }
  HPageBits  = 10;
  HLocalBits = 12;
  HPageMask  = (1 shl HPageBits) - 1;
  HLocalMask = (1 shl HLocalBits) - 1;
  HGenShift  = HPageBits + HLocalBits;

function EncodeHandle(page, local: LongInt; gen: LongWord): Pointer;
begin
  EncodeHandle := Pointer(
    (PtrUint(page) and HPageMask) or
    ((PtrUint(local) and HLocalMask) shl HPageBits) or
    (PtrUint(gen) shl HGenShift));
end;

procedure DecodeHandle(h: Pointer; out page, local: LongInt; out gen: LongWord);
begin
  page  := LongInt(PtrUint(h) and HPageMask);
  local := LongInt((PtrUint(h) shr HPageBits) and HLocalMask);
  gen   := LongWord(PtrUint(h) shr HGenShift);
end;

{ ---- lifetime ---- }

constructor TDrawListCanvas.Create(face: TFontFace; backend: TPgDrawBackend);
var
  white: array[0..0] of Byte;
  p, li: LongInt;
begin
  inherited Create(face);
  FBackend := backend;
  FAtlasW := AtlasWidth;
  FAtlasH := 0;
  FAtlasVersion := 1;
  FPageCount := 0;
  FFillPage := 0;
  FFrame := 0;

  { page 0 is pinned and holds the 1x1 white texel at its top-left. A solid quad
    samples the texel so the one shader (vertex colour, alpha scaled by coverage)
    yields the flat colour, with no second shader and no texture switch. }
  p := NewPage;
  FPages[p].Pinned := True;
  white[0] := 255;
  li := PackInto(p, 1, 1, white);
  FWhite := FPages[p].Slots[li];
end;

{ ---- atlas pages ---- }

{ grow the atlas pixel buffer to at least toH rows, preserving what is packed. }
procedure TDrawListCanvas.GrowAtlasPixels(toH: LongInt);
var
  old: array of Byte;
  y: LongInt;
begin
  if toH <= FAtlasH then exit;
  old := FAtlas;
  SetLength(FAtlas, FAtlasW * toH);
  FillChar(FAtlas[0], FAtlasW * toH, 0);
  for y := 0 to FAtlasH - 1 do
    Move(old[y * FAtlasW], FAtlas[y * FAtlasW], FAtlasW);
  FAtlasH := toH;
  Inc(FAtlasVersion);
end;

{ append a fresh page below the last one and return its index. }
function TDrawListCanvas.NewPage: LongInt;
var
  idx: LongInt;
begin
  idx := FPageCount;
  GrowAtlasPixels((idx + 1) * PageHeight);
  if idx >= Length(FPages) then SetLength(FPages, idx + 8);
  FPages[idx].Y := idx * PageHeight;
  FPages[idx].Gen := 1;
  FPages[idx].LastFrame := 0;
  FPages[idx].CurX := 0;
  FPages[idx].CurY := 0;
  FPages[idx].RowH := 0;
  FPages[idx].Pinned := False;
  FPages[idx].SlotCount := 0;
  Inc(FPageCount);
  NewPage := idx;
end;

{ clear a page's band, drop its slots, and bump its generation so every glyph
  that was packed there re-packs on its next draw. }
procedure TDrawListCanvas.RecyclePage(p: LongInt);
var
  row: LongInt;
begin
  for row := 0 to PageHeight - 1 do
    FillChar(FAtlas[(FPages[p].Y + row) * FAtlasW], FAtlasW, 0);
  Inc(FPages[p].Gen);
  FPages[p].CurX := 0;
  FPages[p].CurY := 0;
  FPages[p].RowH := 0;
  FPages[p].SlotCount := 0;
  Inc(FAtlasVersion);
end;

{ the least-recently-used page not pinned and not already drawn from this frame,
  or -1 if every page is pinned or in use this frame. }
function TDrawListCanvas.PickVictim: LongInt;
var
  i, best: LongInt;
begin
  best := -1;
  for i := 0 to FPageCount - 1 do
    if (not FPages[i].Pinned) and (FPages[i].LastFrame <> FFrame) then
      if (best < 0) or (FPages[i].LastFrame < FPages[best].LastFrame) then
        best := i;
  PickVictim := best;
end;

{ a page to pack a new glyph into: grow while under the soft cap, else recycle
  the LRU page. If every page is busy this frame, grow past the cap rather than
  evict a page this frame still needs. }
function TDrawListCanvas.AcquirePage: LongInt;
var
  v: LongInt;
begin
  if FPageCount < SoftCapPages then begin
    AcquirePage := NewPage;
    exit;
  end;
  v := PickVictim;
  if v < 0 then begin
    AcquirePage := NewPage;
    exit;
  end;
  RecyclePage(v);
  AcquirePage := v;
end;

{ would a w by h block fit in page p, counting a wrap to the next shelf row? }
function TDrawListCanvas.FitsInPage(p, w, h: LongInt): Boolean;
var
  x, y, rh: LongInt;
begin
  x := FPages[p].CurX;
  y := FPages[p].CurY;
  rh := FPages[p].RowH;
  if x + w > FAtlasW then begin
    y := y + rh + 1;
  end;
  FitsInPage := (y + h <= PageHeight);
end;

{ pack a w by h coverage block into page p and return its slot index within the
  page. A one-pixel gap after each block keeps a neighbour's coverage from
  bleeding under sampling. }
function TDrawListCanvas.PackInto(p, w, h: LongInt;
  const cov: array of Byte): LongInt;
var
  row, px, py, li: LongInt;
begin
  if w > FAtlasW then w := FAtlasW;
  if h > PageHeight then h := PageHeight;   { oversized glyph: clamp, see header }
  if FPages[p].CurX + w > FAtlasW then begin
    FPages[p].CurX := 0;
    FPages[p].CurY := FPages[p].CurY + FPages[p].RowH + 1;
    FPages[p].RowH := 0;
  end;
  px := FPages[p].CurX;
  py := FPages[p].Y + FPages[p].CurY;
  for row := 0 to h - 1 do
    Move(cov[row * w], FAtlas[(py + row) * FAtlasW + px], w);
  if h > FPages[p].RowH then FPages[p].RowH := h;
  FPages[p].CurX := FPages[p].CurX + w + 1;
  Inc(FAtlasVersion);

  li := FPages[p].SlotCount;
  if li >= Length(FPages[p].Slots) then
    SetLength(FPages[p].Slots, (li + 8) * 2);
  FPages[p].Slots[li].PX := px;
  FPages[p].Slots[li].PY := py;
  FPages[p].Slots[li].W := w;
  FPages[p].Slots[li].H := h;
  Inc(FPages[p].SlotCount);
  PackInto := li;
end;

{ pack a glyph into a live page, returning its page and slot. Touches the page
  so the frame's own glyphs are never the eviction victim. }
procedure TDrawListCanvas.PackGlyph(w, h: LongInt; const cov: array of Byte;
  out page, local: LongInt);
var
  p: LongInt;
begin
  p := FFillPage;
  if (p >= FPageCount) or (not FitsInPage(p, w, h)) then begin
    p := AcquirePage;
    FFillPage := p;
  end;
  local := PackInto(p, w, h, cov);
  page := p;
  FPages[p].LastFrame := FFrame;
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
  FCmds[FCmdCount].Img := FCurImg;
  Inc(FCmdCount);
  FCmdOpen := True;
end;

{ record one quad: the two triangles of the rect (x0,y0)-(x1,y1) with texture
  coordinates (u0,v0)-(u1,v1) and the flat colour c. img selects the sampler: nil
  for the coverage atlas, an image for its own texture. The quad opens a new
  command on a change of clip (FCmdOpen cleared), a change of image, or a 16-bit
  index overflow. }
procedure TDrawListCanvas.EmitQuad(x0, y0, x1, y1, u0, v0, u1, v1: Single;
  c: TColor; img: TImage);
var
  base, local: LongInt;
  rr, gg, bb, aa: Byte;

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

  if (not FCmdOpen) or (FCurImg <> img) or
     (FVertCount - FCmds[FCmdCount - 1].BaseVertex + 4 > MaxVtxPerCmd) then begin
    FCurImg := img;
    OpenCmd;
  end;

  base := FCmds[FCmdCount - 1].BaseVertex;
  local := FVertCount - base;   { index of the first vertex within this command }
  PutVertex(x0, y0, u0, v0);
  PutVertex(x1, y0, u1, v0);
  PutVertex(x1, y1, u1, v1);
  PutVertex(x0, y1, u0, v1);
  PutIndex(local + 0); PutIndex(local + 1); PutIndex(local + 2);
  PutIndex(local + 0); PutIndex(local + 2); PutIndex(local + 3);
end;

procedure TDrawListCanvas.EmitSlot(x0, y0, x1, y1: Single; const sl: TPgSlot;
  c: TColor);
var
  u0, v0, u1, v1: Single;
begin
  { texture coordinates from the slot's pixel rect against the current atlas
    size, inset half a texel so NEAREST sampling stays inside the slot and never
    reaches the one-pixel gap. For the 1x1 white texel this collapses to its
    centre, so a solid fill samples pure white. }
  u0 := (sl.PX + 0.5) / FAtlasW;
  v0 := (sl.PY + 0.5) / FAtlasH;
  u1 := (sl.PX + sl.W - 0.5) / FAtlasW;
  v1 := (sl.PY + sl.H - 0.5) / FAtlasH;
  EmitQuad(x0, y0, x1, y1, u0, v0, u1, v1, c, nil);
end;

{ ---- canvas overrides ---- }

procedure TDrawListCanvas.FillRect(const r: TRect; c: TColor);
begin
  if (r.Right <= r.Left) or (r.Bottom <= r.Top) then exit;
  EmitSlot(r.Left, r.Top, r.Right, r.Bottom, FWhite, c);   { the white texel }
end;

procedure TDrawListCanvas.DrawImage(const dst: TRect; img: TImage;
  const src: TRect; tint: TColor);
var
  u0, v0, u1, v1: Single;
begin
  if img = nil then exit;
  if (img.W <= 0) or (img.H <= 0) then exit;
  if (dst.Right <= dst.Left) or (dst.Bottom <= dst.Top) then exit;
  { texture coordinates are the src sub-rect as a fraction of the image size; the
    backend samples the image's own texture, so the atlas is not touched }
  u0 := src.Left / img.W;  v0 := src.Top / img.H;
  u1 := src.Right / img.W; v1 := src.Bottom / img.H;
  EmitQuad(dst.Left, dst.Top, dst.Right, dst.Bottom, u0, v0, u1, v1, tint, img);
end;

procedure TDrawListCanvas.DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor);
var
  page, local: LongInt;
  gen: LongWord;
begin
  if (s^.W <= 0) or (s^.H <= 0) or (Length(s^.Cov) = 0) then exit;
  if s^.Backend <> nil then begin
    DecodeHandle(s^.Backend, page, local, gen);
    if (page < FPageCount) and (FPages[page].Gen = gen) and
       (local < FPages[page].SlotCount) then begin
      FPages[page].LastFrame := FFrame;
      EmitSlot(dstX, dstY, dstX + s^.W, dstY + s^.H,
        FPages[page].Slots[local], ink);
      exit;
    end;
    { the glyph's page was recycled since; fall through and re-pack it. }
  end;
  PackGlyph(s^.W, s^.H, s^.Cov, page, local);
  s^.Backend := EncodeHandle(page, local, FPages[page].Gen);
  EmitSlot(dstX, dstY, dstX + s^.W, dstY + s^.H, FPages[page].Slots[local], ink);
end;

procedure TDrawListCanvas.DoFreeGlyph(s: PGlyphSprite);
begin
  { nothing to free per glyph: a glyph's atlas space is reclaimed only when its
    whole page is recycled. Clearing Backend marks a cached glyph unpacked, so
    its next draw re-packs it. }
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
  FCurImg := nil;
  FClip := Rect(0, 0, surfW, surfH);
  Inc(FFrame);   { the LRU clock: pages drawn this frame are not evictable }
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
