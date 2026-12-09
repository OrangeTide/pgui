{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program focus;

{** The widget keyboard-focus test. Builds a window of buttons and a label and
  checks Tab traversal order, wrapping, that a label and a disabled button are
  skipped, and that Space and Return press the focused button. The focus logic
  needs no canvas, so this runs with no display. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pgui;

var
  theme:  TTheme;
  win:    TWindow;
  b1, b2, b3, b4: TButton;
  clicked: TWidget = nil;
  failures: LongInt = 0;

procedure OnClick(sender: TWidget);
begin
  clicked := sender;
end;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then
    WriteLn('ok   ', label_)
  else begin
    WriteLn('FAIL ', label_);
    Inc(failures);
  end;
end;

function Key(k: LongInt; shift: Boolean): TUIEvent;
var
  e: TUIEvent;
begin
  e.Kind := uiKeyDown;
  e.Pos := Pt(0, 0);
  e.Button := 0;
  e.Key := k;
  e.Wheel := 0;
  e.Text := '';
  e.Shift := shift;
  e.Ctrl := False;
  e.Handled := False;
  Key := e;
end;

var
  e: TUIEvent;
begin
  theme := TSystem7Theme.Create;
  win := TWindow.Create(theme, 'Focus', [wfClose], 400, 200);

  { tree order: b1, a label (not focusable), b2, b3 (disabled), b4 }
  b1 := TButton.Create(win.Content, 'One', 8, 8, 80, 28);   b1.OnClick := @OnClick;
  TLabel.Create(win.Content, 'a label', 8, 44);
  b2 := TButton.Create(win.Content, 'Two', 8, 64, 80, 28);  b2.OnClick := @OnClick;
  b3 := TButton.Create(win.Content, 'Three', 8, 100, 80, 28); b3.Enabled := False;
  b4 := TButton.Create(win.Content, 'Four', 8, 136, 80, 28); b4.OnClick := @OnClick;

  Check(win.Focus = nil, 'no focus at first');

  win.FocusNext(False);  Check(win.Focus = b1, 'first Tab focuses One');
  win.FocusNext(False);  Check(win.Focus = b2, 'skips the label to Two');
  win.FocusNext(False);  Check(win.Focus = b4, 'skips disabled Three, to Four');
  win.FocusNext(False);  Check(win.Focus = b1, 'wraps to One');
  win.FocusNext(True);   Check(win.Focus = b4, 'Shift-Tab wraps back to Four');
  win.FocusNext(True);   Check(win.Focus = b2, 'Shift-Tab to Two');

  { Tab through Dispatch, so the whole key path moves focus and marks Handled }
  win.Focus := b4;
  e := Key(UIKeyTab, False);
  win.Dispatch(e);
  Check((win.Focus = b1) and e.Handled, 'Dispatch Tab advances and consumes');
  e := Key(UIKeyTab, True);
  win.Dispatch(e);
  Check(win.Focus = b4, 'Dispatch Shift-Tab goes back');

  { Space and Return press the focused button; a disabled one cannot be focused }
  clicked := nil;
  win.Focus := b2;
  e := Key(UIKeySpace, False);
  win.Dispatch(e);
  Check((clicked = b2) and e.Handled, 'Space presses the focused button');

  clicked := nil;
  win.Focus := b1;
  e := Key(UIKeyReturn, False);
  win.Dispatch(e);
  Check(clicked = b1, 'Return presses the focused button');

  { a non-arrow, non-activating key on a focused button is left alone }
  clicked := nil;
  win.Focus := b1;
  e := Key(4, False);   { 'A' }
  win.Dispatch(e);
  Check(clicked = nil, 'a plain letter does not press the button');

  Check(b1.IsFocused and not b2.IsFocused, 'IsFocused tracks the window focus');

  { the focus-ring gate: the shell clears FocusVisible while a menu holds the
    keyboard focus, hiding the ring without moving the focus target }
  win.Focus := b1;
  win.FocusVisible := False;
  Check(not b1.IsFocused, 'FocusVisible off hides the ring');
  Check(win.Focus = b1, 'the focus target is unchanged while hidden');
  win.FocusVisible := True;
  Check(b1.IsFocused, 'FocusVisible on shows the ring again');

  win.Free;
  theme.Free;

  if failures = 0 then
    WriteLn('all focus checks passed')
  else begin
    WriteLn(failures, ' focus check(s) failed');
    Halt(1);
  end;
end.
