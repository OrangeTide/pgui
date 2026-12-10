{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program slider;

{** The slider logic test. Checks the range and clamp model, that a press maps
  the pointer to a value, a drag tracks it, the arrow keys nudge by Step with the
  right sense for each orientation, and OnChange fires on a change but not on a
  no-op set. The geometry needs the theme's size but no canvas, so this runs with
  no display. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pgui;

var
  theme:    TTheme;
  sl:       TSlider;
  fires:    LongInt = 0;
  failures: LongInt = 0;

procedure OnChange(sender: TWidget);
begin
  Inc(fires);
end;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function MouseEv(kind: TUIEventKind; x, y: LongInt): TUIEvent;
var e: TUIEvent;
begin
  e.Kind := kind; e.Pos := Pt(x, y); e.Button := 0; e.Key := 0;
  e.Wheel := 0; e.Text := ''; e.Shift := False; e.Ctrl := False; e.Handled := False;
  MouseEv := e;
end;

function KeyEv(k: LongInt): TUIEvent;
var e: TUIEvent;
begin
  e.Kind := uiKeyDown; e.Pos := Pt(0, 0); e.Button := 0; e.Key := k;
  e.Wheel := 0; e.Text := ''; e.Shift := False; e.Ctrl := False; e.Handled := False;
  KeyEv := e;
end;

procedure Press(x, y: LongInt);
var e: TUIEvent; begin e := MouseEv(uiMouseDown, x, y); sl.OnMouseDown(e); end;
procedure MoveTo(x, y: LongInt);
var e: TUIEvent; begin e := MouseEv(uiMouseMove, x, y); sl.OnMouseMove(e); end;
procedure Release;
var e: TUIEvent; begin e := MouseEv(uiMouseUp, 0, 0); sl.OnMouseUp(e); end;
procedure Key(k: LongInt);
var e: TUIEvent; begin e := KeyEv(k); sl.OnKeyDown(e); end;

procedure Fresh(orient: TScrollOrient);
begin
  if sl <> nil then sl.Free;
  sl := TSlider.Create(nil, orient, theme);
  sl.OnChange := @OnChange;
  if orient = soHoriz then sl.SetBounds(0, 0, 120, 20)
                      else sl.SetBounds(0, 0, 20, 120);
  sl.SetRange(0, 100);
  fires := 0;
end;

begin
  theme := TSystem7Theme.Create;
  sl := nil;

  { ---- range and clamp ---- }
  Fresh(soHoriz);
  Check((sl.Min = 0) and (sl.Max = 100), 'range: min and max set');
  sl.Value := 150;
  Check(sl.Value = 100, 'clamp: value pinned to max');
  sl.Value := -20;
  Check(sl.Value = 0, 'clamp: value floored at min');
  sl.Value := 0;
  Check(fires = 2, 'OnChange fires only on a real change');

  { ---- press maps the pointer to a value (horizontal) ---- }
  Fresh(soHoriz);
  Press(60, 10);      { centre of a 120-wide track, knob 12 }
  Check(sl.Value = 50, 'press at the centre sets the mid value');
  Press(6, 10);
  Check(sl.Value = 0, 'press at the left end sets min');
  Press(114, 10);
  Check(sl.Value = 100, 'press at the right end sets max');
  Press(300, 10);
  Check(sl.Value = 100, 'press past the end clamps to max');

  { ---- drag tracks the pointer ---- }
  Fresh(soHoriz);
  Press(6, 10);
  MoveTo(60, 10);
  Check(sl.Value = 50, 'drag maps the pointer to a value');
  Release;

  { ---- arrow keys (horizontal: right up, left down) ---- }
  Fresh(soHoriz);
  sl.Step := 5;
  sl.Value := 50;
  fires := 0;
  Key(UIKeyArrowRight);
  Check(sl.Value = 55, 'right arrow nudges up by Step');
  Key(UIKeyArrowLeft);
  Check(sl.Value = 50, 'left arrow nudges down by Step');
  Check(fires = 2, 'each arrow nudge fires OnChange');

  { ---- vertical: up is more ---- }
  Fresh(soVert);
  Press(10, 6);       { near the top of a 120-tall track }
  Check(sl.Value = 100, 'vertical: press at the top sets max');
  Press(10, 114);
  Check(sl.Value = 0, 'vertical: press at the bottom sets min');
  sl.Value := 50;
  fires := 0;
  Key(UIKeyArrowUp);
  Check(sl.Value = 51, 'vertical: up arrow increases');
  Key(UIKeyArrowDown);
  Check(sl.Value = 50, 'vertical: down arrow decreases');

  sl.Free;
  theme.Free;

  if failures = 0 then WriteLn('all slider checks passed')
  else WriteLn(failures, ' slider check(s) failed');
  Halt(Ord(failures <> 0));
end.
