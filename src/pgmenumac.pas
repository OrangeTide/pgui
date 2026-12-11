{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgmenumac;

{** macOS system menu bar, a Cocoa bridge over the SDL3 backend.

  SDL3 has no application-menu API, but an SDL3 program on macOS is a Cocoa app,
  so this unit drives the real menu bar through Cocoa. It mirrors a PGUI
  `TMenuBar` into an `NSMenu`, attaches it with `[NSApp setMainMenu:]`, and
  records a menu selection so the shell can deliver it as an ordinary PGUI
  command.

  Linking this unit registers the native-menu hooks in `pgapp`, so a desktop app
  in top menu mode shows the system bar instead of PGUI's own drawn strip. The
  widget code and the `TMenuBar` it builds are unchanged; only the presentation
  differs. A game (embedded) build does not link this unit and keeps its drawn
  bar.

  macOS only. On any other target the unit compiles to empty stubs and the hooks
  stay nil, so a program can name it unconditionally. }

{$mode objfpc}{$H+}
{$IFDEF DARWIN}{$modeswitch objectivec1}{$ENDIF}

interface

uses
  pgmenu;

{** Build an NSMenu from bar, with a synthesized application menu named appName
  that carries Quit, and make it the main menu. Pass nil for bar to leave just
  the application menu. }
procedure PgMacMenuSet(bar: TMenuBar; const appName: String);

{** Dequeue one command recorded since the last call; True when one was waiting.
  A Quit chosen from the application menu returns PgMenuQuitCommand. }
function PgMacMenuPoll(out cmd: LongInt): Boolean;

implementation

{$IFDEF DARWIN}

uses
  CocoaAll, pgapp;

type
  { The one target for every menu item. Its action records the chosen item's
    tag, which is the PGUI command, in a small queue the shell drains each
    frame. }
  TPgMenuTarget = objcclass(NSObject)
  public
    procedure onItem(sender: id); message 'onItem:';
  end;

var
  gTarget: TPgMenuTarget = nil;
  gQueue:  array of LongInt;

procedure TPgMenuTarget.onItem(sender: id);
begin
  SetLength(gQueue, Length(gQueue) + 1);
  gQueue[High(gQueue)] := LongInt(NSMenuItem(sender).tag);
end;

{ A Pascal string to an autoreleased NSString (UTF-8). }
function NsStr(const s: String): NSString;
begin
  NsStr := NSString.stringWithUTF8String(PAnsiChar(s));
end;

{ Append one PGUI menu's rows to an NSMenu. A separator becomes a separator item;
  a normal row carries its command as the tag and points at the shared target, so
  a click runs onItem:. A disabled row is left without a target so AppKit greys
  it. }
procedure BuildMenu(dst: NSMenu; src: TMenu);
var
  i: LongInt;
  it: NSMenuItem;
begin
  for i := 0 to src.Count - 1 do begin
    if src.Items[i].Separator then
      dst.addItem(NSMenuItem.separatorItem)
    else begin
      it := NSMenuItem.alloc.initWithTitle_action_keyEquivalent(
        NsStr(src.Items[i].Caption), objcselector('onItem:'), NsStr(''));
      it.setTag(src.Items[i].Command);
      if src.Items[i].Enabled then
        it.setTarget(gTarget)
      else
        it.setEnabled(False);
      dst.addItem(it);
      it.release;
    end;
  end;
end;

{ The application menu macOS draws first, in bold under the app name. It gets a
  Quit item (Cmd-Q) that reports PgMenuQuitCommand. }
function AppMenu(const appName: String): NSMenuItem;
var
  m: NSMenu;
  quit: NSMenuItem;
begin
  AppMenu := NSMenuItem.alloc.init;
  m := NSMenu.alloc.initWithTitle(NsStr(appName));
  quit := NSMenuItem.alloc.initWithTitle_action_keyEquivalent(
    NsStr('Quit ' + appName), objcselector('onItem:'), NsStr('q'));
  quit.setTag(PgMenuQuitCommand);
  quit.setTarget(gTarget);
  m.addItem(quit);
  quit.release;
  AppMenu.setSubmenu(m);
  m.release;
end;

procedure PgMacMenuSet(bar: TMenuBar; const appName: String);
var
  root, sub: NSMenu;
  mi, app: NSMenuItem;
  i: LongInt;
  nm: String;
begin
  if gTarget = nil then exit;
  if appName <> '' then nm := appName else nm := 'App';
  root := NSMenu.alloc.initWithTitle(NsStr('MainMenu'));
  app := AppMenu(nm);
  root.addItem(app);
  app.release;
  if bar <> nil then
    for i := 0 to bar.Count - 1 do begin
      mi := NSMenuItem.alloc.init;
      sub := NSMenu.alloc.initWithTitle(NsStr(bar.Menus[i].Title));
      BuildMenu(sub, bar.Menus[i]);
      mi.setSubmenu(sub);
      sub.release;
      root.addItem(mi);
      mi.release;
    end;
  NSApplication.sharedApplication.setMainMenu(root);
  root.release;
end;

function PgMacMenuPoll(out cmd: LongInt): Boolean;
var
  i: LongInt;
begin
  if Length(gQueue) = 0 then begin
    cmd := 0;
    PgMacMenuPoll := False;
    exit;
  end;
  cmd := gQueue[0];
  for i := 1 to High(gQueue) do gQueue[i - 1] := gQueue[i];
  SetLength(gQueue, Length(gQueue) - 1);
  PgMacMenuPoll := True;
end;

initialization
  gTarget := TPgMenuTarget.alloc.init;
  PgNativeMenuSetHook := @PgMacMenuSet;
  PgNativeMenuPollHook := @PgMacMenuPoll;

{$ELSE}

procedure PgMacMenuSet(bar: TMenuBar; const appName: String);
begin
end;

function PgMacMenuPoll(out cmd: LongInt): Boolean;
begin
  cmd := 0;
  PgMacMenuPoll := False;
end;

{$ENDIF}

end.
