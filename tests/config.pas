{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program config;

{** The config reader test. Writes a gitconfig-style file, loads it, and checks
  the merged features: sections and quoted subsections, repeated keys, comments,
  case-insensitive names, specific-to-general fallback, default values, and path
  expansion. Needs no display. Exits non-zero on the first failed check. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgconfig;

var
  failures: LongInt = 0;

procedure Check(const what, got, want: String);
begin
  if got = want then
    WriteLn('ok   ', what, ' = "', got, '"')
  else begin
    WriteLn('FAIL ', what, ' = "', got, '" want "', want, '"');
    Inc(failures);
  end;
end;

procedure CheckInt(const what: String; got, want: LongInt);
begin
  if got = want then
    WriteLn('ok   ', what, ' = ', got)
  else begin
    WriteLn('FAIL ', what, ' = ', got, ' want ', want);
    Inc(failures);
  end;
end;

const
  Sample =
    '# PGUI config, a sample for the test'          + LineEnding +
    '[pgui]'                                        + LineEnding +
    '    menubar = top      ; frame | top | auto'   + LineEnding +
    '    theme   = system7'                         + LineEnding +
    ''                                              + LineEnding +
    '; a per-app override of the general [pgui]'    + LineEnding +
    '[pgui "myapp"]'                                + LineEnding +
    '    menubar = frame'                           + LineEnding +
    ''                                              + LineEnding +
    '[font]'                                        + LineEnding +
    '    path = ~/.fonts/ui.ttf'                    + LineEnding +
    '    size = 14'                                 + LineEnding +
    ''                                              + LineEnding +
    '; a repeated key gives a multi-valued key'     + LineEnding +
    '[recent]'                                      + LineEnding +
    '    file = one.txt'                            + LineEnding +
    '    file = two.txt'                            + LineEnding +
    ''                                              + LineEnding +
    '[window "editor"]'                             + LineEnding +
    '    menubar = frame'                           + LineEnding +
    '[window "palette"]'                            + LineEnding +
    '    width = 180'                               + LineEnding +
    ''                                              + LineEnding +
    '; a trailing comment after the header must not hide the section'+ LineEnding +
    '[theme "dark"]   # the dark palette'           + LineEnding +
    '    accent = #ff8800   # a colour value, not a comment'+ LineEnding +
    '    name   = midnight'                         + LineEnding;

var
  cfg: TPgConfig;
  path: String;
  vals: TStrArr;
  subs: TStrArr;
  f: Text;
begin
  path := 'build/test-config';
  Assign(f, path);
  Rewrite(f);
  Write(f, Sample);
  Close(f);

  cfg := TPgConfig.CreateFromFile(path);
  CheckInt('loaded', Ord(cfg.Loaded), Ord(True));

  { plain keys in [pgui] }
  Check('pgui.menubar', cfg.Get('pgui', '', 'menubar', 'frame'), 'top');
  Check('pgui.theme', cfg.Get('pgui', '', 'theme', 'system7'), 'system7');

  { case-insensitive section and key names }
  Check('PGUI.MenuBar (case)', cfg.Get('PGUI', '', 'MenuBar', 'x'), 'top');

  { a missing key falls to the default }
  Check('pgui.missing', cfg.Get('pgui', '', 'nosuch', 'fallback'), 'fallback');

  { a repeated key is multi-valued }
  vals := cfg.GetValues('recent', '', 'file');
  CheckInt('recent.file count', Length(vals), 2);
  if Length(vals) = 2 then begin
    Check('recent.file[0]', vals[0], 'one.txt');
    Check('recent.file[1]', vals[1], 'two.txt');
  end;

  { quoted subsections, matched exactly }
  Check('window editor menubar', cfg.Get('window', 'editor', 'menubar', '?'), 'frame');
  Check('window palette width', cfg.Get('window', 'palette', 'width', '?'), '180');

  { fallback: the subsection has no theme, so fall to [pgui] }
  Check('window editor theme fallback',
        cfg.GetFallback('pgui', 'editor', 'theme', 'none'), 'system7');
  { fallback: the subsection has the key, so use it over the general one }
  Check('window editor menubar (specific wins)',
        cfg.GetFallback('window', 'editor', 'menubar', 'none'), 'frame');

  { distinct subsections under a section }
  subs := cfg.Subsections('window');
  CheckInt('window subsection count', Length(subs), 2);

  { a header with a trailing comment is still recognised, so its keys bind to it
    and not to the previous section }
  Check('theme dark name', cfg.Get('theme', 'dark', 'name', '?'), 'midnight');
  { a '#rrggbb' value is kept whole; only a space-separated marker is a comment }
  Check('theme dark accent', cfg.Get('theme', 'dark', 'accent', '?'), '#ff8800');

  { per-app override: [pgui "myapp"] wins over [pgui] for its own keys }
  Check('app override wins',
        cfg.GetApp('myapp', 'menubar', 'none'), 'frame');
  { another app has no subsection, so it falls back to the general [pgui] }
  Check('app falls back to [pgui]',
        cfg.GetApp('other', 'menubar', 'none'), 'top');
  { the app subsection lacks theme, so that key falls back too }
  Check('app key falls back',
        cfg.GetApp('myapp', 'theme', 'none'), 'system7');
  { a key absent from both the subsection and [pgui] returns the default }
  Check('app missing key default',
        cfg.GetApp('myapp', 'nosuch', 'def'), 'def');

  { the app identity: explicit name passes through, else the exe base name }
  Check('app name explicit', PgAppName('chosen'), 'chosen');
  Check('app name from exe', PgAppName, 'config');

{$IFDEF UNIX}
  { a path value expands a leading ~ to the home directory. HOME is set on Unix,
    so the expected home is exact; on Windows the home comes from the RTL with no
    HOME env, so the ~ check is Unix-only. }
  Check('font.path expands ~',
        cfg.GetPath('font', '', 'path', ''),
        IncludeTrailingPathDelimiter(GetEnvironmentVariable('HOME')) + '.fonts/ui.ttf');
  { and expands $VAR, bare or brace-wrapped, using HOME which is already set }
  Check('expand $VAR',
        PgExpandPath('$HOME/x'),
        GetEnvironmentVariable('HOME') + '/x');
  Check('expand brace-wrapped VAR',
        PgExpandPath('${HOME}/y'),
        GetEnvironmentVariable('HOME') + '/y');
{$ENDIF}
{$IFDEF WINDOWS}
  { $VAR expansion on Windows, against a variable the OS always sets. }
  Check('expand $VAR (win)',
        PgExpandPath('$WINDIR/x'),
        GetEnvironmentVariable('WINDIR') + '/x');
  Check('expand brace-wrapped VAR (win)',
        PgExpandPath('${WINDIR}/y'),
        GetEnvironmentVariable('WINDIR') + '/y');
{$ENDIF}

  cfg.Free;

  { a missing file is not an error; every lookup returns the default }
  cfg := TPgConfig.CreateFromFile('build/does-not-exist');
  CheckInt('missing file not loaded', Ord(cfg.Loaded), Ord(False));
  Check('missing file default', cfg.Get('pgui', '', 'menubar', 'frame'), 'frame');
  cfg.Free;

  if failures = 0 then begin
    WriteLn('ok');
    Halt(0);
  end else begin
    WriteLn(failures, ' check(s) failed');
    Halt(1);
  end;
end.
