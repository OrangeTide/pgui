{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pghostcocoa;

{** A macOS-native window host: TWindowHost over Cocoa, no SDL.

  TCocoaHost opens a borderless NSWindow per PGUI window and draws the whole UI
  in software, the same pixels every other backend uses. Each window owns a
  pgcanvasmem.TMemCanvas; the host builds an NSImage from that RGBA buffer and
  shows it in an NSImageView content view. There is no native text or vector
  drawing: this is option (a) of the drawing model (see DESIGN.md), native window
  and input over the software canvas.

  This is milestone M25.1 of ROADMAP Arc 25: pixels on screen. It opens a window,
  hands back a canvas, presents the buffer, and saves a shot. Input, borderless
  chrome, the system menu bar, and the clipboard are the later milestones.

  The window id a caller holds is a small counter the host assigns, not an OS
  handle. macOS only: off Darwin the unit compiles to a stub whose Ready is False
  and whose calls do nothing, so a program can name it unconditionally and skip at
  run time. }

{$mode objfpc}{$H+}
{$IFDEF DARWIN}{$modeswitch objectivec1}{$ENDIF}

interface

uses
  pgcanvas, pghost
  {$IFDEF DARWIN}, CocoaAll, MacOSAll, pgfont, pgcanvasmem{$ENDIF};

{$IFDEF DARWIN}
type
  { The content view: an NSImageView that both shows the frame (Present sets its
    image) and captures input. Each carries the id of the PGUI window it backs, so
    an event it enqueues names the right window. }
  TPgContentView = objcclass(NSImageView)
  public
    winId: NSInteger;
    function acceptsFirstResponder: ObjCBOOL; override;
    procedure mouseDown(e: NSEvent); override;
    procedure mouseUp(e: NSEvent); override;
    procedure mouseDragged(e: NSEvent); override;
    procedure mouseMoved(e: NSEvent); override;
    procedure rightMouseDown(e: NSEvent); override;
    procedure rightMouseUp(e: NSEvent); override;
    procedure rightMouseDragged(e: NSEvent); override;
    procedure otherMouseDown(e: NSEvent); override;
    procedure otherMouseUp(e: NSEvent); override;
    procedure otherMouseDragged(e: NSEvent); override;
    procedure scrollWheel(e: NSEvent); override;
    procedure keyDown(e: NSEvent); override;
    procedure keyUp(e: NSEvent); override;
  end;

  { The window delegate: reports close, resize, and focus changes. It is cast to
    NSWindowDelegateProtocol at setDelegate; the methods match the protocol's
    optional selectors, which is what AppKit dispatches on. }
  TPgWinDelegate = objcclass(NSObject)
  public
    winId: NSInteger;
    function windowShouldClose(sender: id): ObjCBOOL; message 'windowShouldClose:';
    procedure windowDidResize(n: NSNotification); message 'windowDidResize:';
    procedure windowDidBecomeKey(n: NSNotification); message 'windowDidBecomeKey:';
    procedure windowDidResignKey(n: NSNotification); message 'windowDidResignKey:';
  end;

  TCocoaWindowRec = record
    Id:       TPgWindowId;
    Win:      NSWindow;
    { View is really a TPgContentView and Delegate a TPgWinDelegate. They are held
      as their framework base types because FPC 3.2.2 hits an internal error
      (2009092303) when a record field is an objcclass declared in this same unit
      and the record is assigned into a dynamic array. The base types sidestep it;
      the code casts back where it needs the subclass. }
    View:     NSImageView;
    Delegate: NSObject;
    Canvas:   TMemCanvas;
    W, H:     LongInt;
    HitProc:  TPgHitTest;
    HitUser:  Pointer;
    InUse:    Boolean;
  end;
{$ENDIF}

type
  TCocoaHost = class(TWindowHost)
  private
    FReady: Boolean;
    FLastError: String;
    {$IFDEF DARWIN}
    FApp:   NSApplication;
    FFace:  TFontFace;
    FWindows: array of TCocoaWindowRec;
    FNextId: TPgWindowId;
    function IndexById(id: TPgWindowId): LongInt;
    function Add(const rec: TCocoaWindowRec): LongInt;
    function MakeImage(i: LongInt): NSImage;
    procedure Pump;
    procedure OnResized(aWinId: NSInteger; w, h: LongInt);
    {$ENDIF}
  public
    {** start the shared NSApplication as a background (accessory) app, so no Dock
      icon appears, and open the shared font face. Check Ready before opening
      windows. }
    constructor Create(const fontPath: String; fontSize: LongInt); overload;
    {** as above, but find a default font through PgFindFont. }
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
      no visible window. Returns False on an unknown id or a write failure. }
    function SaveShot(id: TPgWindowId; const path: String): Boolean;
  end;

