{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pghostx11;

{** An X11-native window host: TWindowHost over Xlib, no SDL.

  TX11Host opens a window per PGUI window and draws the whole UI in software, the
  same pixels every backend uses. Each window owns a pgcanvasmem.TMemCanvas; the
  host wraps that RGBA buffer in an XImage and blits it with XPutImage. There is no
  native text or vector drawing: this is option (a) of the drawing model (see
  DESIGN.md), native window and input over the software canvas.

  This is milestone X1 of the X11 backend (ROADMAP Arc 22): pixels on screen. Input,
  borderless chrome, and the clipboard are the later milestones.

  The buffer the XImage points at is the TMemCanvas's own, so it is never freed
  through XDestroyImage (the data pointer is cleared first); the canvas owns it.

  Linux only: off Linux the unit compiles to a stub whose Ready is False, so a
  program can name it unconditionally and skip at run time. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pghost
  {$IFDEF LINUX}, x, xlib, xutil, xatom, keysym, pgfont, pgcanvasmem, pgrolefont{$ENDIF};

{$IFDEF LINUX}
type
  TX11WindowRec = record
    Id:      TPgWindowId;
    Win:     TWindow;      { the X window id }
    Gc:      TGC;
    Img:     PXImage;      { wraps the canvas buffer; data not owned }
    Canvas:  TMemCanvas;
    Xic:     PXIC;         { the input context, for UTF-8 and composed text }
    W, H:    LongInt;
    HitProc: TPgHitTest;
    HitUser: Pointer;
    InUse:   Boolean;
  end;
{$ENDIF}

type
  TX11Host = class(TWindowHost)
  private
    FReady: Boolean;
    FLastError: String;
    FScale:   LongInt;      { device pixels per logical pixel, at least 1 }
    {$IFDEF LINUX}
    FDisplay: PDisplay;
    FScreen:  LongInt;
    FRoot:    TWindow;
    FVisual:  PVisual;
    FDepth:   LongInt;
    FXim:     PXIM;         { the input method, or nil if none could be opened }
    FFace:    TFontFace;
    FRoles:   TRoleFontSet;
    FWindows: array of TX11WindowRec;
    FNextId:  TPgWindowId;
    FWmProtocols: TAtom;   { the WM_PROTOCOLS message type }
    FWmDelete:    TAtom;   { the WM_DELETE_WINDOW protocol atom }
    FMotif:       TAtom;   { _MOTIF_WM_HINTS, to drop the decorations }
    FNetMove:     TAtom;   { _NET_WM_MOVERESIZE, or 0 if the WM lacks it }
    FNetName:     TAtom;   { _NET_WM_NAME, the UTF-8 window title }
    { the CLIPBOARD selection. A hidden window owns the selection and receives a
      paste, so the clipboard outlives any single PGUI window. }
    FClipWin:     TWindow;
    FClipText:    String;
    FClipboard:   TAtom;   { CLIPBOARD }
    FUtf8:        TAtom;   { UTF8_STRING }
    FTargets:     TAtom;   { TARGETS }
    FIncr:        TAtom;   { INCR, the marker for a large incremental transfer }
    FClipProp:    TAtom;   { the property a paste is delivered through }
    { manual move/resize tracking, the fallback when the WM offers no
      _NET_WM_MOVERESIZE. The EWMH path hands the drag to the WM instead. }
    FMoving, FResizing: Boolean;
    FTrackIdx:  LongInt;
    FTrackKind: TPgHitKind;
    FTrackRX, FTrackRY: LongInt;            { pointer at press, root coords }
    FTrackX, FTrackY, FTrackW, FTrackH: LongInt;  { window geometry at press }
    function DetectScale: LongInt;
    function IndexById(id: TPgWindowId): LongInt;
    function IndexByWin(win: TWindow): LongInt;
    function Add(const rec: TX11WindowRec): LongInt;
    procedure MakeImage(i: LongInt);
    procedure DropImage(i: LongInt);
    procedure Resized(i, w, h: LongInt);
    procedure SetBorderless(win: TWindow);
    procedure SetWmName(win: TWindow; const title: String);
    function WmSupports(a: TAtom): Boolean;
    function ChromeKind(i, x, y: LongInt): TPgHitKind;
    procedure BeginChrome(i: LongInt; kind: TPgHitKind; rootX, rootY: LongInt);
    procedure TrackChrome(rootX, rootY: LongInt);
    procedure ServeSelection(const req: TXSelectionRequestEvent);
    { gather the chunks of an INCR (incremental) selection transfer, the way a
      large paste arrives: successive PropertyNotify events until a zero-length
      chunk ends it. }
    function ReadIncr: String;
    { the CLIPBOARD selection, wired into the pgclip hooks. ClipGet converts the
      selection and waits briefly for the owner to answer; ClipSet takes
      ownership and serves later paste requests. }
    function ClipGet: String;
    procedure ClipSet(const s: String);
    function Translate(const xe: TXEvent; out ev: TPgEvent): Boolean;
    {$ENDIF}
  public
    constructor Create(const fontPath: String; fontSize: LongInt); overload;
    constructor Create(fontSize: LongInt); overload;
    destructor Destroy; override;
    property Ready: Boolean read FReady;
    property LastError: String read FLastError;
    { device pixels per logical pixel, at least 1. An app that loads its own
      bitmaps at the display resolution reads this; the widgets do not need it. }
    property Scale: LongInt read FScale;

    procedure SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt); override;
    function OpenWindow(const title: String; w, h: LongInt): TPgWindowId; override;
    procedure CloseWindow(id: TPgWindowId); override;
    function CanvasOf(id: TPgWindowId): TCanvas; override;
    procedure SetTitle(id: TPgWindowId; const title: String); override;
    procedure GetWindowSize(id: TPgWindowId; out w, h: LongInt); override;
    procedure SetWindowSize(id: TPgWindowId; w, h: LongInt); override;
    procedure SetWindowPosition(id: TPgWindowId; x, y: LongInt); override;
    procedure SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer); override;
    procedure Present(id: TPgWindowId); override;
    function PollEvent(out ev: TPgEvent): Boolean; override;
    function WindowCount: LongInt; override;

    {** save a window's current frame to a PNG file, for tests and headless
      capture. It reads the software canvas buffer directly, so it is valid with
      no mapped window. Returns False on an unknown id or a write failure. }
    function SaveShot(id: TPgWindowId; const path: String): Boolean;

    {$IFDEF LINUX}
    {** the native handles, for interop with existing Xlib code (and for the
      input test, which injects events on this very connection). NativeWindow
      returns 0 for an unknown id. }
    function NativeDisplay: PDisplay;
    function NativeWindow(id: TPgWindowId): TWindow;
    {$ENDIF}
  end;

