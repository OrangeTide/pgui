{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program embed;

{** The embedded backend (pghostembed) under TApp, headless.

  Two PGUI windows share one stub surface. The checks cover the embedded path
  end to end: the window-manager z-order the shell paints in, click-to-raise
  reordering it, a title-bar drag moving a window inside the surface, a content
  click routed through the surface offset to a real button that fires its
  callback, and an edge drag resizing a window so the shell re-lays it out.
  Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pghost, pgwm, pghostembed, pgtheme, pgui, pgapp;

type
  { a no-op surface with the stub text metrics the layout needs }
  TStubCanvas = class(TCanvas)
  protected
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
  end;

procedure TStubCanvas.DoApplyClip(const r: TRect); begin end;
procedure TStubCanvas.DoDisableClip; begin end;
procedure TStubCanvas.FillRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.FrameRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.HLine(x1, x2, y: LongInt; c: TColor); begin end;
procedure TStubCanvas.VLine(x, y1, y2: LongInt; c: TColor); begin end;
procedure TStubCanvas.DrawText(x, y: LongInt; const s: String; c: TColor); begin end;
function  TStubCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * 7; end;
function  TStubCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TStubCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;

var
  failures: LongInt = 0;
  clicked:  LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure OnGo(sender: TWidget); begin Inc(clicked); end;

function MouseEv(kind: TPgEventKind; x, y: LongInt): TPgEvent;
begin
  MouseEv := Default(TPgEvent);
  MouseEv.Kind := kind;
  MouseEv.X := x;
  MouseEv.Y := y;
end;

var
  cv:    TStubCanvas;
  host:  TEmbeddedHost;
  theme: TTheme;
  app:   TApp;
  w1, w2: TWindow;
  id1, id2: TPgWindowId;
  col:   TBox;
  btn:   TButton;
  order: TPgWindowIdArray;
  b, cbox, ibox: TRect;
  wc:    TWindowChrome;
  ev:    TPgEvent;
  cx, cy, ox, oy, rm, tbh, ty: LongInt;
begin
  cv := TStubCanvas.Create;
  host := TEmbeddedHost.Create(cv, 640, 480);
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);

  w1 := app.NewWindow('One', [wfClose, wfDrag, wfGrow, wfCollapse, wfMinimize], 200, 150);
  w2 := app.NewWindow('Two', [wfClose, wfDrag, wfGrow, wfCollapse, wfMinimize], 200, 150);
  id1 := app.HostId(w1);
  id2 := app.HostId(w2);

  { place the windows apart so the tests stay free of accidental overlap }
  host.SetWindowPosition(id1, 20, 20);
  host.SetWindowPosition(id2, 320, 20);

  { a button that fills the second window's content }
  col := TBox.Create(w2.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 10;
  btn := TButton.Create(col, 'Go', 0, 0, 120, 40);
  btn.SetPreferred(120, 40);
  btn.OnClick := @OnGo;

  app.PaintAll;   { lay the trees out }

  rm := theme.ResizeMargin;
  tbh := theme.TitleBarHeight;

  { the shell paints in the manager's back-to-front order: w1 then w2 on top }
  order := host.PaintOrder;
  Check(Length(order) = 2, 'the host reports both windows in paint order');
  Check((order[0] = id1) and (order[1] = id2), 'the newer window paints on top');

  { a content click reaches the button in w2 (on top, apart from w1) }
  host.Wm.GetBounds(id2, b);
  cx := b.Left + (btn.AbsRect.Left + btn.AbsRect.Right) div 2;
  cy := b.Top + (btn.AbsRect.Top + btn.AbsRect.Bottom) div 2;
  clicked := 0;
  host.PushEvent(MouseEv(peMouseDown, cx, cy));
  host.PushEvent(MouseEv(peMouseUp,   cx, cy));
  app.Pump;
  Check(clicked = 1, 'a content click fires the button in the right window');

  { click-to-raise: a press inside w1 content raises it above w2 }
  host.Wm.GetBounds(id1, b);
  host.PushEvent(MouseEv(peMouseDown, b.Left + 100, b.Top + tbh + 10));
  host.PushEvent(MouseEv(peMouseUp,   b.Left + 100, b.Top + tbh + 10));
  app.Pump;
  order := host.PaintOrder;
  Check((order[0] = id2) and (order[1] = id1), 'a press on w1 raises it to the top');

  { title-bar drag moves w1: press between the top resize margin and the title
    bottom, at the horizontal centre to miss the side margins and the boxes }
  host.Wm.GetBounds(id1, b);
  ox := b.Left; oy := b.Top;
  ty := b.Top + (rm + tbh) div 2;
  host.PushEvent(MouseEv(peMouseDown, b.Left + 100, ty));
  host.PushEvent(MouseEv(peMouseMove, b.Left + 140, ty + 40));
  host.PushEvent(MouseEv(peMouseUp,   b.Left + 140, ty + 40));
  app.Pump;
  host.Wm.GetBounds(id1, b);
  Check((b.Left = ox + 40) and (b.Top = oy + 40), 'a title drag moves the window');
  Check((RectW(b) = 200) and (RectH(b) = 150), 'the move keeps the window size');

  { an edge drag resizes w1 (now on top) and the shell re-lays it out }
  host.Wm.GetBounds(id1, b);
  host.PushEvent(MouseEv(peMouseDown, b.Right - 2, b.Bottom - 2));  { bottom-right grip }
  host.PushEvent(MouseEv(peMouseMove, b.Right + 60, b.Bottom + 40));
  host.PushEvent(MouseEv(peMouseUp,   b.Right + 60, b.Bottom + 40));
  app.Pump;
  host.GetWindowSize(id1, cx, cy);
  Check((cx = 260) and (cy = 190), 'an edge drag resizes the window');

  { ---- chrome boxes, strip, and keyboard cycling (M17.4) ---- }
  { a press on w2's collapse box rolls it up to its title bar }
  host.Wm.GetBounds(id2, b);
  wc.W := RectW(b); wc.H := RectH(b); wc.Flags := w2.Flags; wc.Active := True;
  cbox := theme.CollapseBoxRect(wc);
  host.PushEvent(MouseEv(peMouseDown, b.Left + (cbox.Left + cbox.Right) div 2,
                                      b.Top + (cbox.Top + cbox.Bottom) div 2));
  host.PushEvent(MouseEv(peMouseUp, b.Left + (cbox.Left + cbox.Right) div 2,
                                    b.Top + (cbox.Top + cbox.Bottom) div 2));
  app.Pump;
  Check(host.Wm.StateOf(id2) = wsCollapsed, 'a collapse-box press rolls the window up');
  host.Wm.GetBounds(id2, b);
  Check(RectH(b) = tbh, 'the collapsed window is its title-bar tall');

  { a press on w1's iconify box hides it; it drops from the paint order }
  host.Wm.GetBounds(id1, b);
  wc.W := RectW(b); wc.H := RectH(b); wc.Flags := w1.Flags; wc.Active := True;
  ibox := theme.IconifyBoxRect(wc);
  host.PushEvent(MouseEv(peMouseDown, b.Left + (ibox.Left + ibox.Right) div 2,
                                      b.Top + (ibox.Top + ibox.Bottom) div 2));
  host.PushEvent(MouseEv(peMouseUp, b.Left + (ibox.Left + ibox.Right) div 2,
                                    b.Top + (ibox.Top + ibox.Bottom) div 2));
  app.Pump;
  Check(host.Wm.StateOf(id1) = wsIconified, 'an iconify-box press hides the window');
  order := host.PaintOrder;
  for cx := 0 to High(order) do
    if order[cx] = id1 then Check(False, 'an iconified window is not in the paint order');

  { a press on its strip icon restores it (the strip sits along the bottom) }
  host.PushEvent(MouseEv(peMouseDown, 60, 470));
  host.PushEvent(MouseEv(peMouseUp,   60, 470));
  app.Pump;
  Check(host.Wm.StateOf(id1) = wsNormal, 'a strip-icon press restores the window');

  { Ctrl+Tab cycles the window focus }
  ev := Default(TPgEvent);
  ev.Kind := peKeyDown; ev.Ctrl := True; ev.Key := PgKeyTab;
  host.Wm.SetFocus(id1);
  host.PushEvent(ev);
  app.Pump;
  Check(host.Wm.Focus = id2, 'Ctrl+Tab moves focus to the next window');

  app.Free;
  theme.Free;
  host.Free;
  cv.Free;

  if failures = 0 then WriteLn('all embed checks passed')
  else WriteLn(failures, ' embed check(s) failed');
  Halt(Ord(failures <> 0));
end.
