{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program vecicons;

{** The vector icon set, drawn at several sizes to show it scales.

  It renders every built-in icon (pgvec) in a row at a few sizes, through the SDL
  canvas, so one glance confirms the strokes look right small and large. Run it
  with `make run-vecicons`; `--shot` renders one frame to build/vecicons.bmp. }

{$mode objfpc}{$H+}

uses
  ctypes, Math, SysUtils, sdl3, sdl3util,
  pgcanvas, pgcanvassdl, pgfont, pgfontnative, pgfontfind, pgvec;

const
  SurfW = 300;
  SurfH = 400;
  clBg  = TColor($FFF3EEE2);
  Cell  = 60;          { one grid cell per icon-and-size }

var
  win:  PSDL_Window;
  ren:  PSDL_Renderer;
  face: TFontFace;
  base: TSdlCanvas;

procedure DrawSet;
var
  i, x, sz, col: LongInt;
  ic: PPgVecIcon;
  cx, cy: LongInt;
  sizes: array[0..3] of LongInt = (16, 24, 32, 48);
begin
  base.FillRect(Rect(0, 0, SurfW, SurfH), clBg);
  { a grid: one row per icon, one column per size; each icon is centered in its
    cell at that size, so the set is shown scaling with no overlap }
  for col := 0 to High(sizes) do begin
    sz := sizes[col];
    x := 20 + col * Cell;
    base.DrawText(x + (Cell - base.TextWidth(IntToStr(sz))) div 2, 8,
                  IntToStr(sz), clBlack);
    for i := 0 to PgVecCount - 1 do begin
      ic := PgVecAt(i);
      cx := x + (Cell - sz) div 2;
      cy := 24 + i * Cell + (Cell - sz) div 2;
      PgDrawIcon(base, ic, Rect(cx, cy, cx + sz, cy + sz), clBlack);
    end;
  end;
end;

var
  fontPath: String;
  shot: Boolean;
  e:    TSDL_Event;
  surf: PSDL_Surface;
  running: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);
  if not SDL_Init(SDL_INIT_VIDEO) then begin WriteLn('SDL init failed'); Halt(2); end;
  fontPath := PgFindFont('');
  if fontPath = '' then begin WriteLn('no font found'); SDL_Quit; Halt(2); end;

  win := SdlCreateWindow('PGUI vector icons', SurfW, SurfH, 0);
  ren := SdlCreateRenderer(win);
  face := TFontFace.CreateFromFile(fontPath, 13);
  base := TSdlCanvas.Create(ren, face);

  if shot then begin
    DrawSet;
    surf := SDL_RenderReadPixels(ren, nil);
    if (surf <> nil) and SDL_SaveBMP(surf, PAnsiChar('build/vecicons.bmp')) then
      WriteLn('wrote build/vecicons.bmp')
    else
      WriteLn('screenshot failed');
    if surf <> nil then SDL_DestroySurface(surf);
  end else begin
    running := True;
    while running do begin
      while SDL_PollEvent(@e) do
        if e.Etype = SDL_EVENT_QUIT then running := False;
      DrawSet;
      SDL_RenderPresent(ren);
      SDL_Delay(16);
    end;
  end;

  base.Free;
  face.Free;
  SDL_DestroyRenderer(ren);
  SDL_DestroyWindow(win);
  SDL_Quit;
end.
