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
    FW, FH:   LongInt;           { logical size, what the widgets see }
    FDW, FDH: LongInt;           { device size, FW*Scale by FH*Scale }
    FPix:     array of LongWord; { FDW*FDH, row-major, $AARRGGBB }
    FClip:    TRect;             { current hard clip, device pixels }
    procedure Blend(x, y: LongInt; r, g, b, a: LongInt); inline;
  protected
    procedure DoApplyClip(const rc: TRect); override;
    procedure DoDisableClip; override;
    procedure DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor); override;
    procedure DrawImage(const dst: TRect; img: TImage; const src: TRect;
                        tint: TColor); override;
  public
    {** a buffer canvas w by h logical pixels, laying out text through face. When
      scale is above 1 the backing buffer is w*scale by h*scale device pixels and
      face must be opened at the device size; Width and Height stay logical, so the
      widget tree is unaware of the scale. The buffer starts transparent black;
      Clear sets it to one colour. }
    constructor Create(face: TFontFace; w, h: LongInt; scaleFactor: LongInt = 1);

    procedure FillRect(const r: TRect; c: TColor); override;

    {** fill the whole buffer with c, ignoring the clip. }
    procedure Clear(c: TColor);
    { the pixel buffer: DeviceWidth*DeviceHeight LongWords, row-major, $AARRGGBB. }
    function  Pixels: Pointer;
    function  Pitch: LongInt;     { bytes per row }
    property  Width: LongInt read FW;
    property  Height: LongInt read FH;
    { the backing buffer size in device pixels, the logical size times Scale. A
      host presents this many pixels. }
    property  DeviceWidth: LongInt read FDW;
    property  DeviceHeight: LongInt read FDH;
  end;

implementation

constructor TMemCanvas.Create(face: TFontFace; w, h: LongInt; scaleFactor: LongInt = 1);
begin
  inherited Create(face, scaleFactor);
  if w < 0 then w := 0;
  if h < 0 then h := 0;
  FW := w;
  FH := h;
  FDW := w * FScale;
  FDH := h * FScale;
  SetLength(FPix, FDW * FDH);   { zero-filled: transparent black }
  FClip := Rect(0, 0, FDW, FDH);
end;

procedure TMemCanvas.DoApplyClip(const rc: TRect);
begin
  { the clip arrives in logical pixels; scale it to the device buffer. }
  FClip := IntersectRect(Rect(rc.Left * FScale, rc.Top * FScale,
                              rc.Right * FScale, rc.Bottom * FScale),
                         Rect(0, 0, FDW, FDH));
end;

procedure TMemCanvas.DoDisableClip;
begin
  FClip := Rect(0, 0, FDW, FDH);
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
    FPix[y * FDW + x] := (LongWord(255) shl 24) or (LongWord(r) shl 16) or
                        (LongWord(g) shl 8) or LongWord(b);
    exit;
  end;
  d := FPix[y * FDW + x];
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
  FPix[y * FDW + x] := (LongWord(oa) shl 24) or (LongWord(dr) shl 16) or
                      (LongWord(dg) shl 8) or LongWord(db);
end;

procedure TMemCanvas.FillRect(const r: TRect; c: TColor);
var
  rc: TRect;
  x, y, cr, cg, cb, ca: LongInt;
begin
  { r is logical; scale it to the device buffer, then clip. At scale 1 this is r. }
  rc := IntersectRect(Rect(r.Left * FScale, r.Top * FScale,
                           r.Right * FScale, r.Bottom * FScale), FClip);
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

procedure TMemCanvas.DrawImage(const dst: TRect; img: TImage; const src: TRect;
  tint: TColor);
