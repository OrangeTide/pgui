{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program icons;

{** The desktop icon set. The logic part checks the built-in glyphs carry vector
  art and that IconForEntry picks a folder glyph for a folder and an app glyph for
  an executable name. The --shot part renders every glyph as a labelled tile and
  saves build/icons.bmp. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgicons, pgfs, SysUtils;

var
  theme:    TTheme;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function SameGlyph(const a, b: TIconGlyph): Boolean;
begin
  { the built-in icons are vector-backed, so identity is the vector reference;
    a bitmap glyph (Vec = nil) compares by its shape instead }
  if (a.Vec <> nil) or (b.Vec <> nil) then
    SameGlyph := a.Vec = b.Vec
  else
    SameGlyph := (a.W = b.W) and (a.H = b.H) and (Length(a.Ink) = Length(b.Ink));
end;

procedure RunLogic;
begin
  Check((IconFolder.W > 0) and (IconFolder.Vec <> nil), 'the folder glyph is non-empty');
  Check((IconDocument.W > 0) and (IconDocument.Vec <> nil), 'the document glyph has art');
  Check(SameGlyph(IconForEntry(fkFolder, 'stuff'), IconFolder), 'a folder entry gets the folder glyph');
  Check(SameGlyph(IconForEntry(fkFile, 'run.sh'), IconApp), 'an executable name gets the app glyph');
  Check(SameGlyph(IconForEntry(fkFile, 'notes.md'), IconDocument), 'a plain file gets the document glyph');
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Icon Set';
  MakeChrome.Flags := [wfClose, wfZoom]; MakeChrome.Active := True;
end;

function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var th: TTheme; wc: TWindowChrome;
begin
  ChromeHit := phNormal; th := TTheme(user);
  wc := MakeChrome(w, h);
  if y < th.TitleBarHeight then begin
    if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then ChromeHit := phNormal
    else ChromeHit := phDrag;
  end;
end;

procedure AddCell(row: TBox; const caption: String; const g: TIconGlyph; sel: Boolean);
var
  c: TIconCell;
begin
  c := TIconCell.Create(row, theme, caption);
  c.Glyph := g;
  c.Selected := sel;
end;

procedure RunShot;
var
  id: TPgWindowId;
  win: TWindow;
  row: TBox;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Icon Set', 420, 130);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Icon Set', [wfClose, wfZoom], 420, 130);
  row := TBox.Create(win.Content, bdRow);
  row.AlignFill := True;
  row.Pad := 14; row.Gap := 10; row.Align := baStart;
  AddCell(row, 'Folder', IconFolder, False);
  AddCell(row, 'Open', IconFolderOpen, False);
  AddCell(row, 'Document', IconDocument, True);
  AddCell(row, 'App', IconApp, False);
  AddCell(row, 'Disk', IconDisk, False);
  AddCell(row, 'Up', IconUp, False);

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/icons.bmp') then WriteLn('wrote build/icons.bmp')
  else WriteLn('screenshot failed');
  win.Free; host.Free;
end;

var
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  theme := TSystem7Theme.Create;
  RunLogic;
  if shot then RunShot;
  theme.Free;
  if failures = 0 then WriteLn('all icons checks passed')
  else WriteLn(failures, ' icons check(s) failed');
  Halt(Ord(failures <> 0));
end.
