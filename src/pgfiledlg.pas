{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfiledlg;

{** The open and save file dialog: the integration test for the stack below it.

  A TFileDialog is a modal dialog composed from a places sidebar (a list), a
  sortable table of entries, a path field for the name, a filter combo for the
  format, the overwrite notice, and the filesystem model. Open mode picks an
  existing file; save mode types a name and confirms an overwrite through a notice.
  Every piece is a widget already built in earlier arcs, so the dialog is where
  they meet.

  Show it with ShowModal over a window; OnAccept fires with ResultPath when the
  user commits, and the dialog closes. It reads a TFsModel, so a synthetic provider
  drives it with no disk. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, pgcanvas, pgtheme, pgui, pgfs, pgbrowse;

type
  TFileMode = (fmOpen, fmSave);

  TStringArray = array of String;

  TFileDialog = class(TDialog)
  private
    FModel:      TFsModel;
    FBrowse:     TFsBrowser;
    FMode:       TFileMode;
    FDirLabel:   TLabel;
    FTable:      TTable;
    FPlaces:     TList;
    FPathField:  TTextField;
    FFilter:     TCombo;
    FAccept:     TButton;
    FCancel:     TButton;
    FFilterExts: array of TStringArray;
    FResultPath: String;
    procedure BuildColumns;
    procedure Reload;
    function FindFile(const name: String): Boolean;
    procedure DoAccept;
    procedure Finalize;
    procedure ApplyFilter;
  public
    OnAccept: TNotifyProc;
    constructor Create(ATheme: TTheme; AModel: TFsModel; AMode: TFileMode);
    destructor Destroy; override;
    {** add a format filter: a caption and the extensions it allows (empty for
      every file). The first filter added is the initial one. }
    procedure AddFilter(const caption: String; const exts: array of String);
    {** enter a directory and refresh. }
    function Navigate(const path: String): Boolean;
    property Mode:       TFileMode read FMode;
    property Model:      TFsModel  read FModel;
    property ResultPath: String    read FResultPath;
    property Table:      TTable      read FTable;
    property Places:     TList       read FPlaces;
    property PathField:  TTextField  read FPathField;
    property Filter:     TCombo      read FFilter;
  end;

implementation

{ ---- callbacks ---- }

procedure FdTableSelect(sender: TWidget);
var
  d: TFileDialog;
  tag: LongInt;
  e: TFsEntry;
begin
  d := TFileDialog(TWidget(sender).Data);
  tag := d.FTable.RowTag(d.FTable.Selected);
  if (tag < 0) or (tag >= d.FModel.Count) then exit;
  e := d.FModel.Entry(tag);
  if e.Kind = fkFile then d.FPathField.SetText(e.Name);
end;

procedure FdTableOpen(sender: TWidget);
var
  d: TFileDialog;
  tag: LongInt;
  e: TFsEntry;
begin
  d := TFileDialog(TWidget(sender).Data);
  tag := d.FTable.RowTag(d.FTable.Selected);
  if (tag < 0) or (tag >= d.FModel.Count) then exit;
  e := d.FModel.Entry(tag);
  if e.Kind = fkFolder then
    d.Navigate(d.FModel.ChildPath(e.Name))
  else
    d.DoAccept;
end;

procedure FdPlaceSelect(sender: TWidget);
var
  d: TFileDialog;
  i: LongInt;
begin
  d := TFileDialog(TWidget(sender).Data);
  i := d.FPlaces.Selected;
  if (i >= 0) and (i < d.FModel.PlaceCount) then
    d.Navigate(d.FModel.Place(i).Path);
end;

procedure FdFilterChange(sender: TWidget);
begin
  TFileDialog(TWidget(sender).Data).ApplyFilter;
end;

procedure FdAcceptClick(sender: TWidget);
begin
  TFileDialog(TWidget(sender).Data).DoAccept;
end;

procedure FdOverwriteOK(sender: TWidget);
begin
  { the notice closes itself; finalize the save it was confirming }
  TFileDialog(TWidget(sender).Data).Finalize;
end;

procedure FdCancelClick(sender: TWidget);
begin
  TFileDialog(TWidget(sender).Data).CloseModal;
end;

{ ---- TFileDialog ---- }

constructor TFileDialog.Create(ATheme: TTheme; AModel: TFsModel; AMode: TFileMode);
var
  row, fieldRow, filterRow: TBox;
  acceptCap, title: String;
begin
  if AMode = fmSave then begin title := 'Save'; acceptCap := 'Save'; end
  else begin title := 'Open'; acceptCap := 'Open'; end;
  inherited Create(ATheme, title);
  FModel := AModel;
  FBrowse := TFsBrowser.Create(AModel, False);
  FMode := AMode;

  FDirLabel := TLabel.Create(Content, '', 0, 0);

  row := TBox.Create(Content, bdRow);
  row.Gap := 8;
  row.Align := baStretch;

  FPlaces := TList.Create(row, ATheme);
  FPlaces.SetPreferred(110, 190);
  FPlaces.Data := Self;
  FPlaces.OnSelect := @FdPlaceSelect;
  FPlaces.OnActivate := @FdPlaceSelect;

  FTable := TTable.Create(row, ATheme);
  FTable.SetPreferred(280, 190);
  FTable.AlignFill := True;    { fills the row's leftover width and its height }
  FTable.Data := Self;
  BuildColumns;
  FTable.OnSelect := @FdTableSelect;
  FTable.OnActivate := @FdTableOpen;

  fieldRow := TBox.Create(Content, bdRow);
  fieldRow.Gap := 8;
  fieldRow.Align := baCenter;
  TLabel.Create(fieldRow, 'Name:', 0, 0);
  FPathField := TTextField.Create(fieldRow, ATheme, 0, 0, 200, 22);
  FPathField.SetPreferred(200, 22);
  FPathField.Grow := 1;

  filterRow := TBox.Create(Content, bdRow);
  filterRow.Gap := 8;
  filterRow.Align := baCenter;
  TLabel.Create(filterRow, 'Format:', 0, 0);
  FFilter := TCombo.Create(filterRow, ATheme, 0, 0, 180, 22);
  FFilter.SetPreferred(180, 22);
  FFilter.Data := Self;
  FFilter.OnChange := @FdFilterChange;

  FCancel := AddButton('Cancel', False, True);
  FCancel.Data := Self;
  FCancel.OnClick := @FdCancelClick;
  FAccept := AddButton(acceptCap, True, False);
  FAccept.Data := Self;
  FAccept.OnClick := @FdAcceptClick;
end;

destructor TFileDialog.Destroy;
begin
  FBrowse.Free;
  inherited Destroy;
end;

procedure TFileDialog.BuildColumns;
var
  c: LongInt;
  align: TColAlign;
begin
  for c := 0 to FBrowse.ColumnCount - 1 do begin
    if FBrowse.ColumnRightAlign(c) then align := caRight else align := caLeft;
    FTable.AddColumn(FBrowse.ColumnTitle(c), FBrowse.ColumnWidth(c),
                     Ord(c = 0), align, FBrowse.ColumnRightAlign(c));
  end;
end;

procedure TFileDialog.AddFilter(const caption: String; const exts: array of String);
var
  i, n: LongInt;
begin
  FFilter.AddItem(caption);
  n := Length(FFilterExts);
  SetLength(FFilterExts, n + 1);
  SetLength(FFilterExts[n], Length(exts));
  for i := 0 to High(exts) do FFilterExts[n][i] := exts[i];
end;

procedure TFileDialog.ApplyFilter;
var
  sel: LongInt;
begin
  sel := FFilter.Selected;
  if (sel >= 0) and (sel <= High(FFilterExts)) then
    FModel.SetFilter(FFilterExts[sel])
  else
    FModel.ClearFilter;
  Reload;
end;

function TFileDialog.Navigate(const path: String): Boolean;
begin
  Navigate := FModel.GoToPath(path);
  if Navigate then Reload;
end;

procedure TFileDialog.Reload;
var
  i, c, id, nc: LongInt;
  cells: TStringArray;
begin
  FTable.Clear;
  nc := FBrowse.ColumnCount;
  SetLength(cells, nc);
  for i := 0 to FBrowse.Count - 1 do begin
    for c := 0 to nc - 1 do cells[c] := FBrowse.ItemCell(i, c);
    id := FTable.AddRow(cells);
    FTable.SetRowTag(id, i);
  end;
  FPlaces.Clear;
  for i := 0 to FModel.PlaceCount - 1 do FPlaces.AddItem(FModel.Place(i).Name);
  FPlaces.Deselect;
  FDirLabel.Caption := FModel.Path;
end;

function TFileDialog.FindFile(const name: String): Boolean;
begin
  { ask the model's full listing, not the filtered view (FModel.Count/Entry), so
    the overwrite prompt still fires for a file the active filter hides. }
  FindFile := FModel.HasFile(name);
end;

procedure TFileDialog.DoAccept;
var
  name: String;
  notice: TNotice;
begin
  name := FPathField.Text;
  if name = '' then exit;    { nothing to accept yet }
  if (FMode = fmSave) and FindFile(name) then begin
    { confirm before replacing an existing file }
    notice := TNotice.Create(FTheme, 'Replace?',
                             '"' + name + '" already exists. Replace it?', True);
    notice.Data := Self;
    notice.OnOK := @FdOverwriteOK;
    notice.ShowModal(FWin);
    exit;
  end;
  Finalize;
end;

procedure TFileDialog.Finalize;
begin
  FResultPath := FModel.ChildPath(FPathField.Text);
  if Assigned(OnAccept) then OnAccept(Self);
  CloseModal;
end;

end.
