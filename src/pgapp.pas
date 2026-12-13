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
  {** Where a window's menu bar is drawn. mmFrame puts a bar inside each window,
    below its title bar. mmTop puts one shared bar in a strip pinned to the top
    of the screen, reflecting the active window's menus, in the classic Mac way.
    Set the mode before the first SetMenu. }
  TMenuMode = (mmFrame, mmTop);

  TApp = class;

  {** One managed top-level window: a pgui TWindow bound to a host window id.
    The app creates and frees these; a caller works with the TWindow. A window
    may carry a menu bar. In frame mode the app draws it below the title bar and
    routes its events; in top mode the bar is shown in the shared strip instead,
    so FView stays nil. }
  TAppWindow = class
  private
    FApp:     TApp;
    FId:      TPgWindowId;
    FWin:     TWindow;
    FDirty:   Boolean;
    FClosing: Boolean;
    FMenu:    TMenuBar;     { owned, or nil }
    FView:    TMenuView;    { owned, or nil; frame mode only }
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
    FMenuMode: TMenuMode;
    FDefaultMenu: TMenuBar;   { owned; a window with no menu of its own uses it }
    FStripId:  TPgWindowId;   { the shared top strip, or 0; top mode only }
    FStripView: TMenuView;    { owned; follows the active window's bar }
    FStripCap: Boolean;       { a menu gesture is in progress on the strip }
    FStripDirty: Boolean;
    FStripW:   LongInt;       { the strip's width }
    FActive:   TAppWindow;    { whose menu the strip shows, or nil }
    FMenuFocusWin: TAppWindow; { whose menu bar holds the app keyboard focus, or
                                 nil when focus is on a window's widgets }
    function Find(id: TPgWindowId): TAppWindow;
    function FindByWin(w: TWindow): TAppWindow;
    procedure HandleEvent(const e: TPgEvent);
    function MenuHandle(aw: TAppWindow; const ue: TUIEvent): Boolean;
    procedure PaintWindow(aw: TAppWindow);
    procedure ReapClosed;
    procedure DoClose(aw: TAppWindow);
    procedure EnsureStrip;
    procedure SetActiveMenu(aw: TAppWindow);
    procedure FitStrip;
    function StripHandle(const ue: TUIEvent): Boolean;
    function MapMenuKey(scancode: LongInt): TMenuKey;
    function MenuKeyDown(scancode: LongInt): Boolean;
    function FrameMenuKey(aw: TAppWindow; scancode: LongInt): Boolean;
    procedure SyncMenuFocus(aw: TAppWindow; menuActive: Boolean);
    procedure PaintStrip;
    function UseNativeMenu: Boolean;
    function EffBar(aw: TAppWindow): TMenuBar;
    procedure ApplyWindowMenu(aw: TAppWindow);
    procedure SetDefaultMenu(bar: TMenuBar);
  public
    constructor Create(host: TWindowHost; theme: TTheme);
    destructor Destroy; override;

    {** open a window and return its pgui TWindow; add content to its Content. }
    function NewWindow(const title: String; flags: TWindowFlags;
                       w, h: LongInt): TWindow;
    {** give a window a menu bar. The app takes ownership of the bar. In frame
      mode it draws below the window's title bar; in top mode it appears in the
      shared strip while the window is active. A selected item is delivered to
      the window's OnCommand either way. }
    procedure SetMenu(w: TWindow; bar: TMenuBar);

    {** request a window close; it is freed after the current event drain. }
    procedure CloseWindow(w: TWindow);
    {** mark a window to repaint, e.g. after changing a widget outside an event. }
    procedure Invalidate(w: TWindow);
    {** run the shared event pump until no window remains or Quit is called. }
    procedure Run;
    {** drain the pending events once and repaint what changed, without looping.
      For a host that drives its own loop, or a one-off capture that needs queued
      events delivered before the shot. Run does this each frame. }
    procedure Pump;
    procedure Quit;

    {** paint every window now, for a host that drives its own loop or a one-off
      capture. Run does this itself per frame. }
    procedure PaintAll;
    {** the host window id bound to a pgui window, or 0 if it is not managed. }
    function HostId(w: TWindow): TPgWindowId;
    {** the top strip's host window id in top mode, or 0 when there is none. }
    function MenuStripId: TPgWindowId;

    function WindowCount: LongInt;
    property Theme: TTheme read FTheme;
    { idle sleep between polls, milliseconds; default 16. }
    property IdleMs: LongInt read FIdleMs write FIdleMs;
    { where menu bars are drawn; set before the first SetMenu. Default mmFrame. }
    property MenuMode: TMenuMode read FMenuMode write FMenuMode;
    { True when the menu bar is the OS one (top mode with a native-menu unit
      linked, pgmenumac on macOS), so PGUI draws no strip of its own. An app can
      read it to skip menu UI the system already provides. }
    property NativeMenuBar: Boolean read UseNativeMenu;
    { A fallback menu bar for every window that has not set its own, so a new
      window is never menu-less (useful in a multi-window app, where the menu in
      top mode follows the active window). Set it once; the app owns the commands
      it carries, delivered to whichever window is active through its OnCommand.
      TApp owns the bar and frees it. Assign nil to drop it. }
    property DefaultMenu: TMenuBar read FDefaultMenu write SetDefaultMenu;
    { the top strip's width in pixels; set before the first top-mode SetMenu.
      One window has no screen-width query, so the strip is this wide and pinned
      to the top-left, the single-window stand-in for a full-width bar. }
    property StripWidth: LongInt read FStripW write FStripW;
  end;

{** The menu-bar mode a platform prefers when the setting is auto: top on macOS
  and on a Linux desktop that advertises a global menu (the DBus app-menu
  registrar), frame elsewhere, including Windows. This only picks the mode; the
  macOS system-bar and the Linux global-menu export stay non-goals, so top still
  draws PGUI's own bar. }
function PgAutoMenuMode: TMenuMode;

{** Resolve a menubar config value to a mode: frame and top map directly, and
  auto, an empty string, or anything else go through PgAutoMenuMode. Read the
  value with the per-app fallback through TPgConfig.GetApp, so a program sets the
  mode in one line without reimplementing the auto rule:

    app.MenuMode := PgMenuMode(cfg.GetApp(PgAppName, 'menubar', 'auto')); }
function PgMenuMode(const setting: String): TMenuMode;

var
  {** Native menu-bar seam. A platform unit (pgmenumac on macOS) sets these so
    the active window's menu bar goes to the OS menu bar instead of PGUI's own
    drawn strip. When PgNativeMenuSetHook is assigned and the app is in top mode,
    TApp installs the native bar on each active-window change and never opens or
    draws its strip; it drains PgNativeMenuPollHook each frame and delivers the
    commands to the active window, mapping PgMenuQuitCommand to Quit. Both nil by
    default, so nothing changes until the platform unit is linked. }
  PgNativeMenuSetHook: procedure(bar: TMenuBar; const appName: String) = nil;
  PgNativeMenuPollHook: function(out cmd: LongInt): Boolean = nil;

implementation

uses
  SysUtils, pgconfig{$IFDEF UNIX}, Unix{$ENDIF};

{ ---- menu-bar mode resolution ---- }

{$IF defined(UNIX) and not defined(DARWIN)}
{ True when a Linux session bus has an owner for the DBus app-menu registrar, the
  service a global-menu panel registers. Asked through gdbus, so no DBus binding is
  needed; absent gdbus or no owner reads as no global menu. }
function LinuxGlobalMenu: Boolean;
var
  f: Text;
  line, cmd: String;
begin
  LinuxGlobalMenu := False;
  cmd := 'gdbus call --session --dest org.freedesktop.DBus ' +
         '--object-path /org/freedesktop/DBus ' +
         '--method org.freedesktop.DBus.NameHasOwner ' +
         'com.canonical.AppMenu.Registrar 2>/dev/null';
  line := '';
  { POpen forks; flush first so the child does not inherit and reprint our own
    buffered stdout when it exits. }
  Flush(Output);
  try
    POpen(f, cmd, 'r');
    if not Eof(f) then ReadLn(f, line);
    PClose(f);
  except
    Exit;
  end;
  LinuxGlobalMenu := Pos('true', LowerCase(line)) > 0;
end;
{$ENDIF}

function PgAutoMenuMode: TMenuMode;
begin
{$IFDEF DARWIN}
  PgAutoMenuMode := mmTop;      { the Mac menu bar sits at the top }
{$ELSE}
  {$IFDEF UNIX}
  if LinuxGlobalMenu then PgAutoMenuMode := mmTop else PgAutoMenuMode := mmFrame;
  {$ELSE}
  PgAutoMenuMode := mmFrame;    { Windows and the rest }
  {$ENDIF}
{$ENDIF}
end;

function PgMenuMode(const setting: String): TMenuMode;
var
  s: String;
begin
  s := LowerCase(Trim(setting));
  if s = 'frame' then
    PgMenuMode := mmFrame
  else if s = 'top' then
    PgMenuMode := mmTop
  else
    PgMenuMode := PgAutoMenuMode;   { auto, empty, or unknown }
end;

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
      AppChromeHit := phNormal     { close and zoom reach the widget dispatch }
    else if PtInRect(th.IconifyBoxRect(wc), Pt(x, y)) then
      AppChromeHit := phIconify    { iconify is a window-manager op }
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
  ue.Shift := pe.Shift;
  ue.Ctrl := pe.Ctrl;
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
  FMenuMode := mmFrame;
  FDefaultMenu := nil;
  FStripId := 0;
  FStripView := nil;
  FStripCap := False;
  FStripDirty := False;
  FStripW := 640;
  FActive := nil;
  FMenuFocusWin := nil;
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
  FStripView.Free;
  FDefaultMenu.Free;
  if FStripId <> 0 then FHost.CloseWindow(FStripId);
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
  { a new window with no menu of its own shows the app default, if one is set }
  if FDefaultMenu <> nil then ApplyWindowMenu(aw);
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

{ A window's effective bar: its own, or the app default when it set none. }
function TApp.EffBar(aw: TAppWindow): TMenuBar;
begin
  if (aw <> nil) and (aw.FMenu <> nil) then EffBar := aw.FMenu
  else EffBar := FDefaultMenu;
end;

{ Make a window's presentation match its effective bar. In top mode the bar lives
  in the shared strip or the OS bar, so this just refreshes the active window's
  strip; in frame mode it builds the window's own bar view and reserves the inset,
  or clears the inset when there is no bar at all. }
procedure TApp.ApplyWindowMenu(aw: TAppWindow);
var
  bar: TMenuBar;
  cv: TCanvas;
begin
  bar := EffBar(aw);
  aw.FView.Free;
  aw.FView := nil;
  if FMenuMode = mmTop then begin
    aw.FWin.MenuInset := 0;        { the bar lives in the strip or the OS bar }
    EnsureStrip;
    { show it now if this is the active window, or if none is active yet. }
    if (FActive = nil) or (FActive = aw) then SetActiveMenu(aw);
  end else if bar <> nil then begin
    aw.FView := TMenuView.Create(bar, FTheme);
    aw.FWin.MenuInset := FTheme.MenuBarHeight;   { frame mode: reserve the strip }
    { lay out and measure now, so a hit test works before the first paint }
    aw.FView.SetBounds(aw.FWin.MenuBarRect);
    cv := FHost.CanvasOf(aw.FId);
    if cv <> nil then aw.FView.Measure(cv);
  end else
    aw.FWin.MenuInset := 0;        { no menu of its own and no default }
  aw.FDirty := True;
end;

procedure TApp.SetMenu(w: TWindow; bar: TMenuBar);
var
  aw: TAppWindow;
begin
  aw := FindByWin(w);
  if aw = nil then exit;
  aw.FMenu.Free;
  aw.FMenu := bar;
  ApplyWindowMenu(aw);
end;

{ Set the fallback bar every menu-less window shows, and refresh those windows so
  the change is visible at once. }
procedure TApp.SetDefaultMenu(bar: TMenuBar);
var
  i: LongInt;
begin
  if bar = FDefaultMenu then exit;
  FDefaultMenu.Free;
  FDefaultMenu := bar;
  for i := 0 to High(FWindows) do
    if (FWindows[i] <> nil) and (not FWindows[i].FClosing)
       and (FWindows[i].FMenu = nil) then
      ApplyWindowMenu(FWindows[i]);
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
  { clip every draw to the window's own rect. On the embedded backend many
    windows share one surface through offset sub-canvases, so without this a
    window could paint over its neighbours, the icon strip, or the window above.
    On a native host the canvas is the whole window surface and AbsRect is all of
    it, so the clip costs nothing and matches what the OS window already does. }
  cv.SetClip(aw.FWin.AbsRect);
  aw.FWin.Paint(cv, FTheme);
  if aw.FView <> nil then begin
    aw.FView.SetBounds(aw.FWin.MenuBarRect);
    aw.FView.Draw(cv);                 { the bar, and any dropped panel, on top }
  end;
  cv.ClearClip;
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
  { the top strip is not a managed window; handle its events on their own. }
  if (FStripId <> 0) and (e.Window = FStripId) then begin
    case e.Kind of
      peWindowExpose, peWindowResized:
        FStripDirty := True;
      peKeyDown:
        MenuKeyDown(e.Key);
    else
      if ToUI(e, ue) then StripHandle(ue);
    end;
    exit;
  end;
  aw := Find(e.Window);
  if aw = nil then exit;
  { in top mode the menu bar answers the keyboard even while a document window
    holds focus, since that is where the key event lands. F10 focuses the bar;
    once focused it swallows the navigation keys before the content tree. }
  if (FMenuMode = mmTop) and (e.Kind = peKeyDown) and MenuKeyDown(e.Key) then
    exit;
  { frame mode: the window's own bar takes the keyboard the same way, F10 to
    focus it, before the keys reach the content tree. }
  if (FMenuMode = mmFrame) and (e.Kind = peKeyDown) and FrameMenuKey(aw, e.Key) then
    exit;
  case e.Kind of
    peWindowClose:
      DoClose(aw);
    peWindowResized:
      begin aw.FWin.Resize(e.W, e.H); aw.FDirty := True; end;
    peWindowExpose:
      aw.FDirty := True;
    peWindowFocus:
      begin
        aw.FWin.Active := True;
        aw.FDirty := True;
        { in top mode the strip follows the newly active window's menu. }
        if (FMenuMode = mmTop) and (aw <> FActive) then SetActiveMenu(aw);
      end;
    peWindowBlur:
      begin
        aw.FWin.Active := False;
        aw.FDirty := True;
        { leaving a frame-mode window drops any keyboard focus its bar held, so
          the next window does not inherit an open menu. }
        if (FMenuMode = mmFrame) and (aw.FView <> nil) and aw.FView.KbdActive then
        begin
          aw.FView.KbdDeactivate;
          SyncMenuFocus(aw, False);
        end;
      end;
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

{ ---- the shared top strip ---- }

{ True when the active window's menu belongs in the OS menu bar: top mode with a
  native-menu hook installed (pgmenumac on macOS). The drawn strip is suppressed
  then, so FStripId stays 0 and every strip path no-ops. }
function TApp.UseNativeMenu: Boolean;
begin
  UseNativeMenu := (FMenuMode = mmTop) and Assigned(PgNativeMenuSetHook);
end;

{ Open the strip window once, pinned to the top-left and borderless, with no hit
  test so every click reaches the menu view as a plain mouse event. }
procedure TApp.EnsureStrip;
begin
  if (FMenuMode <> mmTop) or (FStripId <> 0) or UseNativeMenu then exit;
  FStripId := FHost.OpenWindow('', FStripW, FTheme.MenuBarHeight);
  if FStripId <> 0 then FHost.SetWindowPosition(FStripId, 0, 0);
end;

{ Point the strip at a window's menu, so the bar reflects the active window. A
  window with no menu leaves an empty strip; SetBar(nil) drops the stale bar so
  a later click cannot reach freed menus. }
procedure TApp.SetActiveMenu(aw: TAppWindow);
var
  cv: TCanvas;
  bar: TMenuBar;
begin
  if FMenuMode <> mmTop then exit;
  FActive := aw;
  bar := EffBar(aw);
  if UseNativeMenu then begin
    { push the active window's effective bar into the OS menu bar; no drawn strip.
      A nil bar leaves just the synthesized application menu. }
    PgNativeMenuSetHook(bar, PgAppName);
    exit;
  end;
  EnsureStrip;
  if FStripId = 0 then exit;
  if bar <> nil then begin
    if FStripView = nil then
      FStripView := TMenuView.Create(bar, FTheme)
    else
      FStripView.SetBar(bar);
    FStripView.SetBounds(Rect(0, 0, FStripW, FTheme.MenuBarHeight));
    cv := FHost.CanvasOf(FStripId);
    if cv <> nil then FStripView.Measure(cv);
  end else if FStripView <> nil then
    FStripView.SetBar(nil);
  FitStrip;
  FStripDirty := True;
  { SetBar dropped any keyboard focus the bar held, so give the ring back to
    whichever window had it suppressed. }
  SyncMenuFocus(aw, (FStripView <> nil) and FStripView.KbdActive);
end;

{ Grow the strip to hold a dropped panel and shrink it when the menu closes,
  since the panel cannot float outside the one borderless window. }
procedure TApp.FitStrip;
var
  h: LongInt;
begin
  if (FMenuMode <> mmTop) or (FStripId = 0) then exit;
  h := FTheme.MenuBarHeight;
  if (FStripView <> nil) and FStripView.IsOpen then
    h := h + FStripView.PanelHeight(FStripView.OpenIndex);
  FHost.SetWindowSize(FStripId, FStripW, h);
end;

{ Route one strip event to its menu view, the way MenuHandle does for a frame
  bar. A selected command goes to the active window's OnCommand. }
function TApp.StripHandle(const ue: TUIEvent): Boolean;
var
  act: TMenuAction;

  procedure Deliver(cmd: LongInt);
  begin
    if (FActive <> nil) and Assigned(FActive.FWin.OnCommand) then
      FActive.FWin.OnCommand(FActive.FWin, cmd);
  end;

begin
  StripHandle := False;
  if FStripView = nil then exit;
  case ue.Kind of
    uiMouseDown:
      begin
        act := FStripView.MouseDown(ue.Pos.X, ue.Pos.Y);
        if act <> maNone then begin
          FStripCap := True;
          if act = maCommand then Deliver(FStripView.LastCommand);
          FitStrip;
          FStripDirty := True;
          StripHandle := True;
        end;
      end;
    uiMouseMove:
      if FStripCap then begin
        FStripView.MouseMove(ue.Pos.X, ue.Pos.Y);
        FStripDirty := True;
        StripHandle := True;
      end;
    uiMouseUp:
      if FStripCap then begin
        act := FStripView.MouseUp(ue.Pos.X, ue.Pos.Y);
        if act = maCommand then Deliver(FStripView.LastCommand);
        if not FStripView.IsOpen then FStripCap := False;
        FitStrip;
        FStripDirty := True;
        StripHandle := True;
      end;
  end;
end;

{ Drive the top strip's menu from the keyboard. F10 toggles the bar's focus;
  while focused, the arrows, Enter, and Escape navigate it and a chosen command
  goes to the active window's OnCommand. Returns True when the key was consumed,
  so the caller keeps it from the content tree. The owner window keeps its focus
  throughout, since the keys arrive there and the strip never needs to. }
function TApp.MapMenuKey(scancode: LongInt): TMenuKey;
begin
  case scancode of
    PgKeyLeft:   MapMenuKey := mkLeft;
    PgKeyRight:  MapMenuKey := mkRight;
    PgKeyUp:     MapMenuKey := mkUp;
    PgKeyDown:   MapMenuKey := mkDown;
    PgKeyReturn: MapMenuKey := mkEnter;
    PgKeyEscape: MapMenuKey := mkEscape;
  else
    MapMenuKey := mkPass;   { not a menu-navigation key }
  end;
end;

function TApp.MenuKeyDown(scancode: LongInt): Boolean;
var
  mk: TMenuKey;
  act: TMenuAction;
begin
  MenuKeyDown := False;
  if (FMenuMode <> mmTop) or (FStripView = nil) then exit;
  if scancode = PgKeyF10 then begin
    if FStripView.KbdActive then
      FStripView.KbdDeactivate
    else if (FActive <> nil) and (FActive.FMenu <> nil) then
      FStripView.KbdActivate;
    FitStrip;
    FStripDirty := True;
    SyncMenuFocus(FActive, FStripView.KbdActive);
    MenuKeyDown := True;
    exit;
  end;
  if not FStripView.KbdActive then exit;   { menu has no focus: keys pass to widgets }
  mk := MapMenuKey(scancode);
  if mk <> mkPass then begin
    act := FStripView.KeyDown(mk);
    if (act = maCommand) and (FActive <> nil) and Assigned(FActive.FWin.OnCommand) then
      FActive.FWin.OnCommand(FActive.FWin, FStripView.LastCommand);
    FitStrip;
    FStripDirty := True;
  end;
  { the menu holds the focus, so it swallows the key either way; widget focus
    does not move underneath it. }
  SyncMenuFocus(FActive, FStripView.KbdActive);
  MenuKeyDown := True;
end;

{ The frame-mode counterpart: drive a window's own menu bar from the keyboard.
  F10 toggles the bar's focus; while focused, the arrows, Enter, and Escape
  navigate it and a chosen command goes to that window's OnCommand. The dropped
  panel overlays the window content, so no window resize is needed, only a
  repaint. Returns True when the key was consumed. }
function TApp.FrameMenuKey(aw: TAppWindow; scancode: LongInt): Boolean;
var
  mk: TMenuKey;
  act: TMenuAction;
begin
  FrameMenuKey := False;
  if (aw = nil) or (aw.FView = nil) then exit;
  if scancode = PgKeyF10 then begin
    if aw.FView.KbdActive then aw.FView.KbdDeactivate
    else aw.FView.KbdActivate;
    aw.FDirty := True;
    SyncMenuFocus(aw, aw.FView.KbdActive);
    FrameMenuKey := True;
    exit;
  end;
  if not aw.FView.KbdActive then exit;   { menu has no focus: keys pass to widgets }
  mk := MapMenuKey(scancode);
  if mk <> mkPass then begin
    act := aw.FView.KeyDown(mk);
    if (act = maCommand) and Assigned(aw.FWin.OnCommand) then
      aw.FWin.OnCommand(aw.FWin, aw.FView.LastCommand);
    aw.FDirty := True;
  end;
  SyncMenuFocus(aw, aw.FView.KbdActive);
  FrameMenuKey := True;
end;

{ The application's single focus arbiter. Exactly one owner shows keyboard focus:
  a window's widgets, or a menu bar. When a bar takes focus this clears its
  window's focus ring; when the bar gives it up the ring returns to the same
  widget. aw is the window the bar belongs to (the active window in top mode). }
procedure TApp.SyncMenuFocus(aw: TAppWindow; menuActive: Boolean);
begin
  if menuActive then begin
    if FMenuFocusWin = aw then exit;
    { focus moved straight from one window's bar to another's: restore the first }
    if (FMenuFocusWin <> nil) and (FMenuFocusWin.FWin <> nil) then begin
      FMenuFocusWin.FWin.FocusVisible := True;
      FMenuFocusWin.FDirty := True;
    end;
    FMenuFocusWin := aw;
    if (aw <> nil) and (aw.FWin <> nil) then begin
      aw.FWin.FocusVisible := False;
      aw.FDirty := True;
    end;
  end else begin
    if FMenuFocusWin = nil then exit;
    if FMenuFocusWin.FWin <> nil then begin
      FMenuFocusWin.FWin.FocusVisible := True;
      FMenuFocusWin.FDirty := True;
    end;
    FMenuFocusWin := nil;
  end;
end;

procedure TApp.PaintStrip;
var
  cv: TCanvas;
  w, h: LongInt;
begin
  if (FMenuMode <> mmTop) or (FStripId = 0) then exit;
  cv := FHost.CanvasOf(FStripId);
  if cv = nil then exit;
  FHost.GetWindowSize(FStripId, w, h);
  { the backdrop under the bar and panel stands in for a desktop overlay. }
  cv.FillRect(Rect(0, 0, w, h), clLtGray);
  if (FActive <> nil) and (FActive.FMenu <> nil) and (FStripView <> nil) then begin
    FStripView.SetBounds(Rect(0, 0, w, FTheme.MenuBarHeight));
    FStripView.Draw(cv);
  end;
  FHost.Present(FStripId);
end;

procedure TApp.ReapClosed;
var
  i, j: LongInt;
  lostActive: Boolean;
begin
  lostActive := False;
  i := 0;
  while i <= High(FWindows) do
    if (FWindows[i] <> nil) and FWindows[i].FClosing then begin
      if FWindows[i] = FActive then begin
        FActive := nil;
        lostActive := True;
      end;
      { a window holding the menu focus is gone; drop the arbiter's pointer so it
        does not touch freed memory. }
      if FWindows[i] = FMenuFocusWin then FMenuFocusWin := nil;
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
  { the strip's window went away: point it at another window, or empty it. }
  if (FMenuMode = mmTop) and lostActive then begin
    for i := 0 to High(FWindows) do
      if (FWindows[i] <> nil) and (not FWindows[i].FClosing) then begin
        SetActiveMenu(FWindows[i]);
        break;
      end;
    if FActive = nil then SetActiveMenu(nil);   { no window left; blank it }
  end;
end;

procedure TApp.Pump;
var
  i, cmd: LongInt;
  e: TPgEvent;
begin
  while FHost.PollEvent(e) do HandleEvent(e);
  { a system-menu selection fired during the poll above; deliver it like a strip
    command, and treat the app menu's Quit as Quit. }
  if UseNativeMenu and Assigned(PgNativeMenuPollHook) then
    while PgNativeMenuPollHook(cmd) do
      if cmd = PgMenuQuitCommand then
        Quit
      else if (FActive <> nil) and Assigned(FActive.FWin.OnCommand) then
        FActive.FWin.OnCommand(FActive.FWin, cmd);
  ReapClosed;
  for i := 0 to High(FWindows) do
    if (FWindows[i] <> nil) and FWindows[i].FDirty then begin
      PaintWindow(FWindows[i]);
      FWindows[i].FDirty := False;
    end;
  if FStripDirty then begin PaintStrip; FStripDirty := False; end;
end;

procedure TApp.Run;
var
  i: LongInt;
begin
  FRunning := True;
  while FRunning and (WindowCount > 0) do begin
    Pump;
    { keep animated windows repainting with no events driving them }
    for i := 0 to High(FWindows) do
      if (FWindows[i] <> nil) and (not FWindows[i].FClosing)
         and (FWindows[i].FWin <> nil) and FWindows[i].FWin.Animated then
        FWindows[i].FDirty := True;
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
  order: TPgWindowIdArray;
  aw: TAppWindow;
begin
  order := FHost.PaintOrder;
  if order <> nil then begin
    { a compositing backend fixes the paint order: draw back to front so a
      higher window overlaps a lower one correctly. }
    for i := 0 to High(order) do begin
      aw := Find(order[i]);
      if (aw <> nil) and (not aw.FClosing) then begin
        PaintWindow(aw);
        aw.FDirty := False;
      end;
    end;
  end else
    for i := 0 to High(FWindows) do
      if (FWindows[i] <> nil) and (not FWindows[i].FClosing) then begin
        PaintWindow(FWindows[i]);
        FWindows[i].FDirty := False;
      end;
  PaintStrip;
  FStripDirty := False;
end;

function TApp.HostId(w: TWindow): TPgWindowId;
var
  aw: TAppWindow;
begin
  aw := FindByWin(w);
  if aw <> nil then HostId := aw.FId else HostId := 0;
end;

function TApp.MenuStripId: TPgWindowId;
begin
  MenuStripId := FStripId;
end;

end.
