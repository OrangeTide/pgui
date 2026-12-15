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
  {$IFDEF WINDOWS}, windows, pgfont, pgcanvasmem, pgrolefont{$ENDIF};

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
    FScale:   LongInt;   { device pixels per logical pixel, at least 1 }
    {$IFDEF WINDOWS}
    FInst:    HINST;
    FFace:    TFontFace;
    FRoles:   TRoleFontSet;
    FWindows: array of TWin32WindowRec;
    FNextId:  TPgWindowId;
    function DetectScale: LongInt;
    function IndexById(id: TPgWindowId): LongInt;
    function IndexByHwnd(hwnd: HWND): LongInt;
    function Add(const rec: TWin32WindowRec): LongInt;
    procedure Blit(i: LongInt);
    function WndMessage(hwnd: HWND; msg: UINT; wp: WPARAM; lp: LPARAM;
      out handled: Boolean): LRESULT;
    { the clipboard, wired into the pgclip hooks. The Win32 clipboard API is
      synchronous, so these just read and write CF_UNICODETEXT. }
    function ClipGet: String;
    procedure ClipSet(const s: String);
    {$ENDIF}
  public
    constructor Create(const fontPath: String; fontSize: LongInt); overload;
    constructor Create(fontSize: LongInt); overload;
    destructor Destroy; override;
    property Ready: Boolean read FReady;
    property LastError: String read FLastError;
    { device pixels per logical pixel, at least 1. }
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

    {$IFDEF WINDOWS}
    {** the native window handle, for interop with existing Win32 code (and for
      the input test, which posts messages to it). Returns 0 for an unknown id. }
    function NativeWindow(id: TPgWindowId): HWND;
    {$ENDIF}
  end;

implementation

{$IFDEF WINDOWS}

uses
  sysutils, pgfontfind, pgclip, FPImage, FPWritePNG;

const
  { A Unicode window class, so WM_CHAR delivers UTF-16 (a character above the
    basic plane arrives as a surrogate pair) rather than code-page bytes. }
  PgWin32Class: PWideChar = 'PGUIWin32Host';
  PgWin32MinW  = 140;   { a borderless window will not resize below this }
  PgWin32MinH  = 100;

var
  gClassReg: Boolean = False;   { the window class is registered once per process }
  gWin32Host: TWin32Host = nil; { the host the window procedure routes messages to }
  gEvents: array of TPgEvent;   { the FIFO the window procedure fills }
  gMouseButtons: LongInt = 0;   { buttons held, for mouse capture across a drag }
  gHighSurrogate: Word = 0;     { a pending UTF-16 high surrogate from WM_CHAR }

procedure EnqEvent(const ev: TPgEvent);
begin
  SetLength(gEvents, Length(gEvents) + 1);
  gEvents[High(gEvents)] := ev;
end;

function Win32ClipGet: String;
begin
  if gWin32Host <> nil then Win32ClipGet := gWin32Host.ClipGet
  else Win32ClipGet := '';
end;

procedure Win32ClipSet(const s: String);
begin
  if gWin32Host <> nil then gWin32Host.ClipSet(s);
end;

{ Map a Win32 virtual key code to the HID usage code the seam promises, or 0 for a
  key that is not one of the promised navigation keys (its text comes through
  WM_CHAR as peTextInput instead). }
function MapWin32Key(vk: WPARAM): LongInt;
begin
  case vk of
    VK_RETURN: MapWin32Key := PgKeyReturn;
    VK_ESCAPE: MapWin32Key := PgKeyEscape;
    VK_TAB:    MapWin32Key := PgKeyTab;
    VK_BACK:   MapWin32Key := PgKeyBackspace;
    VK_DELETE: MapWin32Key := PgKeyDelete;
    VK_HOME:   MapWin32Key := PgKeyHome;
    VK_END:    MapWin32Key := PgKeyEnd;
    VK_F10:    MapWin32Key := PgKeyF10;
    VK_RIGHT:  MapWin32Key := PgKeyRight;
    VK_LEFT:   MapWin32Key := PgKeyLeft;
    VK_DOWN:   MapWin32Key := PgKeyDown;
    VK_UP:     MapWin32Key := PgKeyUp;
  else
    MapWin32Key := 0;
  end;
end;

