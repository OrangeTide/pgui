{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program gallery;

{** A small gallery to try PGUI by hand.

  One window shows the System 7 chrome, a few labels and buttons, and a menu bar
  wired through the app. Buttons and menu items open a second window, change a
  status line, or quit. The menu bar runs in frame mode (below the title bar) or
  top mode (a shared strip pinned to the top), chosen by argument or config.

  Usage: gallery [frame|top] [--theme system7|winxp] [--out path] [--shot]

  With no --shot it runs interactively: click the buttons, drop the menus, open a
  second window. With --shot it runs one command, paints, and saves a screenshot
  (the window in frame mode, the strip in top mode), for a headless check. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgmenu, pgapp,
  pgconfig;

const
  cmdNewWin = 1;
  cmdQuit   = 2;
  cmdHi     = 10;
  cmdClear  = 11;
  cmdAbout  = 20;

  MainFlags = [wfClose, wfZoom, wfGrow, wfDrag];
  ChildFlags = [wfClose, wfGrow, wfDrag];

var
  host:   TSdlHost;
  theme:  TTheme;
  app:    TApp;
  status: TLabel;
  childN: LongInt = 0;

procedure SetStatus(const s: String);
begin
  if status <> nil then status.Caption := s;
end;

procedure OpenChild;
begin
  Inc(childN);
  if app.NewWindow('Window ' + IntToStr(childN), ChildFlags, 240, 150) <> nil then
    SetStatus('Opened window ' + IntToStr(childN) + '.');
end;

{ ---- callbacks ---- }

procedure OnNewWin(sender: TWidget);
begin
  OpenChild;
end;

procedure OnHi(sender: TWidget);
begin
  SetStatus('Hello from the button.');
end;

procedure OnCommand(sender: TWidget; command: LongInt);
begin
  case command of
    cmdNewWin: OpenChild;
    cmdQuit:   app.Quit;
    cmdHi:     SetStatus('Hello from the Edit menu.');
    cmdClear:  SetStatus('(status cleared)');
    cmdAbout:  SetStatus('PGUI gallery, a System 7 style toolkit.');
  end;
end;

{ ---- the menu ---- }

procedure BuildMenu(w: TWindow);
var
  bar: TMenuBar;
  m: TMenu;
begin
  bar := TMenuBar.Create;
  m := bar.AddMenu('File');
  m.AddItem('New Window', cmdNewWin);
  m.AddSeparator;
  m.AddItem('Quit', cmdQuit);
  m := bar.AddMenu('Edit');
  m.AddItem('Say Hi', cmdHi);
  m.AddItem('Clear', cmdClear);
  m := bar.AddMenu('Help');
  m.AddItem('About', cmdAbout);
  app.SetMenu(w, bar);
  w.OnCommand := @OnCommand;
end;

{ ---- main ---- }

var
  win: TWindow;
  shot, topMode: Boolean;
  i: LongInt;
  a, modeStr, shotPath, themeName, themeArg, outArg: String;
  cfg: TPgConfig;
  shotId: TPgWindowId;
begin
  shot := False;
  topMode := False;
  modeStr := '';
  themeArg := '';
  outArg := '';
  i := 1;
  while i <= ParamCount do begin
    a := ParamStr(i);
    if a = '--shot' then shot := True
    else if a = 'top' then begin topMode := True; modeStr := 'top'; end
    else if a = 'frame' then begin topMode := False; modeStr := 'frame'; end
    else if (a = '--theme') and (i < ParamCount) then
      begin Inc(i); themeArg := ParamStr(i); end
    else if (a = '--out') and (i < ParamCount) then
      begin Inc(i); outArg := ParamStr(i); end;
    Inc(i);
  end;

  { with no explicit mode, read it from config (menubar = frame | top | auto). A
    [pgui "gallery"] subsection overrides the general [pgui], via GetApp. }
  if modeStr = '' then begin
    cfg := TPgConfig.Create;
    { the shared resolver maps frame, top, or auto (the default) to a mode, so the
      example does not reimplement the auto rule. GetApp lets [pgui "gallery"]
      override the general [pgui]. }
    topMode := PgMenuMode(cfg.GetApp(PgAppName, 'menubar', 'auto')) = mmTop;
    cfg.Free;
  end;

  { the theme is a config choice too: theme = system7 | winxp, resolved through
    the same per-app fallback, so [pgui "gallery"] can override [pgui]. }
  if themeArg <> '' then
    themeName := themeArg          { an explicit --theme wins over config }
  else begin
    cfg := TPgConfig.Create;
    themeName := cfg.GetApp(PgAppName, 'theme', 'system7');
    cfg.Free;
  end;

  host := TSdlHost.Create(15);
  if not host.Ready then begin
    WriteLn('host init failed (no display, or no font found)');
    host.Free;
    Halt(2);
  end;
  theme := PgMakeTheme(themeName);
  app := TApp.Create(host, theme);
  if topMode then app.MenuMode := mmTop;

  win := app.NewWindow('PGUI Gallery', MainFlags, 420, 240);

  TLabel.Create(win.Content, 'A System 7 style toolkit in FreePascal.', 16, 12);
  TLabel.Create(win.Content, 'Try the buttons and the menus above.', 16, 32);

  with TButton.Create(win.Content, 'New Window', 16, 64, 110, 28) do
    OnClick := @OnNewWin;
  with TButton.Create(win.Content, 'Say Hi', 136, 64, 90, 28) do
    OnClick := @OnHi;

  status := TLabel.Create(win.Content, 'Ready.', 16, 108);
  status.SetBounds(16, 108, 400, 124);

  TLabel.Create(win.Content, 'Progress:', 16, 140);
  with TProgressBar.Create(win.Content, theme) do begin
    SetBounds(96, 140, 400, 156);
    Value := 65;
  end;

  BuildMenu(win);

  if shot then begin
    OnCommand(nil, cmdHi);
    app.PaintAll;
    if topMode then begin
      shotPath := 'build/gallery-top.bmp';
      shotId := app.MenuStripId;
    end else begin
      shotPath := 'build/gallery.bmp';
      shotId := app.HostId(win);
    end;
    if outArg <> '' then shotPath := outArg;   { run-themes directs the output }
    if host.SaveShot(shotId, shotPath) then
      WriteLn('wrote ', shotPath)
    else
      WriteLn('screenshot failed');
    app.Free; theme.Free; host.Free;
    WriteLn('ok');
    Halt(0);
  end;

  app.Run;

  app.Free;
  theme.Free;
  host.Free;
  WriteLn('ok');
end.
