{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgvec;

{** The vector icon set: monochrome stroke icons drawn at any size.

  The cooked .xvh art (see svg2xvh and assets/icons) is compiled into a C table,
  pgvec.o, that this unit binds. An icon is a viewBox, a stroke width, and a list
  of polyline subpaths, all in fixed point (viewBox units times ten). PgDrawIcon
  scales an icon to a target rect and strokes its polylines through the canvas:
  each segment becomes a quad of the scaled stroke width, filled with FillPoly, so
  the icon stays crisp at any size. It is the vector counterpart of pgicons. }

{$mode objfpc}{$H+}

interface

uses
  ctypes, pgcanvas;

type
  TShortArr  = array[0..65535] of cshort;
  PShortArr  = ^TShortArr;
  TUShortArr = array[0..65535] of cushort;
  PUShortArr = ^TUShortArr;
  TUCharArr  = array[0..65535] of cuchar;
  PUCharArr  = ^TUCharArr;

{$PACKRECORDS C}
  {** mirrors the C pgvec_icon struct; the fields are read-only, owned by the C
    table. Coordinates are viewBox units times ten. }
  TPgVecIcon = record
    Name:   PAnsiChar;
    Pts:    PShortArr;     { x,y pairs }
    Sub:    PUShortArr;    { nsub+1 subpath start indices, in points }
    Closed: PUCharArr;     { nsub flags }
    NSub:   cint;
    VW, VH: cshort;
    SW:     cshort;
  end;
  PPgVecIcon = ^TPgVecIcon;
{$PACKRECORDS DEFAULT}

{** the number of built-in vector icons. }
function PgVecCount: LongInt;
{** the i-th icon, or nil out of range. }
function PgVecAt(i: LongInt): PPgVecIcon;
{** the icon with this name, or nil when there is none. }
function PgVecFind(const name: String): PPgVecIcon;

{** draw an icon scaled to fit r (aspect preserved, centered), stroked in color. }
procedure PgDrawIcon(cv: TCanvas; icon: PPgVecIcon; const r: TRect; color: TColor);

implementation

uses
  Math;

{$L pgvec_art.o}

function pgvec_count: cint; cdecl; external;
function pgvec_at(i: cint): PPgVecIcon; cdecl; external;
function pgvec_find(name: PAnsiChar): PPgVecIcon; cdecl; external;

function PgVecCount: LongInt;
begin
  PgVecCount := pgvec_count;
end;

function PgVecAt(i: LongInt): PPgVecIcon;
begin
  PgVecAt := pgvec_at(i);
end;

function PgVecFind(const name: String): PPgVecIcon;
begin
  PgVecFind := pgvec_find(PAnsiChar(name));
end;

{ ---- the stroke renderer ---- }

procedure PgDrawIcon(cv: TCanvas; icon: PPgVecIcon; const r: TRect; color: TColor);
var
  scale, halfw: Double;
  swpx, ox, oy, drawnW, drawnH, s, k, lo, hi: LongInt;

  { map an icon point (units x10) to a pixel point }
  function MapPt(idx: LongInt): TPoint;
  begin
    MapPt := Pt(ox + Round(icon^.Pts^[idx * 2]     / 10.0 * scale),
                oy + Round(icon^.Pts^[idx * 2 + 1] / 10.0 * scale));
  end;

  { a thick segment A->B as a filled quad, with a square cap over each end }
  procedure Stroke(const pa, pb: TPoint);
  var
    dx, dy, len, nx, ny: Double;
    q: array[0..3] of TPoint;
  begin
    dx := pb.X - pa.X;
    dy := pb.Y - pa.Y;
    len := Sqrt(dx * dx + dy * dy);
    if len > 0.0001 then begin
      nx := -dy / len * halfw;
      ny :=  dx / len * halfw;
      q[0] := Pt(Round(pa.X + nx), Round(pa.Y + ny));
      q[1] := Pt(Round(pb.X + nx), Round(pb.Y + ny));
      q[2] := Pt(Round(pb.X - nx), Round(pb.Y - ny));
      q[3] := Pt(Round(pa.X - nx), Round(pa.Y - ny));
      cv.FillPoly(q, color);
    end;
  end;

  { a square cap/join dot centered on a vertex, to close the gaps at the joints }
  procedure Dot(const p: TPoint);
  var h: LongInt;
  begin
    h := swpx div 2;
    cv.FillRect(Rect(p.X - h, p.Y - h, p.X - h + swpx, p.Y - h + swpx), color);
  end;

begin
  if (icon = nil) or (icon^.VW <= 0) or (icon^.VH <= 0) then exit;

  { fit the viewBox into r, aspect preserved }
  scale := RectW(r) / (icon^.VW / 10.0);
  if RectH(r) / (icon^.VH / 10.0) < scale then scale := RectH(r) / (icon^.VH / 10.0);
  if scale <= 0 then exit;

  halfw := icon^.SW / 10.0 * scale / 2.0;
  swpx := Round(icon^.SW / 10.0 * scale);
  if swpx < 1 then swpx := 1;
  if halfw < 0.5 then halfw := 0.5;

  drawnW := Round(icon^.VW / 10.0 * scale);
  drawnH := Round(icon^.VH / 10.0 * scale);
  ox := r.Left + (RectW(r) - drawnW) div 2;
  oy := r.Top  + (RectH(r) - drawnH) div 2;

  for s := 0 to icon^.NSub - 1 do begin
    lo := icon^.Sub^[s];
    hi := icon^.Sub^[s + 1] - 1;      { last point index of this subpath }
    for k := lo to hi - 1 do begin
      Stroke(MapPt(k), MapPt(k + 1));
      Dot(MapPt(k));
    end;
    Dot(MapPt(hi));
    if (icon^.Closed^[s] <> 0) and (hi > lo) then
      Stroke(MapPt(hi), MapPt(lo));   { close the loop }
  end;
end;

end.
