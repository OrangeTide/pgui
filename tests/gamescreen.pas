{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program gamescreen;

{** A game overlay drawn through the sprite theme, the way an embedder builds it.

  It lays out the three screens a game HUD wants, on the stock widgets: a 4x4
  TItemGrid inventory with item icons, a character info group box with labels,
  and an eight-slot TActionBar hotbar. It binds them to a TSpriteTheme loaded
  from the committed Classic Dark Fantasy kit and paints one frame into a
  software canvas. No display and no project-local theme code: the chrome is the
  kit's PNGs, so a run proves the sprite theme and the game widgets compose into
  a full overlay.

  The character labels set no colour: a TLabel left clDefault draws in the
  theme's TextInk, which the sprite theme makes ivory, so the labels read on
  the dark panel without the application colouring each one. The checks confirm
  the overlay is opaque over a sentinel background and that both the theme's
  gold accents and that ivory body text render; `--shot FILE` instead writes
  the scene as a PPM. Exits 77 (skip) when the sprite set or a font is missing. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgcanvas, pgcanvasmem, pgtheme, pgthemesprite,
  pgcontrols, pgwindow, pgwidget, pgicons,
  pgfont, pgfontembed, pgfontfind;

const
  AssetDir = 'assets/themes/darkfantasy';
  Sentinel = TColor($FFFF00FF);         { magenta: no kit sprite uses it }
  Cyan     = TColor($FF55CCFF);         { a distinct item-image colour }
  W = 260;
  H = 420;

var
  failures: LongInt = 0;
  theme: TSpriteTheme;
  cv: TMemCanvas;
  itemImg: TImage = nil;                { a colour image shown as one item icon }

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function Px(x, y: LongInt): LongWord;
begin
  Px := (PLongWord(cv.Pixels) + y * cv.Width + x)^;
end;

{ build the overlay into the current canvas, over whatever it was cleared to }
procedure Compose;
var
  win: TWindow;
  col, gb: TBox;
  grid: TItemGrid;
  bar: TActionBar;
  lab: TLabel;
  imgGlyph: TIconGlyph;

  function L(const s: String): TLabel;
  begin
    L := TLabel.Create(gb, s, 0, 0);    { no colour set: draws in theme.TextInk }
  end;

begin
  win := TWindow.Create(theme, 'Inventory', [wfClose, wfZoom, wfDrag, wfGrow], W, H);

  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 10; col.Gap := 10; col.Align := baStart;

  grid := TItemGrid.Create(col, theme, 4, 4);
  grid.SetItem(0,  IconApp,      'Iron Sword',    1);
  grid.SetItem(1,  IconDisk,     'Gold Ring',     1);
  grid.SetItem(2,  IconDocument, 'Health Potion', 5);
  if itemImg <> nil then begin          { an item whose icon is a colour image }
    imgGlyph := Default(TIconGlyph);
    imgGlyph.W := 16; imgGlyph.H := 16; imgGlyph.Img := itemImg;
    grid.SetItem(3, imgGlyph, 'Emblem', 1, 0);
  end;
  grid.SetItem(4,  IconFolder,   'Map',           1);
  grid.SetItem(5,  IconDocument, 'Scroll',        3);
  grid.SetItem(8,  IconApp,      'Dagger',        1);
  grid.SetItem(10, IconDisk,     'Amulet',        1);

  gb := TGroupBox.Create(col, 'Character');
  lab := L('Name:      Thorin');
  lab := L('Gold:      1240');
  lab := L('XP:        8800');
  lab := L('Followers: 2');
  lab := L('Mount:     Warhorse');
  if lab = nil then ;                   { silence the unused-store warning }

  bar := TActionBar.Create(col, theme, 8);
  bar.SetSlot(0, IconApp,      'Bolt',   1);
  bar.SetSlot(2, IconDisk,     'Shield', 3);
  bar.SetSlot(3, IconDocument, 'Heal',   4);
  bar.SetSlot(5, IconFolder,   'Sun',    6);

  win.Paint(cv, theme);
  win.Free;
end;

{ ---- the shot, for --shot ---- }

procedure WritePpm(const path: String);
var
  f: file;
  hdr: AnsiString;
  x, y: LongInt;
  rgb: array[0..2] of Byte;
  p: LongWord;
begin
  Assign(f, path); Rewrite(f, 1);
  hdr := 'P6'#10 + IntToStr(cv.Width) + ' ' + IntToStr(cv.Height) + #10 + '255'#10;
  BlockWrite(f, hdr[1], Length(hdr));
  for y := 0 to cv.Height - 1 do
    for x := 0 to cv.Width - 1 do begin
      p := Px(x, y);
      rgb[0] := (p shr 16) and $FF; rgb[1] := (p shr 8) and $FF; rgb[2] := p and $FF;
      BlockWrite(f, rgb[0], 3);
    end;
  Close(f);
  WriteLn('wrote ', path);
end;

{ ---- checks ---- }

function IsSentinel(p: LongWord): Boolean;
begin IsSentinel := (p and $00FFFFFF) = (Sentinel and $00FFFFFF); end;

{ a pixel near the given tone, within tol on each channel }
function Near(p: LongWord; r, g, b, tol: LongInt): Boolean;
var pr, pg, pb: LongInt;
begin
  pr := (p shr 16) and $FF; pg := (p shr 8) and $FF; pb := p and $FF;
  Near := (Abs(pr - r) <= tol) and (Abs(pg - g) <= tol) and (Abs(pb - b) <= tol);
end;

procedure RunChecks;
var
  x, y: LongInt;
  left, gold, ivoryBody, cyan: LongInt;
  bodyTop: LongInt;
begin
  cv.Clear(Sentinel);
  Compose;

  bodyTop := theme.TitleBarHeight + 4;
  left := 0; gold := 0; ivoryBody := 0; cyan := 0;
  for y := 0 to H - 1 do
    for x := 0 to W - 1 do begin
      if IsSentinel(Px(x, y)) then Inc(left);
      if Near(Px(x, y), $FA, $E0, $96, 40) then Inc(gold);        { clGold accents }
      if (y >= bodyTop) and Near(Px(x, y), $EC, $E4, $D4, 24) then
        Inc(ivoryBody);                                           { light text/chrome }
      if Near(Px(x, y), $55, $CC, $FF, 24) then Inc(cyan);        { the item image }
    end;

  { the overlay fills the window, so almost no sentinel should remain; allow a
    few along the sculpted corners the frame sprite leaves transparent }
  Check(left < (W * H) div 50, 'the sprite overlay covers the background');
  Check(gold > 50, 'the theme draws its gold accents (light on dark)');
  Check(ivoryBody > 50, 'light body text and chrome render below the title bar');
  Check(cyan > 50, 'an item icon drawn from a colour image renders');
end;

var
  shot: String = '';
  fontPath: String;
  face: TFontFace = nil;
  i: LongInt;
begin
  i := 1;
  while i <= ParamCount do begin
    if (ParamStr(i) = '--shot') and (i < ParamCount) then begin
      Inc(i); shot := ParamStr(i);
    end;
    Inc(i);
  end;

  if not FileExists(AssetDir + '/buttons_tabs/btn_primary_normal.png') then begin
    WriteLn('sprite set not found under ', AssetDir, '; skipping'); Halt(77);
  end;
  fontPath := PgFindFont('');
  if fontPath = '' then begin WriteLn('no font found; skipping'); Halt(77); end;
  face := TFontFace.CreateFromFile(fontPath, 15);

  theme := TSpriteTheme.Create(AssetDir);
  cv := TMemCanvas.Create(face, W, H);

  { a small solid-cyan image, to show an item icon drawn from a colour image }
  itemImg := TImage.Create(16, 16);
  for i := 0 to High(itemImg.Pixels) do itemImg.Pixels[i] := Cyan;

  if shot <> '' then begin
    cv.Clear(TColor($FF0B0A0C));         { near-black world behind the overlay }
    Compose;
    WritePpm(shot);
  end else
    RunChecks;

  theme.Free;
  cv.Free;                               { free the image after the canvas }
  itemImg.Free;
  face.Free;

  if shot <> '' then Halt(0);
  if failures = 0 then WriteLn('all gamescreen checks passed')
  else WriteLn(failures, ' gamescreen check(s) failed');
  Halt(Ord(failures <> 0));
end.
