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
  {$IFDEF LINUX}, x, xlib, pgfont, pgcanvasmem{$ENDIF};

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
    function IndexById(id: TPgWindowId): LongInt;
    function Add(const rec: TX11WindowRec): LongInt;
    procedure MakeImage(i: LongInt);
    procedure DropImage(i: LongInt);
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
  DropImage(i);
  FWindows[i].Canvas.Free;
  FWindows[i].Canvas := TMemCanvas.Create(FFace, w, h);
  FWindows[i].W := w;
  FWindows[i].H := h;
  MakeImage(i);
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

function TX11Host.PollEvent(out ev: TPgEvent): Boolean;
var
  xe: TXEvent;
begin
  { event translation is milestone X2; drain the queue so the window maps and
    redraws, but report nothing yet. }
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  while XPending(FDisplay) > 0 do
    XNextEvent(FDisplay, @xe);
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
