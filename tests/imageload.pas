{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program imageload;

{** Runtime PNG loading (pgimage). It loads a committed 2x2 RGBA fixture and
  checks the decoded dimensions and pixels, that a fully transparent pixel keeps
  its alpha, that a missing file and a non-PNG buffer each return nil. Needs no
  font and no display. Exits non-zero on a failure, or 77 (skip) when the fixture
  is not found, so running from another directory skips rather than fails. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgimage, SysUtils;

const
  Fixture = 'tests/fixtures/rgba2x2.png';

var
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

var
  img: TImage;
  junk: array[0..7] of Byte;
  i: LongInt;
begin
  if not FileExists(Fixture) then begin
    WriteLn('fixture not found (', Fixture, '); skipping');
    Halt(77);
  end;

  img := PgLoadPng(Fixture);
  Check(img <> nil, 'a PNG file loads');
  if img = nil then Halt(1);

  Check((img.W = 2) and (img.H = 2), 'the decoded size is 2x2');
  Check(img.Pixels[0] = TColor($FFFF0000), 'the top-left pixel is opaque red');
  Check(img.Pixels[1] = TColor($FF00FF00), 'the top-right pixel is opaque green');
  Check(img.Pixels[2] = TColor($FF0000FF), 'the bottom-left pixel is opaque blue');
  Check(((img.Pixels[3] shr 24) and $FF) = 0, 'the bottom-right pixel is transparent');
  img.Free;

  Check(PgLoadPng('tests/fixtures/does-not-exist.png') = nil,
        'a missing file returns nil');

  for i := 0 to High(junk) do junk[i] := Byte(i);
  Check(PgLoadPngFromMemory(junk[0], Length(junk)) = nil,
        'a non-PNG buffer returns nil');

  if failures = 0 then WriteLn('all imageload checks passed')
  else WriteLn(failures, ' imageload check(s) failed');
  Halt(Ord(failures <> 0));
end.
