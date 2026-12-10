{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgbrowse;

{** The abstract browse model: a navigable collection the Finder renders.

  Browsing a tree of named items, selecting one, and entering a container is not
  specific to files. TBrowseModel is the seam that lets the Finder window drive any
  such collection: a list of contacts, a set of configured profiles, or a game's
  inventory, as well as a directory. An item has a display name, whether it is a
  container to enter or a leaf to open, and an icon glyph. The model navigates by
  entering a container or going up, and offers places (shortcuts).

  TFsBrowser adapts the filesystem model (pgfs.TFsModel) to this seam, so the
  filesystem is one implementation and the Finder is not welded to it. The adapter
  is where the UI coupling lives (the icon glyphs, from pgicons), which keeps pgfs
  free of the theme and the icon set. An application supplies its own TBrowseModel
  for non-file data. }

{$mode objfpc}{$H+}

interface

uses
  pgtheme, pgfs, pgicons;

type
  {** A navigable collection of named items. The Finder reads a model through this
    interface alone, so the same widget drives files or any application data.
    Indices are into the current container's items, valid until a navigation. }
  TBrowseModel = class
  public
    {** the number of items in the current container. }
    function Count: LongInt; virtual; abstract;
    {** the display name of item i. }
    function ItemName(i: LongInt): String; virtual; abstract;
    {** whether item i is a container to enter (True) or a leaf to open (False). }
    function ItemIsContainer(i: LongInt): Boolean; virtual; abstract;
    {** the icon glyph for item i. }
    function ItemIcon(i: LongInt): TIconGlyph; virtual; abstract;
    {** enter container item i. Returns True when it navigated into the item, and
      False when the item is a leaf, so the caller opens it instead. }
    function EnterItem(i: LongInt): Boolean; virtual; abstract;
    {** go up to the parent container; False at the top. }
    function Up: Boolean; virtual; abstract;
    {** a label for the current location, for the path strip. }
    function LocationLabel: String; virtual; abstract;

    {** the places (shortcuts) for the sidebar. }
    function PlaceCount: LongInt; virtual; abstract;
    function PlaceName(i: LongInt): String; virtual; abstract;
    {** navigate to place i; returns success. }
    function GoToPlace(i: LongInt): Boolean; virtual; abstract;
  end;

  {** Adapts the filesystem model to the browse seam. It borrows a TFsModel (or
    owns it when told to) and supplies the file icons from pgicons, so the Finder
    drives the filesystem through the same interface as any other data. }
  TFsBrowser = class(TBrowseModel)
  private
    FFs:    TFsModel;
    FOwnFs: Boolean;
  public
    constructor Create(fs: TFsModel; ownFs: Boolean = False);
    destructor Destroy; override;
    {** the wrapped filesystem model, for the file-specific operations (sort,
      filter, make-folder, go-to-path) the generic seam does not carry. }
    property Fs: TFsModel read FFs;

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

implementation

constructor TFsBrowser.Create(fs: TFsModel; ownFs: Boolean);
begin
  inherited Create;
  FFs := fs;
  FOwnFs := ownFs;
end;

destructor TFsBrowser.Destroy;
begin
  if FOwnFs then FFs.Free;
  inherited Destroy;
end;

function TFsBrowser.Count: LongInt;
begin
  Count := FFs.Count;
end;

function TFsBrowser.ItemName(i: LongInt): String;
begin
  ItemName := FFs.Entry(i).Name;
end;

function TFsBrowser.ItemIsContainer(i: LongInt): Boolean;
begin
  ItemIsContainer := FFs.Entry(i).Kind = fkFolder;
end;

function TFsBrowser.ItemIcon(i: LongInt): TIconGlyph;
var
  e: TFsEntry;
begin
  e := FFs.Entry(i);
  ItemIcon := IconForEntry(e.Kind, e.Name);
end;

function TFsBrowser.EnterItem(i: LongInt): Boolean;
var
  e: TFsEntry;
begin
  e := FFs.Entry(i);
  if e.Kind = fkFolder then
    EnterItem := FFs.GoToPath(FFs.ChildPath(e.Name))
  else
    EnterItem := False;   { a file: the caller opens it }
end;

function TFsBrowser.Up: Boolean;
begin
  Up := FFs.Up;
end;

function TFsBrowser.LocationLabel: String;
begin
  LocationLabel := FFs.Path;
end;

function TFsBrowser.PlaceCount: LongInt;
begin
  PlaceCount := FFs.PlaceCount;
end;

function TFsBrowser.PlaceName(i: LongInt): String;
begin
  PlaceName := FFs.Place(i).Name;
end;

function TFsBrowser.GoToPlace(i: LongInt): Boolean;
begin
  GoToPlace := FFs.GoToPath(FFs.Place(i).Path);
end;

end.
