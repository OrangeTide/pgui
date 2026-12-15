{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgbackendgl;

{** The OpenGL backend for the retained draw-list seam: the worked reference.

  This replays one recorded frame (pgdrawlist.TPgDrawData) through a core-profile
  OpenGL 3.3 context the game already owns. It is the smallest complete driver on
  the seam, so a port to another API (Vulkan, Direct3D 12, Metal) can follow its
  shape step for step. The whole driver is: one shader, one vertex buffer, one
  index buffer, one atlas texture, and a loop over the commands.

  The contract a backend meets, in the order RenderFrame does it:

    1. Build its GPU objects lazily on the first frame. No GL context exists when
       the canvas is constructed, so the program, buffers, and texture are made
       on first use, not in a constructor.
    2. Upload the atlas only when its version changed. dd.AtlasVersion is bumped
       by the recorder when a new glyph packs; a backend keeps the version it
       last uploaded and re-uploads only on a change. The atlas is one 8-bit
       (GL_R8) coverage texture.
    3. Upload the frame's vertices and indices.
    4. Set one orthographic transform from the surface size, origin top-left,
       and enable alpha blending. GL's clip space is y-up with the framebuffer
       origin bottom-left, so the projection flips y and the per-command scissor
       flips against the surface height. Vulkan, D3D12, and Metal are y-down with
       a top-left origin and need neither flip; that is the one line a port
       changes here.
    5. For each command, set the scissor to its clip and draw its index range
       with the command's base vertex. 16-bit indices are relative to BaseVertex,
       so glDrawElementsBaseVertex (core since 3.2) offsets them.

  One shader serves solids and text with no branch: the fragment colour is the
  vertex colour with its alpha scaled by the atlas coverage sampled at the
  vertex's texture coordinate. A solid fill samples the atlas's reserved white
  texel, where coverage is 1, so the scale is 1 and the colour comes through
  flat; a glyph samples its coverage. The vertex colour is a straight
  (non-premultiplied) R8G8B8A8 value the blend func composites.

  The backend borrows the context current on the calling thread, the same thread
  every frame. It owns the program, buffers, and atlas texture it builds and
  frees them in Destroy, so a GL context must still be current then.

  State. RenderFrame reads back every piece of GL state it changes (the bound
  program, VAO, array buffer, active unit and its 2D texture, the blend function
  and equation and the blend, cull, depth-test, and scissor-test enables, the
  unpack alignment and row length, the viewport, and the scissor box) and
  restores it before it returns, so a game that owns the context finds it exactly
  as it left it. The blend equation is forced to GL_FUNC_ADD and the unpack row
  length to 0 for the duration, so the GUI composites and the atlas uploads
  correctly whatever the caller left set. That read-back costs a little per
  frame, which an embedded GUI drawn once a frame does not notice.

  Assumptions. The GUI is drawn over the whole framebuffer: RenderFrame sets the
  viewport to the surface size and maps surface pixels straight to clip space,
  so a caller that wants the GUI in a sub-rectangle renders to its own target
  and composites the result. Blending is straight (non-premultiplied) alpha into
  a linear (non-sRGB) framebuffer; a GL_FRAMEBUFFER_SRGB target would blend the
  coverage in the wrong space. The vertex and index buffers are re-uploaded whole
  each frame with GL_STREAM_DRAW, which orphans the old storage, the plain idiom
  for per-frame geometry. }

{$mode objfpc}{$H+}
{$pointermath on}

interface

uses
  pgcanvas, pgdrawlist, pgopengl;

type
  TGLBackend = class(TPgDrawBackend)
  private
    FReady:  Boolean;        { program, buffers, and texture built and valid }
    FProg:   GLuint;         { the coverage program (solids and glyphs) }
    FImgProg: GLuint;        { the image program (colour sprites) }
    FVao:    GLuint;
    FVbo:    GLuint;
    FEbo:    GLuint;
    FTex:    GLuint;         { the atlas coverage texture }
    FTexVersion: LongInt;    { atlas version last uploaded, -1 before any }
    FuProj:  GLint;
    FuTex:   GLint;
    FuImgProj: GLint;
    FuImgTex:  GLint;
    FProj:   array[0..15] of GLfloat;
    FImages: array of TImage;   { images uploaded, to free their textures on destroy }
    procedure EnsureBuilt;
    procedure SetProjection(w, h: LongInt);
    function  ImageTexture(img: TImage): GLuint;
  public
    constructor Create;
    destructor Destroy; override;
    procedure RenderFrame(const dd: TPgDrawData); override;
  end;

implementation

const
  VertexSrc =
    '#version 330 core'#10 +
    'layout(location=0) in vec2 aPos;'#10 +
    'layout(location=1) in vec2 aUV;'#10 +
    'layout(location=2) in vec4 aColor;'#10 +
    'uniform mat4 uProj;'#10 +
    'out vec2 vUV;'#10 +
    'out vec4 vColor;'#10 +
    'void main() {'#10 +
    '  vUV = aUV;'#10 +
    '  vColor = aColor;'#10 +
    '  gl_Position = uProj * vec4(aPos, 0.0, 1.0);'#10 +
    '}'#10;

  FragmentSrc =
    '#version 330 core'#10 +
    'in vec2 vUV;'#10 +
    'in vec4 vColor;'#10 +
    'out vec4 fragColor;'#10 +
    'uniform sampler2D uTex;'#10 +
    'void main() {'#10 +
    '  float cov = texture(uTex, vUV).r;'#10 +
    '  fragColor = vec4(vColor.rgb, vColor.a * cov);'#10 +
    '}'#10;

  { the image program's fragment shader: sample the bound RGBA image and multiply
    by the vertex colour, which carries the tint. The vertex shader is shared. }
  ImageFragmentSrc =
    '#version 330 core'#10 +
    'in vec2 vUV;'#10 +
    'in vec4 vColor;'#10 +
    'out vec4 fragColor;'#10 +
    'uniform sampler2D uTex;'#10 +
    'void main() {'#10 +
    '  fragColor = texture(uTex, vUV) * vColor;'#10 +
    '}'#10;

{ ---- shader build ---- }

function CompileShader(shaderType: GLenum; const src: AnsiString): GLuint;
var
  sh: GLuint;
  p: PAnsiChar;
  status: GLint;
  log: array[0..1023] of AnsiChar;
begin
  sh := glCreateShader(shaderType);
  p := PAnsiChar(src);
  glShaderSource(sh, 1, @p, nil);
  glCompileShader(sh);
  status := 0;
  glGetShaderiv(sh, GL_COMPILE_STATUS, @status);
  if status = 0 then begin
    glGetShaderInfoLog(sh, SizeOf(log), nil, @log[0]);
    WriteLn(StdErr, 'pgbackendgl: shader compile failed: ', PAnsiChar(@log[0]));
    glDeleteShader(sh);
    CompileShader := 0;
    exit;
  end;
  CompileShader := sh;
end;

function BuildProgram(const vsrc, fsrc: AnsiString): GLuint;
var
  vs, fs, prog: GLuint;
  status: GLint;
  log: array[0..1023] of AnsiChar;
begin
  BuildProgram := 0;
  vs := CompileShader(GL_VERTEX_SHADER, vsrc);
  if vs = 0 then exit;
  fs := CompileShader(GL_FRAGMENT_SHADER, fsrc);
  if fs = 0 then begin glDeleteShader(vs); exit; end;
  prog := glCreateProgram();
  glAttachShader(prog, vs);
  glAttachShader(prog, fs);
  glLinkProgram(prog);
  glDeleteShader(vs);
  glDeleteShader(fs);
  status := 0;
  glGetProgramiv(prog, GL_LINK_STATUS, @status);
  if status = 0 then begin
    glGetProgramInfoLog(prog, SizeOf(log), nil, @log[0]);
    WriteLn(StdErr, 'pgbackendgl: program link failed: ', PAnsiChar(@log[0]));
    glDeleteProgram(prog);
    exit;
  end;
  BuildProgram := prog;
end;

{ ---- lifetime ---- }

constructor TGLBackend.Create;
begin
  inherited Create;
  FReady := False;
  FProg := 0; FImgProg := 0; FVao := 0; FVbo := 0; FEbo := 0; FTex := 0;
  FTexVersion := -1;
end;

procedure TGLBackend.EnsureBuilt;
begin
  if FReady or (FProg <> 0) then exit;
  FProg := BuildProgram(VertexSrc, FragmentSrc);
  if FProg = 0 then exit;            { stays not ready; RenderFrame becomes a no-op }
  FuProj := glGetUniformLocation(FProg, 'uProj');
  FuTex := glGetUniformLocation(FProg, 'uTex');
  FImgProg := BuildProgram(VertexSrc, ImageFragmentSrc);
  if FImgProg = 0 then exit;         { stays not ready }
  FuImgProj := glGetUniformLocation(FImgProg, 'uProj');
  FuImgTex := glGetUniformLocation(FImgProg, 'uTex');

  glGenVertexArrays(1, @FVao);
  glGenBuffers(1, @FVbo);
  glGenBuffers(1, @FEbo);
  glBindVertexArray(FVao);
  glBindBuffer(GL_ARRAY_BUFFER, FVbo);
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, FEbo);
  { the TPgVertex layout: vec2 position, vec2 texcoord, 4 normalized bytes colour }
  glEnableVertexAttribArray(0);
  glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, SizeOf(TPgVertex), Pointer(0));
  glEnableVertexAttribArray(1);
  glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, SizeOf(TPgVertex),
    Pointer(2 * SizeOf(GLfloat)));
  glEnableVertexAttribArray(2);
  glVertexAttribPointer(2, 4, GL_UNSIGNED_BYTE, GL_TRUE, SizeOf(TPgVertex),
    Pointer(4 * SizeOf(GLfloat)));
  glBindVertexArray(0);

  glGenTextures(1, @FTex);
  glBindTexture(GL_TEXTURE_2D, FTex);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
  FReady := True;
