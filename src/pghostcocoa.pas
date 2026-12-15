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
  {$IFDEF DARWIN}, CocoaAll, MacOSAll, pgfont, pgcanvasmem, pgrolefont{$ENDIF};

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
    FScale: LongInt;   { device pixels per logical point, at least 1 }
    {$IFDEF DARWIN}
    FApp:   NSApplication;
    FFace:  TFontFace;
    FRoles: TRoleFontSet;
    FWindows: array of TCocoaWindowRec;
    FNextId: TPgWindowId;
    { a manual move or resize in progress: AppKit exposes no borderless move or
      resize for us, so the chrome hit test starts one and the mouse drags track
      it, reusing the start frame and start mouse position for both. }
    FMoving:           Boolean;
    FResizing:         Boolean;
    FResizeIdx:        LongInt;
    FResizeKind:       TPgHitKind;
    FResizeStartFrame: NSRect;
    FResizeStartMouse: NSPoint;
    function DetectScale: LongInt;
    function IndexById(id: TPgWindowId): LongInt;
    function Add(const rec: TCocoaWindowRec): LongInt;
    function MakeImage(i: LongInt): NSImage;
    procedure Pump;
    procedure OnResized(aWinId: NSInteger; w, h: LongInt);
    { chrome interaction, driven by the content view's mouse events. A press on
      the title drags the window, a press on an edge begins a resize, and the
      drags track it; each returns True when the chrome consumed the event. }
    function ChromeMouseDown(aWinId: NSInteger; e: NSEvent; view: NSView): Boolean;
    function ChromeMouseDragged(aWinId: NSInteger): Boolean;
    function ChromeMouseUp: Boolean;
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
    { device pixels per logical point, at least 1. }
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
      no visible window. Returns False on an unknown id or a write failure. }
    function SaveShot(id: TPgWindowId; const path: String): Boolean;
  end;

{$IFDEF DARWIN}
{** Compute a resized window frame in screen coordinates (origin bottom-left).
  kind names which edge or corner moves, dx and dy are the mouse delta in screen
  pixels since the drag began, and minW and minH clamp the result so the fixed
  edge stays put. Exposed so a test can check the geometry without a live drag. }
function PgCocoaResize(kind: TPgHitKind; const startFrame: NSRect;
  dx, dy: Double; minW, minH: LongInt): NSRect;
{$ENDIF}

implementation

{$IFDEF DARWIN}

uses
  pgfontfind, pgclip, SysUtils;

{ A Pascal string to an autoreleased NSString (UTF-8). }
function NsStr(const s: String): NSString;
begin
  NsStr := NSString.stringWithUTF8String(PAnsiChar(s));
end;

{ ---- clipboard, wired into the pgclip seam at start-up ---- }

function CocoaClipGet: String;
var
  s: NSString;
begin
  CocoaClipGet := '';
  s := NSPasteboard.generalPasteboard.stringForType(NSPasteboardTypeString);
  if s <> nil then CocoaClipGet := String(s.UTF8String);
end;

procedure CocoaClipSet(const str: String);
var
  pb: NSPasteboard;
begin
  pb := NSPasteboard.generalPasteboard;
  pb.clearContents;
  pb.setString_forType(NsStr(str), NSPasteboardTypeString);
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
    51:     MapMacKey := PgKeyBackspace; { Delete (backspace) }
    117:    MapMacKey := PgKeyDelete;    { forward delete }
    115:    MapMacKey := PgKeyHome;
    119:    MapMacKey := PgKeyEnd;
    109:    MapMacKey := PgKeyF10;
    124:    MapMacKey := PgKeyRight;
    123:    MapMacKey := PgKeyLeft;
    125:    MapMacKey := PgKeyDown;
    126:    MapMacKey := PgKeyUp;
  else
    MapMacKey := 0;
  end;
end;

{ Map a letter or digit codepoint to its HID usage id, for delivering a
  command/control shortcut (Cmd+C and the like) as a key press. Upper and lower
  case map to the same letter. Returns 0 for anything else. The widget layer
  reads these as UIKeyA..UIKeyZ and UIKey0..UIKey9 (see pgui). }
function MapMacLetter(cp: LongInt): LongInt;
begin
  case cp of
    Ord('a')..Ord('z'): MapMacLetter := 4 + (cp - Ord('a'));    { HID 'a' = 4 }
    Ord('A')..Ord('Z'): MapMacLetter := 4 + (cp - Ord('A'));
    Ord('1')..Ord('9'): MapMacLetter := 30 + (cp - Ord('1'));   { HID '1' = 30 }
    Ord('0'):           MapMacLetter := 39;                      { HID '0' = 39 }
  else
    MapMacLetter := 0;
  end;
end;

{ The first Unicode codepoint of a UTF-8 string, or 0 if empty. Cocoa reports a
  function key's "characters" as a private-use code ($F700..$F8FF), and DEL is
  $7F; decoding the first codepoint lets the text gate drop those. }