implementation

{$IFDEF DARWIN}

uses
  pgfontfind;

{ A Pascal string to an autoreleased NSString (UTF-8). }
function NsStr(const s: String): NSString;
begin
  NsStr := NSString.stringWithUTF8String(PAnsiChar(s));
end;

{ ---- the event FIFO ----

  One host at a time, on the main thread, so a plain unit-global queue serves. The
  content view and the window delegate append through EnqEvent; PollEvent drains
  from the front. gHost lets the delegate reach the host to update a window's size
  and canvas on a resize. }

var
  gHost:   TCocoaHost = nil;
  gEvents: array of TPgEvent;

procedure EnqEvent(const ev: TPgEvent);
begin
  SetLength(gEvents, Length(gEvents) + 1);
  gEvents[High(gEvents)] := ev;
end;

{ Map a macOS virtual key code to the HID usage id the seam promises. These are
  the stable kVK_ codes; 0 means "not one of the promised keys". }
function MapMacKey(vk: NSInteger): LongInt;
begin
  case vk of
    36, 76: MapMacKey := PgKeyReturn;   { Return, keypad Enter }
    53:     MapMacKey := PgKeyEscape;
    48:     MapMacKey := PgKeyTab;
    109:    MapMacKey := PgKeyF10;
    124:    MapMacKey := PgKeyRight;
    123:    MapMacKey := PgKeyLeft;
    125:    MapMacKey := PgKeyDown;
    126:    MapMacKey := PgKeyUp;
  else
    MapMacKey := 0;
  end;
end;

{ Enqueue a mouse event, converting the window-base point to window pixels with a
  top-left origin, which is what the seam and the widget layout use. }
procedure EnqMouse(aWinId: NSInteger; kind: TPgEventKind; e: NSEvent;
  view: NSView; button: LongInt);
var
  ev: TPgEvent;
  lp: NSPoint;
  h: Double;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Kind := kind;
  ev.Window := TPgWindowId(aWinId);
  lp := view.convertPoint_fromView(e.locationInWindow, nil);
  h := view.bounds.size.height;
  ev.X := Round(lp.x);
  ev.Y := Round(h - lp.y);
  ev.Button := button;
  EnqEvent(ev);
end;

{ ---- the content view ---- }

function TPgContentView.acceptsFirstResponder: ObjCBOOL;
begin
  Result := ObjCBOOL(1);
end;

procedure TPgContentView.mouseDown(e: NSEvent);
begin
  EnqMouse(winId, peMouseDown, e, self, 0);
end;

procedure TPgContentView.mouseUp(e: NSEvent);
begin
  EnqMouse(winId, peMouseUp, e, self, 0);
end;

procedure TPgContentView.mouseDragged(e: NSEvent);
begin
  EnqMouse(winId, peMouseMove, e, self, 0);
end;

procedure TPgContentView.mouseMoved(e: NSEvent);
begin
  EnqMouse(winId, peMouseMove, e, self, 0);
end;

procedure TPgContentView.rightMouseDown(e: NSEvent);
begin
  EnqMouse(winId, peMouseDown, e, self, 2);
end;

procedure TPgContentView.rightMouseUp(e: NSEvent);
begin
  EnqMouse(winId, peMouseUp, e, self, 2);
