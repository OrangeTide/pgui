{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program fontstb;

{** The stb_truetype font glue (pgfont_stb.c via pgfontembed). It opens the
  default font through the same binding the native backend uses and checks the
  face reports sane metrics, that a letter has a positive advance and a
  non-empty coverage bitmap, and that a space has an advance but no bitmap.
  Needs no display. Exits non-zero on a failure, or 77 (skip) when no font is
  found. }

{$mode objfpc}{$H+}

uses
  pgfont, pgfontembed, pgfontfind, SysUtils;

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
  gA, gsp: TGlyphBitmap;
begin
  path := PgFindFont('');
  if path = '' then begin
    WriteLn('no font found; skipping');
    Halt(77);
  end;
  WriteLn('font: ', path);

  face := TFontFace.CreateFromFile(path, 16);
  Check(face.IsValid, 'the stb backend opens the face');
  if not face.IsValid then begin face.Free; Halt(1); end;

  Check(face.Ascent > 0, 'the ascent is positive');
  Check(face.Descent >= 0, 'the descent is a non-negative depth');
  Check(face.LineHeight >= face.Ascent, 'the line height spans at least the ascent');
  Check(face.Advance(Ord('A')) > 0, 'a letter has a positive advance');

  gA := face.Render(Ord('A'));
  Check((gA.Pixels <> nil) and (gA.W > 0) and (gA.H > 0),
        'a letter renders a non-empty bitmap');
  Check(gA.Advance > 0, 'the rendered letter carries its advance');

  gsp := face.Render(Ord(' '));
  Check(gsp.Pixels = nil, 'a space renders no bitmap');
  Check(gsp.Advance > 0, 'a space still has an advance');

  face.Free;

  if failures = 0 then WriteLn('all fontstb checks passed')
  else WriteLn(failures, ' fontstb check(s) failed');
  Halt(Ord(failures <> 0));
end.
