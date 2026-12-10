{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program inventory;

{** The Finder over abstract data: a game inventory, not a filesystem.

  The same TFinderWindow the file browser uses here drives an in-memory inventory
  through a browse model (pgbrowse). The top level holds category containers
  (Weapons, Potions, Armor); entering one lists its items, and selecting an item
  shows it in the status line. The places sidebar jumps to a category. No disk is
  touched: the data is the model's own, which shows the Finder is not welded to
  files.

  Run it with `make run-inventory`; `make run-inventory ARGS=--shot` renders one
  frame to build/inventory.bmp. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgapp,
  pgbrowse, pgfinder, pgicons;

{ ---- the inventory browse model ---- }

type
  TNode = record
    Name:      String;
    Container: Boolean;
    Weapon:    Boolean;          { picks the leaf icon }
    Kids:      array of LongInt;
  end;

  TInvBrowse = class(TBrowseModel)
  private
    FNodes: array of TNode;
    FCur:   LongInt;
    FStack: array of LongInt;
    procedure AddNode(const name: String; container, weapon: Boolean;
                      const kids: array of LongInt);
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
  end;

procedure TInvBrowse.AddNode(const name: String; container, weapon: Boolean;
  const kids: array of LongInt);
var k: LongInt;
begin
  SetLength(FNodes, Length(FNodes) + 1);
  FNodes[High(FNodes)].Name := name;
  FNodes[High(FNodes)].Container := container;
  FNodes[High(FNodes)].Weapon := weapon;
  SetLength(FNodes[High(FNodes)].Kids, Length(kids));
  for k := 0 to High(kids) do FNodes[High(FNodes)].Kids[k] := kids[k];
end;

constructor TInvBrowse.Create;
begin
  inherited Create;
  AddNode('Inventory', True,  False, [1, 2, 3]);   { 0 root }
  AddNode('Weapons',   True,  False, [4, 5, 6]);    { 1 }
  AddNode('Potions',   True,  False, [7, 8]);       { 2 }
  AddNode('Armor',     True,  False, [9, 10]);      { 3 }
  AddNode('Short Sword', False, True,  []);         { 4 }
  AddNode('War Axe',     False, True,  []);         { 5 }
  AddNode('Long Bow',    False, True,  []);         { 6 }
  AddNode('Healing',     False, False, []);         { 7 }
  AddNode('Mana',        False, False, []);         { 8 }
  AddNode('Leather Vest',False, True,  []);         { 9 }
  AddNode('Iron Helm',   False, True,  []);         { 10 }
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
var n: LongInt;
begin
  n := Kid(i);
  if FNodes[n].Container then ItemIcon := IconFolder
  else if FNodes[n].Weapon then ItemIcon := IconApp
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
  PlaceCount := 3;
end;

function TInvBrowse.PlaceName(i: LongInt): String;
begin
  case i of
    0: PlaceName := 'Weapons';
    1: PlaceName := 'Potions';
  else PlaceName := 'Armor';
  end;
end;

function TInvBrowse.GoToPlace(i: LongInt): Boolean;
begin
  SetLength(FStack, 1);
  FStack[0] := 0;             { the root, so Up returns there }
  FCur := i + 1;             { nodes 1, 2, 3 are the categories }
  GoToPlace := True;
end;

{ ---- the app ---- }

var
  host:   TSdlHost;
  theme:  TTheme;
  app:    TApp;
  win:    TWindow;
  inv:    TInvBrowse;
  finder: TFinderWindow;
  status: TLabel;

procedure OnOpenItem(sender: TWidget);
begin
  status.Caption := 'Selected: ' + finder.SelectedName;
end;

var
  col:  TBox;
  shot: Boolean;
  id:   TPgWindowId;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TSdlHost.Create(14);
  if not host.Ready then begin
    WriteLn('host init failed (no display, or no font found)');
    host.Free; Halt(2);
  end;
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);

  inv := TInvBrowse.Create;

  win := app.NewWindow('Inventory', [wfClose, wfZoom, wfGrow, wfDrag], 440, 300);

  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Gap := 2;
  col.Align := baStretch;

  finder := TFinderWindow.Create(col, theme, inv);   { the abstract constructor }
  finder.AlignFill := True;
  finder.OnOpenFile := @OnOpenItem;

  status := TLabel.Create(col, 'Open a category, then an item.', 0, 0);
  status.SetPreferred(0, 18);

  finder.Reload;

  if shot then begin
    inv.EnterItem(0);          { show the Weapons category in the shot }
    finder.Reload;
    finder.View.SelectIndex(0);
    app.PaintAll;
    id := app.HostId(win);
    if host.SaveShot(id, 'build/inventory.bmp') then
      WriteLn('wrote build/inventory.bmp')
    else
      WriteLn('screenshot failed');
  end else
    app.Run;

  app.Free;
  theme.Free;
  host.Free;
  inv.Free;
end.