{$IFDEF LINUX}
const
  PgX11MinW = 140;   { a borderless window will not resize below this }
  PgX11MinH = 100;

{** Compute a window's new top-left rect under a resize of one edge or corner,
  with a minimum-size clamp that keeps the opposite edge fixed. Pure geometry in
  a top-left space (y grows down); dx, dy are the pointer's movement since the
  press, in root pixels. Exposed for the chrome test. }
procedure PgX11Resize(kind: TPgHitKind; sx, sy, sw, sh, dx, dy, minW, minH: LongInt;
  out nx, ny, nw, nh: LongInt);
{$ENDIF}

implementation

{$IFDEF LINUX}

uses
  ctypes, sysutils, pgfontfind, pgclip, FPImage, FPWritePNG;

const
  LC_CTYPE = 0;   { the glibc category for character classification }

{ Set the C locale from the environment, so the X input method loads the user's
  compose and keyboard tables. Declared here to avoid pulling in a whole locale
  unit. }
function setlocale(category: cint; locale: PChar): PChar; cdecl; external 'c' name 'setlocale';

var
  gX11Host: TX11Host = nil;   { the host whose selection serves the clip hooks }

function X11ClipGet: String;
begin
  if gX11Host <> nil then X11ClipGet := gX11Host.ClipGet
  else X11ClipGet := '';
end;

procedure X11ClipSet(const s: String);
begin
  if gX11Host <> nil then gX11Host.ClipSet(s);
end;

{ ---- lifetime ---- }

constructor TX11Host.Create(const fontPath: String; fontSize: LongInt);
begin
  inherited Create;
  FNextId := 1;
  FDisplay := XOpenDisplay(nil);
  FReady := FDisplay <> nil;
  if not FReady then begin
    FLastError := 'cannot open the X display';
    exit;
  end;
  FScreen := XDefaultScreen(FDisplay);
  FRoot := XRootWindow(FDisplay, FScreen);
  FVisual := XDefaultVisual(FDisplay, FScreen);
  FDepth := XDefaultDepth(FDisplay, FScreen);
  { The software canvas is 32-bit 0xAARRGGBB, which XCreateImage can wrap only on
    a TrueColor (or DirectColor) visual at depth 24 or 32, the default on any
    modern server. On an exotic default visual, an 8-bit palette or a 16-bit
    packed one, fail with a clear message rather than let XCreateImage render
    garbage or raise a BadMatch later. }
  if ((FVisual^.c_class <> TrueColor) and (FVisual^.c_class <> DirectColor))
     or ((FDepth <> 24) and (FDepth <> 32)) then begin
    FReady := False;
    FLastError := 'unsupported X visual: need TrueColor or DirectColor '
      + 'at depth 24 or 32';
    exit;
  end;
  FWmProtocols := XInternAtom(FDisplay, 'WM_PROTOCOLS', TBool(0));
  FWmDelete := XInternAtom(FDisplay, 'WM_DELETE_WINDOW', TBool(0));
  FMotif := XInternAtom(FDisplay, '_MOTIF_WM_HINTS', TBool(0));
  FTrackIdx := -1;
  { use the WM's own move/resize only if it advertises the protocol; otherwise
    fall back to tracking the pointer ourselves (the no-WM and simple-WM case). }
  FNetMove := XInternAtom(FDisplay, '_NET_WM_MOVERESIZE', TBool(0));
  if not WmSupports(FNetMove) then FNetMove := 0;
  FNetName := XInternAtom(FDisplay, '_NET_WM_NAME', TBool(0));
  { the clipboard: a hidden 1x1 window owns the CLIPBOARD selection and receives
    a paste, so copy and paste survive any one PGUI window closing. }
  FClipboard := XInternAtom(FDisplay, 'CLIPBOARD', TBool(0));
  FUtf8 := XInternAtom(FDisplay, 'UTF8_STRING', TBool(0));
  FTargets := XInternAtom(FDisplay, 'TARGETS', TBool(0));
  FIncr := XInternAtom(FDisplay, 'INCR', TBool(0));
  FClipProp := XInternAtom(FDisplay, 'PGUI_CLIP', TBool(0));
  FClipWin := XCreateSimpleWindow(FDisplay, FRoot, -10, -10, 1, 1, 0, 0, 0);
  { watch the property for the PropertyNotify chunks of an INCR paste. }
  XSelectInput(FDisplay, FClipWin, PropertyChangeMask);
  { Open an input method, so key presses turn into UTF-8 text with dead-key and
    compose support (a per-window input context does the lookup). The locale and
    the modifiers must be set first. A nil result just means no IM is running;
    the key handler then falls back to a plain Latin lookup, so text still works
    for the ASCII and Latin-1 keys. }
  setlocale(LC_CTYPE, '');
  XSetLocaleModifiers('');
  FXim := XOpenIM(FDisplay, nil, nil, nil);
  gX11Host := Self;
  PgClipGetHook := @X11ClipGet;
  PgClipSetHook := @X11ClipSet;
  { the display scale: the Xft.dpi resource over 96, rounded, or 1 when it is not
    set; PGUI_SCALE overrides. The face is opened at the device size so glyphs are
    crisp, and the canvas divides the metrics back to logical pixels. }
  FScale := PgResolveScale(DetectScale);
  FRoles := TRoleFontSet.Create;
  FFace := PgOpenFace(fontPath, fontSize * FScale);
  FReady := (FFace <> nil) and FFace.IsValid;
  if not FReady then FLastError := 'could not open a font (tried ' + fontPath + ')';
