{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pghost;

{** The window-host seam.

  TWindowHost is how PGUI opens windows, draws into them, and reads input,
  without naming a window system. The native backend (pghostsdl) maps each PGUI
  window onto a real OS window through SDL3. The embedded backend will draw PGUI
  windows inside a surface a game already owns. The layers above, the chrome and
  the meta window manager, talk only to this interface, so they do not change
  between the two.

  A window is named by an opaque TPgWindowId that stays valid for the window's
  life. Events carry the id of the window they target. Drag-move and resize of a
  borderless window run through a hit test: the host asks, for a point, whether
  it falls on the title area or a resize edge, and the OS then performs the move
  or resize. The chrome supplies that hit test, so the host stays ignorant of
  where the title bar is. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas;

type
  TPgWindowId = LongWord;   { 0 is "no window" }
  TPgWindowIdArray = array of TPgWindowId;

  TPgEventKind = (
    peNone,
    peQuit,                 { the application was asked to quit }
    peMouseDown, peMouseUp, peMouseMove, peMouseWheel,
    peKeyDown, peKeyUp, peTextInput,
    peWindowResized,        { W, H hold the new size }
    peWindowClose,          { this window was asked to close }
    peWindowFocus, peWindowBlur,
    peWindowExpose          { the window should be redrawn }
  );

  {** One input or window event, already mapped to the target window. Mouse
    coordinates are window pixels. Button is 0 left, 1 middle, 2 right. Key is a
    scancode. Text holds the characters of a peTextInput. }
  TPgEvent = record
    Kind:   TPgEventKind;
    Window: TPgWindowId;
    X, Y:   LongInt;
    Button: LongInt;
    Wheel:  LongInt;
    Key:    LongInt;
    Shift:  Boolean;        { a shift key was held, for a key event }
    Ctrl:   Boolean;        { a control key was held, for a key event }
    Text:   String;
    W, H:   LongInt;
  end;

  { What a point in a window means for a borderless move or resize. The chrome
    returns phDrag over the title area and a phResize value over an edge or
    corner, phNormal everywhere else. }
  TPgHitKind = (
    phNormal, phDrag,
    phResizeTL, phResizeT, phResizeTR, phResizeR,
    phResizeBR, phResizeB, phResizeBL, phResizeL,
    phIconify               { the iconify box }
  );

  {** A chrome-supplied hit test. Given a point and the window size, it returns
    what that point means. user is the context the chrome registered. }
  TPgHitTest = function(x, y, w, h: LongInt; user: Pointer): TPgHitKind;

const
  { Key codes an event's Key field carries, the USB HID usage ids a key press
    maps to. The seam promises these few, enough to drive menus from the
    keyboard; a backend reports the same values. }
  PgKeyReturn    = 40;
  PgKeyEscape    = 41;
  PgKeyBackspace = 42;
  PgKeyTab       = 43;
  PgKeyHome      = 74;
  PgKeyDelete    = 76;   { forward delete }
  PgKeyEnd       = 77;
  PgKeyF10       = 67;
  PgKeyRight     = 79;
  PgKeyLeft      = 80;
  PgKeyDown      = 81;
  PgKeyUp        = 82;

type

  {** The abstract window host. }
  TWindowHost = class
  public
    {** bind a font to a text role for every window this host draws. fontPath is
      a TrueType file and fontSize is the logical point size; a native host opens
      the face at the device size and keeps it for its own lifetime, so the role
      fonts survive a window resize. Set the roles before opening windows: a
      window picks up the roles in force when its canvas is built, so a window
      already open takes a change only when it is next rebuilt, as on a resize.
      Passing an empty path clears the role. The default does nothing, for a host
      without its own fonts: the embedded host is one, where the game owns the
      base canvas and calls that canvas's own SetRoleFont instead. }
    procedure SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt); virtual;

    {** open a window and return its id, or 0 on failure. }
    function OpenWindow(const title: String; w, h: LongInt): TPgWindowId; virtual; abstract;
    procedure CloseWindow(id: TPgWindowId); virtual; abstract;

    {** the canvas that draws into a window, or nil for an unknown id. The host
      owns it; do not free it. }
    function CanvasOf(id: TPgWindowId): TCanvas; virtual; abstract;

    procedure SetTitle(id: TPgWindowId; const title: String); virtual; abstract;
    procedure GetWindowSize(id: TPgWindowId; out w, h: LongInt); virtual; abstract;
    procedure SetWindowSize(id: TPgWindowId; w, h: LongInt); virtual; abstract;
    {** move a window's top-left to a screen position, for a pinned bar. }
    procedure SetWindowPosition(id: TPgWindowId; x, y: LongInt); virtual; abstract;

    {** register the chrome's hit test for a window, for borderless move and
      resize. Pass nil to clear it. }
    procedure SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer); virtual; abstract;

    {** show what has been drawn into a window. }
    procedure Present(id: TPgWindowId); virtual; abstract;

    {** take the next event. Returns False and leaves ev.Kind peNone when the
      queue is empty. }
    function PollEvent(out ev: TPgEvent): Boolean; virtual; abstract;

    function WindowCount: LongInt; virtual; abstract;

    {** the window ids in back-to-front paint order, for a backend that
      composites many windows onto one surface and must impose the order. The
      default returns an empty array, which tells the shell the order does not
      matter (the native backend, where the OS window manager composites). The
      embedded backend returns its window-manager z-order. }
    function PaintOrder: TPgWindowIdArray; virtual;
  end;

{** Resolve the device-pixels-per-logical-pixel scale a native host should use.
  detected is what the host read from the display (1 when it cannot tell). The
  PGUI_SCALE environment variable overrides it when set to a positive integer, so
  a non-HiDPI display, a test, or a user who wants a different factor can force
  one. The result is at least 1. Integer factors only: a fractional display factor
  is rounded by the caller before it reaches here, which keeps the pixel geometry
  exact. }
function PgResolveScale(detected: LongInt): LongInt;

implementation

uses
  SysUtils;

function TWindowHost.PaintOrder: TPgWindowIdArray;
begin
  PaintOrder := nil;
end;

procedure TWindowHost.SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt);
begin
  { a host without its own fonts ignores this; a native host overrides it }
end;

function PgResolveScale(detected: LongInt): LongInt;
var
  s: String;
  v, code: LongInt;
begin
  s := GetEnvironmentVariable('PGUI_SCALE');
  if s <> '' then begin
    Val(s, v, code);
    if (code = 0) and (v >= 1) then exit(v);
  end;
  if detected < 1 then detected := 1;
  PgResolveScale := detected;
end;


end.
