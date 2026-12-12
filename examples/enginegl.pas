{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program enginegl;

{** Driving PGUI the way a game engine would: over the game's own OpenGL.

  This is the direct GL path. SDL opens the window and makes an OpenGL context,
  but PGUI does not touch the SDL 2D renderer: the GUI draws through the same
  immediate-mode GL the game uses. A spinning triangle animates in the workspace
  background, standing in for the engine's 3D view, and the PGUI windows float
  over it, drawn by TGLCanvas (pgcanvasgl) straight into the framebuffer with no
  intermediate buffer. GL entry points are loaded at runtime through
  SDL_GL_GetProcAddress, so no OpenGL library is linked and FPC's GL units are
  not needed; a real engine loads them its own way.

  Input is SDL's, translated to surface events and fed through the pginput
  helpers and the pgembed facade, exactly as the portable example does.

  Run it with `make run-enginegl`. With `--shot` it fixes the triangle at one
  angle, feeds a synthetic click on a button, reads the framebuffer back, and
  writes build/enginegl.ppm, so it checks out headless under a software GL. Pass
  `--theme system7|winxp` to choose the look (default system7). }

{$mode objfpc}{$H+}

uses
  ctypes, Math, SysUtils, sdl3, sdl3util,
  pgcanvas, pgcanvasgl, pgopengl, pgfont, pgfontembed, pgfontfind,
  pghost, pgwm, pghostembed, pgtheme, pgui, pgapp, pginput, pgembed;

const
  SurfW = 640;
  SurfH = 400;
  ShotAngle = 25.0;   { a fixed triangle angle for the deterministic shot }

var
  win:   PSDL_Window;
  ctx:   SDL_GLContext;
  face:  TFontFace;
  cv:    TGLCanvas;
  theme: TTheme;
  ui:    TEmbeddedUI;
  clicks: LongInt = 0;
  countLabel: TLabel = nil;

procedure OnBump(sender: TWidget);
begin
  Inc(clicks);
  if countLabel <> nil then
    countLabel.Caption := 'Clicks: ' + IntToStr(clicks);
end;

{ the engine's own scene: a triangle spun by angle degrees about the view
  centre, over a cleared background. Raw GL, no PGUI. }
procedure DrawScene(angle: GLfloat);
var
  aspect: GLdouble;
begin
  glViewport(0, 0, SurfW, SurfH);
  glDisable(GL_TEXTURE_2D);
  glDisable(GL_SCISSOR_TEST);
  glDisable(GL_BLEND);
  glDisable(GL_DEPTH_TEST);
  glClearColor(0.16, 0.18, 0.22, 1.0);
  glClear(GL_COLOR_BUFFER_BIT);

  aspect := SurfW / SurfH;
  glMatrixMode(GL_PROJECTION);
  glLoadIdentity;
  glOrtho(-aspect, aspect, -1.0, 1.0, -1.0, 1.0);
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity;
  glRotatef(angle, 0, 0, 1);

  glBegin(GL_TRIANGLES);
    glColor4f(0.90, 0.32, 0.28, 1.0); glVertex2f( 0.00,  0.72);
    glColor4f(0.30, 0.74, 0.44, 1.0); glVertex2f(-0.72, -0.56);
    glColor4f(0.32, 0.52, 0.90, 1.0); glVertex2f( 0.72, -0.56);
  glEnd;
end;

{ draw one full frame: the game scene, then the GUI over it }
procedure Frame(angle: GLfloat);
begin
  DrawScene(angle);
  cv.BeginFrame2D(SurfW, SurfH);   { 2D pixel projection and blending }
  ui.PaintOver;                    { windows and decorations over the scene }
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
    WriteLn('this GL context is missing entry points the demo needs');
    SDL_GL_DestroyContext(ctx); SDL_Quit; Halt(77);
  end;
  SDL_GL_SetSwapInterval(1);

  fontPath := PgFindFont('');
  if fontPath = '' then begin
    WriteLn('no font found'); SDL_GL_DestroyContext(ctx); SDL_Quit; Halt(77);
  end;

  face := TFontFace.CreateFromFile(fontPath, 15);
  cv := TGLCanvas.Create(face);
  theme := PgMakeTheme(themeName);
  ui := TEmbeddedUI.Create(cv, theme, SurfW, SurfH);

  w := ui.App.NewWindow('About', [wfClose, wfDrag], 260, 110);
  col := TBox.Create(w.Content, bdColumn);
  col.AlignFill := True; col.Pad := 12; col.Gap := 4;
  TLabel.Create(col, 'PGUI drawn through the game''s', 0, 0);
  TLabel.Create(col, 'own OpenGL, over a live scene.', 0, 0);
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
  face.Free;
  SDL_GL_DestroyContext(ctx);
  SDL_DestroyWindow(win);
  SDL_Quit;
end.
