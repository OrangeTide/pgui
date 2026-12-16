{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgcanvas;

{** The drawing seam.

  TCanvas is the one surface the widget tree and the theme draw through. It
  knows nothing about the renderer. A backend provides a concrete canvas, such
  as the SDL renderer canvas in pgcanvassdl. The widget tree and the theme name
  only this unit, so they port to any backend unchanged.

  Geometry is integer and pixel-exact. A TRect runs from Left to Right and Top
  to Bottom, with the right and bottom edges exclusive, so FillRect(r) covers
  RectW(r) by RectH(r) pixels. Colours are packed $AARRGGBB. }

{$mode objfpc}{$H+}

interface

type
  TColor = LongWord;   { $AARRGGBB }

  {** A text role: which font a piece of text is drawn in. A canvas maps each
    role to a face; a role with no face falls back to frBody, so a one-font setup
    behaves as if roles did not exist. The theme and the widgets name a role
    rather than a face, so a program swaps, say, the heading font once without
    touching either. frBody is the readable default for data and entry text;
    frTitle is the window title bar; frHeading is section and group captions;
    frLabel is control labels; frMono is fixed-pitch text such as code. }
  TFontRole = (frBody, frLabel, frHeading, frTitle, frMono);

  TPoint = record
    X, Y: LongInt;
  end;

  TRect = record
    Left, Top, Right, Bottom: LongInt;
  end;

  {** how an image samples when it is drawn scaled: nearest-neighbour keeps hard
    pixel edges, linear smooths them. A 9-slice panel usually wants linear on its
    stretched edges and centre. }
  TImageFilter = (ifNearest, ifLinear);

  {** A full-colour image the canvas can draw. Pixels is W*H straight-alpha
    $AARRGGBB, row-major, the same layout a pixel of the software canvas has. The
    caller owns the image and frees it; the canvas borrows it, the way it borrows
    a font face. Backend is a scratch slot the active backend owns: nil until the
    backend builds a cached handle (a GPU texture, say), which the backend
    releases when it is destroyed. One image is bound to one backend at a time, so
    an app that uses a single backend, the usual case, needs no more. }
  TImage = class
  public
    W, H:    LongInt;
    Pixels:  array of LongWord;
    Filter:  TImageFilter;
    Backend: Pointer;
    {** an image aw by ah pixels, its buffer allocated and zeroed (transparent
      black), ready for the caller to fill Pixels. Filter defaults to linear. }
    constructor Create(aw, ah: LongInt);
  end;

  {** the source-pixel insets of a 9-slice image: the width of the left and right
    columns and the height of the top and bottom rows that stay unscaled. The
    middle column and row stretch to fill. }
  TNineMargins = record
    L, T, R, B: LongInt;
  end;

  {** The abstract drawing surface.

    FillRect fills the rectangle; FrameRect draws a one-pixel border inside it.
    HLine and VLine take inclusive endpoints. DrawText draws a baseline-relative
    string: y is the top of the text cell, not the baseline, matching the way
    the widget tree lays out. DrawBitmap paints a 1-bit mask in one ink colour,
    scaled by an integer factor, for icons and custom glyphs. }
  TCanvas = class
  private
    FClipStack: array of TRect;   { nested clips, innermost last }
  protected
    { backend hooks: set the hardware clip to r, or turn clipping off. The base
      SetClip and ClearClip call these; a backend implements only these two. }
    procedure DoApplyClip(const r: TRect); virtual; abstract;
    procedure DoDisableClip; virtual; abstract;
  public
    {** clip drawing to the intersection of r and the current clip. ClearClip
      restores the clip in force before the matching SetClip, so the pair nests:
      a widget clips inside its parent's clip without knowing it. }
    procedure SetClip(const r: TRect); virtual;
    procedure ClearClip; virtual;
    {** Per-frame lifecycle, for a driver that needs GPU state set once a frame
      (projection, blend, viewport) or that builds GPU resources lazily. The
      embedded shell calls BeginFrame before it paints the GUI and EndFrame
      after, with surfW by surfH the surface size. Both default to nothing, so a
      software backend ignores them; a GPU backend configures its frame in
      BeginFrame and may flush batched draws in EndFrame. A concrete driver that
      overrides neither is unaffected. }
    procedure BeginFrame(surfW, surfH: LongInt); virtual;
    procedure EndFrame; virtual;
    procedure FillRect(const r: TRect; c: TColor); virtual; abstract;
    procedure FrameRect(const r: TRect; c: TColor); virtual; abstract;
    procedure HLine(x1, x2, y: LongInt; c: TColor); virtual; abstract;
    procedure VLine(x, y1, y2: LongInt; c: TColor); virtual; abstract;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); virtual; abstract; overload;
    function  TextWidth(const s: String): LongInt; virtual; abstract; overload;
    function  TextHeight: LongInt; virtual; abstract; overload;
    {** The same three, drawn in the font of a given role. The default forwards
      to the no-role version above, so a canvas that knows nothing of roles keeps
      its single font; a font-aware canvas overrides these to pick a face per
      role and falls back to the body font where a role has no face set. }
    procedure DrawText(x, y: LongInt; const s: String; c: TColor; role: TFontRole); virtual; overload;
    function  TextWidth(const s: String; role: TFontRole): LongInt; virtual; overload;
    function  TextHeight(role: TFontRole): LongInt; virtual; overload;
    { A 1-bit bitmap w by h pixels, rowBytes per row (bit 7 is the leftmost
      column), starting at ofs in bits. A set bit draws in ink, a clear bit is
      transparent. scale is an integer magnification. }
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); virtual; abstract;
    {** fill a polygon (even-odd rule) with a flat color. Points are in the
      canvas's coordinate space. The default is a scanline fill built on HLine, so
      every backend gets it through the one primitive it already has; a backend may
      override it for speed. This is the vector-icon drawing primitive: a stroke is
      a run of filled quads. }
    procedure FillPoly(const pts: array of TPoint; c: TColor); virtual;
    {** composite an 8-bit coverage mask (w*h bytes, row-major, one byte per
      pixel) at the top-left (x, y), tinting it to ink. This is how the vector
      icons draw anti-aliased. The default has no per-pixel blend to work with,
      so it thresholds the coverage and fills the solid runs through HLine; a
      backend that can blend (TFontCanvas) overrides it for true anti-aliasing. }
    procedure DrawCoverage(x, y, w, h: LongInt; const cov: array of Byte;
                           ink: TColor); virtual;
    {** draw the src sub-rect of img, scaled to fill dst, multiplying every
      sampled pixel by tint (per channel, tint's alpha included). A tint of
      clWhite draws the image unchanged; a lower tint alpha fades it. The default
      is a per-pixel nearest-sampled fallback through FillRect, so every backend
      gets it from the one primitive it already has; a concrete backend overrides
      it for speed, alpha quality, and device-resolution sampling, the way it may
      override FillPoly and DrawCoverage. }
    procedure DrawImage(const dst: TRect; img: TImage; const src: TRect;
                        tint: TColor); virtual;
    {** draw img as a 9-slice into dst: the four corners at their natural margin
      size, the four edges stretched along one axis, and the centre stretched on
      both. Built on DrawImage, so every backend gets it from the one primitive. }
    procedure DrawNineSlice(const dst: TRect; img: TImage;
                            const m: TNineMargins; tint: TColor); virtual;
  end;

{ ---- geometry helpers ---- }
function Rect(l, t, r, b: LongInt): TRect;
function Pt(x, y: LongInt): TPoint;
function PtInRect(const r: TRect; const p: TPoint): Boolean;
function RectW(const r: TRect): LongInt;
function RectH(const r: TRect): LongInt;
function Inset(const r: TRect; d: LongInt): TRect;
{ the overlap of two rects, empty (zero width or height) when they do not meet }
function IntersectRect(const a, b: TRect): TRect;

const
  clBlack  = TColor($FF000000);
  clWhite  = TColor($FFFFFFFF);
  clLtGray = TColor($FFC8C8C8);
  clGray   = TColor($FF909090);
  clDkGray = TColor($FF505050);
  clParch  = TColor($FFF3EEE2);
  { a sentinel for "no colour chosen": a widget left this way asks the theme for
    its default. It is fully transparent, so it is never a real draw colour. }
  clDefault = TColor($00000000);

implementation

function Rect(l, t, r, b: LongInt): TRect;
begin
  Rect.Left := l;
  Rect.Top := t;
  Rect.Right := r;
  Rect.Bottom := b;
end;

function Pt(x, y: LongInt): TPoint;
begin
  Pt.X := x;
  Pt.Y := y;
end;

function PtInRect(const r: TRect; const p: TPoint): Boolean;
begin
  PtInRect := (p.X >= r.Left) and (p.X < r.Right) and
              (p.Y >= r.Top) and (p.Y < r.Bottom);
end;

function RectW(const r: TRect): LongInt;
begin
  RectW := r.Right - r.Left;
end;

function RectH(const r: TRect): LongInt;
begin
  RectH := r.Bottom - r.Top;
end;

function Inset(const r: TRect; d: LongInt): TRect;
begin
  Inset.Left := r.Left + d;
  Inset.Top := r.Top + d;
  Inset.Right := r.Right - d;
  Inset.Bottom := r.Bottom - d;
end;

function IntersectRect(const a, b: TRect): TRect;
begin
  if a.Left > b.Left then IntersectRect.Left := a.Left else IntersectRect.Left := b.Left;
  if a.Top > b.Top then IntersectRect.Top := a.Top else IntersectRect.Top := b.Top;
  if a.Right < b.Right then IntersectRect.Right := a.Right else IntersectRect.Right := b.Right;
  if a.Bottom < b.Bottom then IntersectRect.Bottom := a.Bottom else IntersectRect.Bottom := b.Bottom;
  if IntersectRect.Right < IntersectRect.Left then IntersectRect.Right := IntersectRect.Left;
  if IntersectRect.Bottom < IntersectRect.Top then IntersectRect.Bottom := IntersectRect.Top;
end;

{ ---- TCanvas clip stack ---- }

procedure TCanvas.SetClip(const r: TRect);
var
  top: TRect;
begin
  if Length(FClipStack) > 0 then
    top := IntersectRect(FClipStack[High(FClipStack)], r)
  else
    top := r;
  SetLength(FClipStack, Length(FClipStack) + 1);
  FClipStack[High(FClipStack)] := top;
  DoApplyClip(top);
end;

procedure TCanvas.ClearClip;
begin
  if Length(FClipStack) = 0 then begin
    DoDisableClip;
    exit;
  end;
  SetLength(FClipStack, Length(FClipStack) - 1);
  if Length(FClipStack) > 0 then
    DoApplyClip(FClipStack[High(FClipStack)])
  else
    DoDisableClip;
end;

procedure TCanvas.BeginFrame(surfW, surfH: LongInt);
begin
  { no frame state by default }
end;

procedure TCanvas.EndFrame;
begin
  { no frame state by default }
end;

procedure TCanvas.DrawText(x, y: LongInt; const s: String; c: TColor; role: TFontRole);
begin
  DrawText(x, y, s, c);
end;

function TCanvas.TextWidth(const s: String; role: TFontRole): LongInt;
begin
  Result := TextWidth(s);
end;

function TCanvas.TextHeight(role: TFontRole): LongInt;
begin
  { Self. is required: a bare TextHeight here would name this function's own
    result, not a call to the parameterless overload. }
  Result := Self.TextHeight;
end;

procedure TCanvas.FillPoly(const pts: array of TPoint; c: TColor);
var
  n, i, j, k, y, ymin, ymax, cnt, tmp: LongInt;
  xs: array of LongInt;
begin
  n := Length(pts);
  if n < 3 then exit;

  ymin := pts[0].Y;
  ymax := pts[0].Y;
  for i := 1 to n - 1 do begin
    if pts[i].Y < ymin then ymin := pts[i].Y;
    if pts[i].Y > ymax then ymax := pts[i].Y;
  end;

  SetLength(xs, n);
  { one scanline per pixel row; fill the spans between even-odd crossings }
  for y := ymin to ymax - 1 do begin
    cnt := 0;
    j := n - 1;
    for i := 0 to n - 1 do begin
      { edge j->i crosses the scanline at y when exactly one end is at or above it }
      if (pts[i].Y <= y) <> (pts[j].Y <= y) then begin
        xs[cnt] := pts[i].X +
          (y - pts[i].Y) * (pts[j].X - pts[i].X) div (pts[j].Y - pts[i].Y);
        Inc(cnt);
      end;
      j := i;
    end;
    { insertion-sort the crossings, then fill pixel runs between each pair }
    for i := 1 to cnt - 1 do
      for k := i downto 1 do
        if xs[k] < xs[k - 1] then begin
          tmp := xs[k]; xs[k] := xs[k - 1]; xs[k - 1] := tmp;
        end else
          break;
    k := 0;
    while k + 1 < cnt do begin
      if xs[k + 1] > xs[k] then HLine(xs[k], xs[k + 1] - 1, y, c);
      k := k + 2;
    end;
  end;
end;

procedure TCanvas.DrawCoverage(x, y, w, h: LongInt; const cov: array of Byte;
  ink: TColor);
var
  row, col, runStart: LongInt;
begin
  if (w <= 0) or (h <= 0) then exit;
  { no blend available here: threshold at half coverage and fill the solid runs }
  for row := 0 to h - 1 do begin
    runStart := -1;
    for col := 0 to w do begin
      if (col < w) and (cov[row * w + col] >= 128) then begin
        if runStart < 0 then runStart := col;
      end else if runStart >= 0 then begin
        HLine(x + runStart, x + col - 1, y + row, ink);
        runStart := -1;
      end;
    end;
  end;
end;

{ ---- TImage ---- }

constructor TImage.Create(aw, ah: LongInt);
begin
  inherited Create;
  if aw < 0 then aw := 0;
  if ah < 0 then ah := 0;
  W := aw;
  H := ah;
  Filter := ifLinear;
  Backend := nil;
  SetLength(Pixels, aw * ah);   { zero-filled: transparent black }
end;

{ ---- TCanvas.DrawImage and DrawNineSlice ---- }

procedure TCanvas.DrawImage(const dst: TRect; img: TImage; const src: TRect;
  tint: TColor);
var
  sr: TRect;
  dw, dh, sw, sh, x, y, sx, sy: LongInt;
  ta, tr, tg, tb, pa, pr, pg, pb: LongInt;
  p: LongWord;
begin
  if img = nil then exit;
  if (img.W <= 0) or (img.H <= 0) or (Length(img.Pixels) = 0) then exit;
  sr := IntersectRect(src, Rect(0, 0, img.W, img.H));
  sw := RectW(sr); sh := RectH(sr);
  if (sw <= 0) or (sh <= 0) then exit;
  dw := RectW(dst); dh := RectH(dst);
  if (dw <= 0) or (dh <= 0) then exit;
  ta := (tint shr 24) and $FF; tr := (tint shr 16) and $FF;
  tg := (tint shr 8) and $FF;  tb := tint and $FF;
  { nearest-sample each logical destination pixel and lay it down as a 1x1 fill;
    the subclass's FillRect carries any device scaling and alpha blend }
  for y := 0 to dh - 1 do begin
    sy := sr.Top + (y * sh) div dh;
    if sy > sr.Bottom - 1 then sy := sr.Bottom - 1;
    for x := 0 to dw - 1 do begin
      sx := sr.Left + (x * sw) div dw;
      if sx > sr.Right - 1 then sx := sr.Right - 1;
      p := img.Pixels[sy * img.W + sx];
      pa := LongInt((p shr 24) and $FF) * ta div 255;
      if pa = 0 then continue;
      pr := LongInt((p shr 16) and $FF) * tr div 255;
      pg := LongInt((p shr 8) and $FF) * tg div 255;
      pb := LongInt(p and $FF) * tb div 255;
      FillRect(Rect(dst.Left + x, dst.Top + y, dst.Left + x + 1, dst.Top + y + 1),
               (LongWord(pa) shl 24) or (LongWord(pr) shl 16) or
               (LongWord(pg) shl 8) or LongWord(pb));
    end;
  end;
end;

procedure TCanvas.DrawNineSlice(const dst: TRect; img: TImage;
  const m: TNineMargins; tint: TColor);
var
  sx0, sx1, sx2, sx3, sy0, sy1, sy2, sy3: LongInt;
  dx0, dx1, dx2, dx3, dy0, dy1, dy2, dy3: LongInt;

  procedure Cell(sl, st, sr, sb, dl, dt, dr, db: LongInt);
  begin
    { skip a zero-width source column or row (a margin of zero), and a
      destination region too small to hold its corners }
    if (sr <= sl) or (sb <= st) then exit;
    if (dr <= dl) or (db <= dt) then exit;
    DrawImage(Rect(dl, dt, dr, db), img, Rect(sl, st, sr, sb), tint);
  end;

begin
  if img = nil then exit;
  { source column and row boundaries, from the margins }
  sx0 := 0;           sy0 := 0;
  sx1 := m.L;         sy1 := m.T;
  sx2 := img.W - m.R; sy2 := img.H - m.B;
  sx3 := img.W;       sy3 := img.H;
  { destination boundaries: the corners keep the margin size, the middle fills }
  dx0 := dst.Left;         dy0 := dst.Top;
  dx1 := dst.Left + m.L;   dy1 := dst.Top + m.T;
  dx2 := dst.Right - m.R;  dy2 := dst.Bottom - m.B;
  dx3 := dst.Right;        dy3 := dst.Bottom;

  Cell(sx0, sy0, sx1, sy1, dx0, dy0, dx1, dy1);   { top-left }
  Cell(sx1, sy0, sx2, sy1, dx1, dy0, dx2, dy1);   { top }
  Cell(sx2, sy0, sx3, sy1, dx2, dy0, dx3, dy1);   { top-right }
  Cell(sx0, sy1, sx1, sy2, dx0, dy1, dx1, dy2);   { left }
  Cell(sx1, sy1, sx2, sy2, dx1, dy1, dx2, dy2);   { centre }
  Cell(sx2, sy1, sx3, sy2, dx2, dy1, dx3, dy2);   { right }
  Cell(sx0, sy2, sx1, sy3, dx0, dy2, dx1, dy3);   { bottom-left }
  Cell(sx1, sy2, sx2, sy3, dx1, dy2, dx2, dy3);   { bottom }
  Cell(sx2, sy2, sx3, sy3, dx2, dy2, dx3, dy3);   { bottom-right }
end;

end.
