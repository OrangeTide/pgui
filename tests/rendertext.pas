{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program rendertext;

{** Render test for the SDL canvas and the FreeType font path.

  It opens a window, builds a TSdlCanvas over the renderer, draws rectangles and
  antialiased text, and saves the result to build/rendertext.bmp. It also prints
  the face metrics, so a run proves the FreeType glue, the font binding, and the
  canvas compositing all work. Run it under Xvfb; it needs a display to create
  the renderer. }

{$mode objfpc}{$H+}

uses
  Math, ctypes, sdl3, sdl3util, pgcanvas, pgfont, pgfontnative, pgcanvassdl;

var
  fontPath, outPath: String;
  win: PSDL_Window;
  ren: PSDL_Renderer;
  face: TFontFace;
  canvas: TSdlCanvas;
  surf: PSDL_Surface;
begin
  if ParamCount >= 1 then fontPath := ParamStr(1)
  else fontPath := 'assets/fonts/DejaVuSans.ttf';
  outPath := 'build/rendertext.bmp';

  { SDL and graphics drivers do FP operations that FPC would otherwise trap.
    Mask the FPU exceptions. This belongs in the native backend init. }
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);

  if not SDL_Init(SDL_INIT_VIDEO) then begin
    WriteLn('SDL_Init(VIDEO) failed: ', SdlError);
    Halt(2);
  end;

  win := SdlCreateWindow('PGUI text test', 360, 140, 0);
  if win = nil then begin
    WriteLn('create window failed: ', SdlError);
    Halt(2);
  end;
  ren := SdlCreateRenderer(win);
  if ren = nil then begin
    WriteLn('create renderer failed: ', SdlError);
    Halt(2);
  end;

  face := TFontFace.CreateFromFile(fontPath, 18);
  if not face.IsValid then begin
    WriteLn('font load failed: ', fontPath);
    Halt(3);
  end;
  WriteLn('face ascent=', face.Ascent, ' descent=', face.Descent,
          ' lineheight=', face.LineHeight);

  canvas := TSdlCanvas.Create(ren, face);
  WriteLn('TextWidth("Hello, PGUI") = ', canvas.TextWidth('Hello, PGUI'),
          '  TextHeight = ', canvas.TextHeight);

  { background }
  SDL_SetRenderDrawColor(ren, $C8, $C8, $C8, $FF);
  SDL_RenderClear(ren);

  { a white panel with a black frame, then two lines of text }
  canvas.FillRect(Rect(10, 10, 350, 70), clWhite);
  canvas.FrameRect(Rect(10, 10, 350, 70), clBlack);
  canvas.DrawText(20, 18, 'Hello, PGUI  0123 AVWgy', clBlack);
  canvas.DrawText(20, 42, 'The quick brown fox.', clDkGray);
  canvas.FillRect(Rect(10, 85, 350, 110), clDkGray);
  canvas.DrawText(20, 88, 'light text on a dark bar', clWhite);

  { grab the backbuffer before presenting }
  surf := SDL_RenderReadPixels(ren, nil);
  if surf <> nil then begin
    if SDL_SaveBMP(surf, PAnsiChar(outPath)) then
      WriteLn('wrote ', outPath)
    else
      WriteLn('SDL_SaveBMP failed: ', SdlError);
    SDL_DestroySurface(surf);
  end else
    WriteLn('SDL_RenderReadPixels failed: ', SdlError);

  SDL_RenderPresent(ren);

  canvas.Free;
  face.Free;
  SDL_DestroyRenderer(ren);
  SDL_DestroyWindow(win);
  SDL_Quit;
  WriteLn('ok');
end.
