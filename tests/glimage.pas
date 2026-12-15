{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program glimage;

{** Render test for the GPU draw-list image path (pgdrawlist + pgbackendgl).

  It makes a core-profile GL context through SDL, records colour-image draws on a
  TDrawListCanvas, replays them with TGLBackend, reads the framebuffer, and checks
  pixels, so a run proves the second image pipeline, the ARGB upload, the tint,
  and the coverage-to-image command switch all work on real GL. Run under Xvfb
  with software GL. Exits 77 (skip) when no GL context or entry points. }

{$mode objfpc}{$H+}

uses
  ctypes, Math, SysUtils, sdl3, sdl3util,
  pgcanvas, pgdrawlist, pgbackendgl, pgopengl, pgfont, pgfontembed;

const
  SurfW = 64;
  SurfH = 64;
  cRed    = TColor($FFFF0000);
  cGreen  = TColor($FF00FF00);
  cBlue   = TColor($FF0000FF);
  cYellow = TColor($FFFFFF00);

var
  win: PSDL_Window;
  ctx: SDL_GLContext;
  gl:  TGLBackend;
  cv:  TDrawListCanvas;
  failures: LongInt = 0;
  pix: array of Byte;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

{ read the whole framebuffer back once, bottom-to-top as GL hands it over }
procedure Grab;
begin
  glFinish;
  glReadPixels(0, 0, SurfW, SurfH, GL_RGBA, GL_UNSIGNED_BYTE, @pix[0]);
end;

function PixNear(x, y, r, g, b, tol: LongInt): Boolean;
var
  idx: LongInt;
begin
  idx := ((SurfH - 1 - y) * SurfW + x) * 4;   { GL rows run bottom-to-top }
  PixNear := (Abs(LongInt(pix[idx]) - r) <= tol) and
             (Abs(LongInt(pix[idx + 1]) - g) <= tol) and
             (Abs(LongInt(pix[idx + 2]) - b) <= tol);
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

{ clear to black, then record and replay one scene through the draw-list }
procedure Begin_;
begin
  glDisable(GL_SCISSOR_TEST);
  glViewport(0, 0, SurfW, SurfH);
  glClearColor(0, 0, 0, 1);
  glClear(GL_COLOR_BUFFER_BIT);
  cv.BeginFrame(SurfW, SurfH);
end;

var
  quad, frame, solid: TImage;
  m: TNineMargins;
begin
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);
  if not SDL_Init(SDL_INIT_VIDEO) then begin
    WriteLn('SDL init failed (', SdlError, '); skipping'); Halt(77);
  end;
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 3);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
  SDL_GL_SetAttribute(SDL_GL_DOUBLEBUFFER, 1);

  win := SdlCreateWindow('PGUI gl image test', SurfW, SurfH, SDL_WINDOW_OPENGL);
  if win = nil then begin
    WriteLn('window failed (', SdlError, '); skipping'); SDL_Quit; Halt(77);
  end;
  ctx := SDL_GL_CreateContext(win);
  if ctx = nil then begin
    WriteLn('GL context failed (', SdlError, '); skipping');
    SDL_DestroyWindow(win); SDL_Quit; Halt(77);
  end;
  SDL_GL_MakeCurrent(win, ctx);
  if not PgLoadGL(@SDL_GL_GetProcAddress) then begin
    WriteLn('missing core-profile GL entry points; skipping');
    SDL_GL_DestroyContext(ctx); SDL_DestroyWindow(win); SDL_Quit; Halt(77);
  end;

  SetLength(pix, SurfW * SurfH * 4);
  gl := TGLBackend.Create;
  cv := TDrawListCanvas.Create(nil, gl);

  { a 2x2 image scaled up with nearest: each source pixel a 32x32 quadrant }
  quad := MakeQuad;
  Begin_;
  cv.DrawImage(Rect(0, 0, 64, 64), quad, Rect(0, 0, 2, 2), clWhite);
  cv.EndFrame;
  Grab;
  Check(PixNear(10, 10, 255, 0, 0, 8),    'the top-left quadrant is red');
  Check(PixNear(54, 10, 0, 255, 0, 8),    'the top-right quadrant is green');
  Check(PixNear(10, 54, 0, 0, 255, 8),    'the bottom-left quadrant is blue');
  Check(PixNear(54, 54, 255, 255, 0, 8),  'the bottom-right quadrant is yellow');

  { a white image tinted red draws red: proves the tint multiply }
  solid := TImage.Create(1, 1);
  solid.Filter := ifNearest;
  solid.Pixels[0] := clWhite;
  Begin_;
  cv.DrawImage(Rect(0, 0, 64, 64), solid, Rect(0, 0, 1, 1), cRed);
  cv.EndFrame;
  Grab;
  Check(PixNear(32, 32, 255, 0, 0, 8), 'an opaque-white image tinted red draws red');

  { a solid fill then an image then a solid fill: exercises the command switch
    between the coverage atlas and the image pipeline and back }
  frame := MakeFrame;
  m.L := 1; m.T := 1; m.R := 1; m.B := 1;
  Begin_;
  cv.FillRect(Rect(0, 0, 64, 64), cGreen);
  cv.DrawNineSlice(Rect(16, 16, 48, 48), frame, m, clWhite);
  cv.FillRect(Rect(0, 0, 64, 4), cBlue);   { a coverage draw after the image }
  cv.EndFrame;
  Grab;
  Check(PixNear(2, 30, 0, 255, 0, 8),   'the coverage fill around the image is green');
  Check(PixNear(16, 16, 255, 0, 0, 8),  'the 9-slice corner keeps the border');
  Check(PixNear(32, 32, 0, 0, 255, 8),  'the 9-slice centre stretches the interior');
  Check(PixNear(32, 2, 0, 0, 255, 8),   'the coverage fill after the image still draws');

  { free the backend before the images: TGLBackend.Destroy reads each image's
    Backend slot to delete its texture }
  cv.Free;
  gl.Free;
  quad.Free;
  frame.Free;
  solid.Free;
  SDL_GL_DestroyContext(ctx);
  SDL_DestroyWindow(win);
  SDL_Quit;

  if failures = 0 then WriteLn('all glimage checks passed')
  else WriteLn(failures, ' glimage check(s) failed');
  Halt(Ord(failures <> 0));
end.
