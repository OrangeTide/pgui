{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgwindow;

{** The top-level window and its overlays: the popup menu, the modal base, the
  titled dialog, and the alert notice. The window owns the modal stack and the
  popup, so these mutually referring classes live together. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgmenu, pgwidget, pgcontrols;

type
  TPopupMenu = class;
  TModal = class;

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
    FModals:    array of TModal; { the modal stack, topmost last }
    FMenuInset: LongInt;
    FOnClose:   TNotifyProc;
    FOnZoom:    TNotifyProc;
    FOnCommand: TMenuCommandProc;
    function Chrome: TWindowChrome;
    procedure UpdateContentBounds;
    procedure SetMenuInset(v: LongInt);
    procedure PaintModals(cv: TCanvas; theme: TTheme);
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
    {** drop any focus or mouse-capture reference to w, called when a widget is
      freed so a later event does not dereference it. }
    procedure ForgetWidget(w: TWidget);
    {** the open modal popup, or nil. }
    property ActivePopup: TPopupMenu read FPopup;
    {** push a modal onto the window's stack; the window dims the content and
      routes all input to the topmost modal. A modal calls this from ShowModal. }
    procedure PushModal(m: TModal);
    {** pop a modal off the stack; a modal calls this from CloseModal. }
    procedure PopModal(m: TModal);
    {** the topmost open modal, or nil. }
    function TopModal: TModal;
    {** how many modals are on the stack. }
    function ModalCount: LongInt;
    {** the host window resized: take the new pixel size. }
    procedure Resize(w, h: LongInt);
    procedure SetTitle(const s: String);
    {** lay out the content tree into the current content area. Paint calls this
      each frame, so a box fills and arranges without the app asking; call it
      directly when a layout must settle before a paint, such as in a test. }
    procedure PerformLayout(cv: TCanvas);

    {** size the window so its content area equals the content's preferred size.
      It measures the content tree (a padded root box reports its children plus
      its own padding) and grows or shrinks the window to fit, keeping the chrome
      inset and any menu inset. So a dialog's outer padding is honoured whatever
      it holds, instead of the content spilling past a guessed window size. Pass
      minWidth and minHeight to keep the window at least that big (0 for none). }
    procedure FitContent(cv: TCanvas; minWidth: LongInt = 0; minHeight: LongInt = 0);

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
  public
    { opt in to continuous repaint. While True, TApp.Run marks this window dirty
      every frame, so a time-based widget (a progress sweep, a game bar) keeps
      animating with no events. Off by default; it paints a frame every IdleMs
      while set, so turn it on only while something actually moves. }
    Animated: Boolean;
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

  {** The base for a modal overlay: a self-contained widget tree that a window
    centres over its dimmed content and routes all input to while it is open.

    A modal owns its own focus and mouse capture, independent of the window's, so
    the content behind it keeps its focus for when the modal closes. ShowModal
    pushes it onto the window's stack and gives focus to the default widget or the
    first focusable one; CloseModal pops it. Dispatch routes a window event to the
    widget tree: a click sets capture and focus, Tab walks the focusables, Return
    fires the default widget, and Escape fires the cancel widget. A subclass builds
    the content tree as children and names the default and cancel widgets. }
  TModal = class(TWidget)
  protected
    FTheme:   TTheme;
    FWin:     TWindow;
    FCapture: TWidget;
    FFocus:   TWidget;
    procedure FocusStep(backward: Boolean);
    {** the widget Return fires, or nil. The base returns nil; a dialog names its
      default button. }
    function DefaultWidget: TWidget; virtual;
    {** the widget Escape fires, or nil. The base returns nil; a dialog names its
      cancel button. }
    function CancelWidget: TWidget; virtual;
    procedure FireButton(w: TWidget);
  public
    constructor Create(ATheme: TTheme);
    {** centre over the window, push onto its modal stack, and take focus. }
    procedure ShowModal(win: TWindow);
    {** pop off the window's stack and release it. }
    procedure CloseModal;
    function IsOpen: Boolean;
    {** drop any focus or mouse-capture reference to w, called when a widget is
      freed so a later event does not dereference it. }
    procedure ForgetWidget(w: TWidget);
    {** the window's preferred placement reads this; a subclass sizes its tree. }
    function Measure(cv: TCanvas): TPoint; override;
    procedure Arrange(const r: TRect; cv: TCanvas); override;
    {** the window routes one event here while the modal is on top. }
    procedure Dispatch(var e: TUIEvent); reintroduce;
    { the modal's own keyboard focus, read by a widget's IsFocused. }
    property Focus: TWidget read FFocus write FFocus;
  end;

  {** A titled modal dialog: a caption, a content box the caller fills, and a
    right-aligned row of buttons. AddButton adds a button and can mark it the
    default (fired by Return) or the cancel (fired by Escape). The caller wires
    each button's OnClick, which typically reads the content and calls CloseModal.

    Content is the box to add controls to; it stacks them in a column. The dialog
    sizes itself to its content through the layout pass. }
  TDialog = class(TModal)
  private
    FRoot:    TBox;        { column: title, content, buttons }
    FContent: TBox;        { the caller's controls }
    FButtons: TBox;        { the right-aligned button row }
    FDefault: TButton;
    FCancel:  TButton;
    FTitle:   TLabel;
  protected
    function DefaultWidget: TWidget; override;
    function CancelWidget: TWidget; override;
  public
    constructor Create(ATheme: TTheme; const ATitle: String);
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    {** add a button to the row; isDefault marks the Return target and isCancel
      the Escape target. Returns the button so the caller wires OnClick. }
    function AddButton(const caption: String; isDefault: Boolean = False;
                       isCancel: Boolean = False): TButton;
    {** the box the caller adds controls to. }
    property Content: TBox read FContent;
  end;

  {** An alert: a dialog with a message and an OK button (and optionally Cancel).
    OnOK fires when OK is pressed, OnCancel when Cancel or Escape dismisses it;
    either way it closes. A caller shows it with ShowModal and reads the outcome
    through the callbacks. }
  TNotice = class(TDialog)
  private
    FMsg:    TLabel;
    FOK:     TButton;
    FCancelBtn: TButton;
  public
    OnOK:     TNotifyProc;
    OnCancel: TNotifyProc;
    constructor Create(ATheme: TTheme; const ATitle, AMessage: String;
                       withCancel: Boolean = False);
  end;

implementation

uses
  SysUtils;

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

procedure TWindow.PerformLayout(cv: TCanvas);
begin
  FContent.Arrange(ContentRect, cv);
end;

procedure TWindow.FitContent(cv: TCanvas; minWidth: LongInt = 0; minHeight: LongInt = 0);
var
  i: LongInt;
  pref, sz: TPoint;
  cr: TRect;
  insetW, insetH, newW, newH: LongInt;
begin
  { the content's preferred size: the bounding size of the content container's
    children. The usual tree is one AlignFill root box, whose Measure already
    folds in its padding, gaps, and children. }
  pref := Pt(0, 0);
  for i := 0 to FContent.ChildCount - 1 do begin
    if not FContent.Child[i].Visible then continue;
    sz := FContent.Child[i].Measure(cv);
    if sz.X > pref.X then pref.X := sz.X;
    if sz.Y > pref.Y then pref.Y := sz.Y;
  end;

  { the chrome inset is the window minus its content area (title bar, borders,
    and any menu inset, since ContentRect already excludes the menu strip). For
    the shipped themes this inset does not depend on the window size, so measuring
    it at the current size is sound. }
  cr := ContentRect;
  insetW := RectW(FBounds) - RectW(cr);
  insetH := RectH(FBounds) - RectH(cr);

  newW := pref.X + insetW;
  newH := pref.Y + insetH;
  if newW < minWidth then newW := minWidth;
  if newH < minHeight then newH := minHeight;
  Resize(newW, newH);
end;

procedure TWindow.Paint(cv: TCanvas; theme: TTheme);
var
  cr: TRect;
begin
  if not FVisible then exit;
  theme.DrawWindow(cv, Chrome);
  cr := ContentRect;              { below the title bar and any menu inset }
  { a window too short to have a content area below the title bar draws only its
    chrome. Painting it would leak past the empty clip. }
  if (RectW(cr) > 0) and (RectH(cr) > 0) then begin
    PerformLayout(cv);           { settle the layout before drawing content }
    cv.SetClip(cr);               { keep content inside the frame }
    FContent.Paint(cv, theme);
    cv.ClearClip;
  end;
  PaintModals(cv, theme);
  { the modal popup floats over everything, unclipped }
  if (FPopup <> nil) and FPopup.IsOpen then FPopup.Draw(cv, theme);
end;

procedure TWindow.PaintModals(cv: TCanvas; theme: TTheme);
var
  i: LongInt;
  cr, mr: TRect;
  sz: TPoint;
  m: TModal;
begin
  if Length(FModals) = 0 then exit;
  cr := ContentRect;
  { dim the content so the top modal stands out }
  cv.FillRect(cr, TColor($60000000));
  for i := 0 to High(FModals) do begin
    m := FModals[i];
    sz := m.Measure(cv);
    mr := Rect((RectW(cr) - sz.X) div 2 + cr.Left,
               (RectH(cr) - sz.Y) div 2 + cr.Top,
               (RectW(cr) - sz.X) div 2 + cr.Left + sz.X,
               (RectH(cr) - sz.Y) div 2 + cr.Top + sz.Y);
    m.Arrange(mr, cv);
    m.Paint(cv, theme);
  end;
end;

procedure TWindow.PushModal(m: TModal);
begin
  SetLength(FModals, Length(FModals) + 1);
  FModals[High(FModals)] := m;
end;

procedure TWindow.PopModal(m: TModal);
var
  i, j: LongInt;
begin
  for i := 0 to High(FModals) do
    if FModals[i] = m then begin
      for j := i to High(FModals) - 1 do
        FModals[j] := FModals[j + 1];
      SetLength(FModals, Length(FModals) - 1);
      exit;
    end;
end;

function TWindow.TopModal: TModal;
begin
  if Length(FModals) > 0 then TopModal := FModals[High(FModals)]
  else TopModal := nil;
end;

function TWindow.ModalCount: LongInt;
begin
  ModalCount := Length(FModals);
end;

procedure TWindow.SetPopup(p: TPopupMenu);
begin
  FPopup := p;
end;

procedure TWindow.ForgetWidget(w: TWidget);
begin
  if FFocus = w then FFocus := nil;
  if FCapture = w then FCapture := nil;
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
  { a modal overlay takes every event while it is on top }
  if Length(FModals) > 0 then begin
    FModals[High(FModals)].Dispatch(e);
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
    uiTextInput:
      if FFocus <> nil then FFocus.OnTextInput(e);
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
      tw := cv.TextWidth(FMenu.Items[i].Caption, frLabel);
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

{ ---- TModal ---- }

constructor TModal.Create(ATheme: TTheme);
begin
  inherited Create(nil);     { standalone, so AbsRect is window-absolute }
  FTheme := ATheme;
  FWin := nil;
  FCapture := nil;
  FFocus := nil;
  FVisible := True;
end;

function TModal.DefaultWidget: TWidget;
begin
  DefaultWidget := nil;
end;

function TModal.CancelWidget: TWidget;
begin
  CancelWidget := nil;
end;

procedure TModal.FireButton(w: TWidget);
begin
  if (w <> nil) and (w is TButton) and w.Enabled and
     (TButton(w).OnClick <> nil) then
    TButton(w).OnClick(w);
end;

procedure TModal.FocusStep(backward: Boolean);
var
  list: array of TWidget;
  i, idx, n: LongInt;

  procedure Collect(w: TWidget);
  var
    k: LongInt;
  begin
    if not w.Visible then exit;
    if (w <> Self) and w.AcceptsFocus and w.Enabled then begin
      SetLength(list, Length(list) + 1);
      list[High(list)] := w;
    end;
    for k := 0 to w.ChildCount - 1 do Collect(w.Child[k]);
  end;

begin
  SetLength(list, 0);
  Collect(Self);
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

procedure TModal.ShowModal(win: TWindow);
begin
  FWin := win;
  if DefaultWidget <> nil then FFocus := DefaultWidget
  else begin
    FFocus := nil;
    FocusStep(False);          { first focusable }
  end;
  win.PushModal(Self);
end;

procedure TModal.CloseModal;
begin
  if FWin <> nil then FWin.PopModal(Self);
  FWin := nil;
end;

function TModal.IsOpen: Boolean;
begin
  IsOpen := FWin <> nil;
end;

procedure TModal.ForgetWidget(w: TWidget);
begin
  if FFocus = w then FFocus := nil;
  if FCapture = w then FCapture := nil;
end;

function TModal.Measure(cv: TCanvas): TPoint;
begin
  if ChildCount > 0 then Measure := Child[0].Measure(cv)
  else Measure := inherited Measure(cv);
end;

procedure TModal.Arrange(const r: TRect; cv: TCanvas);
begin
  FBounds := r;
  if ChildCount > 0 then
    Child[0].Arrange(Rect(0, 0, RectW(r), RectH(r)), cv);
end;

procedure TModal.Dispatch(var e: TUIEvent);
var
  hit: TWidget;
begin
  case e.Kind of
    uiMouseDown:
      begin
        hit := HitTest(e.Pos);
        if (hit <> nil) and (hit <> Self) then begin
          FCapture := hit;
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
        hit := HitTest(e.Pos);
        while (hit <> nil) and (hit <> Self) do begin
          hit.OnMouseWheel(e);
          if e.Handled then break;
          hit := hit.Parent;
        end;
      end;
    uiKeyDown:
      if e.Key = UIKeyTab then
        FocusStep(e.Shift)
      else if (e.Key = UIKeyReturn) and (DefaultWidget <> nil) then
        FireButton(DefaultWidget)
      else if (e.Key = UIKeyEscape) and (CancelWidget <> nil) then
        FireButton(CancelWidget)
      else if FFocus <> nil then
        FFocus.OnKeyDown(e);
    uiTextInput:
      if FFocus <> nil then FFocus.OnTextInput(e);
  end;
end;

{ ---- TDialog ---- }

constructor TDialog.Create(ATheme: TTheme; const ATitle: String);
begin
  inherited Create(ATheme);
  FRoot := TBox.Create(Self, bdColumn);
  FRoot.Pad := PgPad;         { the standard spacing, shared with hand-built windows }
  FRoot.Gap := PgGap;
  FRoot.Align := baStretch;
  FDefault := nil;
  FCancel := nil;
  FTitle := nil;
  if ATitle <> '' then begin
    FTitle := TLabel.Create(FRoot, ATitle, 0, 0);
  end;
  FContent := TBox.Create(FRoot, bdColumn);
  FContent.Gap := PgGapSmall;
  FContent.Align := baStretch;
  FContent.Grow := 1;
  FButtons := TBox.Create(FRoot, bdRow);
  FButtons.Gap := PgButtonGap;
  FButtons.Pack := bpEnd;
end;

function TDialog.DefaultWidget: TWidget;
begin
  DefaultWidget := FDefault;
end;

function TDialog.CancelWidget: TWidget;
begin
  CancelWidget := FCancel;
end;

procedure TDialog.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawDialog(cv, AbsRect);
end;

function TDialog.AddButton(const caption: String; isDefault: Boolean;
  isCancel: Boolean): TButton;
var
  b: TButton;
begin
  b := TButton.Create(FButtons, caption, 0, 0, 72, 22);
  b.SetPreferred(72, 22);
  b.IsDefault := isDefault;
  if isDefault then FDefault := b;
  if isCancel then FCancel := b;
  AddButton := b;
end;

{ ---- TNotice ---- }

procedure NoticeOK(sender: TWidget);
var
  n: TNotice;
begin
  n := TNotice(sender.Data);
  if n.OnOK <> nil then n.OnOK(n);
  n.CloseModal;
end;

procedure NoticeCancel(sender: TWidget);
var
  n: TNotice;
begin
  n := TNotice(sender.Data);
  if n.OnCancel <> nil then n.OnCancel(n);
  n.CloseModal;
end;

constructor TNotice.Create(ATheme: TTheme; const ATitle, AMessage: String;
  withCancel: Boolean);
begin
  inherited Create(ATheme, ATitle);
  OnOK := nil;
  OnCancel := nil;
  FMsg := TLabel.Create(Content, AMessage, 0, 0);
  FCancelBtn := nil;
  if withCancel then
    FCancelBtn := AddButton('Cancel', False, True);
  FOK := AddButton('OK', True, False);
  FOK.Data := Self;
  FOK.OnClick := @NoticeOK;
  if FCancelBtn <> nil then begin
    FCancelBtn.Data := Self;
    FCancelBtn.OnClick := @NoticeCancel;
  end;
end;
end.
