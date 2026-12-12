{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgcanvasgl;

{** The direct OpenGL canvas: a TFontCanvas that draws through the game's own GL.

  This is the direct path the embedding guide describes. The game owns the
  window, the GL context, and the per-frame scene; PGUI draws its windows over
  that scene with the same immediate-mode GL the game already uses, with no
  intermediate buffer and no SDL renderer. The text stack lives in the
  TFontCanvas base; this subclass supplies only the three backend primitives:
  fill a rectangle, set the scissor clip, and composite a coverage sprite.

  A rectangle is one GL_QUADS quad in the ink colour. A sprite is uploaded once
  to a small GL_ALPHA texture, cached in the sprite's Backend slot as the
  texture name, and drawn as a quad whose per-vertex colour (glColor) tints the
  coverage under the default GL_MODULATE texture environment, so one cached
  glyph serves every colour it is drawn in. It is the GL twin of the SDL canvas
  in pgcanvassdl.

  Pixel space. Call BeginFrame2D once a frame before painting: it sets an
  orthographic projection with the origin top-left and y growing down, matching
  PGUI surface coordinates, and turns on alpha blending. The scissor rectangle
  GL wants is in framebuffer pixels from the bottom-left, so DoApplyClip flips
  it against the surface height recorded by BeginFrame2D. The canvas assumes the
  GL viewport covers the surface one framebuffer pixel to one surface pixel; it
  does no HiDPI scaling.

  The canvas borrows the face and frees it not. It owns the glyph textures and
  releases them through DoFreeGlyph, so a GL context must still be current when
  the canvas is freed. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgfont, pgfontcanvas, pgopengl;

type
  TGLCanvas = class(TFontCanvas)
  private
    FViewH: LongInt;
    procedure Quad(x0, y0, x1, y1: GLfloat);
  protected
    procedure DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor); override;
    procedure DoFreeGlyph(s: PGlyphSprite); override;
  public
    {** the canvas takes its text from face and draws through the GL context
      current on the calling thread. it frees neither; it owns only the glyph
      textures it builds. }
    constructor Create(face: TFontFace);

    {** set up the 2D pixel projection and blending for one frame of GUI, over
      a surface surfW by surfH. Call it after the game has drawn its scene and
      before PaintOver, with the GL viewport already covering the surface. }
    procedure BeginFrame2D(surfW, surfH: LongInt);

    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
    procedure FillRect(const r: TRect; c: TColor); override;
  end;

implementation

constructor TGLCanvas.Create(face: TFontFace);
begin
  inherited Create(face);
  FViewH := 0;
end;

procedure TGLCanvas.BeginFrame2D(surfW, surfH: LongInt);
begin
  FViewH := surfH;
  glMatrixMode(GL_PROJECTION);
  glLoadIdentity;
  glOrtho(0, surfW, surfH, 0, -1, 1);   { top-left origin, y grows down }
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity;
  glDisable(GL_DEPTH_TEST);
  glDisable(GL_SCISSOR_TEST);
  glDisable(GL_TEXTURE_2D);
  glEnable(GL_BLEND);
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
  glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
end;

{ ---- clipping ---- }

procedure TGLCanvas.DoApplyClip(const r: TRect);
begin
  glEnable(GL_SCISSOR_TEST);
  { GL scissor is framebuffer pixels from the bottom-left; flip the top-left
    surface rect against the surface height. }
  glScissor(r.Left, FViewH - r.Bottom, RectW(r), RectH(r));
end;

procedure TGLCanvas.DoDisableClip;
begin
  glDisable(GL_SCISSOR_TEST);
end;

{ ---- rectangles ---- }

procedure TGLCanvas.Quad(x0, y0, x1, y1: GLfloat);
begin
  glBegin(GL_QUADS);
    glVertex2f(x0, y0);
    glVertex2f(x1, y0);
    glVertex2f(x1, y1);
    glVertex2f(x0, y1);
  glEnd;
end;

procedure TGLCanvas.FillRect(const r: TRect; c: TColor);
begin
  glDisable(GL_TEXTURE_2D);
  glColor4ub((c shr 16) and $FF, (c shr 8) and $FF, c and $FF, (c shr 24) and $FF);
  Quad(r.Left, r.Top, r.Right, r.Bottom);
end;

{ ---- coverage sprites (glyphs and 1-bit bitmaps) ---- }

procedure TGLCanvas.DrawSprite(dstX, dstY: LongInt; s: PGlyphSprite; ink: TColor);
var
  tex: GLuint;
  x1, y1: GLfloat;
begin
  if (s^.W <= 0) or (s^.H <= 0) or (Length(s^.Cov) = 0) then exit;

  { upload the 8-bit coverage once as a GL_ALPHA texture, cached in the sprite.
    The texture name is held in Backend as (name + 1), so a valid name never
    collides with nil (0). }
  if s^.Backend = nil then begin
    tex := 0;
    glGenTextures(1, @tex);
    if tex = 0 then exit;
    glBindTexture(GL_TEXTURE_2D, tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_ALPHA, s^.W, s^.H, 0,
      GL_ALPHA, GL_UNSIGNED_BYTE, @s^.Cov[0]);
    s^.Backend := Pointer(PtrUint(tex) + 1);
  end else
    tex := GLuint(PtrUint(s^.Backend) - 1);

  glEnable(GL_TEXTURE_2D);
  glBindTexture(GL_TEXTURE_2D, tex);
  { GL_ALPHA under the default GL_MODULATE env: the quad's glColor supplies the
    ink rgb, the texture supplies the coverage as alpha. }
  glColor4ub((ink shr 16) and $FF, (ink shr 8) and $FF, ink and $FF,
    (ink shr 24) and $FF);
  x1 := dstX + s^.W;
  y1 := dstY + s^.H;
  glBegin(GL_QUADS);
    glTexCoord2f(0, 0); glVertex2f(dstX, dstY);
    glTexCoord2f(1, 0); glVertex2f(x1,   dstY);
    glTexCoord2f(1, 1); glVertex2f(x1,   y1);
    glTexCoord2f(0, 1); glVertex2f(dstX, y1);
  glEnd;
  glDisable(GL_TEXTURE_2D);
end;

procedure TGLCanvas.DoFreeGlyph(s: PGlyphSprite);
var
  tex: GLuint;
begin
  if s^.Backend <> nil then begin
    tex := GLuint(PtrUint(s^.Backend) - 1);
    glDeleteTextures(1, @tex);
    s^.Backend := nil;
  end;
end;

end.
