{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program textarea;

{** The text area. The logic part drives wrapping and navigation with a stub
  canvas: soft word wrap to a width, hard newlines as separate lines, typing a
  newline, and Up and Down moving by visual line. The --shot part renders a
  focused area with wrapped text and saves build/textarea.bmp. Exits non-zero on
  a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgtextedit, pgui, SysUtils;

type
  { a fixed-metric canvas: every glyph is 7 wide, the line 12 tall }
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

var
  theme:    TTheme;
  cv:       TStubCanvas;
  area:     TTextArea;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure SendKey(k: LongInt; shift: Boolean);
var e: TUIEvent;
begin
  FillChar(e, SizeOf(e), 0);
  e.Kind := uiKeyDown; e.Key := k; e.Shift := shift;
  area.OnKeyDown(e);
end;

procedure SendText(const s: String);
var e: TUIEvent;
begin
  FillChar(e, SizeOf(e), 0);
  e.Kind := uiTextInput; e.Text := s;
  area.OnTextInput(e);
end;

procedure Settle;
begin
  area.Arrange(Rect(0, 0, 100, 80), cv);   { wrap width = 100 - gutter - pad }
end;

function Concat(a: TTextArea): String;
var i: LongInt;
begin
  Concat := '';
  for i := 0 to a.VisLineCount - 1 do Concat := Concat + a.VisLineText(i);
end;

procedure RunLogic;
begin
  area := TTextArea.Create(nil, theme);

  { soft word wrap }
  area.SetText('one two three four five');
  Settle;
  Check(area.VisLineCount >= 2, 'long text wraps onto several visual lines');
  Check(Concat(area) = 'one two three four five', 'wrap keeps every character');

  { hard newlines }
  area.SetText('a' + #10 + 'b' + #10 + 'c');
  Settle;
  Check(area.VisLineCount = 3, 'each hard line is its own visual line');
  Check((area.VisLineText(0) = 'a') and (area.VisLineText(1) = 'b') and
        (area.VisLineText(2) = 'c'), 'hard lines split on the newline');

  { empty }
  area.SetText('');
  Settle;
  Check((area.VisLineCount = 1) and (area.VisLineText(0) = ''), 'empty text is one empty line');

  { typing a newline }
  area.SetText('');
  Settle;
  SendText('ab');
  SendKey(UIKeyReturn, False);
  SendText('cd');
  Settle;
  Check(area.Text = 'ab' + #10 + 'cd', 'Return inserts a newline');
  Check(area.VisLineCount = 2, 'the newline makes a second line');

  { vertical movement }
  area.SetText('abc' + #10 + 'xyz');
  Settle;
  SendKey(UIKeyHome, False);
  Check(area.Edit.Caret = 4, 'Home reaches the start of the second line');
  SendKey(UIKeyArrowUp, False);
  Check(area.Edit.Caret = 0, 'Up moves to the line above at the same column');
  SendKey(UIKeyArrowDown, False);
  Check(area.Edit.Caret = 4, 'Down moves back to the line below');

  area.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;
  win:  TWindow;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h;
  MakeChrome.Title := 'PGUI Area'; MakeChrome.Flags := [wfClose, wfZoom, wfGrow, wfDrag]; MakeChrome.Active := True;
end;

function ChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var th: TTheme; wc: TWindowChrome; m: LongInt;
begin
  ChromeHit := phNormal; th := TTheme(user); m := th.ResizeMargin;
  if (x < m) and (y < m) then ChromeHit := phResizeTL
  else if (x >= w - m) and (y < m) then ChromeHit := phResizeTR
  else if (x < m) and (y >= h - m) then ChromeHit := phResizeBL
  else if (x >= w - m) and (y >= h - m) then ChromeHit := phResizeBR
  else if y < m then ChromeHit := phResizeT
  else if y >= h - m then ChromeHit := phResizeB
  else if x < m then ChromeHit := phResizeL
  else if x >= w - m then ChromeHit := phResizeR
  else begin
    wc := MakeChrome(w, h);
    if y < th.TitleBarHeight then begin
      if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then ChromeHit := phNormal
      else ChromeHit := phDrag;
    end;
  end;
end;

procedure RunShot;
var
  id: TPgWindowId;
  a: TTextArea;
  cvh: TCanvas;
  st: TRichStyle;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Area', 260, 170);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Area', [wfClose, wfZoom, wfGrow, wfDrag], 260, 170);
  a := TTextArea.Create(win.Content, theme);
  a.AlignFill := True;
  a.SetText('The quick brown fox jumps over the lazy dog, and then types a ' +
            'second line.' + #10 + 'A short line.' + #10 + 'And more wrapping text to fill it out.');
  st := DefaultRichStyle; st.Bold := True;
  a.Edit.AddStyle(0, 9, st);             { "The quick" in bold }
  st := DefaultRichStyle; st.Underline := True;
  a.Edit.AddStyle(10, 15, st);           { "brown" underlined }
  a.Edit.MoveEnd(False);
  win.Focus := a;

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/textarea.bmp') then WriteLn('wrote build/textarea.bmp')
  else WriteLn('screenshot failed');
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
  if failures = 0 then WriteLn('all textarea checks passed')
  else WriteLn(failures, ' textarea check(s) failed');
  Halt(Ord(failures <> 0));
end.
