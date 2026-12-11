{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program cocoaapp;

{** The app shell over the Cocoa backend (Arc 25, M25.4).

  It runs TApp on a TCocoaHost: opens a window with widgets, a top-mode menu bar
  through the pgmenumac bridge, and checks the NSPasteboard clipboard round-trips.
  The shot goes through the host, so it needs no visible window. This proves the
  Cocoa host satisfies the shell's TWindowHost contract.

  macOS only; off Darwin it prints a notice and exits 77, the skip code. }

{$mode objfpc}{$H+}
{$IFDEF DARWIN}{$modeswitch objectivec1}{$ENDIF}

uses
  pgtheme, pghost, pghostcocoa, pgfontnative, pgui, pgmenu, pgapp, pgmenumac,
  pgclip
  {$IFDEF DARWIN}, CocoaAll{$ENDIF};

const
  MainFlags = [wfClose, wfZoom, wfGrow, wfDrag];

var
  host: TCocoaHost;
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
  TLabel.Create(w.Content, 'TApp runs on the Cocoa host.', 8, 8);
  TLabel.Create(w.Content, 'Menu bar through the pgmenumac bridge.', 8, 28);
  b := TButton.Create(w.Content, 'Quit', 8, 56, 90, 28);
  b.IsDefault := True;
  b.OnClick := @DoQuit;
end;

var
  mainWin: TWindow;
  shot: Boolean;
begin
  {$IFNDEF DARWIN}
  WriteLn('cocoaapp: skipped (macOS only)');
  Halt(77);
  {$ENDIF}

  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TCocoaHost.Create('assets/fonts/DejaVuSans.ttf', 15);
  if not host.Ready then begin
    WriteLn('host init failed: ', host.LastError);
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;
  theApp := TApp.Create(host, theme);
  theApp.MenuMode := mmTop;
  theApp.DefaultMenu := BuildMenu;

  mainWin := theApp.NewWindow('PGUI Cocoa App', MainFlags, 440, 180);
  if mainWin = nil then begin
    WriteLn('open window failed');
    theApp.Free; theme.Free; host.Free;
    Halt(2);
  end;
  BuildMain(mainWin);

  { the clipboard round-trips through NSPasteboard }
  ClipSet('pgui cocoa clip');
  if ClipGet <> 'pgui cocoa clip' then begin
    WriteLn('clipboard round-trip failed: got "', ClipGet, '"');
    theApp.Free; theme.Free; host.Free;
    Halt(1);
  end;
  WriteLn('clipboard ok');

  theApp.Pump;
  theApp.PaintAll;

  {$IFDEF DARWIN}
  { top mode plus the pgmenumac hook is the real system bar }
  if not theApp.NativeMenuBar then begin
    WriteLn('native menu bar not active');
    theApp.Free; theme.Free; host.Free;
    Halt(1);
  end;
  if NSApplication.sharedApplication.mainMenu = nil then begin
    WriteLn('NSApp.mainMenu not set');
    theApp.Free; theme.Free; host.Free;
    Halt(1);
  end;
  WriteLn('native menu ok');
  {$ENDIF}

  if shot then begin
    if host.SaveShot(theApp.HostId(mainWin), 'build/cocoaapp.png') then
      WriteLn('wrote build/cocoaapp.png')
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
