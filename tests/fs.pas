{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program fs;

{** The filesystem model, driven through a synthetic provider so it touches no
  disk. It checks the folders-first sort, the sort keys, the extension filter, the
  hidden toggle, make-folder, parent navigation, and the recents list. No display.
  Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgfs;

type
  TDirRec = record
    Path:    String;
    Entries: TFsEntryArray;
  end;

  {** a provider backed by an in-memory set of directories. }
  TStubProvider = class(TFsProvider)
  private
    FDirs: array of TDirRec;
    function Find(const path: String): LongInt;
  public
    procedure AddDir(const path: String);
    procedure AddEntry(const path, name: String; kind: TFsKind;
                       size: Int64; mtime: LongInt);
    function ReadDir(const path: String): TFsEntryArray; override;
    function MakeDir(const path: String): Boolean; override;
    function DirExists(const path: String): Boolean; override;
  end;

function TStubProvider.Find(const path: String): LongInt;
var
  i: LongInt;
begin
  Find := -1;
  for i := 0 to High(FDirs) do
    if FDirs[i].Path = path then exit(i);
end;

procedure TStubProvider.AddDir(const path: String);
begin
  if Find(path) >= 0 then exit;
  SetLength(FDirs, Length(FDirs) + 1);
  FDirs[High(FDirs)].Path := path;
  SetLength(FDirs[High(FDirs)].Entries, 0);
end;

procedure TStubProvider.AddEntry(const path, name: String; kind: TFsKind;
  size: Int64; mtime: LongInt);
var
  d, n: LongInt;
begin
  AddDir(path);
  d := Find(path);
  n := Length(FDirs[d].Entries);
  SetLength(FDirs[d].Entries, n + 1);
  FDirs[d].Entries[n].Name := name;
  FDirs[d].Entries[n].Kind := kind;
  FDirs[d].Entries[n].Size := size;
  FDirs[d].Entries[n].MTime := mtime;
  FDirs[d].Entries[n].Hidden := (Length(name) > 0) and (name[1] = '.');
end;

function TStubProvider.ReadDir(const path: String): TFsEntryArray;
var
  d: LongInt;
begin
  ReadDir := nil;
  d := Find(path);
  if d >= 0 then ReadDir := Copy(FDirs[d].Entries, 0, Length(FDirs[d].Entries));
end;

function TStubProvider.MakeDir(const path: String): Boolean;
var
  parent, name: String;
begin
  parent := ExtractFileDir(path);
  name := ExtractFileName(path);
  if Find(parent) < 0 then exit(False);
  AddEntry(parent, name, fkFolder, 0, 0);
  AddDir(path);
  MakeDir := True;
end;

function TStubProvider.DirExists(const path: String): Boolean;
begin
  DirExists := Find(path) >= 0;
end;

var
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

{$IFDEF WINDOWS}
{ On Windows the computer root is a drives view: the real provider lists the drive
  letters, a child of that view is a drive root like 'C:\', and Up from a drive
  returns to the view. Runs under Wine; compiled out on Unix, where '/' is the
  single root. }
procedure RunWindowsRoots;
var
  rp: TRealFsProvider;
  wm: TFsModel;
  drive: String;
begin
  rp := TRealFsProvider.Create;
  wm := TFsModel.Create(rp);
  Check(wm.GoToPath(FsComputerRoot), 'the computer root opens the drives view');
  Check(wm.AtComputerRoot, 'the drives view reports the computer root');
  Check(wm.Count > 0, 'at least one drive shows in the computer view');
  if wm.Count > 0 then begin
    drive := wm.ChildPath(wm.Entry(0).Name);   { 'C:' becomes 'C:\' }
    Check((Length(drive) = 3) and (drive[2] = ':'), 'a drive child path is a drive root');
    Check(wm.GoToPath(drive), 'entering a drive root works');
    Check(not wm.AtComputerRoot, 'inside a drive is not the computer root');
    Check(wm.Up, 'Up from a drive root returns to the computer view');
    Check(wm.AtComputerRoot, 'Up lands back on the drives view');
  end;
  wm.Free;
  rp.Free;
end;
{$ENDIF}

var
  stub: TStubProvider;
  m: TFsModel;
begin
  stub := TStubProvider.Create;
  stub.AddDir('/root');
  stub.AddEntry('/root', 'zeta',      fkFolder, 0,    10);
  stub.AddEntry('/root', 'alpha',     fkFolder, 0,    20);
  stub.AddEntry('/root', 'big.txt',   fkFile,   5000, 30);
  stub.AddEntry('/root', 'small.txt', fkFile,   100,  40);
  stub.AddEntry('/root', 'notes.md',  fkFile,   800,  50);
  stub.AddEntry('/root', '.hidden',   fkFile,   10,   60);
  stub.AddDir('/root/zeta');
  stub.AddEntry('/root/zeta', 'inner.txt', fkFile, 1, 1);

  m := TFsModel.Create(stub);

  Check(m.GoToPath('/root'), 'GoToPath enters an existing directory');
  Check(not m.GoToPath('/nope'), 'GoToPath refuses a missing directory');

  { folders first, then files, each by name; the dotfile is hidden by default }
  Check(m.Count = 5, 'the hidden dotfile is excluded by default');
  Check(m.Entry(0).Name = 'alpha', 'folders sort first, by name');
  Check(m.Entry(1).Name = 'zeta', 'the second folder follows');
  Check(m.Entry(2).Kind = fkFile, 'files come after the folders');
  Check(m.Entry(2).Name = 'big.txt', 'files sort by name after folders');

  { sort by size descending among files, folders still first }
  m.SetSort(fsSize, False);
  Check(m.Entry(0).Kind = fkFolder, 'a size sort still lists folders first');
  Check(m.Entry(2).Name = 'big.txt', 'the largest file leads a descending size sort');

  { show the hidden file }
  m.ShowHidden := True;
  m.Refresh;
  Check(m.Count = 6, 'the hidden toggle reveals the dotfile');
  m.ShowHidden := False;
  m.Refresh;

  { filter to markdown only: folders plus notes.md }
  m.SetSort(fsName, True);
  m.SetFilter(['md']);
  Check(m.Count = 3, 'the extension filter keeps folders and matching files');
  Check(m.Entry(2).Name = 'notes.md', 'only the markdown file passes the filter');
  m.ClearFilter;
  Check(m.Count = 5, 'clearing the filter restores the files');

  { make a folder and see it appear }
  Check(m.MakeFolder('New Folder'), 'MakeFolder reports success');
  m.SetSort(fsName, True);
  Check(m.Count = 6, 'the new folder is in the view after make');

  { navigate into a subdir and back up }
  Check(m.GoToPath('/root/zeta'), 'enter a subdirectory');
  Check(m.Count = 1, 'the subdirectory lists its one file');
  Check(m.Up, 'Up returns to the parent');
  Check(m.Path = '/root', 'Up lands on the parent path');

  { recents hold the visited paths, newest first }
  Check(m.RecentCount >= 2, 'recents record the visited directories');
  Check(m.Recent(0) = '/root', 'the most recent path is at the front');

{$IFDEF WINDOWS}
  RunWindowsRoots;
{$ENDIF}

  m.Free;
  stub.Free;

  if failures = 0 then WriteLn('all fs checks passed')
  else WriteLn(failures, ' fs check(s) failed');
  Halt(Ord(failures <> 0));
end.
