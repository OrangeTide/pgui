{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program image;

{** The colour-image primitive on the software canvas (pgcanvasmem.TMemCanvas).
  It builds images in memory, draws them with DrawImage and DrawNineSlice, and
  reads pixels back: a one-to-one blit, a nearest-neighbour upscale, a tint
  modulation, a transparent pixel leaving the backing untouched, and a 9-slice
  panel whose corners stay put while its edges and centre stretch. Needs no font
  and no display. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgcanvasmem, pgfontembed, SysUtils;

const
  cRed    = TColor($FFFF0000);
  cGreen  = TColor($FF00FF00);
  cBlue   = TColor($FF0000FF);
  cYellow = TColor($FFFFFF00);

var
  failures: LongInt = 0;
  cv: TMemCanvas;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function Px(x, y: LongInt): LongWord;
var
  base: PLongWord;
begin
  base := PLongWord(cv.Pixels);
  Px := (base + y * cv.Width + x)^;
end;

{ a 2x2 image: red, green over blue, yellow }
function MakeQuad: TImage;
begin
  MakeQuad := TImage.Create(2, 2);
  MakeQuad.Filter := ifNearest;
  MakeQuad.Pixels[0] := cRed;    MakeQuad.Pixels[1] := cGreen;
  MakeQuad.Pixels[2] := cBlue;   MakeQuad.Pixels[3] := cYellow;
end;

{ a 4x4 image: a one-pixel red border around a 2x2 blue centre, for 9-slice }
function MakeFrame: TImage;
var
  x, y: LongInt;
begin
  MakeFrame := TImage.Create(4, 4);
  MakeFrame.Filter := ifNearest;
  for y := 0 to 3 do
    for x := 0 to 3 do
      if (x = 0) or (x = 3) or (y = 0) or (y = 3) then
        MakeFrame.Pixels[y * 4 + x] := cRed
      else
        MakeFrame.Pixels[y * 4 + x] := cBlue;
end;

var
  quad, frame, clear, solid: TImage;
  m: TNineMargins;
  midR: LongInt;
begin
  cv := TMemCanvas.Create(nil, 16, 16);

  { ---- one-to-one blit ---- }
  cv.Clear(clBlack);
  quad := MakeQuad;
  cv.DrawImage(Rect(0, 0, 2, 2), quad, Rect(0, 0, 2, 2), clWhite);
  Check(Px(0, 0) = cRed,    'a 1:1 blit places the top-left pixel');
  Check(Px(1, 0) = cGreen,  'a 1:1 blit places the top-right pixel');
  Check(Px(0, 1) = cBlue,   'a 1:1 blit places the bottom-left pixel');
  Check(Px(1, 1) = cYellow, 'a 1:1 blit places the bottom-right pixel');

  { ---- nearest-neighbour upscale: 2x2 into 4x4, each source pixel a 2x2 block ---- }
  cv.Clear(clBlack);
  cv.DrawImage(Rect(0, 0, 4, 4), quad, Rect(0, 0, 2, 2), clWhite);
  Check(Px(0, 0) = cRed,    'an upscale fills the top-left block');
  Check(Px(1, 1) = cRed,    'the top-left block covers its whole quadrant');
  Check(Px(3, 0) = cGreen,  'an upscale fills the top-right block');
  Check(Px(0, 3) = cBlue,   'an upscale fills the bottom-left block');
  Check(Px(3, 3) = cYellow, 'an upscale fills the bottom-right block');

  { ---- tint modulates the image ---- }
  cv.Clear(clBlack);
  solid := TImage.Create(1, 1);
  solid.Filter := ifNearest;
  solid.Pixels[0] := clWhite;
  cv.DrawImage(Rect(0, 0, 4, 4), solid, Rect(0, 0, 1, 1), cRed);
  Check(Px(2, 2) = cRed, 'an opaque-white image tinted red draws red');

  { a half-alpha tint fades the image toward the backing }
  cv.Clear(clBlack);
  cv.DrawImage(Rect(0, 0, 4, 4), solid, Rect(0, 0, 1, 1), TColor($80FFFFFF));
  midR := (Px(2, 2) shr 16) and $FF;
  Check((midR > 100) and (midR < 160), 'a half-alpha tint blends with the backing');

  { ---- a transparent pixel leaves the backing untouched ---- }
  cv.Clear(clWhite);
  clear := TImage.Create(1, 1);
  clear.Pixels[0] := TColor($00000000);   { transparent }
  cv.DrawImage(Rect(0, 0, 4, 4), clear, Rect(0, 0, 1, 1), clWhite);
  Check(Px(2, 2) = clWhite, 'a transparent image leaves the backing');

  { ---- 9-slice: corners fixed, edges and centre stretched ---- }
  cv.Clear(clBlack);
  frame := MakeFrame;
  m.L := 1; m.T := 1; m.R := 1; m.B := 1;
  cv.DrawNineSlice(Rect(0, 0, 10, 10), frame, m, clWhite);
  Check(Px(0, 0) = cRed, 'the top-left corner keeps the border');
  Check(Px(9, 0) = cRed, 'the top-right corner keeps the border');
  Check(Px(0, 9) = cRed, 'the bottom-left corner keeps the border');
  Check(Px(9, 9) = cRed, 'the bottom-right corner keeps the border');
  Check(Px(5, 0) = cRed, 'the top edge stretches the border');
  Check(Px(0, 5) = cRed, 'the left edge stretches the border');
  Check(Px(9, 5) = cRed, 'the right edge stretches the border');
  Check(Px(5, 9) = cRed, 'the bottom edge stretches the border');
  Check(Px(5, 5) = cBlue, 'the centre stretches the interior');

  quad.Free;
  frame.Free;
  clear.Free;
  solid.Free;
  cv.Free;

  if failures = 0 then WriteLn('all image checks passed')
  else WriteLn(failures, ' image check(s) failed');
  Halt(Ord(failures <> 0));
end.
