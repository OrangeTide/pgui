{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfontnative;

{** Native backend font wiring.

  The font rasterizer is owned by the host backend. This unit is the native
  backend's choice: it links the FreeType glue object and the FreeType library,
  which together supply the pgfont_* symbols that pgfont.pas binds. A build that
  uses the native backend pulls this unit in; the embedded backend links its own
  stb_truetype glue instead and never includes this. Using pgfont alone is not
  enough to link, so a program names this unit to pick FreeType. }

{$mode objfpc}{$H+}

interface

uses
  pgfont{$IFDEF WINDOWS}, ctypes{$ENDIF};

implementation

{$IFDEF WINDOWS}
{ The mingw C runtime objects pulled in by the FreeType static lib reference a
  bare atexit, but msvcrt exposes it only as an import stub, which FPC's linker
  does not thunk. Define a real atexit symbol that forwards to msvcrt's, so those
  objects resolve. }
function msvcrt_atexit(func: Pointer): cint; cdecl; external 'msvcrt' name 'atexit';

function atexit(func: Pointer): cint; cdecl; public name 'atexit';
begin
  atexit := msvcrt_atexit(func);
end;
{$ENDIF}

{ The glue object is built into the object search path (-Fo) by the Makefile, as
  a native ELF object on Unix or a Win64 COFF object for the Windows cross-build.
  FreeType is linked the same way on both; libc is a Unix dependency only, since
  the Windows RTL brings its own C runtime. }
{$L pgfont_ft.o}
{$LINKLIB freetype}
{$IFDEF UNIX}
{$LINKLIB c}
{$ENDIF}
{$IFDEF WINDOWS}
{ The FreeType static lib is built with mingw, so it needs the mingw C runtime
  (mingw32, libgcc, mingwex, msvcrt) and kernel32 for its memory-mapped file I/O.
  The Makefile puts the mingw and libgcc directories on the link path. The order
  is the usual gcc one, since the linker resolves in a single pass. }
{$LINKLIB mingw32}
{$LINKLIB gcc}
{$LINKLIB mingwex}
{$LINKLIB msvcrt}
{$LINKLIB kernel32}
{$ENDIF}

end.
