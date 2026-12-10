{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgfs;

{** The filesystem model: a UI-free view of a directory, for the icon view, the
  Finder window, and the file dialog to share.

  A TFsModel reads one directory through a provider seam, keeps a filtered and
  sorted view of its entries, and navigates. The provider is where the platform
  lives: the default TRealFsProvider walks the disk with SysUtils, and a test
  injects a stub that serves synthetic entries, so the model is testable with no
  disk. The model names no widget, so the three widgets above it build on the same
  view.

  It sorts folders before files, then by a key (name, size, kind, or time), and
  can filter by extension, hide dotfiles, make a folder, and keep a short list of
  recently visited paths and caller-supplied places (bookmarks). }

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

type
  TFsKind = (fkFolder, fkFile);

  {** One directory entry. MTime is an opaque timestamp used only for sorting. }
  TFsEntry = record
    Name:   String;
    Kind:   TFsKind;
    Size:   Int64;
    MTime:  LongInt;
    Hidden: Boolean;
  end;
  TFsEntryArray = array of TFsEntry;

  {** A named shortcut to a path, for a places sidebar. }
  TFsPlace = record
    Name: String;
    Path: String;
  end;
  TFsPlaceArray = array of TFsPlace;

  {** How the view sorts within the folders-first grouping. }
  TFsSortKey = (fsName, fsSize, fsKind, fsMTime);

  {** The platform seam. The model reads a directory and makes a folder only
    through this, so a test replaces it with a synthetic one. }
  TFsProvider = class
  public
    function ReadDir(const path: String): TFsEntryArray; virtual; abstract;
    function MakeDir(const path: String): Boolean; virtual; abstract;
    {** whether a path names a directory, so the model can refuse a bad GoTo. }
    function DirExists(const path: String): Boolean; virtual; abstract;
  end;

  {** The real filesystem, over SysUtils directory walking. }
  TRealFsProvider = class(TFsProvider)
  public
    function ReadDir(const path: String): TFsEntryArray; override;
    function MakeDir(const path: String): Boolean; override;
    function DirExists(const path: String): Boolean; override;
  end;

  {** A directory view: the entries of one path, filtered and sorted. }
  TFsModel = class
  private
    FProvider:  TFsProvider;
    FOwnProv:   Boolean;
    FPath:      String;
    FAll:       TFsEntryArray;    { raw, as the provider returned }
    FView:      TFsEntryArray;    { filtered and sorted }
    FSortKey:   TFsSortKey;
    FSortAsc:   Boolean;
    FShowHidden: Boolean;
    FExts:      array of String;  { allowed extensions, lowercased, no dot }
    FPlaces:    TFsPlaceArray;
    FRecents:   array of String;
    FMaxRecent: LongInt;
    procedure Rebuild;
    function Passes(const e: TFsEntry): Boolean;
  public
    constructor Create(provider: TFsProvider = nil);
    destructor Destroy; override;
    {** read a directory into the view; returns False and keeps the old path when
      the path is not a directory. }
    function GoToPath(const path: String): Boolean;
    {** move to the parent directory. }
    function Up: Boolean;
    {** re-read the current directory. }
    procedure Refresh;
    {** set the sort key and direction, re-sorting the view. }
    procedure SetSort(key: TFsSortKey; asc: Boolean);
    {** restrict files to these extensions (lowercased, no dot); an empty list
      shows every file. Folders always pass. }
    procedure SetFilter(const exts: array of String);
    procedure ClearFilter;
    {** make a folder in the current directory and re-read; returns success. }
    function MakeFolder(const name: String): Boolean;

    {** add a named place (bookmark). }
    procedure AddPlace(const name, path: String);
    {** add the usual places (home and the filesystem root) from the environment,
      so no machine path is baked into the source. }
    procedure AddDefaultPlaces;
    function PlaceCount: LongInt;
    function Place(i: LongInt): TFsPlace;

    function RecentCount: LongInt;
    function Recent(i: LongInt): String;

    function Count: LongInt;
    function Entry(i: LongInt): TFsEntry;

    property Path:       String      read FPath;
    property SortKey:    TFsSortKey  read FSortKey;
    property SortAscending: Boolean  read FSortAsc;
    property ShowHidden: Boolean     read FShowHidden write FShowHidden;
    property MaxRecent:  LongInt     read FMaxRecent write FMaxRecent;
  end;

{** the extension of a name, lowercased and without the dot ('' when none). }
function FsExt(const name: String): String;

implementation

{ ---- helpers ---- }

function FsExt(const name: String): String;
var
  i: LongInt;
begin
  FsExt := '';
  for i := Length(name) downto 1 do begin
    if name[i] = '.' then begin
      { a leading dot is a hidden file, not an extension }
      if i = 1 then exit('');
      FsExt := LowerCase(Copy(name, i + 1, Length(name) - i));
      exit;
    end;
    if name[i] = PathDelim then break;
  end;
end;

{ ---- TRealFsProvider ---- }

function TRealFsProvider.ReadDir(const path: String): TFsEntryArray;
var
  sr: TSearchRec;
  e: TFsEntry;
  base: String;
begin
  ReadDir := nil;
  base := IncludeTrailingPathDelimiter(path);
  if FindFirst(base + '*', faAnyFile, sr) <> 0 then exit;
  repeat
    if (sr.Name = '.') or (sr.Name = '..') then continue;
    e.Name := sr.Name;
    if (sr.Attr and faDirectory) <> 0 then e.Kind := fkFolder
    else e.Kind := fkFile;
    e.Size := sr.Size;
    e.MTime := sr.Time;
    e.Hidden := (Length(sr.Name) > 0) and (sr.Name[1] = '.');
    SetLength(ReadDir, Length(ReadDir) + 1);
    ReadDir[High(ReadDir)] := e;
  until FindNext(sr) <> 0;
  FindClose(sr);
end;

function TRealFsProvider.MakeDir(const path: String): Boolean;
begin
  MakeDir := CreateDir(path);
end;

function TRealFsProvider.DirExists(const path: String): Boolean;
begin
  DirExists := DirectoryExists(path);
end;

{ ---- TFsModel ---- }

constructor TFsModel.Create(provider: TFsProvider);
begin
  inherited Create;
  if provider <> nil then begin
    FProvider := provider;
    FOwnProv := False;
  end else begin
    FProvider := TRealFsProvider.Create;
    FOwnProv := True;
  end;
  FPath := '';
  FSortKey := fsName;
  FSortAsc := True;
  FShowHidden := False;
  FMaxRecent := 10;
end;

destructor TFsModel.Destroy;
begin
  if FOwnProv then FProvider.Free;
  inherited Destroy;
end;

function TFsModel.Passes(const e: TFsEntry): Boolean;
var
  i: LongInt;
  ext: String;
begin
  Passes := False;
  if e.Hidden and (not FShowHidden) then exit;
  if e.Kind = fkFolder then exit(True);
  if Length(FExts) = 0 then exit(True);
  ext := FsExt(e.Name);
  for i := 0 to High(FExts) do
    if ext = FExts[i] then exit(True);
end;

procedure TFsModel.Rebuild;
var
  i, j: LongInt;
  key: TFsEntry;

  function Less(const a, b: TFsEntry): Boolean;
  var
    cmp: LongInt;
  begin
    { folders always sort before files }
    if a.Kind <> b.Kind then begin
      Less := a.Kind = fkFolder;
      exit;
    end;
    cmp := 0;
    case FSortKey of
      fsName: cmp := CompareText(a.Name, b.Name);
      fsSize: if a.Size < b.Size then cmp := -1 else if a.Size > b.Size then cmp := 1;
      fsMTime: if a.MTime < b.MTime then cmp := -1 else if a.MTime > b.MTime then cmp := 1;
      fsKind: cmp := CompareText(FsExt(a.Name), FsExt(b.Name));
    end;
    if cmp = 0 then cmp := CompareText(a.Name, b.Name);
    if FSortAsc then Less := cmp < 0 else Less := cmp > 0;
  end;

begin
  { filter }
  SetLength(FView, 0);
  for i := 0 to High(FAll) do
    if Passes(FAll[i]) then begin
      SetLength(FView, Length(FView) + 1);
      FView[High(FView)] := FAll[i];
    end;
  { stable insertion sort }
  for i := 1 to High(FView) do begin
    key := FView[i];
    j := i - 1;
    while (j >= 0) and Less(key, FView[j]) do begin
      FView[j + 1] := FView[j];
      Dec(j);
    end;
    FView[j + 1] := key;
  end;
end;

function TFsModel.GoToPath(const path: String): Boolean;
begin
  GoToPath := False;
  if not FProvider.DirExists(path) then exit;
  FPath := ExcludeTrailingPathDelimiter(path);
  if FPath = '' then FPath := path;   { keep a bare root like '/' }
  Refresh;                            { reads, sorts, and records the recent }
  GoToPath := True;
end;

procedure TFsModel.Refresh;
var
  i: LongInt;
  found: Boolean;
begin
  FAll := FProvider.ReadDir(FPath);
  Rebuild;
  { move the current path to the front of recents, newest first }
  if FPath = '' then exit;
  { drop any existing occurrence }
  found := False;
  for i := 0 to High(FRecents) do begin
    if FRecents[i] = FPath then found := True;
    if found and (i < High(FRecents)) then FRecents[i] := FRecents[i + 1];
  end;
  if found then SetLength(FRecents, Length(FRecents) - 1);
  { insert at the front }
  SetLength(FRecents, Length(FRecents) + 1);
  for i := High(FRecents) downto 1 do FRecents[i] := FRecents[i - 1];
  FRecents[0] := FPath;
  if Length(FRecents) > FMaxRecent then SetLength(FRecents, FMaxRecent);
end;

function TFsModel.Up: Boolean;
var
  parent: String;
begin
  parent := ExtractFileDir(FPath);
  if (parent = '') or (parent = FPath) then exit(False);
  Up := GoToPath(parent);
end;

procedure TFsModel.SetSort(key: TFsSortKey; asc: Boolean);
begin
  FSortKey := key;
  FSortAsc := asc;
  Rebuild;
end;

procedure TFsModel.SetFilter(const exts: array of String);
var
  i: LongInt;
begin
  SetLength(FExts, Length(exts));
  for i := 0 to High(exts) do FExts[i] := LowerCase(exts[i]);
  Rebuild;
end;

procedure TFsModel.ClearFilter;
begin
  SetLength(FExts, 0);
  Rebuild;
end;

function TFsModel.MakeFolder(const name: String): Boolean;
var
  full: String;
begin
  full := IncludeTrailingPathDelimiter(FPath) + name;
  MakeFolder := FProvider.MakeDir(full);
  if MakeFolder then Refresh;
end;

procedure TFsModel.AddPlace(const name, path: String);
begin
  SetLength(FPlaces, Length(FPlaces) + 1);
  FPlaces[High(FPlaces)].Name := name;
  FPlaces[High(FPlaces)].Path := path;
end;

procedure TFsModel.AddDefaultPlaces;
var
  home: String;
begin
  home := GetEnvironmentVariable('HOME');
  if home <> '' then AddPlace('Home', home);
  AddPlace('Computer', PathDelim);
end;

function TFsModel.PlaceCount: LongInt;
begin
  PlaceCount := Length(FPlaces);
end;

function TFsModel.Place(i: LongInt): TFsPlace;
begin
  Place := FPlaces[i];
end;

function TFsModel.RecentCount: LongInt;
begin
  RecentCount := Length(FRecents);
end;

function TFsModel.Recent(i: LongInt): String;
begin
  Recent := FRecents[i];
end;

function TFsModel.Count: LongInt;
begin
  Count := Length(FView);
end;

function TFsModel.Entry(i: LongInt): TFsEntry;
begin
  Entry := FView[i];
end;

end.
