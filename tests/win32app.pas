{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program win32app;

{** The app shell over the Win32 backend (Arc 22, W4).

  It runs TApp on a TWin32Host: opens a window with widgets and a frame-mode menu
  bar, and checks the Win32 clipboard round-trips through the pgclip hooks the host
  wires. The shot goes through the host, so it needs no visible window. This proves
  the Win32 host satisfies the shell's TWindowHost contract, the same check the
  x11app and cocoaapp tests make for their hosts.

  Windows only (cross-built to Win64, run under Wine). Off Windows it prints a
  notice and exits 77, the skip code. }

{$mode objfpc}{$H+}

uses
  pgtheme, pghost, pghostwin32, pgfontnative, pgui, pgmenu, pgapp, pgclip;

const
  MainFlags = [wfClose, wfZoom, wfGrow, wfDrag];

var
  host: TWin32Host;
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
  TLabel.Create(w.Content, 'TApp runs on the Win32 host.', 8, 8);
  TLabel.Create(w.Content, 'Software canvas, StretchDIBits, no SDL.', 8, 28);
  b := TButton.Create(w.Content, 'Quit', 8, 56, 90, 28);
  b.IsDefault := True;
  b.OnClick := @DoQuit;
end;

var
  mainWin: TWindow;
  shot: Boolean;
begin
  {$IFNDEF WINDOWS}
  WriteLn('win32app: skipped (Windows only)');
  Halt(77);
  {$ENDIF}

  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TWin32Host.Create('assets/fonts/DejaVuSans.ttf', 15);
  if not host.Ready then begin
    WriteLn('host init failed: ', host.LastError);
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;
  theApp := TApp.Create(host, theme);
  theApp.MenuMode := mmFrame;
  theApp.DefaultMenu := BuildMenu;

  mainWin := theApp.NewWindow('PGUI Win32 App', MainFlags, 440, 200);
  if mainWin = nil then begin
    WriteLn('open window failed');
    theApp.Free; theme.Free; host.Free;
    Halt(2);
  end;
  BuildMain(mainWin);

  { the clipboard round-trips through CF_UNICODETEXT }
  ClipSet('pgui win32 clip');
  if ClipGet <> 'pgui win32 clip' then begin
    WriteLn('clipboard round-trip failed: got "', ClipGet, '"');
    theApp.Free; theme.Free; host.Free;
    Halt(1);
  end;
  WriteLn('clipboard ok');

  theApp.Pump;
  theApp.PaintAll;

  if shot then begin
    if host.SaveShot(theApp.HostId(mainWin), 'build/win/win32app.png') then
      WriteLn('wrote build/win/win32app.png')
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
