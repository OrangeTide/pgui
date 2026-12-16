{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgimage;

{** Runtime PNG loading into a TImage.

  A sprite theme ships its look as PNG files. This unit decodes one into the
  pgcanvas.TImage the canvas draws, through the pure-Pascal ppng decoder, so a
  program that names this unit can load a theme's PNG folder with no extra
  library and no C toolchain. ppng returns straight-alpha RGBA bytes, which this
  packs into the 0xAARRGGBB words a TImage holds.

  A program that builds its images from raw RGBA buffers instead needs neither
  this unit nor the decoder. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas;

{** Load a PNG file into a new TImage, or nil if the file cannot be read or
  decoded. The caller owns the image and frees it. }
function PgLoadPng(const path: String): TImage;

{** Decode a PNG already in memory (len bytes at buf) into a new TImage, or nil
  on failure. The caller owns the image and frees it. }
function PgLoadPngFromMemory(const buf; len: LongInt): TImage;

{** Read a 9-slice sprite's margins from a kit's nine_slice_margins.json. The
  file lists assets under "nine_slice_assets"; this finds the entry whose "id"
  equals id (such as "windows_panels/panel_stone_ornate") and returns its
  "margins". False if the file cannot be read or the id is not found. }
function PgReadNineMargins(const jsonPath, id: String;
                           out m: TNineMargins): Boolean;

implementation

uses
  SysUtils, Classes, fpjson, jsonparser, ppng;

{ Pack w*h straight-alpha RGBA bytes (R,G,B,A from ppng) into the 0xAARRGGBB
  words a TImage holds. The shifts make the result endian-independent. }
function PackRgba(rgba: PByte; w, h: LongInt): TImage;
var
  img: TImage;
  i, n: LongInt;
begin
  img := TImage.Create(w, h);
  n := w * h;
  for i := 0 to n - 1 do
    img.Pixels[i] := (LongWord(rgba[i * 4 + 3]) shl 24)
                  or (LongWord(rgba[i * 4 + 0]) shl 16)
                  or (LongWord(rgba[i * 4 + 1]) shl 8)
                  or  LongWord(rgba[i * 4 + 2]);
  PackRgba := img;
end;

function PgLoadPngFromMemory(const buf; len: LongInt): TImage;
var
  w, h, ch: LongInt;
  px: PByte;
begin
  PgLoadPngFromMemory := nil;
  if len <= 0 then exit;
  { force four channels: ppng fills alpha with 255 for a PNG that has none }
  px := PpngLoadFromMemory(PByte(@buf), len, w, h, ch, 4);
  if px = nil then exit;
  if (w <= 0) or (h <= 0) then begin
    PpngFree(px);
    exit;
  end;
  PgLoadPngFromMemory := PackRgba(px, w, h);
  PpngFree(px);
end;

function PgLoadPng(const path: String): TImage;
var
  w, h, ch: LongInt;
  px: PByte;
begin
  PgLoadPng := nil;
  if not FileExists(path) then exit;
  px := PpngLoad(path, w, h, ch, 4);
  if px = nil then exit;
  if (w <= 0) or (h <= 0) then begin
    PpngFree(px);
    exit;
  end;
  PgLoadPng := PackRgba(px, w, h);
  PpngFree(px);
end;

function PgReadNineMargins(const jsonPath, id: String;
  out m: TNineMargins): Boolean;
var
  fs: TFileStream;
  text: AnsiString;
  n: LongInt;
  root, assets, entry, mar: TJSONData;
  obj: TJSONObject;
  i: LongInt;
begin
  PgReadNineMargins := False;
  m.L := 0; m.T := 0; m.R := 0; m.B := 0;
  if not FileExists(jsonPath) then exit;
  root := nil;
  fs := nil;
  try
    try
      fs := TFileStream.Create(jsonPath, fmOpenRead or fmShareDenyNone);
      n := fs.Size;
      if n <= 0 then exit;
      SetLength(text, n);
      fs.ReadBuffer(text[1], n);
      root := GetJSON(text);
      if not (root is TJSONObject) then exit;
      assets := TJSONObject(root).Find('nine_slice_assets');
      if not (assets is TJSONObject) then exit;
      { the entries are keyed by png path; match on the "id" field instead, so
        the caller names the logical id and not the file layout }
      obj := TJSONObject(assets);
      for i := 0 to obj.Count - 1 do begin
        entry := obj.Items[i];
        if not (entry is TJSONObject) then continue;
        if TJSONObject(entry).Get('id', '') <> id then continue;
        mar := TJSONObject(entry).Find('margins');
        if not (mar is TJSONObject) then exit;
        m.L := TJSONObject(mar).Get('left', 0);
        m.T := TJSONObject(mar).Get('top', 0);
        m.R := TJSONObject(mar).Get('right', 0);
        m.B := TJSONObject(mar).Get('bottom', 0);
        PgReadNineMargins := True;
        exit;
      end;
    except
      PgReadNineMargins := False;
    end;
  finally
    if root <> nil then root.Free;
    if fs <> nil then fs.Free;
  end;
end;

end.
