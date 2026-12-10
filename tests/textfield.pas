{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program textfield;

{** The text field. The logic part drives a field's key and text handlers with
  no display: typing, Backspace, Home, the Ctrl shortcuts (select-all, copy,
  paste, undo), Shift to extend a selection, and an input line's Return. The
  --shot part opens a window with a focused field showing a caret and a second
  field showing a selection, and saves build/textfield.bmp. Exits non-zero on a
  failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgclip, pgtextedit, pgui, SysUtils;

const
  WinFlags = [wfClose, wfZoom, wfGrow, wfDrag];
  WinW = 260;
  WinH = 140;

var
  theme:    TTheme;
  clip:     String = '';
  failures: LongInt = 0;
  accepted: Boolean = False;

function TClipGet: String; begin TClipGet := clip; end;
procedure TClipSet(const s: String); begin clip := s; end;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure OnAccept(sender: TWidget);
begin
  accepted := True;
end;

{ ---- logic: drive a field's handlers with synthetic events ---- }

var
  fld: TTextField;

procedure SendText(const s: String);
var e: TUIEvent;
begin
  FillChar(e, SizeOf(e), 0);
  e.Kind := uiTextInput; e.Text := s;
  fld.OnTextInput(e);
end;

procedure SendKey(k: LongInt; shift, ctrl: Boolean);
var e: TUIEvent;
begin
  FillChar(e, SizeOf(e), 0);
  e.Kind := uiKeyDown; e.Key := k; e.Shift := shift; e.Ctrl := ctrl;
  fld.OnKeyDown(e);
end;

procedure RunLogic;
begin
  fld := TTextField.Create(nil, theme, 0, 0, 200, 24);

  SendText('Hello');
  Check(fld.Text = 'Hello', 'typing fills the field');
  Check(fld.Edit.Caret = 5, 'caret follows the typing');

  SendKey(UIKeyBackspace, False, False);
  Check(fld.Text = 'Hell', 'backspace deletes a character');

  SendKey(UIKeyHome, False, False);
  SendText('X');
  Check(fld.Text = 'XHell', 'Home moves to the start, typing inserts there');

  SendKey(UIKeyA, False, True);        { Ctrl+A select all }
  SendKey(UIKeyC, False, True);        { Ctrl+C copy }
  Check(clip = 'XHell', 'Ctrl+A then Ctrl+C copies the whole field');
  SendKey(UIKeyEnd, False, False);
  SendKey(UIKeyV, False, True);        { Ctrl+V paste }
  Check(fld.Text = 'XHellXHell', 'Ctrl+V pastes at the caret');
  SendKey(UIKeyZ, False, True);        { Ctrl+Z undo the paste }
  Check(fld.Text = 'XHell', 'Ctrl+Z undoes the paste');

  { shift extends a selection, which a delete removes }
  SendKey(UIKeyHome, False, False);
  SendKey(UIKeyArrowRight, True, False);
  SendKey(UIKeyArrowRight, True, False);
  SendKey(UIKeyBackspace, False, False);
  Check(fld.Text = 'ell', 'shift-arrow selects and delete removes the selection');

  fld.Free;

  { input line clears on Return and fires OnAccept }
  fld := TInputLine.Create(nil, theme, 0, 0, 200, 24);
  fld.OnAccept := @OnAccept;
  SendText('cmd');
  SendKey(UIKeyReturn, False, False);
  Check(accepted, 'input line Return fires OnAccept');
  Check(fld.Text = '', 'input line clears on Return');
  fld.Free;
end;

{ ---- shot scaffolding ---- }

var
  host:  TSdlHost;
  win:   TWindow;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h;
  MakeChrome.Title := 'PGUI Field'; MakeChrome.Flags := WinFlags; MakeChrome.Active := True;
end;

function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var th: TTheme; wc: TWindowChrome; m: LongInt;
begin
  ChromeHit := phNormal;
  th := TTheme(user); m := th.ResizeMargin;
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

procedure Redraw(id: TPgWindowId);
var cv: TCanvas;
begin
  cv := host.CanvasOf(id);
  if cv = nil then exit;
  win.Paint(cv, theme);
  host.Present(id);
end;

procedure RunShot;
var
  id: TPgWindowId;
  f1, f2: TTextField;
  root: TBox;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Field', WinW, WinH);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Field', WinFlags, WinW, WinH);

  root := TBox.Create(win.Content, bdColumn);
  root.AlignFill := True; root.Pad := 14; root.Gap := 12; root.Align := baStretch;
  f1 := TTextField.Create(root, theme, 0, 0, 200, 24);
  f1.SetText('Name');
  f1.Edit.MoveEnd(False);
  f2 := TTextField.Create(root, theme, 0, 0, 200, 24);
  f2.SetText('selected');
  f2.Edit.SelectAll;
  win.Focus := f1;              { f1 shows the caret }

  Redraw(id);
  if host.SaveShot(id, 'build/textfield.bmp') then WriteLn('wrote build/textfield.bmp')
  else WriteLn('screenshot failed');
  win.Free; host.Free;
end;

var
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  PgClipGetHook := @TClipGet;
  PgClipSetHook := @TClipSet;
  theme := TSystem7Theme.Create;

  RunLogic;
  if shot then RunShot;

  theme.Free;
  if failures = 0 then WriteLn('all textfield checks passed')
  else WriteLn(failures, ' textfield check(s) failed');
  Halt(Ord(failures <> 0));
end.
