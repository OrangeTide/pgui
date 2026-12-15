{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program sdlimage;

{** Render test for the SDL canvas colour-image path (TSdlCanvas.DrawImage).

  It opens a window, builds a TSdlCanvas, draws an image scaled up and a 9-slice
  frame, reads the backbuffer, and checks pixels through SDL_ReadSurfacePixel, so
  a run proves the SDL upload, tint, and 9-slice all composite on real hardware.
  Run it under Xvfb; it needs a display. Exits 77 (skip) when SDL cannot start. }

{$mode objfpc}{$H+}

uses
  Math, ctypes, sdl3, sdl3util, pgcanvas, pgfont, pgfontembed, pgcanvassdl;

const
  cRed    = TColor($FFFF0000);
  cGreen  = TColor($FF00FF00);
  cBlue   = TColor($FF0000FF);
  cYellow = TColor($FFFFFF00);

var
  win: PSDL_Window;
  ren: PSDL_Renderer;
  canvas: TSdlCanvas;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

{ true when the backbuffer pixel at (x, y) is within tol of (r, g, b) }
function PixNear(x, y, r, g, b, tol: LongInt): Boolean;
var
  surf: PSDL_Surface;
  pr, pg, pb, pa: cuint8;
  ok: Boolean;
begin
  PixNear := False;
  surf := SDL_RenderReadPixels(ren, nil);
  if surf = nil then exit;
  ok := SDL_ReadSurfacePixel(surf, x, y, @pr, @pg, @pb, @pa);
  SDL_DestroySurface(surf);
  if not ok then exit;
  PixNear := (Abs(LongInt(pr) - r) <= tol) and
             (Abs(LongInt(pg) - g) <= tol) and
             (Abs(LongInt(pb) - b) <= tol);
end;

function MakeQuad: TImage;
begin
  MakeQuad := TImage.Create(2, 2);
  MakeQuad.Filter := ifNearest;
  MakeQuad.Pixels[0] := cRed;    MakeQuad.Pixels[1] := cGreen;
  MakeQuad.Pixels[2] := cBlue;   MakeQuad.Pixels[3] := cYellow;
end;

function MakeFrame: TImage;
var
  x, y: LongInt;
begin
  MakeFrame := TImage.Create(4, 4);
  MakeFrame.Filter := ifNearest;
  for y := 0 to 3 do
    for x := 0 to 3 do
      if (x = 0) or (x = 3) or (y = 0) or (y = 3) then
        MakeFrame.Pixels[y * 4 + x] := cRed
      else
        MakeFrame.Pixels[y * 4 + x] := cBlue;
end;

var
  quad, frame, solid: TImage;
  m: TNineMargins;
begin
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);

  if not SDL_Init(SDL_INIT_VIDEO) then begin
    WriteLn('SDL_Init(VIDEO) failed (', SdlError, '); skipping');
    Halt(77);
  end;
  win := SdlCreateWindow('PGUI image test', 64, 64, 0);
  if win = nil then begin
    WriteLn('create window failed (', SdlError, '); skipping');
    SDL_Quit;
    Halt(77);
  end;
  ren := SdlCreateRenderer(win);
  if ren = nil then begin
    WriteLn('create renderer failed (', SdlError, '); skipping');
    SDL_DestroyWindow(win);
    SDL_Quit;
    Halt(77);
  end;

  canvas := TSdlCanvas.Create(ren, nil);

  { a 2x2 image scaled up with nearest: each source pixel a 20x20 quadrant }
  quad := MakeQuad;
  SDL_SetRenderDrawColor(ren, 0, 0, 0, $FF);
  SDL_RenderClear(ren);
  canvas.DrawImage(Rect(0, 0, 40, 40), quad, Rect(0, 0, 2, 2), clWhite);
  Check(PixNear(5, 5, 255, 0, 0, 8),    'the top-left quadrant is red');
  Check(PixNear(35, 5, 0, 255, 0, 8),   'the top-right quadrant is green');
  Check(PixNear(5, 35, 0, 0, 255, 8),   'the bottom-left quadrant is blue');
  Check(PixNear(35, 35, 255, 255, 0, 8),'the bottom-right quadrant is yellow');

  { a white image tinted red draws red }
  solid := TImage.Create(1, 1);
  solid.Filter := ifNearest;
  solid.Pixels[0] := clWhite;
  SDL_SetRenderDrawColor(ren, 0, 0, 0, $FF);
  SDL_RenderClear(ren);
  canvas.DrawImage(Rect(0, 0, 40, 40), solid, Rect(0, 0, 1, 1), cRed);
  Check(PixNear(20, 20, 255, 0, 0, 8), 'an opaque-white image tinted red draws red');

  { a 9-slice frame: corners and edges red, centre blue }
  frame := MakeFrame;
  m.L := 1; m.T := 1; m.R := 1; m.B := 1;
  SDL_SetRenderDrawColor(ren, 0, 0, 0, $FF);
  SDL_RenderClear(ren);
  canvas.DrawNineSlice(Rect(0, 0, 40, 40), frame, m, clWhite);
  Check(PixNear(0, 0, 255, 0, 0, 8),   'the 9-slice corner keeps the border');
  Check(PixNear(20, 0, 255, 0, 0, 8),  'the 9-slice top edge stretches the border');
  Check(PixNear(20, 20, 0, 0, 255, 8), 'the 9-slice centre stretches the interior');

  SDL_RenderPresent(ren);

  { free the canvas before the images: its destructor reads each image's Backend
    slot to destroy the texture it built }
  canvas.Free;
  quad.Free;
  frame.Free;
  solid.Free;
  SDL_DestroyRenderer(ren);
  SDL_DestroyWindow(win);
  SDL_Quit;

  if failures = 0 then WriteLn('all sdlimage checks passed')
  else WriteLn(failures, ' sdlimage check(s) failed');
  Halt(Ord(failures <> 0));
end.
