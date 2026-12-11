{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program fallbackfont;

{** The embedded fallback font test. Opens the font baked into the glue object
  through PgFallbackFace, with no file on disk and no display, and checks it is a
  usable face: a letter renders to a non-empty coverage bitmap, a space has an
  advance but no bitmap, and the metrics are sane. This proves a program carries
  text even on a bare machine. Exits non-zero on a failed check. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgfont, pgfontnative;

var
  failures: LongInt = 0;

procedure Check(ok: Boolean; const what: String);
begin
  if ok then WriteLn('ok   ', what)
  else begin WriteLn('FAIL ', what); Inc(failures); end;
end;

var
  face: TFontFace;
  g: TGlyphBitmap;
begin
  face := PgFallbackFace(16);
  Check(face.IsValid, 'the compiled-in fallback font opens');
  if not face.IsValid then begin
    WriteLn('no fallback font baked in; cannot continue');
    Halt(1);
  end;

  Check(face.LineHeight > 0, 'line height is positive');
  Check(face.Ascent > 0, 'ascent is positive');

  g := face.Render(Ord('A'));
  Check((g.Pixels <> nil) and (g.W > 0) and (g.H > 0),
    'the letter A renders a non-empty coverage bitmap');
  Check(g.Advance > 0, 'the letter A has a positive advance');

  g := face.Render(Ord(' '));
  Check(g.Advance > 0, 'a space has an advance');
  Check(g.Pixels = nil, 'a space has no bitmap');

  { a Latin-1 glyph is in the subset too }
  g := face.Render($E9);   { U+00E9 LATIN SMALL LETTER E WITH ACUTE }
  Check((g.Pixels <> nil) and (g.W > 0), 'a Latin-1 accented letter renders');

  face.Free;

  if failures = 0 then WriteLn('all fallback font checks passed')
  else WriteLn(failures, ' fallback font check(s) failed');
  Halt(Ord(failures <> 0));
end.
