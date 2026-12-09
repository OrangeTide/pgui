{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfontfind;

{** Find a default font, so an app needs no hardcoded font path.

  PgFindFont returns a readable TrueType file, or an empty string when it finds
  none. It looks in order: the PGUI_FONT environment variable, fontconfig's pick
  for a family (via fc-match), the font vendored next to the executable or in the
  current directory, and a short list of common system locations. No font path is
  baked into the source; every candidate is checked at run time.

  This keeps a machine's font layout out of the code and out of the build, and
  lets a program built anywhere still open a window. A caller that wants a
  specific font passes its path to the host directly instead. }

{$mode objfpc}{$H+}

interface

{** a usable TrueType path, or '' if none is found. prefer names a fontconfig
  family to try first (for example 'monospace'); '' means a default sans. }
function PgFindFont(const prefer: String = ''): String;

implementation

uses
  SysUtils, ctypes, Unix;

{ Read the environment through libc, so a value set in this process (not only one
  inherited at startup) is seen too. }
function getenv(name: PChar): PChar; cdecl; external 'c' name 'getenv';

function EnvVar(const name: String): String;
var
  p: PChar;
begin
  p := getenv(PChar(name));
  if p = nil then EnvVar := '' else EnvVar := String(p);
end;

{ Return path if it names an existing file, else ''. }
function IfFile(const path: String): String;
begin
  if (path <> '') and FileExists(path) then IfFile := path else IfFile := '';
end;

{ Ask fontconfig for a family's file through fc-match. Returns '' if fc-match is
  absent, fails, or names no readable file. }
function FcMatch(const family: String): String;
var
  f: Text;
  line, fam, cmd: String;
begin
  FcMatch := '';
  if family = '' then fam := 'sans-serif' else fam := family;
  cmd := 'fc-match --format=%{file} ' + fam + ' 2>/dev/null';
  line := '';
  try
    POpen(f, cmd, 'r');
    if not Eof(f) then ReadLn(f, line);
    PClose(f);
  except
    Exit;
  end;
  FcMatch := IfFile(Trim(line));
end;

function PgFindFont(const prefer: String): String;
var
  exeDir, r: String;
  i: LongInt;
const
  common: array[0..5] of String = (
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/TTF/DejaVuSans.ttf',
    '/usr/share/fonts/dejavu/DejaVuSans.ttf',
    '/usr/local/share/fonts/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/freefont/FreeSans.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf'
  );
begin
  { 1. an explicit choice from the environment wins }
  r := IfFile(EnvVar('PGUI_FONT'));
  if r <> '' then Exit(r);

  { 2. fontconfig's pick for the family }
  r := FcMatch(prefer);
  if r <> '' then Exit(r);

  { 3. the vendored font, next to the binary (installed under ../share) or in
    the current directory (an in-tree run) }
  exeDir := ExtractFilePath(ParamStr(0));
  r := IfFile(exeDir + '../share/pgui/assets/fonts/DejaVuSans.ttf');
  if r <> '' then Exit(r);
  r := IfFile(exeDir + 'assets/fonts/DejaVuSans.ttf');
  if r <> '' then Exit(r);
  r := IfFile('assets/fonts/DejaVuSans.ttf');
  if r <> '' then Exit(r);

  { 4. common system locations }
  for i := 0 to High(common) do begin
    r := IfFile(common[i]);
    if r <> '' then Exit(r);
  end;

  PgFindFont := '';
end;

end.
