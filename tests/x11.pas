{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program x11;

{** X11 host, milestone X1: pixels on screen.

  It opens one window through TX11Host, draws the System 7 chrome and a line of
  text with the software canvas, blits the buffer with XPutImage, and (with --shot)
  saves build/x11.png and exits. To confirm the draw path ran independent of the X
  server's output, it reads one pixel back from the canvas.

  Linux only. Off Linux it prints a notice and exits 77, the skip code. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgcanvasmem, pgtheme, pghost, pghostx11, pgfontnative;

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

  host := TX11Host.Create('assets/fonts/DejaVuSans.ttf', 15);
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
    if host.SaveShot(id, 'build/x11.png') then
      WriteLn('wrote build/x11.png')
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

  WriteLn('window open (X1 has no input yet); exiting.');
  theme.Free;
  host.Free;
  WriteLn('ok');
end.
