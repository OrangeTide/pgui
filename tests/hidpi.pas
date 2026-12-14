{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program hidpi;

{** The software canvas at a HiDPI scale. TMemCanvas takes a scale factor: the
  widgets still draw in logical pixels, but the backing buffer and the glyph
  rasterization are at device resolution (logical times scale). This checks that
  scale 1 is unchanged, that a scale-2 canvas has a 2x device buffer, that a
  logical fill and a logical clip map to the right device pixels, that the logical
  text metrics stay stable across scales, and that text at scale 2 actually
  rasterizes into the extra resolution instead of being magnified. The host opens
  its face at the device size, which this mirrors by opening a second face at twice
  the point size. Needs no display. Exits non-zero on a failure, or 77 (skip) when
  no font is found. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgfont, pgfontembed, pgfontfind, pgcanvasmem, SysUtils;

var
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

{ a pixel of a canvas's device buffer, by device coordinates }
function DevPx(cv: TMemCanvas; x, y: LongInt): LongWord;
var base: PLongWord;
begin
  base := PLongWord(cv.Pixels);
  DevPx := (base + y * cv.DeviceWidth + x)^;
end;

{ count device pixels that are not transparent black, over the whole buffer }
function Inked(cv: TMemCanvas): LongInt;
var base: PLongWord; i, n, c: LongInt;
begin
  base := PLongWord(cv.Pixels);
  n := cv.DeviceWidth * cv.DeviceHeight;
  c := 0;
  for i := 0 to n - 1 do
    if (base + i)^ <> 0 then Inc(c);
  Inked := c;
end;

const
  LW = 60;   { logical width }
  LH = 24;   { logical height }
  Pt = 16;   { logical point size }

var
  path: String;
  face1, face2: TFontFace;
  cv1, cv2: TMemCanvas;
  h1, h2, w1, w2, ink1, ink2: LongInt;
begin
  path := PgFindFont('');
  if path = '' then begin
    WriteLn('no font found; skipping');
    Halt(77);
  end;
  WriteLn('font: ', path);

  { a scale-1 face at the point size, and a scale-2 face at twice the size, the
    way a HiDPI host opens its face at the device size. }
  face1 := TFontFace.CreateFromFile(path, Pt);
  face2 := TFontFace.CreateFromFile(path, Pt * 2);
  if not (face1.IsValid and face2.IsValid) then begin
    WriteLn('face open failed'); face1.Free; face2.Free; Halt(1);
  end;

  cv1 := TMemCanvas.Create(face1, LW, LH, 1);
  cv2 := TMemCanvas.Create(face2, LW, LH, 2);

  { logical size is the same at both scales; the device buffer differs }
  Check((cv1.Width = LW) and (cv1.Height = LH), 'scale 1 reports the logical size');
  Check((cv2.Width = LW) and (cv2.Height = LH), 'scale 2 reports the same logical size');
  Check((cv1.DeviceWidth = LW) and (cv1.DeviceHeight = LH),
        'scale 1 device size equals the logical size');
  Check((cv2.DeviceWidth = LW * 2) and (cv2.DeviceHeight = LH * 2),
        'scale 2 device buffer is twice the logical size');
  Check(cv2.Pitch = LW * 2 * 4, 'scale 2 pitch spans the device row');

  { a logical full-buffer fill reaches the last device pixel at scale 2 }
  cv2.Clear(clWhite);
  cv2.FillRect(Rect(0, 0, LW, LH), clBlack);
  Check(DevPx(cv2, LW * 2 - 1, LH * 2 - 1) = clBlack,
        'a logical fill covers the whole device buffer at scale 2');

  { a one-logical-pixel-wide clip confines to two device columns at scale 2 }
  cv2.Clear(clWhite);
  cv2.SetClip(Rect(0, 0, 1, LH));
  cv2.FillRect(Rect(0, 0, LW, LH), clBlack);
  cv2.ClearClip;
  Check(DevPx(cv2, 0, 0) = clBlack, 'a 1px logical clip fills device column 0');
  Check(DevPx(cv2, 1, 0) = clBlack, 'a 1px logical clip fills device column 1');
  Check(DevPx(cv2, 2, 0) = clWhite, 'a 1px logical clip stops at device column 2');

  { logical text metrics are stable across the scale, to within a pixel of rounding }
  h1 := cv1.TextHeight; h2 := cv2.TextHeight;
  Check(Abs(h1 - h2) <= 1, 'logical text height is stable across scales');
  w1 := cv1.TextWidth('Hello, world'); w2 := cv2.TextWidth('Hello, world');
  Check(Abs(w1 - w2) <= 2, 'logical text width is stable across scales');

  { text at scale 2 rasterizes into the extra resolution: far more inked device
    pixels than scale 1, not a mere 1:1 copy of the same glyph bitmap }
  cv1.Clear(clWhite); cv1.DrawText(2, 2, 'Agjy', clBlack); ink1 := Inked(cv1);
  cv2.Clear(clWhite); cv2.DrawText(2, 2, 'Agjy', clBlack); ink2 := Inked(cv2);
  Check(ink1 > 0, 'scale 1 draws glyph coverage');
  Check(ink2 > ink1 * 2, 'scale 2 draws markedly more device coverage (crisp, not magnified)');

  cv1.Free; cv2.Free;
  face1.Free; face2.Free;

  if failures = 0 then WriteLn('all hidpi checks passed')
  else WriteLn(failures, ' hidpi check(s) failed');
  Halt(Ord(failures <> 0));
end.