{ Map a letter or digit virtual-key code to its HID usage id, for delivering a
  control shortcut (Ctrl+C and the like) as a key press. The letter and digit VK
  codes are the ASCII values. Returns 0 for anything else. The widget layer reads
  these as UIKeyA..UIKeyZ and UIKey0..UIKey9 (see pgui). }
function MapWin32Letter(vk: WPARAM): LongInt;
begin
  case vk of
    Ord('A')..Ord('Z'): MapWin32Letter := 4 + LongInt(vk - Ord('A'));  { HID 'a' = 4 }
    Ord('1')..Ord('9'): MapWin32Letter := 30 + LongInt(vk - Ord('1')); { HID '1' = 30 }
    Ord('0'):           MapWin32Letter := 39;                          { HID '0' = 39 }
  else
    MapWin32Letter := 0;
  end;
end;

{ Map a chrome hit-test result to the Win32 non-client hit code, so WM_NCHITTEST
  tells Windows a drag area is the caption and an edge is a resize border; Windows
  then runs its own move or resize loop. phNormal and anything else stay HTCLIENT,
  where normal mouse messages flow to the app. }
function HitToHt(hk: TPgHitKind): LRESULT;
begin
  case hk of
    phDrag:      HitToHt := HTCAPTION;
    phResizeL:   HitToHt := HTLEFT;
    phResizeR:   HitToHt := HTRIGHT;
    phResizeT:   HitToHt := HTTOP;
    phResizeB:   HitToHt := HTBOTTOM;
    phResizeTL:  HitToHt := HTTOPLEFT;
    phResizeTR:  HitToHt := HTTOPRIGHT;
    phResizeBL:  HitToHt := HTBOTTOMLEFT;
    phResizeBR:  HitToHt := HTBOTTOMRIGHT;
  else
    HitToHt := HTCLIENT;
  end;
end;

{ The window procedure. It routes every message to the host's WndMessage, which
  enqueues translated events; anything the host does not consume falls through to
  DefWindowProc. }
function PgWin32WndProc(hwnd: HWND; msg: UINT; wp: WPARAM; lp: LPARAM): LRESULT; stdcall;
var
  handled: Boolean;
begin
  if gWin32Host <> nil then begin
    PgWin32WndProc := gWin32Host.WndMessage(hwnd, msg, wp, lp, handled);
    if handled then exit;
  end;
  PgWin32WndProc := DefWindowProcW(hwnd, msg, wp, lp);
end;

procedure EnsureClass(inst: HINST);
var
  wc: WNDCLASSEXW;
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
  RegisterClassExW(@wc);
  gClassReg := True;
end;

{ ---- lifetime ---- }

constructor TWin32Host.Create(const fontPath: String; fontSize: LongInt);
begin
  inherited Create;
  FNextId := 1;
  FInst := GetModuleHandle(nil);
  EnsureClass(FInst);
  gWin32Host := Self;
  PgClipGetHook := @Win32ClipGet;
  PgClipSetHook := @Win32ClipSet;
  { the display scale: the system DPI over 96, rounded, or 1; PGUI_SCALE overrides.
    The face is opened at the device size so glyphs are crisp, and the canvas
    reports logical metrics. }
  FScale := PgResolveScale(DetectScale);
  FRoles := TRoleFontSet.Create;
  FFace := PgOpenFace(fontPath, fontSize * FScale);
  FReady := (FFace <> nil) and FFace.IsValid;
  if not FReady then FLastError := 'could not open a font (tried ' + fontPath + ')';
end;

{ Make the process DPI-aware so Windows does not bitmap-stretch our windows, then
  read the system DPI and round it to a whole factor of 96. Both calls are loaded
  dynamically, so the host links on an older Windows that lacks them; there the
  scale falls back to 1 and PGUI_SCALE can still force a factor. }
function TWin32Host.DetectScale: LongInt;
type
  TSetAware = function: BOOL; stdcall;
  TGetDpi = function: UINT; stdcall;
var
  u32: HMODULE;
  setAware: TSetAware;
  getDpi: TGetDpi;
  dpi: UINT;
begin
  DetectScale := 1;
  u32 := GetModuleHandle('user32.dll');
  if u32 = 0 then exit;
  Pointer(setAware) := GetProcAddress(u32, 'SetProcessDPIAware');
  if Assigned(setAware) then setAware();
  Pointer(getDpi) := GetProcAddress(u32, 'GetDpiForSystem');
  if not Assigned(getDpi) then exit;
  dpi := getDpi();
  if dpi = 0 then exit;
  DetectScale := (LongInt(dpi) + 48) div 96;
  if DetectScale < 1 then DetectScale := 1;
