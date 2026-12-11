{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program macmenu;

{** The macOS system-menu bridge (pgmenumac). It mirrors a TMenuBar into the real
  NSMenu through Cocoa, so this checks the built menu's shape (an application menu
  first, then one submenu per PGUI menu, items carrying their command as the tag,
  a separator in place, a disabled item greyed), and that firing an item's action
  the way a click would records the command for the shell to poll, with the app
  menu's Quit reporting PgMenuQuitCommand.

  macOS only; exits 77 (skip) elsewhere. Needs no window. }

{$mode objfpc}{$H+}
{$IFDEF DARWIN}{$modeswitch objectivec1}{$ENDIF}

uses
  pgmenu, pgmenumac{$IFDEF DARWIN}, CocoaAll{$ENDIF};

{$IFDEF DARWIN}
var
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

{ Fire an item's action the way AppKit does on a click or key equivalent. }
procedure Fire(item: NSMenuItem);
begin
  NSApplication.sharedApplication.sendAction_to_from(
    item.action, item.target, item);
end;

var
  bar: TMenuBar;
  fileM, editM: TMenu;
  root, fileSub, appSub: NSMenu;
  openItem, quitItem: NSMenuItem;
  cmd: LongInt;
begin
  { a small bar: File with Open, a separator, and a disabled Save; Edit with Copy }
  bar := TMenuBar.Create;
  fileM := bar.AddMenu('File');
  fileM.AddItem('Open', 101);
  fileM.AddSeparator;
  fileM.AddItem('Save', 102, False);     { disabled }
  editM := bar.AddMenu('Edit');
  editM.AddItem('Copy', 201);

  PgMacMenuSet(bar, 'MenuTest');

  root := NSApplication.sharedApplication.mainMenu;
  Check(root <> nil, 'a main menu is attached');
  Check(root.numberOfItems = 3, 'app menu plus the two PGUI menus');

  appSub := root.itemAtIndex(0).submenu;
  Check(appSub <> nil, 'the first item is the application menu');
  quitItem := appSub.itemAtIndex(appSub.numberOfItems - 1);
  Check(LongInt(quitItem.tag) = PgMenuQuitCommand, 'the app menu ends in Quit');

  fileSub := root.itemAtIndex(1).submenu;
  Check(fileSub.title.UTF8String = 'File', 'the second menu is File');
  Check(fileSub.numberOfItems = 3, 'File has Open, a separator, and Save');
  openItem := fileSub.itemAtIndex(0);
  Check(LongInt(openItem.tag) = 101, 'the Open item carries its command as the tag');
  Check(fileSub.itemAtIndex(1).isSeparatorItem, 'the middle row is a separator');
  Check(not fileSub.itemAtIndex(2).isEnabled, 'the disabled item is greyed');

  Check(root.itemAtIndex(2).submenu.title.UTF8String = 'Edit', 'the third menu is Edit');

  { nothing chosen yet }
  Check(not PgMacMenuPoll(cmd), 'the queue starts empty');

  { choosing Open delivers command 101 }
  Fire(openItem);
  Check(PgMacMenuPoll(cmd) and (cmd = 101), 'choosing Open polls command 101');
  Check(not PgMacMenuPoll(cmd), 'the queue drains to empty');

  { choosing Quit delivers the reserved Quit command }
  Fire(quitItem);
  Check(PgMacMenuPoll(cmd) and (cmd = PgMenuQuitCommand), 'choosing Quit polls PgMenuQuitCommand');

  bar.Free;

  if failures = 0 then WriteLn('all macmenu checks passed')
  else WriteLn(failures, ' macmenu check(s) failed');
  Halt(Ord(failures <> 0));
end.
{$ELSE}
begin
  WriteLn('macmenu: skipped (macOS only)');
  Halt(77);
end.
{$ENDIF}
