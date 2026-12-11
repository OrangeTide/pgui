{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program progress;

{** The progress-bar logic test. Checks the range and clamp model, that Measure
  reports the fixed bar thickness, and that the computed fill spans none of the
  track at Min, all of it at Max, and half at the midpoint. It is output only, so
  there is no mouse, keyboard, or OnChange to exercise. The geometry needs no
  canvas, so this runs with no display. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pgui;

var
  theme:    TTheme;
  pb:       TProgressBar;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

{ the fill width for a value, read back through the public Draw seam: a tiny
  theme stub records the fill rect DrawProgress is handed. }
type
  TProbeTheme = class(TSystem7Theme)
  public
    LastTrack, LastFill: TRect;
    procedure DrawProgress(cv: TCanvas; const r, fill: TRect); override;
  end;

procedure TProbeTheme.DrawProgress(cv: TCanvas; const r, fill: TRect);
begin
  LastTrack := r;
  LastFill := fill;
end;

var
  probe: TProbeTheme;

function FillW(value: LongInt): LongInt;
begin
  pb.Value := value;
  pb.Draw(nil, probe);
  FillW := RectW(probe.LastFill);
end;

begin
  theme := TSystem7Theme.Create;
  probe := TProbeTheme.Create;

  pb := TProgressBar.Create(nil, theme);
  pb.SetBounds(0, 0, 200, 16);

  { ---- range and clamp ---- }
  Check((pb.Min = 0) and (pb.Max = 100), 'range: default min and max');
  pb.SetRange(0, 50);
  Check((pb.Min = 0) and (pb.Max = 50), 'range: set by SetRange');
  pb.SetRange(80, 10);
  Check(pb.Max >= pb.Min, 'range: max never below min');

  pb.SetRange(0, 100);
  pb.Value := 150;
  Check(pb.Value = 100, 'clamp: value pinned to max');
  pb.Value := -20;
  Check(pb.Value = 0, 'clamp: value floored at min');

  { ---- measure: the fixed thickness, width from bounds ---- }
  Check(pb.Measure(nil).Y = 16, 'measure: reports the bar thickness');

  { ---- fill geometry across a 200-wide track ---- }
  Check(FillW(0) = 0, 'fill: empty at min');
  Check(FillW(100) = 200, 'fill: full at max');
  Check(FillW(50) = 100, 'fill: half track at the midpoint');
  Check((FillW(25) = 50) and (FillW(75) = 150), 'fill: proportional between');

  pb.Free;
  probe.Free;
  theme.Free;

  if failures = 0 then WriteLn('all progress checks passed')
  else WriteLn(failures, ' progress check(s) failed');
  Halt(Ord(failures <> 0));
end.