end;

procedure TPgContentView.rightMouseDragged(e: NSEvent);
begin
  EnqMouse(winId, peMouseMove, e, self, 2);
end;

procedure TPgContentView.otherMouseDown(e: NSEvent);
begin
  EnqMouse(winId, peMouseDown, e, self, 1);
end;

procedure TPgContentView.otherMouseUp(e: NSEvent);
begin
  EnqMouse(winId, peMouseUp, e, self, 1);
end;

procedure TPgContentView.otherMouseDragged(e: NSEvent);
begin
  EnqMouse(winId, peMouseMove, e, self, 1);
end;

procedure TPgContentView.scrollWheel(e: NSEvent);
var
  ev: TPgEvent;
  lp: NSPoint;
  h: Double;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Kind := peMouseWheel;
  ev.Window := TPgWindowId(winId);
  lp := self.convertPoint_fromView(e.locationInWindow, nil);
  h := self.bounds.size.height;
  ev.X := Round(lp.x);
  ev.Y := Round(h - lp.y);
  ev.Wheel := Round(e.deltaY);   { positive is up, as the seam expects }
  EnqEvent(ev);
end;

procedure TPgContentView.keyDown(e: NSEvent);
var
  ev: TPgEvent;
  mapped: LongInt;
  flags: NSUInteger;
  s: String;
begin
  mapped := MapMacKey(e.keyCode);
  flags := e.modifierFlags;
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Window := TPgWindowId(winId);
  ev.Shift := (flags and NSShiftKeyMask) <> 0;
  ev.Ctrl := (flags and (NSControlKeyMask or NSCommandKeyMask)) <> 0;
  if mapped <> 0 then begin
    { a promised navigation key: report it as a scancode. }
    ev.Kind := peKeyDown;
    ev.Key := mapped;
    EnqEvent(ev);
    exit;
  end;
  { any other key is text, unless a command/control shortcut is held (which the
    menu bar and later milestones handle, not the text path). }
  if (flags and (NSControlKeyMask or NSCommandKeyMask)) <> 0 then exit;
  if e.characters <> nil then begin
    s := String(e.characters.UTF8String);
    if (Length(s) > 0) and (Ord(s[1]) >= 32) then begin
      ev.Kind := peTextInput;
      ev.Text := s;
      EnqEvent(ev);
    end;
  end;
end;

procedure TPgContentView.keyUp(e: NSEvent);
var
  ev: TPgEvent;
  mapped: LongInt;
  flags: NSUInteger;
begin
  mapped := MapMacKey(e.keyCode);
  if mapped = 0 then exit;
  flags := e.modifierFlags;
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Kind := peKeyUp;
  ev.Window := TPgWindowId(winId);
  ev.Key := mapped;
  ev.Shift := (flags and NSShiftKeyMask) <> 0;
  ev.Ctrl := (flags and (NSControlKeyMask or NSCommandKeyMask)) <> 0;
  EnqEvent(ev);
end;

{ ---- the window delegate ---- }

function TPgWinDelegate.windowShouldClose(sender: id): ObjCBOOL;
var
  ev: TPgEvent;
