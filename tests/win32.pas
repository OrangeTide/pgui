{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program win32;

{** Win32 host, milestones W1 and W2: pixels on screen, and input.

  It opens one window through TWin32Host, draws the System 7 chrome and a line of
  text with the software canvas, blits the buffer with StretchDIBits, and (with
  --shot) saves build/win/win32.png and exits. To confirm the draw path ran
  independent of the window server's output, it reads one pixel back from the
  canvas.

  W2 adds CheckInput: it posts window messages (a button, the wheel, motion, keys,
  a resize, and WM_CLOSE) to the real window with SendMessage, then drains
  PollEvent and asserts each one translates to the right TPgEvent. The messages run
  through the host's window procedure, so this is the true input path.

  Windows only (cross-built to Win64, run under Wine). Off Windows it prints a
  notice and exits 77, the skip code. }

{$mode objfpc}{$H+}

uses
  {$IFDEF WINDOWS}windows,{$ENDIF}
  sysutils, pgcanvas, pgcanvasmem, pgtheme, pghost, pghostwin32, pgfontnative;

const
  WinW = 420;
  WinH = 260;

procedure Redraw(host: TWin32Host; theme: TTheme; id: TPgWindowId);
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
  wc.Title := 'PGUI Win32';
  wc.Flags := [wfClose, wfZoom, wfGrow, wfDrag];
  wc.Active := True;

  theme.DrawWindow(cv, wc);
  cr := theme.ContentRect(wc);
  cv.DrawText(cr.Left + 8, cr.Top + 8, 'Win32 host, W1: pixels on screen.', clBlack);
  cv.DrawText(cr.Left + 8, cr.Top + 28, 'Software canvas, StretchDIBits, no SDL.', clDkGray);

  host.Present(id);
end;

{$IFDEF WINDOWS}
procedure Fail(const msg: String);
begin
  WriteLn('win32 input check failed: ', msg);
  Halt(1);
end;

function LParam2(x, y: LongInt): LPARAM;
begin
  LParam2 := LPARAM((y and $FFFF) shl 16) or LPARAM(x and $FFFF);
end;

{ a chrome hit test for the W3 check: the top strip drags, the bottom-right corner
  resizes, the rest is normal content. }
function TestHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
begin
  if y < 20 then TestHit := phDrag
  else if (x >= w - 12) and (y >= h - 12) then TestHit := phResizeBR
  else TestHit := phNormal;
end;

{** W3: the borderless chrome. The window is a frameless WS_POPUP, and WM_NCHITTEST
  maps the chrome hit test to the non-client codes so Windows runs its own move and
  resize loop; a WM_GETMINMAXINFO clamp sets the minimum size. The live loop needs a
  real pointer, so what is checked headlessly is the NCHITTEST mapping, the clamp,
  and that the window is frameless. }
procedure CheckChrome(host: TWin32Host; id: TPgWindowId);
var
  h: HWND;
  wr: TRect;
  mmi: MINMAXINFO;
  style: LONG_PTR;

  { cx, cy are logical client offsets; the window rect is device pixels, so scale
    the offset by the host factor. At scale 1 this is unchanged. }
  function NcHit(cx, cy: LongInt): LRESULT;
  begin
    GetWindowRect(h, @wr);
    NcHit := SendMessage(h, WM_NCHITTEST, 0,
      LParam2(wr.Left + cx * host.Scale, wr.Top + cy * host.Scale));
  end;

begin
  h := host.NativeWindow(id);
  if h = 0 then Fail('no native window handle');
  host.SetHitTest(id, @TestHit, nil);

  if NcHit(WinW div 2, 5) <> HTCAPTION then Fail('title did not map to HTCAPTION');
  if NcHit(WinW - 6, WinH - 6) <> HTBOTTOMRIGHT then
    Fail('corner did not map to HTBOTTOMRIGHT');
  if NcHit(WinW div 2, WinH div 2) <> HTCLIENT then
    Fail('content did not map to HTCLIENT');

  FillChar(mmi, SizeOf(mmi), 0);
  SendMessage(h, WM_GETMINMAXINFO, 0, LPARAM(@mmi));
  { the clamp is in device pixels: the logical minimum times the scale. }
  if (mmi.ptMinTrackSize.x <> 140 * host.Scale)
     or (mmi.ptMinTrackSize.y <> 100 * host.Scale) then
    Fail('the min-size clamp was not applied');

  style := GetWindowLongPtr(h, GWL_STYLE);
  if (style and WS_POPUP) = 0 then Fail('the window is not WS_POPUP');
  if (style and WS_CAPTION) = WS_CAPTION then Fail('the window has a caption');

  WriteLn('chrome ok (W3: NCHITTEST map, min clamp, borderless)');
end;

{** W2: post window messages to the real window, then drain PollEvent and check
  each translates. The messages run through the host's window procedure, so this
  exercises the true input path. }
procedure CheckInput(host: TWin32Host; id: TPgWindowId);
const
  NewW = 460;
  NewH = 300;
var
  h: HWND;
  ev: TPgEvent;
  w, hh: LongInt;
  gotDown, gotWheel, gotMove, gotTab, gotText, gotResize, gotClose: Boolean;
  gotEmoji: Boolean;
  wbuf: array[0..63] of WideChar;
  wlen: LongInt;
  titleUtf8: RawByteString;
begin
  h := host.NativeWindow(id);
  if h = 0 then Fail('no native window handle');

  { mouse coordinates are device pixels; the literals are logical, so scale them.
    At scale 1 these are unchanged. }
  SendMessage(h, WM_LBUTTONDOWN, 0, LParam2(30 * host.Scale, 40 * host.Scale));
  SendMessage(h, WM_MOUSEWHEEL, WPARAM(WHEEL_DELTA shl 16), 0);   { wheel up }
  SendMessage(h, WM_MOUSEMOVE, 0, LParam2(55 * host.Scale, 66 * host.Scale));
  SendMessage(h, WM_KEYDOWN, VK_TAB, 0);                          { a nav key }
  { WM_CHAR is text, so post it the Unicode way: SendMessageW passes the UTF-16
    code units through to the Unicode window without an ANSI round trip. }
  SendMessageW(h, WM_CHAR, Ord('a'), 0);                          { a text char }
  SendMessageW(h, WM_CHAR, $D83D, 0); { an astral char, U+1F600, as a UTF-16 }
  SendMessageW(h, WM_CHAR, $DE00, 0); { surrogate pair: high half then low half }
  { a WM_SIZE carries the device client size; the logical size is NewW by NewH. }
  SendMessage(h, WM_SIZE, SIZE_RESTORED, LParam2(NewW * host.Scale, NewH * host.Scale));
  SendMessage(h, WM_CLOSE, 0, 0);                                 { the close box }

  gotDown := False; gotWheel := False; gotMove := False;
  gotTab := False; gotText := False; gotResize := False; gotClose := False;
  gotEmoji := False;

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
        { U+1F600 is F0 9F 98 80 in UTF-8; compare the bytes directly so a string
          codepage does not transcode the comparison. }
        else if (Length(ev.Text) = 4) and (Ord(ev.Text[1]) = $F0)
                and (Ord(ev.Text[2]) = $9F) and (Ord(ev.Text[3]) = $98)
                and (Ord(ev.Text[4]) = $80) then gotEmoji := True;
      peWindowResized:
        if (ev.W = NewW) and (ev.H = NewH) then gotResize := True;
      peWindowClose:
        gotClose := True;
    end;

  if not gotDown then Fail('no mouse-down event');
  if not gotWheel then Fail('no wheel event');
  if not gotMove then Fail('no motion event');
  if not gotTab then Fail('Tab did not map to a key scancode');
  if not gotText then Fail('the ''a'' key did not arrive as text');
  if not gotEmoji then Fail('the surrogate pair did not combine into one char');
  if not gotResize then Fail('WM_SIZE did not report a resize');
  if not gotClose then Fail('WM_CLOSE did not report a close');

  host.GetWindowSize(id, w, hh);
  if (w <> NewW) or (hh <> NewH) then Fail('the canvas did not follow the resize');

  { the title goes out as UTF-8: set one with an astral character (U+1F600) and
    read the native UTF-16 title back, re-encoded to UTF-8, to confirm it round
    trips rather than being mangled through an ANSI path. U+1F600 is F0 9F 98 80;
    compare the bytes so a string codepage does not transcode the comparison. }
  host.SetTitle(id, 'A' + #$F0#$9F#$98#$80);
  FillChar(wbuf, SizeOf(wbuf), 0);
  wlen := GetWindowTextW(h, @wbuf[0], Length(wbuf));
  titleUtf8 := UTF8Encode(WideCharLenToString(@wbuf[0], wlen));
  if (Length(titleUtf8) <> 5) or (Ord(titleUtf8[1]) <> $41)
     or (Ord(titleUtf8[2]) <> $F0) or (Ord(titleUtf8[3]) <> $9F)
     or (Ord(titleUtf8[4]) <> $98) or (Ord(titleUtf8[5]) <> $80) then
    Fail('the window title did not round trip as UTF-8');

  WriteLn('input ok (W2: button, wheel, motion, keys, resize, close)');
end;
{$ENDIF}

var
  host: TWin32Host;
  theme: TTheme;
  id: TPgWindowId;
  shot: Boolean;
  mem: TMemCanvas;
  px: PLongWord;
begin
  {$IFNDEF WINDOWS}
  WriteLn('win32: skipped (Windows only)');
  Halt(77);
  {$ENDIF}

  shot := (ParamCount >= 1) and (ParamStr(1) = '--shot');

  host := TWin32Host.Create(15);
  if not host.Ready then begin
    WriteLn('win32 host init failed: ', host.LastError);
    host.Free;
    Halt(2);
  end;
  theme := TSystem7Theme.Create;

  id := host.OpenWindow('PGUI Win32', WinW, WinH);
  if id = 0 then begin
    WriteLn('open window failed: ', host.LastError);
    theme.Free;
    host.Free;
    Halt(2);
  end;

  Redraw(host, theme, id);

  { read one content pixel back from the software canvas, so the check does not
    depend on the window server's framebuffer. It must be opaque after a full draw. }
  mem := TMemCanvas(host.CanvasOf(id));
  px := PLongWord(mem.Pixels);
  if ((px[(WinH div 2) * WinW + (WinW div 2)] shr 24) and $FF) <> $FF then begin
    WriteLn('canvas did not render an opaque frame');
    theme.Free;
    host.Free;
    Halt(1);
  end;

  if shot then begin
    if not host.SaveShot(id, 'build/win/win32.png') then begin
      WriteLn('screenshot failed');
      theme.Free;
      host.Free;
      Halt(1);
    end;
    WriteLn('wrote build/win/win32.png');
  end;

  { W2 and W3: drive synthetic input and chrome through the window procedure and
    check the translation. CheckInput resizes the window, so it runs last (after
    the shot and after the chrome check, which wants the original size). }
  {$IFDEF WINDOWS}
  CheckChrome(host, id);
  CheckInput(host, id);
  {$ENDIF}

  theme.Free;
  host.Free;
  WriteLn('ok');
end.
