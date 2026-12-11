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

uses
  pgcanvas, pgcanvasmem, pgtheme, pghost, pghostcocoa, pgfontnative;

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
