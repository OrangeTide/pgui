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
    right. Key is a scancode. Text holds a uiTextInput's characters. Set Handled
    to stop a wheel event bubbling. }
  TUIEvent = record
    Kind:    TUIEventKind;
    Pos:     TPoint;
    Button:  LongInt;
    Key:     LongInt;
    Wheel:   LongInt;
    Text:    String;
    Ctrl:    Boolean;
    Handled: Boolean;
  end;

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

{ ---- TWindow ---- }

constructor TWindow.Create(ATheme: TTheme; const ATitle: String;
  AFlags: TWindowFlags; w, h: LongInt);
begin
  inherited Create(nil);
  FTheme := ATheme;
  FTitle := ATitle;
  FFlags := AFlags;
  FActive := True;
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
          FFocus := hit;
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
      if FFocus <> nil then FFocus.OnKeyDown(e);
  end;
end;

end.
