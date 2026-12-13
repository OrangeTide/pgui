{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program enginegl;

{** Driving PGUI the way a game engine would: over the game's own OpenGL.

  This is the direct GL path. SDL opens the window and makes an OpenGL 3.3 core
  context, but PGUI does not touch the SDL 2D renderer: the GUI draws through the
  same core-profile GL the game uses. A spinning triangle animates in the
  workspace background, standing in for the engine's 3D view, drawn with the
  game's own shader, and the PGUI windows float over it.

  The GUI uses the retained draw-list seam: TDrawListCanvas (pgdrawlist) records
  the frame into one vertex and index buffer against one coverage atlas, and
  TGLBackend (pgbackendgl) replays it with core-profile GL in a handful of
  batched draws, no intermediate buffer and no SDL renderer. GL entry points are
  loaded at runtime through SDL_GL_GetProcAddress, so no OpenGL library is linked
  and FPC's GL units are not needed; a real engine loads them its own way.

  Recording and replay are bracketed by the canvas BeginFrame and EndFrame hooks
  that the embed facade calls, so the embedder never names the concrete backend:
  the same loop drives the software canvas or a Vulkan backend. Input is SDL's,
  translated to surface events and fed through the pginput helpers and the
  pgembed facade.

  Run it with `make run-enginegl`. With `--shot` it fixes the triangle at one
  angle, feeds a synthetic click on a button, reads the framebuffer back, and
  writes build/enginegl.ppm, so it checks out headless under a software GL. Pass
  `--theme system7|winxp` to choose the look (default system7). }

{$mode objfpc}{$H+}

uses
  ctypes, Math, SysUtils, sdl3, sdl3util,
  pgcanvas, pgdrawlist, pgbackendgl, pgopengl, pgfont, pgfontembed, pgfontfind,
  pghost, pgwm, pghostembed, pgtheme, pgui, pgapp, pginput, pgembed;

const
  SurfW = 640;
  SurfH = 400;
  ShotAngle = 25.0;   { a fixed triangle angle for the deterministic shot }

var
  win:   PSDL_Window;
  ctx:   SDL_GLContext;
  face:  TFontFace;
  gl:    TGLBackend;
  cv:    TDrawListCanvas;
  theme: TTheme;
  ui:    TEmbeddedUI;
  clicks: LongInt = 0;
  countLabel: TLabel = nil;

  { the game's own scene: a shader program and a streaming buffer for a triangle }
  sceneProg: GLuint = 0;
  sceneVao:  GLuint = 0;
  sceneVbo:  GLuint = 0;

procedure OnBump(sender: TWidget);
begin
  Inc(clicks);
  if countLabel <> nil then
    countLabel.Caption := 'Clicks: ' + IntToStr(clicks);
end;

{ ---- the scene's own tiny core-GL renderer ---- }

function CompileShader(shaderType: GLenum; const src: AnsiString): GLuint;
var
  sh: GLuint;
  p: PAnsiChar;
  status: GLint;
  log: array[0..511] of AnsiChar;
begin
  sh := glCreateShader(shaderType);
  p := PAnsiChar(src);
  glShaderSource(sh, 1, @p, nil);
  glCompileShader(sh);
  status := 0;
  glGetShaderiv(sh, GL_COMPILE_STATUS, @status);
  if status = 0 then begin
    glGetShaderInfoLog(sh, SizeOf(log), nil, @log[0]);
    WriteLn(StdErr, 'scene shader failed: ', PAnsiChar(@log[0]));
    glDeleteShader(sh);
    CompileShader := 0;
    exit;
  end;
  CompileShader := sh;
end;

function SceneInit: Boolean;
const
  VsSrc =
    '#version 330 core'#10 +
    'layout(location=0) in vec2 aPos;'#10 +
    'layout(location=1) in vec3 aCol;'#10 +
    'out vec3 vCol;'#10 +
    'void main() { vCol = aCol; gl_Position = vec4(aPos, 0.0, 1.0); }'#10;
  FsSrc =
    '#version 330 core'#10 +
    'in vec3 vCol;'#10 +
    'out vec4 fragColor;'#10 +
    'void main() { fragColor = vec4(vCol, 1.0); }'#10;
var
  vs, fs: GLuint;
  status: GLint;
begin
  SceneInit := False;
  vs := CompileShader(GL_VERTEX_SHADER, VsSrc);
  if vs = 0 then exit;
  fs := CompileShader(GL_FRAGMENT_SHADER, FsSrc);
  if fs = 0 then begin glDeleteShader(vs); exit; end;
  sceneProg := glCreateProgram();
  glAttachShader(sceneProg, vs);
  glAttachShader(sceneProg, fs);
  glLinkProgram(sceneProg);
  glDeleteShader(vs);
  glDeleteShader(fs);
  status := 0;
  glGetProgramiv(sceneProg, GL_LINK_STATUS, @status);
  if status = 0 then exit;

  glGenVertexArrays(1, @sceneVao);
  glGenBuffers(1, @sceneVbo);
  glBindVertexArray(sceneVao);
  glBindBuffer(GL_ARRAY_BUFFER, sceneVbo);
  { 5 floats a vertex: position (x, y) then colour (r, g, b) }
  glEnableVertexAttribArray(0);
  glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 5 * SizeOf(GLfloat), Pointer(0));
  glEnableVertexAttribArray(1);
  glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, 5 * SizeOf(GLfloat),
    Pointer(2 * SizeOf(GLfloat)));
  glBindVertexArray(0);
  SceneInit := True;
end;

{ the engine's scene: a triangle spun by angle degrees, over a cleared
  background, drawn with the scene's own shader. Raw core GL, no PGUI. }
procedure DrawScene(angle: GLfloat);
const
  bx: array[0..2] of GLfloat = ( 0.00, -0.72,  0.72);
  by: array[0..2] of GLfloat = ( 0.72, -0.56, -0.56);
  col: array[0..8] of GLfloat =
    (0.90, 0.32, 0.28,  0.30, 0.74, 0.44,  0.32, 0.52, 0.90);
var
  verts: array[0..14] of GLfloat;
  i: LongInt;
  c, s, aspect, x, y: Double;
begin
  c := Cos(DegToRad(angle));
  s := Sin(DegToRad(angle));
  aspect := SurfW / SurfH;
  for i := 0 to 2 do begin
    x := bx[i] * c - by[i] * s;
    y := bx[i] * s + by[i] * c;
    verts[i * 5 + 0] := x / aspect;   { keep the triangle from stretching wide }
    verts[i * 5 + 1] := y;
    verts[i * 5 + 2] := col[i * 3 + 0];
    verts[i * 5 + 3] := col[i * 3 + 1];
    verts[i * 5 + 4] := col[i * 3 + 2];
  end;

  glViewport(0, 0, SurfW, SurfH);
  glDisable(GL_BLEND);
  glDisable(GL_SCISSOR_TEST);
  glDisable(GL_DEPTH_TEST);
  glClearColor(0.16, 0.18, 0.22, 1.0);
  glClear(GL_COLOR_BUFFER_BIT);

  glUseProgram(sceneProg);
  glBindVertexArray(sceneVao);
  glBindBuffer(GL_ARRAY_BUFFER, sceneVbo);
  glBufferData(GL_ARRAY_BUFFER, SizeOf(verts), @verts[0], GL_STREAM_DRAW);
  glDrawArrays(GL_TRIANGLES, 0, 3);
  glBindVertexArray(0);
  glUseProgram(0);
end;

{ draw one full frame: the game scene, then the GUI over it. The GUI's own GPU
  setup happens in the canvas BeginFrame hook that PaintOver drives. }
procedure Frame(angle: GLfloat);
begin
  DrawScene(angle);
  ui.PaintOver;
end;

{ map one SDL event to a surface-level PGUI event, built with pginput; False
  for events this example ignores }
function Translate(const e: TSDL_Event; out ev: TPgEvent): Boolean;
var
  btn: LongInt;
begin
  Translate := True;
  case e.Etype of
    SDL_EVENT_QUIT:
      ev := PgQuitEv;
    SDL_EVENT_MOUSE_MOTION:
      ev := PgMoveEv(Round(e.Motion.X), Round(e.Motion.Y));
    SDL_EVENT_MOUSE_BUTTON_DOWN, SDL_EVENT_MOUSE_BUTTON_UP:
      begin
        case e.Button.Button of
          SDL_BUTTON_MIDDLE: btn := 1;
          SDL_BUTTON_RIGHT:  btn := 2;
        else
          btn := 0;
        end;
        if e.Etype = SDL_EVENT_MOUSE_BUTTON_DOWN then
          ev := PgMouseDownEv(Round(e.Button.X), Round(e.Button.Y), btn)
        else
          ev := PgMouseUpEv(Round(e.Button.X), Round(e.Button.Y), btn);
      end;
    SDL_EVENT_MOUSE_WHEEL:
      ev := PgWheelEv(0, 0, Round(e.Wheel.Y));
    SDL_EVENT_KEY_DOWN, SDL_EVENT_KEY_UP:
      if e.Etype = SDL_EVENT_KEY_DOWN then
        ev := PgKeyDownEv(e.Key.Scancode, (e.Key.Mods and SDL_KMOD_SHIFT) <> 0,
          (e.Key.Mods and SDL_KMOD_CTRL) <> 0)
      else
        ev := PgKeyUpEv(e.Key.Scancode, (e.Key.Mods and SDL_KMOD_SHIFT) <> 0,
          (e.Key.Mods and SDL_KMOD_CTRL) <> 0);
  else
    Translate := False;
  end;
end;

procedure WriteShot(const path: String);
var
  f: file;
  hdr: AnsiString;
  pix: array of Byte;
  rgb: array[0..2] of Byte;
  x, y, src: LongInt;
begin
  SetLength(pix, SurfW * SurfH * 4);
  glFinish;
  { glReadPixels returns rows bottom-to-top; PPM is top-to-bottom, so read the
    rows back in reverse. }
  glReadPixels(0, 0, SurfW, SurfH, GL_RGBA, GL_UNSIGNED_BYTE, @pix[0]);
  Assign(f, path);
  Rewrite(f, 1);
  hdr := 'P6'#10 + IntToStr(SurfW) + ' ' + IntToStr(SurfH) + #10 + '255'#10;
  BlockWrite(f, hdr[1], Length(hdr));
  for y := SurfH - 1 downto 0 do
    for x := 0 to SurfW - 1 do begin
      src := (y * SurfW + x) * 4;
      rgb[0] := pix[src];       { R }
      rgb[1] := pix[src + 1];   { G }
      rgb[2] := pix[src + 2];   { B }
      BlockWrite(f, rgb[0], 3);
    end;
  Close(f);
  WriteLn('wrote ', path, ' (', clicks, ' click registered)');
end;

var
  shot:  Boolean;
  themeName: String;
  fontPath: String;
  i:     LongInt;
  e:     TSDL_Event;
  ev:    TPgEvent;
  running: Boolean;
  w:     TWindow;
  col:   TBox;
  btn:   TButton;
  id:    TPgWindowId;
  b, r:  TRect;
  cx, cy: LongInt;
begin
  shot := False;
  themeName := 'system7';
  i := 1;
  while i <= ParamCount do begin
    if ParamStr(i) = '--shot' then shot := True
    else if (ParamStr(i) = '--theme') and (i < ParamCount) then begin
      Inc(i); themeName := ParamStr(i);
    end;
    Inc(i);
  end;

  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);
  if not SDL_Init(SDL_INIT_VIDEO) then begin
    WriteLn('SDL init failed: ', SdlError); Halt(2);
  end;

  { ask for a core 3.3 context: the canvas uses no fixed-function GL }
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 3);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
  SDL_GL_SetAttribute(SDL_GL_DOUBLEBUFFER, 1);
  SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 8);
  SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 8);
  SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 8);

  win := SdlCreateWindow('PGUI over OpenGL', SurfW, SurfH, SDL_WINDOW_OPENGL);
  if win = nil then begin WriteLn('window failed: ', SdlError); SDL_Quit; Halt(2); end;
  ctx := SDL_GL_CreateContext(win);
  if ctx = nil then begin
    WriteLn('GL context failed: ', SdlError); SDL_Quit; Halt(77);
  end;
  SDL_GL_MakeCurrent(win, ctx);
  if not PgLoadGL(@SDL_GL_GetProcAddress) then begin
    WriteLn('this GL context is missing core-profile entry points the demo needs');
    SDL_GL_DestroyContext(ctx); SDL_Quit; Halt(77);
  end;
  SDL_GL_SetSwapInterval(1);
  if not SceneInit then begin
    WriteLn('scene shader setup failed');
    SDL_GL_DestroyContext(ctx); SDL_Quit; Halt(77);
  end;

  fontPath := PgFindFont('');
  if fontPath = '' then begin
    WriteLn('no font found'); SDL_GL_DestroyContext(ctx); SDL_Quit; Halt(77);
  end;

  face := TFontFace.CreateFromFile(fontPath, 15);
  gl := TGLBackend.Create;
  cv := TDrawListCanvas.Create(face, gl);
  theme := PgMakeTheme(themeName);
  ui := TEmbeddedUI.Create(cv, theme, SurfW, SurfH);

  w := ui.App.NewWindow('About', [wfClose, wfDrag], 260, 110);
  col := TBox.Create(w.Content, bdColumn);
  col.AlignFill := True; col.Pad := 12; col.Gap := 4;
  TLabel.Create(col, 'PGUI drawn through the game''s', 0, 0);
  TLabel.Create(col, 'own core-profile OpenGL.', 0, 0);
  TLabel.Create(col, 'No SDL renderer on this path.', 0, 0);
  ui.Host.SetWindowPosition(ui.App.HostId(w), 36, 36);

  w := ui.App.NewWindow('Counter', [wfClose, wfDrag, wfGrow, wfMinimize], 200, 120);
  col := TBox.Create(w.Content, bdColumn);
  col.AlignFill := True; col.Pad := 16; col.Gap := 12; col.Align := baCenter;
  countLabel := TLabel.Create(col, 'Clicks: 0', 0, 0);
  btn := TButton.Create(col, 'Bump', 0, 0, 80, 30);
  btn.SetPreferred(80, 30);
  btn.OnClick := @OnBump;
  id := ui.App.HostId(w);
  ui.Host.SetWindowPosition(id, 360, 150);

  if shot then begin
    { lay the windows out, land a click on the button, and capture one frame }
    Frame(ShotAngle);
    r := btn.AbsRect;
    if ui.Host.Wm.GetBounds(id, b) then begin
      cx := b.Left + (r.Left + r.Right) div 2;
      cy := b.Top + (r.Top + r.Bottom) div 2;
      ui.Feed(PgMouseDownEv(cx, cy, 0));
      ui.Feed(PgMouseUpEv(cx, cy, 0));
      ui.Pump;
    end;
    Frame(ShotAngle);
    WriteShot('build/enginegl.ppm');
  end else begin
    running := True;
    while running and ui.Alive do begin
      while SDL_PollEvent(@e) do
        if Translate(e, ev) then begin
          if ev.Kind = peQuit then running := False
          else ui.Feed(ev);
        end;
      ui.Pump;
      Frame(SDL_GetTicks / 16.0);   { spin the triangle with wall time }
      SDL_GL_SwapWindow(win);
    end;
  end;

  ui.Free;
  theme.Free;
  cv.Free;
  gl.Free;
  face.Free;
  SDL_GL_DestroyContext(ctx);
  SDL_DestroyWindow(win);
  SDL_Quit;
end.
