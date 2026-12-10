{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfinder;

{** The Finder window: the minimalist System 7 folder window, composed from the
  widgets below it.

  A TFinderWindow is a layout composite the app drops into a window's content. It
  holds an Up button and a path label across the top, then a split with a places
  sidebar (a list of bookmarks) on the left and an icon grid on the right. It reads
  one TFsModel, so the directory, sort, filter, hidden toggle, places, and
  navigation all come from the shared model, and a synthetic provider lets a test
  drive it with no disk.

  Double-clicking a folder enters it; opening a file fires OnOpenFile, where the
  caller reads SelectedName. Clicking a place navigates to it, and Up goes to the
  parent. The menu bar the real Finder carries is the window's own, set through the
  app shell (SetMenu); this composite is the body. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, pgcanvas, pgtheme, pgui, pgfs, pgicons;

type
  TFinderWindow = class(TBox)
  private
    FTheme:     TTheme;
    FModel:     TFsModel;
    FPlaces:    TList;
    FView:      TIconView;
    FPathLabel: TLabel;
    FUpBtn:     TButton;
    FSplit:     TSplit;
  public
    OnOpenFile: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; AModel: TFsModel);
    {** rebuild the sidebar, grid, and path from the model's current state. }
    procedure Reload;
    {** navigate to a path and reload; returns success. }
    function Navigate(const path: String): Boolean;
    {** go to the parent directory and reload; returns success. }
    function UpDir: Boolean;
    {** the selected tile's name, or ''. }
    function SelectedName: String;
    property Model:  TFsModel  read FModel;
    property View:   TIconView read FView;
    property Places: TList     read FPlaces;
  end;

implementation

{ ---- callbacks, routed through sender.Data ---- }

procedure FinderOpen(sender: TWidget);
var
  f: TFinderWindow;
  sel, tag: LongInt;
  e: TFsEntry;
begin
  f := TFinderWindow(sender.Data);
  sel := f.FView.SelectedIndex;
  if sel < 0 then exit;
  tag := f.FView.ItemTag(sel);
  if (tag < 0) or (tag >= f.FModel.Count) then exit;
  e := f.FModel.Entry(tag);
  if e.Kind = fkFolder then
    f.Navigate(IncludeTrailingPathDelimiter(f.FModel.Path) + e.Name)
  else if Assigned(f.OnOpenFile) then
    f.OnOpenFile(f);
end;

procedure FinderPlace(sender: TWidget);
var
  f: TFinderWindow;
  i: LongInt;
begin
  f := TFinderWindow(sender.Data);
  i := f.FPlaces.Selected;
  if (i >= 0) and (i < f.FModel.PlaceCount) then
    f.Navigate(f.FModel.Place(i).Path);
end;

procedure FinderUp(sender: TWidget);
var
  f: TFinderWindow;
begin
  f := TFinderWindow(sender.Data);
  f.UpDir;
end;

{ ---- TFinderWindow ---- }

constructor TFinderWindow.Create(AParent: TWidget; ATheme: TTheme; AModel: TFsModel);
var
  top: TBox;
begin
  inherited Create(AParent, bdColumn);
  FTheme := ATheme;
  FModel := AModel;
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

  FSplit := TSplit.Create(Self, ATheme, spLeftRight);
  FSplit.Grow := 1;
  FSplit.AlignFill := True;
  FSplit.Ratio := 280;
  FSplit.MinSize := 60;

  FPlaces := TList.Create(FSplit.PaneA, ATheme);
  FPlaces.AlignFill := True;
  FPlaces.Grow := 1;             { fill the pane's main (vertical) axis }
  FPlaces.Data := Self;
  FPlaces.OnSelect := @FinderPlace;
  FPlaces.OnActivate := @FinderPlace;

  FView := TIconView.Create(FSplit.PaneB, ATheme);
  FView.AlignFill := True;
  FView.Grow := 1;
  FView.Data := Self;
  FView.OnActivate := @FinderOpen;
end;

procedure TFinderWindow.Reload;
var
  i: LongInt;
  e: TFsEntry;
begin
  FView.Clear;
  for i := 0 to FModel.Count - 1 do begin
    e := FModel.Entry(i);
    FView.AddItem(e.Name, IconForEntry(e.Kind, e.Name), i);
  end;
  FPlaces.Clear;
  for i := 0 to FModel.PlaceCount - 1 do
    FPlaces.AddItem(FModel.Place(i).Name);
  FPlaces.Deselect;    { no place highlighted, so any click navigates }
  FPathLabel.Caption := FModel.Path;
end;

function TFinderWindow.Navigate(const path: String): Boolean;
begin
  Navigate := FModel.GoToPath(path);
  if Navigate then Reload;
end;

function TFinderWindow.UpDir: Boolean;
begin
  UpDir := FModel.Up;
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
