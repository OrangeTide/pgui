{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program smoke;

{** Link and symbol smoke test for the sdl3 and sdl3util bindings.

  It does not open a window, so it runs without a display. It links against
  SDL3, calls a few bound entry points, exercises the convenience wrappers, and
  reports. A clean run proves the externals resolve and the records compile. }

{$mode objfpc}{$H+}

uses
  ctypes, sdl3, sdl3util;

var
  r: TSDL_Rect;
  fr: TSDL_FRect;
  t0: cuint64;
begin
  WriteLn('event struct size: ', SizeOf(TSDL_Event), ' bytes (want 128)');

  if not SDL_Init(0) then begin
    WriteLn('SDL_Init(0) failed: ', SdlError);
    Halt(1);
  end;

  t0 := SDL_GetTicks;
  WriteLn('SDL_GetTicks: ', t0);

  r := SdlRect(10, 20, 100, 40);
  fr := SdlFRect(1.5, 2.5, 3.0, 4.0);
  WriteLn('SdlRect: ', r.X, ',', r.Y, ',', r.W, ',', r.H);
  WriteLn('SdlFRect: ', fr.X:0:1, ',', fr.Y:0:1, ',', fr.W:0:1, ',', fr.H:0:1);

  SDL_Quit;
  WriteLn('ok');
end.
