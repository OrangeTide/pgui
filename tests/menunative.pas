{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program menunative;

{** TApp's native menu-bar seam, headless and platform-neutral.

  The real OS bridge (pgmenumac on macOS) plugs into TApp through two hooks. This
  drives that integration with stub hooks over the embedded host, so it runs
  everywhere with no display: in top mode with a hook installed, SetMenu pushes
  the active window's bar to the hook instead of opening a drawn strip, Pump
  drains chosen commands to the active window's OnCommand, and the reserved Quit
  command is turned into Quit rather than delivered. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pghost, pghostembed, pgtheme, pgui, pgmenu, pgapp;

type
  TStubCanvas = class(TCanvas)
  protected
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
  end;

procedure TStubCanvas.DoApplyClip(const r: TRect); begin end;
procedure TStubCanvas.DoDisableClip; begin end;
procedure TStubCanvas.FillRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.FrameRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.HLine(x1, x2, y: LongInt; c: TColor); begin end;
procedure TStubCanvas.VLine(x, y1, y2: LongInt; c: TColor); begin end;
procedure TStubCanvas.DrawText(x, y: LongInt; const s: String; c: TColor); begin end;
function  TStubCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * 7; end;
function  TStubCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TStubCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;

var
  failures:     LongInt = 0;
  gInstallCount: LongInt = 0;
  gInstalledBar: TMenuBar = nil;
  gInstalledName: String = '';
  gQueue:       array of LongInt;
  gDelivered:   array of LongInt;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

{ stub native-menu hooks, standing in for pgmenumac }
procedure StubSet(bar: TMenuBar; const appName: String);
begin
  Inc(gInstallCount);
  gInstalledBar := bar;
  gInstalledName := appName;
end;

function StubPoll(out cmd: LongInt): Boolean;
var
  i: LongInt;
begin
  if Length(gQueue) = 0 then begin cmd := 0; StubPoll := False; exit; end;
  cmd := gQueue[0];
  for i := 1 to High(gQueue) do gQueue[i - 1] := gQueue[i];
  SetLength(gQueue, Length(gQueue) - 1);
  StubPoll := True;
end;

procedure Enqueue(c: LongInt);
begin
  SetLength(gQueue, Length(gQueue) + 1);
  gQueue[High(gQueue)] := c;
end;

procedure OnCmd(sender: TWidget; command: LongInt);
begin
  SetLength(gDelivered, Length(gDelivered) + 1);
  gDelivered[High(gDelivered)] := command;
end;

var
  cv:    TStubCanvas;
  host:  TEmbeddedHost;
  theme: TTheme;
  app:   TApp;
  win:   TWindow;
  bar:   TMenuBar;
  defBar: TMenuBar;
  fileM: TMenu;
begin
  PgNativeMenuSetHook := @StubSet;
  PgNativeMenuPollHook := @StubPoll;

  cv := TStubCanvas.Create;
  host := TEmbeddedHost.Create(cv, 640, 480);
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);
  app.MenuMode := mmTop;

  win := app.NewWindow('Doc', [wfClose, wfDrag], 300, 200);
  win.OnCommand := @OnCmd;

  bar := TMenuBar.Create;
  fileM := bar.AddMenu('File');
  fileM.AddItem('Open', 101);
  fileM.AddItem('Close', 102);

  app.SetMenu(win, bar);

  Check(gInstallCount >= 1, 'SetMenu installs the bar through the native hook');
  Check(gInstalledBar = bar, 'the installed bar is the window''s bar');
  Check(gInstalledName <> '', 'the hook gets an application name');
  Check(app.MenuStripId = 0, 'no drawn strip window is opened');

  { a native selection polled during Pump reaches the active window's OnCommand }
  Enqueue(101);
  app.Pump;
  Check((Length(gDelivered) = 1) and (gDelivered[0] = 101),
        'a polled command is delivered to OnCommand');

  { the reserved Quit command is turned into Quit, not delivered }
  Enqueue(PgMenuQuitCommand);
  app.Pump;
  Check(Length(gDelivered) = 1, 'the Quit command is not delivered as a command');

  app.Free;
  theme.Free;
  host.Free;
  cv.Free;
  bar := nil;   { owned and freed by the app through SetMenu }

  { ---- the default bar reaches a menu-less window in top mode ---- }
  gInstalledBar := nil;
  cv := TStubCanvas.Create;
  host := TEmbeddedHost.Create(cv, 640, 480);
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);
  app.MenuMode := mmTop;
  defBar := TMenuBar.Create;
  fileM := defBar.AddMenu('File');
  fileM.AddItem('New', 1);
  fileM.AddItem('Close', 2);
  app.DefaultMenu := defBar;
  { the first window becomes active at creation, so the default installs now }
  win := app.NewWindow('Doc 1', [wfClose], 300, 200);
  Check(gInstalledBar = defBar, 'a menu-less window shows the default in the OS bar');
  app.Free;
  theme.Free;
  host.Free;
  cv.Free;
  defBar := nil;   { owned and freed by the app }

  { ---- the default bar reserves a window's menu inset in frame mode ---- }
  cv := TStubCanvas.Create;
  host := TEmbeddedHost.Create(cv, 640, 480);
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);     { frame mode by default }
  win := app.NewWindow('A', [wfClose], 300, 200);
  Check(win.MenuInset = 0, 'a menu-less window reserves no inset without a default');
  defBar := TMenuBar.Create;
  defBar.AddMenu('File').AddItem('Close', 2);
  app.DefaultMenu := defBar;
  Check(win.MenuInset = theme.MenuBarHeight,
        'setting the default gives an existing menu-less window a bar');
  win := app.NewWindow('B', [wfClose], 300, 200);
  Check(win.MenuInset = theme.MenuBarHeight, 'a new window inherits the default bar');
  app.Free;
  theme.Free;
  host.Free;
  cv.Free;
  defBar := nil;

  if failures = 0 then WriteLn('all menunative checks passed')
  else WriteLn(failures, ' menunative check(s) failed');
  Halt(Ord(failures <> 0));
end.
