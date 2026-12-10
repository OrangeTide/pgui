{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program tabs;

{** The tab bar and tab view. The logic part drives tab selection by key and
  click and checks the tab view shows one pane at a time. The --shot part renders
  a tab view with two panes and saves build/tabs.bmp. Exits non-zero on a
  failure. }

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
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure RunLogic;
var
  bar: TTabBar;
  tv: TTabView;
  p0, p1, p2: TBox;
  e: TUIEvent;
  sz: TPoint;
begin
  { tab bar }
  bar := TTabBar.Create(nil, theme, 0, 0);
  bar.AddTab('A'); bar.AddTab('B'); bar.AddTab('C');
  sz := bar.Measure(cv);                { fills the tab geometry }
  Check(bar.Selected = 0, 'first tab active by default');
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyArrowRight;
  bar.OnKeyDown(e);
  Check(bar.Selected = 1, 'Right moves to the next tab');
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseDown; e.Pos := Pt(bar.AbsRect.Left + 2, 2);
  bar.OnMouseDown(e);
  Check(bar.Selected = 0, 'a click on a tab activates it');
  bar.Free;

  { tab view }
  tv := TTabView.Create(nil, theme);
  p0 := tv.AddPane('One');
  p1 := tv.AddPane('Two');
  p2 := tv.AddPane('Three');
  Check(tv.Count = 3, 'the view has three panes');
  Check(p0.Visible and (not p1.Visible) and (not p2.Visible), 'only the first pane shows at the start');
  tv.SetSelected(2);
  Check((not p0.Visible) and (not p1.Visible) and p2.Visible, 'selecting a tab shows only its pane');
  tv.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;
  win:  TWindow;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Tabs';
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
  tv: TTabView;
  pane: TBox;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Tabs', 240, 160);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Tabs', [wfClose, wfZoom, wfGrow, wfDrag], 240, 160);
  tv := TTabView.Create(win.Content, theme);
  tv.AlignFill := True;
  pane := tv.AddPane('General');
  pane.Pad := 12; pane.Gap := 6; pane.Align := baStart;
  TLabel.Create(pane, 'General settings here.', 0, 0);
  TLabel.Create(pane, 'Second line of the pane.', 0, 0);
  pane := tv.AddPane('Advanced');
  pane.Pad := 12;
  TLabel.Create(pane, 'Advanced pane (hidden).', 0, 0);
  tv.Selected := 0;

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/tabs.bmp') then WriteLn('wrote build/tabs.bmp')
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
  if failures = 0 then WriteLn('all tabs checks passed')
  else WriteLn(failures, ' tabs check(s) failed');
  Halt(Ord(failures <> 0));
end.
