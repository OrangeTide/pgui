{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program menubar;

{** The menu bar, in both modes, on the native backend.

  Usage: menubar [frame|top] [--shot]

  frame draws the bar inside a window's chrome, below the title bar, so a dropped
  menu overlays the window's content. top draws the bar in PGUI's own borderless
  strip pinned to the top of the screen; when a menu drops, the strip grows down
  to hold the panel, since one window has no compositor overlay to float a panel
  over. A real top bar over a desktop, and the macOS and Linux global-menu
  integrations, are deferred; see DESIGN.md.

  With no --shot it runs interactively, the way to try it under Xephyr: click a
  title to drop its menu, drag and release to choose, Escape to quit. With --shot
  it drops the File menu, highlights an item, saves build/menubar-MODE.bmp, then
  completes a selection so the whole open-highlight-choose path runs headless. }

{$mode objfpc}{$H+}

uses
  SysUtils, sdl3, pgcanvas, pgtheme, pgmenu, pgconfig, pghost, pghostsdl,
  pgfontnative;

const
  { command ids, delivered when an item is chosen }
  cmdAbout = 1;
  cmdNew   = 101;
  cmdOpen  = 102;
  cmdClose = 103;
  cmdQuit  = 104;
  cmdCut   = 202;
  cmdCopy  = 203;
  cmdPaste = 204;

  TopWidth = 640;   { the top strip's width; a real bar spans the screen }

var
  host:  TSdlHost;
  theme: TTheme;
  bar:   TMenuBar;
  view:  TMenuView;
  topMode: Boolean;

{ ---- the menu content ---- }

procedure BuildMenus;
var
  m: TMenu;
begin
  m := bar.AddMenu('PGUI');
  m.AddItem('About PGUI', cmdAbout);

  m := bar.AddMenu('File');
  m.AddItem('New', cmdNew);
  m.AddItem('Open', cmdOpen);
  m.AddSeparator;
  m.AddItem('Close', cmdClose);
  m.AddItem('Quit', cmdQuit);

  m := bar.AddMenu('Edit');
  m.AddItem('Undo', 0, False);     { disabled, to show the dimmed state }
  m.AddSeparator;
  m.AddItem('Cut', cmdCut);
  m.AddItem('Copy', cmdCopy);
  m.AddItem('Paste', cmdPaste);
end;

{ ---- frame mode window chrome ---- }

const
  FrameFlags = [wfClose, wfZoom, wfGrow, wfDrag];

function FrameChrome(w, h: LongInt): TWindowChrome;
begin
  FrameChrome.W := w;
  FrameChrome.H := h;
  FrameChrome.Title := 'PGUI Menus';
  FrameChrome.Flags := FrameFlags;
  FrameChrome.Active := True;
end;

{ The chrome hit test for the frame window. The menu bar sits in the content
  area, so the title bar still drags and the edges still resize. user is the
  theme. }
function FrameHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var
  th: TTheme;
  wc: TWindowChrome;
  mrg: LongInt;
begin
  FrameHit := phNormal;
  th := TTheme(user);
  mrg := th.ResizeMargin;
  if (x < mrg) and (y < mrg) then FrameHit := phResizeTL
  else if (x >= w - mrg) and (y < mrg) then FrameHit := phResizeTR
  else if (x < mrg) and (y >= h - mrg) then FrameHit := phResizeBL
  else if (x >= w - mrg) and (y >= h - mrg) then FrameHit := phResizeBR
  else if y < mrg then FrameHit := phResizeT
  else if y >= h - mrg then FrameHit := phResizeB
  else if x < mrg then FrameHit := phResizeL
  else if x >= w - mrg then FrameHit := phResizeR
  else begin
    wc := FrameChrome(w, h);
    if y < th.TitleBarHeight then begin
      if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or
         PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then
        FrameHit := phNormal
      else
        FrameHit := phDrag;
    end;
  end;
end;

{ ---- drawing ---- }

{ Place the bar: across the top in top mode, below the title bar in frame mode. }
procedure LayoutBar(w, h: LongInt);
begin
  if topMode then
    view.SetBounds(Rect(0, 0, w, theme.MenuBarHeight))
  else
    view.SetBounds(Rect(0, theme.TitleBarHeight + 1, w,
                        theme.TitleBarHeight + 1 + theme.MenuBarHeight));
end;

{ Draw one frame into the window's canvas, without presenting. A headless shot
  reads the back buffer straight after this, so it captures what was drawn; a
  present first would swap the buffer and the read could come back cleared. }
procedure DrawFrame(id: TPgWindowId);
var
  cv: TCanvas;
  wc: TWindowChrome;
  cr: TRect;
  w, h: LongInt;
begin
  cv := host.CanvasOf(id);
  if cv = nil then exit;
  host.GetWindowSize(id, w, h);
  LayoutBar(w, h);

  if topMode then
    { clear the whole strip; outside the bar and panel it reads as the menu
      layer's backdrop, the single-window stand-in for a desktop overlay }
    cv.FillRect(Rect(0, 0, w, h), clLtGray)
  else begin
    wc := FrameChrome(w, h);
    theme.DrawWindow(cv, wc);
    cr := theme.ContentRect(wc);
    cv.DrawText(cr.Left + 8, cr.Top + theme.MenuBarHeight + 8,
                'Click a title to drop its menu.', clBlack);
    cv.DrawText(cr.Left + 8, cr.Top + theme.MenuBarHeight + 28,
                'Drag and release to choose. Esc to quit.', clDkGray);
  end;

  view.Draw(cv);      { the bar and any dropped panel draw on top }
end;

procedure Redraw(id: TPgWindowId);
begin
  DrawFrame(id);
  host.Present(id);
end;

{ In top mode the strip grows to hold a dropped panel and shrinks when it
  closes, since the panel cannot float outside the one window. }
procedure FitTop(id: TPgWindowId);
var
  h: LongInt;
begin
  if not topMode then exit;
  if view.IsOpen then
    h := theme.MenuBarHeight + view.PanelHeight(view.OpenIndex)
  else
    h := theme.MenuBarHeight;
  host.SetWindowSize(id, TopWidth, h);
end;

{ A resize of a borderless window reaches the renderer's back buffer a frame
  later, so a headless shot pumps events and waits for it before capturing. }
procedure SettleResize;
var
  ev: TPgEvent;
  k: LongInt;
begin
  for k := 1 to 12 do begin
    while host.PollEvent(ev) do ;
    SDL_Delay(16);
  end;
end;

{ ---- the headless shot: open, highlight, capture, then choose ---- }

procedure RunShot(id: TPgWindowId);
var
  cv: TCanvas;
  tr, ir: TRect;
  path: String;
  act: TMenuAction;
  w, h: LongInt;
begin
  cv := host.CanvasOf(id);
  host.GetWindowSize(id, w, h);
  LayoutBar(w, h);        { place the bar before any hit test reads its rects }
  view.Measure(cv);

  { drop the File menu (index 1) }
  tr := view.TitleRect(1);
  view.MouseDown((tr.Left + tr.Right) div 2, (tr.Top + tr.Bottom) div 2);
  FitTop(id);
  SettleResize;                      { let a top-mode window grow propagate }
  Redraw(id); SettleResize;          { present a frame so the viewport follows }
  Redraw(id); SettleResize;
  view.Measure(host.CanvasOf(id));   { remeasure after a top-mode resize }

  { highlight New (item 0) }
  ir := view.ItemRect(1, 0);
  view.MouseMove((ir.Left + ir.Right) div 2, (ir.Top + ir.Bottom) div 2);

  DrawFrame(id);      { draw, then capture the back buffer before any present }
  if topMode then path := 'build/menubar-top.bmp'
  else path := 'build/menubar-frame.bmp';
  if host.SaveShot(id, path) then
    WriteLn('wrote ', path)
  else
    WriteLn('screenshot failed');

  { complete the selection so the choose path runs too }
  ir := view.ItemRect(1, 0);
  act := view.MouseUp((ir.Left + ir.Right) div 2, (ir.Top + ir.Bottom) div 2);
  if act = maCommand then
    WriteLn('selected command ', view.LastCommand)
  else
    WriteLn('selection did not fire');
end;

{ ---- the interactive loop ---- }

procedure RunInteractive(id: TPgWindowId);
var
  ev: TPgEvent;
  running: Boolean;
  act: TMenuAction;
begin
  Redraw(id);
  running := True;
  while running do begin
    while host.PollEvent(ev) do
      case ev.Kind of
        peQuit, peWindowClose:
          running := False;
        peKeyDown:
          if ev.Key = SDL_SCANCODE_ESCAPE then running := False;
        peMouseDown:
          begin
            act := view.MouseDown(ev.X, ev.Y);
            if act <> maNone then begin FitTop(id); Redraw(id); end;
          end;
        peMouseMove:
          if view.MouseMove(ev.X, ev.Y) <> maNone then Redraw(id);
        peMouseUp:
          begin
            act := view.MouseUp(ev.X, ev.Y);
            if act = maCommand then begin
              WriteLn('selected command ', view.LastCommand);
              if view.LastCommand = cmdQuit then running := False;
            end;
            if act <> maNone then begin FitTop(id); Redraw(id); end;
          end;
        peWindowResized, peWindowExpose:
          Redraw(id);
      end;
    SDL_Delay(16);
  end;
end;

{ ---- main ---- }

var
  id: TPgWindowId;
  shot, modeGiven: Boolean;
  i, w0, h0: LongInt;
  a, modeStr, themeName: String;
  cfg: TPgConfig;
begin
  topMode := False;
  shot := False;
  modeGiven := False;
  for i := 1 to ParamCount do begin
    a := ParamStr(i);
    if a = 'top' then begin topMode := True; modeGiven := True; end
    else if a = 'frame' then begin topMode := False; modeGiven := True; end
    else if a = '--shot' then shot := True;
  end;

  { Config picks the mode and theme at startup. An explicit frame/top argument
    overrides it, which the headless check and a quick Xephyr run rely on. The
    file is optional; absent, the defaults stand. auto resolves to frame for now,
    per DESIGN.md. }
  cfg := TPgConfig.Create;
  if not modeGiven then begin
    modeStr := LowerCase(cfg.Get('pgui', '', 'menubar', 'frame'));
    if modeStr = 'auto' then modeStr := 'frame';
    topMode := modeStr = 'top';
  end;
  themeName := LowerCase(cfg.Get('pgui', '', 'theme', 'system7'));
  cfg.Free;

  if topMode then modeStr := 'top' else modeStr := 'frame';
  WriteLn('menubar mode=', modeStr, ' theme=', themeName);

  host := TSdlHost.Create('assets/fonts/DejaVuSans.ttf', 14);
  if not host.Ready then begin
    WriteLn('host init failed (no display?)');
    host.Free;
    Halt(2);
  end;
  { only the System 7 theme exists so far; an unknown name falls back to it }
  if themeName <> 'system7' then
    WriteLn('unknown theme "', themeName, '", using system7');
  theme := TSystem7Theme.Create;
  bar := TMenuBar.Create;
  BuildMenus;
  view := TMenuView.Create(bar, theme);

  if topMode then begin
    w0 := TopWidth; h0 := theme.MenuBarHeight;
  end else begin
    w0 := 420; h0 := 300;
  end;

  id := host.OpenWindow('PGUI Menus', w0, h0);
  if id = 0 then begin
    WriteLn('open window failed');
    view.Free; bar.Free; theme.Free; host.Free;
    Halt(2);
  end;

  if topMode then
    host.SetWindowPosition(id, 0, 0)          { pin the strip to the top }
  else
    host.SetHitTest(id, @FrameHit, theme);    { drag and resize the window }

  if shot then RunShot(id)
  else RunInteractive(id);

  view.Free;
  bar.Free;
  theme.Free;
  host.Free;
  WriteLn('ok');
end.
