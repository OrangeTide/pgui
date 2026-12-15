{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgcanvassdl;

{** The SDL renderer canvas: a TFontCanvas over an SDL_Renderer.

  The text stack lives in the TFontCanvas base (glyph rasterizing, the cache,
  layout). This subclass supplies only what SDL does: fill a rectangle, set the
  clip, and composite a coverage sprite. A sprite is drawn by uploading its
  coverage to a small white-on-alpha texture once, cached in the sprite's
  Backend slot, and tinting that texture to the ink colour with SDL's colour
  and alpha modulation, so one cached glyph serves every colour it is drawn in.

  The canvas borrows the renderer and the face from the backend and frees
  neither. It owns the glyph textures and frees them (through DoFreeGlyph), so
  the backend destroys the canvas before the renderer. }

{$mode objfpc}{$H+}

interface

uses
  ctypes, sdl3, sdl3util, pgcanvas, pgfont, pgfontcanvas;

type
  TSdlCanvas = class(TFontCanvas)
  private
    FRen: PSDL_Renderer;
    FImages: array of TImage;   { images this canvas uploaded, to free on destroy }
    procedure SetColor(c: TColor);
    procedure TrackImage(img: TImage);
  protected
    procedure DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor); override;
    procedure DoFreeGlyph(s: PGlyphSprite); override;
  public
    {** the canvas draws through renderer and takes its text from face.
      it frees neither; it owns the glyph textures and the image textures it
      builds, and frees them when it is destroyed. }
    constructor Create(renderer: PSDL_Renderer; face: TFontFace);
    destructor Destroy; override;

    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure DrawImage(const dst: TRect; img: TImage; const src: TRect;
                        tint: TColor); override;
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
begin
  inherited Create(face);
  FRen := renderer;
  SDL_SetRenderDrawBlendMode(FRen, SDL_BLENDMODE_BLEND);
end;

destructor TSdlCanvas.Destroy;
var
  i: LongInt;
begin
  { free the image textures this canvas built, then let the base free the glyph
    textures. The renderer must still be alive, so the backend destroys the
    canvas before the renderer. Images are assumed to outlive the canvas, so
    clearing their Backend here is safe. }
  for i := 0 to High(FImages) do
    if (FImages[i] <> nil) and (FImages[i].Backend <> nil) then begin
      SDL_DestroyTexture(PSDL_Texture(FImages[i].Backend));
      FImages[i].Backend := nil;
    end;
  inherited Destroy;
end;

procedure TSdlCanvas.TrackImage(img: TImage);
var
  n: LongInt;
begin
  n := Length(FImages);
  SetLength(FImages, n + 1);
  FImages[n] := img;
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

{ ---- rectangles ---- }

procedure TSdlCanvas.FillRect(const r: TRect; c: TColor);
var
  fr: TSDL_FRect;
begin
  SetColor(c);
  fr := SdlFRect(r.Left, r.Top, RectW(r), RectH(r));
  SDL_RenderFillRect(FRen, @fr);
end;

{ ---- coverage sprites (glyphs and 1-bit bitmaps) ---- }

procedure TSdlCanvas.DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor);
var
  tex: PSDL_Texture;
  px: array of cuint32;
  i, n: LongInt;
  dst: TSDL_FRect;
begin
  if (s^.W <= 0) or (s^.H <= 0) or (Length(s^.Cov) = 0) then exit;

  { build the texture once, white RGBA with alpha = coverage, so colour and
    alpha modulation can tint it to any ink. Cache it in the sprite. }
  if s^.Backend = nil then begin
    n := s^.W * s^.H;
    SetLength(px, n);
    for i := 0 to n - 1 do
      px[i] := $FFFFFF00 or s^.Cov[i];   { RGBA8888: R=G=B=FF, A=coverage }
    tex := SDL_CreateTexture(FRen, SDL_PIXELFORMAT_RGBA8888,
      SDL_TEXTUREACCESS_STATIC, s^.W, s^.H);
    if tex = nil then exit;
    SDL_UpdateTexture(tex, nil, @px[0], s^.W * 4);
    SDL_SetTextureScaleMode(tex, SDL_SCALEMODE_NEAREST);
    SDL_SetTextureBlendMode(tex, SDL_BLENDMODE_BLEND);
    s^.Backend := tex;
  end else
    tex := PSDL_Texture(s^.Backend);

  SDL_SetTextureColorMod(tex, (ink shr 16) and $FF, (ink shr 8) and $FF, ink and $FF);
  SDL_SetTextureAlphaMod(tex, (ink shr 24) and $FF);
  dst := SdlFRect(dstX, dstY, s^.W, s^.H);
  SDL_RenderTexture(FRen, tex, nil, @dst);
end;

procedure TSdlCanvas.DoFreeGlyph(s: PGlyphSprite);
begin
  if s^.Backend <> nil then begin
    SDL_DestroyTexture(PSDL_Texture(s^.Backend));
    s^.Backend := nil;
  end;
end;

{ ---- colour images ---- }

procedure TSdlCanvas.DrawImage(const dst: TRect; img: TImage; const src: TRect;
  tint: TColor);
var
  tex: PSDL_Texture;
  sm: cint;
  srcF, dstF: TSDL_FRect;
begin
  if img = nil then exit;
  if (img.W <= 0) or (img.H <= 0) or (Length(img.Pixels) = 0) then exit;

  { upload the pixels once as an ARGB8888 texture, the TColor layout, and cache
    it in the image. Tinting is SDL colour and alpha modulation, as for a glyph,
    so one upload serves every tint and fade. }
  if img.Backend = nil then begin
    tex := SDL_CreateTexture(FRen, SDL_PIXELFORMAT_ARGB8888,
      SDL_TEXTUREACCESS_STATIC, img.W, img.H);
    if tex = nil then exit;
    SDL_UpdateTexture(tex, nil, @img.Pixels[0], img.W * 4);
    if img.Filter = ifLinear then sm := SDL_SCALEMODE_LINEAR
    else sm := SDL_SCALEMODE_NEAREST;
    SDL_SetTextureScaleMode(tex, sm);
    SDL_SetTextureBlendMode(tex, SDL_BLENDMODE_BLEND);
    img.Backend := tex;
    TrackImage(img);
  end else
    tex := PSDL_Texture(img.Backend);

  SDL_SetTextureColorMod(tex, (tint shr 16) and $FF, (tint shr 8) and $FF,
    tint and $FF);
  SDL_SetTextureAlphaMod(tex, (tint shr 24) and $FF);
  srcF := SdlFRect(src.Left, src.Top, RectW(src), RectH(src));
  dstF := SdlFRect(dst.Left, dst.Top, RectW(dst), RectH(dst));
  SDL_RenderTexture(FRen, tex, @srcF, @dstF);
end;

end.
