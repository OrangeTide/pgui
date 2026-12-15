{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgimage;

{** Runtime PNG loading into a TImage.

  A sprite theme ships its look as PNG files. This unit decodes one into the
  pgcanvas.TImage the canvas draws, through the stb_image glue (pgimage_stb.c),
  so a program that names this unit can load a theme's PNG folder with no extra
  library. The glue returns packed 0xAARRGGBB pixels, the same layout a TImage
  holds, so loading is a decode and a copy.

  Naming this unit is what links the PNG decoder, the way naming pgfontembed
  links the stb_truetype glue. A program that builds its images from raw RGBA
  buffers instead needs neither this unit nor the decoder. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas;

{** Load a PNG file into a new TImage, or nil if the file cannot be read or
  decoded. The caller owns the image and frees it. }
function PgLoadPng(const path: String): TImage;

{** Decode a PNG already in memory (len bytes at buf) into a new TImage, or nil
  on failure. The caller owns the image and frees it. }
function PgLoadPngFromMemory(const buf; len: LongInt): TImage;

implementation

uses
  SysUtils, Classes, Math, ctypes;

function pgimage_load_png_mem(data: Pointer; len: cint;
  w, h: pcint): PLongWord; cdecl; external;
procedure pgimage_free(pixels: PLongWord); cdecl; external;

{ The glue object is built into the object search path (-Fo) by the Makefile. It
  is self-contained but for the C runtime. }
{$L pgimage_stb.o}
{$IFDEF UNIX}
{$LINKLIB c}
{$ENDIF}
{$IFDEF WINDOWS}
{$LINKLIB mingw32}
{$LINKLIB gcc}
{$LINKLIB mingwex}
{$LINKLIB msvcrt}
{$LINKLIB kernel32}
{$ENDIF}

function PgLoadPngFromMemory(const buf; len: LongInt): TImage;
var
  w, h: cint;
  px: PLongWord;
  img: TImage;
begin
  PgLoadPngFromMemory := nil;
  if len <= 0 then exit;
  px := pgimage_load_png_mem(@buf, len, @w, @h);
  if px = nil then exit;
  if (w <= 0) or (h <= 0) then begin
    pgimage_free(px);
    exit;
  end;
  img := TImage.Create(w, h);
  Move(px^, img.Pixels[0], LongInt(w) * LongInt(h) * SizeOf(LongWord));
  pgimage_free(px);
  PgLoadPngFromMemory := img;
end;

function PgLoadPng(const path: String): TImage;
var
  fs: TFileStream;
  buf: array of Byte;
  n: LongInt;
begin
  PgLoadPng := nil;
  if not FileExists(path) then exit;
  fs := nil;
  try
    fs := TFileStream.Create(path, fmOpenRead or fmShareDenyNone);
    n := fs.Size;
    if n > 0 then begin
      SetLength(buf, n);
      fs.ReadBuffer(buf[0], n);
      PgLoadPng := PgLoadPngFromMemory(buf[0], n);
    end;
  except
    PgLoadPng := nil;
  end;
  if fs <> nil then fs.Free;
end;

initialization
  { stb_image's PNG path is integer-only, but FPC leaves the FPU set to trap FP
    exceptions by default, and stb float code elsewhere has aborted on
    macOS/AArch64 before. Mask the same exceptions the font glue and the SDL host
    mask, so linking this unit stays safe on its own. }
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);

end.
