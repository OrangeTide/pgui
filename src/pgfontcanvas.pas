{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfontcanvas;

{** The reusable text layer for a canvas.

  TFontCanvas sits between the drawing seam (pgcanvas.TCanvas) and a concrete
  backend. It owns the whole text stack that every backend would otherwise have
  to reimplement: it opens no renderer, but it rasterizes glyphs through a
  TFontFace, caches them, and lays out a string (advance, kerning, baseline).
  It draws each glyph, each 1-bit bitmap, and each line and frame through a
  small set of primitives the backend fills in:

    FillRect       fill a rectangle (inherited, still abstract here)
    DrawSprite     composite an 8-bit coverage sprite tinted to one colour
    the clip hooks (DoApplyClip, DoDisableClip)

  FrameRect, HLine, and VLine come for free here, built on FillRect, and
  FillPoly keeps its scanline default from TCanvas. So a new backend (a game's
  own renderer, or the SDL one) implements a handful of calls, not a text
  engine. TSdlCanvas and the portable TMemCanvas both subclass this.

  A sprite is w by h bytes of 8-bit coverage, row-major, one byte per pixel. A
  backend may stash a cached handle (a GPU texture, say) in the sprite's Backend
  slot on first draw and release it from DoFreeGlyph; a pure-software backend
  leaves Backend nil and reads Cov directly. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgfont;

const
  GlyphCacheMax = 1024;   { codepoints below this are cached; above, drawn live }

type
  {** One rasterized glyph (or a scaled 1-bit bitmap). Cov holds W*H bytes of
    8-bit coverage, row-major; it is empty for a blank glyph such as a space,
    where only Advance matters. Left and Top are the pen bearings. Backend is a
    scratch slot a backend owns: nil until the backend builds a cached handle,
    released through DoFreeGlyph. }
  TGlyphSprite = record
    W, H:    LongInt;
    Left:    LongInt;
    Top:     LongInt;
    Advance: LongInt;
    Cov:     array of Byte;
    Backend: Pointer;
    Loaded:  Boolean;
  end;
  PGlyphSprite = ^TGlyphSprite;

  TFontCanvas = class(TCanvas)
  private
    FFace:   TFontFace;
    FCache:  array[0..GlyphCacheMax - 1] of PGlyphSprite;
    FAscent, FTextH: LongInt;
    function  BuildGlyph(codepoint: LongInt): TGlyphSprite;
    function  GlyphOf(codepoint: LongInt): PGlyphSprite;
  protected
    { the device-pixels-per-logical-pixel factor, at least 1. The widget tree and
      the theme draw in logical pixels; a HiDPI backend passes a scale above 1 so
      the canvas rasterizes at device resolution. The glyph face is opened at the
      device size, so its metrics are device pixels; the logical text metrics this
      class reports divide them back down. See pgcanvasmem for the geometry side. }
    FScale:  LongInt;
    {** composite sprite s at the top-left (dstX, dstY), tinting its coverage to
      ink and honouring ink's own alpha. s^.Backend is the backend's to use and
      cache; a software backend ignores it and reads s^.Cov. }
    procedure DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor); virtual; abstract;
    {** release any backend handle cached in s^.Backend. The default does
      nothing, for a backend that keeps none. }
    procedure DoFreeGlyph(s: PGlyphSprite); virtual;
  public
    {** the canvas lays out and rasterizes text through face. It frees neither
      the face nor anything the face owns; it owns only its glyph cache. scale is
      the device-pixels-per-logical-pixel factor, at least 1; face must be opened
      at the device size (its nominal size times scale) so glyphs are crisp. }
    constructor Create(face: TFontFace; scale: LongInt = 1);
    destructor Destroy; override;
    { the device-pixels-per-logical-pixel factor in force, at least 1. }
    property Scale: LongInt read FScale;

    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, mag: LongInt; ink: TColor); override;
    {** composite an arbitrary 8-bit coverage mask (w*h bytes, row-major, one
      byte per pixel) at the top-left (x, y), tinted to ink and honouring ink's
      alpha. It overrides the base threshold fallback with a true blend, through
      the same sprite path as a glyph; the vector-icon renderer draws through it
      to lay down an anti-aliased icon the same way text is drawn. }
    procedure DrawCoverage(x, y, w, h: LongInt; const cov: array of Byte;
                           ink: TColor); override;
  end;

implementation

{ ---- lifetime ---- }

constructor TFontCanvas.Create(face: TFontFace; scale: LongInt = 1);
var
  i: LongInt;
begin
  inherited Create;
  if scale < 1 then scale := 1;
  FScale := scale;
  FFace := face;
  for i := 0 to GlyphCacheMax - 1 do FCache[i] := nil;
  if (FFace <> nil) and FFace.IsValid then begin
    FAscent := FFace.Ascent;
    FTextH := FFace.Ascent + FFace.Descent;
  end else begin
    FAscent := 0;
    FTextH := 0;
  end;
end;

