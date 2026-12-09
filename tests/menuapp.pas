{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program menuapp;

{** A menu bar routed through the app layer.

  The window gets a menu bar through app.SetMenu; the shell draws it in the frame
  below the title bar and routes its events. Choosing an item delivers its command
  to the window's OnCommand: File > New Doc opens a child window, File > Quit ends
  the app, and the Edit items change the label.

  With no argument it runs interactively under Xephyr. With --shot it sets the
  label through a command, paints, saves build/menuapp.bmp, and exits. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgmenu, pgapp, SysUtils;

const
  cmdNew   = 1;
  cmdQuit  = 2;
  cmdHello = 10;
  cmdClear = 11;

  MainFlags = [wfClose, wfZoom, wfGrow, wfDrag];
  DocFlags  = [wfClose, wfGrow, wfDrag];

var
  host:   TSdlHost;
  theme:  TTheme;
  theApp: TApp;
  lbl:    TLabel;
  childN: LongInt = 0;

procedure OnCommand(sender: TWidget; command: LongInt);
var
  w: TWindow;
begin
  case command of
    cmdNew:
      begin
        Inc(childN);
        w := theApp.NewWindow('Doc ' + IntToStr(childN), DocFlags, 240, 140);
        if w <> nil then
          TLabel.Create(w.Content, 'Document ' + IntToStr(childN) + '.', 8, 8);
      end;
    cmdQuit:
      theApp.Quit;
    cmdHello:
      lbl.Caption := 'Hello from the Edit menu.';
    cmdClear:
      lbl.Caption := '(cleared)';
  end;
end;

procedure BuildMenu(w: TWindow);
var
  bar: TMenuBar;
  m: TMenu;
begin
  bar := TMenuBar.Create;
  m := bar.AddMenu('File');
  m.AddItem('New Doc', cmdNew);
  m.AddSeparator;
  m.AddItem('Quit', cmdQuit);
  m := bar.AddMenu('Edit');
  m.AddItem('Say Hello', cmdHello);
  m.AddItem('Clear', cmdClear);
  theApp.SetMenu(w, bar);
  w.OnCommand := @OnCommand;
end;

var
  mainWin: TWindow;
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

  mainWin := theApp.NewWindow('PGUI Menu App', MainFlags, 460, 240);
  if mainWin = nil then begin
    WriteLn('open window failed');
    theApp.Free; theme.Free; host.Free;
    Halt(2);
  end;
  lbl := TLabel.Create(mainWin.Content, 'Pick from File or Edit above.', 8, 8);
  lbl.SetBounds(8, 8, 300, 24);
  BuildMenu(mainWin);

  if shot then begin
    OnCommand(nil, cmdHello);
    theApp.PaintAll;
    if host.SaveShot(theApp.HostId(mainWin), 'build/menuapp.bmp') then
      WriteLn('wrote build/menuapp.bmp')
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
