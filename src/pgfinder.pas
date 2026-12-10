{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfinder;

{** The Finder window: the minimalist System 7 folder window, composed from the
  widgets below it.

  A TFinderWindow is a layout composite the app drops into a window's content. It
  holds an Up button and a location label across the top, then a split with a
  places sidebar (a list of bookmarks) on the left and an icon grid on the right.

  It reads a browse model (pgbrowse.TBrowseModel), not the filesystem directly, so
  the same widget drives a directory or any application data: a contact list, a set
  of profiles, or a game inventory. The filesystem is one browse model, through the
  TFsBrowser adapter; the convenience constructor that takes a TFsModel wraps it in
  one. The window reads only an item's name, whether it is a container, and its
  icon, so a synthetic model lets a test drive it with no disk.

  Double-clicking a container enters it; opening a leaf fires OnOpenFile, where the
  caller reads SelectedName. Clicking a place navigates to it, and Up goes to the
  parent. The menu bar the real Finder carries is the window's own, set through the
  app shell (SetMenu); this composite is the body. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, pgcanvas, pgtheme, pgui, pgfs, pgbrowse;

type
  TFinderWindow = class(TBox)
  private
    FTheme:     TTheme;
    FBrowse:    TBrowseModel;
    FOwnBrowse: Boolean;        { True when the window created the browse model }
    FFs:        TFsModel;       { the underlying filesystem model, or nil }
    FPlaces:    TList;
    FView:      TIconView;
    FPathLabel: TLabel;
    FUpBtn:     TButton;
    FSplit:     TSplit;
    procedure BuildUI;
  public
    OnOpenFile: TNotifyProc;
    {** drive the filesystem: wraps the model in a TFsBrowser the window owns. }
    constructor Create(AParent: TWidget; ATheme: TTheme; AModel: TFsModel); overload;
    {** drive any browse model (application data). The caller owns the model. }
    constructor Create(AParent: TWidget; ATheme: TTheme; ABrowse: TBrowseModel); overload;
    destructor Destroy; override;
    {** rebuild the sidebar, grid, and location from the model's current state. }
    procedure Reload;
    {** navigate to a filesystem path and reload; returns success. Works only for a
      filesystem Finder (the TFsModel constructor); False otherwise. }
    function Navigate(const path: String): Boolean;
    {** go up to the parent and reload; returns success. }
    function UpDir: Boolean;
    {** the selected tile's name, or ''. }
    function SelectedName: String;
    {** the browse model the window drives. }
    property Browse: TBrowseModel read FBrowse;
    {** the filesystem model, or nil when the window drives non-file data. }
    property Model:  TFsModel  read FFs;
    property View:   TIconView read FView;
    property Places: TList     read FPlaces;
  end;

implementation

{ ---- callbacks, routed through sender.Data ---- }

procedure FinderOpen(sender: TWidget);
var
  f: TFinderWindow;
  sel, tag: LongInt;
begin
  f := TFinderWindow(sender.Data);
  sel := f.FView.SelectedIndex;
  if sel < 0 then exit;
  tag := f.FView.ItemTag(sel);
  if (tag < 0) or (tag >= f.FBrowse.Count) then exit;
  if f.FBrowse.ItemIsContainer(tag) then begin
    if f.FBrowse.EnterItem(tag) then f.Reload;
  end else if Assigned(f.OnOpenFile) then
    f.OnOpenFile(f);
end;

procedure FinderPlace(sender: TWidget);
var
  f: TFinderWindow;
  i: LongInt;
begin
  f := TFinderWindow(sender.Data);
  i := f.FPlaces.Selected;
  if (i >= 0) and (i < f.FBrowse.PlaceCount) then
    if f.FBrowse.GoToPlace(i) then f.Reload;
end;

procedure FinderUp(sender: TWidget);
var
  f: TFinderWindow;
begin
  f := TFinderWindow(sender.Data);
  f.UpDir;
end;

{ ---- TFinderWindow ---- }

procedure TFinderWindow.BuildUI;
var
  top: TBox;
begin
  Pad := 0;
  Gap := 4;
  Align := baStretch;

  top := TBox.Create(Self, bdRow);
  top.Gap := 6;
  top.Align := baCenter;
  FUpBtn := TButton.Create(top, 'Up', 0, 0, 44, 22);
  FUpBtn.SetPreferred(44, 22);
  FUpBtn.Data := Self;
  FUpBtn.OnClick := @FinderUp;
  FPathLabel := TLabel.Create(top, '', 0, 0);
  FPathLabel.Grow := 1;

  FSplit := TSplit.Create(Self, FTheme, spLeftRight);
  FSplit.AlignFill := True;      { fills the column below the toolbar }
  FSplit.Ratio := 280;
  FSplit.MinSize := 60;

  FPlaces := TList.Create(FSplit.PaneA, FTheme);
  FPlaces.AlignFill := True;     { fills the pane on both axes }
  FPlaces.Data := Self;
  FPlaces.OnSelect := @FinderPlace;
  FPlaces.OnActivate := @FinderPlace;

  FView := TIconView.Create(FSplit.PaneB, FTheme);
  FView.AlignFill := True;
  FView.Data := Self;
  FView.OnActivate := @FinderOpen;
end;

constructor TFinderWindow.Create(AParent: TWidget; ATheme: TTheme; AModel: TFsModel);
begin
  inherited Create(AParent, bdColumn);
  FTheme := ATheme;
  FFs := AModel;
  FBrowse := TFsBrowser.Create(AModel);   { the window owns the adapter }
  FOwnBrowse := True;
  BuildUI;
end;

constructor TFinderWindow.Create(AParent: TWidget; ATheme: TTheme; ABrowse: TBrowseModel);
begin
  inherited Create(AParent, bdColumn);
  FTheme := ATheme;
  FFs := nil;
  FBrowse := ABrowse;                      { the caller owns the model }
  FOwnBrowse := False;
  BuildUI;
end;

destructor TFinderWindow.Destroy;
begin
  if FOwnBrowse then FBrowse.Free;
  inherited Destroy;
end;

procedure TFinderWindow.Reload;
var
  i: LongInt;
begin
  FView.Clear;
  for i := 0 to FBrowse.Count - 1 do
    FView.AddItem(FBrowse.ItemName(i), FBrowse.ItemIcon(i), i);
  FPlaces.Clear;
  for i := 0 to FBrowse.PlaceCount - 1 do
    FPlaces.AddItem(FBrowse.PlaceName(i));
  FPlaces.Deselect;    { no place highlighted, so any click navigates }
  FPathLabel.Caption := FBrowse.LocationLabel;
end;

function TFinderWindow.Navigate(const path: String): Boolean;
begin
  Navigate := False;
  if FFs = nil then exit;               { not a filesystem Finder }
  Navigate := FFs.GoToPath(path);
  if Navigate then Reload;
end;

function TFinderWindow.UpDir: Boolean;
begin
  UpDir := FBrowse.Up;
  if UpDir then Reload;
end;

function TFinderWindow.SelectedName: String;
var
  sel: LongInt;
begin
  sel := FView.SelectedIndex;
  if sel >= 0 then SelectedName := FView.ItemName(sel) else SelectedName := '';
end;

end.
