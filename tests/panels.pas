{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program panels;

{** The layout containers on the native backend.

  A window whose content is laid out by boxes, not by hand: a column fills the
  content area and holds a group box of labels over a panel with two buttons.
  It shows TBox arrangement, TGroupBox with its caption band, and TPanel drawing
  a themed surface, all sized through the Measure and Arrange pass.

  With no argument it runs interactively, to try under Xephyr. With --shot it
  draws one frame, saves build/panels.bmp, and exits, so a headless run can
  check the containers render and lay out. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, SysUtils;

const
  WinFlags = [wfClose, wfZoom, wfGrow, wfDrag];
  WinW = 320;
  WinH = 240;

var
  host:    TSdlHost;
  theme:   TTheme;
  win:     TWindow;
  running: Boolean = True;

procedure DoOk(sender: TWidget);
begin
  running := False;
end;

procedure WinClosed(sender: TWidget);
begin
  running := False;
end;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w;
  MakeChrome.H := h;
  MakeChrome.Title := 'PGUI Panels';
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
  root, panel: TBox;
  gb: TGroupBox;
  sld: TSlider;
  btnOk, btnCancel: TButton;
begin
  { a column fills the content area, with a group box over a button panel }
  root := TBox.Create(win.Content, bdColumn);
  root.AlignFill := True;
  root.Pad := 12;
  root.Gap := 10;

  gb := TGroupBox.Create(root, 'Display');
  gb.Gap := 2;
  TLabel.Create(gb, 'Name: PGUI', 0, 0);
  TLabel.Create(gb, 'Mode: System 7', 0, 0);
  TLabel.Create(gb, 'Layout: boxes', 0, 0);

  sld := TSlider.Create(root, soHoriz, theme);
  sld.SetRange(0, 100);
  sld.Value := 65;

  panel := TPanel.Create(root, bdRow);
  panel.Grow := 1;              { take the rest of the column's height }
  panel.Pad := 10;
  panel.Gap := 8;
  panel.Pack := bpEnd;          { push the buttons to the right }
  panel.Align := baCenter;      { keep the buttons their own height }

  btnCancel := TButton.Create(panel, 'Cancel', 0, 0, 80, 28);
  btnCancel.OnClick := @DoOk;
  btnOk := TButton.Create(panel, 'OK', 0, 0, 80, 28);
  btnOk.IsDefault := True;
  btnOk.OnClick := @DoOk;
end;

var
  id: TPgWindowId;
  ev: TPgEvent;
  ue: TUIEvent;
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TSdlHost.Create(15);
  if not host.Ready then begin
    WriteLn('host init failed (no display?)');
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;

  id := host.OpenWindow('PGUI Panels', WinW, WinH);
  if id = 0 then begin
    WriteLn('open window failed');
    theme.Free; host.Free;
    Halt(2);
  end;
  host.SetHitTest(id, @ChromeHit, theme);

  win := TWindow.Create(theme, 'PGUI Panels', WinFlags, WinW, WinH);
  win.OnClose := @WinClosed;
  BuildContent;

  if shot then begin
    Redraw(id);
    if host.SaveShot(id, 'build/panels.bmp') then
      WriteLn('wrote build/panels.bmp')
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
