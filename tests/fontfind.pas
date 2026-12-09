{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program fontfind;

{** The font discovery test. Resolves a default font through PgFindFont and
  checks that it names a real file, then checks that PGUI_FONT overrides the
  choice. Needs no display. Exits non-zero on a failed check. }

{$mode objfpc}{$H+}

uses
  SysUtils, ctypes, pgfontfind;

{ the RTL has no cross-platform env setter on this target, so bind libc's. }
function setenv(name, value: PChar; overwrite: cint): cint; cdecl;
  external 'c' name 'setenv';

var
  failures: LongInt = 0;
  path: String;

begin
  { the default pick must be a readable file }
  path := PgFindFont('');
  if (path <> '') and FileExists(path) then
    WriteLn('ok   default font = "', path, '"')
  else begin
    WriteLn('FAIL default font = "', path, '" (not a readable file)');
    Inc(failures);
  end;

  { PGUI_FONT, when it names a real file, must win over discovery. Point it at
    the file discovery just found, so the test needs no font of its own. }
  if path <> '' then begin
    setenv('PGUI_FONT', PChar(path), 1);
    if PgFindFont('monospace') = path then
      WriteLn('ok   PGUI_FONT override = "', path, '"')
    else begin
      WriteLn('FAIL PGUI_FONT override did not win');
      Inc(failures);
    end;
  end;

  if failures = 0 then
    WriteLn('all font checks passed')
  else begin
    WriteLn(failures, ' font check(s) failed');
    Halt(1);
  end;
end.
