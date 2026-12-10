{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program menumode;

{** The menu-bar mode resolver test. Checks that frame and top map directly, that
  auto, an empty string, and an unknown value follow the platform default, and
  that a per-app [pgui "app"] subsection overrides the general [pgui]. Needs no
  display. Exits non-zero on the first failed check. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgconfig, pgapp;

var
  failures: LongInt = 0;

procedure CheckMode(const what: String; got, want: TMenuMode);
begin
  if got = want then
    WriteLn('ok   ', what)
  else begin
    WriteLn('FAIL ', what, ' got ', Ord(got), ' want ', Ord(want));
    Inc(failures);
  end;
end;

const
  Sample =
    '[pgui]'             + LineEnding +
    '    menubar = frame'+ LineEnding +
    '[pgui "topapp"]'    + LineEnding +
    '    menubar = top'  + LineEnding;

var
  cfg:  TPgConfig;
  path: String;
  f:    Text;
  auto: TMenuMode;
begin
  { direct value mapping }
  CheckMode('frame maps to mmFrame', PgMenuMode('frame'), mmFrame);
  CheckMode('top maps to mmTop', PgMenuMode('top'), mmTop);
  CheckMode('case and spaces tolerated', PgMenuMode('  TOP '), mmTop);

  { auto, empty, and unknown resolve through the platform default, whatever it is
    on this machine }
  auto := PgAutoMenuMode;
  if (auto <> mmFrame) and (auto <> mmTop) then begin
    WriteLn('FAIL PgAutoMenuMode returned a bad value');
    Inc(failures);
  end else
    WriteLn('ok   PgAutoMenuMode = ', Ord(auto), ' (0 frame, 1 top)');
  CheckMode('auto follows the platform', PgMenuMode('auto'), auto);
  CheckMode('empty follows the platform', PgMenuMode(''), auto);
  CheckMode('unknown follows the platform', PgMenuMode('wat'), auto);

  { config: a per-app subsection overrides the general [pgui] }
  path := 'build/test-menumode';
  Assign(f, path); Rewrite(f); Write(f, Sample); Close(f);
  cfg := TPgConfig.CreateFromFile(path);
  CheckMode('app override reads top',
    PgMenuMode(cfg.GetApp('topapp', 'menubar', 'auto')), mmTop);
  CheckMode('other app falls back to frame',
    PgMenuMode(cfg.GetApp('other', 'menubar', 'auto')), mmFrame);
  cfg.Free;

  if failures = 0 then begin
    WriteLn('all menumode checks passed');
    Halt(0);
  end else begin
    WriteLn(failures, ' menumode check(s) failed');
    Halt(1);
  end;
end.
