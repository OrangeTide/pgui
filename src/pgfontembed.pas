{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfontembed;

{** Embedded backend font wiring.

  The font rasterizer is owned by the host backend. This unit is the embedded
  backend's choice: it links the stb_truetype glue object, which supplies the
  pgfont_* symbols that pgfont.pas binds. A game that embeds PGUI pulls this unit
  in and links no FreeType; the native backend links pgfontnative instead. The
  two glues export the same symbols and never link together: one per build.
  Using pgfont alone is not enough to link, so a program names this unit to pick
  stb_truetype. }

{$mode objfpc}{$H+}

interface

uses
  pgfont{$IFDEF WINDOWS}, ctypes{$ENDIF};

implementation

uses
  Math;

{$IFDEF WINDOWS}
{ The mingw C runtime objects reference a bare atexit, but msvcrt exposes it only
  as an import stub, which FPC's linker does not thunk. Forward a real atexit to
  msvcrt's, matching the native glue. }
function msvcrt_atexit(func: Pointer): cint; cdecl; external 'msvcrt' name 'atexit';

function atexit(func: Pointer): cint; cdecl; public name 'atexit';
begin
  atexit := msvcrt_atexit(func);
end;
{$ENDIF}

{ The glue object is built into the object search path (-Fo) by the Makefile. It
  is self-contained but for the C runtime and, on Unix, the math library that
  stb_truetype's rasterizer calls. No FreeType, no other dependency. }
{$L pgfont_stb.o}
{$IFDEF UNIX}
{$LINKLIB c}
{$LINKLIB m}
{$ENDIF}
{$IFDEF WINDOWS}
{ The glue is built with mingw, so it needs the mingw C runtime; the Windows RTL
  does not bring one of its own for a linked object. kernel32 backs the rest. }
{$LINKLIB mingw32}
{$LINKLIB gcc}
{$LINKLIB mingwex}
{$LINKLIB msvcrt}
{$LINKLIB kernel32}
{$ENDIF}

initialization
  { stb_truetype's rasterizer does floating-point work that FPC leaves the FPU
    set to trap by default. On macOS/AArch64 that trap fires the first time a
    glyph is rendered and aborts the program; other targets have tolerated it so
    far. Linking this unit is what selects the stb rasterizer, so mask the same
    set of FP exceptions the native SDL host masks for SDL's own float code. A
    program that uses the stb backend without a host (a bare font or canvas test,
    say) is covered by this too. }
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);

end.
