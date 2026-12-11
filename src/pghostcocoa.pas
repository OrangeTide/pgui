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
  TCocoaWindowRec = record
    Id:      TPgWindowId;
    Win:     NSWindow;
    View:    NSImageView;
    Canvas:  TMemCanvas;
    W, H:    LongInt;
    HitProc: TPgHitTest;
    HitUser: Pointer;
    InUse:   Boolean;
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
      FWindows[i].Win.close;
      FWindows[i].InUse := False;
    end;
  FFace.Free;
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

  rec.View := NSImageView.alloc.initWithFrame(r);
  rec.View.setImageScaling(NSImageScaleAxesIndependently);
  rec.Win.setContentView(rec.View);

  rec.Canvas := TMemCanvas.Create(FFace, w, h);
  rec.Id := FNextId;
  Inc(FNextId);
  rec.W := w;
  rec.H := h;
  rec.InUse := True;
  idx := Add(rec);

  FWindows[idx].Win.makeKeyAndOrderFront(nil);
  OpenWindow := rec.Id;
end;

procedure TCocoaHost.CloseWindow(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  FWindows[i].Canvas.Free;
  FWindows[i].Win.close;
  FWindows[i].InUse := False;
  FWindows[i].Win := nil;
  FWindows[i].View := nil;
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
  r: NSRect;
begin
  i := IndexById(id);
  if i < 0 then exit;
  if (w = FWindows[i].W) and (h = FWindows[i].H) then exit;
  FWindows[i].Win.setContentSize(NSMakeSize(w, h));
  r := NSMakeRect(0, 0, w, h);
  FWindows[i].View.setFrame(r);
  { the software buffer is a fixed size, so a resize makes a new one. }
  FWindows[i].Canvas.Free;
  FWindows[i].Canvas := TMemCanvas.Create(FFace, w, h);
  FWindows[i].W := w;
  FWindows[i].H := h;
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
begin
  { event translation is milestone M25.2; drain the native queue so the window
    maps and redraws, but report nothing yet. }
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  Pump;
  PollEvent := False;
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
