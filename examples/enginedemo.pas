{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program enginedemo;

{** Driving PGUI the way a game engine would: into a buffer, over a scene.

  This example links no SDL. It builds a portable TMemCanvas (pgcanvasmem) over
  a plain RGBA buffer, the way a game would render the GUI into a texture it
  then draws over its 3D view. A backdrop stands in for the engine's own scene,
  the GUI composites over it with PaintOver, and input is fed as surface events
  through the pginput helpers and the pgembed facade. A real engine would feed
  its own pointer and, through PgKeyFromGlfw, its own keyboard.

  It renders one frame, feeds a synthetic click on a button, renders the frame
  again so the click shows, and writes the buffer to build/enginedemo.ppm. It
  needs no display. Run it with `make run-enginedemo`; it always writes the
  image (--shot is accepted for symmetry with the other examples). Pass
  `--theme system7|winxp` to choose the look (default system7), so the embedded
  path can be checked under either theme. }

{$mode objfpc}{$H+}

uses
  SysUtils,
  pgcanvas, pgcanvasmem, pgfont, pgfontembed, pgfontfind,
  pghost, pgwm, pghostembed, pgtheme, pgui, pgapp, pginput, pgembed;

const
  SurfW = 560;
  SurfH = 360;

var
  face:  TFontFace;
  cv:    TMemCanvas;
  theme: TTheme;
  ui:    TEmbeddedUI;
  clicks: LongInt = 0;
  countLabel: TLabel = nil;

{ bump the label the button points at }
procedure OnBump(sender: TWidget);
begin
  Inc(clicks);
  if countLabel <> nil then
    countLabel.Caption := 'Clicks: ' + IntToStr(clicks);
end;

{ the engine's own scene, standing in for a 3D view or a 2D layer. The GUI
  composites over whatever is already in the buffer. }
procedure DrawScene;
var
  y, shade: LongInt;
begin
  { a vertical gradient sky }
  for y := 0 to SurfH - 1 do begin
    shade := 60 + (120 * y) div SurfH;
    cv.FillRect(Rect(0, y, SurfW, y + 1),
      (LongWord($FF) shl 24) or (LongWord(shade - 30) shl 16) or
      (LongWord(shade) shl 8) or LongWord(shade + 40));
  end;
  { a ground band and a marker, so the backdrop is clearly not the GUI }
  cv.FillRect(Rect(0, SurfH - 90, SurfW, SurfH), TColor($FF3A6B4A));
  cv.FillRect(Rect(60, SurfH - 150, 150, SurfH - 90), TColor($FF7A5A3A));
end;

{ build the demo button, giving it a vector-icon-free content so the frame is
  deterministic }
var
  btn: TButton;
  w:   TWindow;
  col: TBox;
  id:  TPgWindowId;
  b, r: TRect;
  cx, cy: LongInt;
  fontPath, themeName: String;
  f: file;
  hdr: AnsiString;
  base: PLongWord;
  px: LongWord;
  i, n: LongInt;
  rgb: array[0..2] of Byte;
begin
  { --theme system7|winxp picks the look; default system7. --shot is accepted
    for symmetry with the other examples (the image is always written). }
  themeName := 'system7';
  i := 1;
  while i <= ParamCount do begin
    if (ParamStr(i) = '--theme') and (i < ParamCount) then begin
      Inc(i); themeName := ParamStr(i);
    end;
    Inc(i);
  end;

  fontPath := PgFindFont('');
  if fontPath = '' then begin
    WriteLn('no font found'); Halt(77);
  end;

  face := TFontFace.CreateFromFile(fontPath, 15);
  cv := TMemCanvas.Create(face, SurfW, SurfH);
  theme := PgMakeTheme(themeName);
  ui := TEmbeddedUI.Create(cv, theme, SurfW, SurfH);

  { a help window and an interactive window, placed deterministically }
  w := ui.App.NewWindow('About', [wfClose, wfDrag], 250, 110);
  col := TBox.Create(w.Content, bdColumn);
  col.AlignFill := True; col.Pad := 12; col.Gap := 4;
  TLabel.Create(col, 'PGUI drawn into a buffer,', 0, 0);
  TLabel.Create(col, 'composited over a game scene.', 0, 0);
  TLabel.Create(col, 'No SDL on this path.', 0, 0);
  ui.Host.SetWindowPosition(ui.App.HostId(w), 40, 40);

  w := ui.App.NewWindow('Counter', [wfClose, wfDrag, wfGrow], 200, 120);
  col := TBox.Create(w.Content, bdColumn);
  col.AlignFill := True; col.Pad := 16; col.Gap := 12; col.Align := baCenter;
  countLabel := TLabel.Create(col, 'Clicks: 0', 0, 0);
  btn := TButton.Create(col, 'Bump', 0, 0, 80, 30);
  btn.SetPreferred(80, 30);
  btn.OnClick := @OnBump;
  id := ui.App.HostId(w);
  ui.Host.SetWindowPosition(id, 300, 150);

  { frame one: lay the windows out so the button has a real rect }
  DrawScene;
  ui.PaintOver;

  { feed a synthetic click on the button, in surface pixels. An engine would
    feed its real pointer here; the window-local rect plus the window origin on
    the surface give the point. }
  r := btn.AbsRect;
  if ui.Host.Wm.GetBounds(id, b) then begin
    cx := b.Left + (r.Left + r.Right) div 2;
    cy := b.Top + (r.Top + r.Bottom) div 2;
    ui.Feed(PgMouseDownEv(cx, cy, 0));
    ui.Feed(PgMouseUpEv(cx, cy, 0));
    ui.Pump;
  end;

  { frame two: the click has landed, so the label reads one }
  DrawScene;
  ui.PaintOver;

  { write the buffer as a binary PPM (P6); the build step converts it to PNG }
  Assign(f, 'build/enginedemo.ppm');
  Rewrite(f, 1);
  hdr := 'P6'#10 + IntToStr(SurfW) + ' ' + IntToStr(SurfH) + #10 + '255'#10;
  BlockWrite(f, hdr[1], Length(hdr));
  base := PLongWord(cv.Pixels);
  n := SurfW * SurfH;
  for i := 0 to n - 1 do begin
    px := (base + i)^;
    rgb[0] := (px shr 16) and $FF;   { R }
    rgb[1] := (px shr 8) and $FF;    { G }
    rgb[2] := px and $FF;            { B }
    BlockWrite(f, rgb[0], 3);
  end;
  Close(f);
  WriteLn('wrote build/enginedemo.ppm (', clicks, ' click registered)');

  ui.Free;
  theme.Free;
  cv.Free;
  face.Free;
end.
