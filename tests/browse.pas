{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program browse;

{** The Finder over abstract, non-file data (pgbrowse).

  A synthetic in-memory browse model stands in for an application's data: a tiny
  game inventory, two category containers (Weapons, Potions) each holding a few
  item leaves. The checks drive a real TFinderWindow bound to that model, with no
  filesystem: the grid lists the categories, entering one navigates into it,
  opening a leaf fires the open callback with the item name, a place jumps to a
  category, and Up returns to the top. This proves the Finder widget is
  data-agnostic. All checks run against a stub canvas. Exits non-zero on failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pgui, pgbrowse, pgfinder, pgicons, SysUtils;

{ ---- a synthetic in-memory browse model ---- }

type
  TNode = record
    Name:      String;
    Container: Boolean;
    Qty:       LongInt;            { a non-file field, for the details columns }
    Kids:      array of LongInt;   { indices into the node table }
  end;

  TInvBrowse = class(TBrowseModel)
  private
    FNodes: array of TNode;
    FCur:   LongInt;               { the current container node }
    FStack: array of LongInt;      { the parent chain }
    function Kid(i: LongInt): LongInt;
  public
    constructor Create;
    function Count: LongInt; override;
    function ItemName(i: LongInt): String; override;
    function ItemIsContainer(i: LongInt): Boolean; override;
    function ItemIcon(i: LongInt): TIconGlyph; override;
    function EnterItem(i: LongInt): Boolean; override;
    function Up: Boolean; override;
    function LocationLabel: String; override;
    function PlaceCount: LongInt; override;
    function PlaceName(i: LongInt): String; override;
    function GoToPlace(i: LongInt): Boolean; override;
    { the details columns: a non-file model's own fields }
    function ColumnCount: LongInt; override;
    function ColumnTitle(c: LongInt): String; override;
    function ColumnRightAlign(c: LongInt): Boolean; override;
    function ItemCell(i, c: LongInt): String; override;
  end;

constructor TInvBrowse.Create;
  procedure AddNode(const name: String; container: Boolean; qty: LongInt;
                    const kids: array of LongInt);
  var k: LongInt;
  begin
    SetLength(FNodes, Length(FNodes) + 1);
    FNodes[High(FNodes)].Name := name;
    FNodes[High(FNodes)].Container := container;
    FNodes[High(FNodes)].Qty := qty;
    SetLength(FNodes[High(FNodes)].Kids, Length(kids));
    for k := 0 to High(kids) do FNodes[High(FNodes)].Kids[k] := kids[k];
  end;
begin
  inherited Create;
  AddNode('Inventory', True,  0, [1, 2]);   { 0 root }
  AddNode('Weapons',   True,  0, [3, 4]);   { 1 }
  AddNode('Potions',   True,  0, [5, 6]);   { 2 }
  AddNode('Sword',     False, 1, []);       { 3 }
  AddNode('Axe',       False, 2, []);       { 4 }
  AddNode('Heal',      False, 9, []);       { 5 }
  AddNode('Mana',      False, 4, []);       { 6 }
  FCur := 0;
end;

function TInvBrowse.Kid(i: LongInt): LongInt;
begin
  Kid := FNodes[FCur].Kids[i];
end;

function TInvBrowse.Count: LongInt;
begin
  Count := Length(FNodes[FCur].Kids);
end;

function TInvBrowse.ItemName(i: LongInt): String;
begin
  ItemName := FNodes[Kid(i)].Name;
end;

function TInvBrowse.ItemIsContainer(i: LongInt): Boolean;
begin
  ItemIsContainer := FNodes[Kid(i)].Container;
end;

function TInvBrowse.ItemIcon(i: LongInt): TIconGlyph;
begin
  if FNodes[Kid(i)].Container then ItemIcon := IconFolder
  else ItemIcon := IconDocument;
end;

function TInvBrowse.EnterItem(i: LongInt): Boolean;
begin
  if not FNodes[Kid(i)].Container then exit(False);
  SetLength(FStack, Length(FStack) + 1);
  FStack[High(FStack)] := FCur;
  FCur := Kid(i);
  EnterItem := True;
end;

function TInvBrowse.Up: Boolean;
begin
  if Length(FStack) = 0 then exit(False);
  FCur := FStack[High(FStack)];
  SetLength(FStack, Length(FStack) - 1);
  Up := True;
end;

function TInvBrowse.LocationLabel: String;
begin
  LocationLabel := FNodes[FCur].Name;
end;

function TInvBrowse.PlaceCount: LongInt;
begin
  PlaceCount := 2;
end;

function TInvBrowse.PlaceName(i: LongInt): String;
begin
  if i = 0 then PlaceName := 'Weapons' else PlaceName := 'Potions';
end;

function TInvBrowse.GoToPlace(i: LongInt): Boolean;
begin
  SetLength(FStack, 1);
  FStack[0] := 0;              { parent is the root, so Up returns there }
  if i = 0 then FCur := 1 else FCur := 2;
  GoToPlace := True;
end;

function TInvBrowse.ColumnCount: LongInt;
begin
  ColumnCount := 3;
end;

function TInvBrowse.ColumnTitle(c: LongInt): String;
begin
  case c of
    0: ColumnTitle := 'Name';
    1: ColumnTitle := 'Type';
    2: ColumnTitle := 'Qty';
  else
    ColumnTitle := '';
  end;
end;

function TInvBrowse.ColumnRightAlign(c: LongInt): Boolean;
begin
  ColumnRightAlign := c = 2;
end;

function TInvBrowse.ItemCell(i, c: LongInt): String;
begin
  case c of
    0: ItemCell := FNodes[Kid(i)].Name;
    1: if FNodes[Kid(i)].Container then ItemCell := 'Category'
       else ItemCell := 'Item';
    2: if FNodes[Kid(i)].Container then ItemCell := ''
       else ItemCell := IntToStr(FNodes[Kid(i)].Qty);
  else
    ItemCell := '';
  end;
end;

{ ---- stub canvas ---- }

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

{ ---- checks ---- }

var
  theme:    TTheme;
  failures: LongInt = 0;
  opened:   String = '';

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure OnOpen(sender: TWidget);
begin
  opened := TFinderWindow(sender).SelectedName;
end;

procedure Activate(f: TFinderWindow; idx: LongInt);
var e: TUIEvent;
begin
  f.View.SelectIndex(idx);
  e := Default(TUIEvent);
  e.Kind := uiKeyDown;
  e.Key := UIKeyReturn;
  f.View.OnKeyDown(e);
end;

procedure ActivateRow(t: TBrowseTable; idx: LongInt);
var e: TUIEvent;
begin
  t.Table.Selected := t.Table.RowId(idx);
  e := Default(TUIEvent);
  e.Kind := uiKeyDown;
  e.Key := UIKeyReturn;
  t.Table.OnKeyDown(e);
end;

var
  cv:   TStubCanvas;
  win:  TWindow;
  f:    TFinderWindow;
  inv:  TInvBrowse;
  win2: TWindow;
  tbl:  TBrowseTable;
  inv2: TInvBrowse;
begin
  theme := TSystem7Theme.Create;
  cv := TStubCanvas.Create;
  inv := TInvBrowse.Create;

  win := TWindow.Create(theme, 'Inventory', [wfClose], 420, 260);
  f := TFinderWindow.Create(win.Content, theme, inv);   { the abstract constructor }
  f.AlignFill := True;
  f.OnOpenFile := @OnOpen;
  f.Reload;
  win.Paint(cv, theme);

  Check(f.Model = nil, 'a non-file Finder has no filesystem model');
  Check(f.View.Count = 2, 'the grid lists the top-level categories');
  Check(f.Browse.ItemName(0) = 'Weapons', 'the first item is the first category');
  Check(f.Browse.ItemIsContainer(0), 'a category is a container');

  { enter the Weapons category }
  Activate(f, 0);
  win.Paint(cv, theme);
  Check(f.Browse.LocationLabel = 'Weapons', 'entering a category navigates into it');
  Check(f.View.Count = 2, 'the category lists its items');
  Check(f.Browse.ItemName(0) = 'Sword', 'the first weapon shows');
  Check(not f.Browse.ItemIsContainer(0), 'an item is a leaf');

  { open a leaf: the open callback fires with its name }
  opened := '';
  Activate(f, 0);
  Check(opened = 'Sword', 'opening a leaf fires OnOpenFile with the item name');

  { Up returns to the top }
  Check(f.UpDir, 'Up leaves the category');
  Check(f.Browse.LocationLabel = 'Inventory', 'Up lands at the top');

  { a place jumps straight to a category }
  f.Places.Selected := 1;    { Potions; fires OnSelect -> GoToPlace }
  Check(f.Browse.LocationLabel = 'Potions', 'a place jumps to its category');
  Check(f.View.Count = 2, 'the place category lists its items');
  Check(f.Browse.ItemName(0) = 'Heal', 'the place shows the right items');

  { ---- the details (table) view over the same abstract model ---- }
  inv2 := TInvBrowse.Create;
  win2 := TWindow.Create(theme, 'Inventory details', [wfClose], 420, 260);
  tbl := TBrowseTable.Create(win2.Content, theme, inv2);
  tbl.AlignFill := True;
  tbl.Reload;
  win2.Paint(cv, theme);

  Check(tbl.Table.ColumnCount = 3, 'the table shows the model''s three columns');
  Check(tbl.Browse.ColumnTitle(1) = 'Type', 'the model names its second column');
  Check(tbl.Table.RowCount = 2, 'the table lists the top-level categories');
  Check(tbl.Table.CellAt(0, 0) = 'Weapons', 'the name cell is the item name');
  Check(tbl.Table.CellAt(0, 1) = 'Category', 'the type cell comes from the model');

  { enter Weapons from the table, then read an item's own fields }
  ActivateRow(tbl, 0);
  win2.Paint(cv, theme);
  Check(tbl.Browse.LocationLabel = 'Weapons', 'activating a row enters the category');
  Check(tbl.Table.CellAt(0, 0) = 'Sword', 'the entered container lists its items');
  Check(tbl.Table.CellAt(0, 2) = '1', 'the quantity cell shows the item field');

  win.Free;      { frees the finder tree; the model is the caller's }
  inv.Free;
  win2.Free;
  inv2.Free;
  cv.Free;
  theme.Free;

  if failures = 0 then WriteLn('all browse checks passed')
  else WriteLn(failures, ' browse check(s) failed');
  Halt(Ord(failures <> 0));
end.
