{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program findbar;

{** The find bar bound to an editor. The logic part types a query and checks the
  live search selects the first match, that the match count is right, that Next and
  Previous step through the matches, and that the search ignores case. The --shot
  part renders an editor with a find bar below it and saves build/findbar.bmp.
  Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgtextedit,
  pgsyntax, SysUtils, StrUtils;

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
  Body = 'alpha foo beta'#10 + 'foo gamma'#10 + 'delta FOO end';

var
  theme:    TTheme;
  cv:       TStubCanvas;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function SelStart(ed: TEditor): LongInt;
var a, b: LongInt;
begin
  if ed.Edit.HasSelection then begin ed.Edit.SelectionRange(a, b); SelStart := a; end
  else SelStart := -1;
end;

procedure RunLogic;
var
  ed: TEditor;
  bar: TFindBar;
  first, second, third: LongInt;
begin
  ed := TEditor.Create(nil, theme);
  ed.SetText(Body);
  ed.Arrange(Rect(0, 0, 200, 90), cv);
  bar := TFindBar.Create(nil, theme, ed);

  first  := Pos('foo', Body) - 1;                 { 6 }
  second := PosEx('foo', Body, first + 2) - 1;    { line 2 }
  third  := Pos('FOO', Body) - 1;                 { line 3 }

  ed.GotoLineCol(0, 0);     { search from the top }
  bar.Query.SetText('foo');
  bar.Live;
  Check(bar.MatchCount = 3, 'the bar counts every case-insensitive match');
  Check(SelStart(ed) = first, 'the live search selects the first match');

  bar.FindNext;
  Check(SelStart(ed) = second, 'Next steps to the following match');

  bar.FindNext;
  Check(SelStart(ed) = third, 'Next reaches the third match');

  bar.FindNext;
  Check(SelStart(ed) = first, 'Next wraps to the first match');

  bar.FindPrev;
  Check(SelStart(ed) = third, 'Previous wraps back to the last match');

  { case-insensitive query still finds the lower-case matches }
  bar.Query.SetText('FOO');
  bar.Live;
  Check(bar.MatchCount = 3, 'an upper-case query matches the same spans');

  { a query with no match selects nothing new and reports none }
  bar.Query.SetText('zzz');
  Check(bar.MatchCount = 0, 'a missing query has no matches');

  bar.Free;
  ed.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Find';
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
  col: TBox;
  ed: TEditor;
  bar: TFindBar;
  syn: TSyntax;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Find', 340, 160);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Find', [wfClose, wfZoom, wfGrow], 340, 160);
  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Gap := 4; col.Align := baStretch;
  ed := TEditor.Create(col, theme);
  ed.Grow := 1; ed.AlignFill := True;
  ed.SetText('procedure Draw;'#10'begin'#10'  DrawField(cv, r);'#10'  DrawField(cv, b);'#10'end;');
  syn := PascalSyntax;
  ed.ApplyStyles(syn.Highlight(ed.Text));
  bar := TFindBar.Create(col, theme, ed);
  bar.Query.SetText('DrawField');
  bar.Live;

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/findbar.bmp') then WriteLn('wrote build/findbar.bmp')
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
  if failures = 0 then WriteLn('all findbar checks passed')
  else WriteLn(failures, ' findbar check(s) failed');
  Halt(Ord(failures <> 0));
end.
