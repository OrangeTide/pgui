{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program fillpoly;

{** The canvas polygon fill (pgcanvas.FillPoly), the vector-icon drawing
  primitive. A recording stub canvas captures the HLine spans the default
  scanline fill emits, so the checks are pure geometry with no display: a square
  fills every row edge to edge, and a right triangle narrows one pixel per row.
  Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, SysUtils;

type
  TSpan = record x1, x2, y: LongInt; end;

  { a canvas that records HLine spans and no-ops the rest }
  TRecCanvas = class(TCanvas)
  protected
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    spans: array of TSpan;
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
    procedure Reset;
    function SpanOf(y: LongInt; out s: TSpan): Boolean;
  end;

procedure TRecCanvas.DoApplyClip(const r: TRect); begin end;
procedure TRecCanvas.DoDisableClip; begin end;
procedure TRecCanvas.FillRect(const r: TRect; c: TColor); begin end;
procedure TRecCanvas.FrameRect(const r: TRect; c: TColor); begin end;
procedure TRecCanvas.VLine(x, y1, y2: LongInt; c: TColor); begin end;
procedure TRecCanvas.DrawText(x, y: LongInt; const s: String; c: TColor); begin end;
function  TRecCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * 7; end;
function  TRecCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TRecCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;

procedure TRecCanvas.HLine(x1, x2, y: LongInt; c: TColor);
begin
  SetLength(spans, Length(spans) + 1);
  spans[High(spans)].x1 := x1;
  spans[High(spans)].x2 := x2;
  spans[High(spans)].y := y;
end;

procedure TRecCanvas.Reset;
begin
  SetLength(spans, 0);
end;

function TRecCanvas.SpanOf(y: LongInt; out s: TSpan): Boolean;
var i: LongInt;
begin
  for i := 0 to High(spans) do
    if spans[i].y = y then begin s := spans[i]; exit(True); end;
  SpanOf := False;
end;

var
  cv: TRecCanvas;
  failures: LongInt = 0;
  s: TSpan;
  y: LongInt;
  ok: Boolean;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

begin
  cv := TRecCanvas.Create;

  { a 10x10 square fills rows 0..9, each span x 0..9 (right/bottom exclusive) }
  cv.Reset;
  cv.FillPoly([Pt(0, 0), Pt(10, 0), Pt(10, 10), Pt(0, 10)], clBlack);
  Check(Length(cv.spans) = 10, 'the square fills ten rows');
  ok := True;
  for y := 0 to 9 do
    if not cv.SpanOf(y, s) or (s.x1 <> 0) or (s.x2 <> 9) then ok := False;
  Check(ok, 'every square row spans x 0..9');

  { a degenerate polygon (< 3 points) draws nothing }
  cv.Reset;
  cv.FillPoly([Pt(0, 0), Pt(10, 0)], clBlack);
  Check(Length(cv.spans) = 0, 'a two-point polygon fills nothing');

  { a right triangle (0,0)-(10,0)-(0,10): row y spans x 0..(9-y) }
  cv.Reset;
  cv.FillPoly([Pt(0, 0), Pt(10, 0), Pt(0, 10)], clBlack);
  Check(cv.SpanOf(0, s) and (s.x1 = 0) and (s.x2 = 9), 'the triangle top row is widest');
  Check(cv.SpanOf(5, s) and (s.x1 = 0) and (s.x2 = 4), 'the triangle narrows halfway');
  Check(cv.SpanOf(9, s) and (s.x1 = 0) and (s.x2 = 0), 'the triangle tip is one pixel');

  cv.Free;

  if failures = 0 then WriteLn('all fillpoly checks passed')
  else WriteLn(failures, ' fillpoly check(s) failed');
  Halt(Ord(failures <> 0));
end.
