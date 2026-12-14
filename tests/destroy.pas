{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program destroy;

{** The widget-teardown test. A window and a modal keep raw pointers to the
  widget that holds keyboard focus and the one that holds the mouse capture.
  Freeing that widget, as a callback that rebuilds its own subtree would, used
  to leave those pointers dangling for the next event to dereference. This
  checks that the root window or modal drops the reference when the widget is
  freed, and that a later event is then a safe no-op. It needs no canvas, so it
  runs with no display. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pgui;

var
  theme: TTheme;
  win:   TWindow;
  win2:  TWindow;
  dlg:   TDialog;
  btn:   TButton;
  dbtn:  TButton;
  c1:    TButton;
  e:     TUIEvent;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then
    WriteLn('ok   ', label_)
  else begin
    WriteLn('FAIL ', label_);
    Inc(failures);
  end;
end;

begin
  theme := TSystem7Theme.Create;

  { a window forgets the focus of a freed widget }
  win := TWindow.Create(theme, 'Destroy', [wfClose], 400, 200);
  btn := TButton.Create(win.Content, 'One', 8, 8, 80, 28);
  win.Focus := btn;
  Check(win.Focus = btn, 'window focus set');
  { detach first, so the window does not free it a second time at shutdown }
  win.Content.RemoveChild(btn);
  btn.Free;
  Check(win.Focus = nil, 'window dropped the freed widget');

  { a key event after the free reaches no widget and does not crash }
  e.Kind := uiKeyDown; e.Pos := Pt(0, 0); e.Button := 0; e.Key := UIKeyReturn;
  e.Wheel := 0; e.Text := ''; e.Shift := False; e.Ctrl := False;
  e.Handled := False;
  win.Dispatch(e);
  Check(True, 'key dispatch after the free did not crash');

  { a modal forgets the focus of a freed widget the same way }
  dlg := TDialog.Create(theme, 'Dialog');
  dbtn := TButton.Create(dlg.Content, 'Two', 0, 0, 80, 28);
  dlg.Focus := dbtn;
  Check(dlg.Focus = dbtn, 'modal focus set');
  dlg.Content.RemoveChild(dbtn);
  dbtn.Free;
  Check(dlg.Focus = nil, 'modal dropped the freed widget');

  { freeing a child directly detaches it from its parent, so the parent does not
    free it a second time when it is destroyed. Without the detach this parent
    free double-frees the first child. }
  win2 := TWindow.Create(theme, 'Tree', [wfClose], 400, 200);
  c1 := TButton.Create(win2.Content, 'A', 0, 0, 40, 20);
  TButton.Create(win2.Content, 'B', 0, 0, 40, 20);   { owned by the window }
  Check(win2.Content.ChildCount = 2, 'two children added');
  c1.Free;                              { a direct free, not through RemoveChild }
  Check(win2.Content.ChildCount = 1, 'the direct free detached the child');
  win2.Free;                            { frees c2 once; c1 must not free again }
  Check(True, 'freeing the parent after a direct child free did not double-free');

  if failures = 0 then
    WriteLn('all destroy checks passed')
  else
    WriteLn(failures, ' destroy check(s) failed');
  Halt(Ord(failures <> 0));
end.
