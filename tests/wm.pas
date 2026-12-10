{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program wm;

{** The in-surface window manager (pgwm). All checks are pure geometry, no
  display: two overlapping windows, click-to-raise reordering the z-stack, a
  title-bar drag moving a window, a corner drag resizing it with a minimum-size
  clamp, and a press on the bare surface landing on no window. Exits non-zero on
  a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pghost, pgwm;

const
  TitleH = 20;   { the stub chrome: a title band this tall }
  Grip   = 8;    { and a resize grip this big in the bottom-right corner }

var
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

{ A stand-in chrome hit test: the top band drags, the bottom-right corner
  resizes, everything else is normal content. }
function StubHit(x, y, w, h: LongInt; user: Pointer): TPgHitKind;
begin
  if (x >= w - Grip) and (y >= h - Grip) then StubHit := phResizeBR
  else if y < TitleH then StubHit := phDrag
  else StubHit := phNormal;
end;

var
  mgr: TWindowManager;
  r:   TWmResult;
  b:   TRect;
  ids: TPgWindowIdArray;
begin
  mgr := TWindowManager.Create;

  { two windows; w2 opens on top of w1, overlapping it }
  mgr.AddWindow(1, Rect(0, 0, 200, 150));
  mgr.AddWindow(2, Rect(100, 100, 300, 260));
  mgr.SetHitTest(1, @StubHit, nil);
  mgr.SetHitTest(2, @StubHit, nil);

  Check(mgr.Count = 2, 'the manager holds both windows');
  Check(mgr.TopWindow = 2, 'the newest window opens on top');
  Check(mgr.WindowAt(150, 120) = 2, 'the top window wins an overlap');
  Check(mgr.WindowAt(50, 50) = 1, 'a point in only one window finds it');
  Check(mgr.WindowAt(500, 500) = 0, 'a point on the bare surface finds none');

  { click-to-raise: a press on w1 content brings it to the front }
  r := mgr.MouseDown(50, 50);
  Check(r.Action = wmPass, 'a press on content passes through');
  Check((r.Window = 1) and (r.LocalX = 50) and (r.LocalY = 50),
        'the press reports the window and local point');
  Check(mgr.TopWindow = 1, 'the pressed window is raised to the front');
  Check(mgr.WindowAt(150, 120) = 1, 'the overlap now finds the raised window');
  mgr.MouseUp(50, 50);

  { title-bar drag moves the window }
  r := mgr.MouseDown(10, 5);
  Check(r.Action = wmConsumed, 'a press on the title bar is consumed');
  Check(mgr.Dragging, 'the title press starts a drag');
  r := mgr.MouseMove(40, 35);
  Check(r.Action = wmConsumed, 'the move during a drag is consumed');
  mgr.GetBounds(1, b);
  Check((b.Left = 30) and (b.Top = 30) and (RectW(b) = 200) and (RectH(b) = 150),
        'the drag moves the window and keeps its size');
  r := mgr.MouseUp(40, 35);
  Check((r.Action = wmConsumed) and (not mgr.Dragging), 'the release ends the drag');

  { bottom-right corner drag resizes the window (now at 30,30,230,180) }
  r := mgr.MouseDown(228, 178);
  Check((r.Action = wmConsumed) and mgr.Dragging, 'a press on the grip starts a resize');
  mgr.MouseMove(260, 210);
  mgr.GetBounds(1, b);
  Check((b.Right = 260) and (b.Bottom = 210), 'the grip drag grows the window');

  { shrinking past the minimum clamps to MinW by MinH }
  mgr.MouseMove(40, 40);
  mgr.GetBounds(1, b);
  Check((RectW(b) = mgr.MinW) and (RectH(b) = mgr.MinH),
        'the resize clamps to the minimum size');
  mgr.MouseUp(40, 40);
  Check(not mgr.Dragging, 'the release ends the resize');

  { a press on the bare surface lands on no window }
  r := mgr.MouseDown(500, 500);
  Check(r.Action = wmNone, 'a press on the bare surface is handled by none');

  { ---- window states (M17.1) ---- }
  mgr.SetSurface(640, 480);

  { w2 is at (100,100,300,260); maximize fills the surface and remembers it }
  mgr.Maximize(2);
  Check(mgr.StateOf(2) = wsMaximized, 'maximize sets the maximized state');
  mgr.GetBounds(2, b);
  Check((b.Left = 0) and (b.Top = 0) and (b.Right = 640) and (b.Bottom = 480),
        'maximize fills the workspace');
  mgr.Maximize(2);     { the action again restores }
  Check(mgr.StateOf(2) = wsNormal, 'maximize again restores the normal state');
  mgr.GetBounds(2, b);
  Check((b.Left = 100) and (b.Top = 100) and (b.Right = 300) and (b.Bottom = 260),
        'restore returns the normal bounds');

  { collapse rolls w2 up to a title-bar height, keeping top-left and width }
  mgr.Collapse(2, TitleH);
  Check(mgr.StateOf(2) = wsCollapsed, 'collapse sets the collapsed state');
  mgr.GetBounds(2, b);
  Check((b.Left = 100) and (b.Top = 100) and (b.Right = 300) and (RectH(b) = TitleH),
        'collapse rolls the window up to the title bar');
  mgr.Collapse(2, TitleH);
  Check(mgr.StateOf(2) = wsNormal, 'collapse again unrolls the window');
  mgr.GetBounds(2, b);
  Check(RectH(b) = 160, 'the unrolled window has its full height back');

  { iconify hides w2 from the workspace: it answers no hit and lists as an icon }
  mgr.Iconify(2);
  Check(mgr.StateOf(2) = wsIconified, 'iconify sets the iconified state');
  Check(mgr.WindowAt(150, 120) = 0, 'an iconified window answers no hit');
  Check(mgr.Iconified(ids) = 1, 'the iconified window lists for the strip');
  Check((Length(ids) = 1) and (ids[0] = 2), 'the strip names the iconified window');
  mgr.Restore(2);
  Check(mgr.StateOf(2) = wsNormal, 'restore brings the iconified window back');
  Check(mgr.WindowAt(150, 120) = 2, 'the restored window answers a hit again');

  { iconify remembers a maximized window and restores it maximized }
  mgr.Maximize(2);
  mgr.Iconify(2);
  Check(mgr.StateOf(2) = wsIconified, 'a maximized window iconifies');
  mgr.Restore(2);
  Check(mgr.StateOf(2) = wsMaximized, 'restore returns it to the maximized state');
  mgr.Maximize(2);     { back to normal for the removal check below }

  { ---- focus distinct from the z-top (M17.2) ---- }
  { a click focuses; focus can then be set apart from the raised window }
  mgr.MouseDown(150, 120); mgr.MouseUp(150, 120);    { w2 clicked: top and focused }
  Check((mgr.TopWindow = 2) and (mgr.Focus = 2), 'a click raises and focuses');
  mgr.SetFocus(1);
  Check((mgr.Focus = 1) and (mgr.TopWindow = 2),
        'focus can sit on a window that is not the z-top');

  { cycling steps by a stable id order, wrapping, and raises the target }
  mgr.SetFocus(2);
  mgr.CycleFocus(True);
  Check((mgr.Focus = 1) and (mgr.TopWindow = 1), 'cycle focuses and raises the next window');
  mgr.CycleFocus(True);
  Check(mgr.Focus = 2, 'cycle wraps back to the first window');
  mgr.CycleFocus(False);
  Check(mgr.Focus = 1, 'cycle backward returns to the previous window');

  { cycling reaches an iconified window and restores it }
  mgr.SetFocus(1);
  mgr.Iconify(2);
  Check(mgr.StateOf(2) = wsIconified, 'the window is hidden before the cycle');
  mgr.CycleFocus(True);
  Check((mgr.Focus = 2) and (mgr.StateOf(2) = wsNormal),
        'cycling to an iconified window restores and focuses it');

  { ---- snap and tile on drag (M17.3) ---- }
  { the snap zones, as a pure function of the pointer and the 640x480 surface }
  Check(mgr.SnapZoneAt(5, 240) = snLeft, 'the left edge is the left snap zone');
  Check(mgr.SnapZoneAt(635, 240) = snRight, 'the right edge is the right snap zone');
  Check(mgr.SnapZoneAt(320, 5) = snTop, 'the top edge is the maximize snap zone');
  Check(mgr.SnapZoneAt(5, 5) = snTopLeft, 'a corner is a quadrant snap zone');
  Check(mgr.SnapZoneAt(635, 475) = snBottomRight, 'the far corner is its quadrant');
  Check(mgr.SnapZoneAt(320, 240) = snNone, 'the middle is no snap zone');
  Check((mgr.SnapRectFor(snLeft).Right = 320) and (mgr.SnapRectFor(snLeft).Bottom = 480),
        'the left snap rect is the left half');
  b := mgr.SnapRectFor(snTopRight);
  Check((b.Left = 320) and (b.Top = 0) and (b.Right = 640) and (b.Bottom = 240),
        'the top-right snap rect is that quadrant');

  { drag w1 by its title to the left edge: it tiles to the left half }
  mgr.SetBounds(1, Rect(50, 50, 250, 170));
  mgr.MouseDown(60, 55);                { title grab, offset (10, 5) }
  r := mgr.MouseMove(300, 100);
  Check(mgr.DragSnapZone = snNone, 'a drag in the middle previews no snap');
  mgr.MouseMove(5, 100);                { into the left snap zone }
  Check(mgr.DragSnapZone = snLeft, 'a drag to the left edge previews a left snap');
  mgr.MouseUp(5, 100);
  Check(mgr.StateOf(1) = wsSnapped, 'releasing in the zone snaps the window');
  mgr.GetBounds(1, b);
  Check((b.Left = 0) and (b.Right = 320) and (b.Bottom = 480),
        'the snapped window fills the left half');

  { drag the snapped window off the edge: it restores to its floating size }
  mgr.MouseDown(100, 5);
  mgr.MouseMove(300, 240);
  mgr.MouseUp(300, 240);
  Check(mgr.StateOf(1) = wsNormal, 'dragging a snapped window off the edge restores it');
  mgr.GetBounds(1, b);
  Check((RectW(b) = 200) and (RectH(b) = 120),
        'the restored window has its floating size back');

  { removing a window drops it from the stack }
  mgr.RemoveWindow(1);
  Check((mgr.Count = 1) and (mgr.TopWindow = 2), 'removing a window updates the stack');

  mgr.Free;

  if failures = 0 then WriteLn('all wm checks passed')
  else WriteLn(failures, ' wm check(s) failed');
  Halt(Ord(failures <> 0));
end.
