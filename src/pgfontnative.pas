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
  pgfont;

implementation

{ The glue object is built into the object search path (-Fo) by the Makefile. }
{$L pgfont_ft.o}
{$LINKLIB freetype}
{$LINKLIB c}

end.
