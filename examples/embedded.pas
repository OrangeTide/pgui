{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program embedded;

{** The embedded backend: several PGUI windows inside one surface a game owns.

  Unlike the other examples, this one opens its own SDL window and drives its own
  loop, the way a game would. It builds a TSdlCanvas over that one renderer, with
  an stb_truetype face (pgfontembed, no FreeType), and hands the canvas to a
  TEmbeddedHost. From there TApp is the same shell the native examples use: the
  PGUI windows stack, raise on a click, drag by their title bars, and resize by
  their grips, all inside the one surface, managed by pgwm rather than the OS.

  Each frame clears the desktop, composites the windows in the manager's z-order,
  and presents. SDL input is translated to surface events and pushed to the host,
  which routes them through the window manager. Run it with `make run-embedded`;
  `make run-embedded ARGS=--shot` renders one frame to build/embedded.bmp. }

{$mode objfpc}{$H+}

uses
  ctypes, Math, SysUtils, sdl3, sdl3util,
  pgcanvas, pgcanvassdl, pgfont, pgfontembed, pgfontfind,
  pghost, pgwm, pghostembed, pgtheme, pgui, pgapp;

const
  SurfW = 640;
  SurfH = 480;
  clDesktop = TColor($FF5C6B7A);   { a muted slate, the game's backdrop }

var
  win:   PSDL_Window;
  ren:   PSDL_Renderer;
  face:  TFontFace;
  base:  TSdlCanvas;
  host:  TEmbeddedHost;
  theme: TTheme;
  app:   TApp;
  counter: LongInt = 0;

{ bump a counter shown in a window's label }
procedure OnBump(sender: TWidget);
var
  lbl: TLabel;
begin
  if (sender = nil) or (sender.Data = nil) then exit;
  lbl := TLabel(sender.Data);
  Inc(counter);
  lbl.Caption := 'Clicks: ' + IntToStr(counter);
  { no explicit Invalidate: the loop recomposites the whole surface each frame. }
end;

{ build one embedded window: a title, a label, and a button that bumps it. The
  flags give it the full set of chrome boxes: close, zoom, iconify, collapse. }
function MakeWindow(const title: String): TWindow;
var
  w:   TWindow;
  col: TBox;
  lbl: TLabel;
  btn: TButton;
begin
  w := app.NewWindow(title,
    [wfClose, wfZoom, wfDrag, wfGrow, wfMinimize], 220, 140);
  MakeWindow := w;
  if w = nil then exit;
  col := TBox.Create(w.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 16;
  col.Gap := 12;
  col.Align := baCenter;
  lbl := TLabel.Create(col, 'Clicks: ' + IntToStr(counter), 0, 0);
  btn := TButton.Create(col, 'Bump', 0, 0, 80, 30);
  btn.SetPreferred(80, 30);
  btn.Data := lbl;              { the callback finds its label here }
  btn.OnClick := @OnBump;
end;

{ a window of instructions, so a visitor knows what to try }
procedure MakeHelpWindow;
var
  w:   TWindow;
  col: TBox;
begin
  w := app.NewWindow('Try me', [wfClose, wfDrag, wfMinimize], 240, 150);
  if w = nil then exit;
  col := TBox.Create(w.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 12;
  col.Gap := 4;
  TLabel.Create(col, 'Title boxes: iconify, collapse,', 0, 0);
  TLabel.Create(col, 'zoom (maximize), close.', 0, 0);
  TLabel.Create(col, 'Drag to a screen edge to snap.', 0, 0);
  TLabel.Create(col, 'Ctrl+Tab cycles the windows.', 0, 0);
  TLabel.Create(col, 'Click a bottom icon to restore.', 0, 0);
end;

{ click a chrome box (by its theme rect) to drive the shot deterministically }
procedure ClickBox(id: TPgWindowId; const box: TRect);
var
  b: TRect;
  cx, cy: LongInt;
  ev: TPgEvent;
begin
  if (RectW(box) = 0) or not host.Wm.GetBounds(id, b) then exit;
  cx := b.Left + (box.Left + box.Right) div 2;
  cy := b.Top + (box.Top + box.Bottom) div 2;
  ev := Default(TPgEvent); ev.Kind := peMouseDown; ev.X := cx; ev.Y := cy;
  host.PushEvent(ev);
  ev.Kind := peMouseUp;
  host.PushEvent(ev);
  app.Pump;
end;

function ChromeOf(w: TWindow; id: TPgWindowId): TWindowChrome;
var
  b: TRect;
begin
  ChromeOf := Default(TWindowChrome);
  if host.Wm.GetBounds(id, b) then begin
    ChromeOf.W := RectW(b); ChromeOf.H := RectH(b);
  end;
  ChromeOf.Flags := w.Flags; ChromeOf.Active := True;
end;

{ map one SDL event to a surface-level PGUI event; False for events we ignore }
function Translate(const e: TSDL_Event; out ev: TPgEvent): Boolean;
begin
  ev := Default(TPgEvent);
  Translate := True;
  case e.Etype of
    SDL_EVENT_QUIT:
      ev.Kind := peQuit;
    SDL_EVENT_MOUSE_MOTION:
      begin
        ev.Kind := peMouseMove;
        ev.X := Round(e.Motion.X); ev.Y := Round(e.Motion.Y);
      end;
    SDL_EVENT_MOUSE_BUTTON_DOWN, SDL_EVENT_MOUSE_BUTTON_UP:
      begin
        if e.Etype = SDL_EVENT_MOUSE_BUTTON_DOWN then ev.Kind := peMouseDown
        else ev.Kind := peMouseUp;
        ev.X := Round(e.Button.X); ev.Y := Round(e.Button.Y);
        case e.Button.Button of
          SDL_BUTTON_MIDDLE: ev.Button := 1;
          SDL_BUTTON_RIGHT:  ev.Button := 2;
        else
          ev.Button := 0;
        end;
      end;
    SDL_EVENT_MOUSE_WHEEL:
      begin ev.Kind := peMouseWheel; ev.Wheel := Round(e.Wheel.Y); end;
    SDL_EVENT_KEY_DOWN, SDL_EVENT_KEY_UP:
      begin
        if e.Etype = SDL_EVENT_KEY_DOWN then ev.Kind := peKeyDown
        else ev.Kind := peKeyUp;
        ev.Key := e.Key.Scancode;
        ev.Shift := (e.Key.Mods and SDL_KMOD_SHIFT) <> 0;
        ev.Ctrl := (e.Key.Mods and SDL_KMOD_CTRL) <> 0;
      end;
  else
    Translate := False;
  end;
end;

procedure Composite;
begin
  { the game owns the surface: clear the desktop, then let the shell paint the
    windows back-to-front through the host's paint order. }
  base.FillRect(Rect(0, 0, SurfW, SurfH), clDesktop);
  app.PaintAll;
  host.DrawDecorations(theme);   { the focus ring, icon strip, and snap preview }
  SDL_RenderPresent(ren);
end;

var
  fontPath: String;
  shot:  Boolean;
  e:     TSDL_Event;
  ev:    TPgEvent;
  surf:  PSDL_Surface;
  running: Boolean;
  w1, w2, w3: TWindow;
  id1, id2, id3: TPgWindowId;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);
  if not SDL_Init(SDL_INIT_VIDEO) then begin
    WriteLn('SDL init failed'); Halt(2);
  end;
  fontPath := PgFindFont('');
  if fontPath = '' then begin
    WriteLn('no font found'); SDL_Quit; Halt(2);
  end;

  win := SdlCreateWindow('PGUI embedded', SurfW, SurfH, 0);
  if win = nil then begin WriteLn('window failed'); SDL_Quit; Halt(2); end;
  ren := SdlCreateRenderer(win);
  if ren = nil then begin WriteLn('renderer failed'); SDL_Quit; Halt(2); end;

  face := TFontFace.CreateFromFile(fontPath, 15);
  base := TSdlCanvas.Create(ren, face);
  host := TEmbeddedHost.Create(base, SurfW, SurfH);
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);

  MakeHelpWindow;
  w1 := MakeWindow('Window One');
  w2 := MakeWindow('Window Two');
  w3 := MakeWindow('Window Three');
  id1 := app.HostId(w1);
  id2 := app.HostId(w2);
  id3 := app.HostId(w3);
  host.SetWindowPosition(id1, 40, 40);
  host.SetWindowPosition(id2, 300, 70);
  host.SetWindowPosition(id3, 150, 180);

  if shot then begin
    { stage a frame that shows the features at once: one window iconified to the
      strip, and the focus ring and active title bar on another. Click Window
      One's title bar (a drag area, not a box) to raise and focus it; the click
      goes through the manager so only that window shows the active look. }
    ClickBox(id2, theme.IconifyBoxRect(ChromeOf(w2, id2)));
    ClickBox(id1, Rect(48, 6, 72, 18));
    Composite;
    surf := SDL_RenderReadPixels(ren, nil);
    if (surf <> nil) and SDL_SaveBMP(surf, PAnsiChar('build/embedded.bmp')) then
      WriteLn('wrote build/embedded.bmp')
    else
      WriteLn('screenshot failed');
    if surf <> nil then SDL_DestroySurface(surf);
  end else begin
    running := True;
    while running and (app.WindowCount > 0) do begin
      while SDL_PollEvent(@e) do
        if Translate(e, ev) then begin
          if ev.Kind = peQuit then running := False
          else host.PushEvent(ev);
        end;
      app.Pump;              { drain the pushed events into the widgets }
      Composite;             { recomposite the whole surface this frame }
      SDL_Delay(16);
    end;
  end;

  app.Free;
  theme.Free;
  host.Free;
  base.Free;
  face.Free;
  SDL_DestroyRenderer(ren);
  SDL_DestroyWindow(win);
  SDL_Quit;
end.
