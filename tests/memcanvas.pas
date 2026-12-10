{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program memcanvas;

{** The portable software canvas (pgcanvasmem.TMemCanvas). It renders into a
  plain RGBA buffer with no SDL and no display, so it proves the canvas seam
  works off any renderer and that rendered checks can run headless. The test
  clears the buffer, fills an opaque box, confirms the clip confines a fill,
  blends a translucent fill, and draws text, reading pixels back from the
  buffer. Needs no display. Exits non-zero on a failure, or 77 (skip) when no
  font is found. }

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

var
  path: String;
  face: TFontFace;
  cv: TMemCanvas;

function Px(x, y: LongInt): LongWord;
var
  base: PLongWord;
begin
  base := PLongWord(cv.Pixels);
  Px := (base + y * cv.Width + x)^;
end;

function CountNonWhite(l, t, r, b: LongInt): LongInt;
var
  x, y, n: LongInt;
begin
  n := 0;
  for y := t to b - 1 do
    for x := l to r - 1 do
      if Px(x, y) <> clWhite then Inc(n);
  CountNonWhite := n;
end;

var
  mid: LongWord;
  midR: LongInt;
begin
  path := PgFindFont('');
  if path = '' then begin
    WriteLn('no font found; skipping');
    Halt(77);
  end;
  WriteLn('font: ', path);

  face := TFontFace.CreateFromFile(path, 16);
  Check(face.IsValid, 'the embedded backend opens the face');
  if not face.IsValid then begin face.Free; Halt(1); end;

  cv := TMemCanvas.Create(face, 80, 40);
  Check((cv.Width = 80) and (cv.Height = 40), 'the canvas takes its size');
  Check(cv.Pixels <> nil, 'the pixel buffer is addressable');
  Check(cv.Pitch = 80 * 4, 'the pitch is four bytes a pixel');

  cv.Clear(clWhite);
  Check(Px(0, 0) = clWhite, 'Clear sets every pixel');
  Check(Px(79, 39) = clWhite, 'Clear reaches the last pixel');

  cv.FillRect(Rect(4, 4, 20, 20), clBlack);
  Check(Px(10, 10) = clBlack, 'an opaque fill writes the ink');
  Check(Px(2, 2) = clWhite, 'the fill stays inside its rect');
  Check(Px(25, 25) = clWhite, 'the fill does not spill past its rect');

  { the clip confines a fill to its rectangle }
  cv.Clear(clWhite);
  cv.SetClip(Rect(0, 0, 8, 8));
  cv.FillRect(Rect(0, 0, 80, 40), clBlack);
  cv.ClearClip;
  Check(Px(2, 2) = clBlack, 'a clipped fill paints inside the clip');
  Check(Px(10, 10) = clWhite, 'a clipped fill paints nothing outside it');

  { a half-transparent fill blends toward the ink }
  cv.Clear(clWhite);
  cv.FillRect(Rect(0, 0, 10, 10), TColor($80000000));   { 50% black over white }
  mid := Px(5, 5);
  midR := (mid shr 16) and $FF;
  Check((midR > 100) and (midR < 160), 'a translucent fill blends with the backing');

  { text leaves marks on a cleared buffer, and only where it is drawn }
  cv.Clear(clWhite);
  cv.DrawText(4, 4, 'Ag', clBlack);
  Check(CountNonWhite(0, 0, 40, 24) > 0, 'text draws coverage into the buffer');
  Check(CountNonWhite(60, 0, 80, 40) = 0, 'text draws nothing where there is none');

  cv.Free;
  face.Free;

  if failures = 0 then WriteLn('all memcanvas checks passed')
  else WriteLn(failures, ' memcanvas check(s) failed');
  Halt(Ord(failures <> 0));
end.