var
  fullDst, ddst, sr: TRect;
  dw, dh, sw, sh, x, y: LongInt;
  tr, tg, tb, ta, pr, pg, pb, pa: LongInt;
  u, v, fx, fy: Double;

  { the source pixel at integer (ix, iy), clamped into the source sub-rect }
  procedure Texel(ix, iy: LongInt; out cr, cg, cb, ca: LongInt);
  var
    p: LongWord;
  begin
    if ix < sr.Left then ix := sr.Left
    else if ix > sr.Right - 1 then ix := sr.Right - 1;
    if iy < sr.Top then iy := sr.Top
    else if iy > sr.Bottom - 1 then iy := sr.Bottom - 1;
    p := img.Pixels[iy * img.W + ix];
    ca := (p shr 24) and $FF; cr := (p shr 16) and $FF;
    cg := (p shr 8) and $FF;  cb := p and $FF;
  end;

  { the sampled source colour at the continuous coordinate (fx, fy), by the
    image's filter. Straight per-channel interpolation for ifLinear, matching
    what a GPU sampler does on a straight-alpha texture. }
  procedure Sample(fx, fy: Double; out cr, cg, cb, ca: LongInt);
  var
    gx, gy, wx, wy: Double;
    x0, y0: LongInt;
    r00, g00, b00, a00, r10, g10, b10, a10: LongInt;
    r01, g01, b01, a01, r11, g11, b11, a11: LongInt;
  begin
    if img.Filter = ifNearest then begin
      Texel(Trunc(fx), Trunc(fy), cr, cg, cb, ca);
      exit;
    end;
    { bilinear: pixel centres sit at integer + 0.5 }
    gx := fx - 0.5; gy := fy - 0.5;
    x0 := Trunc(gx); if gx < 0 then Dec(x0);
    y0 := Trunc(gy); if gy < 0 then Dec(y0);
    wx := gx - x0; wy := gy - y0;
    Texel(x0,     y0,     r00, g00, b00, a00);
    Texel(x0 + 1, y0,     r10, g10, b10, a10);
    Texel(x0,     y0 + 1, r01, g01, b01, a01);
    Texel(x0 + 1, y0 + 1, r11, g11, b11, a11);
    cr := Round((r00*(1-wx) + r10*wx)*(1-wy) + (r01*(1-wx) + r11*wx)*wy);
    cg := Round((g00*(1-wx) + g10*wx)*(1-wy) + (g01*(1-wx) + g11*wx)*wy);
    cb := Round((b00*(1-wx) + b10*wx)*(1-wy) + (b01*(1-wx) + b11*wx)*wy);
    ca := Round((a00*(1-wx) + a10*wx)*(1-wy) + (a01*(1-wx) + a11*wx)*wy);
  end;

begin
  if img = nil then exit;
  if (img.W <= 0) or (img.H <= 0) or (Length(img.Pixels) = 0) then exit;

  { clamp the source sub-rect to the image }
  sr := IntersectRect(src, Rect(0, 0, img.W, img.H));
  sw := RectW(sr); sh := RectH(sr);
  if (sw <= 0) or (sh <= 0) then exit;

  { the full device destination sets the sampling origin and span; iterate over
    its intersection with the clip. At scale 1 fullDst is dst. }
  fullDst := Rect(dst.Left * FScale, dst.Top * FScale,
                  dst.Right * FScale, dst.Bottom * FScale);
  dw := RectW(fullDst); dh := RectH(fullDst);
  if (dw <= 0) or (dh <= 0) then exit;
  ddst := IntersectRect(fullDst, FClip);
  if (RectW(ddst) <= 0) or (RectH(ddst) <= 0) then exit;

  ta := (tint shr 24) and $FF; tr := (tint shr 16) and $FF;
  tg := (tint shr 8) and $FF;  tb := tint and $FF;

  for y := ddst.Top to ddst.Bottom - 1 do begin
    v := (y + 0.5 - fullDst.Top) / dh;
    fy := sr.Top + v * sh;
    for x := ddst.Left to ddst.Right - 1 do begin
      u := (x + 0.5 - fullDst.Left) / dw;
      fx := sr.Left + u * sw;
      Sample(fx, fy, pr, pg, pb, pa);
      if (pa = 0) and (ta = 255) then continue;
      { modulate by the tint, alpha included }
      pa := (pa * ta) div 255;
      if pa = 0 then continue;
      pr := (pr * tr) div 255;
      pg := (pg * tg) div 255;
      pb := (pb * tb) div 255;
      Blend(x, y, pr, pg, pb, pa);
    end;
  end;
end;

procedure TMemCanvas.Clear(c: TColor);
var
  i: LongInt;
begin
  for i := 0 to FDW * FDH - 1 do FPix[i] := c;
end;

function TMemCanvas.Pixels: Pointer;
begin
  if Length(FPix) = 0 then Pixels := nil
  else Pixels := @FPix[0];
end;

function TMemCanvas.Pitch: LongInt;
begin
  Pitch := FDW * 4;
end;

end.
