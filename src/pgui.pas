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
  UIKeyReturn = 40;
  UIKeyEscape = 41;
  UIKeyTab    = 43;
  UIKeySpace  = 44;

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
begin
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

end.
