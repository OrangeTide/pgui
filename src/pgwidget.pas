{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgwidget;

{** The widget base, with the shared event, callback, enum, and constant types.

  Split out of the former pgui monolith. The pgui unit re-exports every name
  here, so a program that uses pgui sees them unchanged. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme;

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
  UIKeyA          = 4;    { letter scancodes, for the Ctrl editing shortcuts }
  UIKeyC          = 6;
  UIKeyV          = 25;
  UIKeyX          = 27;
  UIKeyY          = 28;
  UIKeyZ          = 29;
  UIKeyReturn     = 40;
  UIKeyEscape     = 41;
  UIKeyBackspace  = 42;
  UIKeyTab        = 43;
  UIKeySpace      = 44;
  UIKeyHome       = 74;
  UIKeyDelete     = 76;   { forward delete }
  UIKeyEnd        = 77;
  UIKeyArrowRight = 79;
  UIKeyArrowLeft  = 80;
  UIKeyArrowDown  = 81;
  UIKeyArrowUp    = 82;

  UIKey1          = 30;   { the digit-row scancodes 1..9 then 0 }
  UIKey9          = 38;
  UIKey0          = 39;

  { Standard layout spacing, so a hand-built window reads the same as the
    dialogs instead of every caller inventing its own numbers. A window's
    content is a column box with Pad = PgPad and Gap = PgGap; a button row
    uses PgButtonGap; closely related rows inside a group use PgGapSmall.
    Pair these with TWindow.FitContent to size the window to its content, and
    the outer padding holds for any content. }
  PgPad       = 16;   { inset from a window or dialog frame to its content }
  PgGap       = 12;   { gap between stacked content groups }
  PgGapSmall  = 8;    { tighter gap, between closely related rows }
  PgButtonGap = 10;   { gap between the buttons in a button row }

type

  TWidget = class;

  {** A click or value-change callback. A plain procedure so a test can pass a
    global; a method wrapper covers the object case. }
  TNotifyProc = procedure(sender: TWidget);

  {** A menu command, delivered to the window whose menu fired it. }
  TMenuCommandProc = procedure(sender: TWidget; command: LongInt);

  {** A box lays its children along one axis: a left-to-right row, or a
    top-to-bottom column. }
  TBoxDir = (bdRow, bdColumn);

  {** Where a box places the children as a group along its main axis when they
    do not fill it and none of them grows. }
  TBoxPack = (bpStart, bpCenter, bpEnd);

  {** How a box sizes and places each child across its minor axis. baStretch
    fills the minor axis; the others keep the child's preferred minor size and
    pin it to the start, the centre, or the end. }
  TBoxAlign = (baStart, baCenter, baEnd, baStretch);

  {** The axis a scrollbar runs along. }
  TScrollOrient = (soVert, soHoriz);

  {** How a split divides its area: two panes side by side, or stacked. }
  TSplitDir = (spLeftRight, spTopBottom);

  {** How a table column aligns its cell text. }
  TColAlign = (caLeft, caRight, caCenter);

  {** The base widget: ownership, bounds, hit testing, painting, and events. }
  TWidget = class
  protected
    FParent:   TWidget;
    FChildren: array of TWidget;
    FBounds:   TRect;       { parent-relative }
    FVisible:  Boolean;
    FEnabled:  Boolean;
    FMinW:     LongInt;     { preferred width, 0 means use the current bounds }
    FMinH:     LongInt;     { preferred height, 0 means use the current bounds }
    FGrow:     LongInt;     { share of a box's leftover main-axis space, 0 none }
    FAlignFill: Boolean;    { fill the parent's box rather than keep own bounds }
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

    {** the widget's preferred size for layout. The base reports the explicit
      preferred size, or the current bounds size where that is unset. A box and
      a text-measuring widget override it. }
    function Measure(cv: TCanvas): TPoint; virtual;
    {** place the widget into the parent-relative rect r and lay out its
      children. The base takes r and leaves each child where it sits (absolute
      placement), except a child marked AlignFill, which it stretches to fill.
      A layout container like a box overrides this to position its children. }
    procedure Arrange(const r: TRect; cv: TCanvas); virtual;
    {** set the preferred size a box reads through Measure. Zero on an axis
      falls back to the current bounds extent on that axis. }
    procedure SetPreferred(w, h: LongInt);

    procedure Paint(cv: TCanvas; theme: TTheme); virtual;  { self then children }
    procedure Draw(cv: TCanvas; theme: TTheme); virtual;   { self only; default none }

    procedure OnMouseDown(var e: TUIEvent); virtual;
    procedure OnMouseUp(var e: TUIEvent); virtual;
    procedure OnMouseMove(var e: TUIEvent); virtual;
    procedure OnMouseWheel(var e: TUIEvent); virtual;
    procedure OnKeyDown(var e: TUIEvent); virtual;
    {** typed characters, from a uiTextInput. The window routes it to the focus. }
    procedure OnTextInput(var e: TUIEvent); virtual;

    procedure SetBounds(l, t, r, b: LongInt);
    property Bounds:  TRect   read FBounds;
    property Visible: Boolean read FVisible write FVisible;
    property Enabled: Boolean read FEnabled write FEnabled;
    property Parent:  TWidget read FParent;
    { preferred size a box reads; read-only, set through SetPreferred. }
    property MinW: LongInt read FMinW;
    property MinH: LongInt read FMinH;
    { share of a box's leftover main-axis space; 0 keeps the preferred size. }
    property Grow: LongInt read FGrow write FGrow;
    { fill the parent's box on both axes rather than keep the set bounds: a box
      stretches the child across its cross axis whatever the box's own Align, and
      hands it a share of the leftover main-axis space as if it grew. }
    property AlignFill: Boolean read FAlignFill write FAlignFill;
  end;

implementation

uses
  pgwindow;   { TWidget.IsFocused asks the root window/modal who has focus }

{ ---- TWidget ---- }

constructor TWidget.Create(AParent: TWidget);
begin
  inherited Create;
  FVisible := True;
  FEnabled := True;
  FBounds := Rect(0, 0, 0, 0);
  FMinW := 0;
  FMinH := 0;
  FGrow := 0;
  FAlignFill := False;
  FParent := AParent;
  if AParent <> nil then AParent.AddChild(Self);
end;

destructor TWidget.Destroy;
var
  i: LongInt;
  r: TWidget;
  kids: array of TWidget;
begin
  { if this widget held the root window's or modal's keyboard focus or mouse
    capture, clear those references so a later event does not dereference freed
    memory. Each widget runs this, so a whole subtree is covered. }
  r := Root;
  if r is TWindow then TWindow(r).ForgetWidget(Self)
  else if r is TModal then TModal(r).ForgetWidget(Self);
  { Free the children first, while the parent chain is still whole, so each one
    can reach the root for its own focus and capture cleanup. Move them aside and
    clear the list before the loop: a child detaches from us as it dies, and that
    must not resize a list we are walking. }
  kids := FChildren;
  FChildren := nil;
  for i := 0 to High(kids) do
    kids[i].Free;
  { Detach from the parent, so freeing a widget directly (not through the
    parent's RemoveChild) does not leave the parent holding a dangling pointer to
    free a second time. When the parent is the one freeing us, it has already
    cleared its own list, so this call is a harmless no-op. }
  if FParent <> nil then begin
    FParent.RemoveChild(Self);
    FParent := nil;
  end;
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

procedure TWidget.SetPreferred(w, h: LongInt);
begin
  FMinW := w;
  FMinH := h;
end;

function TWidget.Measure(cv: TCanvas): TPoint;
var
  mw, mh: LongInt;
begin
  mw := FMinW;
  if mw = 0 then mw := RectW(FBounds);
  mh := FMinH;
  if mh = 0 then mh := RectH(FBounds);
  Measure := Pt(mw, mh);
end;

procedure TWidget.Arrange(const r: TRect; cv: TCanvas);
var
  i: LongInt;
  cr: TRect;
begin
  { base placement is absolute: take our rect, then let each child keep its own
    bounds, or fill our local box when it asks to. Recurse so a nested layout
    container arranges its own children. }
  FBounds := r;
  for i := 0 to High(FChildren) do begin
    if not FChildren[i].Visible then continue;
    if FChildren[i].AlignFill then
      cr := Rect(0, 0, RectW(r), RectH(r))
    else
      cr := FChildren[i].FBounds;
    FChildren[i].Arrange(cr, cv);
  end;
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
  if r is TWindow then
    IsFocused := TWindow(r).FocusVisible and (TWindow(r).Focus = Self)
  else if r is TModal then
    IsFocused := TModal(r).Focus = Self
  else
    IsFocused := False;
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
procedure TWidget.OnTextInput(var e: TUIEvent); begin end;

end.
