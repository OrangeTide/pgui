{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program dialog;

{** Modal dialogs. The logic part drives a dialog through the window's modal
  stack with a stub canvas: ShowModal pushes it and takes focus, Return fires the
  default button, Escape the cancel button, a click routes through the window to a
  button inside the modal, and Tab walks the focusables. A TNotice fires its OK
  and Cancel callbacks. The --shot part renders a dialog over a dimmed window and
  saves build/dialog.bmp. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, SysUtils;

type
  TStubCanvas = class(TCanvas)
  protected
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
  end;

procedure TStubCanvas.DoApplyClip(const r: TRect); begin end;
procedure TStubCanvas.DoDisableClip; begin end;
procedure TStubCanvas.FillRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.FrameRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.HLine(x1, x2, y: LongInt; c: TColor); begin end;
procedure TStubCanvas.VLine(x, y1, y2: LongInt; c: TColor); begin end;
procedure TStubCanvas.DrawText(x, y: LongInt; const s: String; c: TColor); begin end;
function  TStubCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * 7; end;
function  TStubCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TStubCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;

var
  theme:    TTheme;
  cv:       TStubCanvas;
  failures: LongInt = 0;
  okFired, cancelFired: Boolean;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure DlgOK(sender: TWidget);
begin
  okFired := True;
  TDialog(sender.Data).CloseModal;
end;

procedure DlgCancel(sender: TWidget);
begin
  cancelFired := True;
  TDialog(sender.Data).CloseModal;
end;

procedure NoteOK(sender: TWidget);
begin
  okFired := True;
end;

procedure NoteCancel(sender: TWidget);
begin
  cancelFired := True;
end;

function KeyEvent(k: LongInt): TUIEvent;
begin
  KeyEvent := Default(TUIEvent);
  KeyEvent.Kind := uiKeyDown;
  KeyEvent.Key := k;
end;

procedure RunLogic;
var
  win: TWindow;
  dlg: TDialog;
  note: TNotice;
  ok, cancel: TButton;
  e: TUIEvent;
  br: TRect;
  f0: TWidget;
begin
  { ---- a dialog on the window's modal stack ---- }
  win := TWindow.Create(theme, 'Host', [wfClose], 300, 200);
  dlg := TDialog.Create(theme, 'Save changes?');
  TLabel.Create(dlg.Content, 'The document has unsaved changes.', 0, 0);
  ok := dlg.AddButton('Save', True, False);
  ok.Data := dlg; ok.OnClick := @DlgOK;
  cancel := dlg.AddButton('Discard', False, True);
  cancel.Data := dlg; cancel.OnClick := @DlgCancel;

  dlg.ShowModal(win);
  Check(win.ModalCount = 1, 'ShowModal pushes the dialog onto the stack');
  Check(win.TopModal = dlg, 'the dialog is the top modal');
  Check(dlg.IsOpen, 'the dialog reports open');
  Check(dlg.Focus = ok, 'focus starts on the default button');

  win.Paint(cv, theme);   { settle the modal layout }
  Check(dlg.Measure(cv).X > 0, 'the dialog measures a positive width');

  { Escape fires the cancel button and closes }
  okFired := False; cancelFired := False;
  e := KeyEvent(UIKeyEscape);
  win.Dispatch(e);
  Check(cancelFired and (not okFired), 'Escape fires the cancel button');
  Check(win.ModalCount = 0, 'the cancel handler closed the dialog');

  { Return fires the default button }
  dlg.ShowModal(win);
  win.Paint(cv, theme);
  okFired := False; cancelFired := False;
  e := KeyEvent(UIKeyReturn);
  win.Dispatch(e);
  Check(okFired and (not cancelFired), 'Return fires the default button');
  Check(win.ModalCount = 0, 'the default handler closed the dialog');

  { a click routes through the window to a button inside the modal }
  dlg.ShowModal(win);
  win.Paint(cv, theme);
  okFired := False; cancelFired := False;
  br := ok.AbsRect;
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseDown;
  e.Pos := Pt((br.Left + br.Right) div 2, (br.Top + br.Bottom) div 2);
  win.Dispatch(e);
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseUp;
  e.Pos := Pt((br.Left + br.Right) div 2, (br.Top + br.Bottom) div 2);
  win.Dispatch(e);
  Check(okFired, 'a click on the default button fires it through the window');

  { Tab moves focus among the modal's focusables }
  dlg.ShowModal(win);
  win.Paint(cv, theme);
  f0 := dlg.Focus;
  e := KeyEvent(UIKeyTab);
  win.Dispatch(e);
  Check(dlg.Focus <> f0, 'Tab moves focus to another widget in the modal');
  dlg.CloseModal;
  win.Free;    { frees the dialog too? no: standalone, free it }
  dlg.Free;

  { ---- a notice alert ---- }
  win := TWindow.Create(theme, 'Host', [wfClose], 300, 200);
  note := TNotice.Create(theme, 'Heads up', 'The disk is nearly full.', True);
  note.OnOK := @NoteOK;
  note.OnCancel := @NoteCancel;
  note.ShowModal(win);
  win.Paint(cv, theme);
  okFired := False; cancelFired := False;
  e := KeyEvent(UIKeyReturn);
  win.Dispatch(e);
  Check(okFired, 'the notice OK callback fires on Return');
  Check(win.ModalCount = 0, 'the notice closes after OK');

  note.ShowModal(win);
  win.Paint(cv, theme);
  okFired := False; cancelFired := False;
  e := KeyEvent(UIKeyEscape);
  win.Dispatch(e);
  Check(cancelFired, 'the notice Cancel callback fires on Escape');
  Check(win.ModalCount = 0, 'the notice closes after Cancel');

  note.CloseModal;
  win.Free;
  note.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Dialog';
  MakeChrome.Flags := [wfClose, wfZoom, wfDrag]; MakeChrome.Active := True;
end;

function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var th: TTheme; wc: TWindowChrome;
begin
  ChromeHit := phNormal; th := TTheme(user);
  wc := MakeChrome(w, h);
  if y < th.TitleBarHeight then begin
    if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then ChromeHit := phNormal
    else ChromeHit := phDrag;
  end;
end;

procedure RunShot;
var
  id: TPgWindowId;
  win: TWindow;
  dlg: TDialog;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Dialog', 340, 220);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Dialog', [wfClose, wfZoom, wfDrag], 340, 220);
  TLabel.Create(win.Content, 'Content behind the modal', 16, 16);

  dlg := TDialog.Create(theme, 'Save changes?');
  TLabel.Create(dlg.Content, 'Save the document before closing?', 0, 0);
  dlg.AddButton('Cancel', False, True);
  dlg.AddButton('Don''t Save', False, False);
  dlg.AddButton('Save', True, False);
  dlg.ShowModal(win);

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/dialog.bmp') then WriteLn('wrote build/dialog.bmp')
  else WriteLn('screenshot failed');
  dlg.CloseModal;
  win.Free; dlg.Free; host.Free;
end;

var
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  theme := TSystem7Theme.Create;
  cv := TStubCanvas.Create;
  RunLogic;
  cv.Free;
  if shot then RunShot;
  theme.Free;
  if failures = 0 then WriteLn('all dialog checks passed')
  else WriteLn(failures, ' dialog check(s) failed');
  Halt(Ord(failures <> 0));
end.
