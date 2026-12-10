{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program iconcell;

{** The icon-and-label cell. The logic part builds a glyph from ASCII art and
  drives a cell with a stub canvas: it measures to a positive size, a click
  selects it and fires OnSelect, a click on the selected cell fires OnActivate,
  and Return activates it. The --shot part renders a row of tiles, one selected,
  and saves build/iconcell.bmp. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, SysUtils;

{ ---- a glyph from ASCII rows: '#' is ink over paper, '.' is paper only,
  a space is transparent. The rows must be W wide and there must be H of them. }
function BuildGlyph(const rows: array of String): TIconGlyph;
var
  g: TIconGlyph;
  r, c, bytesPerRow, idx: LongInt;
  ch: Char;
begin
  g.H := Length(rows);
  g.W := Length(rows[0]);
  bytesPerRow := (g.W + 7) div 8;
  g.RowBytes := bytesPerRow;
  g.Vec := nil;
  SetLength(g.Ink, g.H * bytesPerRow);
  SetLength(g.Paper, g.H * bytesPerRow);
  FillChar(g.Ink[0], Length(g.Ink), 0);
  FillChar(g.Paper[0], Length(g.Paper), 0);
  for r := 0 to g.H - 1 do
    for c := 0 to g.W - 1 do begin
      ch := rows[r][c + 1];
      idx := r * bytesPerRow + (c div 8);
      if (ch = '#') or (ch = '.') then
        g.Paper[idx] := g.Paper[idx] or (Byte($80) shr (c mod 8));
      if ch = '#' then
        g.Ink[idx] := g.Ink[idx] or (Byte($80) shr (c mod 8));
    end;
  BuildGlyph := g;
end;

function DocGlyph: TIconGlyph;
begin
  DocGlyph := BuildGlyph([
    '############    ',
    '#..........#    ',
    '#.########.#    ',
    '#..........#    ',
    '#.########.#    ',
    '#..........#    ',
    '#.########.#    ',
    '#..........#    ',
    '#.####.....#    ',
    '#..........#    ',
    '############    ',
    '                ']);
end;

function FolderGlyph: TIconGlyph;
begin
  FolderGlyph := BuildGlyph([
    '#####           ',
    '#...############',
    '#..............#',
    '#..............#',
    '#..............#',
    '#..............#',
    '#..............#',
    '################',
    '                ',
    '                ',
    '                ',
    '                ']);
end;

type
  TStubCanvas = class(TCanvas)
  protected
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
  end;

procedure TStubCanvas.DoApplyClip(const r: TRect); begin end;
procedure TStubCanvas.DoDisableClip; begin end;
procedure TStubCanvas.FillRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.FrameRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.HLine(x1, x2, y: LongInt; c: TColor); begin end;
procedure TStubCanvas.VLine(x, y1, y2: LongInt; c: TColor); begin end;
procedure TStubCanvas.DrawText(x, y: LongInt; const s: String; c: TColor); begin end;
function  TStubCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * 7; end;
function  TStubCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TStubCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;

var
  theme:    TTheme;
  cv:       TStubCanvas;
  failures: LongInt = 0;
  selFired, actFired: LongInt;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure OnSel(sender: TWidget); begin Inc(selFired); end;
procedure OnAct(sender: TWidget); begin Inc(actFired); end;

procedure RunLogic;
var
  cell: TIconCell;
  sz: TPoint;
  e: TUIEvent;
begin
  cell := TIconCell.Create(nil, theme, 'Report');
  cell.Glyph := DocGlyph;
  cell.OnSelect := @OnSel;
  cell.OnActivate := @OnAct;

  sz := cell.Measure(cv);
  Check((sz.X > 0) and (sz.Y > 0), 'the cell measures a positive size');
  Check(sz.X >= cell.Glyph.W * cell.Scale, 'the cell is at least as wide as its icon');

  selFired := 0; actFired := 0;
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseDown; e.Pos := Pt(1, 1);
  cell.OnMouseDown(e);
  Check(cell.Selected, 'a click selects the cell');
  Check((selFired = 1) and (actFired = 0), 'the first click fires OnSelect only');

  cell.OnMouseDown(e);
  Check(actFired = 1, 'a click on the selected cell fires OnActivate');

  actFired := 0;
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyReturn;
  cell.OnKeyDown(e);
  Check((actFired = 1) and e.Handled, 'Return activates the cell');

  cell.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Icons';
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

procedure RunShot;
var
  id: TPgWindowId;
  win: TWindow;
  row: TBox;
  a, b, c: TIconCell;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Icons', 320, 150);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Icons', [wfClose, wfZoom], 320, 150);
  row := TBox.Create(win.Content, bdRow);
  row.AlignFill := True;
  row.Pad := 16; row.Gap := 14; row.Align := baStart;
  a := TIconCell.Create(row, theme, 'Documents');
  a.Glyph := FolderGlyph;
  b := TIconCell.Create(row, theme, 'Report');
  b.Glyph := DocGlyph;
  b.Selected := True;
  c := TIconCell.Create(row, theme, 'Notes');
  c.Glyph := DocGlyph;

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/iconcell.bmp') then WriteLn('wrote build/iconcell.bmp')
  else WriteLn('screenshot failed');
  win.Free; host.Free;
end;

var
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  theme := TSystem7Theme.Create;
  cv := TStubCanvas.Create;
  RunLogic;
  cv.Free;
  if shot then RunShot;
  theme.Free;
  if failures = 0 then WriteLn('all iconcell checks passed')
  else WriteLn(failures, ' iconcell check(s) failed');
  Halt(Ord(failures <> 0));
end.
