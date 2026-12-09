{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program menuapp;

{** A menu bar routed through the app layer, in frame or top mode.

  The window gets a menu bar through app.SetMenu. In frame mode the shell draws
  it below the title bar; in top mode it appears in the shared strip pinned to
  the top of the screen, reflecting the active window's menus. Either way,
  choosing an item delivers its command to the window's OnCommand: File > New Doc
  opens a child window, File > Quit ends the app, and the Edit items change the
  label.

  Usage: menuapp [frame|top] [--shot]

  With no --shot it runs interactively under Xephyr. In either mode F10 focuses
  the menu bar and the arrows, Enter, and Escape drive its menus from the
  keyboard. With --shot it sets the label through a command, then drives the bar
  by keyboard (F10 then Down) to drop a menu before the capture: frame mode saves
  the window with the menu over its content as build/menuapp.bmp, top mode saves
  the grown strip as build/menuapp-top.bmp. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgmenu, pgapp,
  sdl3, SysUtils;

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

{ Push a key-down into the SDL queue, targeted at a window, so --shot can drive
  the menu by keyboard through the same pump the interactive path uses. }
procedure PushKey(win: TPgWindowId; scancode: LongWord);
var
  e: TSDL_Event;
begin
  FillChar(e, SizeOf(e), 0);
  e.Etype := SDL_EVENT_KEY_DOWN;
  e.Key.Etype := SDL_EVENT_KEY_DOWN;
  e.Key.WindowID := win;
  e.Key.Scancode := scancode;
  e.Key.Down := 1;
  SDL_PushEvent(@e);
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
  shot, topMode: Boolean;
  i: LongInt;
  a, shotPath: String;
  shotId: TPgWindowId;
begin
  shot := False;
  topMode := False;
  for i := 1 to ParamCount do begin
    a := ParamStr(i);
    if a = '--shot' then shot := True
    else if a = 'top' then topMode := True
    else if a = 'frame' then topMode := False;
  end;

  host := TSdlHost.Create('assets/fonts/DejaVuSans.ttf', 15);
  if not host.Ready then begin
    WriteLn('host init failed (no display?)');
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;
  theApp := TApp.Create(host, theme);
  if topMode then theApp.MenuMode := mmTop;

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
    { top mode: capture the shared strip, which shows the window's bar. frame
      mode: capture the window, with the bar below its title. }
    if topMode then begin
      { drive the strip from the keyboard: F10 focuses the bar, Down drops the
        active window's first menu. The keys go through the real SDL queue and
        the app pump, so the shot proves the whole keyboard path headless. The
        drop resizes the strip; the renderer follows a resize a frame late, so
        pump once more to let the resize settle, then repaint before the read. }
      PushKey(theApp.MenuStripId, SDL_SCANCODE_F10);
      PushKey(theApp.MenuStripId, SDL_SCANCODE_DOWN);
      theApp.Pump;
      theApp.Pump;
      theApp.PaintAll;
      shotPath := 'build/menuapp-top.bmp';
      shotId := theApp.MenuStripId;
    end else begin
      { frame mode: drive the window's own bar the same way. The dropped panel
        overlays the content, so no resize and no second pump is needed. }
      PushKey(theApp.HostId(mainWin), SDL_SCANCODE_F10);
      PushKey(theApp.HostId(mainWin), SDL_SCANCODE_DOWN);
      theApp.Pump;
      theApp.PaintAll;
      shotPath := 'build/menuapp.bmp';
      shotId := theApp.HostId(mainWin);
    end;
    if host.SaveShot(shotId, shotPath) then
      WriteLn('wrote ', shotPath)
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
