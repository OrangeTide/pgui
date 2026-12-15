{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program fontrole;

{** The multi-font seam (pgcanvas.TFontRole and the role-aware text methods on
  pgfontcanvas.TFontCanvas). A canvas opens one body face at Create and may bind
  a second face to any role with SetRoleFont. The role-aware DrawText, TextWidth
  and TextHeight draw and measure in that role's font, and a role with no face
  falls back to the body font. The test opens the same font at two sizes, binds
  the larger one to frTitle, and checks that a title line measures taller and
  wider than a body line, that an unset role matches the body, and that drawing
  in a role actually lays down ink. Needs no display. Exits non-zero on a
  failure, or 77 (skip) when no font is found. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgfont, pgfontembed, pgfontfind, pgcanvasmem, pgrolefont, pgui,
  SysUtils;

var
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

var
  path: String;
  bodyFace, titleFace: TFontFace;
  cv: TMemCanvas;

function Px(x, y: LongInt): LongWord;
var
  base: PLongWord;
begin
  base := PLongWord(cv.Pixels);
  Px := (base + y * cv.Width + x)^;
end;

function CountNonWhite(l, t, r, b: LongInt): LongInt;
var
  x, y, n: LongInt;
begin
  n := 0;
  for y := t to b - 1 do
    for x := l to r - 1 do
      if Px(x, y) <> clWhite then Inc(n);
  CountNonWhite := n;
end;

procedure TestLabelRole;
var
  root: TWidget;
  lbl: TLabel;
  asLabel, asHeading: TPoint;
begin
  { bind a larger face to frHeading, then compare a label measured as a plain
    label against the same label promoted to a heading. }
  cv.SetRoleFont(frHeading, titleFace);
  root := TWidget.Create(nil);
  lbl := TLabel.Create(root, 'Chapter', 0, 0);
  lbl.Role := frLabel;
  asLabel := lbl.Measure(cv);
  lbl.Role := frHeading;
  asHeading := lbl.Measure(cv);
  Check(asHeading.Y > asLabel.Y, 'a label as a heading measures taller');
  Check(asHeading.X > asLabel.X, 'a label as a heading measures wider');
  root.Free;
  cv.SetRoleFont(frHeading, nil);
end;

procedure TestRoleFontSet;
var
  roles: TRoleFontSet;
  cv2: TMemCanvas;
begin
  { the host's role-font set opens a face from a path at the canvas's scale and
    binds it, so a larger heading font makes frHeading measure taller. }
  roles := TRoleFontSet.Create;
  roles.SetRole(frHeading, path, 28);
  cv2 := TMemCanvas.Create(bodyFace, 80, 40);
  roles.Apply(cv2);
  Check(cv2.TextHeight(frHeading) > cv2.TextHeight, 'a role-font set binds a bigger heading');
  { the body font is untouched by the set. }
  Check(cv2.TextHeight(frBody) = cv2.TextHeight, 'the set leaves the body font alone');
  { clearing the role and re-applying restores the body fallback. }
  roles.SetRole(frHeading, '', 0);
  roles.Apply(cv2);
  Check(cv2.TextHeight(frHeading) = cv2.TextHeight, 'clearing the set restores the fallback');
  cv2.Free;
  roles.Free;
end;

const
  S = 'Agj';
var
  bodyW, titleW, bodyH, titleH, inkBody, inkTitle: LongInt;
begin
  path := PgFindFont('');
  if path = '' then begin
    WriteLn('no font found; skipping');
    Halt(77);
  end;
  WriteLn('font: ', path);

  bodyFace := TFontFace.CreateFromFile(path, 14);
  titleFace := TFontFace.CreateFromFile(path, 28);
  Check(bodyFace.IsValid and titleFace.IsValid, 'both faces open');
  if not (bodyFace.IsValid and titleFace.IsValid) then begin
    bodyFace.Free; titleFace.Free; Halt(1);
  end;

  cv := TMemCanvas.Create(bodyFace, 240, 80);

  { with no role font set, a role falls back to the body face. }
  Check(cv.RoleFace(frTitle) = bodyFace, 'an unset role resolves to the body face');
  Check(cv.TextHeight(frTitle) = cv.TextHeight, 'an unset role measures like the body');
  Check(cv.TextWidth(S, frHeading) = cv.TextWidth(S), 'an unset role width matches the body');

  { bind a larger face to frTitle; the role now measures taller and wider. }
  cv.SetRoleFont(frTitle, titleFace);
  Check(cv.RoleFace(frTitle) = titleFace, 'a set role resolves to its own face');

  bodyH := cv.TextHeight;
  titleH := cv.TextHeight(frTitle);
  Check(titleH > bodyH, 'the title role is taller than the body');

  bodyW := cv.TextWidth(S);
  titleW := cv.TextWidth(S, frTitle);
  Check(titleW > bodyW, 'the title role is wider than the body');

  { the no-role methods still use the body face, unchanged by the binding. }
  Check(cv.TextHeight = bodyH, 'the body role is unchanged by a title binding');

  { drawing in each role lays down ink. }
  cv.Clear(clWhite);
  cv.DrawText(4, 4, S, clBlack);
  inkBody := CountNonWhite(0, 0, 240, 24);
  Check(inkBody > 0, 'the body text draws ink');

  cv.Clear(clWhite);
  cv.DrawText(4, 4, S, clBlack, frTitle);
  inkTitle := CountNonWhite(0, 0, 240, 40);
  Check(inkTitle > inkBody, 'the larger title text draws more ink');

  { clearing a role restores the body fallback. }
  cv.SetRoleFont(frTitle, nil);
  Check(cv.TextHeight(frTitle) = bodyH, 'clearing a role restores the body fallback');

  { a widget honours its role: a label promoted to frHeading measures in the
    bound heading face, not the body face. }
  TestLabelRole;

  { the host-side role-font set opens faces by path and binds them. }
  TestRoleFontSet;

  cv.Free;
  bodyFace.Free;
  titleFace.Free;

  if failures = 0 then WriteLn('all font-role checks passed')
  else WriteLn(failures, ' check(s) failed');
  Halt(Ord(failures <> 0));
end.
