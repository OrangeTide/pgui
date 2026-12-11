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

  The window carries an OK button, so a shot can show that widget focus and menu
  focus never show at once: Tab rings the button, F10 moves focus to the bar and
  the ring hides.

  With no --shot it runs interactively under Xephyr. In either mode F10 focuses
  the menu bar and the arrows, Enter, and Escape drive its menus from the
  keyboard. With --shot it drives the bar by keyboard before each capture. Frame
  mode writes build/menuapp-focus.bmp (the button ringed, menu idle) and
  build/menuapp.bmp (the menu dropped, the ring gone). Top mode writes
  build/menuapp-doc.bmp (the document, its ring gone while the strip has focus)
  and build/menuapp-top.bmp (the grown strip showing the open menu). }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgmenu, pgapp,
  pgmenumac, sdl3, SysUtils;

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
  { a focusable control, so a shot can show widget focus and the menu focus not
    overlapping: Tab rings this button, F10 moves focus to the bar and hides it. }
  TButton.Create(mainWin.Content, 'OK', 8, 40, 80, 28);
  BuildMenu(mainWin);

  if shot then begin
    OnCommand(nil, cmdHello);
    theApp.PaintAll;
    { top mode: capture the shared strip, which shows the window's bar. frame
      mode: capture the window, with the bar below its title. }
    if topMode and theApp.NativeMenuBar then begin
      { the OS menu bar is in use (macOS, pgmenumac linked), so there is no drawn
        strip to drive or capture: the menu lives in the system bar outside the
        window. Shoot the document window on its own. }
      theApp.PaintAll;
      shotPath := 'build/menuapp-top.bmp';
      shotId := theApp.HostId(mainWin);
    end else if topMode then begin
      { focus the document's OK button first (Tab), so the shot can show its ring
        vanish once F10 moves the keyboard focus to the strip, even though the two
        live in different windows. Then F10 focuses the bar and Down drops its
        first menu. The keys go through the real SDL queue and the app pump, so
        the shot proves the whole keyboard path headless. The drop resizes the
        strip; the renderer follows a resize a frame late, so pump once more to
        let the resize settle, then repaint before the read. }
      PushKey(theApp.HostId(mainWin), SDL_SCANCODE_TAB);
      theApp.Pump;
      PushKey(theApp.MenuStripId, SDL_SCANCODE_F10);
      PushKey(theApp.MenuStripId, SDL_SCANCODE_DOWN);
      theApp.Pump;
      theApp.Pump;
      theApp.PaintAll;
      { the document, whose OK button's ring is now suppressed while the strip
        holds the keyboard focus. }
      host.SaveShot(theApp.HostId(mainWin), 'build/menuapp-doc.bmp');
      shotPath := 'build/menuapp-top.bmp';
      shotId := theApp.MenuStripId;
    end else begin
      { frame mode shows the two focus owners in one window. First Tab to focus
        the OK button and capture it with its ring, the menu idle. }
      PushKey(theApp.HostId(mainWin), SDL_SCANCODE_TAB);
      theApp.Pump;
      theApp.PaintAll;
      host.SaveShot(theApp.HostId(mainWin), 'build/menuapp-focus.bmp');
      { then F10 gives the bar the focus and Down drops a menu; the button's ring
        is suppressed while the menu owns the keyboard. The panel overlays the
        content, so no resize and no second pump is needed. }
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
