{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program hscroll;

{** Horizontal scrolling in the code editor. A long single line overflows the
  viewport; the editor reports a content width past the viewport, moving the
  caret to the line end pans the view (ScrollX leaves zero), and a click at the
  left visible edge then lands well into the line rather than on the first
  character, because the click maps through the X offset. All checks run against
  a stub canvas with no display. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pgui, SysUtils;

const
  CharW = 7;   { the stub's fixed glyph width, see TStubCanvas.TextWidth }
  TAPad = 4;   { TextAreaPad, the text inset inside the viewport }

type
  TStubCanvas = class(TCanvas)
  protected
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
  end;

procedure TStubCanvas.DoApplyClip(const r: TRect); begin end;
procedure TStubCanvas.DoDisableClip; begin end;
procedure TStubCanvas.FillRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.FrameRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.HLine(x1, x2, y: LongInt; c: TColor); begin end;
procedure TStubCanvas.VLine(x, y1, y2: LongInt; c: TColor); begin end;
procedure TStubCanvas.DrawText(x, y: LongInt; const s: String; c: TColor); begin end;
function  TStubCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * CharW; end;
function  TStubCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TStubCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;

var
  theme:    TTheme;
  cv:       TStubCanvas;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function KeyEvent(key: LongInt): TUIEvent;
begin
  KeyEvent := Default(TUIEvent);
  KeyEvent.Kind := uiKeyDown;
  KeyEvent.Key := key;
end;

function ClickEvent(x, y: LongInt): TUIEvent;
begin
  ClickEvent := Default(TUIEvent);
  ClickEvent.Kind := uiMouseDown;
  ClickEvent.Pos := Pt(x, y);
  ClickEvent.Button := 1;
end;

procedure RunLogic;
var
  ed:   TEditor;
  e:    TUIEvent;
  line: String;
  scrolled: LongInt;
begin
  ed := TEditor.Create(nil, theme);
  line := StringOfChar('x', 60);   { one long line, no newline }
  ed.SetText(line);
  ed.Arrange(Rect(0, 0, 120, 60), cv);

  { a non-wrapping editor keeps the long line on one row; at 60 glyphs it runs
    well past the 120px viewport, so the horizontal bar has room to pan }
  Check(ed.VisLineCount = 1, 'the long line stays on one row');

  { the view starts unscrolled }
  Check(ed.ScrollX = 0, 'the view starts at the left edge');

  { moving the caret to the line end pans the view right }
  ed.GotoLineCol(0, 0);
  e := KeyEvent(UIKeyEnd);
  ed.OnKeyDown(e);
  Check(ed.CaretCol = 60, 'End reaches the last column');
  Check(ed.ScrollX > 0, 'reaching the line end scrolls the view');
  scrolled := ed.ScrollX;

  { a click at the left visible edge now lands well into the line, not on the
    first character, because the click adds the X offset }
  e := ClickEvent(TAPad, TAPad);
  ed.OnMouseDown(e);
  Check(ed.CaretCol > 30, 'a click past the old left edge maps into the line');
  { the landed column tracks the scroll offset in character widths }
  Check(Abs(ed.CaretCol - (scrolled div CharW)) <= 2,
        'the click column matches the scroll offset');

  ed.Free;
end;

begin
  theme := TSystem7Theme.Create;
  cv := TStubCanvas.Create;
  RunLogic;
  cv.Free;
  theme.Free;
  if failures = 0 then WriteLn('all hscroll checks passed')
  else WriteLn(failures, ' hscroll check(s) failed');
  Halt(Ord(failures <> 0));
end.
