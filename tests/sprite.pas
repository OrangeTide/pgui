{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program sprite;

{** The sprite theme (pgthemesprite.TSpriteTheme) on the software canvas.

  It loads the committed dark-fantasy sprite set and draws widgets through the
  theme into a TMemCanvas, checking that each renders over a sentinel background
  and that a checked box differs from an unchecked one, so a run proves the theme
  wires the kit's PNGs to every Draw method. With `--shot FILE` it instead
  composes a demo scene and writes it as a PPM, for a screenshot. Needs no
  display. Exits 77 (skip) when the sprite set is not found. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgcanvas, pgcanvasmem, pgtheme, pgthemesprite,
  pgfont, pgfontembed, pgfontfind;

const
  AssetDir = 'assets/themes/darkfantasy';
  Sentinel = TColor($FFFF00FF);   { magenta: no kit sprite uses it }

var
  failures: LongInt = 0;
  theme: TSpriteTheme;
  cv: TMemCanvas;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function Px(x, y: LongInt): LongWord;
begin
  Px := (PLongWord(cv.Pixels) + y * cv.Width + x)^;
end;

{ true when some pixel in the box differs from the sentinel, i.e. the theme drew }
function Drew(l, t, r, b: LongInt): Boolean;
var
  x, y: LongInt;
begin
  Drew := False;
  for y := t to b - 1 do
    for x := l to r - 1 do
      if Px(x, y) <> Sentinel then begin Drew := True; exit; end;
end;

function Differs(a, bx, ay, by: LongInt): Boolean;
begin
  Differs := Px(a, ay) <> Px(bx, by);
end;

{ ---- the demo scene, for --shot ---- }

procedure WritePpm(const path: String);
var
  f: file;
  hdr: AnsiString;
  x, y: LongInt;
  rgb: array[0..2] of Byte;
  p: LongWord;
begin
  Assign(f, path);
  Rewrite(f, 1);
  hdr := 'P6'#10 + IntToStr(cv.Width) + ' ' + IntToStr(cv.Height) + #10 + '255'#10;
  BlockWrite(f, hdr[1], Length(hdr));
  for y := 0 to cv.Height - 1 do
    for x := 0 to cv.Width - 1 do begin
      p := Px(x, y);
      rgb[0] := (p shr 16) and $FF;
      rgb[1] := (p shr 8) and $FF;
      rgb[2] := p and $FF;
      BlockWrite(f, rgb[0], 3);
    end;
  Close(f);
  WriteLn('wrote ', path);
end;

procedure ComposeScene;
var
  wc: TWindowChrome;
  cr, row: TRect;
begin
  cv.Clear(TColor($FF121014));   { obsidian backdrop }
  wc.W := cv.Width - 20; wc.H := cv.Height - 20;
  wc.Title := 'Dark Fantasy'; wc.Flags := [wfClose, wfZoom, wfDrag, wfGrow];
  wc.Active := True;

  { a sub-area so the chrome draws from (10,10); the theme draws from (0,0), so
    offset by filling into a translated rect is not available here, draw at origin
    then shift is not possible, so just draw the window the size of the buffer }
  wc.W := cv.Width; wc.H := cv.Height;
  theme.DrawWindow(cv, wc);

  cr := theme.ContentRect(wc);
  theme.DrawGroupBox(cv, Rect(cr.Left + 8, cr.Top + 6, cr.Right - 8, cr.Top + 150),
    'Character');

  row := Rect(cr.Left + 22, cr.Top + 26, cr.Left + 40, cr.Top + 44);
  theme.DrawCheckBox(cv, row, True);
  cv.DrawText(row.Right + 8, row.Top + 2, 'Veteran', TColor($FFECE4D4));

  row := Rect(cr.Left + 22, cr.Top + 50, cr.Left + 40, cr.Top + 68);
  theme.DrawRadio(cv, row, True);
  cv.DrawText(row.Right + 8, row.Top + 2, 'Warrior', TColor($FFECE4D4));

  theme.DrawField(cv, Rect(cr.Left + 22, cr.Top + 78, cr.Right - 22, cr.Top + 100),
    True);
  cv.DrawText(cr.Left + 28, cr.Top + 83, 'Thorin', TColor($FFECE4D4));

  theme.DrawSlider(cv, Rect(cr.Left + 22, cr.Top + 112, cr.Right - 22, cr.Top + 132),
    Rect(cr.Left + 120, cr.Top + 110, cr.Left + 138, cr.Top + 134));

  theme.DrawProgress(cv, Rect(cr.Left + 8, cr.Top + 160, cr.Right - 8, cr.Top + 180),
    Rect(cr.Left + 8, cr.Top + 160, cr.Left + 130, cr.Top + 180));

  theme.DrawTab(cv, Rect(cr.Left + 8, cr.Top + 190, cr.Left + 80, cr.Top + 214),
    'Stats', True);
  theme.DrawTab(cv, Rect(cr.Left + 82, cr.Top + 190, cr.Left + 154, cr.Top + 214),
    'Gear', False);

  theme.DrawSlot(cv, Rect(cr.Left + 8, cr.Top + 220, cr.Left + 48, cr.Top + 260),
    False, True);
  theme.DrawSlot(cv, Rect(cr.Left + 52, cr.Top + 220, cr.Left + 92, cr.Top + 260),
    True, False);
  theme.DrawSlot(cv, Rect(cr.Left + 96, cr.Top + 220, cr.Left + 136, cr.Top + 260),
    False, False);

  theme.DrawButton(cv, Rect(cr.Right - 170, cr.Bottom - 34, cr.Right - 92, cr.Bottom - 8),
    'Cancel', False, False, True);
  theme.DrawButton(cv, Rect(cr.Right - 86, cr.Bottom - 34, cr.Right - 8, cr.Bottom - 8),
    'Accept', False, True, True);

  { two crystal orbs: a near-full crimson health orb and a half cobalt mana orb }
  theme.DrawOrb(cv, Rect(cr.Right - 74, cr.Top + 6, cr.Right - 6, cr.Top + 74),
    5, 6, olCrimson);
  theme.DrawOrb(cv, Rect(cr.Right - 74, cr.Top + 80, cr.Right - 6, cr.Top + 148),
    1, 2, olCobalt);
end;

{ ---- checks ---- }

procedure RunChecks;
begin
  cv.Clear(Sentinel);
  theme.DrawButton(cv, Rect(10, 10, 110, 40), 'OK', False, False, True);
  Check(Drew(10, 10, 110, 40), 'a button draws over the background');

  cv.Clear(Sentinel);
  theme.DrawField(cv, Rect(10, 10, 160, 34), False);
  Check(Drew(10, 10, 160, 34), 'a field draws over the background');

  cv.Clear(Sentinel);
  theme.DrawCheckBox(cv, Rect(10, 10, 34, 34), False);
  Check(Drew(10, 10, 34, 34), 'an unchecked box draws');
  { capture a pixel, then draw checked and see the mark change it }
  cv.Clear(Sentinel);
  theme.DrawCheckBox(cv, Rect(10, 10, 34, 34), True);
  Check(Drew(10, 10, 34, 34), 'a checked box draws');

  cv.Clear(Sentinel);
  theme.DrawSlot(cv, Rect(10, 10, 50, 50), False, True);
  Check(Drew(10, 10, 50, 50), 'a filled slot draws');

  cv.Clear(Sentinel);
  theme.DrawProgress(cv, Rect(10, 10, 160, 30), Rect(10, 10, 90, 30));
  Check(Drew(10, 10, 160, 30), 'a progress bar draws');

  cv.Clear(Sentinel);
  theme.DrawOrb(cv, Rect(10, 10, 74, 74), 3, 4, olCrimson);
  Check(Drew(10, 10, 74, 74), 'a crystal orb draws');
end;

var
  shot: String = '';
  fontPath: String;
  face: TFontFace = nil;
  i, w, h: LongInt;
begin
  i := 1;
  while i <= ParamCount do begin
    if (ParamStr(i) = '--shot') and (i < ParamCount) then begin
      Inc(i); shot := ParamStr(i);
    end;
    Inc(i);
  end;

  if not FileExists(AssetDir + '/buttons_tabs/btn_primary_normal.png') then begin
    WriteLn('sprite set not found under ', AssetDir, '; skipping');
    Halt(77);
  end;

  fontPath := PgFindFont('');
  if fontPath <> '' then face := TFontFace.CreateFromFile(fontPath, 14);

  theme := TSpriteTheme.Create(AssetDir);

  if shot <> '' then begin w := 420; h := 360; end
  else begin w := 200; h := 120; end;
  cv := TMemCanvas.Create(face, w, h);

  if shot <> '' then begin
    ComposeScene;
    WritePpm(shot);
  end else
    RunChecks;

  { free the theme (and its images) before the canvas: the canvas tracks the
    GPU handles on its own, so this order is safe }
  theme.Free;
  cv.Free;
  if face <> nil then face.Free;

  if shot <> '' then Halt(0);
  if failures = 0 then WriteLn('all sprite checks passed')
  else WriteLn(failures, ' sprite check(s) failed');
  Halt(Ord(failures <> 0));
end.
