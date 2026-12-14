{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program x11;

{** X11 host, milestones X1 and X2: pixels on screen, and input.

  It opens one window through TX11Host, draws the System 7 chrome and a line of
  text with the software canvas, blits the buffer with XPutImage, and (with --shot)
  saves build/x11.png and exits. To confirm the draw path ran independent of the X
  server's output, it reads one pixel back from the canvas.

  X2 adds CheckInput: it synthesizes X events (a button, the wheel, motion, keys,
  a resize, and the WM_DELETE_WINDOW close message) onto the real server queue with
  XSendEvent, then drains PollEvent and asserts each one translates to the right
  TPgEvent. The events travel through the server and XLookupString, so this is the
  true input path, not a call into a private helper.

  Linux only. Off Linux it prints a notice and exits 77, the skip code. }

{$mode objfpc}{$H+}

uses
  {$IFDEF LINUX}x, xlib, xutil, xatom, keysym, ctypes, sysutils,{$ENDIF}
  pgcanvas, pgcanvasmem, pgtheme, pghost, pghostx11, pgfontnative, pgclip;

const
  WinW = 420;
  WinH = 260;

procedure Redraw(host: TX11Host; theme: TTheme; id: TPgWindowId);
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
  wc.Title := 'PGUI X11';
  wc.Flags := [wfClose, wfZoom, wfGrow, wfDrag];
  wc.Active := True;

  theme.DrawWindow(cv, wc);
  cr := theme.ContentRect(wc);
  cv.DrawText(cr.Left + 8, cr.Top + 8, 'X11 host, X1: pixels on screen.', clBlack);
  cv.DrawText(cr.Left + 8, cr.Top + 28, 'Software canvas, XPutImage, no SDL.', clDkGray);

  host.Present(id);
end;

{$IFDEF LINUX}
procedure Fail(const msg: String);
begin
  WriteLn('x11 input check failed: ', msg);
  Halt(1);
end;

{ a chrome hit test for the X3 check: the top strip drags, the bottom-right
  corner resizes, the rest is normal content. }
function TestHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
begin
  if y < 20 then TestHit := phDrag
  else if (x >= w - 12) and (y >= h - 12) then TestHit := phResizeBR
  else TestHit := phNormal;
end;

{** X3: the borderless chrome. Check the pure resize geometry, then that a press
  on the chrome is consumed for a move/resize (not reported to the app) while a
  press on the content is reported, and that a manual move and resize move and
  resize the real window. The WM-less Xvfb server takes the manual path, the
  fallback X3 provides where _NET_WM_MOVERESIZE is absent. }
procedure CheckChrome(host: TX11Host);
var
  dpy: PDisplay;
  win, root: TWindow;
  cwin: TPgWindowId;
  nx, ny, nw, nh, w, h: LongInt;
  gr: TWindow;
  gx, gy: cint;
  gw, gh, gbw, gdep: cuint;
  downs: LongInt;
  ev: TPgEvent;

  procedure Press(wx, wy, rx, ry: LongInt);
  var e: TXEvent;
  begin
    FillChar(e, SizeOf(e), 0);
    e.xbutton.display := dpy; e.xbutton.window := win; e.xbutton.root := root;
    e.xbutton.same_screen := TBool(1); e.xbutton.send_event := TBool(1);
    { the arguments are logical; a real event carries device pixels. At scale 1
      these multiplications are the identity. }
    e.xbutton.button := 1;
    e.xbutton.x := wx * host.Scale; e.xbutton.y := wy * host.Scale;
    e.xbutton.x_root := rx * host.Scale; e.xbutton.y_root := ry * host.Scale;
    e._type := ButtonPress;
    XSendEvent(dpy, win, TBool(0), ButtonPressMask, @e);
  end;

  procedure Release;
  var e: TXEvent;
  begin
    FillChar(e, SizeOf(e), 0);
    e.xbutton.display := dpy; e.xbutton.window := win; e.xbutton.root := root;
    e.xbutton.same_screen := TBool(1); e.xbutton.send_event := TBool(1);
    e.xbutton.button := 1;
    e._type := ButtonRelease;
    XSendEvent(dpy, win, TBool(0), ButtonReleaseMask, @e);
  end;

  procedure MoveTo(rx, ry: LongInt);
  var e: TXEvent;
  begin
    FillChar(e, SizeOf(e), 0);
    e.xmotion.display := dpy; e.xmotion.window := win; e.xmotion.root := root;
    e.xmotion.same_screen := TBool(1); e.xmotion.send_event := TBool(1);
    e.xmotion.x_root := rx * host.Scale; e.xmotion.y_root := ry * host.Scale;
    e._type := MotionNotify;
    XSendEvent(dpy, win, TBool(0), PointerMotionMask, @e);
  end;

  { drain the queue, counting mouse-down events and letting a ConfigureNotify
    rebuild the canvas. }
  procedure Pump;
  var pass: LongInt;
  begin
    for pass := 1 to 3 do begin
      XSync(dpy, TBool(0));
      while host.PollEvent(ev) do
        if ev.Kind = peMouseDown then Inc(downs);
    end;
  end;

begin
  { 1. pure resize geometry (top-left space), with the min-size clamp. }
  PgX11Resize(phResizeR, 100, 100, 400, 260, 30, 0, 140, 100, nx, ny, nw, nh);
  if (nx <> 100) or (ny <> 100) or (nw <> 430) or (nh <> 260) then
    Fail('resize right edge');
  PgX11Resize(phResizeT, 100, 100, 400, 260, 0, 40, 140, 100, nx, ny, nw, nh);
  if (nx <> 100) or (ny <> 140) or (nw <> 400) or (nh <> 220) then
    Fail('resize top edge');
  { drag the left edge far past the right: the width clamps to the minimum and
    the left edge stops so the right edge stays put. }
  PgX11Resize(phResizeBL, 100, 100, 400, 260, 350, 0, 140, 100, nx, ny, nw, nh);
  if (nw <> 140) or (nx <> 360) then Fail('resize left-edge min clamp');

  { 2. a real window with the hit test registered. }
  cwin := host.OpenWindow('chrome', 420, 260);
  if cwin = 0 then Fail('open chrome window');
  host.SetHitTest(cwin, @TestHit, nil);
  dpy := host.NativeDisplay;
  win := host.NativeWindow(cwin);
  root := XRootWindow(dpy, XDefaultScreen(dpy));
  downs := 0;
  Pump;   { consume the map's Expose/Configure }
  downs := 0;

  { 3. a content press is reported to the app. }
  Press(200, 200, 200, 200);
  Release;
  Pump;
  if downs <> 1 then Fail('a content press was not reported as a mouse down');

  { 4. a title press is consumed, and the follow-up motion moves the window. }
  downs := 0;
  Press(100, 5, 0, 0);     { window is at (0,0), so root = window here }
  MoveTo(15, 25);
  Release;
  Pump;
  if downs <> 0 then Fail('a title press leaked a mouse down');
  XGetGeometry(dpy, win, @gr, @gx, @gy, @gw, @gh, @gbw, @gdep);
  { the window position is device pixels; the move was by a logical (15, 25). }
  if (gx <> 15 * host.Scale) or (gy <> 25 * host.Scale) then
    Fail('the title drag did not move the window');

  { 5. a corner press resizes: the server ConfigureNotify rebuilds the canvas. }
  Press(416, 256, 500, 500);   { bottom-right corner in window coords }
  MoveTo(530, 540);            { +30, +40 }
  Release;
  Pump;
  host.GetWindowSize(cwin, w, h);
  if (w <> 450) or (h <> 300) then Fail('the corner drag did not resize the window');

  host.CloseWindow(cwin);
  WriteLn('chrome ok (X3: resize math, hit consult, manual move and resize)');
end;

{** X4: the clipboard. ClipSet (through the pgclip hook the host wired) takes the
  CLIPBOARD selection; a separate requestor window then converts the selection,
  which exercises the host's SelectionRequest serving and the real server round
  trip, the path the host's own-selection shortcut skips. }
procedure CheckClipboard(host: TX11Host);
const
  Want = 'round trip clip';
var
  dpy: PDisplay;
  root, rw: TWindow;
  clipboard, utf8, prop: TAtom;
  e: TXEvent;
  ev: TPgEvent;
  at: TAtom;
  fmt: cint;
  n, after: culong;
  p: PByte;
  got: String;
  tries: LongInt;
  done: Boolean;
begin
  dpy := host.NativeDisplay;
  root := XRootWindow(dpy, XDefaultScreen(dpy));
  clipboard := XInternAtom(dpy, 'CLIPBOARD', TBool(0));
  utf8 := XInternAtom(dpy, 'UTF8_STRING', TBool(0));
  prop := XInternAtom(dpy, 'X11TEST_CLIP', TBool(0));
  rw := XCreateSimpleWindow(dpy, root, -20, -20, 1, 1, 0, 0, 0);

  ClipSet(Want);   { the host takes ownership of CLIPBOARD on its clip window }

  XConvertSelection(dpy, clipboard, utf8, prop, rw, CurrentTime);
  XFlush(dpy);

  got := '';
  done := False;
  for tries := 1 to 200 do begin
    { grab the paste reply for our window first, so the host's PollEvent (which
      pulls any event) cannot swallow it. }
    if XCheckTypedWindowEvent(dpy, rw, SelectionNotify, @e) then begin
      if e.xselection._property <> 0 then begin
        p := nil;
        if XGetWindowProperty(dpy, rw, prop, 0, $7FFFFFFF, TBool(1), utf8,
             @at, @fmt, @n, @after, @p) = Success then begin
          if (p <> nil) and (n > 0) then SetString(got, PChar(p), n);
          if p <> nil then XFree(p);
        end;
      end;
      done := True;
      break;
    end;
    { let the host serve the SelectionRequest our conversion raised. }
    host.PollEvent(ev);
    XSync(dpy, TBool(0));
    Sleep(2);
  end;

  XDestroyWindow(dpy, rw);
  if not done then Fail('no SelectionNotify for the paste');
  if got <> Want then Fail('clipboard serve returned "' + got + '"');
  WriteLn('clipboard ok (X4: CLIPBOARD serve and convert)');
end;

{** X2: synthesize X events on the host's own connection, then drain PollEvent
  and check each translates correctly. The events round-trip through the server
  and XLookupString, so this exercises the real input path headlessly. }
procedure CheckInput(host: TX11Host; id: TPgWindowId);
var
  dpy: PDisplay;
  win, root: TWindow;
  scr: LongInt;

  procedure Post(var e: TXEvent; kind: LongInt; mask: LongInt);
  begin
    e._type := kind;
    XSendEvent(dpy, win, TBool(0), mask, @e);
  end;

  procedure Button(kind, btn, x, y: LongInt; mask: LongInt);
  var e: TXEvent;
  begin
    FillChar(e, SizeOf(e), 0);
    e.xbutton.display := dpy; e.xbutton.window := win; e.xbutton.root := root;
    e.xbutton.same_screen := TBool(1); e.xbutton.send_event := TBool(1);
    { the x, y a press carries are device pixels; the arguments are logical, so
      scale them up by the host's factor. At scale 1 this is unchanged. }
    e.xbutton.button := btn;
    e.xbutton.x := x * host.Scale; e.xbutton.y := y * host.Scale;
    Post(e, kind, mask);
  end;

  procedure Motion(x, y: LongInt);
  var e: TXEvent;
  begin
    FillChar(e, SizeOf(e), 0);
    e.xmotion.display := dpy; e.xmotion.window := win; e.xmotion.root := root;
    e.xmotion.same_screen := TBool(1); e.xmotion.send_event := TBool(1);
    e.xmotion.x := x * host.Scale; e.xmotion.y := y * host.Scale;
    Post(e, MotionNotify, PointerMotionMask);
  end;

  procedure Key(sym: TKeySym);
  var e: TXEvent;
  begin
    FillChar(e, SizeOf(e), 0);
    e.xkey.display := dpy; e.xkey.window := win; e.xkey.root := root;
    e.xkey.same_screen := TBool(1); e.xkey.send_event := TBool(1);
    e.xkey.keycode := XKeysymToKeycode(dpy, sym); e.xkey.state := 0;
    Post(e, KeyPress, KeyPressMask);
  end;

  { map a spare keycode to sym, so a synthetic press produces sym whatever the
    server's default layout is, then post that press. Used for a non-ASCII key,
    to check the host returns UTF-8 text rather than a raw Latin-1 byte. }
  procedure KeyUtf8(sym: TKeySym);
  var
    e: TXEvent;
    mink, maxk, code: cint;
    ks: TKeySym;
  begin
    XDisplayKeycodes(dpy, @mink, @maxk);
    code := maxk;                 { the highest keycode, normally unused }
    ks := sym;
    XChangeKeyboardMapping(dpy, code, 1, @ks, 1);
    XSync(dpy, TBool(0));
    FillChar(e, SizeOf(e), 0);
    e.xkey.display := dpy; e.xkey.window := win; e.xkey.root := root;
    e.xkey.same_screen := TBool(1); e.xkey.send_event := TBool(1);
    e.xkey.keycode := code; e.xkey.state := 0;
    Post(e, KeyPress, KeyPressMask);
  end;

  procedure Configure(w, h: LongInt);
  var e: TXEvent;
  begin
    FillChar(e, SizeOf(e), 0);
    e.xconfigure.display := dpy; e.xconfigure.window := win; e.xconfigure.event := win;
    e.xconfigure.send_event := TBool(1);
    { a configure reports device pixels; the arguments are the logical size. }
    e.xconfigure.width := w * host.Scale; e.xconfigure.height := h * host.Scale;
    Post(e, ConfigureNotify, StructureNotifyMask);
  end;

  procedure CloseMsg;
  var e: TXEvent;
  begin
    FillChar(e, SizeOf(e), 0);
    e.xclient.display := dpy; e.xclient.window := win; e.xclient.send_event := TBool(1);
    e.xclient.message_type := XInternAtom(dpy, 'WM_PROTOCOLS', TBool(0));
    e.xclient.format := 32;
    e.xclient.data.l[0] := clong(XInternAtom(dpy, 'WM_DELETE_WINDOW', TBool(0)));
    Post(e, ClientMessage, 0);
  end;

const
  NewW = 460;
  NewH = 300;
var
  ev: TPgEvent;
  pass, w, h: LongInt;
  gotDown, gotWheel, gotMove, gotTab, gotText, gotResize, gotClose: Boolean;
  gotUtf8: Boolean;
  nameType: TAtom;
  nameFmt: cint;
  nameItems, nameAfter: culong;
  nameProp: PByte;
  nameGot: RawByteString;
begin
  dpy := host.NativeDisplay;
  win := host.NativeWindow(id);
  if (dpy = nil) or (win = 0) then Fail('no native handles');
  scr := XDefaultScreen(dpy);
  root := XRootWindow(dpy, scr);

  Button(ButtonPress, 1, 30, 40, ButtonPressMask);   { left down at (30,40) }
  Button(ButtonPress, 4, 0, 0, ButtonPressMask);     { wheel up }
  Motion(55, 66);
  Key(XK_Tab);                                        { a promised nav key }
  Key(XK_a);                                          { a text character }
  KeyUtf8(XK_eacute);                                 { a non-ASCII character }
  Configure(NewW, NewH);                              { a resize }
  CloseMsg;                                           { the close box }

  gotDown := False; gotWheel := False; gotMove := False;
  gotTab := False; gotText := False; gotResize := False; gotClose := False;
  gotUtf8 := False;

  { the events travel through the server; sync and drain a few passes so all of
    them are in the queue before we decide what is missing. }
  for pass := 1 to 5 do begin
    XSync(dpy, TBool(0));
    while host.PollEvent(ev) do
      case ev.Kind of
        peMouseDown:
          if (ev.Button = 0) and (ev.X = 30) and (ev.Y = 40) then gotDown := True
          else Fail('mouse down fields wrong');
        peMouseWheel:
          if ev.Wheel = 1 then gotWheel := True
          else Fail('wheel direction wrong');
        peMouseMove:
          if (ev.X = 55) and (ev.Y = 66) then gotMove := True;
        peKeyDown:
          if ev.Key = PgKeyTab then gotTab := True;
        peTextInput:
          if ev.Text = 'a' then gotText := True
          { U+00E9 is C3 A9 in UTF-8; compare the bytes so a string codepage
            cannot transcode the comparison. }
          else if (Length(ev.Text) = 2) and (Ord(ev.Text[1]) = $C3)
                  and (Ord(ev.Text[2]) = $A9) then gotUtf8 := True;
        peWindowResized:
          if (ev.W = NewW) and (ev.H = NewH) then gotResize := True;
        peWindowClose:
          gotClose := True;
      end;
  end;

  if not gotDown then Fail('no mouse-down event');
  if not gotWheel then Fail('no wheel event');
  if not gotMove then Fail('no motion event');
  if not gotTab then Fail('Tab did not map to a key scancode');
  if not gotText then Fail('the ''a'' key did not arrive as text');
  if not gotUtf8 then Fail('the non-ASCII key did not arrive as UTF-8');
  if not gotResize then Fail('ConfigureNotify did not report a resize');
  if not gotClose then Fail('WM_DELETE_WINDOW did not report a close');

  { the resize must have rebuilt the canvas to the new size }
  host.GetWindowSize(id, w, h);
  if (w <> NewW) or (h <> NewH) then Fail('the canvas did not follow the resize');

  { the title goes out as UTF-8 through _NET_WM_NAME: set one with a non-ASCII
    byte and read the property back. }
  host.SetTitle(id, 'caf' + Chr($C3) + Chr($A9));   { "cafe" with an acute e }
  XSync(dpy, TBool(0));
  nameProp := nil;
  if XGetWindowProperty(dpy, win, XInternAtom(dpy, '_NET_WM_NAME', TBool(0)),
       0, 1024, TBool(0), XInternAtom(dpy, 'UTF8_STRING', TBool(0)),
       @nameType, @nameFmt, @nameItems, @nameAfter, @nameProp) <> Success then
    Fail('could not read _NET_WM_NAME');
  SetString(nameGot, PChar(nameProp), nameItems);
  if nameProp <> nil then XFree(nameProp);
  if nameGot <> 'caf' + Chr($C3) + Chr($A9) then
    Fail('_NET_WM_NAME is not the UTF-8 title');

  WriteLn('input ok (X2: button, wheel, motion, keys, resize, close)');
end;

{ A host given a font path it cannot open must fall back to PgFindFont, not run
  with an invalid face, so a binary started from the wrong directory still draws
  text. Ready reflects the font that actually opened. }
procedure CheckFontFallback;
var
  h: TX11Host;
begin
  h := TX11Host.Create('/nonexistent/no-such-font.ttf', 15);
  if not h.Ready then begin
    WriteLn('font fallback failed: ', h.LastError);
    h.Free;
    Halt(1);
  end;
  h.Free;
  WriteLn('ok   a bad font path falls back to a found font');
end;

{$ENDIF}

var
  host: TX11Host;
  theme: TTheme;
  id: TPgWindowId;
  shot: Boolean;
  mem: TMemCanvas;
  px: PLongWord;
begin
  {$IFNDEF LINUX}
  WriteLn('x11: skipped (Linux only)');
  Halt(77);
  {$ENDIF}

  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TX11Host.Create(15);
  if not host.Ready then begin
    WriteLn('x11 host init failed: ', host.LastError);
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;

  id := host.OpenWindow('PGUI X11', WinW, WinH);
  if id = 0 then begin
    WriteLn('open window failed: ', host.LastError);
    theme.Free;
    host.Free;
    Halt(2);
  end;

  Redraw(host, theme, id);

  { read one content pixel back from the software canvas, so the check does not
    depend on the X server's framebuffer. It must be opaque after a full draw. }
  mem := TMemCanvas(host.CanvasOf(id));
  px := PLongWord(mem.Pixels);
  if ((px[(WinH div 2) * WinW + (WinW div 2)] shr 24) and $FF) <> $FF then begin
    WriteLn('canvas did not render an opaque frame');
    theme.Free;
    host.Free;
    Halt(1);
  end;

  if shot then begin
    if not host.SaveShot(id, 'build/x11.png') then begin
      WriteLn('screenshot failed');
      theme.Free;
      host.Free;
      Halt(1);
    end;
    WriteLn('wrote build/x11.png');
  end;

  { X2 and X3: drive synthetic input and chrome through the real server queue
    and check the translation. These resize and move windows, so they run after
    the shot is saved. }
  {$IFDEF LINUX}
  CheckInput(host, id);
  CheckChrome(host);
  CheckClipboard(host);
  CheckFontFallback;
  {$ENDIF}

  theme.Free;
  host.Free;
  WriteLn('ok');
end.
