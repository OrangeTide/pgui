{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program browser;

{** A file browser: the advanced example, built on the Finder composite.

  One window holds a TFinderWindow bound to the real filesystem, with a menu bar
  wired through the app and a status line below. Double-click a folder to enter it,
  a file to select it; the File menu goes Home, Up, or quits; the View menu toggles
  hidden files. It shows a composite widget, the filesystem model, a menu bar, and
  several pieces working together.

  Run it with `make run-browser`. It reads real directories, starting in the
  current one, but only reads: it opens nothing and changes nothing on disk. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgtheme, pghost, pghostsdl, pgfontnative, pgui, pgmenu, pgapp,
  pgfs, pgfinder;

const
  cmdHome   = 1;
  cmdUp     = 2;
  cmdQuit   = 3;
  cmdHidden = 10;

var
  host:   TSdlHost;
  theme:  TTheme;
  app:    TApp;
  win:    TWindow;
  model:  TFsModel;
  finder: TFinderWindow;
  status: TLabel;

procedure OnOpenFile(sender: TWidget);
begin
  status.Caption := 'Selected file: ' + finder.SelectedName;
end;

procedure OnCommand(sender: TWidget; command: LongInt);
begin
  case command of
    cmdHome: finder.Navigate(GetEnvironmentVariable('HOME'));
    cmdUp:   finder.UpDir;
    cmdQuit: app.Quit;
    cmdHidden:
      begin
        model.ShowHidden := not model.ShowHidden;
        model.Refresh;      { re-read with the new hidden setting }
        finder.Reload;      { rebuild the grid from the model }
        if model.ShowHidden then status.Caption := 'Showing hidden files.'
        else status.Caption := 'Hiding hidden files.';
      end;
  end;
end;

procedure BuildMenu;
var
  bar: TMenuBar;
  m: TMenu;
begin
  bar := TMenuBar.Create;
  m := bar.AddMenu('File');
  m.AddItem('Home', cmdHome);
  m.AddItem('Up', cmdUp);
  m.AddSeparator;
  m.AddItem('Quit', cmdQuit);
  m := bar.AddMenu('View');
  m.AddItem('Toggle Hidden', cmdHidden);
  app.SetMenu(win, bar);
  win.OnCommand := @OnCommand;
end;

var
  col: TBox;
begin
  host := TSdlHost.Create(14);
  if not host.Ready then begin
    WriteLn('host init failed (no display, or no font found)');
    host.Free; Halt(2);
  end;
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);

  { the model reads the real disk through its default provider }
  model := TFsModel.Create;
  model.AddDefaultPlaces;

  win := app.NewWindow('File Browser', [wfClose, wfZoom, wfGrow, wfDrag], 460, 320);

  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Gap := 2;
  col.Align := baStretch;

  finder := TFinderWindow.Create(col, theme, model);
  finder.AlignFill := True;      { fills the column above the status line }
  finder.OnOpenFile := @OnOpenFile;

  status := TLabel.Create(col, 'Double-click a folder to enter it.', 0, 0);
  status.SetPreferred(0, 18);

  finder.Navigate(GetCurrentDir);
  BuildMenu;

  app.Run;

  app.Free;
  theme.Free;
  host.Free;
  model.Free;
end.