end;

constructor TWin32Host.Create(fontSize: LongInt);
begin
  { PgFindFont returns '' when no font file is on disk; the explicit ctor then
    falls back through PgOpenFace to the compiled-in font, so text still shows. }
  Create(PgFindFont(''), fontSize);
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
  FRoles.Free;
  if gWin32Host = Self then begin
    gWin32Host := nil;
    if PgClipGetHook = @Win32ClipGet then PgClipGetHook := nil;
    if PgClipSetHook = @Win32ClipSet then PgClipSetHook := nil;
  end;
  inherited Destroy;
end;

procedure TWin32Host.SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt);
begin
  FRoles.SetRole(role, fontPath, fontSize);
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

function TWin32Host.IndexByHwnd(hwnd: HWND): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse and (FWindows[i].Hwnd = hwnd) then begin
      IndexByHwnd := i;
      exit;
    end;
  IndexByHwnd := -1;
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
  dw, dh: LongInt;
begin
  if FWindows[i].Canvas.Pixels = nil then exit;
  { the DIB and the client are both device pixels (logical size times the scale),
    so the blit is one to one. }
  dw := FWindows[i].Canvas.DeviceWidth;
  dh := FWindows[i].Canvas.DeviceHeight;
  FillChar(bi, SizeOf(bi), 0);
  bi.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  bi.bmiHeader.biWidth := dw;
  bi.bmiHeader.biHeight := -dh;   { negative: a top-down buffer }
  bi.bmiHeader.biPlanes := 1;
  bi.bmiHeader.biBitCount := 32;
  bi.bmiHeader.biCompression := BI_RGB;
  dc := GetDC(FWindows[i].Hwnd);
  StretchDIBits(dc, 0, 0, dw, dh,
    0, 0, dw, dh, FWindows[i].Canvas.Pixels, bi,
    DIB_RGB_COLORS, SRCCOPY);
  ReleaseDC(FWindows[i].Hwnd, dc);
end;

{ ---- windows ---- }

function TWin32Host.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
var
  rec: TWin32WindowRec;
  wtitle: UnicodeString;
begin
  OpenWindow := 0;
  if not FReady then exit;
  FillChar(rec, SizeOf(rec), 0);

  { PGUI draws its own System 7 chrome, so the window is borderless. WS_THICKFRAME
    keeps Windows' native resize available (driven from the chrome hit test via
    WM_NCHITTEST), while WM_NCCALCSIZE strips the frame so the client fills the
    whole window and the canvas maps one-to-one. }
  wtitle := UTF8Decode(title);
  { the window is sized in device pixels (logical times the scale); the client
    fills it, so the canvas maps one to one onto the client. }
  rec.Hwnd := CreateWindowExW(0, PgWin32Class, PWideChar(wtitle),
    WS_POPUP or WS_THICKFRAME, CW_USEDEFAULT, CW_USEDEFAULT,
    w * FScale, h * FScale, 0, 0, FInst, nil);
  if rec.Hwnd = 0 then begin
    FLastError := 'could not create a window';
    exit;
  end;
  rec.Canvas := TMemCanvas.Create(FFace, w, h, FScale);
  FRoles.Apply(rec.Canvas);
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
  wtitle: UnicodeString;