end;

destructor TGLBackend.Destroy;
var
  i: LongInt;
  t: GLuint;
begin
  { free the image textures this backend built; the context is still current, as
    the owner destroys the backend before the context. Images are assumed to
    outlive the backend, so clearing their Backend here is safe. }
  for i := 0 to High(FImages) do
    if (FImages[i] <> nil) and (FImages[i].Backend <> nil) then begin
      t := GLuint(PtrUint(FImages[i].Backend));
      glDeleteTextures(1, @t);
      FImages[i].Backend := nil;
    end;
  if FTex <> 0 then glDeleteTextures(1, @FTex);
  if FEbo <> 0 then glDeleteBuffers(1, @FEbo);
  if FVbo <> 0 then glDeleteBuffers(1, @FVbo);
  if FVao <> 0 then glDeleteVertexArrays(1, @FVao);
  if FImgProg <> 0 then glDeleteProgram(FImgProg);
  if FProg <> 0 then glDeleteProgram(FProg);
  inherited Destroy;
end;

{ the GL texture for img, built and cached in img.Backend on first use. The
  pixels are the TColor layout (0xAARRGGBB); GL_BGRA with 8_8_8_8_REV uploads
  that packed word with no byte shuffling, on either endianness. }
function TGLBackend.ImageTexture(img: TImage): GLuint;
var
  tex: GLuint;
  filt: GLint;
