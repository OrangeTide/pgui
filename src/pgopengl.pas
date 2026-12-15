{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgopengl;

{** A minimal OpenGL entry-point loader, enough for the core-profile GL driver.

  Free Pascal does not always ship its OpenGL units, and a game already owns a
  GL context, so this unit binds no library. It declares the modern GL calls the
  OpenGL draw-list backend (pgbackendgl) and the engine example need, as procedure
  variables, and fills them through a caller-supplied loader. Pass the engine's own address
  getter, such as SDL_GL_GetProcAddress, to PgLoadGL; the unit never names SDL or
  any window system itself.

  The subset is core-profile GL 3.x: shader programs, vertex buffers and arrays,
  uniform state, and classic texture objects, with no fixed-function matrix stack
  or immediate mode. That runs in an OpenGL core context (including the 3.2+ core
  a modern macOS app must request) and maps almost one to one onto GLES 3 and
  WebGL 2, so a driver copied from here ports with little more than a shader
  version change. }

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
  GLboolean  = cuint8;
  GLchar     = AnsiChar;
  GLsizeiptr = PtrInt;
  PGLuint    = ^GLuint;
  PGLint     = ^GLint;
  PGLsizei   = ^GLsizei;
  PGLfloat   = ^GLfloat;
  PGLchar    = PAnsiChar;
  PPGLchar   = ^PAnsiChar;

  {** The engine's GL address getter. SDL_GL_GetProcAddress has this shape. }
  TPgGLGetProc = function(const name: PAnsiChar): Pointer; cdecl;

const
  GL_FALSE                 = 0;
  GL_TRUE                  = 1;
  GL_TRIANGLES             = $0004;
  GL_TRIANGLE_FAN          = $0006;
  GL_TRIANGLE_STRIP        = $0005;
  GL_DEPTH_TEST            = $0B71;
  GL_BLEND                 = $0BE2;
  GL_TEXTURE_2D            = $0DE1;
  GL_SCISSOR_TEST          = $0C11;
  GL_CULL_FACE             = $0B44;
  GL_UNPACK_ALIGNMENT      = $0CF5;
  GL_SRC_ALPHA             = $0302;
  GL_ONE_MINUS_SRC_ALPHA   = $0303;
  GL_FUNC_ADD              = $8006;
  GL_UNPACK_ROW_LENGTH     = $0CF2;
  GL_COLOR_BUFFER_BIT      = $4000;
  GL_DEPTH_BUFFER_BIT      = $0100;
  GL_TEXTURE_MAG_FILTER    = $2800;
  GL_TEXTURE_MIN_FILTER    = $2801;
  GL_TEXTURE_WRAP_S        = $2802;
  GL_TEXTURE_WRAP_T        = $2803;
  GL_NEAREST               = $2600;
  GL_LINEAR                = $2601;
  GL_CLAMP_TO_EDGE         = $812F;
  GL_RED                   = $1903;
  GL_R8                    = $8229;
  GL_RGB                   = $1907;
  GL_RGBA                  = $1908;
  GL_RGBA8                 = $8058;
  GL_BGRA                  = $80E1;
  GL_UNSIGNED_BYTE         = $1401;
  GL_UNSIGNED_INT_8_8_8_8_REV = $8367;
  GL_UNSIGNED_SHORT        = $1403;
  GL_FLOAT                 = $1406;
  GL_NO_ERROR              = 0;
  GL_TEXTURE0              = $84C0;

  { state-query names, for saving and restoring the caller's GL state }
  GL_VIEWPORT              = $0BA2;
  GL_SCISSOR_BOX           = $0C10;
  GL_BLEND_SRC_RGB         = $80C9;
  GL_BLEND_DST_RGB         = $80C8;
  GL_BLEND_SRC_ALPHA       = $80CB;
  GL_BLEND_DST_ALPHA       = $80CA;
  GL_CURRENT_PROGRAM       = $8B8D;
  GL_VERTEX_ARRAY_BINDING  = $85B5;
  GL_ARRAY_BUFFER_BINDING  = $8894;
  GL_TEXTURE_BINDING_2D    = $8069;
  GL_ACTIVE_TEXTURE        = $84E0;
  GL_BLEND_EQUATION_RGB    = $8009;
  GL_BLEND_EQUATION_ALPHA  = $883D;

  GL_ARRAY_BUFFER          = $8892;
  GL_ELEMENT_ARRAY_BUFFER  = $8893;
  GL_STREAM_DRAW           = $88E0;
  GL_STATIC_DRAW           = $88E4;
  GL_DYNAMIC_DRAW          = $88E8;

  GL_FRAGMENT_SHADER       = $8B30;
  GL_VERTEX_SHADER         = $8B31;
  GL_COMPILE_STATUS        = $8B81;
  GL_LINK_STATUS           = $8B82;
  GL_INFO_LOG_LENGTH       = $8B84;

var
  { per-frame state and clears }
  glClearColor:    procedure(r, g, b, a: GLclampf); cdecl;
  glClear:         procedure(mask: GLbitfield); cdecl;
  glViewport:      procedure(x, y: GLint; w, h: GLsizei); cdecl;
  glEnable:        procedure(cap: GLenum); cdecl;
  glDisable:       procedure(cap: GLenum); cdecl;
  glBlendFunc:     procedure(sfactor, dfactor: GLenum); cdecl;
  glBlendFuncSeparate: procedure(srcRGB, dstRGB, srcAlpha, dstAlpha: GLenum); cdecl;
  glBlendEquationSeparate: procedure(modeRGB, modeAlpha: GLenum); cdecl;
  glScissor:       procedure(x, y: GLint; w, h: GLsizei); cdecl;
  glPixelStorei:   procedure(pname: GLenum; param: GLint); cdecl;
  glGetIntegerv:   procedure(pname: GLenum; params: PGLint); cdecl;
  glIsEnabled:     function(cap: GLenum): GLboolean; cdecl;
  glReadPixels:    procedure(x, y: GLint; w, h: GLsizei; format, typ: GLenum;
                     pixels: Pointer); cdecl;
  glFinish:        procedure; cdecl;
  glGetError:      function: GLenum; cdecl;

  { textures }
  glGenTextures:   procedure(n: GLsizei; textures: PGLuint); cdecl;
  glDeleteTextures: procedure(n: GLsizei; textures: PGLuint); cdecl;
  glBindTexture:   procedure(target: GLenum; texture: GLuint); cdecl;
  glActiveTexture: procedure(texture: GLenum); cdecl;
  glTexImage2D:    procedure(target: GLenum; level, internalformat: GLint;
                     w, h: GLsizei; border: GLint; format, typ: GLenum;
                     pixels: Pointer); cdecl;
  glTexParameteri: procedure(target, pname: GLenum; param: GLint); cdecl;

  { buffers and vertex arrays }
  glGenBuffers:      procedure(n: GLsizei; buffers: PGLuint); cdecl;
  glDeleteBuffers:   procedure(n: GLsizei; buffers: PGLuint); cdecl;
  glBindBuffer:      procedure(target: GLenum; buffer: GLuint); cdecl;
  glBufferData:      procedure(target: GLenum; size: GLsizeiptr; data: Pointer;
                       usage: GLenum); cdecl;
  glBufferSubData:   procedure(target: GLenum; offset, size: GLsizeiptr;
                       data: Pointer); cdecl;
  glGenVertexArrays: procedure(n: GLsizei; arrays: PGLuint); cdecl;
  glDeleteVertexArrays: procedure(n: GLsizei; arrays: PGLuint); cdecl;
  glBindVertexArray: procedure(arr: GLuint); cdecl;
  glEnableVertexAttribArray: procedure(index: GLuint); cdecl;
  glVertexAttribPointer: procedure(index: GLuint; size: GLint; typ: GLenum;
                           normalized: GLboolean; stride: GLsizei;
                           ptr: Pointer); cdecl;
  glDrawArrays:      procedure(mode: GLenum; first: GLint; count: GLsizei); cdecl;
  glDrawElements:    procedure(mode: GLenum; count: GLsizei; typ: GLenum;
                       const indices: Pointer); cdecl;
  glDrawElementsBaseVertex: procedure(mode: GLenum; count: GLsizei; typ: GLenum;
                       const indices: Pointer; basevertex: GLint); cdecl;

  { shaders and programs }
  glCreateShader:  function(shaderType: GLenum): GLuint; cdecl;
  glShaderSource:  procedure(shader: GLuint; count: GLsizei; const str: PPGLchar;
                     const length: PGLint); cdecl;
  glCompileShader: procedure(shader: GLuint); cdecl;
  glGetShaderiv:   procedure(shader: GLuint; pname: GLenum; params: PGLint); cdecl;
  glGetShaderInfoLog: procedure(shader: GLuint; bufSize: GLsizei;
                        length: PGLsizei; infoLog: PGLchar); cdecl;
  glDeleteShader:  procedure(shader: GLuint); cdecl;
  glCreateProgram: function: GLuint; cdecl;
  glAttachShader:  procedure(prog, shader: GLuint); cdecl;
  glLinkProgram:   procedure(prog: GLuint); cdecl;
  glGetProgramiv:  procedure(prog: GLuint; pname: GLenum; params: PGLint); cdecl;
  glGetProgramInfoLog: procedure(prog: GLuint; bufSize: GLsizei;
                         length: PGLsizei; infoLog: PGLchar); cdecl;
  glUseProgram:    procedure(prog: GLuint); cdecl;
  glDeleteProgram: procedure(prog: GLuint); cdecl;
  glGetUniformLocation: function(prog: GLuint; const name: PGLchar): GLint; cdecl;
  glUniform1i:     procedure(location, v0: GLint); cdecl;
  glUniform4f:     procedure(location: GLint; v0, v1, v2, v3: GLfloat); cdecl;
  glUniformMatrix4fv: procedure(location: GLint; count: GLsizei;
                        transpose: GLboolean; const value: PGLfloat); cdecl;

{** Bind every entry point above through get. Returns False, and leaves the
  variables it could not resolve nil, if any call is missing from the context
  (an old or compatibility-only context that lacks the core-profile calls). }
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
  Pointer(glBlendFuncSeparate) := Bind('glBlendFuncSeparate');
  Pointer(glBlendEquationSeparate) := Bind('glBlendEquationSeparate');
  Pointer(glScissor)        := Bind('glScissor');
  Pointer(glPixelStorei)    := Bind('glPixelStorei');
  Pointer(glGetIntegerv)    := Bind('glGetIntegerv');
  Pointer(glIsEnabled)      := Bind('glIsEnabled');
  Pointer(glReadPixels)     := Bind('glReadPixels');
  Pointer(glFinish)         := Bind('glFinish');
  Pointer(glGetError)       := Bind('glGetError');

  Pointer(glGenTextures)    := Bind('glGenTextures');
  Pointer(glDeleteTextures) := Bind('glDeleteTextures');
  Pointer(glBindTexture)    := Bind('glBindTexture');
  Pointer(glActiveTexture)  := Bind('glActiveTexture');
  Pointer(glTexImage2D)     := Bind('glTexImage2D');
  Pointer(glTexParameteri)  := Bind('glTexParameteri');

  Pointer(glGenBuffers)     := Bind('glGenBuffers');
  Pointer(glDeleteBuffers)  := Bind('glDeleteBuffers');
  Pointer(glBindBuffer)     := Bind('glBindBuffer');
  Pointer(glBufferData)     := Bind('glBufferData');
  Pointer(glBufferSubData)  := Bind('glBufferSubData');
  Pointer(glGenVertexArrays) := Bind('glGenVertexArrays');
  Pointer(glDeleteVertexArrays) := Bind('glDeleteVertexArrays');
  Pointer(glBindVertexArray) := Bind('glBindVertexArray');
  Pointer(glEnableVertexAttribArray) := Bind('glEnableVertexAttribArray');
  Pointer(glVertexAttribPointer) := Bind('glVertexAttribPointer');
  Pointer(glDrawArrays)     := Bind('glDrawArrays');
  Pointer(glDrawElements)   := Bind('glDrawElements');
  Pointer(glDrawElementsBaseVertex) := Bind('glDrawElementsBaseVertex');

  Pointer(glCreateShader)   := Bind('glCreateShader');
  Pointer(glShaderSource)   := Bind('glShaderSource');
  Pointer(glCompileShader)  := Bind('glCompileShader');
  Pointer(glGetShaderiv)    := Bind('glGetShaderiv');
  Pointer(glGetShaderInfoLog) := Bind('glGetShaderInfoLog');
  Pointer(glDeleteShader)   := Bind('glDeleteShader');
  Pointer(glCreateProgram)  := Bind('glCreateProgram');
  Pointer(glAttachShader)   := Bind('glAttachShader');
  Pointer(glLinkProgram)    := Bind('glLinkProgram');
  Pointer(glGetProgramiv)   := Bind('glGetProgramiv');
  Pointer(glGetProgramInfoLog) := Bind('glGetProgramInfoLog');
  Pointer(glUseProgram)     := Bind('glUseProgram');
  Pointer(glDeleteProgram)  := Bind('glDeleteProgram');
  Pointer(glGetUniformLocation) := Bind('glGetUniformLocation');
  Pointer(glUniform1i)      := Bind('glUniform1i');
  Pointer(glUniform4f)      := Bind('glUniform4f');
  Pointer(glUniformMatrix4fv) := Bind('glUniformMatrix4fv');
  PgLoadGL := ok;
end;

end.
