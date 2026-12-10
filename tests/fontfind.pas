{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program fontfind;

{** The font discovery test. Resolves a default font through PgFindFont and
  checks that it names a real file, then checks that PGUI_FONT overrides the
  choice. Needs no display. Exits non-zero on a failed check. }

{$mode objfpc}{$H+}

uses
  SysUtils {$IFDEF UNIX}, ctypes{$ENDIF}, pgfontfind;

{ The RTL has no cross-platform env setter, so set the variable the way each
  platform's live environment is read: libc on Unix, the Win32 API on Windows.
  pgfontfind reads it back through the matching getter, so the override is seen. }
{$IFDEF UNIX}
function setenv(name, value: PChar; overwrite: cint): cint; cdecl;
  external 'c' name 'setenv';

procedure SetEnv(const name, value: String);
begin
  setenv(PChar(name), PChar(value), 1);
end;
{$ELSE}
function SetEnvironmentVariableA(name, value: PChar): LongBool; stdcall;
  external 'kernel32' name 'SetEnvironmentVariableA';

procedure SetEnv(const name, value: String);
begin
  SetEnvironmentVariableA(PChar(name), PChar(value));
end;
{$ENDIF}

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
    SetEnv('PGUI_FONT', path);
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
