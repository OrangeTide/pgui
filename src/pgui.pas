{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgui;

{** The widget core.

  A widget tree, drawn through TCanvas and TTheme, naming no renderer, no window
  system, and no backend. The model comes from the game GUI this toolkit grows
  out of, with LCL as the naming inspiration, not a compatibility target.

  TWidget is the base: it owns its children (an owner frees what it owns), holds a
  parent-relative bounds, and has Paint (self then children) and Draw (self only)
  plus mouse and key handlers. TWindow is the top-level widget. In the native
  backend it maps to one real OS window: it draws the chrome through the theme,
  lays a content tree inside the frame, and dispatches the window's own events to
  that tree. The OS window manager performs drag-move and resize through the
  host's hit test, so TWindow never tracks the pointer for those. It does handle
  the close and zoom boxes, since those sit in the title bar but are not drag
  regions.

  Coordinates are window pixels. A top-level window is the root at (0,0), so a
  widget's AbsRect is in the same pixels the host reports for a pointer event. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgmenu;

type
  TUIEventKind = (
    uiMouseDown, uiMouseUp, uiMouseMove, uiMouseWheel,
    uiKeyDown, uiKeyUp, uiTextInput
  );

  {** One widget-level event, in window pixels. Button is 0 left, 1 middle, 2
    right. Key is a scancode. Text holds a uiTextInput's characters. Shift and
    Ctrl report the modifier held. Set Handled to stop a wheel event bubbling. }
  TUIEvent = record
    Kind:    TUIEventKind;
    Pos:     TPoint;
    Button:  LongInt;
    Key:     LongInt;
    Wheel:   LongInt;
    Text:    String;
    Shift:   Boolean;
    Ctrl:    Boolean;
    Handled: Boolean;
  end;

const
  { The key codes the widget layer reads from a uiKeyDown, the USB HID usage ids
    the host reports in Key. Tab moves focus; Space and Return press a focused
    button. The host seam carries the same values (see pghost). }
  UIKeyReturn    = 40;
  UIKeyEscape    = 41;
  UIKeyTab       = 43;
  UIKeySpace     = 44;
  UIKeyArrowDown = 81;
  UIKeyArrowUp   = 82;

type

  TWidget = class;

  {** A click or value-change callback. A plain procedure so a test can pass a
    global; a method wrapper covers the object case. }
  TNotifyProc = procedure(sender: TWidget);

  {** A menu command, delivered to the window whose menu fired it. }
  TMenuCommandProc = procedure(sender: TWidget; command: LongInt);

  {** The base widget: ownership, bounds, hit testing, painting, and events. }
  TWidget = class
  protected
    FParent:   TWidget;
    FChildren: array of TWidget;
    FBounds:   TRect;       { parent-relative }
    FVisible:  Boolean;
    FEnabled:  Boolean;
    function GetChild(i: LongInt): TWidget;
  public
    { caller data, e.g. a back-reference the shell stashes so a plain callback
      can find its owner through the sender widget. }
    Data: Pointer;
    constructor Create(AParent: TWidget);
    destructor Destroy; override;

    procedure AddChild(w: TWidget);
    procedure RemoveChild(w: TWidget);     { detach without freeing }
    function ChildCount: LongInt;
    property Child[i: LongInt]: TWidget read GetChild;

    {** the widget's rect in window pixels. }
    function AbsRect: TRect;
    {** the deepest visible widget under a point, or nil. }
    function HitTest(const p: TPoint): TWidget; virtual;
    {** the top-level ancestor (a TWindow for a mounted tree). }
    function Root: TWidget;

    {** whether the widget can take keyboard focus. False in the base; a control
      like a button overrides it. Traversal also checks Visible and Enabled. }
    function AcceptsFocus: Boolean; virtual;
    {** whether this widget is the focus of its window, for a focus ring. }
    function IsFocused: Boolean;

    procedure Paint(cv: TCanvas; theme: TTheme); virtual;  { self then children }
    procedure Draw(cv: TCanvas; theme: TTheme); virtual;   { self only; default none }

    procedure OnMouseDown(var e: TUIEvent); virtual;
    procedure OnMouseUp(var e: TUIEvent); virtual;
    procedure OnMouseMove(var e: TUIEvent); virtual;
    procedure OnMouseWheel(var e: TUIEvent); virtual;
    procedure OnKeyDown(var e: TUIEvent); virtual;

    procedure SetBounds(l, t, r, b: LongInt);
    property Bounds:  TRect   read FBounds;
    property Visible: Boolean read FVisible write FVisible;
    property Enabled: Boolean read FEnabled write FEnabled;
    property Parent:  TWidget read FParent;
  end;

  {** A line of static text. }
  TLabel = class(TWidget)
  public
    Caption:   String;
    TextColor: TColor;
    constructor Create(AParent: TWidget; const ACaption: String; l, t: LongInt);
    procedure Draw(cv: TCanvas; theme: TTheme); override;
  end;

  {** A push button. OnClick fires on a release inside the button. }
  TButton = class(TWidget)
  private
    FPressed: Boolean;
  public
    Caption:   String;
    IsDefault: Boolean;
    OnClick:   TNotifyProc;
    Tag:       LongInt;
    constructor Create(AParent: TWidget; const ACaption: String; l, t, w, h: LongInt);
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    function AcceptsFocus: Boolean; override;
    property Pressed: Boolean read FPressed;
  end;

  TPopupMenu = class;

  {** The top-level window: chrome plus a content tree, and its own event pump.

    Build it at the host window's size, add widgets to Content, Paint it into the
    host canvas each frame, and feed it the window's events through Dispatch. The
    host still owns drag-move and resize; this handles the close and zoom boxes
    and the content widgets. Call Resize when the host window changes size. }
  TWindow = class(TWidget)
  private
    FTitle:   String;
    FFlags:   TWindowFlags;
    FActive:  Boolean;
    FTheme:   TTheme;
    FContent:   TWidget;
    FCapture:   TWidget;
    FFocus:     TWidget;
    FFocusVisible: Boolean;
    FPopup:     TPopupMenu;   { the open modal popup, or nil }
    FMenuInset: LongInt;
    FOnClose:   TNotifyProc;
    FOnZoom:    TNotifyProc;
    FOnCommand: TMenuCommandProc;
    function Chrome: TWindowChrome;
    procedure UpdateContentBounds;
    procedure SetMenuInset(v: LongInt);
  public
    constructor Create(ATheme: TTheme; const ATitle: String;
                       AFlags: TWindowFlags; w, h: LongInt);
    procedure Paint(cv: TCanvas; theme: TTheme); override;
    {** route one window event to the chrome boxes or the content tree. }
    procedure Dispatch(var e: TUIEvent); reintroduce;
    {** move keyboard focus to the next focusable widget in tree order, or the
      previous one when backward, wrapping. Tab and Shift-Tab call this. }
    procedure FocusNext(backward: Boolean);
    {** register the modal popup the window routes events to, or nil to clear it.
      A popup calls this from ShowAt and Close; a caller rarely needs it. }
    procedure SetPopup(p: TPopupMenu);
    {** the open modal popup, or nil. }
    property ActivePopup: TPopupMenu read FPopup;
    {** the host window resized: take the new pixel size. }
    procedure Resize(w, h: LongInt);
    procedure SetTitle(const s: String);

    {** the content area, below the title bar and any menu-bar inset. }
    function ContentRect: TRect;
    {** the strip reserved for a menu bar, empty when MenuInset is zero. }
    function MenuBarRect: TRect;

    property Content: TWidget read FContent;
    property Title:   String  read FTitle;
    property Flags:   TWindowFlags read FFlags;
    property Active:  Boolean read FActive write FActive;
    property Focus:   TWidget read FFocus write FFocus;
    { whether this window's focus ring shows. The shell clears it while a menu
      bar holds the application's keyboard focus, so only one owner looks focused
      at a time, and restores it when the menu closes. The focus target itself
      (Focus) is unchanged, so the ring returns to the same widget. }
    property FocusVisible: Boolean read FFocusVisible write FFocusVisible;
    { pixels reserved below the title bar for a menu bar the shell draws. }
    property MenuInset: LongInt read FMenuInset write SetMenuInset;
    property OnClose:   TNotifyProc read FOnClose write FOnClose;
    property OnZoom:    TNotifyProc read FOnZoom write FOnZoom;
    property OnCommand: TMenuCommandProc read FOnCommand write FOnCommand;
  end;

  {** A popup (context) menu: a floating list of items shown at a point.

    Build it with AddItem and AddSeparator, then ShowAt(window, x, y) to pop it
    up, for example from a right-click or a menu button. While it is open the
    window routes all input to it: a click or Return on an enabled item fires its
    command through OnCommand and closes it, the arrow keys and the pointer move
    the highlight, and a click outside or Escape dismisses it. It draws its panel
    through the theme, the same look as a menu bar's dropped panel, over the
    window content. It reuses the menu item model (`TMenu`), so a bar and a popup
    share one model. }
  TPopupMenu = class(TWidget)
  private
    FMenu:     TMenu;         { owned; holds the items }
    FTheme:    TTheme;
    FWin:      TWindow;       { the window it is shown in, while open }
    FOpen:     Boolean;
    FHot:      LongInt;       { highlighted item, or -1 }
    FAnchor:   TPoint;        { where ShowAt placed the top-left }
    FMeasured: Boolean;
    FPanelW:   LongInt;
    FOnCommand: TMenuCommandProc;
    procedure DoLayout(cv: TCanvas);
    function ItemRect(i: LongInt): TRect;
    function HotItemAt(mx, my: LongInt): LongInt;
    function StepHot(from, dir: LongInt): LongInt;
    procedure Fire;
  public
    constructor Create(ATheme: TTheme);
    destructor Destroy; override;
    function AddItem(const caption: String; command: LongInt;
                     aEnabled: Boolean = True): TMenuItem;
    function AddSeparator: TMenuItem;
    {** pop up at a window point (window pixels); the window routes input here. }
    procedure ShowAt(win: TWindow; x, y: LongInt);
    procedure Close;
    function IsOpen: Boolean;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    { the window calls these while the popup is the active modal. Each returns
      True when the popup consumed the event. }
    function MouseDown(mx, my: LongInt): Boolean;
    function MouseMove(mx, my: LongInt): Boolean;
    function MouseUp(mx, my: LongInt): Boolean;
    function KeyPress(k: TMenuKey): Boolean;
    property Items: TMenu read FMenu;
    property OnCommand: TMenuCommandProc read FOnCommand write FOnCommand;
  end;

implementation

{ ---- TWidget ---- }

constructor TWidget.Create(AParent: TWidget);
begin
  inherited Create;
  FVisible := True;
  FEnabled := True;
  FBounds := Rect(0, 0, 0, 0);
  FParent := AParent;
  if AParent <> nil then AParent.AddChild(Self);
end;

destructor TWidget.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FChildren) do
    FChildren[i].Free;
  inherited Destroy;
end;

procedure TWidget.AddChild(w: TWidget);
begin
  SetLength(FChildren, Length(FChildren) + 1);
  FChildren[High(FChildren)] := w;
end;

procedure TWidget.RemoveChild(w: TWidget);
var
  i, j: LongInt;
begin
  for i := 0 to High(FChildren) do
    if FChildren[i] = w then begin
      for j := i to High(FChildren) - 1 do
        FChildren[j] := FChildren[j + 1];
      SetLength(FChildren, Length(FChildren) - 1);
      exit;
    end;
end;

function TWidget.ChildCount: LongInt;
begin
  ChildCount := Length(FChildren);
end;

function TWidget.GetChild(i: LongInt): TWidget;
begin
  GetChild := FChildren[i];
end;

procedure TWidget.SetBounds(l, t, r, b: LongInt);
begin
  FBounds := Rect(l, t, r, b);
end;

function TWidget.AbsRect: TRect;
var
  p: TWidget;
  r: TRect;
begin
  r := FBounds;
  p := FParent;
  while p <> nil do begin
    r.Left := r.Left + p.FBounds.Left;
    r.Right := r.Right + p.FBounds.Left;
    r.Top := r.Top + p.FBounds.Top;
    r.Bottom := r.Bottom + p.FBounds.Top;
    p := p.FParent;
  end;
  AbsRect := r;
end;

function TWidget.Root: TWidget;
var
  p: TWidget;
begin
  p := Self;
  while p.FParent <> nil do p := p.FParent;
  Root := p;
end;

function TWidget.AcceptsFocus: Boolean;
begin
  AcceptsFocus := False;
end;

function TWidget.IsFocused: Boolean;
var
  r: TWidget;
begin
  r := Root;
  IsFocused := (r is TWindow) and TWindow(r).FocusVisible and
               (TWindow(r).Focus = Self);
end;

function TWidget.HitTest(const p: TPoint): TWidget;
var
  i: LongInt;
  r: TWidget;
begin
  if (not FVisible) or (not PtInRect(AbsRect, p)) then exit(nil);
  for i := High(FChildren) downto 0 do begin
    r := FChildren[i].HitTest(p);
    if r <> nil then exit(r);
  end;
  HitTest := Self;
end;

procedure TWidget.Paint(cv: TCanvas; theme: TTheme);
var
  i: LongInt;
begin
  if not FVisible then exit;
  Draw(cv, theme);
  for i := 0 to High(FChildren) do
    FChildren[i].Paint(cv, theme);
end;

procedure TWidget.Draw(cv: TCanvas; theme: TTheme); begin end;
procedure TWidget.OnMouseDown(var e: TUIEvent); begin end;
procedure TWidget.OnMouseUp(var e: TUIEvent); begin end;
procedure TWidget.OnMouseMove(var e: TUIEvent); begin end;
procedure TWidget.OnMouseWheel(var e: TUIEvent); begin end;
procedure TWidget.OnKeyDown(var e: TUIEvent); begin end;

{ ---- TLabel ---- }

constructor TLabel.Create(AParent: TWidget; const ACaption: String; l, t: LongInt);
begin
  inherited Create(AParent);
  Caption := ACaption;
  TextColor := clBlack;
  SetBounds(l, t, l + 100, t + 16);
end;

procedure TLabel.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
begin
  r := AbsRect;
  cv.DrawText(r.Left, r.Top, Caption, TextColor);
end;

{ ---- TButton ---- }

constructor TButton.Create(AParent: TWidget; const ACaption: String; l, t, w, h: LongInt);
begin
  inherited Create(AParent);
  Caption := ACaption;
  OnClick := nil;
  Tag := 0;
  SetBounds(l, t, l + w, t + h);
end;

procedure TButton.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawButton(cv, AbsRect, Caption, FPressed, IsDefault, FEnabled);
  if FEnabled and IsFocused then theme.DrawFocusRing(cv, AbsRect);
end;

procedure TButton.OnMouseDown(var e: TUIEvent);
begin
  if FEnabled then FPressed := True;
end;

procedure TButton.OnMouseUp(var e: TUIEvent);
begin
  FPressed := False;
  if FEnabled and PtInRect(AbsRect, e.Pos) and (OnClick <> nil) then
    OnClick(Self);
end;

procedure TButton.OnKeyDown(var e: TUIEvent);
begin
  { a focused button presses on Space or Return, the keyboard click }
  if FEnabled and ((e.Key = UIKeySpace) or (e.Key = UIKeyReturn)) then begin
    e.Handled := True;
    if OnClick <> nil then OnClick(Self);
  end;
end;

function TButton.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

{ ---- TWindow ---- }

constructor TWindow.Create(ATheme: TTheme; const ATitle: String;
  AFlags: TWindowFlags; w, h: LongInt);
begin
  inherited Create(nil);
  FTheme := ATheme;
  FTitle := ATitle;
  FFlags := AFlags;
  FActive := True;
  FFocusVisible := True;
  SetBounds(0, 0, w, h);
  FContent := TWidget.Create(Self);
  UpdateContentBounds;
end;

function TWindow.Chrome: TWindowChrome;
begin
  Chrome.W := RectW(FBounds);
  Chrome.H := RectH(FBounds);
  Chrome.Title := FTitle;
  Chrome.Flags := FFlags;
  Chrome.Active := FActive;
end;

function TWindow.ContentRect: TRect;
var
  r: TRect;
begin
  r := FTheme.ContentRect(Chrome);
  Inc(r.Top, FMenuInset);
  ContentRect := r;
end;

function TWindow.MenuBarRect: TRect;
var
  r: TRect;
begin
  r := FTheme.ContentRect(Chrome);
  MenuBarRect := Rect(r.Left, r.Top, r.Right, r.Top + FMenuInset);
end;

procedure TWindow.UpdateContentBounds;
var
  cr: TRect;
begin
  cr := ContentRect;
  FContent.SetBounds(cr.Left, cr.Top, cr.Right, cr.Bottom);
end;

procedure TWindow.SetMenuInset(v: LongInt);
begin
  FMenuInset := v;
  UpdateContentBounds;
end;

procedure TWindow.Resize(w, h: LongInt);
begin
  SetBounds(0, 0, w, h);
  UpdateContentBounds;
end;

procedure TWindow.SetTitle(const s: String);
begin
  FTitle := s;
end;

procedure TWindow.Paint(cv: TCanvas; theme: TTheme);
var
  cr: TRect;
begin
  if not FVisible then exit;
  theme.DrawWindow(cv, Chrome);
  cr := ContentRect;              { below the title bar and any menu inset }
  cv.SetClip(cr);                 { keep content inside the frame }
  FContent.Paint(cv, theme);
  cv.ClearClip;
  { the modal popup floats over everything, unclipped }
  if (FPopup <> nil) and FPopup.IsOpen then FPopup.Draw(cv, theme);
end;

procedure TWindow.SetPopup(p: TPopupMenu);
begin
  FPopup := p;
end;

procedure TWindow.FocusNext(backward: Boolean);
var
  list: array of TWidget;
  i, idx, n: LongInt;

  procedure Collect(w: TWidget);
  var
    k: LongInt;
  begin
    if not w.Visible then exit;   { skip a hidden subtree whole }
    if (w <> Self) and w.AcceptsFocus and w.Enabled then begin
      SetLength(list, Length(list) + 1);
      list[High(list)] := w;
    end;
    for k := 0 to w.ChildCount - 1 do Collect(w.Child[k]);
  end;

begin
  SetLength(list, 0);
  Collect(FContent);
  n := Length(list);
  if n = 0 then begin FFocus := nil; exit; end;
  idx := -1;
  for i := 0 to n - 1 do
    if list[i] = FFocus then begin idx := i; break; end;
  if backward then begin
    if idx <= 0 then idx := n - 1 else Dec(idx);
  end else begin
    if (idx < 0) or (idx >= n - 1) then idx := 0 else Inc(idx);
  end;
  FFocus := list[idx];
end;

procedure TWindow.Dispatch(var e: TUIEvent);
var
  hit: TWidget;
  wc: TWindowChrome;
  mk: TMenuKey;
begin
  { a modal popup swallows every event while it is open }
  if (FPopup <> nil) and FPopup.IsOpen then begin
    case e.Kind of
      uiMouseDown: FPopup.MouseDown(e.Pos.X, e.Pos.Y);
      uiMouseMove: FPopup.MouseMove(e.Pos.X, e.Pos.Y);
      uiMouseUp:   FPopup.MouseUp(e.Pos.X, e.Pos.Y);
      uiKeyDown:
        begin
          case e.Key of
            UIKeyArrowUp:   mk := mkUp;
            UIKeyArrowDown: mk := mkDown;
            UIKeyReturn:    mk := mkEnter;
            UIKeyEscape:    mk := mkEscape;
          else
            mk := mkPass;
          end;
          FPopup.KeyPress(mk);
        end;
    end;
    e.Handled := True;
    exit;
  end;
  case e.Kind of
    uiMouseDown:
      begin
        wc := Chrome;
        { the title bar's boxes come through as normal clicks, since the host
          hit test marks them non-draggable }
        if (wfClose in FFlags) and PtInRect(FTheme.CloseBoxRect(wc), e.Pos) then begin
          if FOnClose <> nil then FOnClose(Self);
          exit;
        end;
        if (wfZoom in FFlags) and PtInRect(FTheme.ZoomBoxRect(wc), e.Pos) then begin
          if FOnZoom <> nil then FOnZoom(Self);
          exit;
        end;
        hit := FContent.HitTest(e.Pos);
        if (hit <> nil) and (hit <> FContent) then begin
          FCapture := hit;
          { focus follows a click only onto a widget that takes focus, so a
            click on a label or the backdrop leaves the focus where it was }
          if hit.AcceptsFocus and hit.Enabled then FFocus := hit;
          hit.OnMouseDown(e);
        end;
      end;
    uiMouseMove:
      if FCapture <> nil then FCapture.OnMouseMove(e);
    uiMouseUp:
      if FCapture <> nil then begin
        FCapture.OnMouseUp(e);
        FCapture := nil;
      end;
    uiMouseWheel:
      begin
        hit := FContent.HitTest(e.Pos);
        while (hit <> nil) and (hit <> Self) do begin
          hit.OnMouseWheel(e);
          if e.Handled then break;
          hit := hit.Parent;
        end;
      end;
    uiKeyDown:
      if e.Key = UIKeyTab then begin
        FocusNext(e.Shift);
        e.Handled := True;
      end else if FFocus <> nil then
        FFocus.OnKeyDown(e);
  end;
end;

{ ---- TPopupMenu ---- }

const
  PopupTextPad  = 14;   { left inset of an item's text, room for a mark }
  PopupRightPad = 20;   { right inset past the widest item's text }
  PopupSep      = 7;    { height of a separator row }

constructor TPopupMenu.Create(ATheme: TTheme);
begin
  inherited Create(nil);     { standalone, so AbsRect is window-absolute }
  FTheme := ATheme;
  FMenu := TMenu.Create;
  FWin := nil;
  FOpen := False;
  FVisible := False;
  FHot := -1;
  FMeasured := False;
  FOnCommand := nil;
end;

destructor TPopupMenu.Destroy;
begin
  FMenu.Free;
  inherited Destroy;
end;

function TPopupMenu.AddItem(const caption: String; command: LongInt;
  aEnabled: Boolean): TMenuItem;
begin
  AddItem := FMenu.AddItem(caption, command, aEnabled);
end;

function TPopupMenu.AddSeparator: TMenuItem;
begin
  AddSeparator := FMenu.AddSeparator;
end;

procedure TPopupMenu.ShowAt(win: TWindow; x, y: LongInt);
begin
  FWin := win;
  FAnchor := Pt(x, y);
  FOpen := True;
  FVisible := True;
  FHot := -1;
  FMeasured := False;
  FBounds := Rect(x, y, x, y);
  if win <> nil then win.SetPopup(Self);
end;

procedure TPopupMenu.Close;
begin
  if not FOpen then exit;
  FOpen := False;
  FVisible := False;
  if FWin <> nil then FWin.SetPopup(nil);
  FWin := nil;
end;

function TPopupMenu.IsOpen: Boolean;
begin
  IsOpen := FOpen;
end;

procedure TPopupMenu.DoLayout(cv: TCanvas);
var
  i, w, tw, h: LongInt;
begin
  w := 0;
  for i := 0 to FMenu.Count - 1 do
    if not FMenu.Items[i].Separator then begin
      tw := cv.TextWidth(FMenu.Items[i].Caption);
      if tw > w then w := tw;
    end;
  FPanelW := w + PopupTextPad + PopupRightPad;
  h := 0;
  for i := 0 to FMenu.Count - 1 do
    if FMenu.Items[i].Separator then h := h + PopupSep
    else h := h + FTheme.MenuItemHeight;
  FBounds := Rect(FAnchor.X, FAnchor.Y, FAnchor.X + FPanelW, FAnchor.Y + h + 2);
  FMeasured := True;
end;

function TPopupMenu.ItemRect(i: LongInt): TRect;
var
  y, j: LongInt;
begin
  y := FBounds.Top + 1;   { inside the top frame }
  for j := 0 to i - 1 do
    if FMenu.Items[j].Separator then y := y + PopupSep
    else y := y + FTheme.MenuItemHeight;
  if FMenu.Items[i].Separator then
    ItemRect := Rect(FBounds.Left + 1, y, FBounds.Right - 1, y + PopupSep)
  else
    ItemRect := Rect(FBounds.Left + 1, y, FBounds.Right - 1, y + FTheme.MenuItemHeight);
end;

function TPopupMenu.HotItemAt(mx, my: LongInt): LongInt;
var
  j: LongInt;
begin
  HotItemAt := -1;
  for j := 0 to FMenu.Count - 1 do
    if (not FMenu.Items[j].Separator) and FMenu.Items[j].Enabled then
      if PtInRect(ItemRect(j), Pt(mx, my)) then exit(j);
end;

function TPopupMenu.StepHot(from, dir: LongInt): LongInt;
var
  n, i, idx: LongInt;
begin
  StepHot := -1;
  n := FMenu.Count;
  if n = 0 then exit;
  idx := from;
  for i := 0 to n - 1 do begin
    idx := idx + dir;
    if idx < 0 then idx := n - 1;
    if idx >= n then idx := 0;
    if (not FMenu.Items[idx].Separator) and FMenu.Items[idx].Enabled then exit(idx);
  end;
end;

procedure TPopupMenu.Fire;
var
  cmd: LongInt;
begin
  if (FHot < 0) or (FHot >= FMenu.Count) then exit;
  if FMenu.Items[FHot].Separator or (not FMenu.Items[FHot].Enabled) then exit;
  cmd := FMenu.Items[FHot].Command;
  Close;   { close first, so the handler may open another popup }
  if Assigned(FOnCommand) then FOnCommand(Self, cmd);
end;

procedure TPopupMenu.Draw(cv: TCanvas; theme: TTheme);
var
  i: LongInt;
  it: TMenuItem;
  r: TRect;
begin
  if not FOpen then exit;
  DoLayout(cv);
  theme.DrawMenuPanel(cv, FBounds);
  for i := 0 to FMenu.Count - 1 do begin
    it := FMenu.Items[i];
    r := ItemRect(i);
    theme.DrawMenuItem(cv, r, it.Caption, it.Enabled, i = FHot, it.Separator);
  end;
end;

function TPopupMenu.MouseDown(mx, my: LongInt): Boolean;
begin
  MouseDown := False;
  if not FOpen then exit;
  MouseDown := True;
  if not FMeasured then exit;         { no layout yet; the first paint sets it }
  if PtInRect(FBounds, Pt(mx, my)) then
    FHot := HotItemAt(mx, my)
  else
    Close;                            { a press outside dismisses }
end;

function TPopupMenu.MouseMove(mx, my: LongInt): Boolean;
begin
  MouseMove := False;
  if not FOpen then exit;
  MouseMove := True;
  if FMeasured then FHot := HotItemAt(mx, my);
end;

function TPopupMenu.MouseUp(mx, my: LongInt): Boolean;
var
  h: LongInt;
begin
  MouseUp := False;
  if not FOpen then exit;
  MouseUp := True;
  if not FMeasured then exit;
  h := HotItemAt(mx, my);
  if h >= 0 then begin
    FHot := h;
    Fire;
  end else if not PtInRect(FBounds, Pt(mx, my)) then
    Close;
end;

function TPopupMenu.KeyPress(k: TMenuKey): Boolean;
begin
  KeyPress := True;   { modal: a key never leaks past an open popup }
  case k of
    mkDown:   FHot := StepHot(FHot, 1);
    mkUp:     FHot := StepHot(FHot, -1);
    mkEnter:  Fire;
    mkEscape: Close;
  end;
end;

end.
