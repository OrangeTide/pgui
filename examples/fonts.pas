{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program fonts;

{** Give the chrome and the widgets different fonts by role.

  A canvas maps a text role to a face: frTitle for the window title, frHeading
  for section captions, frLabel for control labels, frBody for the readable text
  a user reads and types. A role with no face falls back to the body font, so a
  one-font program never notices roles. This example gives each role its own
  font through the host: a blocky display face for the title and headings, a
  small pixel face for labels, and a plain readable face for body text. That is
  the common game case, a thematic but hard-to-read face for headings and a
  clear face for the numbers and words that carry meaning.

  Set the roles on the host before opening the window; the window picks them up
  when its canvas is built. The host opens each face itself and keeps it, so the
  fonts survive a resize. The fonts are the CC0 Kenney fonts under assets/fonts
  and the bundled DejaVu Sans; if they are missing the program still runs, with
  every role falling back to the one found body font.

  Run it with `make run-fonts`. `make run-fonts ARGS=--shot` renders one frame to
  build/fonts.bmp. Pass `--theme winxp` or `--theme sprite` to see the roles
  under another theme. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgcanvas, pgtheme, pgthemesprite, pghostsdl, pgfontft, pgui, pgapp;

const
  FontDir   = 'assets/fonts';
  SpriteDir = 'assets/themes/darkfantasy';

var
  host:  TSdlHost;
  theme: TTheme;
  app:   TApp;
  win:   TWindow;
  col, row: TBox;
  grp:   TGroupBox;
  heading: TLabel;
  shot:  Boolean = False;
  i:     LongInt;
  a, themeName, shotPath: String;

{ bind a role to a font file, but only if the file is there, so a checkout
  without the CC0 fonts still runs with the body fallback. }
procedure Role(r: TFontRole; const file_: String; size: LongInt);
var
  p: String;
begin
  p := FontDir + '/' + file_;
  if FileExists(p) then host.SetRoleFont(r, p, size);
end;

begin
  themeName := 'system7';
  i := 1;
  while i <= ParamCount do begin
    a := ParamStr(i);
    if a = '--shot' then shot := True
    else if (a = '--theme') and (i < ParamCount) then begin
      Inc(i); themeName := ParamStr(i);
    end;
    Inc(i);
  end;

  host := TSdlHost.Create(15);
  if not host.Ready then begin
    WriteLn('host init failed (no display, or no font found)');
    host.Free;
    Halt(2);
  end;

  { the roles, set before the window opens. A blocky display face carries the
    title and headings; a pixel face the labels; DejaVu Sans the body text. }
  Role(frTitle,   'kenney-future.ttf', 20);
  Role(frHeading, 'kenney-future.ttf', 15);
  Role(frLabel,   'kenney-mini.ttf',   16);
  Role(frBody,    'DejaVuSans.ttf',    14);

  if (themeName = 'sprite')
     and FileExists(SpriteDir + '/buttons_tabs/btn_primary_normal.png') then
    theme := TSpriteTheme.Create(SpriteDir)
  else
    theme := PgMakeTheme(themeName);
  app := TApp.Create(host, theme);

  win := app.NewWindow('Fonts by Role', [wfClose, wfZoom, wfDrag], 400, 300);

  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 16;
  col.Gap := 10;

  { a heading: a label promoted to the heading role, so it draws in the display
    face even though it is the same widget as a plain label. }
  heading := TLabel.Create(col, 'Character Sheet', 0, 0);
  heading.Role := frHeading;

  { body text: the readable face, the default for a plain label and for what a
    user reads and types. }
  TLabel.Create(col, 'Stats and notes read in the body font.', 0, 0);
  TTextField.Create(col, theme, 0, 0, 220, 24).SetText('Sir Readable of Clarity');

  grp := TGroupBox.Create(col, 'Options');        { the caption draws in frHeading }
  grp.AlignFill := True;
  TCheckBox.Create(grp, theme, 'Permadeath', 0, 0);   { the label draws in frLabel }
  TCheckBox.Create(grp, theme, 'Ironman', 0, 0);

  row := TBox.Create(col, bdRow);
  row.Gap := 8;
  row.Pack := bpStart;
  TButton.Create(row, 'Accept', 0, 0, 90, 28);   { button caption in frLabel }
  TButton.Create(row, 'Cancel', 0, 0, 90, 28);

  if shot then begin
    app.PaintAll;
    shotPath := 'build/fonts.bmp';
    if host.SaveShot(app.HostId(win), shotPath) then WriteLn('wrote ', shotPath)
    else WriteLn('screenshot failed');
    app.Free; theme.Free; host.Free;
    WriteLn('ok');
    Halt(0);
  end;

  app.Run;

  app.Free;
  theme.Free;
  host.Free;
end.
