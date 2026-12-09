{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program app;

{** The app layer on the native backend.

  TApp owns the windows and the event pump, so this program only opens windows,
  fills their content, and runs. No hand-rolled hit test, event translation, or
  redraw loop: the shell does all of that. The main window's New Window button
  opens another window, each window's close box closes just that window, Quit ends
  the program, and the app stops when the last window closes.

  With no argument it runs interactively under Xephyr. With --shot it opens the
  main window and a child, paints them, saves build/app.bmp and build/app-child.bmp,
  and exits, so a headless run can check the shell binds and paints. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgapp, SysUtils;

const
  MainFlags  = [wfClose, wfZoom, wfGrow, wfDrag];
  ChildFlags = [wfClose, wfGrow, wfDrag];

var
  host:       TSdlHost;
  theme:      TTheme;
  theApp:        TApp;
  childCount: LongInt = 0;

procedure BuildChild(w: TWindow; n: LongInt);
begin
  TLabel.Create(w.Content, 'Child window ' + IntToStr(n) + '.', 8, 8);
  TLabel.Create(w.Content, 'Its close box closes just this one.', 8, 28);
end;

procedure DoNewWindow(sender: TWidget);
var
  w: TWindow;
begin
  Inc(childCount);
  w := theApp.NewWindow('Child ' + IntToStr(childCount), ChildFlags, 280, 150);
  if w <> nil then BuildChild(w, childCount);
end;

procedure DoQuit(sender: TWidget);
begin
  theApp.Quit;
end;

procedure BuildMain(w: TWindow);
var
  bNew, bQuit: TButton;
begin
  TLabel.Create(w.Content, 'Main window. The shell owns the event pump.', 8, 8);
  TLabel.Create(w.Content, 'Drag the title bar, pull an edge, close the box.', 8, 28);

  bNew := TButton.Create(w.Content, 'New Window', 8, 56, 120, 28);
  bNew.OnClick := @DoNewWindow;

  bQuit := TButton.Create(w.Content, 'Quit', 140, 56, 90, 28);
  bQuit.IsDefault := True;
  bQuit.OnClick := @DoQuit;
end;

var
  mainWin, child: TWindow;
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TSdlHost.Create('assets/fonts/DejaVuSans.ttf', 15);
  if not host.Ready then begin
    WriteLn('host init failed (no display?)');
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;
  theApp := TApp.Create(host, theme);

  mainWin := theApp.NewWindow('PGUI App', MainFlags, 440, 180);
  if mainWin = nil then begin
    WriteLn('open window failed');
    theApp.Free; theme.Free; host.Free;
    Halt(2);
  end;
  BuildMain(mainWin);

  if shot then begin
    Inc(childCount);
    child := theApp.NewWindow('Child 1', ChildFlags, 280, 150);
    BuildChild(child, 1);
    theApp.PaintAll;
    if host.SaveShot(theApp.HostId(mainWin), 'build/app.bmp') and
       host.SaveShot(theApp.HostId(child), 'build/app-child.bmp') then
      WriteLn('wrote build/app.bmp and build/app-child.bmp')
    else
      WriteLn('screenshot failed');
    theApp.Free; theme.Free; host.Free;
    WriteLn('ok');
    Halt(0);
  end;

  theApp.Run;

  theApp.Free;
  theme.Free;
  host.Free;
  WriteLn('ok');
end.
