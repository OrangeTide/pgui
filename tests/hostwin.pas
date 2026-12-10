{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program hostwin;

{** Native host plus System 7 theme: one borderless window with real chrome.

  It opens a window through TSdlHost, draws the chrome with TSystem7Theme, and
  derives the hit test from the theme's geometry, so the title bar drags the
  window and the borders resize it. This exercises the host, the canvas, and the
  theme together.

  With no argument it runs interactively until the window is closed or Escape is
  pressed, the way to try it under Xephyr. With --shot it draws one frame, saves
  build/hostwin.bmp, and exits, so a headless run can check it. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative;

const
  WinFlags = [wfClose, wfZoom, wfGrow, wfDrag];

var
  winActive: Boolean = True;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w;
  MakeChrome.H := h;
  MakeChrome.Title := 'PGUI Host';
  MakeChrome.Flags := WinFlags;
  MakeChrome.Active := winActive;
end;

{ The chrome's hit test, built from the theme's geometry. A pure function of the
  point and size, so it is safe to call from SDL's pointer handling. user is the
  theme. }
function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var
  theme: TTheme;
  wc: TWindowChrome;
  m: LongInt;
begin
  ChromeHit := phNormal;
  theme := TTheme(user);
  m := theme.ResizeMargin;
  if (x < m) and (y < m) then ChromeHit := phResizeTL
  else if (x >= w - m) and (y < m) then ChromeHit := phResizeTR
  else if (x < m) and (y >= h - m) then ChromeHit := phResizeBL
  else if (x >= w - m) and (y >= h - m) then ChromeHit := phResizeBR
  else if y < m then ChromeHit := phResizeT
  else if y >= h - m then ChromeHit := phResizeB
  else if x < m then ChromeHit := phResizeL
  else if x >= w - m then ChromeHit := phResizeR
  else begin
    wc := MakeChrome(w, h);
    if y < theme.TitleBarHeight then begin
      { the title bar drags, except over the boxes it holds }
      if PtInRect(theme.CloseBoxRect(wc), Pt(x, y)) or
         PtInRect(theme.ZoomBoxRect(wc), Pt(x, y)) then
        ChromeHit := phNormal
      else
        ChromeHit := phDrag;
    end;
  end;
end;

procedure Redraw(host: TSdlHost; theme: TTheme; id: TPgWindowId);
var
  cv: TCanvas;
  wc: TWindowChrome;
  cr: TRect;
  w, h: LongInt;
begin
  cv := host.CanvasOf(id);
  if cv = nil then exit;
  host.GetWindowSize(id, w, h);
  wc := MakeChrome(w, h);

  theme.DrawWindow(cv, wc);

  cr := theme.ContentRect(wc);
  cv.DrawText(cr.Left + 8, cr.Top + 8, 'Drag the title bar, pull an edge to resize.', clBlack);
  cv.DrawText(cr.Left + 8, cr.Top + 28, 'Esc or close to quit.', clDkGray);

  host.Present(id);
end;

var
  host: TSdlHost;
  theme: TTheme;
  id: TPgWindowId;
  ev: TPgEvent;
  running, shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TSdlHost.Create('assets/fonts/DejaVuSans.ttf', 15);
  if not host.Ready then begin
    WriteLn('host init failed (no display?): ', host.LastError);
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;

  id := host.OpenWindow('PGUI Host', 420, 260);
  if id = 0 then begin
    WriteLn('open window failed: ', host.LastError);
    theme.Free;
    host.Free;
    Halt(2);
  end;
  host.SetHitTest(id, @ChromeHit, theme);

  if shot then begin
    Redraw(host, theme, id);
    if host.SaveShot(id, 'build/hostwin.bmp') then
      WriteLn('wrote build/hostwin.bmp')
    else
      WriteLn('screenshot failed');
    theme.Free;
    host.Free;
    WriteLn('ok');
    Halt(0);
  end;

  Redraw(host, theme, id);
  running := True;
  while running do begin
    while host.PollEvent(ev) do
      case ev.Kind of
        peQuit: running := False;
        peWindowClose: running := False;
        peWindowFocus: begin winActive := True; Redraw(host, theme, id); end;
        peWindowBlur: begin winActive := False; Redraw(host, theme, id); end;
        peKeyDown:
          if ev.Key = SDL_SCANCODE_ESCAPE then running := False;
        peWindowResized, peWindowExpose:
          Redraw(host, theme, id);
      end;
    Redraw(host, theme, id);
    SDL_Delay(16);
  end;

  theme.Free;
  host.Free;
  WriteLn('ok');
end.