begin
  if img.Backend <> nil then begin
    ImageTexture := GLuint(PtrUint(img.Backend));
    exit;
  end;
  glGenTextures(1, @tex);
  glBindTexture(GL_TEXTURE_2D, tex);
  glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
  glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, img.W, img.H, 0,
    GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, @img.Pixels[0]);
  if img.Filter = ifLinear then filt := GL_LINEAR else filt := GL_NEAREST;
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filt);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filt);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
  img.Backend := Pointer(PtrUint(tex));
  SetLength(FImages, Length(FImages) + 1);
  FImages[High(FImages)] := img;
  ImageTexture := tex;
end;

{ ---- frame ---- }

procedure TGLBackend.SetProjection(w, h: LongInt);
begin
  { orthographic, origin top-left, y down in surface pixels, mapped to GL clip
    space (y up), column-major. }
  FillChar(FProj, SizeOf(FProj), 0);
  FProj[0]  := 2.0 / w;
  FProj[5]  := -2.0 / h;
  FProj[10] := -1.0;
  FProj[12] := -1.0;
  FProj[13] := 1.0;
  FProj[15] := 1.0;
end;

{ The caller's GL state that RenderFrame changes, read back so RenderFrame can
  put it all the way back before it returns. }
type
  TSavedGL = record
    Prog, Vao, ArrayBuf, ActiveTex, Tex2D: GLint;
    UnpackAlign, UnpackRow: GLint;
    BlendSrcRGB, BlendDstRGB, BlendSrcA, BlendDstA: GLint;
    BlendEqRGB, BlendEqA: GLint;
    Viewport, Scissor: array[0..3] of GLint;
    EnBlend, EnCull, EnDepth, EnScissor: GLboolean;
  end;

