{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program counter;

{** A counter: the smallest example that uses the layout pass.

  One window holds a column box. The box stacks a count label over a row of three
  buttons and keeps them arranged as the window resizes, so no widget sets explicit
  bounds. Minus and Plus change the count, Reset zeroes it. The close box quits.

  This is the beginner example. It shows a window, a box layout, labels, buttons,
  and callbacks. Run it with `make run-counter`. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgtheme, pghostsdl, pgfontnative, pgui, pgapp;

var
  host:  TSdlHost;
  theme: TTheme;
  app:   TApp;
  lbl:   TLabel;
  count: LongInt = 0;

procedure Refresh;
begin
  lbl.Caption := 'Count: ' + IntToStr(count);
end;

procedure OnInc(sender: TWidget);   begin Inc(count); Refresh; end;
procedure OnDec(sender: TWidget);   begin Dec(count); Refresh; end;
procedure OnReset(sender: TWidget); begin count := 0; Refresh; end;

{ build a fixed-size button that a box will place and keep from stretching }
function MakeButton(parent: TWidget; const caption: String; cb: TNotifyProc): TButton;
begin
  MakeButton := TButton.Create(parent, caption, 0, 0, 72, 30);
  MakeButton.SetPreferred(72, 30);
  MakeButton.OnClick := cb;
end;

var
  win: TWindow;
  col, row: TBox;
begin
  host := TSdlHost.Create(16);
  if not host.Ready then begin
    WriteLn('host init failed (no display, or no font found)');
    host.Free; Halt(2);
  end;
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);

  win := app.NewWindow('Counter', [wfClose, wfZoom, wfDrag], 260, 150);

  { a column that fills the content area and insets its children }
  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 16;
  col.Gap := 16;
  col.Align := baCenter;

  lbl := TLabel.Create(col, '', 0, 0);
  Refresh;

  { a centred row of the three buttons }
  row := TBox.Create(col, bdRow);
  row.Gap := 8;
  row.Pack := bpCenter;
  MakeButton(row, 'Minus', @OnDec);
  MakeButton(row, 'Reset', @OnReset);
  MakeButton(row, 'Plus',  @OnInc);

  app.Run;

  app.Free;
  theme.Free;
  host.Free;
end.
