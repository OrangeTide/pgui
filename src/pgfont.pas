{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfont;

{** A font face and its glyphs, over the flat pgfont C rasterizer.

  The host backend owns which rasterizer this binds to. The native backend
  links the FreeType glue (pgfont_ft.c); the embedded backend links the
  stb_truetype glue. Both export the same pgfont_* symbols, so this unit binds
  them once and does not care which is present. The link line, and so the
  choice, lives with the backend's build, not here.

  TFontFace opens a face at one pixel size and renders a codepoint to an 8-bit
  alpha coverage bitmap plus metrics. The canvas owns the atlas and the
  compositing; this unit only rasterizes. }

{$mode objfpc}{$H+}

interface

uses
  ctypes;

type
  { One rendered glyph. Pixels is an 8-bit alpha buffer owned by the face and
    valid only until the next Render on the same face, so the caller copies it
    out at once. Pixels is nil for an empty glyph such as a space, where only
    Advance matters. Left and Top are the bearings: Left from the pen, Top from
    the baseline up to the bitmap's top row. }
  TGlyphBitmap = record
    Pixels:  PByte;
    W, H:    LongInt;
    Pitch:   LongInt;
    Left:    LongInt;
    Top:     LongInt;
    Advance: LongInt;
  end;

  {** A font face opened at a fixed pixel size. }
  TFontFace = class
  private
    FHandle: Pointer;
  public
    {** open a face from font-file bytes already in memory.
      raises no error; IsValid is False when the open failed. }
    constructor CreateFromMemory(const data; len, pixelSize: LongInt);
    {** open a face from a font file on disk. }
    constructor CreateFromFile(const path: String; pixelSize: LongInt);
    destructor Destroy; override;

    function IsValid: Boolean;

    function Ascent: LongInt;
    function Descent: LongInt;
    function LineHeight: LongInt;
    function Advance(codepoint: LongInt): LongInt;
    function Kern(left, right: LongInt): LongInt;
    function Render(codepoint: LongInt): TGlyphBitmap;
  end;

{** open path at pixelSize; if it will not open (missing or unreadable), fall
  back to a font PgFindFont locates, and if that fails too, to the compiled-in
  fallback font, so a program renders text even with no font file anywhere. The
  returned face can still be invalid when nothing opens, so the caller checks
  IsValid. }
function PgOpenFace(const path: String; pixelSize: LongInt): TFontFace;

{** open the fallback font compiled into the backend's glue object, bypassing any
  disk search. The face is invalid when no font was baked in. }
function PgFallbackFace(pixelSize: LongInt): TFontFace;

implementation

uses
  Classes, SysUtils, pgfontfind;

{ the compiled-in fallback font, defined in the backend's glue object }
function pgfont_fallback_data(len: pcint): Pointer; cdecl; external;

function PgFallbackFace(pixelSize: LongInt): TFontFace;
var
  data: PByte;
  len: cint;
begin
  len := 0;
  data := pgfont_fallback_data(@len);
  if (data = nil) or (len <= 0) then
    { nothing baked in: hand back an invalid face without dereferencing nil }
    PgFallbackFace := TFontFace.CreateFromFile('', pixelSize)
  else
    PgFallbackFace := TFontFace.CreateFromMemory(data^, len, pixelSize);
end;

function PgOpenFace(const path: String; pixelSize: LongInt): TFontFace;
var
  alt: String;
begin
  PgOpenFace := TFontFace.CreateFromFile(path, pixelSize);
  if PgOpenFace.IsValid then Exit;
  alt := PgFindFont('');
  if (alt <> '') and (alt <> path) then begin
    PgOpenFace.Free;
    PgOpenFace := TFontFace.CreateFromFile(alt, pixelSize);
    if PgOpenFace.IsValid then Exit;
  end;
  { last resort: the font baked into the glue, so a bare machine still has text }
  PgOpenFace.Free;
  PgOpenFace := PgFallbackFace(pixelSize);
end;

{ ---- the flat C rasterizer, resolved from the backend's glue object ---- }
function pgfont_open_mem(data: Pointer; len, pixelSize: cint): Pointer; cdecl; external;
procedure pgfont_close(f: Pointer); cdecl; external;
function pgfont_ascent(f: Pointer): cint; cdecl; external;
function pgfont_descent(f: Pointer): cint; cdecl; external;
function pgfont_line_height(f: Pointer): cint; cdecl; external;
function pgfont_advance(f: Pointer; codepoint: cint): cint; cdecl; external;
function pgfont_kern(f: Pointer; left, right: cint): cint; cdecl; external;
function pgfont_render(f: Pointer; codepoint: cint;
  w, h, pitch, left, top, advance: pcint): PByte; cdecl; external;

constructor TFontFace.CreateFromMemory(const data; len, pixelSize: LongInt);
begin
  inherited Create;
  FHandle := pgfont_open_mem(@data, len, pixelSize);
end;

constructor TFontFace.CreateFromFile(const path: String; pixelSize: LongInt);
var
  ms: TMemoryStream;
begin
  inherited Create;
  FHandle := nil;
  if not FileExists(path) then exit;
  ms := TMemoryStream.Create;
  try
    ms.LoadFromFile(path);
    if ms.Size > 0 then
      FHandle := pgfont_open_mem(ms.Memory, ms.Size, pixelSize);
  finally
    ms.Free;
  end;
end;

destructor TFontFace.Destroy;
begin
  if FHandle <> nil then pgfont_close(FHandle);
  inherited Destroy;
end;

function TFontFace.IsValid: Boolean;
begin
  IsValid := FHandle <> nil;
end;

function TFontFace.Ascent: LongInt;
begin
  Ascent := pgfont_ascent(FHandle);
end;

function TFontFace.Descent: LongInt;
begin
  Descent := pgfont_descent(FHandle);
end;

function TFontFace.LineHeight: LongInt;
begin
  LineHeight := pgfont_line_height(FHandle);
end;

function TFontFace.Advance(codepoint: LongInt): LongInt;
begin
  Advance := pgfont_advance(FHandle, codepoint);
end;

function TFontFace.Kern(left, right: LongInt): LongInt;
begin
  Kern := pgfont_kern(FHandle, left, right);
end;

function TFontFace.Render(codepoint: LongInt): TGlyphBitmap;
var
  w, h, pitch, left, top, adv: cint;
begin
  Render.Pixels := pgfont_render(FHandle, codepoint, @w, @h, @pitch,
    @left, @top, @adv);
  Render.W := w;
  Render.H := h;
  Render.Pitch := pitch;
  Render.Left := left;
  Render.Top := top;
  Render.Advance := adv;
end;

end.