procedure SaveGL(out s: TSavedGL);
begin
  glGetIntegerv(GL_ACTIVE_TEXTURE, @s.ActiveTex);
  glActiveTexture(GL_TEXTURE0);
  glGetIntegerv(GL_TEXTURE_BINDING_2D, @s.Tex2D);
  glGetIntegerv(GL_CURRENT_PROGRAM, @s.Prog);
  glGetIntegerv(GL_VERTEX_ARRAY_BINDING, @s.Vao);
  glGetIntegerv(GL_ARRAY_BUFFER_BINDING, @s.ArrayBuf);
  glGetIntegerv(GL_UNPACK_ALIGNMENT, @s.UnpackAlign);
  glGetIntegerv(GL_UNPACK_ROW_LENGTH, @s.UnpackRow);
  glGetIntegerv(GL_BLEND_SRC_RGB, @s.BlendSrcRGB);
  glGetIntegerv(GL_BLEND_DST_RGB, @s.BlendDstRGB);
  glGetIntegerv(GL_BLEND_SRC_ALPHA, @s.BlendSrcA);
  glGetIntegerv(GL_BLEND_DST_ALPHA, @s.BlendDstA);
  glGetIntegerv(GL_BLEND_EQUATION_RGB, @s.BlendEqRGB);
  glGetIntegerv(GL_BLEND_EQUATION_ALPHA, @s.BlendEqA);
  glGetIntegerv(GL_VIEWPORT, @s.Viewport[0]);
  glGetIntegerv(GL_SCISSOR_BOX, @s.Scissor[0]);
  s.EnBlend   := glIsEnabled(GL_BLEND);
  s.EnCull    := glIsEnabled(GL_CULL_FACE);
  s.EnDepth   := glIsEnabled(GL_DEPTH_TEST);
  s.EnScissor := glIsEnabled(GL_SCISSOR_TEST);
end;

procedure SetCap(cap: GLenum; on_: GLboolean);
begin
  if on_ <> GL_FALSE then glEnable(cap) else glDisable(cap);
end;

