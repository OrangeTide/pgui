{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program winxp;

{** The Windows XP (Luna) theme across a gallery of widgets.

  It also checks the theme factory: PgMakeTheme('winxp') returns a TWinXpTheme and
  anything else the System 7 theme. The --shot part builds a window of controls
  (a checkbox, a radio group in a group box, a spinner, a text field, a slider,
  and a row of buttons) under the XP theme and saves build/winxp.bmp, so the Luna
  chrome, the gradient buttons, the sunken wells, and the blue selection can be
  eyeballed. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgcanvasmem, pgfont, pgfontfind, pgtheme, pghost, pghostsdl,
  pgfontnative, pgui, SysUtils;

const
  WinFlags = [wfClose, wfZoom, wfGrow, wfDrag, wfCollapse, wfMinimize];

var
  theme:    TTheme;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure RunLogic;
var
  t1, t2: TTheme;
begin
  { the factory maps the name to a theme, and the Luna metrics differ from
    System 7, proving a genuinely distinct theme behind the seam. }
  t1 := PgMakeTheme('winxp');
  t2 := PgMakeTheme('system7');
  Check(t1 is TWinXpTheme, 'the factory makes the XP theme from "winxp"');
  Check(t2 is TSystem7Theme, 'the factory falls back to System 7');
  Check(PgMakeTheme('') is TSystem7Theme, 'an empty name gives System 7');
  Check(t1.TitleBarHeight <> t2.TitleBarHeight, 'the themes report different metrics');
  t1.Free;
  t2.Free;
end;

function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var th: TTheme; wc: TWindowChrome; m: LongInt;
begin
  ChromeHit := phNormal; th := TTheme(user); m := th.ResizeMargin;
  if y >= th.TitleBarHeight then exit;
  wc.W := w; wc.H := h; wc.Title := ''; wc.Flags := WinFlags; wc.Active := True;
  if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then
    ChromeHit := phNormal
  else if y >= m then ChromeHit := phDrag;
end;

procedure RunShot;
var
  host: TSdlHost;
  id:   TPgWindowId;
  win:  TWindow;
  root, row, gb: TBox;
  cb:   TCheckBox;
  rg:   TRadioGroup;
  sp:   TSpinner;
  fld:  TInputLine;
  sld:  TSlider;
  bOk, bCancel: TButton;
  cvh:  TCanvas;
  mface: TFontFace;
  memcv: TMemCanvas;
  fontPath: String;
begin
  win := TWindow.Create(theme, 'PGUI XP', WinFlags, 300, 280);

  root := TBox.Create(win.Content, bdColumn);
  root.AlignFill := True; root.Pad := PgPad; root.Gap := PgGap; root.Align := baStart;

  cb := TCheckBox.Create(root, theme, 'Enable sound', 0, 0);
  cb.Checked := True;

  gb := TGroupBox.Create(root, 'Difficulty');
  rg := TRadioGroup.Create(gb, theme, 0, 0);
  rg.AddItem('Easy'); rg.AddItem('Normal'); rg.AddItem('Hard');
  rg.Selected := 1;

  sp := TSpinner.Create(root, theme, 0, 0, 70, 22);
  sp.SetRange(0, 99); sp.Value := 8;

  fld := TInputLine.Create(root, theme, 0, 0, 180, 24);
  fld.SetText('name@example');

  sld := TSlider.Create(root, soHoriz, theme);
  sld.SetRange(0, 100); sld.Value := 60;
  sld.SetPreferred(180, 22);

  row := TBox.Create(root, bdRow);
  row.Gap := PgButtonGap;
  bOk := TButton.Create(row, 'OK', 0, 0, 80, 26);
  bOk.SetPreferred(80, 26); bOk.IsDefault := True;
  bCancel := TButton.Create(row, 'Cancel', 0, 0, 80, 26);
  bCancel.SetPreferred(80, 26);

  win.Focus := fld;

  { size the window to its content so the outer padding is honoured whatever the
    content is, instead of letting it spill past a guessed window size. Measure
    with a memory canvas over the same font, so the window opens at the fitted
    size and there is no live resize to settle. Keep the title bar wide enough
    for the title and its boxes. }
  fontPath := PgFindFont('');
  if fontPath = '' then begin WriteLn('no font found'); win.Free; Halt(2); end;
  mface := TFontFace.CreateFromFile(fontPath, 15);
  memcv := TMemCanvas.Create(mface, 8, 8);
  win.FitContent(memcv, 260, 0);
  memcv.Free; mface.Free;

  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed (no display?): ', host.LastError); win.Free; host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI XP', RectW(win.Bounds), RectH(win.Bounds));
  if id = 0 then begin WriteLn('open window failed: ', host.LastError); win.Free; host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/winxp.bmp') then WriteLn('wrote build/winxp.bmp')
  else WriteLn('screenshot failed');
  win.Free; host.Free;
end;

var
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  theme := TWinXpTheme.Create;
  RunLogic;
  if shot then RunShot;
  theme.Free;
  if failures = 0 then WriteLn('all winxp checks passed')
  else WriteLn(failures, ' winxp check(s) failed');
  Halt(Ord(failures <> 0));
end.
