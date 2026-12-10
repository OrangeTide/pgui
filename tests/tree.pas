{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program tree;

{** The tree outline. The logic part drives a tree with a stub canvas: nodes load
  collapsed, expanding a node reveals its children, the arrow keys expand, collapse
  and step in and out, a twisty click toggles a node, and the selection follows its
  node across a collapse. The --shot part renders an expanded tree with a selected
  row and saves build/tree.bmp. Exits non-zero on a failure. }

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
  t: TTree;
  src, tests, readme, first: TTreeNode;
  e: TUIEvent;
begin
  t := TTree.Create(nil, theme);
  src := t.Root.AddChild('src');
  src.AddChild('pgui.pas');
  src.AddChild('pgtheme.pas');
  tests := t.Root.AddChild('tests');
  tests.AddChild('tree.pas');
  readme := t.Root.AddChild('README.md');
  t.Refresh;

  t.Arrange(Rect(0, 0, 220, 150), cv);
  Check(t.VisibleCount = 3, 'a fresh tree shows only the top level');
  Check(t.Selected = src, 'the first node is selected by default');

  { expand src through the Right key: its two children appear }
  t.SelectNode(src);
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyArrowRight;
  t.OnKeyDown(e);
  t.Arrange(Rect(0, 0, 220, 150), cv);
  Check(t.VisibleCount = 5, 'Right expands a node and reveals its children');
  Check(t.Selected = src, 'expanding keeps the selection on the node');

  { Right again steps into the first child }
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyArrowRight;
  t.OnKeyDown(e);
  first := t.Root.Child(0).Child(0);
  Check(t.Selected = first, 'Right on an expanded node steps into the first child');

  { Left on a leaf steps out to the parent }
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyArrowLeft;
  t.OnKeyDown(e);
  Check(t.Selected = src, 'Left on a leaf steps out to the parent');

  { Left on the expanded parent collapses it }
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyArrowLeft;
  t.OnKeyDown(e);
  t.Arrange(Rect(0, 0, 220, 150), cv);
  Check(t.VisibleCount = 3, 'Left on an expanded node collapses it');
  Check(t.Selected = src, 'the selection survives the collapse');

  { a twisty click toggles the node under the pointer }
  FillChar(e, SizeOf(e), 0); e.Kind := uiMouseDown; e.Pos := Pt(6, 8);
  t.OnMouseDown(e);
  t.Arrange(Rect(0, 0, 220, 150), cv);
  Check(t.VisibleCount = 5, 'a twisty click expands the node');

  t.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Tree';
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
  t: TTree;
  src, assets: TTreeNode;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Tree', 240, 220);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Tree', [wfClose, wfZoom, wfGrow], 240, 220);
  t := TTree.Create(win.Content, theme);
  t.AlignFill := True;
  src := t.Root.AddChild('src');
  src.Expanded := True;
  src.AddChild('pgui.pas');
  src.AddChild('pgtheme.pas');
  src.AddChild('pgcanvas.pas');
  assets := t.Root.AddChild('assets');
  assets.Expanded := True;
  assets.AddChild('fonts');
  t.Root.AddChild('Makefile');
  t.Root.AddChild('README.md');
  t.Refresh;
  t.SelectNode(src.Child(0));

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/tree.bmp') then WriteLn('wrote build/tree.bmp')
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
  if failures = 0 then WriteLn('all tree checks passed')
  else WriteLn(failures, ' tree check(s) failed');
  Halt(Ord(failures <> 0));
end.
