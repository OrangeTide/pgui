{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit sdl3util;

{** Convenience layer over the raw sdl3 binding.

  The raw binding speaks C: PAnsiChar titles, pointer out-parameters, and a
  renderer name that is almost always nil. This layer wraps the handful of calls
  where that friction shows, so the native backend works in Pascal strings and
  plain integers. It holds no state and adds no policy. Anything not wrapped here
  is called straight through sdl3.

  The rectangle builders mirror the core's own Rect() helper, so a caller writes
  SdlFRect(l, t, w, h) the way it writes Rect(l, t, r, b) elsewhere. }

{$mode objfpc}{$H+}

interface

uses
  ctypes, sdl3;

{** the last SDL error as a Pascal string. }
function SdlError: String;

{** create a window with a Pascal-string title.
  returns nil on failure; call SdlError for the reason. }
function SdlCreateWindow(const title: String; w, h: LongInt;
  flags: cuint64): PSDL_Window;

{** create the default 2D renderer for a window (no named driver).
  returns nil on failure. }
function SdlCreateRenderer(window: PSDL_Window): PSDL_Renderer;

{** set a window title from a Pascal string.
  returns False on failure. }
function SdlSetWindowTitle(window: PSDL_Window; const title: String): Boolean;

{** the window's current title as a Pascal string, empty when unset. }
function SdlGetWindowTitle(window: PSDL_Window): String;

{** the window's size in screen coordinates.
  returns False on failure, leaving w and h untouched. }
function SdlGetWindowSize(window: PSDL_Window; out w, h: LongInt): Boolean;

{** the window's size in pixels, which differs from screen coordinates on a
  high-density display.
  returns False on failure. }
function SdlGetWindowSizeInPixels(window: PSDL_Window; out w, h: LongInt): Boolean;

{ Rectangle builders, left/top/width/height. }
function SdlRect(x, y, w, h: LongInt): TSDL_Rect;
function SdlFRect(x, y, w, h: Single): TSDL_FRect;

implementation

function SdlError: String;
var
  p: PAnsiChar;
begin
  p := SDL_GetError;
  if p = nil then
    SdlError := ''
  else
    SdlError := p;
end;

function SdlCreateWindow(const title: String; w, h: LongInt;
  flags: cuint64): PSDL_Window;
begin
  SdlCreateWindow := SDL_CreateWindow(PAnsiChar(title), w, h, flags);
end;

function SdlCreateRenderer(window: PSDL_Window): PSDL_Renderer;
begin
  SdlCreateRenderer := SDL_CreateRenderer(window, nil);
end;

function SdlSetWindowTitle(window: PSDL_Window; const title: String): Boolean;
begin
  SdlSetWindowTitle := SDL_SetWindowTitle(window, PAnsiChar(title));
end;

function SdlGetWindowTitle(window: PSDL_Window): String;
var
  p: PAnsiChar;
begin
  p := SDL_GetWindowTitle(window);
  if p = nil then
    SdlGetWindowTitle := ''
  else
    SdlGetWindowTitle := p;
end;

function SdlGetWindowSize(window: PSDL_Window; out w, h: LongInt): Boolean;
var
  cw, ch: cint;
begin
  SdlGetWindowSize := SDL_GetWindowSize(window, @cw, @ch);
  if SdlGetWindowSize then begin
    w := cw;
    h := ch;
  end;
end;

function SdlGetWindowSizeInPixels(window: PSDL_Window; out w, h: LongInt): Boolean;
var
  cw, ch: cint;
begin
  SdlGetWindowSizeInPixels := SDL_GetWindowSizeInPixels(window, @cw, @ch);
  if SdlGetWindowSizeInPixels then begin
    w := cw;
    h := ch;
  end;
end;

function SdlRect(x, y, w, h: LongInt): TSDL_Rect;
begin
  SdlRect.X := x;
  SdlRect.Y := y;
  SdlRect.W := w;
  SdlRect.H := h;
end;

function SdlFRect(x, y, w, h: Single): TSDL_FRect;
begin
  SdlFRect.X := x;
  SdlFRect.Y := y;
  SdlFRect.W := w;
  SdlFRect.H := h;
end;

end.
