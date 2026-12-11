{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program x11app;

{** The app shell over the X11 backend (Arc 22, X4).

  It runs TApp on a TX11Host: opens a window with widgets and a frame-mode menu
  bar, and checks the CLIPBOARD selection round-trips through the pgclip hooks the
  host wires. The shot goes through the host, so it needs no visible window. This
  proves the X11 host satisfies the shell's TWindowHost contract, the same check
  the cocoaapp test makes for the Cocoa host.

  Linux only; off Linux it prints a notice and exits 77, the skip code. }

{$mode objfpc}{$H+}

uses
  pgtheme, pghost, pghostx11, pgfontnative, pgui, pgmenu, pgapp, pgclip;

const
  MainFlags = [wfClose, wfZoom, wfGrow, wfDrag];

var
  host: TX11Host;
  theme: TTheme;
  theApp: TApp;

procedure DoQuit(sender: TWidget);
begin
  theApp.Quit;
end;

function BuildMenu: TMenuBar;
var
  m: TMenu;
begin
  BuildMenu := TMenuBar.Create;
  m := BuildMenu.AddMenu('File');
  m.AddItem('New', 1);
  m.AddSeparator;
  m.AddItem('Quit', PgMenuQuitCommand);
end;

procedure BuildMain(w: TWindow);
var
  b: TButton;
begin
  TLabel.Create(w.Content, 'TApp runs on the X11 host.', 8, 8);
  TLabel.Create(w.Content, 'Software canvas, XPutImage, no SDL.', 8, 28);
  b := TButton.Create(w.Content, 'Quit', 8, 56, 90, 28);
  b.IsDefault := True;
  b.OnClick := @DoQuit;
end;

var
  mainWin: TWindow;
  shot: Boolean;
begin
  {$IFNDEF LINUX}
  WriteLn('x11app: skipped (Linux only)');
  Halt(77);
  {$ENDIF}

  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TX11Host.Create('assets/fonts/DejaVuSans.ttf', 15);
  if not host.Ready then begin
    WriteLn('host init failed: ', host.LastError);
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;
  theApp := TApp.Create(host, theme);
  theApp.MenuMode := mmFrame;
  theApp.DefaultMenu := BuildMenu;

  mainWin := theApp.NewWindow('PGUI X11 App', MainFlags, 440, 200);
  if mainWin = nil then begin
    WriteLn('open window failed');
    theApp.Free; theme.Free; host.Free;
    Halt(2);
  end;
  BuildMain(mainWin);

  { the clipboard round-trips through the CLIPBOARD selection }
  ClipSet('pgui x11 clip');
  if ClipGet <> 'pgui x11 clip' then begin
    WriteLn('clipboard round-trip failed: got "', ClipGet, '"');
    theApp.Free; theme.Free; host.Free;
    Halt(1);
  end;
  WriteLn('clipboard ok');

  theApp.Pump;
  theApp.PaintAll;

  if shot then begin
    if host.SaveShot(theApp.HostId(mainWin), 'build/x11app.png') then
      WriteLn('wrote build/x11app.png')
    else
      WriteLn('screenshot failed');
    theApp.Free; theme.Free; host.Free;
    WriteLn('ok');
    Halt(0);
  end;

  theApp.Run;
  theApp.Free; theme.Free; host.Free;
  WriteLn('ok');
end.