end;

constructor TX11Host.Create(fontSize: LongInt);
begin
  { PgFindFont returns '' when no font file is on disk; the explicit ctor then
    falls back through PgOpenFace to the compiled-in font, so text still shows. }
  Create(PgFindFont(''), fontSize);
end;

{ The display scale from the Xft.dpi X resource: that many dots per inch over the
  nominal 96, rounded to the nearest whole factor, at least 1. Returns 1 when the
  resource is unset or unparseable, which is the headless and the no-HiDPI case;
  PGUI_SCALE can still force a factor through PgResolveScale. }
function TX11Host.DetectScale: LongInt;
var
  res: PChar;
  s: String;
  dpi, code: LongInt;
begin
  DetectScale := 1;
  if FDisplay = nil then exit;
  res := XGetDefault(FDisplay, 'Xft', 'dpi');
  if res = nil then exit;
  s := Trim(String(res));
  Val(s, dpi, code);
  if (code <> 0) or (dpi <= 0) then exit;
  { round to the nearest integer factor of 96 }
  DetectScale := (dpi + 48) div 96;
  if DetectScale < 1 then DetectScale := 1;
end;

destructor TX11Host.Destroy;
var
  i: LongInt;
begin
  if FDisplay <> nil then begin
    for i := 0 to High(FWindows) do
      if FWindows[i].InUse then begin
        DropImage(i);
        FWindows[i].Canvas.Free;
        if FWindows[i].Xic <> nil then XDestroyIC(FWindows[i].Xic);
        XFreeGC(FDisplay, FWindows[i].Gc);
        XDestroyWindow(FDisplay, FWindows[i].Win);
        FWindows[i].InUse := False;
      end;
    if FXim <> nil then XCloseIM(FXim);
    if FClipWin <> 0 then XDestroyWindow(FDisplay, FClipWin);
    FFace.Free;
    XCloseDisplay(FDisplay);
    FDisplay := nil;
  end;
  FRoles.Free;
  if gX11Host = Self then begin
    gX11Host := nil;
    if PgClipGetHook = @X11ClipGet then PgClipGetHook := nil;
    if PgClipSetHook = @X11ClipSet then PgClipSetHook := nil;
  end;
  inherited Destroy;
end;

procedure TX11Host.SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt);
begin
  FRoles.SetRole(role, fontPath, fontSize);
end;

{ ---- the window list ---- }

function TX11Host.IndexById(id: TPgWindowId): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse and (FWindows[i].Id = id) then begin
      IndexById := i;
      exit;
    end;
  IndexById := -1;
end;

function TX11Host.IndexByWin(win: TWindow): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse and (FWindows[i].Win = win) then begin
      IndexByWin := i;
      exit;
    end;
  IndexByWin := -1;
end;

function TX11Host.Add(const rec: TX11WindowRec): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if not FWindows[i].InUse then begin
      FWindows[i] := rec;
      Add := i;
      exit;
    end;
  SetLength(FWindows, Length(FWindows) + 1);
  FWindows[High(FWindows)] := rec;
  Add := High(FWindows);
end;

{ Wrap the window's current canvas buffer in an XImage. The buffer is $AARRGGBB
  per pixel, which on a little-endian TrueColor visual reads as the server's
  0x??RRGGBB, so no channel swap is needed; the alpha byte is ignored at depth 24. }
procedure TX11Host.MakeImage(i: LongInt);
begin
  { the image spans the device buffer, which is the logical size times the scale;
    the X window is created at the same device size, so the blit is one to one. }
  FWindows[i].Img := XCreateImage(FDisplay, FVisual, FDepth, ZPixmap, 0,
    PChar(FWindows[i].Canvas.Pixels),
    FWindows[i].Canvas.DeviceWidth, FWindows[i].Canvas.DeviceHeight, 32, 0);
end;

