{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program table;

{** The data table. The logic part drives a table with a stub canvas: columns and
  rows load, a numeric sort reorders the rows while the selection follows its row
  by identity, clicking the same header reverses the order, the arrow keys move
  the selection, and a header click through the widget sorts. The --shot part
  renders a sorted table with a selected row and saves build/table.bmp. Exits
  non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, SysUtils;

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

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure Load(t: TTable; var idPear, idApple, idKiwi: LongInt);
begin
  t.Clear;
  idPear  := t.AddRow(['Pear', '30', 'Fruit']);
  idApple := t.AddRow(['Apple', '10', 'Fruit']);
  idKiwi  := t.AddRow(['Kiwi', '20', 'Fruit']);
end;

procedure RunLogic;
var
  t: TTable;
  idPear, idApple, idKiwi: LongInt;
  e: TUIEvent;
begin
  t := TTable.Create(nil, theme);
  t.AddColumn('Name', 100, 1, caLeft, False);
  t.AddColumn('Size', 60, 0, caRight, True);
  t.AddColumn('Kind', 80, 0, caLeft, False);
  Check(t.ColumnCount = 3, 'three columns loaded');

  Load(t, idPear, idApple, idKiwi);
  t.Arrange(Rect(0, 0, 260, 120), cv);
  Check(t.RowCount = 3, 'three rows loaded');
  Check(t.CellAt(0, 0) = 'Pear', 'the first row is Pear in input order');
  Check(t.Selected = idPear, 'the first row is selected by default');

  { select Kiwi, then sort by Size ascending: 10,20,30 -> Apple,Kiwi,Pear }
  t.SelectId(idKiwi);
  t.SortBy(1);
  Check(t.CellAt(0, 0) = 'Apple', 'a numeric sort orders by value, not text');
  Check(t.CellAt(1, 0) = 'Kiwi', 'Kiwi sorts to the middle by its size');
  Check(t.Selected = idKiwi, 'the selection follows its row across a sort');

  { sort the same column again to reverse: 30,20,10 -> Pear,Kiwi,Apple }
  t.SortBy(1);
  Check(t.CellAt(0, 0) = 'Pear', 'clicking the same header reverses the order');
  Check(not t.SortAscending, 'the sort is now descending');

  { a text sort on Name ascending: Apple,Kiwi,Pear }
  t.SortBy(0);
  Check(t.CellAt(0, 0) = 'Apple', 'a text sort orders alphabetically');

  { arrow keys move the selection down the display order }
  t.SelectId(idApple);           { Apple is row 0 after the name sort }
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyArrowDown;
  t.OnKeyDown(e);
  Check(t.Selected = idKiwi, 'Down moves the selection to the next display row');

  { a header click through the widget sorts by Size }
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseDown;
  e.Pos := Pt(130, 5);           { within the Size column header band }
  t.OnMouseDown(e);
  Check(t.SortColumn = 1, 'a header click sorts by that column');

  t.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Table';
  MakeChrome.Flags := [wfClose, wfZoom, wfGrow]; MakeChrome.Active := True;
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
  t: TTable;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Table', 300, 200);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Table', [wfClose, wfZoom, wfGrow], 300, 200);
  t := TTable.Create(win.Content, theme);
  t.AlignFill := True;
  t.AddColumn('Name', 110, 1, caLeft, False);
  t.AddColumn('Size', 60, 0, caRight, True);
  t.AddColumn('Kind', 70, 0, caLeft, False);
  t.AddRow(['README.md', '2048', 'Text']);
  t.AddRow(['pgui.pas', '48000', 'Source']);
  t.AddRow(['Makefile', '3600', 'Text']);
  t.AddRow(['build', '512', 'Folder']);
  t.AddRow(['DESIGN.md', '12800', 'Text']);
  t.SortBy(1);                    { by size, ascending }
  t.SelectId(2);                  { the pgui.pas row's Id }

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/table.bmp') then WriteLn('wrote build/table.bmp')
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
  if failures = 0 then WriteLn('all table checks passed')
  else WriteLn(failures, ' table check(s) failed');
  Halt(Ord(failures <> 0));
end.
