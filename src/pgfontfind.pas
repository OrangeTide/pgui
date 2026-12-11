{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfontfind;

{** Find a default font, so an app needs no hardcoded font path.

  PgFindFont returns a readable TrueType file, or an empty string when it finds
  none. It looks in order: the PGUI_FONT environment variable, then a
  platform-specific search, then the font vendored next to the executable or in
  the current directory, and a short list of common system locations. On Linux
  the platform step asks fontconfig (fc-match) for a family; on macOS, which has
  no fontconfig, it maps the family to a shipped system font; on Windows it scans
  the system Fonts directory. No font path is baked into the source; every
  candidate is checked at run time.

  This keeps a machine's font layout out of the code and out of the build, and
  lets a program built anywhere still open a window. A caller that wants a
  specific font passes its path to the host directly instead. }

{$mode objfpc}{$H+}

interface

{** a usable TrueType path, or '' if none is found. prefer names a fontconfig
  family to try first (for example 'monospace'); '' means a default sans. On
  Windows prefer is ignored, since there is no fontconfig. }
function PgFindFont(const prefer: String = ''): String;

implementation

uses
  SysUtils
  {$IFDEF UNIX}, ctypes, Unix, BaseUnix{$ENDIF}
  {$IFDEF WINDOWS}, Windows{$ENDIF};

{$IFDEF UNIX}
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
{$ELSE}
function EnvVar(const name: String): String;
begin
  { On Windows the RTL reads the live process environment. Qualify it, since the
    Windows unit also exports a GetEnvironmentVariable (the three-argument API). }
  EnvVar := SysUtils.GetEnvironmentVariable(name);
end;
{$ENDIF}

{ Return path if it names an existing file, else ''. }
function IfFile(const path: String): String;
begin
  if (path <> '') and FileExists(path) then IfFile := path else IfFile := '';
end;

{$IFDEF DARWIN}
function _NSGetExecutablePath(buf: PChar; var bufsize: cuint32): cint;
  cdecl; external 'c';
{$ENDIF}

{ The directory the running binary lives in, with a trailing path delimiter.
  ParamStr(0) can be a bare command name when the binary was found on PATH, so
  ask the OS for the real image path first; fall back to ParamStr(0) if it will
  not answer. This is what lets a vendored font sit beside an installed binary
  and be found no matter the working directory the program runs from. }
function ExeDir: String;
{$IFDEF WINDOWS}
var
  buf: array[0..1023] of Char;
  n: DWORD;
begin
  n := GetModuleFileName(0, @buf[0], Length(buf));
  if n > 0 then ExeDir := ExtractFilePath(String(PChar(@buf[0])))
  else ExeDir := ExtractFilePath(ParamStr(0));
end;
{$ELSE}
  {$IFDEF DARWIN}
var
  buf: array[0..4095] of Char;
  sz: cuint32;
  p: String;
begin
  sz := SizeOf(buf);
  if _NSGetExecutablePath(@buf[0], sz) = 0 then p := String(PChar(@buf[0]))
  else p := ParamStr(0);
  ExeDir := ExtractFilePath(ExpandFileName(p));
end;
  {$ELSE}
var
  link: String;
begin
  link := fpReadLink('/proc/self/exe');
  if link <> '' then ExeDir := ExtractFilePath(link)
  else ExeDir := ExtractFilePath(ParamStr(0));
end;
  {$ENDIF}
{$ENDIF}

{$IFDEF UNIX}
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
  { POpen forks; flush first so the child does not reprint our buffered stdout. }
  Flush(Output);
  try
    POpen(f, cmd, 'r');
    if not Eof(f) then ReadLn(f, line);
    PClose(f);
  except
    Exit;
  end;
  FcMatch := IfFile(Trim(line));
end;
{$ENDIF}

{ The platform's own pick: fontconfig on Unix, the Windows Fonts directory on
  Windows. Returns '' when the platform offers nothing. }
function PlatformFont(const prefer: String): String;
{$IFDEF WINDOWS}
var
  winDir, fontDir, r: String;
  i: LongInt;
const
  { Common fonts shipped with Windows, a sans first. }
  winFonts: array[0..4] of String = (
    'segoeui.ttf', 'arial.ttf', 'tahoma.ttf', 'verdana.ttf', 'calibri.ttf'
  );
begin
  PlatformFont := '';
  winDir := EnvVar('WINDIR');
  if winDir = '' then winDir := EnvVar('SystemRoot');
  if winDir = '' then winDir := 'C:\Windows';
  fontDir := IncludeTrailingPathDelimiter(winDir) + 'Fonts\';
  for i := 0 to High(winFonts) do begin
    r := IfFile(fontDir + winFonts[i]);
    if r <> '' then Exit(r);
  end;
end;
{$ELSE}
  {$IFDEF DARWIN}
var
  r, lp: String;
  i: LongInt;
const
  { macOS has no fontconfig, so map the requested family to a shipped system
    font. Plain .ttf files come first; FreeType reads a .ttc collection too, but
    a single face is the safer default. Geneva is the classic Mac UI face. }
  macSans: array[0..3] of String = (
    '/System/Library/Fonts/Supplemental/Arial.ttf',
    '/System/Library/Fonts/Geneva.ttf',
    '/System/Library/Fonts/Helvetica.ttc',
    '/System/Library/Fonts/SFNS.ttf'
  );
  macMono: array[0..2] of String = (
    '/System/Library/Fonts/Monaco.ttf',
    '/System/Library/Fonts/Menlo.ttc',
    '/System/Library/Fonts/Supplemental/Courier New.ttf'
  );
begin
  PlatformFont := '';
  { fontconfig is not part of macOS; try it in case it was installed, then fall
    back to the system font folders. }
  r := FcMatch(prefer);
  if r <> '' then Exit(r);
  lp := LowerCase(prefer);
  if (Pos('mono', lp) > 0) or (Pos('courier', lp) > 0) then
    for i := 0 to High(macMono) do begin
      r := IfFile(macMono[i]);
      if r <> '' then Exit(r);
    end;
  for i := 0 to High(macSans) do begin
    r := IfFile(macSans[i]);
    if r <> '' then Exit(r);
  end;
end;
  {$ELSE}
begin
  PlatformFont := FcMatch(prefer);
end;
  {$ENDIF}
{$ENDIF}

function PgFindFont(const prefer: String): String;
var
  exeDir, r: String;
  i: LongInt;
const
  common: array[0..5] of String = (
{$IFDEF WINDOWS}
    'C:\Windows\Fonts\segoeui.ttf',
    'C:\Windows\Fonts\arial.ttf',
    'C:\Windows\Fonts\tahoma.ttf',
    'C:\Windows\Fonts\verdana.ttf',
    'C:\Windows\Fonts\calibri.ttf',
    'C:\Windows\Fonts\cour.ttf'
{$ELSE}
  {$IFDEF DARWIN}
    '/System/Library/Fonts/Supplemental/Arial.ttf',
    '/System/Library/Fonts/Geneva.ttf',
    '/System/Library/Fonts/Helvetica.ttc',
    '/System/Library/Fonts/Monaco.ttf',
    '/System/Library/Fonts/SFNS.ttf',
    '/System/Library/Fonts/Supplemental/Verdana.ttf'
  {$ELSE}
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/TTF/DejaVuSans.ttf',
    '/usr/share/fonts/dejavu/DejaVuSans.ttf',
    '/usr/local/share/fonts/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/freefont/FreeSans.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf'
  {$ENDIF}
{$ENDIF}
  );
begin
  { 1. an explicit choice from the environment wins }
  r := IfFile(EnvVar('PGUI_FONT'));
  if r <> '' then Exit(r);

  { 2. the platform's own pick (fontconfig on Unix, the Fonts dir on Windows) }
  r := PlatformFont(prefer);
  if r <> '' then Exit(r);

  { 3. the vendored font, next to the binary (installed under ../share) or in
    the current directory (an in-tree run). Resolve against the binary's real
    directory, not the working directory, so a run from anywhere still finds it. }
  exeDir := '';          { settles a spurious Windows "not initialized" warning }
  exeDir := ExeDir;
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
