{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pghostwin32;

{** A Win32-native window host: TWindowHost over the Win32 GDI API, no SDL.

  TWin32Host opens a real window per PGUI window and draws the whole UI in
  software, the same pixels every backend uses. Each window owns a
  pgcanvasmem.TMemCanvas; the host blits that RGBA buffer to the window with
  StretchDIBits. There is no native text or vector drawing: this is option (a) of
  the drawing model (see DESIGN.md), native window and input over the software
  canvas.

  This is milestone W1 of the Win32 backend (ROADMAP Arc 22): pixels on screen.
  Input, borderless chrome, and the clipboard are the later milestones.

  The $AARRGGBB canvas pixel is, in little-endian memory, the byte order B, G, R, A
  which is exactly a 32-bit BI_RGB DIB (the alpha byte ignored), so no channel swap
  is needed. The DIB header carries a negative height, marking the buffer top-down.

  Windows only: off Windows the unit compiles to a stub whose Ready is False, so a
  program can name it unconditionally and skip at run time. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pghost
  {$IFDEF WINDOWS}, windows, pgfont, pgcanvasmem{$ENDIF};

{$IFDEF WINDOWS}
type
  TWin32WindowRec = record
    Id:      TPgWindowId;
    Hwnd:    HWND;
    Canvas:  TMemCanvas;
    W, H:    LongInt;
    HitProc: TPgHitTest;
    HitUser: Pointer;
    InUse:   Boolean;
  end;
{$ENDIF}

type
  TWin32Host = class(TWindowHost)
  private
    FReady: Boolean;
    FLastError: String;
    {$IFDEF WINDOWS}
    FInst:    HINST;
    FFace:    TFontFace;
    FWindows: array of TWin32WindowRec;
    FNextId:  TPgWindowId;
    function IndexById(id: TPgWindowId): LongInt;
    function Add(const rec: TWin32WindowRec): LongInt;
    procedure Blit(i: LongInt);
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
      no visible window. Returns False on an unknown id or a write failure. }
    function SaveShot(id: TPgWindowId; const path: String): Boolean;
  end;

implementation

{$IFDEF WINDOWS}

uses
  sysutils, pgfontfind, FPImage, FPWritePNG;

const
  PgWin32Class = 'PGUIWin32Host';

var
  gClassReg: Boolean = False;   { the window class is registered once per process }

{ The window procedure. W1 does no input translation (that is W2); it only keeps
  the window alive and lets Windows validate the paint region. }
function PgWin32WndProc(hwnd: HWND; msg: UINT; wp: WPARAM; lp: LPARAM): LRESULT; stdcall;
begin
  PgWin32WndProc := DefWindowProc(hwnd, msg, wp, lp);
end;

procedure EnsureClass(inst: HINST);
var
  wc: WNDCLASSEX;
begin
  if gClassReg then exit;
  FillChar(wc, SizeOf(wc), 0);
  wc.cbSize := SizeOf(wc);
  wc.style := CS_HREDRAW or CS_VREDRAW;
  wc.lpfnWndProc := @PgWin32WndProc;
  wc.hInstance := inst;
  wc.hCursor := LoadCursor(0, IDC_ARROW);
  wc.hbrBackground := 0;   { the blit covers the client area }
  wc.lpszClassName := PgWin32Class;
  RegisterClassEx(@wc);
  gClassReg := True;
end;

{ ---- lifetime ---- }

constructor TWin32Host.Create(const fontPath: String; fontSize: LongInt);
begin
  inherited Create;
  FNextId := 1;
  FInst := GetModuleHandle(nil);
  EnsureClass(FInst);
  FFace := TFontFace.CreateFromFile(fontPath, fontSize);
  FReady := (FFace <> nil) and FFace.IsValid;
  if not FReady then FLastError := 'could not open font: ' + fontPath;
end;

constructor TWin32Host.Create(fontSize: LongInt);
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

destructor TWin32Host.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then begin
      DestroyWindow(FWindows[i].Hwnd);
      FWindows[i].Canvas.Free;
      FWindows[i].InUse := False;
    end;
  FFace.Free;
  inherited Destroy;
end;

{ ---- the window list ---- }

function TWin32Host.IndexById(id: TPgWindowId): LongInt;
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

function TWin32Host.Add(const rec: TWin32WindowRec): LongInt;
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

{ Blit a window's current canvas buffer to its client area with StretchDIBits. }
procedure TWin32Host.Blit(i: LongInt);
var
  dc: HDC;
  bi: BITMAPINFO;
begin
  if FWindows[i].Canvas.Pixels = nil then exit;
  FillChar(bi, SizeOf(bi), 0);
  bi.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  bi.bmiHeader.biWidth := FWindows[i].W;
  bi.bmiHeader.biHeight := -FWindows[i].H;   { negative: a top-down buffer }
  bi.bmiHeader.biPlanes := 1;
  bi.bmiHeader.biBitCount := 32;
  bi.bmiHeader.biCompression := BI_RGB;
  dc := GetDC(FWindows[i].Hwnd);
  StretchDIBits(dc, 0, 0, FWindows[i].W, FWindows[i].H,
    0, 0, FWindows[i].W, FWindows[i].H, FWindows[i].Canvas.Pixels, bi,
    DIB_RGB_COLORS, SRCCOPY);
  ReleaseDC(FWindows[i].Hwnd, dc);
end;

{ ---- windows ---- }

function TWin32Host.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
var
  rec: TWin32WindowRec;
  r: TRect;
  outW, outH: LongInt;
begin
  OpenWindow := 0;
  if not FReady then exit;
  FillChar(rec, SizeOf(rec), 0);

  { grow the outer size so the client area is exactly w by h. }
  r.Left := 0; r.Top := 0; r.Right := w; r.Bottom := h;
  AdjustWindowRect(@r, WS_OVERLAPPEDWINDOW, False);
  outW := r.Right - r.Left;
  outH := r.Bottom - r.Top;

  rec.Hwnd := CreateWindowEx(0, PgWin32Class, PChar(title), WS_OVERLAPPEDWINDOW,
    CW_USEDEFAULT, CW_USEDEFAULT, outW, outH, 0, 0, FInst, nil);
  if rec.Hwnd = 0 then begin
    FLastError := 'could not create a window';
    exit;
  end;
  rec.Canvas := TMemCanvas.Create(FFace, w, h);
  rec.Id := FNextId;
  Inc(FNextId);
  rec.W := w;
  rec.H := h;
  rec.InUse := True;
  Add(rec);
  ShowWindow(rec.Hwnd, SW_SHOW);
  OpenWindow := rec.Id;
end;

procedure TWin32Host.CloseWindow(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  DestroyWindow(FWindows[i].Hwnd);
  FWindows[i].Canvas.Free;
  FWindows[i].Canvas := nil;
  FWindows[i].InUse := False;
end;

function TWin32Host.CanvasOf(id: TPgWindowId): TCanvas;
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then CanvasOf := nil
  else CanvasOf := FWindows[i].Canvas;
end;

procedure TWin32Host.SetTitle(id: TPgWindowId; const title: String);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i >= 0 then SetWindowText(FWindows[i].Hwnd, PChar(title));
end;

procedure TWin32Host.GetWindowSize(id: TPgWindowId; out w, h: LongInt);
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

procedure TWin32Host.SetWindowSize(id: TPgWindowId; w, h: LongInt);
var
  i: LongInt;
  r: TRect;
begin
  i := IndexById(id);
  if i < 0 then exit;
  if (w = FWindows[i].W) and (h = FWindows[i].H) then exit;
  if (w <= 0) or (h <= 0) then exit;
  FWindows[i].Canvas.Free;
  FWindows[i].Canvas := TMemCanvas.Create(FFace, w, h);
  FWindows[i].W := w;
  FWindows[i].H := h;
  r.Left := 0; r.Top := 0; r.Right := w; r.Bottom := h;
  AdjustWindowRect(@r, WS_OVERLAPPEDWINDOW, False);
  SetWindowPos(FWindows[i].Hwnd, 0, 0, 0, r.Right - r.Left, r.Bottom - r.Top,
    SWP_NOMOVE or SWP_NOZORDER or SWP_NOACTIVATE);
end;

procedure TWin32Host.SetWindowPosition(id: TPgWindowId; x, y: LongInt);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  SetWindowPos(FWindows[i].Hwnd, 0, x, y, 0, 0,
    SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE);
end;

procedure TWin32Host.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  FWindows[i].HitProc := proc;
  FWindows[i].HitUser := user;
end;

procedure TWin32Host.Present(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i >= 0 then Blit(i);
end;

function TWin32Host.WindowCount: LongInt;
var
  i, n: LongInt;
begin
  n := 0;
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then Inc(n);
  WindowCount := n;
end;

function TWin32Host.PollEvent(out ev: TPgEvent): Boolean;
var
  msg: TMsg;
begin
  { message translation is milestone W2; pump the queue so the window shows and
    stays responsive, but report nothing yet. }
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  while PeekMessage(msg, 0, 0, 0, PM_REMOVE) do begin
    TranslateMessage(msg);
    DispatchMessage(msg);
  end;
  PollEvent := False;
end;

function TWin32Host.SaveShot(id: TPgWindowId; const path: String): Boolean;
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

{ ---- off-Windows stub: Ready stays False, every call is a no-op ---- }

constructor TWin32Host.Create(const fontPath: String; fontSize: LongInt);
begin
  inherited Create;
  FReady := False;
  FLastError := 'the Win32 backend is Windows only';
end;

constructor TWin32Host.Create(fontSize: LongInt);
begin
  inherited Create;
  FReady := False;
  FLastError := 'the Win32 backend is Windows only';
end;

destructor TWin32Host.Destroy;
begin
  inherited Destroy;
end;

function TWin32Host.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
begin
  OpenWindow := 0;
end;

procedure TWin32Host.CloseWindow(id: TPgWindowId);
begin
end;

function TWin32Host.CanvasOf(id: TPgWindowId): TCanvas;
begin
  CanvasOf := nil;
end;

procedure TWin32Host.SetTitle(id: TPgWindowId; const title: String);
begin
end;

procedure TWin32Host.GetWindowSize(id: TPgWindowId; out w, h: LongInt);
begin
  w := 0;
  h := 0;
end;

procedure TWin32Host.SetWindowSize(id: TPgWindowId; w, h: LongInt);
begin
end;

procedure TWin32Host.SetWindowPosition(id: TPgWindowId; x, y: LongInt);
begin
end;

procedure TWin32Host.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
begin
end;

procedure TWin32Host.Present(id: TPgWindowId);
begin
end;

function TWin32Host.PollEvent(out ev: TPgEvent): Boolean;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  PollEvent := False;
end;

function TWin32Host.WindowCount: LongInt;
begin
  WindowCount := 0;
end;

function TWin32Host.SaveShot(id: TPgWindowId; const path: String): Boolean;
begin
  SaveShot := False;
end;

{$ENDIF}

end.
