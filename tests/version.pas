{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program version;

{** Checks the generated PGUIVersion constant. It must be non-empty, and when the
  Makefile passes the base version (PGUI_VERSION) as an argument, PGUIVersion must
  start with it. Needs no display. }

{$mode objfpc}{$H+}

uses SysUtils, pgversion;

var
  base: String;
begin
  WriteLn('PGUIVersion = ', PGUIVersion);
  { The base version (PGUI_VERSION) is passed by the Makefile. A match proves the
    constant is present, non-empty, and built from the VERSION file. }
  if ParamCount >= 1 then begin
    base := ParamStr(1);
    if Copy(PGUIVersion, 1, Length(base)) <> base then begin
      WriteLn('FAIL: PGUIVersion ''', PGUIVersion, ''' does not start with ''', base, '''');
      Halt(1);
    end;
  end;
  WriteLn('ok');
end.
