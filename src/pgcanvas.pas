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

  TPoint = record
    X, Y: LongInt;
  end;

  TRect = record
    Left, Top, Right, Bottom: LongInt;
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
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); virtual; abstract;
    function  TextWidth(const s: String): LongInt; virtual; abstract;
    function  TextHeight: LongInt; virtual; abstract;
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

end.