begin
  { report the request and let the app close the window through CloseWindow, so
    the host's bookkeeping stays in step; do not let AppKit close it here. }
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Kind := peWindowClose;
  ev.Window := TPgWindowId(winId);
  EnqEvent(ev);
  Result := ObjCBOOL(0);
end;

procedure TPgWinDelegate.windowDidResize(n: NSNotification);
var
  w: NSWindow;
  sz: NSSize;
begin
  if gHost = nil then exit;
  w := NSWindow(n.object_);
  sz := w.contentView.frame.size;
  gHost.OnResized(winId, Round(sz.width), Round(sz.height));
end;

procedure TPgWinDelegate.windowDidBecomeKey(n: NSNotification);
var
  ev: TPgEvent;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Kind := peWindowFocus;
  ev.Window := TPgWindowId(winId);
  EnqEvent(ev);
end;

procedure TPgWinDelegate.windowDidResignKey(n: NSNotification);
var
  ev: TPgEvent;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Kind := peWindowBlur;
  ev.Window := TPgWindowId(winId);
  EnqEvent(ev);
end;

{ ---- lifetime ---- }

constructor TCocoaHost.Create(const fontPath: String; fontSize: LongInt);
begin
  inherited Create;
  FNextId := 1;
  FApp := NSApplication.sharedApplication;
  { a background app: it can open windows and take events but adds no Dock icon
    and does not steal focus, which suits a headless shot run. }
  FApp.setActivationPolicy(NSApplicationActivationPolicyAccessory);
  FApp.finishLaunching;
  FFace := TFontFace.CreateFromFile(fontPath, fontSize);
  FReady := (FFace <> nil) and FFace.IsValid;
  if not FReady then FLastError := 'could not open font: ' + fontPath;
  gHost := Self;
end;

constructor TCocoaHost.Create(fontSize: LongInt);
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

destructor TCocoaHost.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then begin
      FWindows[i].Canvas.Free;
      FWindows[i].Win.setDelegate(nil);
      if FWindows[i].Delegate <> nil then FWindows[i].Delegate.release;
      FWindows[i].Win.close;
      FWindows[i].InUse := False;
    end;
  FFace.Free;
  if gHost = Self then gHost := nil;
  inherited Destroy;
end;

{ ---- the window list ---- }

function TCocoaHost.IndexById(id: TPgWindowId): LongInt;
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

function TCocoaHost.Add(const rec: TCocoaWindowRec): LongInt;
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

{ Drain and dispatch the pending native events, without blocking. M25.2 builds
  input translation on this; for now it only lets a window map and redraw. }
procedure TCocoaHost.Pump;
var
  e: NSEvent;
begin
  repeat
    e := FApp.nextEventMatchingMask_untilDate_inMode_dequeue(
      High(NSUInteger), nil, NSDefaultRunLoopMode, True);
    if e <> nil then FApp.sendEvent(e);
  until e = nil;
end;

{ ---- windows ---- }

function TCocoaHost.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
var
  rec: TCocoaWindowRec;
  r: NSRect;
  idx: LongInt;
  v: TPgContentView;
  d: TPgWinDelegate;
begin
  OpenWindow := 0;
  if not FReady then exit;
  FillChar(rec, SizeOf(rec), 0);
  r := NSMakeRect(0, 0, w, h);
  { borderless: PGUI draws its own chrome (client-side), as on every backend. }
  rec.Win := NSWindow.alloc.initWithContentRect_styleMask_backing_defer(
    r, NSBorderlessWindowMask, NSBackingStoreBuffered, False);
  if rec.Win = nil then begin
    FLastError := 'could not create an NSWindow';
    exit;
  end;
  rec.Win.setReleasedWhenClosed(False);
  rec.Win.setTitle(NsStr(title));
  rec.Win.setAcceptsMouseMovedEvents(True);

  rec.Id := FNextId;
  Inc(FNextId);

  v := TPgContentView.alloc.initWithFrame(r);
  v.winId := NSInteger(rec.Id);
  v.setImageScaling(NSImageScaleAxesIndependently);
  rec.Win.setContentView(v);
  rec.View := v;

  d := TPgWinDelegate.alloc.init;
  d.winId := NSInteger(rec.Id);
  rec.Win.setDelegate(NSWindowDelegateProtocol(d));
  rec.Delegate := d;

  rec.Canvas := TMemCanvas.Create(FFace, w, h);
  rec.W := w;
  rec.H := h;
  rec.InUse := True;
  idx := Add(rec);

  FWindows[idx].Win.makeKeyAndOrderFront(nil);
  FWindows[idx].Win.makeFirstResponder(FWindows[idx].View);
  OpenWindow := rec.Id;
end;

procedure TCocoaHost.CloseWindow(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  FWindows[i].Canvas.Free;
  FWindows[i].Win.setDelegate(nil);
  if FWindows[i].Delegate <> nil then FWindows[i].Delegate.release;
  FWindows[i].Win.close;
  FWindows[i].InUse := False;
  FWindows[i].Win := nil;
  FWindows[i].View := nil;
  FWindows[i].Delegate := nil;
  FWindows[i].Canvas := nil;
end;

function TCocoaHost.CanvasOf(id: TPgWindowId): TCanvas;
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then CanvasOf := nil
  else CanvasOf := FWindows[i].Canvas;
end;

procedure TCocoaHost.SetTitle(id: TPgWindowId; const title: String);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i >= 0 then FWindows[i].Win.setTitle(NsStr(title));
end;

procedure TCocoaHost.GetWindowSize(id: TPgWindowId; out w, h: LongInt);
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

procedure TCocoaHost.SetWindowSize(id: TPgWindowId; w, h: LongInt);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  FWindows[i].Win.setContentSize(NSMakeSize(w, h));
  { the window delegate's windowDidResize may also fire for this; OnResized is a
    no-op when the size has not actually changed, so there is no double work. }
  OnResized(NSInteger(id), w, h);
end;

{ Apply a new content size: resize the view, rebuild the fixed-size software
  buffer, and report a resize event. Shared by SetWindowSize and the delegate. }
procedure TCocoaHost.OnResized(aWinId: NSInteger; w, h: LongInt);
var
  i: LongInt;
  ev: TPgEvent;
begin
  i := IndexById(TPgWindowId(aWinId));
  if i < 0 then exit;
  if (w = FWindows[i].W) and (h = FWindows[i].H) then exit;
  if (w <= 0) or (h <= 0) then exit;
  FWindows[i].View.setFrame(NSMakeRect(0, 0, w, h));
  FWindows[i].Canvas.Free;
  FWindows[i].Canvas := TMemCanvas.Create(FFace, w, h);
  FWindows[i].W := w;
  FWindows[i].H := h;
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Kind := peWindowResized;
  ev.Window := TPgWindowId(aWinId);
  ev.W := w;
  ev.H := h;
  EnqEvent(ev);
end;

procedure TCocoaHost.SetWindowPosition(id: TPgWindowId; x, y: LongInt);
var
  i: LongInt;
  scrH: Double;
  p: NSPoint;
begin
  i := IndexById(id);
  if i < 0 then exit;
  { PGUI positions by the top-left in screen pixels from the top; Cocoa's screen
    origin is bottom-left, so flip y against the main screen height. }
  scrH := NSScreen.mainScreen.frame.size.height;
  p.x := x;
  p.y := scrH - y;
  FWindows[i].Win.setFrameTopLeftPoint(p);
end;

procedure TCocoaHost.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  FWindows[i].HitProc := proc;
  FWindows[i].HitUser := user;
end;

{ Build an NSImage from the window's current software buffer, through a CGImage.
  The buffer packs each pixel $AARRGGBB, which read as a 32-bit little-endian word
  is ARGB with alpha first; the frame is opaque, so skip the alpha channel. The
  CGImage reads the buffer directly, and initWithCGImage copies the pixels into
  the bitmap rep, so nothing here outlives the call but the returned NSImage. The
  planes initializer that would take the bytes straight is not in this FPC Cocoa
  binding, hence the CoreGraphics path. }
function TCocoaHost.MakeImage(i: LongInt): NSImage;
var
  cs:   CGColorSpaceRef;
  prov: CGDataProviderRef;
  cg:   CGImageRef;
  rep:  NSBitmapImageRep;
  img:  NSImage;
  w, h: LongInt;
begin
  MakeImage := nil;
  w := FWindows[i].W;
  h := FWindows[i].H;
  if (w <= 0) or (h <= 0) then exit;
  cs := CGColorSpaceCreateDeviceRGB;
  prov := CGDataProviderCreateWithData(nil, FWindows[i].Canvas.Pixels,
    w * h * 4, nil);
  cg := CGImageCreate(w, h, 8, 32, w * 4, cs,
    kCGImageAlphaNoneSkipFirst or kCGBitmapByteOrder32Little,
    prov, nil, 0, kCGRenderingIntentDefault);
  CGColorSpaceRelease(cs);
  CGDataProviderRelease(prov);
  if cg = nil then exit;
  rep := NSBitmapImageRep(NSBitmapImageRep.alloc).initWithCGImage(cg);
  CGImageRelease(cg);
  if rep = nil then exit;
  img := NSImage(NSImage.alloc).initWithSize(NSMakeSize(w, h));
  img.addRepresentation(rep);
  rep.release;
  MakeImage := img;
end;

procedure TCocoaHost.Present(id: TPgWindowId);
var
  i: LongInt;
  img: NSImage;
begin
  i := IndexById(id);
  if i < 0 then exit;
  img := MakeImage(i);
  if img <> nil then begin
    FWindows[i].View.setImage(img);
    img.release;
  end;
  Pump;
end;

function TCocoaHost.WindowCount: LongInt;
var
  i, n: LongInt;
begin
  n := 0;
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then Inc(n);
  WindowCount := n;
end;

function TCocoaHost.PollEvent(out ev: TPgEvent): Boolean;
var
  i: LongInt;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  { dispatch the pending native events first; the view and delegate enqueue the
    translated PGUI events as they are sent. }
  Pump;
  if Length(gEvents) = 0 then begin
    PollEvent := False;
    exit;
  end;
  ev := gEvents[0];
  for i := 1 to High(gEvents) do gEvents[i - 1] := gEvents[i];
  SetLength(gEvents, Length(gEvents) - 1);
  PollEvent := True;
end;

function TCocoaHost.SaveShot(id: TPgWindowId; const path: String): Boolean;
var
  i: LongInt;
  img: NSImage;
  rep: NSBitmapImageRep;
  data: NSData;
begin
  SaveShot := False;
  i := IndexById(id);
  if i < 0 then exit;
  img := MakeImage(i);
  if img = nil then exit;
  rep := NSBitmapImageRep(img.representations.objectAtIndex(0));
  data := rep.representationUsingType_properties(NSPNGFileType, nil);
  if data <> nil then
    SaveShot := data.writeToFile_atomically(NsStr(path), True);
  img.release;
end;

{$ELSE}

{ ---- off-Darwin stub: Ready stays False, every call is a no-op ---- }

constructor TCocoaHost.Create(const fontPath: String; fontSize: LongInt);
begin
  inherited Create;
  FReady := False;
  FLastError := 'the Cocoa backend is macOS only';
end;

constructor TCocoaHost.Create(fontSize: LongInt);
begin
  inherited Create;
  FReady := False;
  FLastError := 'the Cocoa backend is macOS only';
end;

destructor TCocoaHost.Destroy;
begin
  inherited Destroy;
end;

function TCocoaHost.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
begin
  OpenWindow := 0;
end;

procedure TCocoaHost.CloseWindow(id: TPgWindowId);
begin
end;

function TCocoaHost.CanvasOf(id: TPgWindowId): TCanvas;
begin
  CanvasOf := nil;
end;

procedure TCocoaHost.SetTitle(id: TPgWindowId; const title: String);
begin
end;

procedure TCocoaHost.GetWindowSize(id: TPgWindowId; out w, h: LongInt);
begin
  w := 0;
  h := 0;
end;

procedure TCocoaHost.SetWindowSize(id: TPgWindowId; w, h: LongInt);
begin
end;

procedure TCocoaHost.SetWindowPosition(id: TPgWindowId; x, y: LongInt);
begin
end;

procedure TCocoaHost.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
begin
end;

procedure TCocoaHost.Present(id: TPgWindowId);
begin
end;

function TCocoaHost.PollEvent(out ev: TPgEvent): Boolean;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  PollEvent := False;
end;

function TCocoaHost.WindowCount: LongInt;
begin
  WindowCount := 0;
end;

function TCocoaHost.SaveShot(id: TPgWindowId; const path: String): Boolean;
begin
  SaveShot := False;
end;

{$ENDIF}

end.
