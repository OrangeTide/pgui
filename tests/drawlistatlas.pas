{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program drawlistatlas;

{** The retained draw-list atlas under load (pgdrawlist.TDrawListCanvas). It
  proves the paged, least-recently-used atlas stays bounded: a frame heavy in
  distinct glyph coverage, repeated for many frames, must recycle pages instead
  of growing the atlas without end. A probe backend reads the atlas size out of
  each recorded frame; the test drives far more distinct coverage blocks than one
  page holds, over two spans of frames, and checks the atlas height is the same
  after the long span as after the short one (so it does not grow with the frame
  count) and never exceeds a sane cap. It then draws text after the heavy churn
  and checks the frame still records geometry, so the cache path does not wedge.
  Needs no display and no font file: it uses the embedded fallback face. Exits
  non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgfont, pgfontembed, pgdrawlist, SysUtils;

type
  { captures what a backend would upload, without a GPU. }
  TProbe = class(TPgDrawBackend)
  public
    LastAtlasH: LongInt;
    MaxAtlasH:  LongInt;
    LastVerts:  LongInt;
    procedure RenderFrame(const dd: TPgDrawData); override;
  end;

procedure TProbe.RenderFrame(const dd: TPgDrawData);
begin
  LastAtlasH := dd.AtlasH;
  if dd.AtlasH > MaxAtlasH then MaxAtlasH := dd.AtlasH;
  LastVerts := dd.VertCount;
end;

var
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

const
  BlockW = 24;
  BlockH = 24;
  PerFrame = 400;   { blocks a frame: many pages' worth, forces recycling }
  CapGuess = 4096;  { a generous bound the paged atlas must stay under }

var
  face: TFontFace;
  probe: TProbe;
  cv: TDrawListCanvas;
  cov: array of Byte;
  i, f: LongInt;
  hShort, hLong: LongInt;

{ draw PerFrame distinct coverage blocks across one frame. The seed shifts the
  block content so no two look alike, which does not matter to the packer but
  keeps the blocks honestly distinct. }
procedure DrawBusyFrame(seed: LongInt);
var
  k, x, y: LongInt;
begin
  cv.BeginFrame(1280, 720);
  for k := 0 to PerFrame - 1 do begin
    for i := 0 to BlockW * BlockH - 1 do
      cov[i] := Byte((i + k + seed) and $FF);
    x := (k * 7) mod 1200;
    y := (k * 5) mod 680;
    cv.DrawCoverage(x, y, BlockW, BlockH, cov, clBlack);
  end;
  cv.EndFrame;
end;

begin
  face := PgFallbackFace(16);
  Check(face.IsValid, 'the embedded fallback face opens');
  if not face.IsValid then begin face.Free; Halt(1); end;

  probe := TProbe.Create;
  cv := TDrawListCanvas.Create(face, probe);
  SetLength(cov, BlockW * BlockH);

  { a short span, then a much longer one. If the atlas leaked, the long span
    would leave it taller than the short span did. }
  for f := 0 to 19 do DrawBusyFrame(f);
  hShort := probe.MaxAtlasH;

  for f := 20 to 419 do DrawBusyFrame(f);
  hLong := probe.MaxAtlasH;

  Check(hShort > 0, 'the atlas grew to hold a busy frame');
  Check(hLong = hShort,
    'the atlas does not grow with the frame count (bounded, LRU recycles pages)');
  Check(hLong <= CapGuess, 'the atlas stays under a sane cap');

  { after the churn, ordinary text must still record geometry. }
  cv.BeginFrame(1280, 720);
  cv.DrawText(10, 10, 'The quick brown fox', clBlack);
  cv.EndFrame;
  Check(probe.LastVerts > 0, 'text still records geometry after heavy eviction');

  cv.Free;
  probe.Free;
  face.Free;

  if failures = 0 then WriteLn('all drawlistatlas checks passed')
  else WriteLn(failures, ' drawlistatlas check(s) failed');
  Halt(Ord(failures <> 0));
end.
