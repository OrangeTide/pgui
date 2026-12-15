{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgmenu;

{** The menu bar: a model and a view.

  TMenuBar holds menus, each menu holds items. The model is plain data, so the
  same bar drives either menu-bar mode. TMenuView lays the bar out, draws it
  through TTheme, hit-tests the pointer, and reports the command an item fires.

  The view draws onto one canvas: the bar strip, and, when a menu is dropped, its
  panel directly below the title. It names only TCanvas and TTheme, so it works
  on any backend and in both modes. The frame mode draws the bar into the window
  below the title bar, so the panel overlays the window's content. The top mode
  draws the bar into PGUI's own top strip, which grows down to hold the dropped
  panel. Neither case is the view's concern: it is handed a bar rect and a
  canvas, and it draws.

  Interaction is press-drag-release or click. A press on a title drops its menu;
  dragging moves the highlight; releasing over an enabled item fires its command
  and closes the menu. A second press on an open title closes it. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme;

const
  {** Reserved command id for a Quit chosen from the macOS system application
    menu, which the Cocoa bridge (pgmenumac) synthesizes. TApp maps it to Quit.
    An application's own menu commands should not use this value. }
  PgMenuQuitCommand = Low(LongInt);

type
  {** One row of a menu. A separator is a non-selectable divider; its caption and
    command are ignored. Command is the id delivered when the item is chosen. }
  TMenuItem = class
  public
    Caption:   String;
    Command:   LongInt;
    Enabled:   Boolean;
    Separator: Boolean;
    constructor Create;
  end;

  {** One menu: a title in the bar and the items it drops. }
  TMenu = class
  private
    FItems: array of TMenuItem;
    function GetItem(i: LongInt): TMenuItem;
    function GetCount: LongInt;
  public
    Title: String;
    destructor Destroy; override;
    function AddItem(const caption: String; command: LongInt;
                     enabled: Boolean = True): TMenuItem;
    function AddSeparator: TMenuItem;
    property Items[i: LongInt]: TMenuItem read GetItem;
    property Count: LongInt read GetCount;
  end;

  {** The whole bar: an ordered list of menus. Owns its menus and their items. }
  TMenuBar = class
  private
    FMenus: array of TMenu;
    function GetMenu(i: LongInt): TMenu;
    function GetCount: LongInt;
  public
    destructor Destroy; override;
    function AddMenu(const title: String): TMenu;
    property Menus[i: LongInt]: TMenu read GetMenu;
    property Count: LongInt read GetCount;
  end;

  {** What a pointer or key call did, so the caller knows whether to redraw or
    act. }
  TMenuAction = (maNone, maRedraw, maCommand);

  {** A key the menu understands, mapped by the caller from a host key code. The
    bar reads only these, so it stays free of any backend's scancodes. }
  TMenuKey = (mkPass, mkLeft, mkRight, mkUp, mkDown, mkEnter, mkEscape);

  {** Lays out, draws, and hit-tests a bar and its dropped menu on one canvas.

    Set the bar rect with SetBounds, then call Draw each frame and feed pointer
    events to MouseDown/MouseMove/MouseUp. A maCommand result means LastCommand
    holds the chosen item's command. IsOpen and PanelHeight let a top-strip host
    size its window to hold the dropped panel. }
  TMenuView = class
  private
    FBar:        TMenuBar;
    FTheme:      TTheme;
    FBounds:     TRect;
    FOpen:       LongInt;       { open menu index, or -1 }
    FHot:        LongInt;       { highlighted item in the open menu, or -1 }
    FLastCmd:    LongInt;
    FTitleRects: array of TRect;
    FPanelW:     array of LongInt;
    FMeasured:   Boolean;
    FKbd:        Boolean;       { keyboard navigation is active }
    FSel:        LongInt;       { keyboard-highlighted title, or -1 }
    procedure DoLayout(cv: TCanvas);
    function HotItemAt(mx, my: LongInt): LongInt;
    function StepEnabled(menu, from, dir: LongInt): LongInt;
  public
    constructor Create(bar: TMenuBar; theme: TTheme);
    { point the view at another bar, or nil, closing any open menu. A top strip
      uses this to follow the active window's menu without rebuilding the view. }
    procedure SetBar(bar: TMenuBar);
    procedure SetBounds(const r: TRect);
    { measure titles and panels against the font; Draw does this itself, but a
      host may force it before the first draw so a hit test has layout. }
    procedure Measure(cv: TCanvas);
    procedure Draw(cv: TCanvas);
    function TitleRect(i: LongInt): TRect;
    function PanelRect(menu: LongInt): TRect;
    function ItemRect(menu, item: LongInt): TRect;
    function PanelHeight(menu: LongInt): LongInt;
    function IsOpen: Boolean;
    function OpenIndex: LongInt;
    procedure CloseMenu;
    function MouseDown(mx, my: LongInt): TMenuAction;
    function MouseMove(mx, my: LongInt): TMenuAction;
    function MouseUp(mx, my: LongInt): TMenuAction;
    { ---- keyboard navigation ----
      Activate focuses the bar on its first title without dropping a menu. While
      active, feed keys to KeyDown: Left/Right move between titles (and switch the
      dropped menu when one is open), Down opens the selected menu or steps down
      its items, Up steps up, Enter fires the highlighted item, Escape closes an
      open menu or, with none open, deactivates. KbdSelected is the highlighted
      title, for a test or a caller that wants it. }
    procedure KbdActivate;
    procedure KbdDeactivate;
    function KbdActive: Boolean;
    function KbdSelected: LongInt;
    function KeyDown(k: TMenuKey): TMenuAction;
    property LastCommand: LongInt read FLastCmd;
    property Bounds: TRect read FBounds;
  end;

implementation

const
  TitlePad    = 10;   { space either side of a title's text }
  PanelTextPad = 14;  { left inset of an item's text, room for a mark }
  PanelRightPad = 20; { right inset past the widest item's text }
  SepHeight   = 7;    { height of a separator row }

{ ---- TMenuItem ---- }

constructor TMenuItem.Create;
begin
  inherited Create;
  Caption := '';
  Command := 0;
  Enabled := True;
  Separator := False;
end;

{ ---- TMenu ---- }

destructor TMenu.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FItems) do
    FItems[i].Free;
  inherited Destroy;
end;

function TMenu.GetItem(i: LongInt): TMenuItem;
begin
  GetItem := FItems[i];
end;

function TMenu.GetCount: LongInt;
begin
  GetCount := Length(FItems);
end;

function TMenu.AddItem(const caption: String; command: LongInt;
  enabled: Boolean): TMenuItem;
var
  it: TMenuItem;
begin
  it := TMenuItem.Create;
  it.Caption := caption;
  it.Command := command;
  it.Enabled := enabled;
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := it;
  AddItem := it;
end;

function TMenu.AddSeparator: TMenuItem;
var
  it: TMenuItem;
begin
  it := TMenuItem.Create;
  it.Separator := True;
  it.Enabled := False;
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := it;
  AddSeparator := it;
end;

{ ---- TMenuBar ---- }

destructor TMenuBar.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FMenus) do
    FMenus[i].Free;
  inherited Destroy;
end;

function TMenuBar.GetMenu(i: LongInt): TMenu;
begin
  GetMenu := FMenus[i];
end;

function TMenuBar.GetCount: LongInt;
begin
  GetCount := Length(FMenus);
end;

function TMenuBar.AddMenu(const title: String): TMenu;
var
  m: TMenu;
begin
  m := TMenu.Create;
  m.Title := title;
  SetLength(FMenus, Length(FMenus) + 1);
  FMenus[High(FMenus)] := m;
  AddMenu := m;
end;

{ ---- TMenuView ---- }

constructor TMenuView.Create(bar: TMenuBar; theme: TTheme);
begin
  inherited Create;
  FBar := bar;
  FTheme := theme;
  FBounds := Rect(0, 0, 0, 0);
  FOpen := -1;
  FHot := -1;
  FLastCmd := 0;
  FMeasured := False;
  FKbd := False;
  FSel := -1;
end;

procedure TMenuView.SetBar(bar: TMenuBar);
begin
  FBar := bar;
  FOpen := -1;
  FHot := -1;
  FMeasured := False;
  FKbd := False;
  FSel := -1;
end;

procedure TMenuView.SetBounds(const r: TRect);
begin
  FBounds := r;
  FMeasured := False;
end;

{ Measure each title's width and each menu's widest item, and place the titles
  across the bar from the left. Text metrics come from the canvas's font. }
procedure TMenuView.DoLayout(cv: TCanvas);
var
  i, j, x, tw, w: LongInt;
  m: TMenu;
begin
  SetLength(FTitleRects, FBar.Count);
  SetLength(FPanelW, FBar.Count);
  x := FBounds.Left + TitlePad;
  for i := 0 to FBar.Count - 1 do begin
    m := FBar.Menus[i];
    tw := cv.TextWidth(m.Title, frLabel) + TitlePad * 2;
    FTitleRects[i] := Rect(x, FBounds.Top, x + tw, FBounds.Bottom);
    x := x + tw;
    { widest item sets the panel width }
    w := 0;
    for j := 0 to m.Count - 1 do
      if not m.Items[j].Separator then begin
        tw := cv.TextWidth(m.Items[j].Caption, frLabel);
        if tw > w then w := tw;
      end;
    FPanelW[i] := w + PanelTextPad + PanelRightPad;
  end;
  FMeasured := True;
end;

procedure TMenuView.Measure(cv: TCanvas);
begin
  DoLayout(cv);
end;

function TMenuView.TitleRect(i: LongInt): TRect;
begin
  if (i >= 0) and (i <= High(FTitleRects)) then
    TitleRect := FTitleRects[i]
  else
    TitleRect := Rect(0, 0, 0, 0);
end;

function TMenuView.PanelHeight(menu: LongInt): LongInt;
var
  j, h: LongInt;
  m: TMenu;
begin
  h := 0;
  if (menu < 0) or (menu >= FBar.Count) then begin
    PanelHeight := 0;
    exit;
  end;
  m := FBar.Menus[menu];
  for j := 0 to m.Count - 1 do
    if m.Items[j].Separator then h := h + SepHeight
    else h := h + FTheme.MenuItemHeight;
  { one pixel each for the top and bottom frame }
  PanelHeight := h + 2;
end;

function TMenuView.PanelRect(menu: LongInt): TRect;
var
  w: LongInt;
begin
  if (menu < 0) or (menu > High(FTitleRects)) then begin
    PanelRect := Rect(0, 0, 0, 0);
    exit;
  end;
  w := FPanelW[menu];
  PanelRect := Rect(FTitleRects[menu].Left, FBounds.Bottom,
                    FTitleRects[menu].Left + w, FBounds.Bottom + PanelHeight(menu));
end;

function TMenuView.ItemRect(menu, item: LongInt): TRect;
var
  pr: TRect;
  j, y: LongInt;
  m: TMenu;
begin
  pr := PanelRect(menu);
  m := FBar.Menus[menu];
  y := pr.Top + 1;   { inside the top frame }
  for j := 0 to item - 1 do
    if m.Items[j].Separator then y := y + SepHeight
    else y := y + FTheme.MenuItemHeight;
  if m.Items[item].Separator then
    ItemRect := Rect(pr.Left + 1, y, pr.Right - 1, y + SepHeight)
  else
    ItemRect := Rect(pr.Left + 1, y, pr.Right - 1, y + FTheme.MenuItemHeight);
end;

procedure TMenuView.Draw(cv: TCanvas);
var
  i, j: LongInt;
  m: TMenu;
  it: TMenuItem;
  r: TRect;
begin
  DoLayout(cv);
  FTheme.DrawMenuBar(cv, FBounds);
  for i := 0 to FBar.Count - 1 do
    { a title shows highlighted when its menu is dropped, or when the keyboard
      has focused it with no menu open yet }
    FTheme.DrawMenuTitle(cv, FTitleRects[i], FBar.Menus[i].Title,
                         (i = FOpen) or (FKbd and (FOpen < 0) and (i = FSel)));

  if FOpen >= 0 then begin
    FTheme.DrawMenuPanel(cv, PanelRect(FOpen));
    m := FBar.Menus[FOpen];
    for j := 0 to m.Count - 1 do begin
      it := m.Items[j];
      r := ItemRect(FOpen, j);
      FTheme.DrawMenuItem(cv, r, it.Caption, it.Enabled, j = FHot, it.Separator);
    end;
  end;
end;

function TMenuView.IsOpen: Boolean;
begin
  IsOpen := FOpen >= 0;
end;

function TMenuView.OpenIndex: LongInt;
begin
  OpenIndex := FOpen;
end;

procedure TMenuView.CloseMenu;
begin
  FOpen := -1;
  FHot := -1;
end;

{ Which title is under a point, or -1. }
function TitleAt(const rects: array of TRect; mx, my: LongInt): LongInt;
var
  i: LongInt;
begin
  TitleAt := -1;
  for i := 0 to High(rects) do
    if PtInRect(rects[i], Pt(mx, my)) then begin
      TitleAt := i;
      exit;
    end;
end;

{ Which item of the open menu is under a point, or -1. Skips separators. }
function TMenuView.HotItemAt(mx, my: LongInt): LongInt;
var
  j: LongInt;
  m: TMenu;
begin
  HotItemAt := -1;
  if FOpen < 0 then exit;
  m := FBar.Menus[FOpen];
  for j := 0 to m.Count - 1 do
    if not m.Items[j].Separator then
      if PtInRect(ItemRect(FOpen, j), Pt(mx, my)) then begin
        HotItemAt := j;
        exit;
      end;
end;

{ The next selectable item of a menu from index `from`, stepping by dir (+1 or
  -1) and wrapping, skipping separators and disabled items. -1 if none. Pass
  from = -1 with dir +1 for the first item, or dir -1 for the last. }
function TMenuView.StepEnabled(menu, from, dir: LongInt): LongInt;
var
  m: TMenu;
  n, i, idx: LongInt;
begin
  StepEnabled := -1;
  if (menu < 0) or (menu >= FBar.Count) then exit;
  m := FBar.Menus[menu];
  n := m.Count;
  if n = 0 then exit;
  idx := from;
  for i := 0 to n - 1 do begin
    idx := idx + dir;
    if idx < 0 then idx := n - 1;
    if idx >= n then idx := 0;
    if (not m.Items[idx].Separator) and m.Items[idx].Enabled then exit(idx);
  end;
end;

function TMenuView.MouseDown(mx, my: LongInt): TMenuAction;
var
  t: LongInt;
begin
  if not FMeasured then begin
    MouseDown := maNone;
    exit;
  end;
  t := TitleAt(FTitleRects, mx, my);
  if t >= 0 then begin
    if t = FOpen then CloseMenu   { a second press on the open title closes it }
    else begin FOpen := t; FHot := -1; end;
    MouseDown := maRedraw;
  end else if FOpen >= 0 then begin
    { a press off the bar and off the open panel dismisses the menu }
    if not PtInRect(PanelRect(FOpen), Pt(mx, my)) then begin
      CloseMenu;
      MouseDown := maRedraw;
    end else begin
      FHot := HotItemAt(mx, my);
      MouseDown := maRedraw;
    end;
  end else
    MouseDown := maNone;
end;

function TMenuView.MouseMove(mx, my: LongInt): TMenuAction;
var
  t, h: LongInt;
begin
  MouseMove := maNone;
  if FOpen < 0 then exit;
  { dragging onto another title switches the open menu }
  t := TitleAt(FTitleRects, mx, my);
  if (t >= 0) and (t <> FOpen) then begin
    FOpen := t;
    FHot := -1;
    MouseMove := maRedraw;
    exit;
  end;
  h := HotItemAt(mx, my);
  if h <> FHot then begin
    FHot := h;
    MouseMove := maRedraw;
  end;
end;

function TMenuView.MouseUp(mx, my: LongInt): TMenuAction;
var
  h: LongInt;
begin
  MouseUp := maNone;
  if FOpen < 0 then exit;
  h := HotItemAt(mx, my);
  if h >= 0 then begin
    { an enabled item fires and closes; a release elsewhere keeps the menu open
      so a plain click can drop it and a later click can choose }
    if FBar.Menus[FOpen].Items[h].Enabled then begin
      FLastCmd := FBar.Menus[FOpen].Items[h].Command;
      CloseMenu;
      MouseUp := maCommand;
    end;
  end else if not PtInRect(FBounds, Pt(mx, my)) then begin
    { a release off the bar and off any item dismisses the menu }
    CloseMenu;
    MouseUp := maRedraw;
  end;
end;

{ ---- keyboard navigation ---- }

procedure TMenuView.KbdActivate;
begin
  if (FBar = nil) or (FBar.Count = 0) then exit;
  FKbd := True;
  if FOpen >= 0 then FSel := FOpen else FSel := 0;
end;

procedure TMenuView.KbdDeactivate;
begin
  FKbd := False;
  FSel := -1;
  CloseMenu;
end;

function TMenuView.KbdActive: Boolean;
begin
  KbdActive := FKbd;
end;

function TMenuView.KbdSelected: LongInt;
begin
  KbdSelected := FSel;
end;

function TMenuView.KeyDown(k: TMenuKey): TMenuAction;
begin
  KeyDown := maNone;
  if (not FKbd) or (FBar = nil) or (FBar.Count = 0) then exit;
  case k of
    mkLeft, mkRight:
      begin
        if k = mkLeft then begin
          Dec(FSel);
          if FSel < 0 then FSel := FBar.Count - 1;
        end else begin
          Inc(FSel);
          if FSel >= FBar.Count then FSel := 0;
        end;
        { a dropped menu follows the selection to the new title }
        if FOpen >= 0 then begin
          FOpen := FSel;
          FHot := StepEnabled(FOpen, -1, 1);
        end;
        KeyDown := maRedraw;
      end;
    mkDown:
      begin
        if FOpen < 0 then begin
          FOpen := FSel;
          FHot := StepEnabled(FOpen, -1, 1);
        end else
          FHot := StepEnabled(FOpen, FHot, 1);
        KeyDown := maRedraw;
      end;
    mkUp:
      begin
        if FOpen < 0 then begin
          FOpen := FSel;
          FHot := StepEnabled(FOpen, -1, -1);   { open onto the last item }
        end else
          FHot := StepEnabled(FOpen, FHot, -1);
        KeyDown := maRedraw;
      end;
    mkEnter:
      begin
        if FOpen < 0 then begin
          FOpen := FSel;
          FHot := StepEnabled(FOpen, -1, 1);
          KeyDown := maRedraw;
        end else if (FHot >= 0) and FBar.Menus[FOpen].Items[FHot].Enabled then begin
          FLastCmd := FBar.Menus[FOpen].Items[FHot].Command;
          FKbd := False;
          FSel := -1;
          CloseMenu;
          KeyDown := maCommand;
        end else
          KeyDown := maRedraw;
      end;
    mkEscape:
      begin
        if FOpen >= 0 then begin
          FSel := FOpen;        { keep focus on the title whose menu just closed }
          CloseMenu;
        end else begin
          FKbd := False;
          FSel := -1;
        end;
        KeyDown := maRedraw;
      end;
  end;
end;

end.