function MacFirstCP(const s: String): LongInt;
var
  b, cp, n, k: LongInt;
begin
  if Length(s) = 0 then begin MacFirstCP := 0; exit; end;
  b := Ord(s[1]);
  if b < $80 then begin MacFirstCP := b; exit; end
  else if (b and $E0) = $C0 then begin cp := b and $1F; n := 1; end
  else if (b and $F0) = $E0 then begin cp := b and $0F; n := 2; end
  else if (b and $F8) = $F0 then begin cp := b and $07; n := 3; end
  else begin MacFirstCP := b; exit; end;
  for k := 2 to 1 + n do begin
    if (k > Length(s)) or ((Ord(s[k]) and $C0) <> $80) then begin
      MacFirstCP := b; exit;
    end;
    cp := (cp shl 6) or (Ord(s[k]) and $3F);
  end;
  MacFirstCP := cp;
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
  { the chrome gets first refusal: a title drag or an edge resize is consumed
    here, so the widget below never sees it. }
  if (gHost <> nil) and gHost.ChromeMouseDown(winId, e, self) then exit;
  EnqMouse(winId, peMouseDown, e, self, 0);
end;

procedure TPgContentView.mouseUp(e: NSEvent);
begin
  if (gHost <> nil) and gHost.ChromeMouseUp then exit;
  EnqMouse(winId, peMouseUp, e, self, 0);
end;

procedure TPgContentView.mouseDragged(e: NSEvent);
begin
  if (gHost <> nil) and gHost.ChromeMouseDragged(winId) then exit;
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
  cp: LongInt;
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
  { a command or control shortcut: deliver the letter or digit as a key press so
    the widget layer can act on it (copy, paste, undo). charactersIgnoringModifiers
    gives the logical key without the shortcut mapping, so Cmd+C reads as 'c'. It
    is not text. }
  if (flags and (NSControlKeyMask or NSCommandKeyMask)) <> 0 then begin
    if e.charactersIgnoringModifiers <> nil then begin
      mapped := MapMacLetter(MacFirstCP(String(e.charactersIgnoringModifiers.UTF8String)));
      if mapped <> 0 then begin
        ev.Kind := peKeyDown;
        ev.Key := mapped;
        EnqEvent(ev);
      end;
    end;
    exit;
  end;
  if e.characters <> nil then begin
    s := String(e.characters.UTF8String);
    cp := MacFirstCP(s);
    if (cp >= 32) and (cp <> 127)
       and not ((cp >= $F700) and (cp <= $F8FF)) then begin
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
  { A regular app owns the system menu bar and shows a Dock icon, which a desktop
    app wants. Setting SDL_MAC_BACKGROUND_APP (the same switch the SDL build uses)
    makes it an accessory instead: no Dock icon and no menu bar, for a tool or a
    headless shot run. }
  if GetEnvironmentVariable('SDL_MAC_BACKGROUND_APP') <> '' then
    FApp.setActivationPolicy(NSApplicationActivationPolicyAccessory)
  else
    FApp.setActivationPolicy(NSApplicationActivationPolicyRegular);
  FApp.finishLaunching;
  FApp.activateIgnoringOtherApps(True);
  { route the widget clipboard through NSPasteboard }
  PgClipGetHook := @CocoaClipGet;
  PgClipSetHook := @CocoaClipSet;
  { the Retina backing scale, rounded, or 1; PGUI_SCALE overrides. The face is
    opened at the device size so glyphs are crisp, and the canvas reports logical
    metrics. Cocoa already gives input in logical points, so only the buffer, the
    image, and the font scale. }
  FScale := PgResolveScale(DetectScale);
  FRoles := TRoleFontSet.Create;
  FFace := PgOpenFace(fontPath, fontSize * FScale);
  FReady := (FFace <> nil) and FFace.IsValid;
  if not FReady then FLastError := 'could not open a font (tried ' + fontPath + ')';
  gHost := Self;
end;

{ The main screen's backing scale factor, rounded to a whole number, at least 1.
  On a Retina display this is 2 (or 3); on a 1x display, 1. PGUI_SCALE can still
  force a factor through PgResolveScale. }
function TCocoaHost.DetectScale: LongInt;
var
  scr: NSScreen;
  f: Double;
begin
  DetectScale := 1;
  scr := NSScreen.mainScreen;
  if scr = nil then exit;
  f := scr.backingScaleFactor;
  DetectScale := Round(f);
  if DetectScale < 1 then DetectScale := 1;
end;

constructor TCocoaHost.Create(fontSize: LongInt);
begin
  { PgFindFont returns '' when no font file is on disk; the explicit ctor then
    falls back through PgOpenFace to the compiled-in font, so text still shows. }
  Create(PgFindFont(''), fontSize);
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
  FRoles.Free;
  if gHost = Self then gHost := nil;
  inherited Destroy;
end;

