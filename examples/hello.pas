{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program hello;

{** The smallest real PGUI app, and a template to copy.

  It opens one window with a label and a button. Clicking the button updates the
  label; the close box ends the app. The host finds a font on its own, so there
  is no font path to set. Run it on a display: `make run-hello`, or build it and
  launch build/hello under an X server. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgtheme, pghostsdl, pgfontnative, pgui, pgapp;

const
  WinFlags = [wfClose, wfZoom, wfDrag];

var
  host:   TSdlHost;
  theme:  TTheme;
  app:    TApp;
  win:    TWindow;
  lbl:    TLabel;
  btn:    TButton;
  clicks: LongInt = 0;

procedure OnClick(sender: TWidget);
begin
  Inc(clicks);
  lbl.Caption := 'Clicked ' + IntToStr(clicks) + ' time(s).';
end;

begin
  host := TSdlHost.Create(15);          { 15px text, font found automatically }
  if not host.Ready then begin
    WriteLn('host init failed (no display, or no font found)');
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);

  win := app.NewWindow('Hello PGUI', WinFlags, 320, 160);
  lbl := TLabel.Create(win.Content, 'Press the button.', 16, 16);
  lbl.SetBounds(16, 16, 300, 32);
  btn := TButton.Create(win.Content, 'Click me', 16, 52, 100, 28);
  btn.OnClick := @OnClick;

  app.Run;                              { closing the window ends the loop }

  app.Free;
  theme.Free;
  host.Free;
end.
