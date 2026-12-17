{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgcontainer;

{** Container and chooser widgets: the combo box, the tab bar and tab view, and
  the split pane. The combo drops a popup menu, so this rests on pgwindow. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgwidget, pgcontrols, pgwindow;

type
  {** A combo box: a closed box showing the current item that drops a floating
    list when clicked. The list is a popup menu of the items; choosing one, or
    the arrow keys while closed, changes the selection and fires OnChange. }
  TCombo = class(TWidget)
  private
    FTheme:    TTheme;
    FItems:    array of String;
    FSelected: LongInt;
    FPopup:    TPopupMenu;
    procedure OpenList;
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
    destructor Destroy; override;
    procedure AddItem(const s: String);
    function Count: LongInt;
    function ItemText(i: LongInt): String;
    procedure SetSelected(v: LongInt);
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;
  {** A strip of folder tabs, one active. A click or the Left and Right keys move
    the active tab and fire OnChange. }
  TTabBar = class(TWidget)
  private
    FTheme:    TTheme;
    FItems:    array of String;
    FSelected: LongInt;
    FTabX:     array of LongInt;   { left x of each tab, from the bar left }
    procedure Relayout(cv: TCanvas);
    procedure SetSelected(v: LongInt);
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t: LongInt);
    procedure AddTab(const s: String);
    function Count: LongInt;
    function TabText(i: LongInt): String;
    function AcceptsFocus: Boolean; override;
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;

  {** A tab view: a tab bar over a stack of overlapping panes, one shown at a
    time. AddPane adds a tab and returns the pane, a column box to fill; choosing
    a tab shows that pane and hides the rest. }
  TTabView = class(TWidget)
  private
    FTheme:    TTheme;
    FBar:      TTabBar;
    FPanes:    array of TBox;
    FSelected: LongInt;
    procedure Sync;
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    function AddPane(const caption: String): TBox;
    function Count: LongInt;
    procedure SetSelected(v: LongInt);
    procedure Arrange(const r: TRect; cv: TCanvas); override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;

  {** Two panes with a draggable sash between them, side by side or stacked. The
    sash keeps its ratio across a resize; dragging it moves the split, bounded so
    neither pane falls below MinSize. Fill PaneA and PaneB, each a column box. }
  TSplit = class(TWidget)
  private
    FTheme:    TTheme;
    FDir:      TSplitDir;
    FPaneA:    TBox;
    FPaneB:    TBox;
    FRatio:    LongInt;      { first pane's share in thousandths, 0..1000 }
    FSashW:    LongInt;
    FMinSize:  LongInt;
    FDragging: Boolean;
    FSashRect: TRect;        { self-local, cached for hit testing }
    procedure SetRatio(v: LongInt);
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; ADir: TSplitDir);
    procedure Arrange(const r: TRect; cv: TCanvas); override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    property PaneA: TBox read FPaneA;
    property PaneB: TBox read FPaneB;
    { the first pane's share, in thousandths (500 is an even split). }
    property Ratio: LongInt read FRatio write SetRatio;
    property SashSize: LongInt read FSashW write FSashW;
    property MinSize:  LongInt read FMinSize write FMinSize;
  end;

implementation

uses
  SysUtils;

{ ---- TCombo ---- }

const
  ComboArrowW = 18;

procedure ComboCommand(sender: TWidget; command: LongInt);
var
  c: TCombo;
begin
  { sender is the popup; its Data back-reference is the combo that opened it }
  c := TCombo(sender.Data);
  if c <> nil then c.SetSelected(command);
end;

constructor TCombo.Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FSelected := -1;
  FPopup := nil;
  SetBounds(l, t, l + w, t + h);
  FMinH := h;
end;

destructor TCombo.Destroy;
begin
  FPopup.Free;
  inherited Destroy;
end;

procedure TCombo.AddItem(const s: String);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := s;
  if FSelected < 0 then FSelected := 0;
end;

function TCombo.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TCombo.ItemText(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemText := FItems[i] else ItemText := '';
end;

procedure TCombo.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FItems) then v := High(FItems);
  if v <> FSelected then begin
    FSelected := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

function TCombo.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TCombo.OpenList;
var
  i: LongInt;
  ar: TRect;
  w: TWidget;
begin
  w := Root;
  if not (w is TWindow) then exit;
  FPopup.Free;
  FPopup := TPopupMenu.Create(FTheme);
  FPopup.Data := Self;
  FPopup.OnCommand := @ComboCommand;
  for i := 0 to High(FItems) do FPopup.AddItem(FItems[i], i);
  ar := AbsRect;
  FPopup.ShowAt(TWindow(w), ar.Left, ar.Bottom);
end;

procedure TCombo.Draw(cv: TCanvas; theme: TTheme);
var
  r, br: TRect;
  s: String;
begin
  r := AbsRect;
  theme.DrawField(cv, r, FEnabled and IsFocused);
  br := Rect(r.Right - ComboArrowW, r.Top, r.Right, r.Bottom);
  theme.DrawDropArrow(cv, br);
  if (FSelected >= 0) and (FSelected <= High(FItems)) then s := FItems[FSelected] else s := '';
  cv.DrawText(r.Left + 5, r.Top + (RectH(r) - cv.TextHeight) div 2, s, theme.TextInk);
end;

procedure TCombo.OnMouseDown(var e: TUIEvent);
begin
  if FEnabled then OpenList;
end;

procedure TCombo.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowUp:   begin SetSelected(FSelected - 1); e.Handled := True; end;
    UIKeyArrowDown: begin SetSelected(FSelected + 1); e.Handled := True; end;
    UIKeyReturn, UIKeySpace: begin OpenList; e.Handled := True; end;
  end;
end;

{ ---- TTabBar / TTabView ---- }

const
  TabH   = 22;   { the tab strip height }
  TabPad = 14;   { horizontal padding inside a tab }

constructor TTabBar.Create(AParent: TWidget; ATheme: TTheme; l, t: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FSelected := -1;
  SetBounds(l, t, l + 100, t + TabH);
  FMinH := TabH;
end;

procedure TTabBar.AddTab(const s: String);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := s;
  if FSelected < 0 then FSelected := 0;
end;

function TTabBar.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TTabBar.TabText(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then TabText := FItems[i] else TabText := '';
end;

function TTabBar.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TTabBar.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FItems) then v := High(FItems);
  if v <> FSelected then begin
    FSelected := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

procedure TTabBar.Relayout(cv: TCanvas);
var
  i, x: LongInt;
begin
  SetLength(FTabX, Length(FItems) + 1);
  x := 0;
  for i := 0 to High(FItems) do begin
    FTabX[i] := x;
    x := x + cv.TextWidth(FItems[i]) + TabPad * 2;
  end;
  FTabX[Length(FItems)] := x;
end;

function TTabBar.Measure(cv: TCanvas): TPoint;
begin
  Relayout(cv);
  if Length(FTabX) = 0 then Measure := Pt(0, TabH)
  else Measure := Pt(FTabX[High(FTabX)], TabH);
end;

procedure TTabBar.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
  i: LongInt;
begin
  Relayout(cv);
  r := AbsRect;
  for i := 0 to High(FItems) do
    theme.DrawTab(cv, Rect(r.Left + FTabX[i], r.Top, r.Left + FTabX[i + 1], r.Top + TabH),
                  FItems[i], i = FSelected);
  if FEnabled and IsFocused then theme.DrawFocusRing(cv, r);
end;

procedure TTabBar.OnMouseDown(var e: TUIEvent);
var
  x, i: LongInt;
begin
  if not FEnabled then exit;
  x := e.Pos.X - AbsRect.Left;
  for i := 0 to High(FItems) do
    if (x >= FTabX[i]) and (x < FTabX[i + 1]) then begin
      SetSelected(i);
      exit;
    end;
end;

procedure TTabBar.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowLeft:  begin SetSelected(FSelected - 1); e.Handled := True; end;
    UIKeyArrowRight: begin SetSelected(FSelected + 1); e.Handled := True; end;
  end;
end;

procedure TabBarChanged(sender: TWidget);
var
  tv: TTabView;
begin
  tv := TTabView(sender.Data);
  if tv <> nil then tv.SetSelected(TTabBar(sender).Selected);
end;

constructor TTabView.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FSelected := -1;
  FBar := TTabBar.Create(Self, ATheme, 0, 0);
  FBar.Data := Self;
  FBar.OnChange := @TabBarChanged;
end;

function TTabView.AddPane(const caption: String): TBox;
var
  pane: TBox;
begin
  FBar.AddTab(caption);
  pane := TBox.Create(Self, bdColumn);
  SetLength(FPanes, Length(FPanes) + 1);
  FPanes[High(FPanes)] := pane;
  if FSelected < 0 then FSelected := 0;
  Sync;
  AddPane := pane;
end;

function TTabView.Count: LongInt;
begin
  Count := Length(FPanes);
end;

procedure TTabView.Sync;
var
  i: LongInt;
begin
  for i := 0 to High(FPanes) do FPanes[i].Visible := (i = FSelected);
end;

procedure TTabView.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FPanes) then v := High(FPanes);
  if v <> FSelected then begin
    FSelected := v;
    Sync;
    FBar.Selected := v;   { already v after a bar click, so this does not loop }
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

procedure TTabView.Arrange(const r: TRect; cv: TCanvas);
var
  i: LongInt;
begin
  FBounds := r;
  FBar.Arrange(Rect(0, 0, RectW(r), TabH), cv);
  for i := 0 to High(FPanes) do
    FPanes[i].Arrange(Rect(0, TabH - 1, RectW(r), RectH(r)), cv);
end;

procedure TTabView.Draw(cv: TCanvas; theme: TTheme);
var
  r, cr: TRect;
begin
  r := AbsRect;
  cr := Rect(r.Left, r.Top + TabH - 1, r.Right, r.Bottom);
  cv.FillRect(cr, clWhite);
  cv.FrameRect(cr, clBlack);
end;

{ ---- TSplit ---- }

constructor TSplit.Create(AParent: TWidget; ATheme: TTheme; ADir: TSplitDir);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FDir := ADir;
  FRatio := 500;
  FSashW := 6;
  FMinSize := 32;
  FDragging := False;
  FPaneA := TBox.Create(Self, bdColumn);
  FPaneB := TBox.Create(Self, bdColumn);
end;

procedure TSplit.SetRatio(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > 1000 then v := 1000;
  if v <> FRatio then begin
    FRatio := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

procedure TSplit.Arrange(const r: TRect; cv: TCanvas);
var
  avail, a: LongInt;
begin
  FBounds := r;
  if FDir = spLeftRight then begin
    avail := RectW(r) - FSashW;
    a := avail * FRatio div 1000;
    if a < FMinSize then a := FMinSize;
    if a > avail - FMinSize then a := avail - FMinSize;
    if a < 0 then a := 0;
    FPaneA.Arrange(Rect(0, 0, a, RectH(r)), cv);
    FSashRect := Rect(a, 0, a + FSashW, RectH(r));
    FPaneB.Arrange(Rect(a + FSashW, 0, RectW(r), RectH(r)), cv);
  end else begin
    avail := RectH(r) - FSashW;
    a := avail * FRatio div 1000;
    if a < FMinSize then a := FMinSize;
    if a > avail - FMinSize then a := avail - FMinSize;
    if a < 0 then a := 0;
    FPaneA.Arrange(Rect(0, 0, RectW(r), a), cv);
    FSashRect := Rect(0, a, RectW(r), a + FSashW);
    FPaneB.Arrange(Rect(0, a + FSashW, RectW(r), RectH(r)), cv);
  end;
end;

procedure TSplit.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
begin
  r := AbsRect;
  theme.DrawSash(cv, Rect(r.Left + FSashRect.Left, r.Top + FSashRect.Top,
                          r.Left + FSashRect.Right, r.Top + FSashRect.Bottom));
end;

procedure TSplit.OnMouseDown(var e: TUIEvent);
var
  r, sash: TRect;
begin
  r := AbsRect;
  sash := Rect(r.Left + FSashRect.Left, r.Top + FSashRect.Top,
               r.Left + FSashRect.Right, r.Top + FSashRect.Bottom);
  if PtInRect(sash, e.Pos) then FDragging := True;
end;

procedure TSplit.OnMouseMove(var e: TUIEvent);
var
  avail, a: LongInt;
begin
  if not FDragging then exit;
  if FDir = spLeftRight then begin
    avail := RectW(AbsRect) - FSashW;
    a := e.Pos.X - AbsRect.Left - FSashW div 2;
  end else begin
    avail := RectH(AbsRect) - FSashW;
    a := e.Pos.Y - AbsRect.Top - FSashW div 2;
  end;
  if avail > 0 then SetRatio(a * 1000 div avail);
end;

procedure TSplit.OnMouseUp(var e: TUIEvent);
begin
  FDragging := False;
end;

end.