procedure TCocoaHost.SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt);
begin
  FRoles.SetRole(role, fontPath, fontSize);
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

  rec.Canvas := TMemCanvas.Create(FFace, w, h, FScale);
  FRoles.Apply(rec.Canvas);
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
  FWindows[i].Canvas := TMemCanvas.Create(FFace, w, h, FScale);
  FRoles.Apply(FWindows[i].Canvas);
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

const
  PgCocoaMinW = 140;   { a borderless window will not resize below this }
  PgCocoaMinH = 100;

function PgCocoaResize(kind: TPgHitKind; const startFrame: NSRect;
  dx, dy: Double; minW, minH: LongInt): NSRect;
var
  l, r, b, t: Double;
  moveL, moveR, moveT, moveB: Boolean;
begin
  l := startFrame.origin.x;
  b := startFrame.origin.y;
  r := l + startFrame.size.width;
  t := b + startFrame.size.height;
  { top-left seam terms map to screen edges: the seam's top is the screen top
    edge (origin.y + height), the seam's bottom is the screen bottom (origin.y). }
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
  if t - b < minH then
    if moveB then b := t - minH else t := b + minH;
  PgCocoaResize := NSMakeRect(l, b, r - l, t - b);
end;

function TCocoaHost.ChromeMouseDown(aWinId: NSInteger; e: NSEvent;
  view: NSView): Boolean;
var
  i: LongInt;
  lp: NSPoint;
  h: Double;
  hk: TPgHitKind;
begin
  Result := False;
  i := IndexById(TPgWindowId(aWinId));
  if i < 0 then exit;
  if not Assigned(FWindows[i].HitProc) then exit;
  lp := view.convertPoint_fromView(e.locationInWindow, nil);
  h := view.bounds.size.height;
  hk := FWindows[i].HitProc(Round(lp.x), Round(h - lp.y),
    FWindows[i].W, FWindows[i].H, FWindows[i].HitUser);
  case hk of
    phDrag, phResizeL, phResizeR, phResizeT, phResizeB,
    phResizeTL, phResizeTR, phResizeBL, phResizeBR:
      begin
        { AppKit gives the content view implicit capture of the drag, so the
          move or resize tracks through the later mouse-dragged events without a
          nested loop, which lets the app keep repainting during a resize. }
        FMoving := hk = phDrag;
        FResizing := hk <> phDrag;
        FResizeIdx := i;
        FResizeKind := hk;
        FResizeStartFrame := FWindows[i].Win.frame;
        FResizeStartMouse := NSEvent.mouseLocation;
        Result := True;
      end;
  end;
end;

function TCocoaHost.ChromeMouseDragged(aWinId: NSInteger): Boolean;
var
  cur: NSPoint;
  nf: NSRect;
begin
  Result := False;
  if not (FMoving or FResizing) then exit;
  if (FResizeIdx < 0) or (FResizeIdx > High(FWindows)) or
     (not FWindows[FResizeIdx].InUse) then begin
    FMoving := False;
    FResizing := False;
    exit;
  end;
  cur := NSEvent.mouseLocation;
  if FMoving then begin
    { move only: the size and so the content and canvas do not change. }
    nf := NSMakeRect(
      FResizeStartFrame.origin.x + (cur.x - FResizeStartMouse.x),
      FResizeStartFrame.origin.y + (cur.y - FResizeStartMouse.y),
      FResizeStartFrame.size.width, FResizeStartFrame.size.height);
    FWindows[FResizeIdx].Win.setFrame_display(nf, True);
    Result := True;
    exit;
  end;
  nf := PgCocoaResize(FResizeKind, FResizeStartFrame,
    cur.x - FResizeStartMouse.x, cur.y - FResizeStartMouse.y,
    PgCocoaMinW, PgCocoaMinH);
  FWindows[FResizeIdx].Win.setFrame_display(nf, True);
  { the app repaints when it reads the resize event the next poll returns. }
  OnResized(NSInteger(FWindows[FResizeIdx].Id),
    Round(nf.size.width), Round(nf.size.height));
  Result := True;
end;

function TCocoaHost.ChromeMouseUp: Boolean;
begin
  Result := FMoving or FResizing;
  FMoving := False;
  FResizing := False;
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
  w, h, dw, dh: LongInt;
begin
  MakeImage := nil;
  w := FWindows[i].W;
  h := FWindows[i].H;
  if (w <= 0) or (h <= 0) then exit;
  { the CGImage carries the device pixels; the NSImage's logical size is the point
    size, so AppKit draws the extra pixels crisply on a Retina backing. }
  dw := FWindows[i].Canvas.DeviceWidth;
  dh := FWindows[i].Canvas.DeviceHeight;
  cs := CGColorSpaceCreateDeviceRGB;
  prov := CGDataProviderCreateWithData(nil, FWindows[i].Canvas.Pixels,
    dw * dh * 4, nil);
  cg := CGImageCreate(dw, dh, 8, 32, dw * 4, cs,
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

procedure TCocoaHost.SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt);
begin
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