begin
  i := IndexById(id);
  if i >= 0 then begin
    wtitle := UTF8Decode(title);
    SetWindowTextW(FWindows[i].Hwnd, PWideChar(wtitle));
  end;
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
begin
  i := IndexById(id);
  if i < 0 then exit;
  if (w = FWindows[i].W) and (h = FWindows[i].H) then exit;
  if (w <= 0) or (h <= 0) then exit;
  FWindows[i].Canvas.Free;
  FWindows[i].Canvas := TMemCanvas.Create(FFace, w, h, FScale);
  FRoles.Apply(FWindows[i].Canvas);
  FWindows[i].W := w;
  FWindows[i].H := h;
  { the client fills the whole borderless window, so the outer size is the device
    size, the logical size times the scale. }
  SetWindowPos(FWindows[i].Hwnd, 0, 0, 0, w * FScale, h * FScale,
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

{ Enqueue a plain mouse event (down, up, or move) with the modifier state. }
procedure MouseEvent(winId: TPgWindowId; kind: TPgEventKind;
  lp: LPARAM; button: LongInt; scale: LongInt);
var
  ev: TPgEvent;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  ev.Kind := kind;
  ev.Window := winId;
  { the client coordinates are device pixels; the app works in logical pixels. }
  ev.X := SmallInt(Word(lp and $FFFF)) div scale;
  ev.Y := SmallInt(Word((lp shr 16) and $FFFF)) div scale;
  ev.Button := button;
  ev.Shift := (GetKeyState(VK_SHIFT) and $8000) <> 0;
  ev.Ctrl := (GetKeyState(VK_CONTROL) and $8000) <> 0;
  EnqEvent(ev);
end;

{ Hold the pointer for the window under a button press, so a drag that leaves the
  window still delivers its moves and the release to that window. Release the
  capture only when the last held button comes up. }
procedure CapturePress(hwnd: HWND);
begin
  if gMouseButtons = 0 then SetCapture(hwnd);
  Inc(gMouseButtons);
end;

procedure CaptureRelease;
begin
  if gMouseButtons > 0 then Dec(gMouseButtons);
  if gMouseButtons = 0 then ReleaseCapture;
end;

{ Translate one window message to a PGUI event, enqueuing it. Returns handled =
  True (and an LRESULT) for a message the host consumes; False lets the window
  procedure fall through to DefWindowProc. }
function TWin32Host.WndMessage(hwnd: HWND; msg: UINT; wp: WPARAM; lp: LPARAM;
  out handled: Boolean): LRESULT;
var
  i, mapped, nw, nh: LongInt;
  id: TPgWindowId;
  ev: TPgEvent;
  ps: PAINTSTRUCT;
  pt: TPoint;
  wch: WideChar;
  u: UnicodeString;
  w16: Word;
begin
  WndMessage := 0;
  handled := False;
  i := IndexByHwnd(hwnd);
  if i < 0 then exit;   { a message before the window is tracked (e.g. WM_CREATE) }
  id := FWindows[i].Id;

  case msg of
    WM_LBUTTONDOWN: begin CapturePress(hwnd); MouseEvent(id, peMouseDown, lp, 0, FScale); handled := True; end;
    WM_LBUTTONUP:   begin MouseEvent(id, peMouseUp, lp, 0, FScale); CaptureRelease; handled := True; end;
    WM_MBUTTONDOWN: begin CapturePress(hwnd); MouseEvent(id, peMouseDown, lp, 1, FScale); handled := True; end;
    WM_MBUTTONUP:   begin MouseEvent(id, peMouseUp, lp, 1, FScale); CaptureRelease; handled := True; end;
    WM_RBUTTONDOWN: begin CapturePress(hwnd); MouseEvent(id, peMouseDown, lp, 2, FScale); handled := True; end;
    WM_RBUTTONUP:   begin MouseEvent(id, peMouseUp, lp, 2, FScale); CaptureRelease; handled := True; end;
    WM_MOUSEMOVE:   begin MouseEvent(id, peMouseMove, lp, 0, FScale); handled := True; end;

    WM_MOUSEWHEEL:
      begin
        FillChar(ev, SizeOf(ev), 0);
        ev.Text := '';
        ev.Kind := peMouseWheel;
        ev.Window := id;
        { the wheel message carries screen coordinates; map them to the client. }
        pt.x := SmallInt(Word(lp and $FFFF));
        pt.y := SmallInt(Word((lp shr 16) and $FFFF));
        ScreenToClient(hwnd, @pt);
        ev.X := pt.x div FScale;
        ev.Y := pt.y div FScale;
        ev.Wheel := SmallInt(Word((wp shr 16) and $FFFF)) div WHEEL_DELTA;
        EnqEvent(ev);
        handled := True;
      end;

    WM_KEYDOWN, WM_KEYUP:
      begin
        mapped := MapWin32Key(wp);
        if mapped <> 0 then begin
          FillChar(ev, SizeOf(ev), 0);
          ev.Text := '';
          if msg = WM_KEYDOWN then ev.Kind := peKeyDown else ev.Kind := peKeyUp;
          ev.Window := id;
          ev.Key := mapped;
          ev.Shift := (GetKeyState(VK_SHIFT) and $8000) <> 0;
          ev.Ctrl := (GetKeyState(VK_CONTROL) and $8000) <> 0;
          EnqEvent(ev);
          handled := True;
        end else if (msg = WM_KEYDOWN)
                    and ((GetKeyState(VK_CONTROL) and $8000) <> 0) then begin
          { a control shortcut: deliver the letter or digit as a key press so the
            widget layer can act on it (copy, paste, undo). The matching WM_CHAR
            is a control code and is dropped below, so this is not also text. }
          mapped := MapWin32Letter(wp);
          if mapped <> 0 then begin
            FillChar(ev, SizeOf(ev), 0);
            ev.Text := '';
            ev.Kind := peKeyDown;
            ev.Window := id;
            ev.Key := mapped;
            ev.Shift := (GetKeyState(VK_SHIFT) and $8000) <> 0;
            ev.Ctrl := True;
            EnqEvent(ev);
            handled := True;
          end;
        end;
        { non-navigation keys are left for TranslateMessage to turn into WM_CHAR. }
      end;

    WM_CHAR:
      begin
        { WM_CHAR carries UTF-16. A character above U+FFFF (an emoji, say) arrives
          as two messages: a high surrogate, then a low surrogate. Hold the high
          half and combine it with the low half into one codepoint, so an astral
          character is one text event, not two broken halves. }
        w16 := Word(wp);
        u := '';
        if (w16 >= $D800) and (w16 <= $DBFF) then
          gHighSurrogate := w16            { wait for the matching low surrogate }
        else if (w16 >= $DC00) and (w16 <= $DFFF) then begin
          if gHighSurrogate <> 0 then begin
            SetLength(u, 2);
            u[1] := WideChar(gHighSurrogate);
            u[2] := WideChar(w16);
          end;
          gHighSurrogate := 0;             { consumed, or a stray low half dropped }
        end else begin
          gHighSurrogate := 0;             { a non-surrogate cancels a dangling half }
          { a printable character is text; control codes (Return, Tab, Escape, and
            anything under a Ctrl shortcut arrive as codes under 32) are suppressed,
            since the navigation keys already came through as scancodes. DEL
            ($7F), which Ctrl+Backspace sends, is a control code too. }
          if (w16 >= 32) and (w16 <> 127) then begin
            wch := WideChar(w16);
            u := wch;
          end;
        end;
        if u <> '' then begin
          FillChar(ev, SizeOf(ev), 0);
          ev.Kind := peTextInput;
          ev.Window := id;
          ev.Text := UTF8Encode(u);
          EnqEvent(ev);
        end;
        handled := True;
      end;

    WM_SIZE:
      begin
        if wp <> SIZE_MINIMIZED then begin
          { the client size is device pixels; the canvas and the reported size are
            logical. }
          nw := SmallInt(Word(lp and $FFFF)) div FScale;
          nh := SmallInt(Word((lp shr 16) and $FFFF)) div FScale;
          if (nw > 0) and (nh > 0)
             and ((nw <> FWindows[i].W) or (nh <> FWindows[i].H)) then begin
            FWindows[i].Canvas.Free;
            FWindows[i].Canvas := TMemCanvas.Create(FFace, nw, nh, FScale);
            FRoles.Apply(FWindows[i].Canvas);
            FWindows[i].W := nw;
            FWindows[i].H := nh;
            FillChar(ev, SizeOf(ev), 0);
            ev.Text := '';
            ev.Kind := peWindowResized;
            ev.Window := id;
            ev.W := nw;
            ev.H := nh;
            EnqEvent(ev);
          end;
        end;
        handled := True;
      end;

    WM_PAINT:
      begin
        { validate the update region so Windows stops resending WM_PAINT, blit the
          current frame, and report an expose so the app repaints on its next poll. }
        BeginPaint(hwnd, ps);
        EndPaint(hwnd, ps);
        Blit(i);
        FillChar(ev, SizeOf(ev), 0);
        ev.Text := '';
        ev.Kind := peWindowExpose;
        ev.Window := id;
        EnqEvent(ev);
        handled := True;
      end;

    WM_CLOSE:
      begin
        { report the request; the app decides whether to close, as on the other
          backends (do not let DefWindowProc destroy the window). }
        FillChar(ev, SizeOf(ev), 0);
        ev.Text := '';
        ev.Kind := peWindowClose;
        ev.Window := id;
        EnqEvent(ev);
        handled := True;
      end;

    WM_SETFOCUS, WM_KILLFOCUS:
      begin
        FillChar(ev, SizeOf(ev), 0);
        ev.Text := '';
        if msg = WM_SETFOCUS then ev.Kind := peWindowFocus
        else ev.Kind := peWindowBlur;
        ev.Window := id;
        EnqEvent(ev);
        handled := True;
      end;

    WM_NCCALCSIZE:
      if wp <> 0 then begin
        { claim the whole window as client area, so the borderless window has no
          frame and the canvas fills it. }
        WndMessage := 0;
        handled := True;
      end;

    WM_NCHITTEST:
      begin
        { consult the chrome hit test (the point is in screen coordinates) and map
          it to the non-client code, so a title drag and an edge resize run through
          Windows' own loop. }
        pt.x := SmallInt(Word(lp and $FFFF));
        pt.y := SmallInt(Word((lp shr 16) and $FFFF));
        ScreenToClient(hwnd, @pt);
        if Assigned(FWindows[i].HitProc) then
          WndMessage := HitToHt(FWindows[i].HitProc(pt.x div FScale, pt.y div FScale,
            FWindows[i].W, FWindows[i].H, FWindows[i].HitUser))
        else
          WndMessage := HTCLIENT;
        handled := True;
      end;

    WM_GETMINMAXINFO:
      begin
        PMINMAXINFO(lp)^.ptMinTrackSize.x := PgWin32MinW * FScale;
        PMINMAXINFO(lp)^.ptMinTrackSize.y := PgWin32MinH * FScale;
        handled := True;
      end;
  end;
end;

function TWin32Host.PollEvent(out ev: TPgEvent): Boolean;
var
  msg: TMsg;
  n, k: LongInt;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  { pump the native queue (the window procedure fills the FIFO) only when the FIFO
    is empty, then hand back one event. }
  if Length(gEvents) = 0 then
    while PeekMessageW(msg, 0, 0, 0, PM_REMOVE) do begin
      TranslateMessage(msg);
      DispatchMessageW(msg);
    end;
  n := Length(gEvents);
  if n = 0 then begin
    PollEvent := False;
    exit;
  end;
  ev := gEvents[0];
  for k := 1 to n - 1 do gEvents[k - 1] := gEvents[k];
  SetLength(gEvents, n - 1);
  PollEvent := True;
end;

function TWin32Host.SaveShot(id: TPgWindowId; const path: String): Boolean;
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

{ ---- clipboard (the Win32 clipboard API) ---- }

procedure TWin32Host.ClipSet(const s: String);
var
  u: UnicodeString;
  hmem: HGLOBAL;
  dst: PWideChar;
  bytes: PtrUInt;
begin
  u := UTF8Decode(s);
  if not OpenClipboard(0) then exit;
  try
    EmptyClipboard;
    bytes := (Length(u) + 1) * SizeOf(WideChar);
    hmem := GlobalAlloc(GMEM_MOVEABLE, bytes);
    if hmem = 0 then exit;
    dst := GlobalLock(hmem);
    if dst <> nil then begin
      if Length(u) > 0 then Move(u[1], dst^, Length(u) * SizeOf(WideChar));
      dst[Length(u)] := #0;
      GlobalUnlock(hmem);
      { on success the system owns the block; do not free it. }
      if SetClipboardData(CF_UNICODETEXT, hmem) = 0 then GlobalFree(hmem);
    end else
      GlobalFree(hmem);
  finally
    CloseClipboard;
  end;
end;

function TWin32Host.ClipGet: String;
var
  hmem: HGLOBAL;
  src: PWideChar;
  u: UnicodeString;
begin
  ClipGet := '';
  if not OpenClipboard(0) then exit;
  try
    hmem := GetClipboardData(CF_UNICODETEXT);
    if hmem <> 0 then begin
      src := GlobalLock(hmem);
      if src <> nil then begin
        u := src;   { a null-terminated UTF-16 string }
        ClipGet := UTF8Encode(u);
        GlobalUnlock(hmem);
      end;
    end;
  finally
    CloseClipboard;
  end;
end;

function TWin32Host.NativeWindow(id: TPgWindowId): HWND;
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then NativeWindow := 0
  else NativeWindow := FWindows[i].Hwnd;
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

procedure TWin32Host.SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt);
begin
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
