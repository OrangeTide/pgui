{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgicons;

{** The desktop icon set: the monochrome glyphs the icon view and the Finder
  window draw, as PGUI two-plane glyphs (see pgtheme.TIconGlyph).

  Each glyph is built from ASCII art, so the shapes are legible in the source: a
  '#' is an ink pixel over the body, a '.' is a body pixel the paper tone fills,
  and a space is transparent. The paper plane fills the body so a selected icon
  inverts cleanly. The glyphs are built once and cached.

  IconForEntry picks a glyph for a filesystem entry, so a view hands it a kind and
  a name and gets the right icon without a case statement of its own. }

{$mode objfpc}{$H+}

interface

uses
  pgtheme, pgfs;

{** build a glyph from ASCII rows; the width is the longest row, short rows are
  padded with transparent pixels. Public so a caller can add its own glyphs. }
function PgBuildGlyph(const rows: array of String): TIconGlyph;

function IconFolder: TIconGlyph;
function IconFolderOpen: TIconGlyph;
function IconDocument: TIconGlyph;
function IconApp: TIconGlyph;
function IconDisk: TIconGlyph;
function IconUp: TIconGlyph;

{** the glyph for a filesystem entry: a folder glyph for a folder, else a document
  glyph (an app glyph for an executable extension). }
function IconForEntry(kind: TFsKind; const name: String): TIconGlyph;

implementation

function PgBuildGlyph(const rows: array of String): TIconGlyph;
var
  g: TIconGlyph;
  r, c, w, bpr, idx: LongInt;
  ch: Char;
begin
  w := 0;
  for r := 0 to High(rows) do
    if Length(rows[r]) > w then w := Length(rows[r]);
  g.W := w;
  g.H := Length(rows);
  bpr := (w + 7) div 8;
  g.RowBytes := bpr;
  SetLength(g.Ink, g.H * bpr);
  SetLength(g.Paper, g.H * bpr);
  if g.H * bpr > 0 then begin
    FillChar(g.Ink[0], Length(g.Ink), 0);
    FillChar(g.Paper[0], Length(g.Paper), 0);
  end;
  for r := 0 to g.H - 1 do
    for c := 0 to w - 1 do begin
      ch := ' ';
      if (c + 1) <= Length(rows[r]) then ch := rows[r][c + 1];
      idx := r * bpr + (c div 8);
      if (ch = '#') or (ch = '.') then
        g.Paper[idx] := g.Paper[idx] or (Byte($80) shr (c mod 8));
      if ch = '#' then
        g.Ink[idx] := g.Ink[idx] or (Byte($80) shr (c mod 8));
    end;
  PgBuildGlyph := g;
end;

var
  gFolder, gFolderOpen, gDocument, gApp, gDisk, gUp: TIconGlyph;
  built: Boolean = False;

procedure BuildAll;
begin
  if built then exit;
  gFolder := PgBuildGlyph([
    ' #####',
    ' #...#########',
    ' #...........#',
    ' #...........#',
    ' #...........#',
    ' #...........#',
    ' #...........#',
    ' #############']);
  gFolderOpen := PgBuildGlyph([
    ' #####',
    ' #...#########',
    ' #...........#',
    ' #..#########..#',
    ' #..#.........#',
    ' #.#.........#',
    ' ##.........#',
    ' ###########']);
  gDocument := PgBuildGlyph([
    '##########',
    '#........##',
    '#........#.#',
    '#........####',
    '#..####..#',
    '#........#',
    '#..####..#',
    '#........#',
    '#..###...#',
    '#........#',
    '##########']);
  gApp := PgBuildGlyph([
    '    #',
    '   ###',
    '  #####',
    ' #######',
    '#########',
    ' #######',
    '  #####',
    '   ###',
    '    #']);
  gDisk := PgBuildGlyph([
    '############',
    '#..........#',
    '#..######..#',
    '#..#....#..#',
    '#..#....#..#',
    '#..######..#',
    '#..........#',
    '############']);
  gUp := PgBuildGlyph([
    '    #',
    '   ###',
    '  #####',
    ' #######',
    '#########',
    '   ###',
    '   ###',
    '   ###']);
  built := True;
end;

function IconFolder: TIconGlyph;     begin BuildAll; IconFolder := gFolder; end;
function IconFolderOpen: TIconGlyph; begin BuildAll; IconFolderOpen := gFolderOpen; end;
function IconDocument: TIconGlyph;   begin BuildAll; IconDocument := gDocument; end;
function IconApp: TIconGlyph;        begin BuildAll; IconApp := gApp; end;
function IconDisk: TIconGlyph;       begin BuildAll; IconDisk := gDisk; end;
function IconUp: TIconGlyph;         begin BuildAll; IconUp := gUp; end;

function IconForEntry(kind: TFsKind; const name: String): TIconGlyph;
var
  ext: String;
begin
  if kind = fkFolder then exit(IconFolder);
  ext := FsExt(name);
  if (ext = 'app') or (ext = 'exe') or (ext = 'sh') then exit(IconApp);
  IconForEntry := IconDocument;
end;

end.
