{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program combo;

{** The combo box. The logic part drives the closed-box selection with the arrow
  keys. The --shot part opens a combo in a window, captures the dropped list,
  then drives a choice through the popup and checks the selection changed. Exits
  non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgmenu, pgui, SysUtils;

var
  theme:    TTheme;
  failures: LongInt = 0;
  fires:    LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure Bump(sender: TWidget); begin Inc(fires); end;

procedure RunLogic;
var
  cb: TCombo;
  e: TUIEvent;
begin
  cb := TCombo.Create(nil, theme, 0, 0, 120, 22);
  cb.AddItem('Red'); cb.AddItem('Green'); cb.AddItem('Blue');
  cb.OnChange := @Bump; fires := 0;
  Check(cb.Selected = 0, 'first item selected by default');
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyArrowDown;
  cb.OnKeyDown(e);
  Check(cb.Selected = 1, 'Down advances the selection while closed');
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyArrowDown;
  cb.OnKeyDown(e); cb.OnKeyDown(e);
  Check(cb.Selected = 2, 'Down clamps at the last item');
  Check(fires = 2, 'each change fires OnChange');
  cb.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;
  win:  TWindow;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Combo';
  MakeChrome.Flags := [wfClose, wfZoom, wfGrow, wfDrag]; MakeChrome.Active := True;
end;

function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var th: TTheme; wc: TWindowChrome; m: LongInt;
begin
  ChromeHit := phNormal; th := TTheme(user); m := th.ResizeMargin;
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
      if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then ChromeHit := phNormal
      else ChromeHit := phDrag;
    end;
  end;
end;

procedure RunShot;
var
  id: TPgWindowId;
  root: TBox;
  cb: TCombo;
  cvh: TCanvas;
  e: TUIEvent;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Combo', 220, 150);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Combo', [wfClose, wfZoom, wfGrow, wfDrag], 220, 150);
  root := TBox.Create(win.Content, bdColumn);
  root.AlignFill := True; root.Pad := 16; root.Gap := 10; root.Align := baStart;
  cb := TCombo.Create(root, theme, 0, 0, 150, 22);
  cb.AddItem('Apple'); cb.AddItem('Banana'); cb.AddItem('Cherry'); cb.AddItem('Date');
  win.Focus := cb;

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme);                 { lay out so the combo has a position }

  { open the dropdown with a click at the combo }
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseDown; e.Pos := Pt(cb.AbsRect.Left + 8, cb.AbsRect.Top + 8);
  win.Dispatch(e);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/combo.bmp') then WriteLn('wrote build/combo.bmp')
  else WriteLn('screenshot failed');

  { drive the popup to choose the third item }
  if win.ActivePopup <> nil then begin
    win.ActivePopup.KeyPress(mkDown);
    win.ActivePopup.KeyPress(mkDown);
    win.ActivePopup.KeyPress(mkDown);
    win.ActivePopup.KeyPress(mkEnter);
  end;
  Check(cb.Selected = 2, 'choosing from the dropdown sets the selection');

  win.Free; host.Free;
end;

var
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  theme := TSystem7Theme.Create;
  RunLogic;
  if shot then RunShot;
  theme.Free;
  if failures = 0 then WriteLn('all combo checks passed')
  else WriteLn(failures, ' combo check(s) failed');
  Halt(Ord(failures <> 0));
end.