{ Free the XImage struct without freeing the canvas buffer it points at. Clearing
  data first means the default destroy only frees the struct, which XFree does (the
  XDestroyImage macro is not exported by FPC's xlib). }
procedure TX11Host.DropImage(i: LongInt);
begin
  if FWindows[i].Img <> nil then begin
    FWindows[i].Img^.data := nil;
    XFree(FWindows[i].Img);
    FWindows[i].Img := nil;
  end;
end;

{ Rebuild a window's software canvas and its wrapping XImage at a new size. The
  old canvas (and the image over it) is dropped first. Used both by the explicit
  SetWindowSize and by a ConfigureNotify the window manager delivers. }
procedure TX11Host.Resized(i, w, h: LongInt);
begin
  DropImage(i);
  FWindows[i].Canvas.Free;
  FWindows[i].Canvas := TMemCanvas.Create(FFace, w, h, FScale);
  FRoles.Apply(FWindows[i].Canvas);
  FWindows[i].W := w;
  FWindows[i].H := h;
  MakeImage(i);
end;

const
  MwmHintsDecorations = 2;   { _MOTIF_WM_HINTS flags: the decorations field is set }

  { _NET_WM_MOVERESIZE direction codes (EWMH). }
  NetSizeTopLeft     = 0;
  NetSizeTop         = 1;
  NetSizeTopRight    = 2;
  NetSizeRight       = 3;
  NetSizeBottomRight = 4;
  NetSizeBottom      = 5;
  NetSizeBottomLeft  = 6;
  NetSizeLeft        = 7;
  NetMove            = 8;

procedure PgX11Resize(kind: TPgHitKind; sx, sy, sw, sh, dx, dy, minW, minH: LongInt;
  out nx, ny, nw, nh: LongInt);
var
  l, r, t, b: LongInt;
  moveL, moveR, moveT, moveB: Boolean;
begin
  l := sx; t := sy; r := sx + sw; b := sy + sh;
  moveL := kind in [phResizeL, phResizeTL, phResizeBL];
  moveR := kind in [phResizeR, phResizeTR, phResizeBR];
  moveT := kind in [phResizeT, phResizeTL, phResizeTR];
  moveB := kind in [phResizeB, phResizeBL, phResizeBR];
  if moveL then l := l + dx;
  if moveR then r := r + dx;
  if moveT then t := t + dy;
  if moveB then b := b + dy;
  if r - l < minW then
    if moveL then l := r - minW else r := l + minW;
  if b - t < minH then
    if moveT then t := b - minH else b := t + minH;
  nx := l; ny := t; nw := r - l; nh := b - t;
end;

function NetDirection(kind: TPgHitKind): LongInt;
begin
  case kind of
    phDrag:      NetDirection := NetMove;
    phResizeTL:  NetDirection := NetSizeTopLeft;
    phResizeT:   NetDirection := NetSizeTop;
    phResizeTR:  NetDirection := NetSizeTopRight;
    phResizeR:   NetDirection := NetSizeRight;
    phResizeBR:  NetDirection := NetSizeBottomRight;
    phResizeB:   NetDirection := NetSizeBottom;
    phResizeBL:  NetDirection := NetSizeBottomLeft;
    phResizeL:   NetDirection := NetSizeLeft;
  else
    NetDirection := -1;
  end;
end;

{ Strip the window-manager decorations through the Motif hint every major WM
  honors: a decorations value of 0 with the decorations flag set. }
procedure TX11Host.SetBorderless(win: TWindow);
var
  hints: array[0..4] of culong;
begin
  FillChar(hints, SizeOf(hints), 0);
  hints[0] := MwmHintsDecorations;   { flags: the decorations field is meaningful }
  hints[2] := 0;                     { decorations: none }
  XChangeProperty(FDisplay, win, FMotif, FMotif, 32, PropModeReplace,
    PByte(@hints[0]), 5);
end;

{ Set the window title. _NET_WM_NAME carries it as UTF-8, which modern window
  managers and taskbars read; XStoreName sets the legacy WM_NAME too, for an old
  manager that reads only that (it expects Latin-1, so non-ASCII degrades there,
  but the EWMH property stays correct). }
procedure TX11Host.SetWmName(win: TWindow; const title: String);
begin
  XChangeProperty(FDisplay, win, FNetName, FUtf8, 8, PropModeReplace,
    PByte(PChar(title)), Length(title));
  XStoreName(FDisplay, win, PChar(title));
end;

{ True if the window manager lists the atom in _NET_SUPPORTED on the root. }
function TX11Host.WmSupports(a: TAtom): Boolean;
var
  net: TAtom;
  actualType: TAtom;
  actualFormat: cint;
  nitems, after: culong;
  prop: PByte;
  list: pculong;   { a format-32 property reads back as an array of C long }
  i: LongInt;
begin
  WmSupports := False;
  if a = 0 then exit;
  net := XInternAtom(FDisplay, '_NET_SUPPORTED', TBool(0));
  prop := nil;
  if XGetWindowProperty(FDisplay, FRoot, net, 0, 1024, TBool(0), XA_ATOM,
       @actualType, @actualFormat, @nitems, @after, @prop) <> Success then exit;
  if (prop <> nil) and (actualType = XA_ATOM) and (actualFormat = 32) then begin
    list := pculong(prop);
    for i := 0 to LongInt(nitems) - 1 do
      if TAtom(list[i]) = a then begin
        WmSupports := True;
        break;
      end;
  end;
  if prop <> nil then XFree(prop);
end;

{ The chrome's reading of a point, phNormal when no hit test is registered. }
function TX11Host.ChromeKind(i, x, y: LongInt): TPgHitKind;
begin
  if not Assigned(FWindows[i].HitProc) then ChromeKind := phNormal
  else ChromeKind := FWindows[i].HitProc(x, y, FWindows[i].W, FWindows[i].H,
    FWindows[i].HitUser);
end;

{ Start a move or resize from a chrome hit. If the WM advertises
  _NET_WM_MOVERESIZE, hand it the drag (it grabs the pointer and does the work);
  otherwise track the pointer ourselves from the later motion events. }
procedure TX11Host.BeginChrome(i: LongInt; kind: TPgHitKind; rootX, rootY: LongInt);
var
  ev: TXEvent;
  gr: TWindow;
  gx, gy: cint;
  gw, gh, gbw, gdep: cuint;
begin
  if FNetMove <> 0 then begin
    XUngrabPointer(FDisplay, CurrentTime);
    FillChar(ev, SizeOf(ev), 0);
    ev._type := ClientMessage;
    ev.xclient.window := FWindows[i].Win;
    ev.xclient.message_type := FNetMove;
    ev.xclient.format := 32;
    ev.xclient.data.l[0] := rootX;
    ev.xclient.data.l[1] := rootY;
    ev.xclient.data.l[2] := NetDirection(kind);
    ev.xclient.data.l[3] := 1;   { button 1 }
    ev.xclient.data.l[4] := 1;   { source: a normal application }
    XSendEvent(FDisplay, FRoot, TBool(0),
      SubstructureRedirectMask or SubstructureNotifyMask, @ev);
    XFlush(FDisplay);
    exit;
  end;
  { manual fallback: remember the window geometry and the pointer, then follow. }
  XGetGeometry(FDisplay, FWindows[i].Win, @gr, @gx, @gy, @gw, @gh, @gbw, @gdep);
  FTrackIdx := i;
  FTrackKind := kind;
  FMoving := kind = phDrag;
  FResizing := not FMoving;
  FTrackRX := rootX;
  FTrackRY := rootY;
  FTrackX := gx;
  FTrackY := gy;
  FTrackW := gw;
  FTrackH := gh;
end;

{ Follow the pointer during a manual move or resize. A resize calls
  XMoveResizeWindow; the server's ConfigureNotify then rebuilds the canvas and
  reports peWindowResized, so this emits no event itself. }
procedure TX11Host.TrackChrome(rootX, rootY: LongInt);
var
  nx, ny, nw, nh: LongInt;
begin
  if (FTrackIdx < 0) or (FTrackIdx > High(FWindows))
     or (not FWindows[FTrackIdx].InUse) then begin
    FMoving := False;
    FResizing := False;
    exit;
  end;
  if FMoving then begin
    XMoveWindow(FDisplay, FWindows[FTrackIdx].Win,
      FTrackX + (rootX - FTrackRX), FTrackY + (rootY - FTrackRY));
  end else begin
    PgX11Resize(FTrackKind, FTrackX, FTrackY, FTrackW, FTrackH,
      rootX - FTrackRX, rootY - FTrackRY, PgX11MinW, PgX11MinH, nx, ny, nw, nh);
    XMoveResizeWindow(FDisplay, FWindows[FTrackIdx].Win, nx, ny, nw, nh);
  end;
  XFlush(FDisplay);
end;

{ ---- clipboard (the CLIPBOARD selection) ---- }

{ Answer a SelectionRequest from another client (or our own ClipGet). For TARGETS
  advertise what we can supply; for a text target write FClipText to the
  requestor's property; otherwise refuse with a None property. }
procedure TX11Host.ServeSelection(const req: TXSelectionRequestEvent);
var
  resp: TXEvent;
  prop: TAtom;
  targets: array[0..2] of culong;
begin
  prop := req._property;
  if prop = 0 then prop := req.target;   { an obsolete client left it None }

  FillChar(resp, SizeOf(resp), 0);
  resp.xselection._type := SelectionNotify;
  resp.xselection.requestor := req.requestor;
  resp.xselection.selection := req.selection;
  resp.xselection.target := req.target;
  resp.xselection.time := req.time;
  resp.xselection._property := 0;   { None, until we fill the property below }

  if req.target = FTargets then begin
    targets[0] := FTargets;
    targets[1] := FUtf8;
    targets[2] := XA_STRING;
    XChangeProperty(FDisplay, req.requestor, prop, XA_ATOM, 32,
      PropModeReplace, PByte(@targets[0]), 3);
    resp.xselection._property := prop;
  end else if (req.target = FUtf8) or (req.target = XA_STRING) then begin
    XChangeProperty(FDisplay, req.requestor, prop, req.target, 8,
      PropModeReplace, PByte(PChar(FClipText)), Length(FClipText));
    resp.xselection._property := prop;
  end;

  XSendEvent(FDisplay, req.requestor, TBool(0), 0, @resp);
  XFlush(FDisplay);
end;

procedure TX11Host.ClipSet(const s: String);
begin
  FClipText := s;
  XSetSelectionOwner(FDisplay, FClipboard, FClipWin, CurrentTime);
  XFlush(FDisplay);
end;

{ Gather an INCR transfer. The owner writes each chunk to our property and the
  server sends a PropertyNotify (PropertyNewValue); we read and delete the
  property to ask for the next, until a zero-length chunk ends it. A bounded
  idle wait keeps a stalled owner from hanging us; progress resets the count. }
function TX11Host.ReadIncr: String;
var
  e: TXEvent;
  actualType: TAtom;
  fmt: cint;
  nitems, after: culong;
  prop: PByte;
  chunk: String;
  idle: LongInt;
begin
  ReadIncr := '';
  idle := 0;
  while idle < 500 do begin
    if XCheckTypedWindowEvent(FDisplay, FClipWin, PropertyNotify, @e)
       and (e.xproperty.state = PropertyNewValue)
       and (e.xproperty.atom = FClipProp) then begin
      prop := nil;
      if XGetWindowProperty(FDisplay, FClipWin, FClipProp, 0, $7FFFFFFF,
           TBool(1) { delete, to request the next chunk }, AnyPropertyType,
           @actualType, @fmt, @nitems, @after, @prop) = Success then begin
        if nitems = 0 then begin        { the terminating empty chunk }
          if prop <> nil then XFree(prop);
          XFlush(FDisplay);
          exit;
        end;
        if prop <> nil then begin
          SetString(chunk, PChar(prop), nitems);
          ReadIncr := ReadIncr + chunk;
          XFree(prop);
        end;
        XFlush(FDisplay);
        idle := 0;                      { made progress, so keep waiting }
      end;
    end else begin
      XSync(FDisplay, TBool(0));
      Sleep(2);
      Inc(idle);
    end;
  end;
end;

function TX11Host.ClipGet: String;
var
  owner: TWindow;
  e: TXEvent;
  actualType: TAtom;
  fmt: cint;
  nitems, after: culong;
  prop: PByte;
  tries: LongInt;
begin
  ClipGet := '';
  owner := XGetSelectionOwner(FDisplay, FClipboard);
  if owner = 0 then exit;                 { no clipboard owner }
  if owner = FClipWin then begin          { we own it: skip the round trip }
    ClipGet := FClipText;
    exit;
  end;
  XConvertSelection(FDisplay, FClipboard, FUtf8, FClipProp, FClipWin, CurrentTime);
  XFlush(FDisplay);
  { wait for the owner's SelectionNotify, answering any SelectionRequest aimed at
    our window meanwhile. A bounded wait keeps a silent owner from hanging us. }
  for tries := 1 to 250 do begin
    if XCheckTypedWindowEvent(FDisplay, FClipWin, SelectionNotify, @e) then begin
      if e.xselection._property = 0 then exit;   { the owner refused }
      prop := nil;
      if XGetWindowProperty(FDisplay, FClipWin, FClipProp, 0, $7FFFFFFF,
           TBool(1) { delete }, AnyPropertyType, @actualType, @fmt,
           @nitems, @after, @prop) = Success then begin
        if actualType = FIncr then begin
          { a large transfer: this property held only a size estimate, and the
            delete above told the owner to start sending chunks. Gather them. }
          if prop <> nil then XFree(prop);
          Result := ReadIncr;
        end else begin
          if (prop <> nil) and (nitems > 0) then
            SetString(Result, PChar(prop), nitems);
          if prop <> nil then XFree(prop);
        end;
      end;
      exit;
    end;
    if XCheckTypedWindowEvent(FDisplay, FClipWin, SelectionRequest, @e) then
      ServeSelection(e.xselectionrequest);
    XSync(FDisplay, TBool(0));
    Sleep(2);
  end;
end;

{ ---- windows ---- }

function TX11Host.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
var
  rec: TX11WindowRec;
  idx: LongInt;
begin
  OpenWindow := 0;
  if not FReady then exit;
  FillChar(rec, SizeOf(rec), 0);
  { the X window is sized in device pixels (logical times the scale); PGUI lays
    out and the app sizes in logical pixels. }
  rec.Win := XCreateSimpleWindow(FDisplay, FRoot, 0, 0, w * FScale, h * FScale, 0, 0, 0);
  if rec.Win = 0 then begin
    FLastError := 'could not create an X window';
    exit;
  end;
  XSelectInput(FDisplay, rec.Win, ExposureMask or KeyPressMask or KeyReleaseMask
    or ButtonPressMask or ButtonReleaseMask or PointerMotionMask
    or StructureNotifyMask or FocusChangeMask);
  { an input context for this window: it turns key presses into UTF-8 text and
    runs the compose and dead-key machinery. The pointer args are cast through
    Pointer so each fills one 64-bit varargs slot, as Xlib expects. }
  if FXim <> nil then
    rec.Xic := XCreateIC(FXim,
      [Pointer(PChar(XNInputStyle)),
       Pointer(PtrUInt(XIMPreeditNothing or XIMStatusNothing)),
       Pointer(PChar(XNClientWindow)),
       Pointer(PtrUInt(rec.Win)),
       nil]);
  { ask the window manager to send a WM_DELETE_WINDOW client message on the
    close box instead of killing the connection. }
  XSetWMProtocols(FDisplay, rec.Win, @FWmDelete, 1);
  { PGUI draws its own System 7 chrome, so strip the WM's title bar and border. }
  SetBorderless(rec.Win);
  SetWmName(rec.Win, title);
  XMapWindow(FDisplay, rec.Win);
  rec.Gc := XCreateGC(FDisplay, rec.Win, 0, nil);
  rec.Canvas := TMemCanvas.Create(FFace, w, h, FScale);
  FRoles.Apply(rec.Canvas);
  rec.Id := FNextId;
  Inc(FNextId);
  rec.W := w;
  rec.H := h;
  rec.InUse := True;
  idx := Add(rec);
  MakeImage(idx);
  XFlush(FDisplay);
  OpenWindow := rec.Id;
end;

procedure TX11Host.CloseWindow(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  DropImage(i);
  FWindows[i].Canvas.Free;
  if FWindows[i].Xic <> nil then begin
    XDestroyIC(FWindows[i].Xic);
    FWindows[i].Xic := nil;
  end;
  XFreeGC(FDisplay, FWindows[i].Gc);
  XDestroyWindow(FDisplay, FWindows[i].Win);
  XFlush(FDisplay);
  FWindows[i].InUse := False;
  FWindows[i].Canvas := nil;
end;

function TX11Host.CanvasOf(id: TPgWindowId): TCanvas;
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then CanvasOf := nil
  else CanvasOf := FWindows[i].Canvas;
end;

procedure TX11Host.SetTitle(id: TPgWindowId; const title: String);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i >= 0 then begin
    SetWmName(FWindows[i].Win, title);
    XFlush(FDisplay);
  end;
end;

procedure TX11Host.GetWindowSize(id: TPgWindowId; out w, h: LongInt);
var
  i: LongInt;
begin
  w := 0;
  h := 0;
  i := IndexById(id);
  if i >= 0 then begin
    w := FWindows[i].W;
    h := FWindows[i].H;
  end;
end;

procedure TX11Host.SetWindowSize(id: TPgWindowId; w, h: LongInt);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  if (w = FWindows[i].W) and (h = FWindows[i].H) then exit;
  if (w <= 0) or (h <= 0) then exit;
  XResizeWindow(FDisplay, FWindows[i].Win, w * FScale, h * FScale);
  Resized(i, w, h);
  XFlush(FDisplay);
end;

procedure TX11Host.SetWindowPosition(id: TPgWindowId; x, y: LongInt);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  XMoveWindow(FDisplay, FWindows[i].Win, x, y);
  XFlush(FDisplay);
end;

procedure TX11Host.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  FWindows[i].HitProc := proc;
  FWindows[i].HitUser := user;
end;

procedure TX11Host.Present(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  XPutImage(FDisplay, FWindows[i].Win, FWindows[i].Gc, FWindows[i].Img,
    0, 0, 0, 0, FWindows[i].Canvas.DeviceWidth, FWindows[i].Canvas.DeviceHeight);
  XFlush(FDisplay);
end;

function TX11Host.WindowCount: LongInt;
var
  i, n: LongInt;
begin
  n := 0;
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then Inc(n);
  WindowCount := n;
end;

{ Map an X11 keysym to the HID usage code the seam promises, or 0 for a key that
  is not one of the promised navigation keys (its text comes through peTextInput
  instead). XK_ISO_Left_Tab is the shifted Tab, so Shift+Tab traverses backward. }
function MapX11Key(ks: TKeySym): LongInt;
begin
  case ks of
    XK_Return, XK_KP_Enter:   MapX11Key := PgKeyReturn;
    XK_Escape:                MapX11Key := PgKeyEscape;
    XK_Tab, XK_ISO_Left_Tab:  MapX11Key := PgKeyTab;
    XK_BackSpace:             MapX11Key := PgKeyBackspace;
    XK_Delete:                MapX11Key := PgKeyDelete;
    XK_Home:                  MapX11Key := PgKeyHome;
    XK_End:                   MapX11Key := PgKeyEnd;
    XK_F10:                   MapX11Key := PgKeyF10;
    XK_Right:                 MapX11Key := PgKeyRight;
    XK_Left:                  MapX11Key := PgKeyLeft;
    XK_Down:                  MapX11Key := PgKeyDown;
    XK_Up:                    MapX11Key := PgKeyUp;
  else
    MapX11Key := 0;
  end;
end;

{ Map a letter or digit keysym to its HID usage id, for delivering a control
  shortcut (Ctrl+C and the like) as a key press. Upper and lower case map to the
  same letter. Returns 0 for anything else. The widget layer reads these as
  UIKeyA..UIKeyZ and UIKey0..UIKey9 (see pgui). }
function MapX11Letter(ks: TKeySym): LongInt;
begin
  case ks of
    XK_a..XK_z:   MapX11Letter := 4 + LongInt(ks - XK_a);  { HID 'a' = 4 }
    XKc_A..XKc_Z: MapX11Letter := 4 + LongInt(ks - XKc_A); { FPC names caps XKc_* }
    XK_1..XK_9: MapX11Letter := 30 + LongInt(ks - XK_1);   { HID '1' = 30 }
    XK_0:       MapX11Letter := 39;                        { HID '0' = 39 }
  else
    MapX11Letter := 0;
  end;
end;

{ Translate one X event to a PGUI event. Returns False for an X event that maps
  to nothing (an unmapped key release, a button past the wheel, a non-final
  Expose, a resize that does not change the size, an unknown window). A
  ConfigureNotify that does change the size rebuilds the canvas here, as a side
  effect, before reporting peWindowResized, so the shell repaints at the new
  size. }
function TX11Host.Translate(const xe: TXEvent; out ev: TPgEvent): Boolean;
var
  i, n: LongInt;
  ks: TKeySym;
  st: TXComposeStatus;
  status: TStatus;
  buf: array[0..63] of Char;
  s: String;
  hk: TPgHitKind;
begin
  Translate := False;
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';

  case xe._type of
    ButtonPress, ButtonRelease:
      begin
        i := IndexByWin(xe.xbutton.window);
        if i < 0 then exit;
        { a left press on the chrome begins a move or resize and is consumed;
          a left release ends a manual track. }
        if xe.xbutton.button = 1 then begin
          if xe._type = ButtonPress then begin
            hk := ChromeKind(i, xe.xbutton.x div FScale, xe.xbutton.y div FScale);
            if hk in [phDrag, phResizeL, phResizeR, phResizeT, phResizeB,
                      phResizeTL, phResizeTR, phResizeBL, phResizeBR] then begin
              BeginChrome(i, hk, xe.xbutton.x_root, xe.xbutton.y_root);
              exit;
            end;
          end else if FMoving or FResizing then begin
            FMoving := False;
            FResizing := False;
            FTrackIdx := -1;
            exit;
          end;
        end;
        ev.Window := FWindows[i].Id;
        { the X coordinates are device pixels; the app works in logical pixels. }
        ev.X := xe.xbutton.x div FScale;
        ev.Y := xe.xbutton.y div FScale;
        ev.Shift := (xe.xbutton.state and ShiftMask) <> 0;
        ev.Ctrl := (xe.xbutton.state and ControlMask) <> 0;
        case xe.xbutton.button of
          1: ev.Button := 0;   { left }
          2: ev.Button := 1;   { middle }
          3: ev.Button := 2;   { right }
          4, 5:
            begin
              { the vertical wheel arrives as button 4 (up) and 5 (down) press
                events; ignore their matching releases. }
              if xe._type <> ButtonPress then exit;
              ev.Kind := peMouseWheel;
              if xe.xbutton.button = 4 then ev.Wheel := 1 else ev.Wheel := -1;
              Translate := True;
              exit;
            end;
        else
          exit;   { horizontal wheel or an extra button: not in the seam }
        end;
        if xe._type = ButtonPress then ev.Kind := peMouseDown
        else ev.Kind := peMouseUp;
        Translate := True;
      end;

    MotionNotify:
      begin
        i := IndexByWin(xe.xmotion.window);
        if i < 0 then exit;
        { during a manual move or resize the motion drives the window, not the
          app. }
        if FMoving or FResizing then begin
          TrackChrome(xe.xmotion.x_root, xe.xmotion.y_root);
          exit;
        end;
        ev.Kind := peMouseMove;
        ev.Window := FWindows[i].Id;
        ev.X := xe.xmotion.x div FScale;
        ev.Y := xe.xmotion.y div FScale;
        ev.Shift := (xe.xmotion.state and ShiftMask) <> 0;
        ev.Ctrl := (xe.xmotion.state and ControlMask) <> 0;
        Translate := True;
      end;

    KeyPress, KeyRelease:
      begin
        i := IndexByWin(xe.xkey.window);
        if i < 0 then exit;
        ks := 0;
        { a press through the input context yields UTF-8 text (and the composed
          result of a dead-key sequence); without an IC, or for a release, fall
          back to the plain lookup, which still gives the keysym. }
        if (xe._type = KeyPress) and (FWindows[i].Xic <> nil) then
          n := Xutf8LookupString(FWindows[i].Xic, @xe.xkey, @buf[0],
                                 SizeOf(buf), @ks, @status)
        else
          n := XLookupString(@xe.xkey, @buf[0], SizeOf(buf), @ks, @st);
        ev.Window := FWindows[i].Id;
        ev.Shift := (xe.xkey.state and ShiftMask) <> 0;
        ev.Ctrl := (xe.xkey.state and ControlMask) <> 0;
        i := MapX11Key(ks);
        if i <> 0 then begin
          if xe._type = KeyPress then ev.Kind := peKeyDown
          else ev.Kind := peKeyUp;
          ev.Key := i;
          Translate := True;
          exit;
        end;
        { not a promised key: a release reports nothing (as on the Cocoa host).
          A press with Ctrl held is a control shortcut, delivered as a key press
          so the widget layer can act on it (copy, paste, undo), not as text. A
          plain printable press is text. }
        if xe._type <> KeyPress then exit;
        if ev.Ctrl then begin
          i := MapX11Letter(ks);
          if i <> 0 then begin
            ev.Kind := peKeyDown;
            ev.Key := i;
            Translate := True;
          end;
          exit;
        end;
        if (n > 0) and (Ord(buf[0]) >= 32) and (Ord(buf[0]) <> 127) then begin
          SetString(s, @buf[0], n);
          ev.Kind := peTextInput;
          ev.Text := s;
          Translate := True;
        end;
      end;

    ConfigureNotify:
      begin
        i := IndexByWin(xe.xconfigure.window);
        if i < 0 then exit;
        { the configure size is device pixels; the canvas and the reported size
          are logical. }
        if (xe.xconfigure.width = FWindows[i].W * FScale)
           and (xe.xconfigure.height = FWindows[i].H * FScale) then exit;
        if (xe.xconfigure.width <= 0) or (xe.xconfigure.height <= 0) then exit;
        Resized(i, xe.xconfigure.width div FScale, xe.xconfigure.height div FScale);
        ev.Kind := peWindowResized;
        ev.Window := FWindows[i].Id;
        ev.W := FWindows[i].W;
        ev.H := FWindows[i].H;
        Translate := True;
      end;

    ClientMessage:
      begin
        i := IndexByWin(xe.xclient.window);
        if i < 0 then exit;
        if (xe.xclient.message_type = FWmProtocols)
           and (TAtom(xe.xclient.data.l[0]) = FWmDelete) then begin
          ev.Kind := peWindowClose;
          ev.Window := FWindows[i].Id;
          Translate := True;
        end;
      end;

    FocusIn, FocusOut:
      begin
        i := IndexByWin(xe.xfocus.window);
        if i < 0 then exit;
        { keep the input method pointed at the focused window's context. }
        if FWindows[i].Xic <> nil then begin
          if xe._type = FocusIn then XSetICFocus(FWindows[i].Xic)
          else XUnsetICFocus(FWindows[i].Xic);
        end;
        if xe._type = FocusIn then ev.Kind := peWindowFocus
        else ev.Kind := peWindowBlur;
        ev.Window := FWindows[i].Id;
        Translate := True;
      end;

    SelectionRequest:
      { another client is pasting from our clipboard; answer it. }
      ServeSelection(xe.xselectionrequest);

    SelectionClear:
      { we lost the CLIPBOARD selection to another client. }
      FClipText := '';

    Expose:
      begin
        { coalesce a burst: act only on the last rectangle of the series. }
        if xe.xexpose.count <> 0 then exit;
        i := IndexByWin(xe.xexpose.window);
        if i < 0 then exit;
        ev.Kind := peWindowExpose;
        ev.Window := FWindows[i].Id;
        Translate := True;
      end;
  end;
end;

function TX11Host.PollEvent(out ev: TPgEvent): Boolean;
var
  xe: TXEvent;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  { pull X events until one translates to a PGUI event, or the queue empties.
    Some X events (an unmapped key release, a no-op resize) map to nothing. }
  while XPending(FDisplay) > 0 do begin
    XNextEvent(FDisplay, @xe);
    { let the input method swallow events it needs (a dead key mid-compose, a
      preedit keystroke); such an event is not ours to translate. }
    if XFilterEvent(@xe, 0) then continue;
    if Translate(xe, ev) then begin
      PollEvent := True;
      exit;
    end;
  end;
  PollEvent := False;
end;

function TX11Host.SaveShot(id: TPgWindowId; const path: String): Boolean;
var
  i, x, y, dw, dh: LongInt;
  src: PLongWord;
  img: TFPMemoryImage;
  wr: TFPWriterPNG;
  c: TFPColor;
  px: LongWord;
begin
  SaveShot := False;
  i := IndexById(id);
  if i < 0 then exit;
  src := PLongWord(FWindows[i].Canvas.Pixels);
  if src = nil then exit;
  { capture the real device pixels, so a HiDPI shot is full resolution }
  dw := FWindows[i].Canvas.DeviceWidth;
  dh := FWindows[i].Canvas.DeviceHeight;
  img := TFPMemoryImage.Create(dw, dh);
  try
    c.alpha := alphaOpaque;
    for y := 0 to dh - 1 do
      for x := 0 to dw - 1 do begin
        px := src[y * dw + x];
        { expand each 8-bit channel to the 16-bit TFPColor channel }
        c.red := ((px shr 16) and $FF) * $101;
        c.green := ((px shr 8) and $FF) * $101;
        c.blue := (px and $FF) * $101;
        img.Colors[x, y] := c;
      end;
    wr := TFPWriterPNG.Create;
    try
      wr.WordSized := False;   { 8-bit channels, a smaller standard PNG }
      img.SaveToFile(path, wr);
      SaveShot := True;
    finally
      wr.Free;
    end;
  finally
    img.Free;
  end;
end;

function TX11Host.NativeDisplay: PDisplay;
begin
  NativeDisplay := FDisplay;
end;

function TX11Host.NativeWindow(id: TPgWindowId): TWindow;
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then NativeWindow := 0
  else NativeWindow := FWindows[i].Win;
end;

{$ELSE}

{ ---- off-Linux stub: Ready stays False, every call is a no-op ---- }

constructor TX11Host.Create(const fontPath: String; fontSize: LongInt);
begin
  inherited Create;
  FReady := False;
  FLastError := 'the X11 backend is Linux only';
end;

constructor TX11Host.Create(fontSize: LongInt);
begin
  inherited Create;
  FReady := False;
  FLastError := 'the X11 backend is Linux only';
end;

destructor TX11Host.Destroy;
begin
  inherited Destroy;
end;

procedure TX11Host.SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt);
begin
end;

function TX11Host.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
begin
  OpenWindow := 0;
end;

procedure TX11Host.CloseWindow(id: TPgWindowId);
begin
end;

function TX11Host.CanvasOf(id: TPgWindowId): TCanvas;
begin
  CanvasOf := nil;
end;

procedure TX11Host.SetTitle(id: TPgWindowId; const title: String);
begin
end;

procedure TX11Host.GetWindowSize(id: TPgWindowId; out w, h: LongInt);
begin
  w := 0;
  h := 0;
end;

procedure TX11Host.SetWindowSize(id: TPgWindowId; w, h: LongInt);
begin
end;

procedure TX11Host.SetWindowPosition(id: TPgWindowId; x, y: LongInt);
begin
end;

procedure TX11Host.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
begin
end;

procedure TX11Host.Present(id: TPgWindowId);
begin
end;

function TX11Host.PollEvent(out ev: TPgEvent): Boolean;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  PollEvent := False;
end;

function TX11Host.WindowCount: LongInt;
begin
  WindowCount := 0;
end;

function TX11Host.SaveShot(id: TPgWindowId; const path: String): Boolean;
begin
  SaveShot := False;
end;

{$ENDIF}

end.
