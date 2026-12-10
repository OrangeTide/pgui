{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program items;

{** The inventory item widgets. The logic part drives a grid: dragging an item from
  one slot to another swaps them and fires OnChange, and a double click activates a
  slot. It drives an action bar: a number key and a click each use the matching
  slot. A single item slot fires OnActivate on a click. The --shot part renders a
  grid and an action bar and saves build/items.bmp. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  sdl3, pgcanvas, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgicons, SysUtils;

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
  failures: LongInt = 0;
  changed, activated, used, slotClicked: LongInt;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure OnGridChange(sender: TWidget); begin Inc(changed); end;
procedure OnGridUse(sender: TWidget); begin Inc(activated); end;
procedure OnBarUse(sender: TWidget); begin Inc(used); end;
procedure OnSlotUse(sender: TWidget); begin Inc(slotClicked); end;

function Down(x, y: LongInt): TUIEvent;
begin Down := Default(TUIEvent); Down.Kind := uiMouseDown; Down.Pos := Pt(x, y); end;
function Move(x, y: LongInt): TUIEvent;
begin Move := Default(TUIEvent); Move.Kind := uiMouseMove; Move.Pos := Pt(x, y); end;
function Up(x, y: LongInt): TUIEvent;
begin Up := Default(TUIEvent); Up.Kind := uiMouseUp; Up.Pos := Pt(x, y); end;

{ slot centres for the 40px slot, 3px pad grid at origin }
function CX(col: LongInt): LongInt; begin CX := 3 + col * 43 + 20; end;
function CY(row: LongInt): LongInt; begin CY := 3 + row * 43 + 20; end;

procedure RunLogic;
var
  grid: TItemGrid;
  bar: TActionBar;
  slot: TItemSlot;
  e: TUIEvent;
begin
  { ---- grid drag and drop ---- }
  grid := TItemGrid.Create(nil, theme, 2, 3);
  grid.OnChange := @OnGridChange;
  grid.OnActivate := @OnGridUse;
  grid.SetItem(0, IconFolder, 'Map', 1, 10);
  grid.SetItem(4, IconDocument, 'Scroll', 3, 20);
  grid.SetBounds(0, 0, 200, 120);
  Check(grid.SlotCount = 6, 'the grid has rows by columns slots');

  changed := 0;
  e := Down(CX(0), CY(0)); grid.OnMouseDown(e);   { pick up slot 0 }
  e := Move(CX(1), CY(1)); grid.OnMouseMove(e);   { drag over slot 4 }
  e := Up(CX(1), CY(1));   grid.OnMouseUp(e);      { drop on slot 4 }
  Check(changed = 1, 'a drop fires OnChange');
  Check(grid.Item(4).Tag = 10, 'the dragged item lands in the target slot');
  Check(grid.Item(0).Tag = 20, 'the target item swaps back to the source slot');

  { double click a filled slot activates it }
  activated := 0;
  e := Down(CX(0), CY(0)); grid.OnMouseDown(e);
  e := Up(CX(0), CY(0));   grid.OnMouseUp(e);
  e := Down(CX(0), CY(0)); grid.OnMouseDown(e);
  Check(activated = 1, 'a double click activates the slot');
  Check(grid.HotSlot = 0, 'HotSlot reports the activated slot');
  grid.Free;

  { ---- action bar hotkeys ---- }
  bar := TActionBar.Create(nil, theme, 4);
  bar.OnUse := @OnBarUse;
  bar.SetSlot(0, IconApp, 'Sword', 1);
  bar.SetSlot(1, IconDisk, 'Shield', 2);
  bar.SetBounds(0, 0, 200, 50);

  used := 0;
  e := Default(TUIEvent); e.Kind := uiKeyDown; e.Key := UIKey1 + 1;  { '2' }
  bar.OnKeyDown(e);
  Check((used = 1) and (bar.LastUsed = 1), 'a number key uses the matching slot');

  e := Down(3 + 20, 3 + 20); bar.OnMouseDown(e);   { click slot 0 }
  Check(bar.LastUsed = 0, 'a click uses the slot under the pointer');
  bar.Free;

  { ---- single item slot ---- }
  slot := TItemSlot.Create(nil, theme);
  slot.OnActivate := @OnSlotUse;
  slot.SetItem(IconDocument, 'Note', 1, 5);
  slot.SetBounds(0, 0, 40, 40);
  slotClicked := 0;
  e := Down(10, 10); slot.OnMouseDown(e);
  Check((slotClicked = 1) and slot.Item.Filled, 'a click activates a filled slot');
  slot.Free;
end;

{ ---- shot ---- }

var
  host: TSdlHost;

function MakeChrome(w, h: LongInt): TWindowChrome;
begin
  MakeChrome.W := w; MakeChrome.H := h; MakeChrome.Title := 'PGUI Items';
  MakeChrome.Flags := [wfClose, wfZoom]; MakeChrome.Active := True;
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
  grid: TItemGrid;
  bar: TActionBar;
  cvh: TCanvas;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin WriteLn('host init failed'); host.Free; Halt(2); end;
  id := host.OpenWindow('PGUI Items', 240, 220);
  if id = 0 then begin WriteLn('open window failed'); host.Free; Halt(2); end;
  host.SetHitTest(id, @ChromeHit, theme);
  win := TWindow.Create(theme, 'PGUI Items', [wfClose, wfZoom], 240, 220);
  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 12; col.Gap := 12; col.Align := baStart;
  grid := TItemGrid.Create(col, theme, 3, 4);
  grid.SetItem(0, IconFolder, 'Maps', 1);
  grid.SetItem(1, IconDocument, 'Notes', 12);
  grid.SetItem(5, IconApp, 'Tool', 1);
  grid.SetItem(6, IconDisk, 'Disk', 4);
  bar := TActionBar.Create(col, theme, 5);
  bar.SetSlot(0, IconApp, 'Use', 1);
  bar.SetSlot(1, IconDisk, 'Save', 2);
  bar.SetSlot(3, IconDocument, 'Doc', 3);

  cvh := host.CanvasOf(id);
  win.Paint(cvh, theme); host.Present(id);
  if host.SaveShot(id, 'build/items.bmp') then WriteLn('wrote build/items.bmp')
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
  if failures = 0 then WriteLn('all items checks passed')
  else WriteLn(failures, ' items check(s) failed');
  Halt(Ord(failures <> 0));
end.
