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
  public
    procedure SetClip(const r: TRect); virtual; abstract;
    procedure ClearClip; virtual; abstract;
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
  end;

{ ---- geometry helpers ---- }
function Rect(l, t, r, b: LongInt): TRect;
function Pt(x, y: LongInt): TPoint;
function PtInRect(const r: TRect; const p: TPoint): Boolean;
function RectW(const r: TRect): LongInt;
function RectH(const r: TRect): LongInt;
function Inset(const r: TRect; d: LongInt): TRect;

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

end.
