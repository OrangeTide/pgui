{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgcanvasmem;

{** A portable software canvas: TFontCanvas into a 32-bit RGBA buffer.

  TMemCanvas renders into a plain pixel buffer it owns, with no SDL and no
  display. It is the reference implementation of the canvas seam and the thing
  that lets a game drive PGUI from its own renderer: the game paints the GUI
  into the buffer each frame and uploads it as a texture (or blits it over its
  own 2D layer). The same canvas lets rendered tests run headless.

  A pixel is one LongWord packed $AARRGGBB (the TColor layout). Pixels returns
  the buffer base, Pitch its row stride in bytes. Compositing is straight
  source-over alpha, so text and translucent fills blend into whatever the
  caller cleared or drew underneath. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgfont, pgfontcanvas;

type
  TMemCanvas = class(TFontCanvas)
  private
    FW, FH: LongInt;
    FPix:   array of LongWord;   { FW*FH, row-major, $AARRGGBB }
    FClip:  TRect;               { current hard clip in pixels }
    procedure Blend(x, y: LongInt; r, g, b, a: LongInt); inline;
  protected
    procedure DoApplyClip(const rc: TRect); override;
    procedure DoDisableClip; override;
    procedure DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor); override;
  public
    {** a buffer canvas w by h pixels, laying out text through face. The buffer
      starts transparent black; Clear sets it to one colour. }
    constructor Create(face: TFontFace; w, h: LongInt);

    procedure FillRect(const r: TRect; c: TColor); override;

    {** fill the whole buffer with c, ignoring the clip. }
    procedure Clear(c: TColor);
    { the pixel buffer: FW*FH LongWords, row-major, each $AARRGGBB. }
    function  Pixels: Pointer;
    function  Pitch: LongInt;     { bytes per row }
    property  Width: LongInt read FW;
    property  Height: LongInt read FH;
  end;

implementation

constructor TMemCanvas.Create(face: TFontFace; w, h: LongInt);
begin
  inherited Create(face);
  if w < 0 then w := 0;
  if h < 0 then h := 0;
  FW := w;
  FH := h;
  SetLength(FPix, FW * FH);   { zero-filled: transparent black }
  FClip := Rect(0, 0, FW, FH);
end;

procedure TMemCanvas.DoApplyClip(const rc: TRect);
begin
  FClip := IntersectRect(rc, Rect(0, 0, FW, FH));
end;

procedure TMemCanvas.DoDisableClip;
begin
  FClip := Rect(0, 0, FW, FH);
end;

procedure TMemCanvas.Blend(x, y: LongInt; r, g, b, a: LongInt); inline;
var
  d: LongWord;
  dr, dg, db, da, ia, wd, oa: LongInt;
begin
  if (x < FClip.Left) or (x >= FClip.Right) or
     (y < FClip.Top) or (y >= FClip.Bottom) then exit;
  if a <= 0 then exit;
  if a >= 255 then begin
    FPix[y * FW + x] := (LongWord(255) shl 24) or (LongWord(r) shl 16) or
                        (LongWord(g) shl 8) or LongWord(b);
    exit;
  end;
  d := FPix[y * FW + x];
  da := (d shr 24) and $FF;
  dr := (d shr 16) and $FF;
  dg := (d shr 8) and $FF;
  db := d and $FF;
  ia := 255 - a;
  { straight-alpha source-over. The destination colour is weighted by its own
    alpha and the blended colour is divided by the output alpha, so compositing
    onto a partly or fully transparent pixel yields the true colour, not a
    darkened one. For an opaque destination (da = 255) this reduces to the usual
    (src*a + dst*(255-a))/255. a is 1..254 here (the a<=0 and a>=255 fast paths
    above return), so oa is never zero. }
  wd := (da * ia) div 255;   { the destination's weight after the over }
  oa := a + wd;              { output alpha }
  dr := (r * a + dr * wd) div oa;
  dg := (g * a + dg * wd) div oa;
  db := (b * a + db * wd) div oa;
  FPix[y * FW + x] := (LongWord(oa) shl 24) or (LongWord(dr) shl 16) or
                      (LongWord(dg) shl 8) or LongWord(db);
end;

procedure TMemCanvas.FillRect(const r: TRect; c: TColor);
var
  rc: TRect;
  x, y, cr, cg, cb, ca: LongInt;
begin
  rc := IntersectRect(r, FClip);
  if (RectW(rc) <= 0) or (RectH(rc) <= 0) then exit;
  ca := (c shr 24) and $FF;
  cr := (c shr 16) and $FF;
  cg := (c shr 8) and $FF;
  cb := c and $FF;
  for y := rc.Top to rc.Bottom - 1 do
    for x := rc.Left to rc.Right - 1 do
      Blend(x, y, cr, cg, cb, ca);
end;

procedure TMemCanvas.DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor);
var
  x, y, cov, a, cr, cg, cb, ca: LongInt;
begin
  if (s^.W <= 0) or (s^.H <= 0) or (Length(s^.Cov) = 0) then exit;
  ca := (ink shr 24) and $FF;
  cr := (ink shr 16) and $FF;
  cg := (ink shr 8) and $FF;
  cb := ink and $FF;
  for y := 0 to s^.H - 1 do
    for x := 0 to s^.W - 1 do begin
      cov := s^.Cov[y * s^.W + x];
      if cov = 0 then continue;
      a := (cov * ca) div 255;
      Blend(dstX + x, dstY + y, cr, cg, cb, a);
    end;
end;

procedure TMemCanvas.Clear(c: TColor);
var
  i: LongInt;
begin
  for i := 0 to FW * FH - 1 do FPix[i] := c;
end;

function TMemCanvas.Pixels: Pointer;
begin
  if Length(FPix) = 0 then Pixels := nil
  else Pixels := @FPix[0];
end;

function TMemCanvas.Pitch: LongInt;
begin
  Pitch := FW * 4;
end;

end.
