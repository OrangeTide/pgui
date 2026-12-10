{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program split;

{** The split pane. The logic part drives the sash with a stub canvas: the ratio
  sizes the first pane, a drag moves it, and the minimum size clamps it. The
  --shot part renders a left/right split and saves build/split.bmp. Exits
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
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure RunLogic;
var
  sp: TSplit;
  e: TUIEvent;
begin
  sp := TSplit.Create(nil, theme, spLeftRight);
  sp.MinSize := 20;
  sp.Arrange(Rect(0, 0, 200, 100), cv);     { avail 194, ratio 500 -> 97 }
  Check(RectW(sp.PaneA.Bounds) = 97, 'even split sizes the first pane to half');

  sp.Ratio := 250;
  sp.Arrange(Rect(0, 0, 200, 100), cv);
  Check(RectW(sp.PaneA.Bounds) = 48, 'the ratio sizes the first pane');

  { drag the sash right }
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseDown; e.Pos := Pt(51, 50);
  sp.OnMouseDown(e);
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseMove; e.Pos := Pt(150, 50);
  sp.OnMouseMove(e);
  sp.Arrange(Rect(0, 0, 200, 100), cv);
  Check(RectW(sp.PaneA.Bounds) = 146, 'a drag moves the sash and resizes the panes');

  { clamp to the minimum }
  sp.Ratio := 0;
  sp.Arrange(Rect(0, 0, 200, 100), cv);
  Check(RectW(sp.PaneA.Bounds) = 20, 'the first pane cannot fall below MinSize');
  sp.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;
  win:  TWindow;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Split';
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
  sp: TSplit;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Split', 260, 150);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Split', [wfClose, wfZoom, wfGrow, wfDrag], 260, 150);
  sp := TSplit.Create(win.Content, theme, spLeftRight);
  sp.AlignFill := True;
  sp.PaneA.Pad := 10; sp.PaneA.Align := baStart;
  TLabel.Create(sp.PaneA, 'Left pane', 0, 0);
  sp.PaneB.Pad := 10; sp.PaneB.Align := baStart;
  TLabel.Create(sp.PaneB, 'Right pane', 0, 0);

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/split.bmp') then WriteLn('wrote build/split.bmp')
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
  if failures = 0 then WriteLn('all split checks passed')
  else WriteLn(failures, ' split check(s) failed');
  Halt(Ord(failures <> 0));
end.
