{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program input;

{** The engine input helpers (pginput): the keysym mappers and the event
  constructors. It checks that an ASCII character and a GLFW/raylib key code map
  to the right USB HID usage id, and that the constructors fill the TPgEvent
  fields the host expects. Pure logic, needs no display. Exits non-zero on a
  failure. }

{$mode objfpc}{$H+}

uses
  pghost, pginput;

var
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

var
  ev: TPgEvent;
begin
  { ASCII to HID }
  Check(PgKeyFromChar('a') = 4, 'a maps to HID 4');
  Check(PgKeyFromChar('A') = 4, 'A maps to the same id as a');
  Check(PgKeyFromChar('z') = 29, 'z maps to HID 29');
  Check(PgKeyFromChar('1') = 30, '1 maps to HID 30');
  Check(PgKeyFromChar('9') = 38, '9 maps to HID 38');
  Check(PgKeyFromChar('0') = 39, '0 maps to HID 39 (after the nines)');
  Check(PgKeyFromChar(' ') = PgKeySpace, 'space maps to the space key');
  Check(PgKeyFromChar(#13) = PgKeyReturn, 'carriage return maps to Return');
  Check(PgKeyFromChar(#9) = PgKeyTab, 'tab maps to Tab');
  Check(PgKeyFromChar('~') = 0, 'an unmapped character maps to 0');

  { GLFW / raylib to HID }
  Check(PgKeyFromGlfw(65) = 4, 'GLFW A maps to HID 4');
  Check(PgKeyFromGlfw(90) = 29, 'GLFW Z maps to HID 29');
  Check(PgKeyFromGlfw(49) = 30, 'GLFW 1 maps to HID 30');
  Check(PgKeyFromGlfw(48) = 39, 'GLFW 0 maps to HID 39');
  Check(PgKeyFromGlfw(32) = PgKeySpace, 'GLFW space maps to the space key');
  Check(PgKeyFromGlfw(257) = PgKeyReturn, 'GLFW enter maps to Return');
  Check(PgKeyFromGlfw(258) = PgKeyTab, 'GLFW tab maps to Tab');
  Check(PgKeyFromGlfw(259) = PgKeyBackspace, 'GLFW backspace maps to Backspace');
  Check(PgKeyFromGlfw(262) = PgKeyRight, 'GLFW right maps to the Right arrow');
  Check(PgKeyFromGlfw(265) = PgKeyUp, 'GLFW up maps to the Up arrow');
  Check(PgKeyFromGlfw(268) = PgKeyHome, 'GLFW home maps to Home');
  Check(PgKeyFromGlfw(290) = PgKeyF1, 'GLFW F1 maps to F1');
  Check(PgKeyFromGlfw(301) = PgKeyF12, 'GLFW F12 maps to F12');
  Check(PgKeyFromGlfw(0) = 0, 'an unmapped GLFW code maps to 0');

  { event constructors fill the right fields }
  ev := PgMouseDownEv(12, 34, 2);
  Check((ev.Kind = peMouseDown) and (ev.X = 12) and (ev.Y = 34) and (ev.Button = 2),
        'PgMouseDownEv carries the point and the button');
  ev := PgMoveEv(5, 6);
  Check((ev.Kind = peMouseMove) and (ev.X = 5) and (ev.Y = 6),
        'PgMoveEv carries the point');
  ev := PgWheelEv(1, 2, -3);
  Check((ev.Kind = peMouseWheel) and (ev.Wheel = -3), 'PgWheelEv carries the delta');
  ev := PgKeyDownEv(PgKeyTab, True, True);
  Check((ev.Kind = peKeyDown) and (ev.Key = PgKeyTab) and ev.Shift and ev.Ctrl,
        'PgKeyDownEv carries the key and the modifiers');
  ev := PgTextEv('hi');
  Check((ev.Kind = peTextInput) and (ev.Text = 'hi'), 'PgTextEv carries the text');
  ev := PgQuitEv;
  Check(ev.Kind = peQuit, 'PgQuitEv is a quit');

  if failures = 0 then WriteLn('all input checks passed')
  else WriteLn(failures, ' input check(s) failed');
  Halt(Ord(failures <> 0));
end.
