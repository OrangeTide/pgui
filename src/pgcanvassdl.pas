{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgcanvassdl;

{** The SDL renderer canvas: TCanvas over an SDL_Renderer.

  It draws the primitives with the renderer's rectangle and line calls, and
  draws text by compositing glyphs from a TFontFace. Each glyph is rasterized
  once to a small white-on-alpha texture and cached; drawing tints the cached
  texture to the ink colour with SDL's colour and alpha modulation, so one
  cached glyph serves every colour it is ever drawn in.

  The canvas borrows the renderer and the face from the backend and frees
  neither. It owns the glyph textures and frees them, so the backend destroys
  the canvas before the renderer. }

{$mode objfpc}{$H+}

interface

uses
  ctypes, sdl3, sdl3util, pgcanvas, pgfont;

const
  GlyphCacheMax = 1024;   { codepoints below this are cached; above, drawn live }

type
  TGlyphTex = record
    Tex:     PSDL_Texture;   { nil for an empty glyph such as a space }
    W, H:    LongInt;
    Left:    LongInt;
    Top:     LongInt;
    Advance: LongInt;
    Loaded:  Boolean;
  end;
  PGlyphTex = ^TGlyphTex;

  TSdlCanvas = class(TCanvas)
  private
    FRen:   PSDL_Renderer;
    FFace:  TFontFace;
    FCache: array[0..GlyphCacheMax - 1] of PGlyphTex;
    FAscent, FTextH: LongInt;
    procedure SetColor(c: TColor);
    function  BuildGlyph(codepoint: LongInt): TGlyphTex;
    function  GlyphOf(codepoint: LongInt; out g: TGlyphTex): Boolean;
    procedure DrawGlyph(const g: TGlyphTex; penX, baseline: LongInt; c: TColor);
  public
    {** the canvas draws through renderer and takes its text from face.
      it frees neither; it owns only the glyph textures it builds. }
    constructor Create(renderer: PSDL_Renderer; face: TFontFace);
    destructor Destroy; override;

    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
  end;

implementation

{ ---- colour ---- }

procedure TSdlCanvas.SetColor(c: TColor);
begin
  SDL_SetRenderDrawColor(FRen,
    (c shr 16) and $FF,   { r }
    (c shr 8) and $FF,    { g }
    c and $FF,            { b }
    (c shr 24) and $FF);  { a }
end;

{ ---- lifetime ---- }

constructor TSdlCanvas.Create(renderer: PSDL_Renderer; face: TFontFace);
var
  i: LongInt;
begin
  inherited Create;
  FRen := renderer;
  FFace := face;
  for i := 0 to GlyphCacheMax - 1 do FCache[i] := nil;
  SDL_SetRenderDrawBlendMode(FRen, SDL_BLENDMODE_BLEND);
  if (FFace <> nil) and FFace.IsValid then begin
    FAscent := FFace.Ascent;
    FTextH := FFace.Ascent + FFace.Descent;
  end else begin
    FAscent := 0;
    FTextH := 0;
  end;
end;

destructor TSdlCanvas.Destroy;
var
  i: LongInt;
begin
  for i := 0 to GlyphCacheMax - 1 do
    if FCache[i] <> nil then begin
      if FCache[i]^.Tex <> nil then SDL_DestroyTexture(FCache[i]^.Tex);
      Dispose(FCache[i]);
    end;
  inherited Destroy;
end;

{ ---- clipping ---- }

procedure TSdlCanvas.DoApplyClip(const r: TRect);
var
  cr: TSDL_Rect;
begin
  cr := SdlRect(r.Left, r.Top, RectW(r), RectH(r));
  SDL_SetRenderClipRect(FRen, @cr);
end;

procedure TSdlCanvas.DoDisableClip;
begin
  SDL_SetRenderClipRect(FRen, nil);
end;

{ ---- rectangles and lines ---- }

procedure TSdlCanvas.FillRect(const r: TRect; c: TColor);
var
  fr: TSDL_FRect;
begin
  SetColor(c);
  fr := SdlFRect(r.Left, r.Top, RectW(r), RectH(r));
  SDL_RenderFillRect(FRen, @fr);
end;

procedure TSdlCanvas.FrameRect(const r: TRect; c: TColor);
begin
  { four one-pixel bars, matching the game GUI's pixel convention }
  HLine(r.Left, r.Right - 1, r.Top, c);
  HLine(r.Left, r.Right - 1, r.Bottom - 1, c);
  VLine(r.Left, r.Top, r.Bottom - 1, c);
  VLine(r.Right - 1, r.Top, r.Bottom - 1, c);
end;

procedure TSdlCanvas.HLine(x1, x2, y: LongInt; c: TColor);
var
  fr: TSDL_FRect;
  lo, hi: LongInt;
begin
  if x2 < x1 then begin lo := x2; hi := x1; end
  else begin lo := x1; hi := x2; end;
  SetColor(c);
  fr := SdlFRect(lo, y, hi - lo + 1, 1);   { inclusive endpoints }
  SDL_RenderFillRect(FRen, @fr);
end;

procedure TSdlCanvas.VLine(x, y1, y2: LongInt; c: TColor);
var
  fr: TSDL_FRect;
  lo, hi: LongInt;
begin
  if y2 < y1 then begin lo := y2; hi := y1; end
  else begin lo := y1; hi := y2; end;
  SetColor(c);
  fr := SdlFRect(x, lo, 1, hi - lo + 1);
  SDL_RenderFillRect(FRen, @fr);
end;

{ ---- text ---- }

function TSdlCanvas.BuildGlyph(codepoint: LongInt): TGlyphTex;
var
  gb: TGlyphBitmap;
  px: array of cuint32;
  i, n: LongInt;
  cov: cuint32;
begin
  FillChar(BuildGlyph, SizeOf(BuildGlyph), 0);
  BuildGlyph.Loaded := True;
  if (FFace = nil) or not FFace.IsValid then exit;

  gb := FFace.Render(codepoint);
  BuildGlyph.W := gb.W;
  BuildGlyph.H := gb.H;
  BuildGlyph.Left := gb.Left;
  BuildGlyph.Top := gb.Top;
  BuildGlyph.Advance := gb.Advance;
  if (gb.Pixels = nil) or (gb.W <= 0) or (gb.H <= 0) then exit;

  { expand 8-bit coverage to white RGBA, alpha = coverage, so colour and alpha
    modulation can tint it to any ink at draw time. }
  n := gb.W * gb.H;
  SetLength(px, n);
  for i := 0 to n - 1 do begin
    cov := (gb.Pixels + (i div gb.W) * gb.Pitch + (i mod gb.W))^;
    px[i] := $FFFFFF00 or cov;   { RGBA8888: R=G=B=FF, A=cov }
  end;

  BuildGlyph.Tex := SDL_CreateTexture(FRen, SDL_PIXELFORMAT_RGBA8888,
    SDL_TEXTUREACCESS_STATIC, gb.W, gb.H);
  if BuildGlyph.Tex = nil then exit;
  SDL_UpdateTexture(BuildGlyph.Tex, nil, @px[0], gb.W * 4);
  SDL_SetTextureScaleMode(BuildGlyph.Tex, SDL_SCALEMODE_NEAREST);
  SDL_SetTextureBlendMode(BuildGlyph.Tex, SDL_BLENDMODE_BLEND);
end;

function TSdlCanvas.GlyphOf(codepoint: LongInt; out g: TGlyphTex): Boolean;
begin
  GlyphOf := True;
  if (codepoint >= 0) and (codepoint < GlyphCacheMax) then begin
    if FCache[codepoint] = nil then begin
      New(FCache[codepoint]);
      FCache[codepoint]^ := BuildGlyph(codepoint);
    end;
    g := FCache[codepoint]^;
  end else
    g := BuildGlyph(codepoint);   { uncached; caller must free its texture }
end;

procedure TSdlCanvas.DrawGlyph(const g: TGlyphTex; penX, baseline: LongInt; c: TColor);
var
  dst: TSDL_FRect;
begin
  if g.Tex = nil then exit;
  SDL_SetTextureColorMod(g.Tex, (c shr 16) and $FF, (c shr 8) and $FF, c and $FF);
  SDL_SetTextureAlphaMod(g.Tex, (c shr 24) and $FF);
  dst := SdlFRect(penX + g.Left, baseline - g.Top, g.W, g.H);
  SDL_RenderTexture(FRen, g.Tex, nil, @dst);
end;

procedure TSdlCanvas.DrawText(x, y: LongInt; const s: String; c: TColor);
var
  i, pen, baseline, cp, prev: LongInt;
  g: TGlyphTex;
  cached: Boolean;
begin
  if (FFace = nil) or not FFace.IsValid then exit;
  pen := x;
  baseline := y + FAscent;
  prev := 0;
  for i := 1 to Length(s) do begin
    cp := Ord(s[i]);
    if prev <> 0 then pen := pen + FFace.Kern(prev, cp);
    cached := (cp >= 0) and (cp < GlyphCacheMax);
    GlyphOf(cp, g);
    DrawGlyph(g, pen, baseline, c);
    if (not cached) and (g.Tex <> nil) then SDL_DestroyTexture(g.Tex);
    pen := pen + g.Advance;
    prev := cp;
  end;
end;

function TSdlCanvas.TextWidth(const s: String): LongInt;
var
  i, w, cp, prev: LongInt;
begin
  w := 0;
  prev := 0;
  if (FFace = nil) or not FFace.IsValid then begin TextWidth := 0; exit; end;
  for i := 1 to Length(s) do begin
    cp := Ord(s[i]);
    if prev <> 0 then w := w + FFace.Kern(prev, cp);
    w := w + FFace.Advance(cp);
    prev := cp;
  end;
  TextWidth := w;
end;

function TSdlCanvas.TextHeight: LongInt;
begin
  TextHeight := FTextH;
end;

{ ---- 1-bit bitmaps (icons, custom glyphs) ---- }

procedure TSdlCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor);
var
  row, cb, k, col: LongInt;
  b: Byte;
  fr: TSDL_FRect;
begin
  SetColor(ink);
  for row := 0 to h - 1 do
    for cb := 0 to rowBytes - 1 do begin
      b := bits[ofs + row * rowBytes + cb];
      if b <> 0 then
        for k := 0 to 7 do
          if (b and (128 shr k)) <> 0 then begin
            col := cb * 8 + k;
            if col < w then begin
              fr := SdlFRect(x + col * scale, y + row * scale, scale, scale);
              SDL_RenderFillRect(FRen, @fr);
            end;
          end;
    end;
end;

end.
