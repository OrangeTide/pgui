{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program vecicon;

{** The vector icon runtime (pgvec): the C glue binds, the cooked .xvh data reads
  back with the right shape, and the stroke renderer drives the canvas. A counting
  stub canvas records how many fills PgDrawIcon emits, so the checks are headless.
  Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgvec, SysUtils;

type
  TCountCanvas = class(TCanvas)
  protected
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    polys, rects: LongInt;
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
    procedure FillPoly(const pts: array of TPoint; c: TColor); override;
  end;

procedure TCountCanvas.DoApplyClip(const r: TRect); begin end;
procedure TCountCanvas.DoDisableClip; begin end;
procedure TCountCanvas.FillRect(const r: TRect; c: TColor); begin Inc(rects); end;
procedure TCountCanvas.FrameRect(const r: TRect; c: TColor); begin end;
procedure TCountCanvas.HLine(x1, x2, y: LongInt; c: TColor); begin end;
procedure TCountCanvas.VLine(x, y1, y2: LongInt; c: TColor); begin end;
procedure TCountCanvas.DrawText(x, y: LongInt; const s: String; c: TColor); begin end;
function  TCountCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * 7; end;
function  TCountCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TCountCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;
procedure TCountCanvas.FillPoly(const pts: array of TPoint; c: TColor); begin Inc(polys); end;

var
  cv: TCountCanvas;
  failures: LongInt = 0;
  folder, computer, missing: PPgVecIcon;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

begin
  cv := TCountCanvas.Create;

  Check(PgVecCount >= 6, 'the icon table has the cooked icons');

  folder := PgVecFind('folder');
  Check(folder <> nil, 'folder is in the table');
  Check((folder <> nil) and (folder^.VW = 240) and (folder^.VH = 240),
        'the folder viewBox read back (24x24, x10)');
  Check((folder <> nil) and (folder^.NSub = 1),
        'the folder is one closed subpath');
  Check((folder <> nil) and (folder^.Name = 'folder'),
        'the folder name read back');

  computer := PgVecFind('computer');
  Check((computer <> nil) and (computer^.NSub = 3),
        'the computer icon has its three subpaths');

  missing := PgVecFind('no-such-icon');
  Check(missing = nil, 'an unknown name finds no icon');

  { render folder into a 32x32 box: it strokes segments and caps the vertices }
  cv.polys := 0; cv.rects := 0;
  PgDrawIcon(cv, folder, Rect(0, 0, 32, 32), clBlack);
  Check(cv.polys > 0, 'drawing strokes segments through FillPoly');
  Check(cv.rects > 0, 'drawing caps the joints through FillRect');

  { a nil icon draws nothing and does not crash }
  cv.polys := 0; cv.rects := 0;
  PgDrawIcon(cv, nil, Rect(0, 0, 32, 32), clBlack);
  Check((cv.polys = 0) and (cv.rects = 0), 'a nil icon draws nothing');

  cv.Free;

  if failures = 0 then WriteLn('all vecicon checks passed')
  else WriteLn(failures, ' vecicon check(s) failed');
  Halt(Ord(failures <> 0));
end.
