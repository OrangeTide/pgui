{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program menukbd;

{** The menu keyboard-navigation test. Drives a TMenuView with key presses and
  checks the selected title, the open menu, and the command a choice fires. The
  navigation reads only the menu model, so it needs no canvas or display. Exits
  non-zero on a failed check. }

{$mode objfpc}{$H+}

uses
  pgtheme, pgmenu;

const
  cmdNew  = 1;
  cmdOpen = 2;
  cmdQuit = 3;
  cmdCut  = 10;
  cmdCopy = 11;

var
  theme: TTheme;
  bar:   TMenuBar;
  view:  TMenuView;
  m:     TMenu;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then
    WriteLn('ok   ', label_)
  else begin
    WriteLn('FAIL ', label_);
    Inc(failures);
  end;
end;

begin
  theme := TSystem7Theme.Create;
  bar := TMenuBar.Create;

  m := bar.AddMenu('File');
  m.AddItem('New', cmdNew);
  m.AddItem('Open', cmdOpen);
  m.AddSeparator;
  m.AddItem('Quit', cmdQuit);

  m := bar.AddMenu('Edit');
  m.AddItem('Cut', cmdCut, False);   { disabled; navigation must skip it }
  m.AddItem('Copy', cmdCopy);

  view := TMenuView.Create(bar, theme);

  { not focused until activated }
  Check(not view.KbdActive, 'inactive before activate');

  view.KbdActivate;
  Check(view.KbdActive, 'active after activate');
  Check(view.KbdSelected = 0, 'first title selected');
  Check(view.OpenIndex = -1, 'no menu dropped yet');

  { Left/Right move and wrap across titles without dropping a menu }
  view.KeyDown(mkRight);
  Check(view.KbdSelected = 1, 'right moves to Edit');
  view.KeyDown(mkRight);
  Check(view.KbdSelected = 0, 'right wraps to File');
  view.KeyDown(mkLeft);
  Check(view.KbdSelected = 1, 'left wraps to Edit');

  { Down opens the selected menu and skips the disabled item; Enter fires it }
  view.KeyDown(mkDown);
  Check(view.OpenIndex = 1, 'down drops Edit');
  Check(view.KeyDown(mkEnter) = maCommand, 'enter fires a command');
  Check(view.LastCommand = cmdCopy, 'skipped disabled Cut, chose Copy');
  Check(not view.KbdActive, 'choosing a command ends keyboard focus');

  { Down steps past a separator to the next real item }
  view.KbdActivate;                 { selects File again }
  view.KeyDown(mkDown);             { open File, hot = New }
  view.KeyDown(mkDown);             { hot = Open }
  view.KeyDown(mkDown);             { skip separator, hot = Quit }
  Check(view.KeyDown(mkEnter) = maCommand, 'enter fires after stepping');
  Check(view.LastCommand = cmdQuit, 'stepped past separator to Quit');

  { Up opens the menu onto its last item }
  view.KbdActivate;                 { File }
  view.KeyDown(mkUp);
  Check(view.KeyDown(mkEnter) = maCommand, 'up-then-enter fires');
  Check(view.LastCommand = cmdQuit, 'up opened onto the last item');

  { Left/Right switch the dropped menu while one is open }
  view.KbdActivate;                 { File }
  view.KeyDown(mkDown);             { drop File }
  view.KeyDown(mkRight);            { switch to Edit }
  Check(view.OpenIndex = 1, 'right switches the open menu to Edit');
  Check(view.KeyDown(mkEnter) = maCommand, 'enter on the switched menu fires');
  Check(view.LastCommand = cmdCopy, 'fired Edit''s first enabled item');

  { Escape closes an open menu, keeping focus; a second Escape deactivates }
  view.KbdActivate;
  view.KeyDown(mkDown);
  view.KeyDown(mkEscape);
  Check(view.KbdActive and (view.OpenIndex = -1),
        'escape closes the menu but keeps focus');
  view.KeyDown(mkEscape);
  Check(not view.KbdActive, 'second escape drops focus');

  view.Free;
  bar.Free;
  theme.Free;

  if failures = 0 then
    WriteLn('all menu keyboard checks passed')
  else begin
    WriteLn(failures, ' menu keyboard check(s) failed');
    Halt(1);
  end;
end.
