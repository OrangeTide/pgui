{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program scroll;

{** The scroll view on the native backend.

  A window whose content is a TScrollView holding a column of labels taller than
  the viewport, so the scrollbar is live. With --shot it lays out, checks the
  content shifts up by the scroll amount and the view reports the offset, scrolls
  partway, saves build/scroll.bmp, and exits. With no argument it runs
  interactively (wheel and the scrollbar scroll it), to try under Xephyr.
  Exits non-zero if a check fails. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, SysUtils;

const
  WinFlags = [wfClose, wfZoom, wfGrow, wfDrag];
  WinW = 240;
  WinH = 200;

var
  host:     TSdlHost;
  theme:    TTheme;
  win:      TWindow;
  sv:       TScrollView;
  firstLbl: TLabel;
  running:  Boolean = True;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure WinClosed(sender: TWidget);
begin
  running := False;
end;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h;
  MakeChrome.Title := 'PGUI Scroll';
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
         PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then ChromeHit := phNormal
      else ChromeHit := phDrag;
    end;
  end;
end;

function ToUI(const pe: TPgEvent; out ue: TUIEvent): Boolean;
begin
  FillChar(ue, SizeOf(ue), 0);
  ue.Text := '';
  ue.Pos := Pt(pe.X, pe.Y);
  ue.Button := pe.Button;
  ue.Wheel := pe.Wheel;
  ue.Key := pe.Key;
  ue.Shift := pe.Shift;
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
var cv: TCanvas;
begin
  cv := host.CanvasOf(id);
  if cv = nil then exit;
  win.Paint(cv, theme);
  host.Present(id);
end;

procedure BuildContent;
var
  i: LongInt;
  lbl: TLabel;
begin
  sv := TScrollView.Create(win.Content, theme);
  sv.AlignFill := True;
  sv.Content.Pad := 6;
  sv.Content.Gap := 4;
  for i := 1 to 16 do begin
    lbl := TLabel.Create(sv.Content, 'Item ' + IntToStr(i), 0, 0);
    if i = 1 then firstLbl := lbl;
  end;
end;

var
  id: TPgWindowId;
  ev: TPgEvent;
  ue: TUIEvent;
  cv: TCanvas;
  shot: Boolean;
  y0, y1: LongInt;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TSdlHost.Create(15);
  if not host.Ready then begin
    WriteLn('host init failed (no display?)');
    host.Free; Halt(2);
  end;
  theme := TSystem7Theme.Create;

  id := host.OpenWindow('PGUI Scroll', WinW, WinH);
  if id = 0 then begin
    WriteLn('open window failed');
    theme.Free; host.Free; Halt(2);
  end;
  host.SetHitTest(id, @ChromeHit, theme);

  win := TWindow.Create(theme, 'PGUI Scroll', WinFlags, WinW, WinH);
  win.OnClose := @WinClosed;
  BuildContent;

  if shot then begin
    cv := host.CanvasOf(id);
    win.PerformLayout(cv);
    y0 := firstLbl.AbsRect.Top;      { at scroll 0 }
    sv.ScrollTo(40);
    win.PerformLayout(cv);
    y1 := firstLbl.AbsRect.Top;      { scrolled down by 40 }
    Check(sv.ScrollY = 40, 'the view reports the scroll offset');
    Check(y0 - y1 = 40, 'content shifts up by the scroll amount');
    Redraw(id);
    if host.SaveShot(id, 'build/scroll.bmp') then WriteLn('wrote build/scroll.bmp')
    else WriteLn('screenshot failed');
    win.Free; theme.Free; host.Free;
    if failures = 0 then WriteLn('all scroll checks passed')
    else WriteLn(failures, ' scroll check(s) failed');
    Halt(Ord(failures <> 0));
  end;

  Redraw(id);
  while running do begin
    while host.PollEvent(ev) do begin
      case ev.Kind of
        peQuit, peWindowClose: running := False;
        peWindowFocus: begin win.Active := True; Redraw(id); end;
        peWindowBlur:  begin win.Active := False; Redraw(id); end;
        peWindowResized: begin win.Resize(ev.W, ev.H); Redraw(id); end;
        peWindowExpose: Redraw(id);
        peKeyDown:
          begin
            if ev.Key = SDL_SCANCODE_ESCAPE then running := False
            else if ToUI(ev, ue) then win.Dispatch(ue);
            Redraw(id);
          end;
      else
        if ToUI(ev, ue) then begin win.Dispatch(ue); Redraw(id); end;
      end;
    end;
    SDL_Delay(16);
  end;

  win.Free; theme.Free; host.Free;
  WriteLn('ok');
end.
