{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program controls;

{** The form controls. The logic part drives a checkbox, a radio group, and a
  spinner with synthetic events: toggling, selecting by arrow and click, stepping
  and clamping. The --shot part lays them out in a window and saves
  build/controls.bmp. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, SysUtils;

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

function KeyEv(k: LongInt): TUIEvent;
var e: TUIEvent;
begin
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := k; KeyEv := e;
end;

function MouseEv(kind: TUIEventKind; x, y: LongInt): TUIEvent;
var e: TUIEvent;
begin
  FillChar(e, SizeOf(e), 0); e.Kind := kind; e.Pos := Pt(x, y); MouseEv := e;
end;

procedure RunLogic;
var
  cb: TCheckBox;
  rg: TRadioGroup;
  sp: TSpinner;
  e: TUIEvent;
begin
  { checkbox }
  cb := TCheckBox.Create(nil, theme, 'On', 0, 0);
  cb.OnChange := @Bump; fires := 0;
  e := KeyEv(UIKeySpace); cb.OnKeyDown(e);
  Check(cb.Checked, 'Space checks the box');
  e := KeyEv(UIKeySpace); cb.OnKeyDown(e);
  Check(not cb.Checked, 'Space unchecks it');
  e := MouseEv(uiMouseUp, 5, 5); cb.OnMouseUp(e);
  Check(cb.Checked, 'a click toggles it');
  Check(fires = 3, 'each toggle fires OnChange');
  cb.Free;

  { radio group }
  rg := TRadioGroup.Create(nil, theme, 0, 0);
  rg.AddItem('A'); rg.AddItem('B'); rg.AddItem('C');
  rg.OnChange := @Bump; fires := 0;
  Check(rg.Selected = 0, 'first item selected by default');
  e := KeyEv(UIKeyArrowDown); rg.OnKeyDown(e);
  Check(rg.Selected = 1, 'Down moves the selection');
  e := KeyEv(UIKeyArrowDown); rg.OnKeyDown(e);
  e := KeyEv(UIKeyArrowDown); rg.OnKeyDown(e);
  Check(rg.Selected = 2, 'Down clamps at the last item');
  e := MouseEv(uiMouseDown, 5, 2); rg.OnMouseDown(e);     { first row }
  Check(rg.Selected = 0, 'a click selects the clicked row');
  rg.Free;

  { spinner }
  sp := TSpinner.Create(nil, theme, 0, 0, 80, 22);
  sp.SetRange(0, 10); sp.Step := 1;
  sp.OnChange := @Bump; fires := 0;
  e := KeyEv(UIKeyArrowUp); sp.OnKeyDown(e);
  Check(sp.Value = 1, 'Up steps the value');
  e := KeyEv(UIKeyArrowDown); sp.OnKeyDown(e);
  e := KeyEv(UIKeyArrowDown); sp.OnKeyDown(e);
  Check(sp.Value = 0, 'Down clamps at min');
  sp.Step := 5;
  e := MouseEv(uiMouseDown, 72, 4); sp.OnMouseDown(e);    { up arrow box }
  Check(sp.Value = 5, 'a click on the up arrow steps by Step');
  sp.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;
  win:  TWindow;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Controls';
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
  gb: TGroupBox;
  cb: TCheckBox;
  rg: TRadioGroup;
  sp: TSpinner;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Controls', 240, 190);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Controls', [wfClose, wfZoom, wfGrow, wfDrag], 240, 190);

  root := TBox.Create(win.Content, bdColumn);
  root.AlignFill := True; root.Pad := 14; root.Gap := 10; root.Align := baStart;
  cb := TCheckBox.Create(root, theme, 'Enable sound', 0, 0);
  cb.Checked := True;
  gb := TGroupBox.Create(root, 'Difficulty');
  rg := TRadioGroup.Create(gb, theme, 0, 0);
  rg.AddItem('Easy'); rg.AddItem('Normal'); rg.AddItem('Hard');
  rg.Selected := 1;
  sp := TSpinner.Create(root, theme, 0, 0, 70, 22);
  sp.SetRange(0, 99); sp.Value := 8;
  win.Focus := cb;

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/controls.bmp') then WriteLn('wrote build/controls.bmp')
  else WriteLn('screenshot failed');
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
  if failures = 0 then WriteLn('all controls checks passed')
  else WriteLn(failures, ' controls check(s) failed');
  Halt(Ord(failures <> 0));
end.
