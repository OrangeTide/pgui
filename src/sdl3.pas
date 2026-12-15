{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit sdl3;

{** Thin SDL3 binding, the bottom layer.

  This declares the SDL3 entry points PGUI's native backend calls, and nothing
  else. It is a direct binding: each routine maps one to one onto a C symbol
  through `external 'SDL3'`, with no wrapper logic and no state. The friendlier
  Pascal-string and record-builder helpers live one layer up in sdl3util.

  The surface is video, windows, the 2D renderer, textures, events, and the
  OpenGL context calls a game needs to drive its own GL. The native backend draws
  through the SDL_Renderer; the GL section exists only for the embedded GL canvas
  and declares no GL function itself (those load through pgopengl). No audio
  symbols are declared here; add them in their own section if a backend needs them.

  Constants and struct layouts are taken from the installed SDL3 headers
  (verified against SDL 3.4). SDL3 returns C `bool`, a single byte, which maps
  to Pascal ByteBool. }

{$mode objfpc}{$H+}
{$packrecords c}

interface

uses
  ctypes;

type
  { Opaque SDL object pointers. A C caller never inspects these. }
  PSDL_Window   = Pointer;
  PSDL_Renderer = Pointer;
  PSDL_Texture  = Pointer;
  PSDL_Surface  = Pointer;

  TSDL_WindowID = cuint32;

  { SDL_Rect and SDL_FRect: the integer and float rectangles. The renderer draws
    in float coordinates; the clip rectangle is integer. }
  TSDL_Rect = record
    X, Y, W, H: cint;
  end;
  PSDL_Rect = ^TSDL_Rect;

  TSDL_FRect = record
    X, Y, W, H: cfloat;
  end;
  PSDL_FRect = ^TSDL_FRect;

  TSDL_Point = record
    X, Y: cint;
  end;
  PSDL_Point = ^TSDL_Point;

  { SDL_Event is a 128-byte union. We read the leading type word and, per event,
    the fields PGUI needs. Each member is laid out to match its SDL3 struct up to
    the last field we read. }
  TSDL_CommonEvent = packed record
    Etype:     cuint32;
    Reserved:  cuint32;
    Timestamp: cuint64;
  end;

  TSDL_WindowEvent = packed record
    Etype:     cuint32;
    Reserved:  cuint32;
    Timestamp: cuint64;
    WindowID:  TSDL_WindowID;
    Data1:     cint32;        { RESIZED/MOVED: width or x }
    Data2:     cint32;        { RESIZED/MOVED: height or y }
  end;

  TSDL_KeyboardEvent = packed record
    Etype:     cuint32;
    Reserved:  cuint32;
    Timestamp: cuint64;
    WindowID:  TSDL_WindowID;
    Which:     cuint32;
    Scancode:  cuint32;
    Key:       cuint32;       { SDL_Keycode }
    Mods:      cuint16;
    Raw:       cuint16;
    Down:      cuint8;
    Repeated:  cuint8;
  end;

  TSDL_TextInputEvent = packed record
    Etype:     cuint32;
    Reserved:  cuint32;
    Timestamp: cuint64;
    WindowID:  TSDL_WindowID;
    Text:      PAnsiChar;     { UTF-8, owned by SDL, valid until the next pump }
  end;

  { SDL3 reports mouse positions as floats in window coordinates. }
  TSDL_MouseButtonEvent = packed record
    Etype:     cuint32;
    Reserved:  cuint32;
    Timestamp: cuint64;
    WindowID:  TSDL_WindowID;
    Which:     cuint32;
    Button:    cuint8;
    Down:      cuint8;
    Clicks:    cuint8;
    Padding:   cuint8;
    X, Y:      cfloat;
  end;

  TSDL_MouseMotionEvent = packed record
    Etype:      cuint32;
    Reserved:   cuint32;
    Timestamp:  cuint64;
    WindowID:   TSDL_WindowID;
    Which:      cuint32;
    State:      cuint32;
    X, Y:       cfloat;
    Xrel, Yrel: cfloat;
  end;

  TSDL_MouseWheelEvent = packed record
    Etype:          cuint32;
    Reserved:       cuint32;
    Timestamp:      cuint64;
    WindowID:       TSDL_WindowID;
    Which:          cuint32;
    X, Y:           cfloat;   { scroll deltas; precede Direction to match SDL3 }
    Direction:      cuint32;
    MouseX, MouseY: cfloat;
  end;

  TSDL_Event = record
    case LongInt of
      0: (Etype:   cuint32);
      1: (Common:  TSDL_CommonEvent);
      2: (Window:  TSDL_WindowEvent);
      3: (Key:     TSDL_KeyboardEvent);
      4: (Text:    TSDL_TextInputEvent);
      5: (Button:  TSDL_MouseButtonEvent);
      6: (Motion:  TSDL_MouseMotionEvent);
      7: (Wheel:   TSDL_MouseWheelEvent);
      8: (Padding: array[0..127] of Byte);
  end;
  PSDL_Event = ^TSDL_Event;

  { SDL_HitTest: SDL calls this back to ask what a point in a borderless window
    means. Return one of the SDL_HITTEST_ results below. This is how PGUI gets
    the OS to move and resize a window it draws the chrome for. }
  TSDL_HitTest = function(win: PSDL_Window; const area: PSDL_Point;
    data: Pointer): cint; cdecl;

const
  { ---- subsystem flags ---- }
  SDL_INIT_VIDEO = cuint32($00000020);

  { ---- window flags ---- }
  SDL_WINDOW_FULLSCREEN        = cuint64($0000000000000001);
  SDL_WINDOW_OPENGL            = cuint64($0000000000000002);
  SDL_WINDOW_HIDDEN            = cuint64($0000000000000008);
  SDL_WINDOW_BORDERLESS        = cuint64($0000000000000010);
  SDL_WINDOW_RESIZABLE         = cuint64($0000000000000020);
  SDL_WINDOW_HIGH_PIXEL_DENSITY = cuint64($0000000000002000);
  SDL_WINDOW_ALWAYS_ON_TOP     = cuint64($0000000000010000);
  SDL_WINDOW_UTILITY           = cuint64($0000000000020000);

  { ---- event types ---- }
  SDL_EVENT_QUIT = $100;

  SDL_EVENT_WINDOW_SHOWN             = $202;
  SDL_EVENT_WINDOW_HIDDEN            = $203;
  SDL_EVENT_WINDOW_EXPOSED           = $204;
  SDL_EVENT_WINDOW_MOVED             = $205;
  SDL_EVENT_WINDOW_RESIZED           = $206;
  SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED = $207;
  SDL_EVENT_WINDOW_FOCUS_GAINED     = $20E;
  SDL_EVENT_WINDOW_FOCUS_LOST       = $20F;
  SDL_EVENT_WINDOW_CLOSE_REQUESTED  = $210;

  SDL_EVENT_KEY_DOWN   = $300;
  SDL_EVENT_KEY_UP     = $301;
  SDL_EVENT_TEXT_INPUT = $303;

  SDL_EVENT_MOUSE_MOTION      = $400;
  SDL_EVENT_MOUSE_BUTTON_DOWN = $401;
  SDL_EVENT_MOUSE_BUTTON_UP   = $402;
  SDL_EVENT_MOUSE_WHEEL       = $403;

  { ---- mouse buttons ---- }
  SDL_BUTTON_LEFT   = 1;
  SDL_BUTTON_MIDDLE = 2;
  SDL_BUTTON_RIGHT  = 3;

  { ---- SDL_HitTestResult ---- }
  SDL_HITTEST_NORMAL             = 0;
  SDL_HITTEST_DRAGGABLE          = 1;
  SDL_HITTEST_RESIZE_TOPLEFT     = 2;
  SDL_HITTEST_RESIZE_TOP         = 3;
  SDL_HITTEST_RESIZE_TOPRIGHT    = 4;
  SDL_HITTEST_RESIZE_RIGHT       = 5;
  SDL_HITTEST_RESIZE_BOTTOMRIGHT = 6;
  SDL_HITTEST_RESIZE_BOTTOM      = 7;
  SDL_HITTEST_RESIZE_BOTTOMLEFT  = 8;
  SDL_HITTEST_RESIZE_LEFT        = 9;

  { ---- pixel formats (for textures) ---- }
  SDL_PIXELFORMAT_RGBA8888 = cuint32($16462004);
  SDL_PIXELFORMAT_ARGB8888 = cuint32($16362004);   { logical 0xAARRGGBB, a TColor }
  SDL_PIXELFORMAT_ABGR8888 = cuint32($16762004);

  { ---- SDL_TextureAccess ---- }
  SDL_TEXTUREACCESS_STATIC    = 0;
  SDL_TEXTUREACCESS_STREAMING = 1;
  SDL_TEXTUREACCESS_TARGET    = 2;

  { ---- SDL_ScaleMode ---- }
  SDL_SCALEMODE_NEAREST = 0;
  SDL_SCALEMODE_LINEAR  = 1;

  { ---- SDL_BlendMode ---- }
  SDL_BLENDMODE_NONE  = cuint32($00000000);
  SDL_BLENDMODE_BLEND = cuint32($00000001);

  { ---- a few standard scancodes (USB HID usage ids) ---- }
  SDL_SCANCODE_A         = 4;
  SDL_SCANCODE_Z         = 29;
  SDL_SCANCODE_1         = 30;
  SDL_SCANCODE_0         = 39;
  SDL_SCANCODE_RETURN    = 40;
  SDL_SCANCODE_ESCAPE    = 41;
  SDL_SCANCODE_BACKSPACE = 42;
  SDL_SCANCODE_TAB       = 43;
  SDL_SCANCODE_SPACE     = 44;
  SDL_SCANCODE_F1        = 58;
  SDL_SCANCODE_F10       = 67;
  SDL_SCANCODE_F12       = 69;
  SDL_SCANCODE_HOME      = 74;
  SDL_SCANCODE_PAGEUP    = 75;
  SDL_SCANCODE_DELETE    = 76;
  SDL_SCANCODE_END       = 77;
  SDL_SCANCODE_PAGEDOWN  = 78;
  SDL_SCANCODE_RIGHT     = 79;
  SDL_SCANCODE_LEFT      = 80;
  SDL_SCANCODE_DOWN      = 81;
  SDL_SCANCODE_UP        = 82;
  { key modifier mask bits, as reported in a keyboard event's Mods }
  SDL_KMOD_LSHIFT        = $0001;
  SDL_KMOD_RSHIFT        = $0002;
  SDL_KMOD_SHIFT         = SDL_KMOD_LSHIFT or SDL_KMOD_RSHIFT;
  SDL_KMOD_LCTRL         = $0040;
  SDL_KMOD_RCTRL         = $0080;
  SDL_KMOD_CTRL          = SDL_KMOD_LCTRL or SDL_KMOD_RCTRL;

  SDL_SCANCODE_LCTRL     = 224;
  SDL_SCANCODE_LSHIFT    = 225;
  SDL_SCANCODE_LALT      = 226;
  SDL_SCANCODE_LGUI      = 227;
  SDL_SCANCODE_RCTRL     = 228;
  SDL_SCANCODE_RSHIFT    = 229;
  SDL_SCANCODE_RALT      = 230;
  SDL_SCANCODE_RGUI      = 231;

{ ---- lifetime and timing ---- }
function SDL_Init(flags: cuint32): ByteBool; cdecl; external 'SDL3';
function SDL_InitSubSystem(flags: cuint32): ByteBool; cdecl; external 'SDL3';
procedure SDL_Quit; cdecl; external 'SDL3';
function SDL_GetError: PAnsiChar; cdecl; external 'SDL3';
function SDL_GetTicks: cuint64; cdecl; external 'SDL3';
procedure SDL_Delay(ms: cuint32); cdecl; external 'SDL3';

{ ---- windows ---- }
function SDL_CreateWindow(const title: PAnsiChar; w, h: cint;
  flags: cuint64): PSDL_Window; cdecl; external 'SDL3';
procedure SDL_DestroyWindow(window: PSDL_Window); cdecl; external 'SDL3';
function SDL_ShowWindow(window: PSDL_Window): ByteBool; cdecl; external 'SDL3';
function SDL_HideWindow(window: PSDL_Window): ByteBool; cdecl; external 'SDL3';
function SDL_RaiseWindow(window: PSDL_Window): ByteBool; cdecl; external 'SDL3';
function SDL_SetWindowTitle(window: PSDL_Window; const title: PAnsiChar): ByteBool; cdecl; external 'SDL3';
function SDL_GetWindowTitle(window: PSDL_Window): PAnsiChar; cdecl; external 'SDL3';
function SDL_SetWindowPosition(window: PSDL_Window; x, y: cint): ByteBool; cdecl; external 'SDL3';
function SDL_GetWindowPosition(window: PSDL_Window; x, y: pcint): ByteBool; cdecl; external 'SDL3';
function SDL_SetWindowSize(window: PSDL_Window; w, h: cint): ByteBool; cdecl; external 'SDL3';
function SDL_GetWindowSize(window: PSDL_Window; w, h: pcint): ByteBool; cdecl; external 'SDL3';
function SDL_GetWindowSizeInPixels(window: PSDL_Window; w, h: pcint): ByteBool; cdecl; external 'SDL3';
function SDL_SetWindowMinimumSize(window: PSDL_Window; minW, minH: cint): ByteBool; cdecl; external 'SDL3';
function SDL_SetWindowBordered(window: PSDL_Window; bordered: ByteBool): ByteBool; cdecl; external 'SDL3';
function SDL_SetWindowResizable(window: PSDL_Window; resizable: ByteBool): ByteBool; cdecl; external 'SDL3';
function SDL_GetWindowID(window: PSDL_Window): TSDL_WindowID; cdecl; external 'SDL3';
function SDL_GetWindowFromID(id: TSDL_WindowID): PSDL_Window; cdecl; external 'SDL3';
function SDL_SetWindowHitTest(window: PSDL_Window; callback: TSDL_HitTest;
  callbackData: Pointer): ByteBool; cdecl; external 'SDL3';

{ ---- renderer ---- }
function SDL_CreateRenderer(window: PSDL_Window; const name: PAnsiChar): PSDL_Renderer; cdecl; external 'SDL3';
procedure SDL_DestroyRenderer(renderer: PSDL_Renderer); cdecl; external 'SDL3';
function SDL_SetRenderVSync(renderer: PSDL_Renderer; vsync: cint): ByteBool; cdecl; external 'SDL3';
function SDL_SetRenderDrawColor(renderer: PSDL_Renderer; r, g, b, a: cuint8): ByteBool; cdecl; external 'SDL3';
function SDL_SetRenderDrawBlendMode(renderer: PSDL_Renderer; blendMode: cuint32): ByteBool; cdecl; external 'SDL3';
function SDL_RenderClear(renderer: PSDL_Renderer): ByteBool; cdecl; external 'SDL3';
function SDL_RenderFillRect(renderer: PSDL_Renderer; const rect: PSDL_FRect): ByteBool; cdecl; external 'SDL3';
function SDL_RenderRect(renderer: PSDL_Renderer; const rect: PSDL_FRect): ByteBool; cdecl; external 'SDL3';
function SDL_RenderLine(renderer: PSDL_Renderer; x1, y1, x2, y2: cfloat): ByteBool; cdecl; external 'SDL3';
function SDL_SetRenderClipRect(renderer: PSDL_Renderer; const rect: PSDL_Rect): ByteBool; cdecl; external 'SDL3';
function SDL_SetRenderTarget(renderer: PSDL_Renderer; texture: PSDL_Texture): ByteBool; cdecl; external 'SDL3';
function SDL_GetCurrentRenderOutputSize(renderer: PSDL_Renderer; w, h: pcint): ByteBool; cdecl; external 'SDL3';
function SDL_RenderPresent(renderer: PSDL_Renderer): ByteBool; cdecl; external 'SDL3';

{ ---- textures (for the font and 1-bit bitmaps) ---- }
function SDL_CreateTexture(renderer: PSDL_Renderer; format: cuint32;
  access, w, h: cint): PSDL_Texture; cdecl; external 'SDL3';
procedure SDL_DestroyTexture(texture: PSDL_Texture); cdecl; external 'SDL3';
function SDL_UpdateTexture(texture: PSDL_Texture; const rect: PSDL_Rect;
  const pixels: Pointer; pitch: cint): ByteBool; cdecl; external 'SDL3';
function SDL_SetTextureBlendMode(texture: PSDL_Texture; blendMode: cuint32): ByteBool; cdecl; external 'SDL3';
function SDL_SetTextureScaleMode(texture: PSDL_Texture; scaleMode: cint): ByteBool; cdecl; external 'SDL3';
function SDL_SetTextureColorMod(texture: PSDL_Texture; r, g, b: cuint8): ByteBool; cdecl; external 'SDL3';
function SDL_SetTextureAlphaMod(texture: PSDL_Texture; alpha: cuint8): ByteBool; cdecl; external 'SDL3';
function SDL_RenderTexture(renderer: PSDL_Renderer; texture: PSDL_Texture;
  const srcrect, dstrect: PSDL_FRect): ByteBool; cdecl; external 'SDL3';

{ ---- surfaces and screenshots ---- }
function SDL_RenderReadPixels(renderer: PSDL_Renderer; const rect: PSDL_Rect): PSDL_Surface; cdecl; external 'SDL3';
function SDL_ReadSurfacePixel(surface: PSDL_Surface; x, y: cint;
  r, g, b, a: pcuint8): ByteBool; cdecl; external 'SDL3';
function SDL_SaveBMP(surface: PSDL_Surface; const fileName: PAnsiChar): ByteBool; cdecl; external 'SDL3';
procedure SDL_DestroySurface(surface: PSDL_Surface); cdecl; external 'SDL3';

{ ---- events and text input ---- }
procedure SDL_PumpEvents; cdecl; external 'SDL3';
function SDL_PollEvent(event: PSDL_Event): ByteBool; cdecl; external 'SDL3';
function SDL_PushEvent(event: PSDL_Event): ByteBool; cdecl; external 'SDL3';
function SDL_StartTextInput(window: PSDL_Window): ByteBool; cdecl; external 'SDL3';
function SDL_StopTextInput(window: PSDL_Window): ByteBool; cdecl; external 'SDL3';

{ ---- clipboard ---- }
{ SDL_GetClipboardText returns a freshly allocated UTF-8 string; free it with
  SDL_free. }
function SDL_GetClipboardText: PAnsiChar; cdecl; external 'SDL3';
function SDL_SetClipboardText(const text: PAnsiChar): ByteBool; cdecl; external 'SDL3';
procedure SDL_free(mem: Pointer); cdecl; external 'SDL3';

{ ---- OpenGL contexts ----
  A game that drives its own OpenGL (rather than the SDL 2D renderer) opens its
  window with SDL_WINDOW_OPENGL, makes a context here, and loads GL entry points
  through SDL_GL_GetProcAddress. PGUI itself names no GL symbol; see pgopengl. }
type
  SDL_GLContext = Pointer;   { opaque; a C caller never inspects it }
  SDL_GLattr    = cint;

const
  SDL_GL_RED_SIZE               = 0;
  SDL_GL_GREEN_SIZE             = 1;
  SDL_GL_BLUE_SIZE              = 2;
  SDL_GL_DOUBLEBUFFER           = 5;
  SDL_GL_DEPTH_SIZE             = 6;
  SDL_GL_CONTEXT_MAJOR_VERSION  = 17;
  SDL_GL_CONTEXT_MINOR_VERSION  = 18;
  SDL_GL_CONTEXT_PROFILE_MASK   = 21;

  SDL_GL_CONTEXT_PROFILE_CORE          = $0001;
  SDL_GL_CONTEXT_PROFILE_COMPATIBILITY = $0002;
  SDL_GL_CONTEXT_PROFILE_ES            = $0004;

function SDL_GL_SetAttribute(attr: SDL_GLattr; value: cint): ByteBool; cdecl; external 'SDL3';
function SDL_GL_CreateContext(window: PSDL_Window): SDL_GLContext; cdecl; external 'SDL3';
function SDL_GL_MakeCurrent(window: PSDL_Window; context: SDL_GLContext): ByteBool; cdecl; external 'SDL3';
function SDL_GL_SwapWindow(window: PSDL_Window): ByteBool; cdecl; external 'SDL3';
function SDL_GL_DestroyContext(context: SDL_GLContext): ByteBool; cdecl; external 'SDL3';
function SDL_GL_GetProcAddress(const proc: PAnsiChar): Pointer; cdecl; external 'SDL3';
function SDL_GL_SetSwapInterval(interval: cint): ByteBool; cdecl; external 'SDL3';

implementation

end.
