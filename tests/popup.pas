{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program popup;

{** The popup-menu test.

  Usage: popup [--shot]

  With no --shot it runs no-display logic checks: a TPopupMenu driven by the
  keyboard steps past a separator and a disabled item, fires the right command,
  and dismisses on Escape; the window tracks it as the active modal. With --shot
  it opens a window, pops the menu up over the content, highlights an item with a
  real Down key through the app pump, and saves build/popup.bmp. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgmenu, pgapp,
  sdl3, SysUtils;

const
  cmdCut   = 1;
  cmdCopy  = 2;
  cmdPaste = 3;
  cmdAll   = 4;

var
  lastCmd: LongInt = 0;
  failures: LongInt = 0;

procedure OnCmd(sender: TWidget; command: LongInt);
begin
  lastCmd := command;
end;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then
    WriteLn('ok   ', label_)
  else begin
    WriteLn('FAIL ', label_);
    Inc(failures);
  end;
end;

procedure Build(pop: TPopupMenu);
begin
  pop.AddItem('Cut', cmdCut);
  pop.AddItem('Copy', cmdCopy);
  pop.AddSeparator;
  pop.AddItem('Paste', cmdPaste, False);   { disabled; nav skips it }
  pop.AddItem('Select All', cmdAll);
  pop.OnCommand := @OnCmd;
end;

{ ---- no-display logic ---- }

procedure LogicChecks;
var
  theme: TTheme;
  win:   TWindow;
  pop:   TPopupMenu;
begin
  theme := TSystem7Theme.Create;
  win := TWindow.Create(theme, 'Popup', [wfClose], 320, 200);
  pop := TPopupMenu.Create(theme);
  Build(pop);

  Check(not pop.IsOpen, 'closed before ShowAt');
  pop.ShowAt(win, 10, 10);
  Check(pop.IsOpen, 'open after ShowAt');
  Check(win.ActivePopup = pop, 'the window tracks it as the active modal');

  { Down from nothing lands on the first item; Enter fires and closes }
  lastCmd := 0;
  pop.KeyPress(mkDown);
  Check(pop.KeyPress(mkEnter) = True, 'Enter is consumed');
  Check(lastCmd = cmdCut, 'Down then Enter fires the first item');
  Check(not pop.IsOpen, 'choosing closes the popup');
  Check(win.ActivePopup = nil, 'the window drops the modal on close');

  { stepping skips the separator and the disabled Paste }
  lastCmd := 0;
  pop.ShowAt(win, 10, 10);
  pop.KeyPress(mkDown);   { Cut }
  pop.KeyPress(mkDown);   { Copy }
  pop.KeyPress(mkDown);   { skip separator and disabled Paste, to Select All }
  pop.KeyPress(mkEnter);
  Check(lastCmd = cmdAll, 'stepped past separator and disabled item');

  { Up opens onto the last item }
  lastCmd := 0;
  pop.ShowAt(win, 10, 10);
  pop.KeyPress(mkUp);
  pop.KeyPress(mkEnter);
  Check(lastCmd = cmdAll, 'Up lands on the last item');

  { Escape dismisses without firing }
  lastCmd := 0;
  pop.ShowAt(win, 10, 10);
  pop.KeyPress(mkEscape);
  Check((not pop.IsOpen) and (lastCmd = 0), 'Escape dismisses, fires nothing');

  pop.Free;
  win.Free;
  theme.Free;

  if failures = 0 then
    WriteLn('all popup checks passed')
  else begin
    WriteLn(failures, ' popup check(s) failed');
    Halt(1);
  end;
end;

{ ---- visual shot ---- }

procedure PushKey(win: TPgWindowId; scancode: LongWord);
var
  ev: TSDL_Event;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Etype := SDL_EVENT_KEY_DOWN;
  ev.Key.Etype := SDL_EVENT_KEY_DOWN;
  ev.Key.WindowID := win;
  ev.Key.Scancode := scancode;
  ev.Key.Down := 1;
  SDL_PushEvent(@ev);
end;

procedure PushButton(win: TPgWindowId; x, y: LongInt; down: Boolean);
var
  ev: TSDL_Event;
begin
  FillChar(ev, SizeOf(ev), 0);
  if down then ev.Etype := SDL_EVENT_MOUSE_BUTTON_DOWN
  else ev.Etype := SDL_EVENT_MOUSE_BUTTON_UP;
  ev.Button.Etype := ev.Etype;
  ev.Button.WindowID := win;
  ev.Button.Button := SDL_BUTTON_LEFT;
  if down then ev.Button.Down := 1 else ev.Button.Down := 0;
  ev.Button.X := x;
  ev.Button.Y := y;
  SDL_PushEvent(@ev);
end;

procedure ShotRun;
var
  host:  TSdlHost;
  theme: TTheme;
  theApp: TApp;
  win:   TWindow;
  pop:   TPopupMenu;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin
    WriteLn('host init failed (no display?)');
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;
  theApp := TApp.Create(host, theme);
  win := theApp.NewWindow('Popup Menu', [wfClose, wfDrag], 300, 200);
  TLabel.Create(win.Content, 'Right-click would pop this up.', 8, 8);
  pop := TPopupMenu.Create(theme);
  Build(pop);
  pop.ShowAt(win, 40, 40);
  theApp.PaintAll;                             { measures the panel }
  PushKey(theApp.HostId(win), SDL_SCANCODE_DOWN);  { highlight the first item }
  theApp.Pump;
  theApp.PaintAll;
  if host.SaveShot(theApp.HostId(win), 'build/popup.bmp') then
    WriteLn('wrote build/popup.bmp')
  else
    WriteLn('screenshot failed');
  { the popup is still open; prove the mouse path by clicking Copy, the second
    item, through the real SDL queue. It must fire the command and close. }
  lastCmd := 0;
  PushButton(theApp.HostId(win), 60, 60, True);
  PushButton(theApp.HostId(win), 60, 60, False);
  theApp.Pump;
  if (lastCmd = cmdCopy) and (not pop.IsOpen) then
    WriteLn('ok   a mouse click chose Copy and closed the popup')
  else begin
    WriteLn('FAIL mouse click: cmd=', lastCmd, ' open=', pop.IsOpen);
    pop.Free; theApp.Free; theme.Free; host.Free;
    Halt(1);
  end;
  pop.Free;
  theApp.Free;
  theme.Free;
  host.Free;
  WriteLn('ok');
end;

var
  i: LongInt;
  shot: Boolean = False;
begin
  for i := 1 to ParamCount do
    if ParamStr(i) = '--shot' then shot := True;
  if shot then ShotRun
  else LogicChecks;
end.
