{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program list;

{** The list. The logic part drives selection with a stub canvas: default
  selection, arrow movement, a click to select, a click on the selected row and
  Return to activate, and that selecting a far row scrolls it into view. The
  --shot part renders a list with a selected row and saves build/list.bmp. Exits
  non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, SysUtils;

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

var
  theme:    TTheme;
  cv:       TStubCanvas;
  lst:      TList;
  failures: LongInt = 0;
  activated: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure OnAct(sender: TWidget); begin Inc(activated); end;

procedure Key(k: LongInt);
var e: TUIEvent;
begin FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := k; lst.OnKeyDown(e); end;

procedure ClickRow(y: LongInt);
var e: TUIEvent;
begin FillChar(e, SizeOf(e), 0); e.Kind := uiMouseDown; e.Pos := Pt(10, y); lst.OnMouseDown(e); end;

procedure RunLogic;
var i: LongInt;
begin
  lst := TList.Create(nil, theme);
  lst.OnActivate := @OnAct;
  for i := 1 to 6 do lst.AddItem('Row ' + IntToStr(i));
  lst.Arrange(Rect(0, 0, 120, 80), cv);   { row height 16 }

  Check(lst.Selected = 0, 'first row selected by default');
  Key(UIKeyArrowDown);
  Check(lst.Selected = 1, 'Down moves the selection');
  Key(UIKeyArrowUp);
  Check(lst.Selected = 0, 'Up moves it back');

  ClickRow(2 + 2 * 16 + 4);                { row 2 }
  Check(lst.Selected = 2, 'a click selects the row');
  activated := 0;
  ClickRow(2 + 2 * 16 + 4);                { click the selected row }
  Check(activated = 1, 'a click on the selected row activates it');
  Key(UIKeyReturn);
  Check(activated = 2, 'Return activates the selection');
  lst.Free;

  { scrolling to a far selection }
  lst := TList.Create(nil, theme);
  for i := 1 to 30 do lst.AddItem('Item ' + IntToStr(i));
  lst.Arrange(Rect(0, 0, 120, 80), cv);
  lst.SetSelected(29);
  lst.Arrange(Rect(0, 0, 120, 80), cv);
  Check(lst.ScrollY > 0, 'selecting a far row scrolls it into view');
  lst.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;
  win:  TWindow;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI List';
  MakeChrome.Flags := [wfClose, wfZoom, wfGrow, wfDrag]; MakeChrome.Active := True;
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
  l: TList;
  cvh: TCanvas;
  i: LongInt;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI List', 200, 170);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI List', [wfClose, wfZoom, wfGrow, wfDrag], 200, 170);
  l := TList.Create(win.Content, theme);
  l.AlignFill := True;
  for i := 1 to 12 do l.AddItem('Document ' + IntToStr(i));
  l.Selected := 2;
  win.Focus := l;

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/list.bmp') then WriteLn('wrote build/list.bmp')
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
  if failures = 0 then WriteLn('all list checks passed')
  else WriteLn(failures, ' list check(s) failed');
  Halt(Ord(failures <> 0));
end.
