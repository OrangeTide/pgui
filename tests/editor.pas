{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program editor;

{** The code editor and the syntax highlighter. The logic part checks the editor's
  row API (line count, line text, caret line and column, go-to), that it does not
  wrap a long line, and that the Pascal highlighter returns runs that colour a
  keyword, a string, a comment, and a number, which ApplyStyles loads onto the
  engine. The --shot part renders a highlighted snippet and saves build/editor.bmp.
  Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgtextedit,
  pgsyntax, SysUtils;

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
function  TStubCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * 7; end;
function  TStubCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TStubCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;

const
  Snippet =
    'function Add(a, b: LongInt): LongInt;'#10 +
    'begin'#10 +
    '  { sum the two inputs }'#10 +
    '  Add := a + b + 42;'#10 +
    'end;';

var
  theme:    TTheme;
  cv:       TStubCanvas;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function HasRunColor(const runs: TStyleRunArray; fg: TColor): Boolean;
var i: LongInt;
begin
  HasRunColor := False;
  for i := 0 to High(runs) do
    if runs[i].Style.Fg = fg then exit(True);
end;

{ True if a run of colour fg covers the 0-based byte position pos. }
function ColorCoversPos(const runs: TStyleRunArray; pos: LongInt; fg: TColor): Boolean;
var i: LongInt;
begin
  ColorCoversPos := False;
  for i := 0 to High(runs) do
    if (runs[i].Style.Fg = fg) and (pos >= runs[i].A) and (pos <= runs[i].B) then
      exit(True);
end;

procedure RunLogic;
var
  ed: TEditor;
  syn: TSyntax;
  runs: TStyleRunArray;
  pal: TSyntaxPalette;
  src2: String;
begin
  ed := TEditor.Create(nil, theme);
  ed.SetText(Snippet);
  ed.Arrange(Rect(0, 0, 200, 120), cv);

  { row API }
  Check(ed.LineCount = 5, 'the editor counts the text lines');
  Check(ed.LineText(0) = 'function Add(a, b: LongInt): LongInt;', 'LineText returns a line');
  Check(ed.LineText(1) = 'begin', 'LineText returns the second line');

  { a long line does not wrap in the editor }
  ed.SetText('a very long single line that would wrap in a text area but must not here');
  ed.Arrange(Rect(0, 0, 120, 60), cv);
  Check(ed.VisLineCount = 1, 'the editor does not wrap a long line');

  { go-to and caret position }
  ed.SetText(Snippet);
  ed.GotoLineCol(3, 2);
  Check(ed.CaretLine = 3, 'GotoLineCol sets the caret line');
  Check(ed.CaretCol = 2, 'GotoLineCol sets the caret column');

  { the highlighter colours the token classes }
  syn := PascalSyntax;
  pal := syn.Palette;
  runs := syn.Highlight(Snippet);
  Check(Length(runs) > 0, 'the highlighter returns runs');
  Check(HasRunColor(runs, pal.Keyword), 'a keyword gets the keyword colour');
  Check(HasRunColor(runs, pal.Comment), 'a comment gets the comment colour');
  Check(HasRunColor(runs, pal.Number), 'a number gets the number colour');

  { an unterminated string stops at the line end: a stray quote on one line must
    not colour the next line as a string }
  src2 := 'x := ''oops' + LineEnding + 'plain';
  runs := syn.Highlight(src2);
  Check(not ColorCoversPos(runs, Pos('plain', src2) - 1, pal.Str),
        'an unterminated string does not bleed onto the next line');

  { restore the runs for the snippet the engine check below expects }
  runs := syn.Highlight(Snippet);

  { loading the runs colours the engine text }
  ed.ApplyStyles(runs);
  { 'begin' starts at the line after the first newline; its first byte is a keyword }
  Check(ed.Edit.StyleAt(Pos('begin', Snippet) - 1).Fg = pal.Keyword,
        'ApplyStyles colours a keyword in the engine');

  syn.Free;
  ed.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Editor';
  MakeChrome.Flags := [wfClose, wfZoom, wfGrow]; MakeChrome.Active := True;
end;

function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var th: TTheme; wc: TWindowChrome;
begin
  ChromeHit := phNormal; th := TTheme(user);
  wc := MakeChrome(w, h);
  if y < th.TitleBarHeight then begin
    if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then ChromeHit := phNormal
    else ChromeHit := phDrag;
  end;
end;

procedure RunShot;
var
  id: TPgWindowId;
  win: TWindow;
  ed: TEditor;
  syn: TSyntax;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Editor', 340, 140);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Editor', [wfClose, wfZoom, wfGrow], 340, 140);
  ed := TEditor.Create(win.Content, theme);
  ed.AlignFill := True;
  ed.SetText(Snippet);
  syn := PascalSyntax;
  ed.ApplyStyles(syn.Highlight(Snippet));

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/editor.bmp') then WriteLn('wrote build/editor.bmp')
  else WriteLn('screenshot failed');
  syn.Free;
  win.Free; host.Free;
end;

var
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  theme := TSystem7Theme.Create;
  cv := TStubCanvas.Create;
  RunLogic;
  cv.Free;
  if shot then RunShot;
  theme.Free;
  if failures = 0 then WriteLn('all editor checks passed')
  else WriteLn(failures, ' editor check(s) failed');
  Halt(Ord(failures <> 0));
end.
