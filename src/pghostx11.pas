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
  {$IFDEF LINUX}, x, xlib, xutil, keysym, pgfont, pgcanvasmem{$ENDIF};

{$IFDEF LINUX}
type
  TX11WindowRec = record
    Id:      TPgWindowId;
    Win:     TWindow;      { the X window id }
    Gc:      TGC;
    Img:     PXImage;      { wraps the canvas buffer; data not owned }
    Canvas:  TMemCanvas;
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
    {$IFDEF LINUX}
    FDisplay: PDisplay;
    FScreen:  LongInt;
    FRoot:    TWindow;
    FVisual:  PVisual;
    FDepth:   LongInt;
    FFace:    TFontFace;
    FWindows: array of TX11WindowRec;
    FNextId:  TPgWindowId;
    FWmProtocols: TAtom;   { the WM_PROTOCOLS message type }
    FWmDelete:    TAtom;   { the WM_DELETE_WINDOW protocol atom }
    function IndexById(id: TPgWindowId): LongInt;
    function IndexByWin(win: TWindow): LongInt;
    function Add(const rec: TX11WindowRec): LongInt;
    procedure MakeImage(i: LongInt);
    procedure DropImage(i: LongInt);
    procedure Resized(i, w, h: LongInt);
    function Translate(const xe: TXEvent; out ev: TPgEvent): Boolean;
    {$ENDIF}
  public
    constructor Create(const fontPath: String; fontSize: LongInt); overload;
    constructor Create(fontSize: LongInt); overload;
    destructor Destroy; override;
    property Ready: Boolean read FReady;
    property LastError: String read FLastError;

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

implementation

{$IFDEF LINUX}

uses
  ctypes, pgfontfind, FPImage, FPWritePNG;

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
  FWmProtocols := XInternAtom(FDisplay, 'WM_PROTOCOLS', TBool(0));
  FWmDelete := XInternAtom(FDisplay, 'WM_DELETE_WINDOW', TBool(0));
  FFace := TFontFace.CreateFromFile(fontPath, fontSize);
  FReady := (FFace <> nil) and FFace.IsValid;
  if not FReady then FLastError := 'could not open font: ' + fontPath;
end;

constructor TX11Host.Create(fontSize: LongInt);
var
  path: String;
begin
  path := PgFindFont('');
  if path = '' then begin
    inherited Create;
    FReady := False;
    FLastError := 'no usable font found';
    exit;
  end;
  Create(path, fontSize);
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
        XFreeGC(FDisplay, FWindows[i].Gc);
        XDestroyWindow(FDisplay, FWindows[i].Win);
        FWindows[i].InUse := False;
      end;
    FFace.Free;
    XCloseDisplay(FDisplay);
    FDisplay := nil;
  end;
  inherited Destroy;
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
  FWindows[i].Img := XCreateImage(FDisplay, FVisual, FDepth, ZPixmap, 0,
    PChar(FWindows[i].Canvas.Pixels), FWindows[i].W, FWindows[i].H, 32, 0);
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
  FWindows[i].Canvas := TMemCanvas.Create(FFace, w, h);
  FWindows[i].W := w;
  FWindows[i].H := h;
  MakeImage(i);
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
  rec.Win := XCreateSimpleWindow(FDisplay, FRoot, 0, 0, w, h, 0, 0, 0);
  if rec.Win = 0 then begin
    FLastError := 'could not create an X window';
    exit;
  end;
  XSelectInput(FDisplay, rec.Win, ExposureMask or KeyPressMask or KeyReleaseMask
    or ButtonPressMask or ButtonReleaseMask or PointerMotionMask
    or StructureNotifyMask or FocusChangeMask);
  { ask the window manager to send a WM_DELETE_WINDOW client message on the
    close box instead of killing the connection. }
  XSetWMProtocols(FDisplay, rec.Win, @FWmDelete, 1);
  XStoreName(FDisplay, rec.Win, PChar(title));
  XMapWindow(FDisplay, rec.Win);
  rec.Gc := XCreateGC(FDisplay, rec.Win, 0, nil);
  rec.Canvas := TMemCanvas.Create(FFace, w, h);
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
    XStoreName(FDisplay, FWindows[i].Win, PChar(title));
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
  XResizeWindow(FDisplay, FWindows[i].Win, w, h);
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
    0, 0, 0, 0, FWindows[i].W, FWindows[i].H);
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
    XK_F10:                   MapX11Key := PgKeyF10;
    XK_Right:                 MapX11Key := PgKeyRight;
    XK_Left:                  MapX11Key := PgKeyLeft;
    XK_Down:                  MapX11Key := PgKeyDown;
    XK_Up:                    MapX11Key := PgKeyUp;
  else
    MapX11Key := 0;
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
  buf: array[0..31] of Char;
  s: String;
begin
  Translate := False;
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';

  case xe._type of
    ButtonPress, ButtonRelease:
      begin
        i := IndexByWin(xe.xbutton.window);
        if i < 0 then exit;
        ev.Window := FWindows[i].Id;
        ev.X := xe.xbutton.x;
        ev.Y := xe.xbutton.y;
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
        ev.Kind := peMouseMove;
        ev.Window := FWindows[i].Id;
        ev.X := xe.xmotion.x;
        ev.Y := xe.xmotion.y;
        ev.Shift := (xe.xmotion.state and ShiftMask) <> 0;
        ev.Ctrl := (xe.xmotion.state and ControlMask) <> 0;
        Translate := True;
      end;

    KeyPress, KeyRelease:
      begin
        i := IndexByWin(xe.xkey.window);
        if i < 0 then exit;
        ks := 0;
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
        { not a promised key: a press of a printable character is text, unless a
          control shortcut is held (left to the menu bar and later work); a
          release of such a key reports nothing, as on the Cocoa host. }
        if xe._type <> KeyPress then exit;
        if ev.Ctrl then exit;
        if (n > 0) and (Ord(buf[0]) >= 32) then begin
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
        if (xe.xconfigure.width = FWindows[i].W)
           and (xe.xconfigure.height = FWindows[i].H) then exit;
        if (xe.xconfigure.width <= 0) or (xe.xconfigure.height <= 0) then exit;
        Resized(i, xe.xconfigure.width, xe.xconfigure.height);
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
        if xe._type = FocusIn then ev.Kind := peWindowFocus
        else ev.Kind := peWindowBlur;
        ev.Window := FWindows[i].Id;
        Translate := True;
      end;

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
    if Translate(xe, ev) then begin
      PollEvent := True;
      exit;
    end;
  end;
  PollEvent := False;
end;

function TX11Host.SaveShot(id: TPgWindowId; const path: String): Boolean;
var
  i, x, y: LongInt;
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
  img := TFPMemoryImage.Create(FWindows[i].W, FWindows[i].H);
  try
    c.alpha := alphaOpaque;
    for y := 0 to FWindows[i].H - 1 do
      for x := 0 to FWindows[i].W - 1 do begin
        px := src[y * FWindows[i].W + x];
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
