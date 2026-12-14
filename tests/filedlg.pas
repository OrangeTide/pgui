{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program filedlg;

{** The file dialog, the integration test for the widget stack. Driven through a
  synthetic filesystem and the modal machinery: the table loads the directory, a
  format filter narrows it, selecting a file fills the name field, opening a folder
  enters it, Return accepts an open, and a save over an existing file raises the
  overwrite notice that a second Return confirms. The --shot part renders an open
  dialog over a window and saves build/filedlg.bmp. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgfs, pgfiledlg, SysUtils;

type
  TDirRec = record Path: String; Entries: TFsEntryArray; end;

  TStubProvider = class(TFsProvider)
  private
    FDirs: array of TDirRec;
    function Find(const path: String): LongInt;
  public
    procedure AddDir(const path: String);
    procedure AddEntry(const path, name: String; kind: TFsKind; size: Int64);
    function ReadDir(const path: String): TFsEntryArray; override;
    function MakeDir(const path: String): Boolean; override;
    function DirExists(const path: String): Boolean; override;
  end;

function TStubProvider.Find(const path: String): LongInt;
var i: LongInt;
begin Find := -1; for i := 0 to High(FDirs) do if FDirs[i].Path = path then exit(i); end;

procedure TStubProvider.AddDir(const path: String);
begin
  if Find(path) >= 0 then exit;
  SetLength(FDirs, Length(FDirs) + 1);
  FDirs[High(FDirs)].Path := path;
end;

procedure TStubProvider.AddEntry(const path, name: String; kind: TFsKind; size: Int64);
var d, n: LongInt;
begin
  AddDir(path); d := Find(path);
  n := Length(FDirs[d].Entries);
  SetLength(FDirs[d].Entries, n + 1);
  FDirs[d].Entries[n].Name := name;
  FDirs[d].Entries[n].Kind := kind;
  FDirs[d].Entries[n].Size := size;
  FDirs[d].Entries[n].Hidden := False;
end;

function TStubProvider.ReadDir(const path: String): TFsEntryArray;
var d: LongInt;
begin
  ReadDir := nil; d := Find(path);
  if d >= 0 then ReadDir := Copy(FDirs[d].Entries, 0, Length(FDirs[d].Entries));
end;

function TStubProvider.MakeDir(const path: String): Boolean; begin MakeDir := False; end;
function TStubProvider.DirExists(const path: String): Boolean; begin DirExists := Find(path) >= 0; end;

{ map a '/'-form literal to the native separator, so the synthetic paths match
  the separator the dialog joins with on Windows as well as Unix. }
function P(const s: String): String;
var
  i: LongInt;
begin
  P := s;
  for i := 1 to Length(P) do
    if P[i] = '/' then P[i] := PathDelim;
end;

function MakeModel: TFsModel;
var stub: TStubProvider; m: TFsModel;
begin
  stub := TStubProvider.Create;
  stub.AddDir(P('/work'));
  stub.AddEntry(P('/work'), 'images',  fkFolder, 0);
  stub.AddEntry(P('/work'), 'notes.txt', fkFile, 120);
  stub.AddEntry(P('/work'), 'draft.txt', fkFile, 800);
  stub.AddEntry(P('/work'), 'photo.png', fkFile, 40000);
  stub.AddDir(P('/work/images'));
  stub.AddEntry(P('/work/images'), 'a.png', fkFile, 1000);
  m := TFsModel.Create(stub);
  m.AddPlace('Work', P('/work'));
  MakeModel := m;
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
  failures: LongInt = 0;
  accepted: LongInt = 0;
  lastPath: String = '';

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure OnPick(sender: TWidget);
begin
  Inc(accepted);
  lastPath := TFileDialog(sender).ResultPath;
end;

var
  cv:  TStubCanvas;

function RowIdByName(d: TFileDialog; const name: String): LongInt;
var i: LongInt;
begin
  RowIdByName := -1;
  for i := 0 to d.Table.RowCount - 1 do
    if d.Table.CellAt(i, 0) = name then exit(d.Table.RowId(i));
end;

procedure KeyTo(win: TWindow; k: LongInt);
var e: TUIEvent;
begin
  e := Default(TUIEvent); e.Kind := uiKeyDown; e.Key := k;
  win.Dispatch(e);
end;

procedure RunLogic;
var
  win: TWindow;
  d: TFileDialog;
  folderId: LongInt;
  e: TUIEvent;
begin
  { ---- open mode ---- }
  win := TWindow.Create(theme, 'Host', [wfClose], 480, 320);
  d := TFileDialog.Create(theme, MakeModel, fmOpen);
  d.AddFilter('All Files', []);
  d.AddFilter('Text', ['txt']);
  d.OnAccept := @OnPick;
  d.Navigate(P('/work'));
  d.ShowModal(win);
  win.Paint(cv, theme);

  Check(d.Table.RowCount = 4, 'the table lists the directory entries');

  { the Text filter narrows to the folder plus the two txt files }
  d.Filter.Selected := 1;
  Check(d.Table.RowCount = 3, 'a format filter narrows the table');

  { selecting a file fills the name field }
  d.Table.Selected := RowIdByName(d, 'draft.txt');
  Check(d.PathField.Text = 'draft.txt', 'selecting a file fills the name field');

  { Return accepts the open }
  accepted := 0;
  KeyTo(win, UIKeyReturn);
  Check(accepted = 1, 'Return accepts the chosen file');
  Check(lastPath = P('/work/draft.txt'), 'the result path joins the directory and name');
  Check(win.ModalCount = 0, 'accepting closes the dialog');

  win.Free;

  { ---- open a folder by double-activating its row ---- }
  win := TWindow.Create(theme, 'Host', [wfClose], 480, 320);
  d := TFileDialog.Create(theme, MakeModel, fmOpen);
  d.AddFilter('All Files', []);
  d.Navigate(P('/work'));
  d.ShowModal(win);
  win.Paint(cv, theme);
  folderId := RowIdByName(d, 'images');
  d.Table.Selected := folderId;
  e := Default(TUIEvent); e.Kind := uiKeyDown; e.Key := UIKeyReturn;
  d.Table.OnKeyDown(e);              { table activate -> open the folder }
  Check(d.Model.Path = P('/work/images'), 'activating a folder row enters it');
  win.Free;

  { ---- save mode with an overwrite confirm ---- }
  win := TWindow.Create(theme, 'Host', [wfClose], 480, 320);
  d := TFileDialog.Create(theme, MakeModel, fmSave);
  d.AddFilter('All Files', []);
  d.OnAccept := @OnPick;
  d.Navigate(P('/work'));
  d.ShowModal(win);
  win.Paint(cv, theme);
  d.PathField.SetText('notes.txt');  { an existing file }
  accepted := 0;
  KeyTo(win, UIKeyReturn);           { DoAccept -> overwrite notice }
  Check(win.ModalCount = 2, 'saving over a file raises the overwrite notice');
  Check(accepted = 0, 'the save waits on the confirmation');
  win.Paint(cv, theme);
  KeyTo(win, UIKeyReturn);           { confirm the notice default (OK) }
  Check(accepted = 1, 'confirming the notice completes the save');
  Check(lastPath = P('/work/notes.txt'), 'the save returns the overwritten path');
  Check(win.ModalCount = 0, 'both modals close after the save');
  win.Free;

  { ---- save mode: a file the active filter hides still prompts ---- }
  win := TWindow.Create(theme, 'Host', [wfClose], 480, 320);
  d := TFileDialog.Create(theme, MakeModel, fmSave);
  d.AddFilter('All Files', []);
  d.AddFilter('Text', ['txt']);
  d.OnAccept := @OnPick;
  d.Navigate(P('/work'));
  d.ShowModal(win);
  d.Filter.Selected := 1;            { the Text filter hides photo.png }
  win.Paint(cv, theme);
  Check(RowIdByName(d, 'photo.png') = -1, 'the filter hides the png from the view');
  d.PathField.SetText('photo.png');  { exists on disk, but hidden by the filter }
  accepted := 0;
  KeyTo(win, UIKeyReturn);            { must still raise the overwrite notice }
  Check(win.ModalCount = 2, 'saving over a filter-hidden file still prompts');
  Check(accepted = 0, 'the hidden-file save waits on the confirmation');
  win.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Files';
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
  d: TFileDialog;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Files', 480, 420);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Files', [wfClose, wfZoom], 480, 420);
  TLabel.Create(win.Content, 'Open a file', 16, 16);
  d := TFileDialog.Create(theme, MakeModel, fmOpen);
  d.AddFilter('All Files', []);
  d.AddFilter('Text', ['txt']);
  d.Navigate(P('/work'));
  d.ShowModal(win);
  d.PathField.SetText('notes.txt');

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/filedlg.bmp') then WriteLn('wrote build/filedlg.bmp')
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
  if failures = 0 then WriteLn('all filedlg checks passed')
  else WriteLn(failures, ' filedlg check(s) failed');
  Halt(Ord(failures <> 0));
end.