destructor TFontCanvas.Destroy;
var
  i: LongInt;
begin
  for i := 0 to GlyphCacheMax - 1 do
    if FCache[i] <> nil then begin
      DoFreeGlyph(FCache[i]);
      Dispose(FCache[i]);
    end;
  inherited Destroy;
end;

procedure TFontCanvas.DoFreeGlyph(s: PGlyphSprite);
begin
  { no backend handle by default }
end;

{ ---- glyph rasterizing and cache ---- }

function TFontCanvas.BuildGlyph(codepoint: LongInt): TGlyphSprite;
var
  gb: TGlyphBitmap;
  n, row, col: LongInt;
begin
  BuildGlyph.W := 0; BuildGlyph.H := 0;
  BuildGlyph.Left := 0; BuildGlyph.Top := 0; BuildGlyph.Advance := 0;
  BuildGlyph.Backend := nil;
  BuildGlyph.Loaded := True;
  SetLength(BuildGlyph.Cov, 0);
  if (FFace = nil) or not FFace.IsValid then exit;

  gb := FFace.Render(codepoint);
  BuildGlyph.W := gb.W;
  BuildGlyph.H := gb.H;
  BuildGlyph.Left := gb.Left;
  BuildGlyph.Top := gb.Top;
  BuildGlyph.Advance := gb.Advance;
  if (gb.Pixels = nil) or (gb.W <= 0) or (gb.H <= 0) then exit;

  { copy the face's transient coverage out at once (row-major, no padding) }
  n := gb.W * gb.H;
  SetLength(BuildGlyph.Cov, n);
  for row := 0 to gb.H - 1 do
    for col := 0 to gb.W - 1 do
      BuildGlyph.Cov[row * gb.W + col] := (gb.Pixels + row * gb.Pitch + col)^;
end;

function TFontCanvas.GlyphOf(codepoint: LongInt): PGlyphSprite;
begin
  if FCache[codepoint] = nil then begin
    New(FCache[codepoint]);
    FCache[codepoint]^ := BuildGlyph(codepoint);
  end;
  GlyphOf := FCache[codepoint];
end;

{ ---- lines and frames, built on FillRect ---- }

procedure TFontCanvas.HLine(x1, x2, y: LongInt; c: TColor);
var
  lo, hi: LongInt;
begin
  if x2 < x1 then begin lo := x2; hi := x1; end
  else begin lo := x1; hi := x2; end;
  FillRect(Rect(lo, y, hi + 1, y + 1), c);   { inclusive endpoints }
end;

procedure TFontCanvas.VLine(x, y1, y2: LongInt; c: TColor);
var
  lo, hi: LongInt;
begin
  if y2 < y1 then begin lo := y2; hi := y1; end
  else begin lo := y1; hi := y2; end;
  FillRect(Rect(x, lo, x + 1, hi + 1), c);
end;

procedure TFontCanvas.FrameRect(const r: TRect; c: TColor);
begin
  HLine(r.Left, r.Right - 1, r.Top, c);
  HLine(r.Left, r.Right - 1, r.Bottom - 1, c);
  VLine(r.Left, r.Top, r.Bottom - 1, c);
  VLine(r.Right - 1, r.Top, r.Bottom - 1, c);
end;

{ ---- text ---- }

{ Decode the UTF-8 codepoint at byte i (1-based) of s, advancing i past it. A
  malformed lead or a truncated sequence falls back to the single byte as
  Latin-1, so i always advances and a bad string cannot loop forever. The text
  the widgets carry is UTF-8, the same bytes pgtextedit measures and edits. }
function Utf8Next(const s: String; var i: LongInt): LongInt;
var
  b, cp, n, k: LongInt;
begin
  b := Ord(s[i]);
  if b < $80 then begin Inc(i); Utf8Next := b; exit; end
  else if (b and $E0) = $C0 then begin cp := b and $1F; n := 1; end
  else if (b and $F0) = $E0 then begin cp := b and $0F; n := 2; end
  else if (b and $F8) = $F0 then begin cp := b and $07; n := 3; end
  else begin Inc(i); Utf8Next := b; exit; end;   { stray byte: Latin-1 }
  Inc(i);
  for k := 1 to n do begin
    if (i > Length(s)) or ((Ord(s[i]) and $C0) <> $80) then begin
      Utf8Next := b; exit;   { truncated: fall back to the lead byte }
    end;
    cp := (cp shl 6) or (Ord(s[i]) and $3F);
    Inc(i);
  end;
  Utf8Next := cp;
end;

procedure TFontCanvas.DrawText(x, y: LongInt; const s: String; c: TColor);
var
  i, pen, baseline, cp, prev: LongInt;
  sp: PGlyphSprite;
  temp: TGlyphSprite;
  cached: Boolean;
begin
  if (FFace = nil) or not FFace.IsValid then exit;
  { pen, baseline, and the glyph advances are all device pixels: the face is
    opened at the device size, and DrawSprite composites in the device buffer. At
    scale 1 this is x and y unchanged. }
  pen := x * FScale;
  baseline := y * FScale + FAscent;
  prev := 0;
  i := 1;
  while i <= Length(s) do begin
    cp := Utf8Next(s, i);
    if prev <> 0 then pen := pen + FFace.Kern(prev, cp);
    cached := (cp >= 0) and (cp < GlyphCacheMax);
    if cached then
      sp := GlyphOf(cp)
    else begin
      temp := BuildGlyph(cp);
      sp := @temp;
    end;
    if Length(sp^.Cov) > 0 then
      DrawSprite(pen + sp^.Left, baseline - sp^.Top, sp, c);
    pen := pen + sp^.Advance;
    if not cached then DoFreeGlyph(sp);
    prev := cp;
  end;
end;

function TFontCanvas.TextWidth(const s: String): LongInt;
var
  i, w, cp, prev: LongInt;
begin
  w := 0;
  prev := 0;
  if (FFace = nil) or not FFace.IsValid then begin TextWidth := 0; exit; end;
  i := 1;
  while i <= Length(s) do begin
    cp := Utf8Next(s, i);
    if prev <> 0 then w := w + FFace.Kern(prev, cp);
    w := w + FFace.Advance(cp);
    prev := cp;
  end;
  { the face is at the device size, so w is device pixels; the widgets measure in
    logical pixels. Round to the nearest logical pixel. Identity at scale 1. }
  TextWidth := (w + FScale div 2) div FScale;
end;

function TFontCanvas.TextHeight: LongInt;
begin
  TextHeight := (FTextH + FScale div 2) div FScale;
end;

{ ---- 1-bit bitmaps (icons, custom glyphs) ---- }

procedure TFontCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, mag: LongInt; ink: TColor);
var
  temp: TGlyphSprite;
  row, cb, k, col, sx, sy, sw, sh, esc: LongInt;
  b: Byte;
