{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program finder;

{** The Finder window composite, driven through a synthetic filesystem. The logic
  part checks that the grid loads the model's entries, that opening a folder tile
  enters it, that a places click navigates, and that Up returns to the parent. The
  --shot part renders a folder window with a places sidebar and an icon grid and
  saves build/finder.bmp. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgfs, pgicons,
  pgfinder, SysUtils;

type
  TDirRec = record
    Path:    String;
    Entries: TFsEntryArray;
  end;

  TStubProvider = class(TFsProvider)
  private
    FDirs: array of TDirRec;
    function Find(const path: String): LongInt;
  public
    procedure AddDir(const path: String);
    procedure AddEntry(const path, name: String; kind: TFsKind; size: Int64);
    function ReadDir(const path: String): TFsEntryArray; override;
    function MakeDir(const path: String): Boolean; override;
    function DirExists(const path: String): Boolean; override;
  end;

function TStubProvider.Find(const path: String): LongInt;
var i: LongInt;
begin
  Find := -1;
  for i := 0 to High(FDirs) do if FDirs[i].Path = path then exit(i);
end;

procedure TStubProvider.AddDir(const path: String);
begin
  if Find(path) >= 0 then exit;
  SetLength(FDirs, Length(FDirs) + 1);
  FDirs[High(FDirs)].Path := path;
end;

procedure TStubProvider.AddEntry(const path, name: String; kind: TFsKind; size: Int64);
var d, n: LongInt;
begin
  AddDir(path);
  d := Find(path);
  n := Length(FDirs[d].Entries);
  SetLength(FDirs[d].Entries, n + 1);
  FDirs[d].Entries[n].Name := name;
  FDirs[d].Entries[n].Kind := kind;
  FDirs[d].Entries[n].Size := size;
  FDirs[d].Entries[n].Hidden := False;
end;

function TStubProvider.ReadDir(const path: String): TFsEntryArray;
var d: LongInt;
begin
  ReadDir := nil;
  d := Find(path);
  if d >= 0 then ReadDir := Copy(FDirs[d].Entries, 0, Length(FDirs[d].Entries));
end;

function TStubProvider.MakeDir(const path: String): Boolean;
begin MakeDir := False; end;

function TStubProvider.DirExists(const path: String): Boolean;
begin DirExists := Find(path) >= 0; end;

{ map a '/'-form literal to the native separator, so the synthetic paths match
  the separator the Finder joins with on Windows as well as Unix. }
function P(const s: String): String;
var
  i: LongInt;
begin
  P := s;
  for i := 1 to Length(P) do
    if P[i] = '/' then P[i] := PathDelim;
end;

procedure Populate(stub: TStubProvider);
begin
  stub.AddDir(P('/home'));
  stub.AddEntry(P('/home'), 'docs',    fkFolder, 0);
  stub.AddEntry(P('/home'), 'photos',  fkFolder, 0);
  stub.AddEntry(P('/home'), 'read.me', fkFile,   400);
  stub.AddEntry(P('/home'), 'todo.txt',fkFile,   120);
  stub.AddEntry(P('/home'), 'run.sh',  fkFile,   64);
  stub.AddDir(P('/home/docs'));
  stub.AddEntry(P('/home/docs'), 'letter.txt', fkFile, 900);
  stub.AddEntry(P('/home/docs'), 'budget.csv', fkFile, 2048);
end;

var
  theme:    TTheme;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

function MakeModel: TFsModel;
var
  stub: TStubProvider;
  m: TFsModel;
begin
  stub := TStubProvider.Create;
  Populate(stub);
  m := TFsModel.Create(stub);
  m.AddPlace('Home', P('/home'));
  m.AddPlace('Documents', P('/home/docs'));
  MakeModel := m;
end;

{ ---- logic (stub canvas) ---- }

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

procedure RunLogic;
var
  cv: TStubCanvas;
  win: TWindow;
  f: TFinderWindow;
  e: TUIEvent;
begin
  cv := TStubCanvas.Create;
  win := TWindow.Create(theme, 'Finder', [wfClose], 420, 260);
  f := TFinderWindow.Create(win.Content, theme, MakeModel);
  f.AlignFill := True;

  Check(f.Navigate(P('/home')), 'the finder enters a directory');
  win.Paint(cv, theme);
  Check(f.View.Count = 5, 'the grid shows the directory entries');
  Check(f.Model.Entry(0).Kind = fkFolder, 'folders sort to the front of the model');

  { open the first folder tile: select it and press Return }
  f.View.SelectIndex(0);
  FillChar(e, SizeOf(e), 0); e.Kind := uiKeyDown; e.Key := UIKeyReturn;
  f.View.OnKeyDown(e);
  Check(f.Model.Path = P('/home/docs'), 'opening a folder tile enters it');
  Check(f.View.Count = 2, 'the grid reloads with the subdirectory');

  { click the Home place to go back }
  f.Places.Selected := 0;   { Home; fires OnSelect -> navigate }
  Check(f.Model.Path = P('/home'), 'clicking a place navigates there');

  { go into docs again, then Up }
  f.Navigate(P('/home/docs'));
  Check(f.UpDir, 'Up returns to the parent');
  Check(f.Model.Path = P('/home'), 'Up lands on the parent directory');

  win.Free;   { frees the finder tree and the model's window parent }
  cv.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'Macintosh HD';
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
  f: TFinderWindow;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('Macintosh HD', 420, 260);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'Macintosh HD', [wfClose, wfZoom, wfGrow], 420, 260);
  f := TFinderWindow.Create(win.Content, theme, MakeModel);
  f.AlignFill := True;
  f.Navigate(P('/home'));
  f.View.SelectIndex(2);

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/finder.bmp') then WriteLn('wrote build/finder.bmp')
  else WriteLn('screenshot failed');
  win.Free; host.Free;
end;

var
  shot: Boolean;
begin
  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');
  theme := TSystem7Theme.Create;
  RunLogic;
  if shot then RunShot;
  theme.Free;
  if failures = 0 then WriteLn('all finder checks passed')
  else WriteLn(failures, ' finder check(s) failed');
  Halt(Ord(failures <> 0));
end.