procedure RestoreGL(const s: TSavedGL);
begin
  glUseProgram(GLuint(s.Prog));
  { active unit is still GL_TEXTURE0 here (SaveGL left it so); restore unit 0's
    binding, then the caller's active unit. }
  glBindTexture(GL_TEXTURE_2D, GLuint(s.Tex2D));
  glActiveTexture(GLenum(s.ActiveTex));
  glBindVertexArray(GLuint(s.Vao));
  glBindBuffer(GL_ARRAY_BUFFER, GLuint(s.ArrayBuf));
  glBlendFuncSeparate(GLenum(s.BlendSrcRGB), GLenum(s.BlendDstRGB),
    GLenum(s.BlendSrcA), GLenum(s.BlendDstA));
  glBlendEquationSeparate(GLenum(s.BlendEqRGB), GLenum(s.BlendEqA));
  SetCap(GL_BLEND, s.EnBlend);
  SetCap(GL_CULL_FACE, s.EnCull);
  SetCap(GL_DEPTH_TEST, s.EnDepth);
  SetCap(GL_SCISSOR_TEST, s.EnScissor);
  glPixelStorei(GL_UNPACK_ALIGNMENT, s.UnpackAlign);
  glPixelStorei(GL_UNPACK_ROW_LENGTH, s.UnpackRow);
  glViewport(s.Viewport[0], s.Viewport[1], s.Viewport[2], s.Viewport[3]);
  glScissor(s.Scissor[0], s.Scissor[1], s.Scissor[2], s.Scissor[3]);
end;

procedure TGLBackend.RenderFrame(const dd: TPgDrawData);
var
  i: LongInt;
  cmd: TPgDrawCmd;
  sv: TSavedGL;
  imgMode, imgProjSet: Boolean;
  boundImg: TImage;
begin
  EnsureBuilt;
  if not FReady then exit;

  { Save every piece of GL state the body changes and put it all back at the
    end, so a game that owns the context finds it untouched. SaveGL leaves the
    active texture unit at GL_TEXTURE0, which the atlas upload and the draw rely
    on. The finally runs on the no-geometry early-out too. }
  SaveGL(sv);
  try
    if dd.AtlasVersion <> FTexVersion then begin
      glBindTexture(GL_TEXTURE_2D, FTex);
      glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
      glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);   { rows are tightly packed }
      glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, dd.AtlasW, dd.AtlasH, 0,
        GL_RED, GL_UNSIGNED_BYTE, dd.AtlasPixels);
      FTexVersion := dd.AtlasVersion;
    end;
    if (dd.VertCount = 0) or (dd.CmdCount = 0) then exit;

    glBindVertexArray(FVao);
    glBindBuffer(GL_ARRAY_BUFFER, FVbo);
    glBufferData(GL_ARRAY_BUFFER, dd.VertCount * SizeOf(TPgVertex), dd.Verts,
      GL_STREAM_DRAW);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, FEbo);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, dd.IdxCount * SizeOf(Word), dd.Idx,
      GL_STREAM_DRAW);

    glViewport(0, 0, dd.SurfW, dd.SurfH);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glBlendEquationSeparate(GL_FUNC_ADD, GL_FUNC_ADD);
    glEnable(GL_SCISSOR_TEST);

    { start in coverage mode: the coverage program with the atlas on unit 0.
      SetProjection is computed once; the image program picks it up lazily the
      first time an image command switches to it. }
    SetProjection(dd.SurfW, dd.SurfH);
    glActiveTexture(GL_TEXTURE0);
    glUseProgram(FProg);
    glUniformMatrix4fv(FuProj, 1, GL_FALSE, @FProj[0]);
    glUniform1i(FuTex, 0);
    glBindTexture(GL_TEXTURE_2D, FTex);
    imgMode := False;
    imgProjSet := False;
    boundImg := nil;

    for i := 0 to dd.CmdCount - 1 do begin
      cmd := dd.Cmds[i];
      if cmd.IdxCount = 0 then continue;

      { pick the program and texture for this command: the coverage atlas, or the
        command's own image. Switches happen only on a change, so a run of
        coverage commands (the common case) binds nothing extra. }
      if cmd.Img = nil then begin
        if imgMode then begin
          glUseProgram(FProg);
          glBindTexture(GL_TEXTURE_2D, FTex);
          imgMode := False;
        end;
      end else begin
        if not imgMode then begin
          glUseProgram(FImgProg);
          if not imgProjSet then begin
            glUniformMatrix4fv(FuImgProj, 1, GL_FALSE, @FProj[0]);
            glUniform1i(FuImgTex, 0);
            imgProjSet := True;
          end;
          imgMode := True;
          boundImg := nil;   { unit 0 holds the atlas or another image; rebind }
        end;
        if cmd.Img <> boundImg then begin
          glBindTexture(GL_TEXTURE_2D, ImageTexture(cmd.Img));
          boundImg := cmd.Img;
        end;
      end;

      { GL scissor is framebuffer pixels from the bottom-left; flip the top-left
        surface rect against the surface height. }
      glScissor(cmd.Clip.Left, dd.SurfH - cmd.Clip.Bottom,
        RectW(cmd.Clip), RectH(cmd.Clip));
      glDrawElementsBaseVertex(GL_TRIANGLES, cmd.IdxCount, GL_UNSIGNED_SHORT,
        Pointer(PtrUint(cmd.IdxOffset) * SizeOf(Word)), cmd.BaseVertex);
    end;
  finally
    RestoreGL(sv);
  end;
end;

end.
