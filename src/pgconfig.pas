{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgconfig;

{** The settings reader: a gitconfig-style parser over the XDG config file.

  The format is gitconfig, not INI. A file is a list of sections, each a
  [section] or [section "subsection"] header followed by key = value lines. A key
  may repeat, giving a multi-valued key. A line whose first non-blank character is
  # or ; is a comment. Section and key names compare case-insensitively; a
  subsection compares exactly, as in git.

  Config lives at $XDG_CONFIG_HOME/pgui/config, default ~/.config/pgui/config.
  The file is optional: with no file, or no match, every lookup returns the
  default it was handed. A path value may lead with ~ for the home directory and
  may name environment variables as $VAR, optionally brace-wrapped; GetPath
  expands them, Get returns the raw value.

  A lookup can fall back from the specific to the general: GetFallback reads
  [section "subsection"] first, then the bare [section]. The settings PGUI reads
  at startup live in [pgui]: menubar (frame, top, or auto) and theme. A program
  overrides those for itself in a [pgui "app"] subsection, where app is its
  PgAppName; GetApp resolves [pgui "app"] over [pgui] over the default, so a user
  keeps common settings in [pgui] and tweaks one app without copying the rest. }

{$mode objfpc}{$H+}

interface

type
  TStrArr = array of String;

  TCfgLine = record
    Sec, Sub, Key, Val: String;
  end;

  {** Reads settings from a gitconfig-style file. Safe to create when no file
    exists: Loaded is then False and every lookup returns its default. }
  TPgConfig = class
  private
    FLines:     array of TCfgLine;
    FConfigDir: String;
    FLoaded:    Boolean;
    procedure LoadFile(const path: String);
  public
    {** load the default XDG config file if it is present. }
    constructor Create;
    {** load a named file, for tests and explicit paths. }
    constructor CreateFromFile(const path: String);

    {** the first value of a key, or default when it is absent. An empty
      subsection names the bare [section]. }
    function Get(const section, subsection, key, default: String): String;
    {** like Get, but falls back from [section "subsection"] to [section]. }
    function GetFallback(const section, subsection, key, default: String): String;
    {** a PGUI startup setting, letting a per-app [pgui "app"] subsection override
      the general [pgui], then falling to the default. Pass the app identity from
      PgAppName. This is GetFallback fixed to the [pgui] section. }
    function GetApp(const app, key, default: String): String;
    {** every value of a repeated key, in file order. }
    function GetValues(const section, subsection, key: String): TStrArr;
    {** the distinct subsections present under a section. }
    function Subsections(const section: String): TStrArr;
    {** a path value with a leading ~ and any $VAR expanded. }
    function GetPath(const section, subsection, key, default: String): String;

    property ConfigDir: String read FConfigDir;
    property Loaded: Boolean read FLoaded;
  end;

{** expand a leading ~ (home) and $VAR references, bare or brace-wrapped. }
function PgExpandPath(const p: String): String;
{** the PGUI config directory: $XDG_CONFIG_HOME/pgui, or ~/.config/pgui. }
function PgConfigDir: String;
{** the PGUI config file path, inside PgConfigDir. }
function PgConfigFile: String;
{** the app identity for a per-app [pgui "app"] override: the explicit name when
  given, else the executable's base name without its extension. Subsections match
  exactly, so the name's case matters. }
function PgAppName(const explicit: String = ''): String;

implementation

uses
  SysUtils, Classes;

{ ---- directories and expansion ---- }

{ The home directory, from HOME, falling back to the RTL's notion of it, which
  also covers Windows. }
function HomeDir: String;
begin
  HomeDir := GetEnvironmentVariable('HOME');
  if HomeDir = '' then
    HomeDir := ExcludeTrailingPathDelimiter(GetUserDir);
end;

function PgConfigDir: String;
var
  base: String;
begin
  base := GetEnvironmentVariable('XDG_CONFIG_HOME');
  if base = '' then
    base := IncludeTrailingPathDelimiter(HomeDir) + '.config';
  PgConfigDir := IncludeTrailingPathDelimiter(base) + 'pgui';
end;

function PgConfigFile: String;
begin
  PgConfigFile := IncludeTrailingPathDelimiter(PgConfigDir) + 'config';
end;

function PgAppName(const explicit: String = ''): String;
begin
  if explicit <> '' then
    PgAppName := explicit
  else
    PgAppName := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
end;

function PgExpandPath(const p: String): String;
var
  s, name, res: String;
  i, j: LongInt;
begin
  s := p;
  if s = '~' then
    s := HomeDir
  else if (Length(s) >= 2) and (s[1] = '~') and (s[2] = '/') then
    s := IncludeTrailingPathDelimiter(HomeDir) + Copy(s, 3, MaxInt);

  res := '';
  i := 1;
  while i <= Length(s) do begin
    if (s[i] = '$') and (i < Length(s)) then begin
      name := '';
      if s[i + 1] = '{' then begin
        j := i + 2;
        while (j <= Length(s)) and (s[j] <> '}') do begin
          name := name + s[j];
          Inc(j);
        end;
        res := res + GetEnvironmentVariable(name);
        i := j + 1;   { skip the closing brace }
      end else begin
        j := i + 1;
        while (j <= Length(s)) and (s[j] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) do begin
          name := name + s[j];
          Inc(j);
        end;
        if name <> '' then begin
          res := res + GetEnvironmentVariable(name);
          i := j;
        end else begin
          res := res + s[i];   { a lone $ }
          Inc(i);
        end;
      end;
    end else begin
      res := res + s[i];
      Inc(i);
    end;
  end;
  PgExpandPath := res;
end;

{ ---- parsing ---- }

{ Cut a trailing inline comment from a value: everything from the first # or ;
  onward. Values are unquoted, so this is a plain scan. }
{ Drop a trailing inline comment from an already-trimmed value. A '#' or ';'
  begins a comment only when whitespace precedes it, so a value that is itself a
  marked token, such as a '#rrggbb' colour, is kept whole instead of truncating
  to empty. }
function StripInlineComment(const v: String): String;
var
  i: LongInt;
begin
  for i := 2 to Length(v) do
    if ((v[i] = '#') or (v[i] = ';')) and ((v[i - 1] = ' ') or (v[i - 1] = #9)) then begin
      StripInlineComment := TrimRight(Copy(v, 1, i - 1));
      exit;
    end;
  StripInlineComment := v;
end;

{ Split a header's inside (between the brackets) into a section and an optional
  subsection. Handles [sec], [sec "sub"], and the unquoted [sec sub]. }
function ParseHeader(const inside: String; out sec, sub: String): Boolean;
var
  sp, q1, q2: LongInt;
  s: String;
begin
  s := Trim(inside);
  sub := '';
  sp := Pos(' ', s);
  if sp = 0 then begin
    sec := s;
    ParseHeader := sec <> '';
    exit;
  end;
  sec := Trim(Copy(s, 1, sp - 1));
  q1 := Pos('"', s);
  if q1 > 0 then begin
    q2 := Pos('"', Copy(s, q1 + 1, Length(s)));
    if q2 > 0 then sub := Copy(s, q1 + 1, q2 - 1)
    else sub := Trim(Copy(s, sp + 1, Length(s)));
  end else
    sub := Trim(Copy(s, sp + 1, Length(s)));
  ParseHeader := sec <> '';
end;

procedure TPgConfig.LoadFile(const path: String);
var
  sl: TStringList;
  i, eq, n, rb: LongInt;
  line, curSec, curSub, k, v: String;
begin
  SetLength(FLines, 0);
  curSec := '';
  curSub := '';
  sl := TStringList.Create;
  try
    sl.LoadFromFile(path);
    for i := 0 to sl.Count - 1 do begin
      line := Trim(sl[i]);
      if (line = '') or (line[1] = '#') or (line[1] = ';') then Continue;
      if line[1] = '[' then begin
        { take the name between the brackets wherever the closing one sits, so a
          trailing comment after ']' does not stop the header being recognised
          and leave the keys below it bound to the previous section. }
        rb := Pos(']', line);
        if rb > 2 then
          ParseHeader(Copy(line, 2, rb - 2), curSec, curSub);
        Continue;
      end;
      eq := Pos('=', line);
      if eq = 0 then Continue;
      k := Trim(Copy(line, 1, eq - 1));
      { trim first, then strip a trailing inline comment, so the whitespace that
        separates a value from a comment is judged on the real value. }
      v := Trim(Copy(line, eq + 1, Length(line)));
      v := StripInlineComment(v);
      n := Length(FLines);
      SetLength(FLines, n + 1);
      FLines[n].Sec := curSec;
      FLines[n].Sub := curSub;
      FLines[n].Key := k;
      FLines[n].Val := v;
    end;
    FLoaded := True;
  finally
    sl.Free;
  end;
end;

{ ---- construction ---- }

constructor TPgConfig.Create;
begin
  inherited Create;
  FLoaded := False;
  FConfigDir := PgConfigDir;
  if FileExists(PgConfigFile) then
    LoadFile(PgConfigFile);
end;

constructor TPgConfig.CreateFromFile(const path: String);
begin
  inherited Create;
  FLoaded := False;
  FConfigDir := ExtractFileDir(path);
  if FileExists(path) then
    LoadFile(path);
end;

{ ---- lookup ---- }

function TPgConfig.GetValues(const section, subsection, key: String): TStrArr;
var
  i, n: LongInt;
  r: TStrArr;
begin
  SetLength(r, 0);
  for i := 0 to High(FLines) do
    if SameText(FLines[i].Sec, section) and (FLines[i].Sub = subsection)
       and SameText(FLines[i].Key, key) then begin
      n := Length(r);
      SetLength(r, n + 1);
      r[n] := FLines[i].Val;
    end;
  GetValues := r;
end;

function TPgConfig.Get(const section, subsection, key, default: String): String;
var
  a: TStrArr;
begin
  a := GetValues(section, subsection, key);
  if Length(a) > 0 then Get := a[0]
  else Get := default;
end;

function TPgConfig.GetFallback(const section, subsection, key, default: String): String;
var
  v: String;
begin
  if subsection <> '' then begin
    v := Get(section, subsection, key, #0);
    if v <> #0 then begin
      GetFallback := v;
      exit;
    end;
  end;
  GetFallback := Get(section, '', key, default);
end;

function TPgConfig.GetApp(const app, key, default: String): String;
begin
  GetApp := GetFallback('pgui', app, key, default);
end;

function TPgConfig.GetPath(const section, subsection, key, default: String): String;
begin
  GetPath := PgExpandPath(Get(section, subsection, key, default));
end;

function TPgConfig.Subsections(const section: String): TStrArr;
var
  i, j, n: LongInt;
  r: TStrArr;
  seen: Boolean;
begin
  SetLength(r, 0);
  for i := 0 to High(FLines) do
    if SameText(FLines[i].Sec, section) and (FLines[i].Sub <> '') then begin
      seen := False;
      for j := 0 to High(r) do
        if r[j] = FLines[i].Sub then begin seen := True; Break; end;
      if not seen then begin
        n := Length(r);
        SetLength(r, n + 1);
        r[n] := FLines[i].Sub;
      end;
    end;
  Subsections := r;
end;

end.
