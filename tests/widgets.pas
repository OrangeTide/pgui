{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program widgets;

{** The widget core on the native backend.

  A borderless OS window whose content is a pgui widget tree: a label and three
  buttons. Clicking Increment or Reset changes the count the label shows, Quit and
  the close box end the program. The host owns drag-move and resize through the
  theme-derived hit test; the window's own Dispatch handles the chrome boxes and
  the content widgets.

  With no argument it runs interactively, the way to try it under Xephyr. With
  --shot it clicks Increment twice, draws one frame, saves build/widgets.bmp, and
  exits, so a headless run can check the tree renders and state flows. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, SysUtils;

const
  WinFlags = [wfClose, wfZoom, wfGrow, wfDrag];

var
  host:     TSdlHost;
  theme:    TTheme;
  win:      TWindow;
  lblCount: TLabel;
  count:    LongInt = 0;
  running:  Boolean = True;

{ ---- the content widgets' callbacks ---- }

procedure Refresh;
begin
  lblCount.Caption := 'Count: ' + IntToStr(count);
end;

procedure DoInc(sender: TWidget);
begin
  Inc(count);
  Refresh;
end;

procedure DoReset(sender: TWidget);
begin
  count := 0;
  Refresh;
end;

procedure DoQuit(sender: TWidget);
begin
  running := False;
end;

procedure WinClosed(sender: TWidget);
begin
  running := False;
end;

{ ---- the OS-level chrome hit test, from theme geometry ---- }

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w;
  MakeChrome.H := h;
  MakeChrome.Title := 'PGUI Widgets';
  MakeChrome.Flags := WinFlags;
  MakeChrome.Active := True;
end;

function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var
  th: TTheme;
  wc: TWindowChrome;
  m: LongInt;
begin
  ChromeHit := phNormal;
  th := TTheme(user);
  m := th.ResizeMargin;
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
    if y < th.TitleBarHeight then begin
      if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or
         PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then
        ChromeHit := phNormal
      else
        ChromeHit := phDrag;
    end;
  end;
end;

{ ---- host event to widget event ---- }

function ToUI(const pe: TPgEvent; out ue: TUIEvent): Boolean;
begin
  FillChar(ue, SizeOf(ue), 0);
  ue.Text := '';
  ue.Pos := Pt(pe.X, pe.Y);
  ue.Button := pe.Button;
  ue.Wheel := pe.Wheel;
  ue.Key := pe.Key;
  ToUI := True;
  case pe.Kind of
    peMouseDown:  ue.Kind := uiMouseDown;
    peMouseUp:    ue.Kind := uiMouseUp;
    peMouseMove:  ue.Kind := uiMouseMove;
    peMouseWheel: ue.Kind := uiMouseWheel;
    peKeyDown:    ue.Kind := uiKeyDown;
    peKeyUp:      ue.Kind := uiKeyUp;
    peTextInput:  begin ue.Kind := uiTextInput; ue.Text := pe.Text; end;
  else
    ToUI := False;
  end;
end;

procedure Redraw(id: TPgWindowId);
var
  cv: TCanvas;
begin
  cv := host.CanvasOf(id);
  if cv = nil then exit;
  win.Paint(cv, theme);
  host.Present(id);
end;

procedure BuildContent;
var
  btnInc, btnReset, btnQuit: TButton;
begin
  lblCount := TLabel.Create(win.Content, 'Count: 0', 8, 8);
  lblCount.SetBounds(8, 8, 200, 24);

  btnInc := TButton.Create(win.Content, 'Increment', 8, 36, 110, 28);
  btnInc.OnClick := @DoInc;

  btnReset := TButton.Create(win.Content, 'Reset', 128, 36, 90, 28);
  btnReset.OnClick := @DoReset;

  btnQuit := TButton.Create(win.Content, 'Quit', 8, 76, 90, 28);
  btnQuit.IsDefault := True;
  btnQuit.OnClick := @DoQuit;
end;

var
  id: TPgWindowId;
  ev: TPgEvent;
  ue: TUIEvent;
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

  id := host.OpenWindow('PGUI Widgets', 420, 200);
  if id = 0 then begin
    WriteLn('open window failed');
    theme.Free; host.Free;
    Halt(2);
  end;
  host.SetHitTest(id, @ChromeHit, theme);

  win := TWindow.Create(theme, 'PGUI Widgets', WinFlags, 420, 200);
  win.OnClose := @WinClosed;
  BuildContent;

  if shot then begin
    DoInc(nil);
    DoInc(nil);
    Redraw(id);
    if host.SaveShot(id, 'build/widgets.bmp') then
      WriteLn('wrote build/widgets.bmp')
    else
      WriteLn('screenshot failed');
    win.Free; theme.Free; host.Free;
    WriteLn('ok');
    Halt(0);
  end;

  Redraw(id);
  while running do begin
    while host.PollEvent(ev) do begin
      case ev.Kind of
        peQuit, peWindowClose:
          running := False;
        peWindowFocus:
          begin win.Active := True; Redraw(id); end;
        peWindowBlur:
          begin win.Active := False; Redraw(id); end;
        peWindowResized:
          begin win.Resize(ev.W, ev.H); Redraw(id); end;
        peWindowExpose:
          Redraw(id);
        peKeyDown:
          begin
            if ev.Key = SDL_SCANCODE_ESCAPE then running := False
            else if ToUI(ev, ue) then win.Dispatch(ue);
            Redraw(id);
          end;
      else
        if ToUI(ev, ue) then begin
          win.Dispatch(ue);
          Redraw(id);
        end;
      end;
    end;
    SDL_Delay(16);
  end;

  win.Free;
  theme.Free;
  host.Free;
  WriteLn('ok');
end.
