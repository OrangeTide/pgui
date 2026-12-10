{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program iconview;

{** The icon grid. The logic part drives a view with a stub canvas: a click
  selects one tile and clears the rest, a Shift-click adds a tile, a second quick
  click on the same tile opens it, a rubber band selects the tiles it covers, and
  an inline rename replaces a tile's name. The --shot part renders a grid with a
  selection and an open rename editor and saves build/iconview.bmp. Exits non-zero
  on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgicons, pgfs, SysUtils;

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
  activated: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure OnOpen(sender: TWidget); begin Inc(activated); end;

function ClickAt(x, y: LongInt; shift: Boolean): TUIEvent;
begin
  ClickAt := Default(TUIEvent);
  ClickAt.Kind := uiMouseDown;
  ClickAt.Pos := Pt(x, y);
  ClickAt.Shift := shift;
end;

function CountSelected(v: TIconView): LongInt;
var
  i, n: LongInt;
begin
  n := 0;
  for i := 0 to v.Count - 1 do if v.IsSelected(i) then Inc(n);
  CountSelected := n;
end;

procedure TypeStr(v: TIconView; const s: String);
var
  i: LongInt;
  e: TUIEvent;
begin
  for i := 1 to Length(s) do begin
    e := Default(TUIEvent);
    e.Kind := uiTextInput;
    e.Text := s[i];
    v.OnTextInput(e);
  end;
end;

procedure RunLogic;
var
  v: TIconView;
  e: TUIEvent;
  i: LongInt;
begin
  v := TIconView.Create(nil, theme);
  v.OnActivate := @OnOpen;
  for i := 0 to 4 do
    if i = 0 then v.AddItem('Reports', IconFolder, i)
    else v.AddItem('file' + IntToStr(i), IconDocument, i);
  v.Arrange(Rect(0, 0, 400, 180), cv);   { wide: four columns }
  Check(v.Count = 5, 'five items loaded');

  { a click selects one tile and clears the rest }
  e := ClickAt(20, 20, False);           { tile 0 }
  v.OnMouseDown(e);
  Check(v.SelectedIndex = 0, 'a click selects the tile under the pointer');
  Check(CountSelected(v) = 1, 'the click clears any other selection');

  { a Shift-click adds a second tile to the selection }
  e := ClickAt(100, 20, True);           { tile 1 }
  v.OnMouseDown(e);
  Check(CountSelected(v) = 2, 'a Shift-click extends the selection');

  { a second quick click on a tile opens it }
  activated := 0;
  e := ClickAt(20, 20, False); v.OnMouseDown(e);
  e := ClickAt(20, 20, False); v.OnMouseDown(e);
  Check(activated = 1, 'a double click opens the tile');

  { a rubber band over the top row selects the four tiles it covers }
  e := Default(TUIEvent); e.Kind := uiMouseDown; e.Pos := Pt(370, 20);  { empty, past the tiles }
  v.OnMouseDown(e);
  e := Default(TUIEvent); e.Kind := uiMouseMove; e.Pos := Pt(10, 40);
  v.OnMouseMove(e);
  Check(CountSelected(v) = 4, 'a rubber band selects the tiles it covers');
  e := Default(TUIEvent); e.Kind := uiMouseUp; e.Pos := Pt(10, 40);
  v.OnMouseUp(e);

  { inline rename replaces a tile's name }
  v.BeginRename(1);
  Check(v.Renaming, 'BeginRename opens the editor');
  v.Paint(cv, theme);                    { initialize the editor's canvas }
  TypeStr(v, 'Renamed');                 { replaces the selected-all text }
  e := Default(TUIEvent); e.Kind := uiKeyDown; e.Key := UIKeyReturn;
  v.OnKeyDown(e);
  Check(not v.Renaming, 'Return commits the rename');
  Check(v.ItemName(1) = 'Renamed', 'the tile takes the typed name');

  { Escape cancels a rename without changing the name }
  v.BeginRename(2);
  v.Paint(cv, theme);
  TypeStr(v, 'nope');
  e := Default(TUIEvent); e.Kind := uiKeyDown; e.Key := UIKeyEscape;
  v.OnKeyDown(e);
  Check(v.ItemName(2) = 'file2', 'Escape cancels the rename');

  v.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Icon View';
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
  v: TIconView;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Icon View', 340, 210);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Icon View', [wfClose, wfZoom, wfGrow], 340, 210);
  v := TIconView.Create(win.Content, theme);
  v.AlignFill := True;
  v.AddItem('Documents', IconFolder, 0);
  v.AddItem('Projects', IconFolder, 1);
  v.AddItem('report.md', IconDocument, 2);
  v.AddItem('run.sh', IconApp, 3);
  v.AddItem('disk.img', IconDisk, 4);
  v.AddItem('notes.txt', IconDocument, 5);
  v.SelectIndex(2);
  v.BeginRename(4);

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/iconview.bmp') then WriteLn('wrote build/iconview.bmp')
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
  if failures = 0 then WriteLn('all iconview checks passed')
  else WriteLn(failures, ' iconview check(s) failed');
  Halt(Ord(failures <> 0));
end.