begin
  if (w <= 0) or (h <= 0) or (mag <= 0) then exit;
  { the caller's magnification times the device scale, so a 1-bit icon stays
    crisp at device resolution. The sprite is placed at the device position.
    esc = mag at scale 1, so this is unchanged on a non-HiDPI backend. }
  esc := mag * FScale;
  sw := w * esc;
  sh := h * esc;
  temp.W := sw;
  temp.H := sh;
  temp.Left := 0; temp.Top := 0; temp.Advance := 0;
  temp.Backend := nil;
  temp.Loaded := True;
  SetLength(temp.Cov, sw * sh);   { zero-filled }
  for row := 0 to h - 1 do
    for cb := 0 to rowBytes - 1 do begin
      b := bits[ofs + row * rowBytes + cb];
      if b <> 0 then
        for k := 0 to 7 do
          if (b and (128 shr k)) <> 0 then begin
            col := cb * 8 + k;
            if col < w then
              for sy := 0 to esc - 1 do
                for sx := 0 to esc - 1 do
                  temp.Cov[(row * esc + sy) * sw + (col * esc + sx)] := 255;
          end;
    end;
  DrawSprite(x * FScale, y * FScale, @temp, ink);
  DoFreeGlyph(@temp);
end;

procedure TFontCanvas.DrawCoverage(x, y, w, h: LongInt; const cov: array of Byte; ink: TColor);
var
  temp: TGlyphSprite;
  n, dw, dh, row, col, sx, sy: LongInt;
  v: Byte;
begin
  if (w <= 0) or (h <= 0) then exit;
  if FScale = 1 then begin
    { the common path: the coverage is placed one to one. }
    temp.W := w; temp.H := h;
    temp.Left := 0; temp.Top := 0; temp.Advance := 0;
    temp.Backend := nil; temp.Loaded := True;
    n := w * h;
    SetLength(temp.Cov, n);
    if n > 0 then Move(cov[0], temp.Cov[0], n);
    DrawSprite(x, y, @temp, ink);
    DoFreeGlyph(@temp);
    exit;
  end;
  { HiDPI: nearest-upscale the mask to device resolution and place it at the
    device position. An icon drawn through here is a box-magnified version of its
    logical coverage; crisper than a blurred present, and the vector renderer may
    later rasterize straight at the device size for a sharper result. }
  dw := w * FScale; dh := h * FScale;
  temp.W := dw; temp.H := dh;
  temp.Left := 0; temp.Top := 0; temp.Advance := 0;
  temp.Backend := nil; temp.Loaded := True;
  SetLength(temp.Cov, dw * dh);
  for row := 0 to h - 1 do
    for col := 0 to w - 1 do begin
      v := cov[row * w + col];
      if v = 0 then continue;
      for sy := 0 to FScale - 1 do
        for sx := 0 to FScale - 1 do
          temp.Cov[(row * FScale + sy) * dw + (col * FScale + sx)] := v;
    end;
  DrawSprite(x * FScale, y * FScale, @temp, ink);
  DoFreeGlyph(@temp);
end;

end.
