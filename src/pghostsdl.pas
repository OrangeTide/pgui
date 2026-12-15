{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pghostsdl;

{** The native window host: TWindowHost over SDL3.

  Each PGUI window is a real, borderless OS window with its own renderer and
  canvas. PGUI draws the chrome itself, and drag-move and resize run through the
  SDL hit test, which lets the OS perform the move or resize on a window that has
  no decoration of its own. The host owns one shared font face, since the host
  backend owns the font scheme, and every window's canvas draws its text through
  that face.

  A window draws into a render-target texture, not straight into the back buffer;
  Present blits that texture to the back buffer and shows it. This keeps a
  headless screenshot valid on every backend: a back buffer read after Present is
  undefined on Metal and Direct3D, while the texture persists.

  The window id a caller holds is the SDL window id, so an incoming SDL event
  maps straight back to the PGUI window it targets. }

{$mode objfpc}{$H+}

interface

uses
  ctypes, sdl3, sdl3util, pgcanvas, pgfont, pgcanvassdl, pghost, pgfontfind, pgclip,
  pgrolefont;

type
  TSdlWindowRec = record
    Id:      TPgWindowId;      { equals the SDL window id }
    Win:     PSDL_Window;
    Ren:     PSDL_Renderer;
    Tex:     PSDL_Texture;     { the render target a frame is drawn into }
    Canvas:  TSdlCanvas;
    W, H:    LongInt;
    HitProc: TPgHitTest;
    HitUser: Pointer;
    InUse:   Boolean;
  end;

  TSdlHost = class(TWindowHost)
  private
    FReady: Boolean;
    FLastError: String;
    FFace:  TFontFace;
    FRoles: TRoleFontSet;
    FWindows: array of TSdlWindowRec;
    function IndexById(id: TPgWindowId): LongInt;
    function IndexBySdl(win: PSDL_Window): LongInt;
    function Add(const rec: TSdlWindowRec): LongInt;
    procedure MakeTargetTex(i: LongInt);
    function Translate(const e: TSDL_Event; out ev: TPgEvent): Boolean;
  public
    {** start SDL, mask the FPU exceptions SDL would otherwise trap, and open the
      shared font face. Check Ready before opening windows. }
    constructor Create(const fontPath: String; fontSize: LongInt); overload;
    {** as above, but find a default font through PgFindFont, so a caller needs
      no font path. Ready is False if no usable font turns up. }
    constructor Create(fontSize: LongInt); overload;
    destructor Destroy; override;
    property Ready: Boolean read FReady;
    {** why the last init or OpenWindow failed, from SDL. Empty when nothing has
      failed. On a display with no TrueColor visual (a legacy 8-bit framebuffer,
      say) SDL cannot make a window or renderer, and this carries that reason. }
    property LastError: String read FLastError;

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

    {** save a window's current frame to a BMP file, for tests and headless
      capture. Reads the render-target texture the frame was drawn into, so the
      result is valid even after Present. Returns False on an unknown id or a
      write failure. }
    function SaveShot(id: TPgWindowId; const path: String): Boolean;
  end;

implementation

uses
  Math;

{ ---- the hit-test bridge ---- }

function HitToSdl(k: TPgHitKind): cint;
begin
  case k of
    phDrag:      HitToSdl := SDL_HITTEST_DRAGGABLE;
    phResizeTL:  HitToSdl := SDL_HITTEST_RESIZE_TOPLEFT;
    phResizeT:   HitToSdl := SDL_HITTEST_RESIZE_TOP;
    phResizeTR:  HitToSdl := SDL_HITTEST_RESIZE_TOPRIGHT;
    phResizeR:   HitToSdl := SDL_HITTEST_RESIZE_RIGHT;
    phResizeBR:  HitToSdl := SDL_HITTEST_RESIZE_BOTTOMRIGHT;
    phResizeB:   HitToSdl := SDL_HITTEST_RESIZE_BOTTOM;
    phResizeBL:  HitToSdl := SDL_HITTEST_RESIZE_BOTTOMLEFT;
    phResizeL:   HitToSdl := SDL_HITTEST_RESIZE_LEFT;
  else
    HitToSdl := SDL_HITTEST_NORMAL;
  end;
end;

{ SDL calls this for every pointer move over a hit-tested window. It finds the
  window and hands the point to that window's chrome hit test. A plain function
  in this unit, so it reaches the host's private window list. }
function HostHitTrampoline(win: PSDL_Window; const area: PSDL_Point;
  data: Pointer): cint; cdecl;
var
  host: TSdlHost;
  i: LongInt;
begin
  HostHitTrampoline := SDL_HITTEST_NORMAL;
  host := TSdlHost(data);
  if host = nil then exit;
  i := host.IndexBySdl(win);
  if (i < 0) or (host.FWindows[i].HitProc = nil) then exit;
  HostHitTrampoline := HitToSdl(host.FWindows[i].HitProc(
    area^.X, area^.Y, host.FWindows[i].W, host.FWindows[i].H,
    host.FWindows[i].HitUser));
end;

{ ---- lifetime ---- }

{ ---- clipboard hooks, wired into the pgclip seam at start-up ---- }

function SdlClipGet: String;
var
  p: PAnsiChar;
begin
  SdlClipGet := '';
  p := SDL_GetClipboardText;    { a fresh allocation, even when empty }
  if p <> nil then begin
    SdlClipGet := String(p);
    SDL_free(p);
  end;
end;

procedure SdlClipSet(const s: String);
begin
  SDL_SetClipboardText(PAnsiChar(s));
end;

constructor TSdlHost.Create(const fontPath: String; fontSize: LongInt);
begin
  inherited Create;
  { SDL and the graphics drivers do floating point that FPC would otherwise
    trap, so mask the FPU exceptions before SDL runs. }
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);
  FReady := SDL_Init(SDL_INIT_VIDEO);
  if not FReady then FLastError := 'SDL_Init failed: ' + SdlError;
  FRoles := TRoleFontSet.Create;
  FFace := PgOpenFace(fontPath, fontSize);
  if FReady and not ((FFace <> nil) and FFace.IsValid) then begin
    FReady := False;
    FLastError := 'could not open a font (tried ' + fontPath + ')';
  end;
  { route the widget clipboard through SDL }
  PgClipGetHook := @SdlClipGet;
  PgClipSetHook := @SdlClipSet;
end;

constructor TSdlHost.Create(fontSize: LongInt);
begin
  { PgFindFont returns '' when no font file is on disk; the explicit ctor then
    falls back through PgOpenFace to the compiled-in font, so text still shows. }
  Create(PgFindFont(''), fontSize);
end;

destructor TSdlHost.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then begin
      FWindows[i].Canvas.Free;
      if FWindows[i].Tex <> nil then SDL_DestroyTexture(FWindows[i].Tex);
      SDL_DestroyRenderer(FWindows[i].Ren);
      SDL_DestroyWindow(FWindows[i].Win);
      FWindows[i].InUse := False;
    end;
  FFace.Free;
  FRoles.Free;
  if FReady then SDL_Quit;
  inherited Destroy;
end;

procedure TSdlHost.SetRoleFont(role: TFontRole; const fontPath: String; fontSize: LongInt);
begin
  FRoles.SetRole(role, fontPath, fontSize);
end;

{ ---- the window list ---- }

function TSdlHost.IndexById(id: TPgWindowId): LongInt;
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

function TSdlHost.IndexBySdl(win: PSDL_Window): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse and (FWindows[i].Win = win) then begin
      IndexBySdl := i;
      exit;
    end;
  IndexBySdl := -1;
end;

function TSdlHost.Add(const rec: TSdlWindowRec): LongInt;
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

{ Give a window a render-target texture sized to the renderer's output and point
  the renderer at it, so every frame is drawn into the texture rather than the
  window's back buffer. Present blits the texture to the back buffer. This keeps a
  SaveShot read-back valid after Present: a back buffer is undefined once it has
  been presented on some backends (Metal, D3D), while the texture persists. It
  also sidesteps the one-frame viewport lag a back-buffer read would see after a
  resize, since the texture is sized explicitly. Called at open and on each
  resize; the old texture, if any, is dropped first. }
procedure TSdlHost.MakeTargetTex(i: LongInt);
var
  pw, ph: cint;
begin
  if FWindows[i].Tex <> nil then begin
    SDL_SetRenderTarget(FWindows[i].Ren, nil);
    SDL_DestroyTexture(FWindows[i].Tex);
    FWindows[i].Tex := nil;
  end;
  if not SDL_GetCurrentRenderOutputSize(FWindows[i].Ren, @pw, @ph) then begin
    pw := FWindows[i].W;
    ph := FWindows[i].H;
  end;
  if (pw <= 0) or (ph <= 0) then exit;
  FWindows[i].Tex := SDL_CreateTexture(FWindows[i].Ren,
    SDL_PIXELFORMAT_RGBA8888, SDL_TEXTUREACCESS_TARGET, pw, ph);
  SDL_SetRenderTarget(FWindows[i].Ren, FWindows[i].Tex);
end;

{ ---- windows ---- }

function TSdlHost.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
var
  rec: TSdlWindowRec;
  idx: LongInt;
begin
  OpenWindow := 0;
  if not FReady then exit;
  FillChar(rec, SizeOf(rec), 0);
  rec.Win := SdlCreateWindow(title, w, h,
    SDL_WINDOW_BORDERLESS or SDL_WINDOW_RESIZABLE);
  if rec.Win = nil then begin
    FLastError := 'could not create a window: ' + SdlError;
    exit;
  end;
  rec.Ren := SdlCreateRenderer(rec.Win);
  if rec.Ren = nil then begin
    FLastError := 'could not create a renderer: ' + SdlError;
    SDL_DestroyWindow(rec.Win);
    exit;
  end;
  rec.Canvas := TSdlCanvas.Create(rec.Ren, FFace);
  FRoles.Apply(rec.Canvas);
  rec.Id := SDL_GetWindowID(rec.Win);
  rec.W := w;
  rec.H := h;
  rec.InUse := True;
  idx := Add(rec);
  MakeTargetTex(idx);
  SDL_SetWindowHitTest(rec.Win, @HostHitTrampoline, Pointer(Self));
  { let the window deliver peTextInput events for the text widgets }
  SDL_StartTextInput(rec.Win);
  OpenWindow := rec.Id;
end;

procedure TSdlHost.CloseWindow(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  FWindows[i].Canvas.Free;
  if FWindows[i].Tex <> nil then SDL_DestroyTexture(FWindows[i].Tex);
  SDL_DestroyRenderer(FWindows[i].Ren);
  SDL_DestroyWindow(FWindows[i].Win);
  FWindows[i].InUse := False;
  FWindows[i].Win := nil;
  FWindows[i].Ren := nil;
  FWindows[i].Tex := nil;
  FWindows[i].Canvas := nil;
end;

function TSdlHost.CanvasOf(id: TPgWindowId): TCanvas;
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then CanvasOf := nil
  else CanvasOf := FWindows[i].Canvas;
end;

procedure TSdlHost.SetTitle(id: TPgWindowId; const title: String);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i >= 0 then SdlSetWindowTitle(FWindows[i].Win, title);
end;

procedure TSdlHost.GetWindowSize(id: TPgWindowId; out w, h: LongInt);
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

procedure TSdlHost.SetWindowSize(id: TPgWindowId; w, h: LongInt);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  SDL_SetWindowSize(FWindows[i].Win, w, h);
  FWindows[i].W := w;
  FWindows[i].H := h;
end;

procedure TSdlHost.SetWindowPosition(id: TPgWindowId; x, y: LongInt);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i >= 0 then SDL_SetWindowPosition(FWindows[i].Win, x, y);
end;

procedure TSdlHost.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  FWindows[i].HitProc := proc;
  FWindows[i].HitUser := user;
end;

procedure TSdlHost.Present(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexById(id);
  if i < 0 then exit;
  { blit the target texture to the back buffer, present it, then re-select the
    texture so drawing and a later SaveShot still target it. }
  SDL_SetRenderTarget(FWindows[i].Ren, nil);
  SDL_RenderClear(FWindows[i].Ren);
  SDL_RenderTexture(FWindows[i].Ren, FWindows[i].Tex, nil, nil);
  SDL_RenderPresent(FWindows[i].Ren);
  SDL_SetRenderTarget(FWindows[i].Ren, FWindows[i].Tex);
end;

function TSdlHost.WindowCount: LongInt;
var
  i, n: LongInt;
begin
  n := 0;
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then Inc(n);
  WindowCount := n;
end;

{ ---- events ---- }

function TSdlHost.Translate(const e: TSDL_Event; out ev: TPgEvent): Boolean;
var
  i: LongInt;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  Translate := True;
  case e.Etype of
    SDL_EVENT_QUIT:
      ev.Kind := peQuit;
    SDL_EVENT_WINDOW_RESIZED:
      begin
        ev.Kind := peWindowResized;
        ev.Window := e.Window.WindowID;
        ev.W := e.Window.Data1;
        ev.H := e.Window.Data2;
        i := IndexById(ev.Window);
        if i >= 0 then begin
          FWindows[i].W := ev.W;
          FWindows[i].H := ev.H;
          { resize the target texture to the new output size before the app
            repaints into it }
          MakeTargetTex(i);
        end;
      end;
    SDL_EVENT_WINDOW_EXPOSED:
      begin ev.Kind := peWindowExpose; ev.Window := e.Window.WindowID; end;
    SDL_EVENT_WINDOW_CLOSE_REQUESTED:
      begin ev.Kind := peWindowClose; ev.Window := e.Window.WindowID; end;
    SDL_EVENT_WINDOW_FOCUS_GAINED:
      begin ev.Kind := peWindowFocus; ev.Window := e.Window.WindowID; end;
    SDL_EVENT_WINDOW_FOCUS_LOST:
      begin ev.Kind := peWindowBlur; ev.Window := e.Window.WindowID; end;
    SDL_EVENT_KEY_DOWN:
      begin
        ev.Kind := peKeyDown; ev.Window := e.Key.WindowID;
        ev.Key := e.Key.Scancode;
        ev.Shift := (e.Key.Mods and SDL_KMOD_SHIFT) <> 0;
        ev.Ctrl := (e.Key.Mods and SDL_KMOD_CTRL) <> 0;
      end;
    SDL_EVENT_KEY_UP:
      begin
        ev.Kind := peKeyUp; ev.Window := e.Key.WindowID;
        ev.Key := e.Key.Scancode;
        ev.Shift := (e.Key.Mods and SDL_KMOD_SHIFT) <> 0;
        ev.Ctrl := (e.Key.Mods and SDL_KMOD_CTRL) <> 0;
      end;
    SDL_EVENT_TEXT_INPUT:
      begin
        ev.Kind := peTextInput; ev.Window := e.Text.WindowID;
        if e.Text.Text <> nil then ev.Text := e.Text.Text;
      end;
    SDL_EVENT_MOUSE_MOTION:
      begin
        ev.Kind := peMouseMove; ev.Window := e.Motion.WindowID;
        ev.X := Round(e.Motion.X); ev.Y := Round(e.Motion.Y);
      end;
    SDL_EVENT_MOUSE_BUTTON_DOWN, SDL_EVENT_MOUSE_BUTTON_UP:
      begin
        if e.Etype = SDL_EVENT_MOUSE_BUTTON_DOWN then ev.Kind := peMouseDown
        else ev.Kind := peMouseUp;
        ev.Window := e.Button.WindowID;
        ev.X := Round(e.Button.X); ev.Y := Round(e.Button.Y);
        case e.Button.Button of
          SDL_BUTTON_MIDDLE: ev.Button := 1;
          SDL_BUTTON_RIGHT:  ev.Button := 2;
        else
          ev.Button := 0;
        end;
      end;
    SDL_EVENT_MOUSE_WHEEL:
      begin
        ev.Kind := peMouseWheel; ev.Window := e.Wheel.WindowID;
        ev.Wheel := Round(e.Wheel.Y);
      end;
  else
    Translate := False;
  end;
end;

function TSdlHost.SaveShot(id: TPgWindowId; const path: String): Boolean;
var
  i: LongInt;
  surf: PSDL_Surface;
begin
  SaveShot := False;
  i := IndexById(id);
  if i < 0 then exit;
  surf := SDL_RenderReadPixels(FWindows[i].Ren, nil);
  if surf = nil then exit;
  SaveShot := SDL_SaveBMP(surf, PAnsiChar(path));
  SDL_DestroySurface(surf);
end;

function TSdlHost.PollEvent(out ev: TPgEvent): Boolean;
var
  e: TSDL_Event;
begin
  FillChar(ev, SizeOf(ev), 0);
  ev.Text := '';
  while SDL_PollEvent(@e) do
    if Translate(e, ev) then begin
      PollEvent := True;
      exit;
    end;
  PollEvent := False;
end;

end.
