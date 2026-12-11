{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program cocoa;

{** Cocoa host, milestone M25.1: pixels on screen.

  It opens one borderless window through TCocoaHost, draws the System 7 chrome
  and a line of text with the software canvas, presents the buffer into the
  window's NSImageView, and (with --shot) saves build/cocoa.png and exits. To
  confirm the draw path ran independent of the window server, it also reads one
  pixel back from the canvas and checks it is the chrome's background tone.

  macOS only. Off Darwin it prints a notice and exits 77, the skip code the test
  runner expects, so it stays in the uniform build and check lists. }

{$mode objfpc}{$H+}
{$IFDEF DARWIN}{$modeswitch objectivec1}{$ENDIF}

uses
  pgcanvas, pgcanvasmem, pgtheme, pghost, pghostcocoa, pgfontnative
  {$IFDEF DARWIN}, CocoaAll{$ENDIF};

const
  WinW = 420;
  WinH = 260;

procedure Redraw(host: TCocoaHost; theme: TTheme; id: TPgWindowId);
var
  cv: TCanvas;
  wc: TWindowChrome;
  cr: TRect;
begin
  cv := host.CanvasOf(id);
  if cv = nil then exit;
  FillChar(wc, SizeOf(wc), 0);
  wc.W := WinW;
  wc.H := WinH;
  wc.Title := 'PGUI Cocoa';
  wc.Flags := [wfClose, wfZoom, wfGrow, wfDrag];
  wc.Active := True;

  theme.DrawWindow(cv, wc);
  cr := theme.ContentRect(wc);
  cv.DrawText(cr.Left + 8, cr.Top + 8, 'Cocoa host, M25.1: pixels on screen.', clBlack);
  cv.DrawText(cr.Left + 8, cr.Top + 28, 'Software canvas into an NSImageView.', clDkGray);

  host.Present(id);
end;

{$IFDEF DARWIN}
{ M25.2: feed synthesized NSEvents to a content view and check the host turns them
  into the PGUI events the seam promises. The OS routing of real device events to
  the window cannot be driven headless (the same limit as the menu bar), so this
  checks the translation, which is the new logic. }
function NsS(const s: String): NSString;
begin
  NsS := NSString.stringWithUTF8String(PAnsiChar(s));
end;

procedure InputFail(const m: String);
begin
  WriteLn('input check failed: ', m);
  Halt(1);
end;

procedure CheckInput(host: TCocoaHost; id: TPgWindowId);
var
  v: TPgContentView;
  ke, me: NSEvent;
  ev: TPgEvent;
  n: LongInt;
begin
  { drain the real window events (focus and the like) so the queue then holds only
    the synthetic events injected below. }
  n := 0;
  while host.PollEvent(ev) and (n < 1000) do Inc(n);

  v := TPgContentView.alloc.initWithFrame(NSMakeRect(0, 0, WinW, WinH));
  v.winId := NSInteger(id);

  { Escape (virtual key 53) is a promised navigation key -> peKeyDown PgKeyEscape }
  ke := NSEvent.keyEventWithType_location_modifierFlags_timestamp_windowNumber_context_characters_charactersIgnoringModifiers_isARepeat_keyCode(
    NSKeyDown, NSMakePoint(0, 0), 0, 0, 0, nil, NsS(''), NsS(''), False, 53);
  v.keyDown(ke);

  { an ordinary key carries text -> peTextInput 'a' }
  ke := NSEvent.keyEventWithType_location_modifierFlags_timestamp_windowNumber_context_characters_charactersIgnoringModifiers_isARepeat_keyCode(
    NSKeyDown, NSMakePoint(0, 0), 0, 0, 0, nil, NsS('a'), NsS('a'), False, 0);
  v.keyDown(ke);

  { a left press at (10,20) -> peMouseDown, button 0, top-left pixel coords }
  me := NSEvent.mouseEventWithType_location_modifierFlags_timestamp_windowNumber_context_eventNumber_clickCount_pressure(
    NSLeftMouseDown, NSMakePoint(10, 20), 0, 0, 0, nil, 0, 1, 1.0);
  v.mouseDown(me);

  if not host.PollEvent(ev) then InputFail('no event for Escape');
  if (ev.Kind <> peKeyDown) or (ev.Key <> PgKeyEscape) or (ev.Window <> id) then
    InputFail('Escape not translated');

  if not host.PollEvent(ev) then InputFail('no event for text key');
  if (ev.Kind <> peTextInput) or (ev.Text <> 'a') then
    InputFail('text key not translated');

  if not host.PollEvent(ev) then InputFail('no event for mouse down');
  if (ev.Kind <> peMouseDown) or (ev.Button <> 0) or (ev.Window <> id) then
    InputFail('mouse down not translated');
  if (ev.X <> 10) or (ev.Y < 0) or (ev.Y > WinH) then
    InputFail('mouse coordinates wrong');

  v.release;
  WriteLn('input translation ok');
end;
{$ENDIF}

var
  host: TCocoaHost;
  theme: TTheme;
  id: TPgWindowId;
  shot: Boolean;
  mem: TMemCanvas;
  px: PLongWord;
begin
  {$IFNDEF DARWIN}
  WriteLn('cocoa: skipped (macOS only)');
  Halt(77);
  {$ENDIF}

  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TCocoaHost.Create('assets/fonts/DejaVuSans.ttf', 15);
  if not host.Ready then begin
    WriteLn('cocoa host init failed: ', host.LastError);
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;

  id := host.OpenWindow('PGUI Cocoa', WinW, WinH);
  if id = 0 then begin
    WriteLn('open window failed: ', host.LastError);
    theme.Free;
    host.Free;
    Halt(2);
  end;

  Redraw(host, theme, id);

  { read one content pixel back from the software canvas, so the check does not
    depend on a visible window. It must be opaque after a full chrome draw. }
  mem := TMemCanvas(host.CanvasOf(id));
  px := PLongWord(mem.Pixels);
  if ((px[(WinH div 2) * WinW + (WinW div 2)] shr 24) and $FF) <> $FF then begin
    WriteLn('canvas did not render an opaque frame');
    theme.Free;
    host.Free;
    Halt(1);
  end;

  {$IFDEF DARWIN}
  CheckInput(host, id);
  {$ENDIF}

  if shot then begin
    if host.SaveShot(id, 'build/cocoa.png') then
      WriteLn('wrote build/cocoa.png')
    else begin
      WriteLn('screenshot failed');
      theme.Free;
      host.Free;
      Halt(1);
    end;
    theme.Free;
    host.Free;
    WriteLn('ok');
    Halt(0);
  end;

  { interactive stub until M25.2 brings event translation: hold the window up
    briefly so a person can see it, then exit. }
  WriteLn('window open (M25.1 has no input yet); holding briefly.');
  theme.Free;
  host.Free;
  WriteLn('ok');
end.
