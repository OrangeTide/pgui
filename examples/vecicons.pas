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
  Cols   = 4;          { icons per row in the catalog grid }
  CellW  = 118;
  CellH  = 70;
  IconSz = 32;
  MarginX = 16;
  HeaderH = 46;
  clBg   = TColor($FFF3EEE2);
  { surface sized to hold the whole set: Cols wide, enough rows for every icon }

var
  win:  PSDL_Window;
  ren:  PSDL_Renderer;
  face: TFontFace;
  base: TSdlCanvas;
  SurfW, SurfH: LongInt;

procedure DrawSet;
var
  i, row, col, cellX, cellY, iconX, iconY, labelW: LongInt;
  ic: PPgVecIcon;
  nm: String;
begin
  base.FillRect(Rect(0, 0, SurfW, SurfH), clBg);
  base.DrawText(MarginX, 12,
                IntToStr(PgVecCount) + ' built-in vector icons (CC0)', clBlack);
  { a catalog: every icon at one legible size with its name below, laid out in a
    fixed-column grid so the whole set reads at a glance and scales cleanly }
  for i := 0 to PgVecCount - 1 do begin
    ic := PgVecAt(i);
    row := i div Cols;
    col := i mod Cols;
    cellX := MarginX + col * CellW;
    cellY := HeaderH + row * CellH;
    iconX := cellX + (CellW - IconSz) div 2;
    iconY := cellY + 4;
    PgDrawIcon(base, ic, Rect(iconX, iconY, iconX + IconSz, iconY + IconSz),
               clBlack);
    nm := PgVecAt(i)^.Name;
    labelW := base.TextWidth(nm);
    base.DrawText(cellX + (CellW - labelW) div 2, iconY + IconSz + 4, nm,
                  clBlack);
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

  SurfW := 2 * MarginX + Cols * CellW;
  SurfH := HeaderH + ((PgVecCount + Cols - 1) div Cols) * CellH + 8;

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
