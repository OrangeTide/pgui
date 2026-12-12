{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgopengl;

{** A minimal OpenGL entry-point loader, enough for the direct GL canvas.

  Free Pascal does not always ship its OpenGL units, and a game already owns a
  GL context, so this unit binds no library. It declares the handful of GL 1.x
  fixed-function calls the direct canvas (pgcanvasgl) and the engine example
  need, as procedure variables, and fills them through a caller-supplied loader.
  Pass the engine's own address getter, such as SDL_GL_GetProcAddress, to
  PgLoadGL; the unit never names SDL or any window system itself.

  Only the compatibility-profile subset is bound: immediate-mode quads, the
  fixed-function matrix stack, and classic texture objects. That keeps a glyph a
  single GL_ALPHA texture tinted by glColor, the same shape the SDL canvas uses,
  and it runs on the 2.1 context macOS gives a legacy app and on Mesa's software
  path under a headless X server. }

{$mode objfpc}{$H+}
{$packrecords c}

interface

uses
  ctypes;

type
  GLenum     = cuint;
  GLbitfield = cuint;
  GLuint     = cuint;
  GLint      = cint;
  GLsizei    = cint;
  GLfloat    = cfloat;
  GLclampf   = cfloat;
  GLdouble   = cdouble;
  GLubyte    = cuint8;
  PGLuint    = ^GLuint;

  {** The engine's GL address getter. SDL_GL_GetProcAddress has this shape. }
  TPgGLGetProc = function(const name: PAnsiChar): Pointer; cdecl;

const
  { enough of the GL enumerant set for the calls below }
  GL_FALSE                 = 0;
  GL_TRUE                  = 1;
  GL_TRIANGLES             = $0004;
  GL_QUADS                 = $0007;
  GL_DEPTH_TEST            = $0B71;
  GL_BLEND                 = $0BE2;
  GL_TEXTURE_2D            = $0DE1;
  GL_SCISSOR_TEST          = $0C11;
  GL_UNPACK_ALIGNMENT      = $0CF5;
  GL_SRC_ALPHA             = $0302;
  GL_ONE_MINUS_SRC_ALPHA   = $0303;
  GL_COLOR_BUFFER_BIT      = $4000;
  GL_DEPTH_BUFFER_BIT      = $0100;
  GL_MODELVIEW             = $1700;
  GL_PROJECTION            = $1701;
  GL_TEXTURE_MAG_FILTER    = $2800;
  GL_TEXTURE_MIN_FILTER    = $2801;
  GL_TEXTURE_WRAP_S        = $2802;
  GL_TEXTURE_WRAP_T        = $2803;
  GL_NEAREST               = $2600;
  GL_LINEAR                = $2601;
  GL_CLAMP_TO_EDGE         = $812F;
  GL_ALPHA                 = $1906;
  GL_RGB                   = $1907;
  GL_RGBA                  = $1908;
  GL_UNSIGNED_BYTE         = $1401;
  GL_NO_ERROR              = 0;

var
  glClearColor:    procedure(r, g, b, a: GLclampf); cdecl;
  glClear:         procedure(mask: GLbitfield); cdecl;
  glViewport:      procedure(x, y: GLint; w, h: GLsizei); cdecl;
  glEnable:        procedure(cap: GLenum); cdecl;
  glDisable:       procedure(cap: GLenum); cdecl;
  glBlendFunc:     procedure(sfactor, dfactor: GLenum); cdecl;
  glScissor:       procedure(x, y: GLint; w, h: GLsizei); cdecl;
  glMatrixMode:    procedure(mode: GLenum); cdecl;
  glLoadIdentity:  procedure; cdecl;
  glOrtho:         procedure(l, r, b, t, n, f: GLdouble); cdecl;
  glPushMatrix:    procedure; cdecl;
  glPopMatrix:     procedure; cdecl;
  glRotatef:       procedure(angle, x, y, z: GLfloat); cdecl;
  glBegin:         procedure(mode: GLenum); cdecl;
  glEnd:           procedure; cdecl;
  glColor4ub:      procedure(r, g, b, a: GLubyte); cdecl;
  glColor4f:       procedure(r, g, b, a: GLfloat); cdecl;
  glVertex2f:      procedure(x, y: GLfloat); cdecl;
  glTexCoord2f:    procedure(s, t: GLfloat); cdecl;
  glGenTextures:   procedure(n: GLsizei; textures: PGLuint); cdecl;
  glDeleteTextures: procedure(n: GLsizei; textures: PGLuint); cdecl;
  glBindTexture:   procedure(target: GLenum; texture: GLuint); cdecl;
  glTexImage2D:    procedure(target: GLenum; level, internalformat: GLint;
                     w, h: GLsizei; border: GLint; format, typ: GLenum;
                     pixels: Pointer); cdecl;
  glTexParameteri: procedure(target, pname: GLenum; param: GLint); cdecl;
  glPixelStorei:   procedure(pname: GLenum; param: GLint); cdecl;
  glReadPixels:    procedure(x, y: GLint; w, h: GLsizei; format, typ: GLenum;
                     pixels: Pointer); cdecl;
  glFinish:        procedure; cdecl;
  glGetError:      function: GLenum; cdecl;

{** Bind every entry point above through get. Returns False, and leaves the
  variables it could not resolve nil, if any call is missing from the context. }
function PgLoadGL(get: TPgGLGetProc): Boolean;

implementation

function PgLoadGL(get: TPgGLGetProc): Boolean;
var
  ok: Boolean;

  function Bind(const name: PAnsiChar): Pointer;
  begin
    Bind := get(name);
    if Bind = nil then ok := False;
  end;

begin
  ok := True;
  Pointer(glClearColor)     := Bind('glClearColor');
  Pointer(glClear)          := Bind('glClear');
  Pointer(glViewport)       := Bind('glViewport');
  Pointer(glEnable)         := Bind('glEnable');
  Pointer(glDisable)        := Bind('glDisable');
  Pointer(glBlendFunc)      := Bind('glBlendFunc');
  Pointer(glScissor)        := Bind('glScissor');
  Pointer(glMatrixMode)     := Bind('glMatrixMode');
  Pointer(glLoadIdentity)   := Bind('glLoadIdentity');
  Pointer(glOrtho)          := Bind('glOrtho');
  Pointer(glPushMatrix)     := Bind('glPushMatrix');
  Pointer(glPopMatrix)      := Bind('glPopMatrix');
  Pointer(glRotatef)        := Bind('glRotatef');
  Pointer(glBegin)          := Bind('glBegin');
  Pointer(glEnd)            := Bind('glEnd');
  Pointer(glColor4ub)       := Bind('glColor4ub');
  Pointer(glColor4f)        := Bind('glColor4f');
  Pointer(glVertex2f)       := Bind('glVertex2f');
  Pointer(glTexCoord2f)     := Bind('glTexCoord2f');
  Pointer(glGenTextures)    := Bind('glGenTextures');
  Pointer(glDeleteTextures) := Bind('glDeleteTextures');
  Pointer(glBindTexture)    := Bind('glBindTexture');
  Pointer(glTexImage2D)     := Bind('glTexImage2D');
  Pointer(glTexParameteri)  := Bind('glTexParameteri');
  Pointer(glPixelStorei)    := Bind('glPixelStorei');
  Pointer(glReadPixels)     := Bind('glReadPixels');
  Pointer(glFinish)         := Bind('glFinish');
  Pointer(glGetError)       := Bind('glGetError');
  PgLoadGL := ok;
end;

end.
