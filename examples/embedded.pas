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

{ build one embedded window: a title, a label, and a button that bumps it }
procedure MakeWindow(const title: String);
var
  w:   TWindow;
  col: TBox;
  lbl: TLabel;
  btn: TButton;
begin
  w := app.NewWindow(title, [wfClose, wfZoom, wfDrag, wfGrow], 200, 130);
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
  SDL_RenderPresent(ren);
end;

var
  fontPath: String;
  shot:  Boolean;
  e:     TSDL_Event;
  ev:    TPgEvent;
  surf:  PSDL_Surface;
  running: Boolean;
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

  MakeWindow('Window One');
  MakeWindow('Window Two');
  MakeWindow('Window Three');

  if shot then begin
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
