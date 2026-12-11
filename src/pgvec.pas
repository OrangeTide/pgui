{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgvec;

{** The vector icon set: monochrome stroke icons drawn at any size.

  The cooked .xvh art (see svg2xvh and assets/icons) is compiled into a C table,
  pgvec.o, that this unit binds. An icon is a viewBox, a stroke width, and a list
  of polyline subpaths, all in fixed point (viewBox units times ten). PgDrawIcon
  scales an icon to a target rect and strokes its polylines into a supersampled
  coverage mask: each segment is a quad and each joint a square cap. It box-
  downsamples the mask to 8-bit coverage and blits it through the canvas's
  DrawCoverage, so the icon is anti-aliased on any backend that can blend and
  stays crisp at any size. It is the vector counterpart of pgicons. }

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

type
  TPtD = record X, Y: Double; end;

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
const
  SS = 4;                 { supersample factor }
var
  scale, halfw: Double;
  ox, oy, drawnW, drawnH: LongInt;
  bw, bh, hw, hh: LongInt;
  mask, cov: array of Byte;

  { an icon point (units x10) in mask subpixels, origin at r's top-left }
  function HPt(idx: LongInt): TPtD;
  begin
    HPt.X := (ox - r.Left + icon^.Pts^[idx * 2]     / 10.0 * scale) * SS;
    HPt.Y := (oy - r.Top  + icon^.Pts^[idx * 2 + 1] / 10.0 * scale) * SS;
  end;

  { fill a convex polygon into the subpixel mask (even-odd, pixel-center rule) }
  procedure MaskPoly(const q: array of TPtD);
  var
    ymin, ymax, yy, i, j, nc, kk, xi, x0, x1, np: LongInt;
    xr: array[0..7] of Double;
    t, yc, tmp: Double;
  begin
    np := Length(q);
    if np < 3 then exit;
    ymin := hh; ymax := -1;
    for i := 0 to np - 1 do begin
      if Floor(q[i].Y) < ymin then ymin := Floor(q[i].Y);
      if Ceil(q[i].Y)  > ymax then ymax := Ceil(q[i].Y);
    end;
    if ymin < 0 then ymin := 0;
    if ymax > hh - 1 then ymax := hh - 1;
    for yy := ymin to ymax do begin
      yc := yy + 0.5;
      nc := 0;
      for i := 0 to np - 1 do begin
        j := (i + 1) mod np;
        if (((q[i].Y <= yc) and (q[j].Y > yc)) or
            ((q[j].Y <= yc) and (q[i].Y > yc))) and (nc <= High(xr)) then begin
          t := (yc - q[i].Y) / (q[j].Y - q[i].Y);
          xr[nc] := q[i].X + t * (q[j].X - q[i].X);
          Inc(nc);
        end;
      end;
      for i := 0 to nc - 2 do
        for j := 0 to nc - 2 - i do
          if xr[j] > xr[j + 1] then begin
            tmp := xr[j]; xr[j] := xr[j + 1]; xr[j + 1] := tmp;
          end;
      kk := 0;
      while kk + 1 < nc do begin
        x0 := Ceil(xr[kk] - 0.5);
        x1 := Ceil(xr[kk + 1] - 0.5) - 1;
        if x0 < 0 then x0 := 0;
        if x1 > hw - 1 then x1 := hw - 1;
        for xi := x0 to x1 do mask[yy * hw + xi] := 1;
        kk := kk + 2;
      end;
    end;
  end;

  procedure AAStroke(const a, b: TPtD);
  var
    dx, dy, len, nx, ny, hwH: Double;
    q: array[0..3] of TPtD;
  begin
    hwH := halfw * SS;
    dx := b.X - a.X; dy := b.Y - a.Y;
    len := Sqrt(dx * dx + dy * dy);
    if len > 0.0001 then begin
      nx := -dy / len * hwH; ny := dx / len * hwH;
      q[0].X := a.X + nx; q[0].Y := a.Y + ny;
      q[1].X := b.X + nx; q[1].Y := b.Y + ny;
      q[2].X := b.X - nx; q[2].Y := b.Y - ny;
      q[3].X := a.X - nx; q[3].Y := a.Y - ny;
      MaskPoly(q);
    end;
  end;

  procedure AADot(const p: TPtD);
  var h: Double; q: array[0..3] of TPtD;
  begin
    h := halfw * SS;
    q[0].X := p.X - h; q[0].Y := p.Y - h;
    q[1].X := p.X + h; q[1].Y := p.Y - h;
    q[2].X := p.X + h; q[2].Y := p.Y + h;
    q[3].X := p.X - h; q[3].Y := p.Y + h;
    MaskPoly(q);
  end;

  procedure RenderAA;
  var tx, ty, sx, sy, acc, ss2, isub, iseg, slo, shi: LongInt;
  begin
    bw := RectW(r); bh := RectH(r);
    if (bw <= 0) or (bh <= 0) then exit;
    hw := bw * SS; hh := bh * SS;
    SetLength(mask, hw * hh);
    if Length(mask) = 0 then exit;
    FillChar(mask[0], Length(mask), 0);
    for isub := 0 to icon^.NSub - 1 do begin
      slo := icon^.Sub^[isub];
      shi := icon^.Sub^[isub + 1] - 1;
      for iseg := slo to shi - 1 do begin
        AAStroke(HPt(iseg), HPt(iseg + 1));
        AADot(HPt(iseg));
      end;
      AADot(HPt(shi));
      if (icon^.Closed^[isub] <> 0) and (shi > slo) then
        AAStroke(HPt(shi), HPt(slo));
    end;
    SetLength(cov, bw * bh);
    ss2 := SS * SS;
    for ty := 0 to bh - 1 do
      for tx := 0 to bw - 1 do begin
        acc := 0;
        for sy := 0 to SS - 1 do
          for sx := 0 to SS - 1 do
            if mask[(ty * SS + sy) * hw + (tx * SS + sx)] <> 0 then Inc(acc);
        cov[ty * bw + tx] := (acc * 255) div ss2;
      end;
    cv.DrawCoverage(r.Left, r.Top, bw, bh, cov, color);
  end;

begin
  if (icon = nil) or (icon^.VW <= 0) or (icon^.VH <= 0) then exit;

  { fit the viewBox into r, aspect preserved }
  scale := RectW(r) / (icon^.VW / 10.0);
  if RectH(r) / (icon^.VH / 10.0) < scale then scale := RectH(r) / (icon^.VH / 10.0);
  if scale <= 0 then exit;

  halfw := icon^.SW / 10.0 * scale / 2.0;
  if halfw < 0.5 then halfw := 0.5;

  drawnW := Round(icon^.VW / 10.0 * scale);
  drawnH := Round(icon^.VH / 10.0 * scale);
  ox := r.Left + (RectW(r) - drawnW) div 2;
  oy := r.Top  + (RectH(r) - drawnH) div 2;

  { rasterize the strokes into a supersampled coverage mask, box-downsample it
    to 8-bit coverage, and blit it tinted. The canvas's DrawCoverage anti-aliases
    on any backend that can blend (TFontCanvas); the base falls back to a solid
    threshold fill. }
  RenderAA;
end;

end.
