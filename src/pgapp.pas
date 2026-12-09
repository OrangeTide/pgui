{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgapp;

{** The shell: the meta-window-manager that ties the widget tree to the host.

  TApp owns the application-wide set of top-level windows, runs one shared event
  pump across all of them, and binds each pgui TWindow to a real host window. It
  opens the host window, registers the chrome hit test so the OS performs
  drag-move and resize, translates host events into widget events and routes them
  to the right window, and repaints a window when it changes.

  It names only the abstract TWindowHost, not a backend, so the same shell drives
  the native SDL host and, later, the embedded host. A program creates a host and
  a theme, makes windows, fills their Content, and calls Run.

  In the native backend the OS window manager owns window geometry and stacking,
  so this layer is thin. The embedded backend will do the real stacking and
  focus work behind the same interface. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pghost, pgui, pgmenu;

type
  TApp = class;

  {** One managed top-level window: a pgui TWindow bound to a host window id.
    The app creates and frees these; a caller works with the TWindow. A window
    may carry a menu bar, which the app draws in the frame below the title bar
    and routes events to. }
  TAppWindow = class
  private
    FApp:     TApp;
    FId:      TPgWindowId;
    FWin:     TWindow;
    FDirty:   Boolean;
    FClosing: Boolean;
    FMenu:    TMenuBar;     { owned, or nil }
    FView:    TMenuView;    { owned, or nil }
    FMenuCap: Boolean;      { a menu gesture is in progress }
  public
    procedure Invalidate;
    property Id:  TPgWindowId read FId;
    property Win: TWindow read FWin;
  end;

  {** The application. Owns the windows and the event loop. }
  TApp = class
  private
    FHost:    TWindowHost;
    FTheme:   TTheme;
    FWindows: array of TAppWindow;
    FRunning: Boolean;
    FIdleMs:  LongInt;
    function Find(id: TPgWindowId): TAppWindow;
    function FindByWin(w: TWindow): TAppWindow;
    procedure HandleEvent(const e: TPgEvent);
    function MenuHandle(aw: TAppWindow; const ue: TUIEvent): Boolean;
    procedure PaintWindow(aw: TAppWindow);
    procedure ReapClosed;
    procedure DoClose(aw: TAppWindow);
  public
    constructor Create(host: TWindowHost; theme: TTheme);
    destructor Destroy; override;

    {** open a window and return its pgui TWindow; add content to its Content. }
    function NewWindow(const title: String; flags: TWindowFlags;
                       w, h: LongInt): TWindow;
    {** give a window a menu bar. The app takes ownership of the bar and draws
      it in the frame below the title bar (frame mode). A selected item is
      delivered to the window's OnCommand. }
    procedure SetMenu(w: TWindow; bar: TMenuBar);

    {** request a window close; it is freed after the current event drain. }
    procedure CloseWindow(w: TWindow);
    {** mark a window to repaint, e.g. after changing a widget outside an event. }
    procedure Invalidate(w: TWindow);
    {** run the shared event pump until no window remains or Quit is called. }
    procedure Run;
    procedure Quit;

    {** paint every window now, for a host that drives its own loop or a one-off
      capture. Run does this itself per frame. }
    procedure PaintAll;
    {** the host window id bound to a pgui window, or 0 if it is not managed. }
    function HostId(w: TWindow): TPgWindowId;

    function WindowCount: LongInt;
    property Theme: TTheme read FTheme;
    { idle sleep between polls, milliseconds; default 16. }
    property IdleMs: LongInt read FIdleMs write FIdleMs;
  end;

implementation

uses
  SysUtils;

{ ---- the chrome hit test, from theme geometry ----

  Registered per window with the TAppWindow as its user pointer. A plain function
  in this unit, so it reaches the window's flags and the app's theme. The title
  bar drags, the edges and corners resize, and the close and zoom boxes stay
  normal so their clicks reach the widget dispatch. }

function AppChromeHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
var
  aw: TAppWindow;
  th: TTheme;
  wc: TWindowChrome;
  m: LongInt;
begin
  AppChromeHit := phNormal;
  aw := TAppWindow(user);
  if (aw = nil) or (aw.FWin = nil) then exit;
  th := aw.FApp.FTheme;
  m := th.ResizeMargin;
  if (x < m) and (y < m) then AppChromeHit := phResizeTL
  else if (x >= w - m) and (y < m) then AppChromeHit := phResizeTR
  else if (x < m) and (y >= h - m) then AppChromeHit := phResizeBL
  else if (x >= w - m) and (y >= h - m) then AppChromeHit := phResizeBR
  else if y < m then AppChromeHit := phResizeT
  else if y >= h - m then AppChromeHit := phResizeB
  else if x < m then AppChromeHit := phResizeL
  else if x >= w - m then AppChromeHit := phResizeR
  else if y < th.TitleBarHeight then begin
    wc.W := w; wc.H := h; wc.Title := ''; wc.Flags := aw.FWin.Flags;
    wc.Active := True;
    if PtInRect(th.CloseBoxRect(wc), Pt(x, y)) or
       PtInRect(th.ZoomBoxRect(wc), Pt(x, y)) then
      AppChromeHit := phNormal
    else
      AppChromeHit := phDrag;
  end;
end;

{ the pgui window's close box routes here; the back-reference rides on the
  window's Data field. }
procedure AppWinCloseThunk(sender: TWidget);
var
  aw: TAppWindow;
begin
  if (sender = nil) or (sender.Data = nil) then exit;
  aw := TAppWindow(sender.Data);
  aw.FApp.DoClose(aw);
end;

{ ---- host event to widget event ---- }

function ToUI(const pe: TPgEvent; out ue: TUIEvent): Boolean;
begin
  FillChar(ue, SizeOf(ue), 0);
  ue.Text := '';
  ue.Pos := Pt(pe.X, pe.Y);
  ue.Button := pe.Button;
  ue.Wheel := pe.Wheel;
  ue.Key := pe.Key;
  ToUI := True;
  case pe.Kind of
    peMouseDown:  ue.Kind := uiMouseDown;
    peMouseUp:    ue.Kind := uiMouseUp;
    peMouseMove:  ue.Kind := uiMouseMove;
    peMouseWheel: ue.Kind := uiMouseWheel;
    peKeyDown:    ue.Kind := uiKeyDown;
    peKeyUp:      ue.Kind := uiKeyUp;
    peTextInput:  begin ue.Kind := uiTextInput; ue.Text := pe.Text; end;
  else
    ToUI := False;
  end;
end;

{ ---- TAppWindow ---- }

procedure TAppWindow.Invalidate;
begin
  FDirty := True;
end;

{ ---- TApp ---- }

constructor TApp.Create(host: TWindowHost; theme: TTheme);
begin
  inherited Create;
  FHost := host;
  FTheme := theme;
  FRunning := False;
  FIdleMs := 16;
end;

destructor TApp.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i] <> nil then begin
      FWindows[i].FView.Free;
      FWindows[i].FMenu.Free;
      FWindows[i].FWin.Free;
      FHost.CloseWindow(FWindows[i].FId);
      FWindows[i].Free;
    end;
  inherited Destroy;
end;

function TApp.Find(id: TPgWindowId): TAppWindow;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if (FWindows[i] <> nil) and (FWindows[i].FId = id) then exit(FWindows[i]);
  Find := nil;
end;

function TApp.FindByWin(w: TWindow): TAppWindow;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if (FWindows[i] <> nil) and (FWindows[i].FWin = w) then exit(FWindows[i]);
  FindByWin := nil;
end;

function TApp.WindowCount: LongInt;
var
  i, n: LongInt;
begin
  n := 0;
  for i := 0 to High(FWindows) do
    if (FWindows[i] <> nil) and (not FWindows[i].FClosing) then Inc(n);
  WindowCount := n;
end;

function TApp.NewWindow(const title: String; flags: TWindowFlags;
  w, h: LongInt): TWindow;
var
  aw: TAppWindow;
  id: TPgWindowId;
begin
  NewWindow := nil;
  id := FHost.OpenWindow(title, w, h);
  if id = 0 then exit;
  aw := TAppWindow.Create;
  aw.FApp := Self;
  aw.FId := id;
  aw.FWin := TWindow.Create(FTheme, title, flags, w, h);
  aw.FWin.Data := aw;                 { back-reference for the callbacks }
  aw.FWin.OnClose := @AppWinCloseThunk;
  aw.FDirty := True;
  FHost.SetHitTest(id, @AppChromeHit, aw);
  SetLength(FWindows, Length(FWindows) + 1);
  FWindows[High(FWindows)] := aw;
  NewWindow := aw.FWin;
end;

procedure TApp.DoClose(aw: TAppWindow);
begin
  if aw <> nil then aw.FClosing := True;   { reaped after the event drain }
end;

procedure TApp.CloseWindow(w: TWindow);
begin
  DoClose(FindByWin(w));
end;

procedure TApp.SetMenu(w: TWindow; bar: TMenuBar);
var
  aw: TAppWindow;
  cv: TCanvas;
begin
  aw := FindByWin(w);
  if aw = nil then exit;
  aw.FMenu.Free;
  aw.FView.Free;
  aw.FMenu := bar;
  aw.FView := TMenuView.Create(bar, FTheme);
  aw.FWin.MenuInset := FTheme.MenuBarHeight;     { frame mode: reserve the strip }
  { lay out and measure now, so a hit test works before the first paint }
  aw.FView.SetBounds(aw.FWin.MenuBarRect);
  cv := FHost.CanvasOf(aw.FId);
  if cv <> nil then aw.FView.Measure(cv);
  aw.FDirty := True;
end;

procedure TApp.Invalidate(w: TWindow);
var
  aw: TAppWindow;
begin
  aw := FindByWin(w);
  if aw <> nil then aw.FDirty := True;
end;

procedure TApp.PaintWindow(aw: TAppWindow);
var
  cv: TCanvas;
begin
  cv := FHost.CanvasOf(aw.FId);
  if cv = nil then exit;
  aw.FWin.Paint(cv, FTheme);
  if aw.FView <> nil then begin
    aw.FView.SetBounds(aw.FWin.MenuBarRect);
    aw.FView.Draw(cv);                 { the bar, and any dropped panel, on top }
  end;
  FHost.Present(aw.FId);
end;

procedure TApp.HandleEvent(const e: TPgEvent);
var
  aw: TAppWindow;
  ue: TUIEvent;
begin
  if e.Kind = peQuit then begin
    FRunning := False;
    exit;
  end;
  aw := Find(e.Window);
  if aw = nil then exit;
  case e.Kind of
    peWindowClose:
      DoClose(aw);
    peWindowResized:
      begin aw.FWin.Resize(e.W, e.H); aw.FDirty := True; end;
    peWindowExpose:
      aw.FDirty := True;
    peWindowFocus:
      begin aw.FWin.Active := True; aw.FDirty := True; end;
    peWindowBlur:
      begin aw.FWin.Active := False; aw.FDirty := True; end;
  else
    if ToUI(e, ue) then begin
      { the menu bar sees mouse events first; if it consumes one, the content
        tree does not. }
      if (aw.FView <> nil) and MenuHandle(aw, ue) then
        aw.FDirty := True
      else begin
        aw.FWin.Dispatch(ue);
        aw.FDirty := True;
      end;
    end;
  end;
end;

{ Route one event to a window's menu bar, returning True when the menu consumed
  it. A press on the bar or an open menu starts a gesture that captures the
  following moves and the release, mirroring press-drag-release and click. A
  selected command goes to the window's OnCommand. }
function TApp.MenuHandle(aw: TAppWindow; const ue: TUIEvent): Boolean;
var
  act: TMenuAction;

  procedure Deliver(cmd: LongInt);
  begin
    if Assigned(aw.FWin.OnCommand) then aw.FWin.OnCommand(aw.FWin, cmd);
  end;

begin
  MenuHandle := False;
  case ue.Kind of
    uiMouseDown:
      begin
        act := aw.FView.MouseDown(ue.Pos.X, ue.Pos.Y);
        if act <> maNone then begin
          aw.FMenuCap := True;
          if act = maCommand then Deliver(aw.FView.LastCommand);
          MenuHandle := True;
        end;
      end;
    uiMouseMove:
      if aw.FMenuCap then begin
        aw.FView.MouseMove(ue.Pos.X, ue.Pos.Y);
        MenuHandle := True;
      end;
    uiMouseUp:
      if aw.FMenuCap then begin
        act := aw.FView.MouseUp(ue.Pos.X, ue.Pos.Y);
        if act = maCommand then Deliver(aw.FView.LastCommand);
        if not aw.FView.IsOpen then aw.FMenuCap := False;
        MenuHandle := True;
      end;
  end;
end;

procedure TApp.ReapClosed;
var
  i, j: LongInt;
begin
  i := 0;
  while i <= High(FWindows) do
    if (FWindows[i] <> nil) and FWindows[i].FClosing then begin
      FWindows[i].FView.Free;
      FWindows[i].FMenu.Free;
      FWindows[i].FWin.Free;
      FHost.CloseWindow(FWindows[i].FId);
      FWindows[i].Free;
      for j := i to High(FWindows) - 1 do
        FWindows[j] := FWindows[j + 1];
      SetLength(FWindows, Length(FWindows) - 1);
    end else
      Inc(i);
end;

procedure TApp.Run;
var
  i: LongInt;
  e: TPgEvent;
begin
  FRunning := True;
  while FRunning and (WindowCount > 0) do begin
    while FHost.PollEvent(e) do HandleEvent(e);
    ReapClosed;
    for i := 0 to High(FWindows) do
      if FWindows[i].FDirty then begin
        PaintWindow(FWindows[i]);
        FWindows[i].FDirty := False;
      end;
    Sleep(FIdleMs);
  end;
end;

procedure TApp.Quit;
begin
  FRunning := False;
end;

procedure TApp.PaintAll;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if (FWindows[i] <> nil) and (not FWindows[i].FClosing) then begin
      PaintWindow(FWindows[i]);
      FWindows[i].FDirty := False;
    end;
end;

function TApp.HostId(w: TWindow): TPgWindowId;
var
  aw: TAppWindow;
begin
  aw := FindByWin(w);
  if aw <> nil then HostId := aw.FId else HostId := 0;
end;

end.
