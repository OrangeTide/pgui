{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgwm;

{** The in-surface window manager.

  In the native backend each PGUI window is a real OS window, and the OS window
  manager owns geometry, stacking, drag-move, and resize. The embedded backend
  has none of that: many PGUI windows share one surface a game owns, so PGUI must
  manage them itself. This unit is that manager.

  It is pure geometry. It holds an ordered list of window frames (a rect and the
  chrome's hit test per window), keeps the z-order, and runs the interaction
  state machine for click-to-raise, title-bar drag-move, and edge or corner
  resize. It names no host and no canvas, so it drives headless under a plain
  test and the embedded host layers compositing and event delivery on top.

  The native host never uses this; it always delegates to the OS. Only the
  embedded host does its own window management, through this. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pghost;

const
  WmDefaultMinW = 80;   { a window will not resize smaller than this }
  WmDefaultMinH = 48;
  WmDefaultSnapMargin = 16;   { how near an edge a drag snaps }

type
  {** What the WM did with a surface event. wmPass means the event falls to the
    window's content at LocalX/LocalY; wmConsumed means the WM handled it as a
    raise, move, or resize, and the content must not see it. wmNone means the
    event landed on no window (the bare surface). }
  TWmAction = (wmNone, wmPass, wmConsumed);

  TWmResult = record
    Window: TPgWindowId;
    LocalX, LocalY: LongInt;
    Action: TWmAction;
  end;

  TWmDrag = (wdNone, wdMove, wdResize);

  {** A window's display state. wsNormal is a plain floating window; wsCollapsed is
    the System 7 window-shade, rolled up to its title bar; wsMaximized fills the
    surface; wsIconified is hidden from the workspace, shown only as an icon;
    wsSnapped is tiled to a surface half or quadrant by a drag to an edge. }
  TWmWinState = (wsNormal, wsCollapsed, wsMaximized, wsIconified, wsSnapped);

  {** Where a drag to a surface edge snaps a window. The side edges give halves,
    the corners give quadrants, and the top edge maximizes. }
  TWmSnap = (snNone, snLeft, snRight, snTop,
             snTopLeft, snTopRight, snBottomLeft, snBottomRight);

  TWmFrame = record
    Id:           TPgWindowId;
    Bounds:       TRect;
    HitProc:      TPgHitTest;
    HitUser:      Pointer;
    InUse:        Boolean;
    State:        TWmWinState;
    NormalBounds: TRect;        { the restore target for maximize, collapse, snap }
    CollapsedH:   LongInt;      { the shade height when collapsed }
    PreIconState: TWmWinState;  { the state to return to when de-iconified }
    SnapZone:     TWmSnap;      { the edge a snapped window is tiled to }
    TitleBarH:    LongInt;      { the collapsed height, from the chrome }
  end;

  {** The window manager. Frames are stored back-to-front: index 0 is the
    bottommost window, High(FFrames) the topmost. }
  TWindowManager = class
  private
    FFrames:   array of TWmFrame;
    FDrag:     TWmDrag;
    FDragId:   TPgWindowId;
    FDragKind: TPgHitKind;    { which edge or corner, for a resize }
    FGrabX, FGrabY: LongInt;  { pointer offset inside the window at a move grab }
    FMinW, FMinH:   LongInt;
    FSurfW, FSurfH: LongInt;   { the workspace size, for maximize }
    FFocus:         TPgWindowId;  { the focused window, apart from the z-top }
    FSnapMargin:    LongInt;      { the edge-zone thickness for snapping }
    FDragSnap:      TWmSnap;      { the snap zone under the pointer during a move }
    function IndexOf(id: TPgWindowId): LongInt;
    function TopAt(x, y: LongInt): LongInt;    { z-index of the topmost window at a point, or -1 }
    procedure BringIndexToFront(idx: LongInt);
    procedure ApplyResize(idx, x, y: LongInt);
    procedure ApplySnap(idx: LongInt; zone: TWmSnap);
    procedure UnsnapForDrag(idx, x, y: LongInt);
  public
    constructor Create;

    {** add a window on top of the stack. False if the id is already present. }
    function AddWindow(id: TPgWindowId; const bounds: TRect): Boolean;
    procedure RemoveWindow(id: TPgWindowId);
    procedure SetBounds(id: TPgWindowId; const bounds: TRect);
    function GetBounds(id: TPgWindowId; out bounds: TRect): Boolean;
    procedure SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
    {** the window's collapsed height, so a collapse-box click can roll it up to
      its title bar without the manager knowing the theme. }
    procedure SetTitleBarHeight(id: TPgWindowId; h: LongInt);

    {** set the workspace size, so maximize has an extent to fill. }
    procedure SetSurface(w, h: LongInt);
    {** a window's display state (wsNormal when the window is unknown). }
    function StateOf(id: TPgWindowId): TWmWinState;
    {** maximize the window to the workspace, or restore it if already maximized
      (a toggle). Remembers the normal bounds to restore to. }
    procedure Maximize(id: TPgWindowId);
    {** roll the window up to collapsedH (its title bar), or unroll it if already
      collapsed (a toggle). }
    procedure Collapse(id: TPgWindowId; collapsedH: LongInt);
    {** hide the window from the workspace, leaving only its icon. No effect if it
      is already iconified; restore it with Restore. }
    procedure Iconify(id: TPgWindowId);
    {** return a window to its normal, maximized, or collapsed state, as it was
      before it was iconified, collapsed, or maximized. }
    procedure Restore(id: TPgWindowId);
    {** the iconified windows, bottom-to-top, for the icon strip. Returns the
      count; ids is set to that length. }
    function Iconified(out ids: TPgWindowIdArray): LongInt;

    {** the focused window, apart from the z-order, so an always-on-top window can
      sit above the focused one without taking its active look. 0 for none. }
    function Focus: TPgWindowId;
    {** focus a window without changing the z-order. }
    procedure SetFocus(id: TPgWindowId);
    {** focus and raise the next window in a stable round-robin (by id), wrapping.
      The cycle reaches iconified windows: cycling to one restores it. }
    procedure CycleFocus(forward: Boolean);

    {** the snap zone a pointer at (x, y) is in, by the surface edges and the snap
      margin. snNone when the pointer is away from every edge. }
    function SnapZoneAt(x, y: LongInt): TWmSnap;
    {** the target rect for a snap zone: a half, a quadrant, or the full surface. }
    function SnapRectFor(zone: TWmSnap): TRect;
    {** the snap zone under the pointer during a move drag, for the preview; snNone
      when no move drag is active or the pointer is away from the edges. }
    function DragSnapZone: TWmSnap;

    property SnapMargin: LongInt read FSnapMargin write FSnapMargin;

    {** raise a window to the top of the z-order. }
    procedure BringToFront(id: TPgWindowId);
    {** the topmost window containing a point, or 0 for none. }
    function WindowAt(x, y: LongInt): TPgWindowId;
    {** the frontmost window, or 0 when there is none. }
    function TopWindow: TPgWindowId;
    function Count: LongInt;

    {** enumerate frames back-to-front for compositing: z = 0 is the bottom,
      z = Count - 1 the top. False when z is out of range. }
    function FrameByZ(z: LongInt; out f: TWmFrame): Boolean;

    {** feed a surface-global pointer event; the result says whether the content
      should see it, and in which window and local coordinates. }
    function MouseDown(x, y: LongInt): TWmResult;
    function MouseMove(x, y: LongInt): TWmResult;
    function MouseUp(x, y: LongInt): TWmResult;

    {** True while a move or resize drag is in progress. }
    function Dragging: Boolean;

    property MinW: LongInt read FMinW write FMinW;
    property MinH: LongInt read FMinH write FMinH;
  end;

implementation

const
  { the hit kinds that pull each edge, for a resize }
  LeftKinds:   set of TPgHitKind = [phResizeTL, phResizeL, phResizeBL];
  RightKinds:  set of TPgHitKind = [phResizeTR, phResizeR, phResizeBR];
  TopKinds:    set of TPgHitKind = [phResizeTL, phResizeT, phResizeTR];
  BottomKinds: set of TPgHitKind = [phResizeBL, phResizeB, phResizeBR];

constructor TWindowManager.Create;
begin
  inherited Create;
  FDrag := wdNone;
  FDragId := 0;
  FMinW := WmDefaultMinW;
  FMinH := WmDefaultMinH;
  FSnapMargin := WmDefaultSnapMargin;
  FDragSnap := snNone;
end;

function TWindowManager.IndexOf(id: TPgWindowId): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FFrames) do
    if FFrames[i].InUse and (FFrames[i].Id = id) then exit(i);
  IndexOf := -1;
end;

function TWindowManager.TopAt(x, y: LongInt): LongInt;
var
  i: LongInt;
begin
  for i := High(FFrames) downto 0 do
    if FFrames[i].InUse and (FFrames[i].State <> wsIconified)
       and PtInRect(FFrames[i].Bounds, Pt(x, y)) then exit(i);
  TopAt := -1;
end;

procedure TWindowManager.BringIndexToFront(idx: LongInt);
var
  f: TWmFrame;
  i: LongInt;
begin
  if (idx < 0) or (idx >= High(FFrames)) then exit;   { absent or already on top }
  f := FFrames[idx];
  for i := idx to High(FFrames) - 1 do
    FFrames[i] := FFrames[i + 1];
  FFrames[High(FFrames)] := f;
end;

function TWindowManager.AddWindow(id: TPgWindowId; const bounds: TRect): Boolean;
var
  f: TWmFrame;
begin
  if (id = 0) or (IndexOf(id) >= 0) then exit(False);
  FillChar(f, SizeOf(f), 0);
  f.Id := id;
  f.Bounds := bounds;
  f.NormalBounds := bounds;
  f.State := wsNormal;
  f.InUse := True;
  SetLength(FFrames, Length(FFrames) + 1);
  FFrames[High(FFrames)] := f;     { newest on top }
  if FFocus = 0 then FFocus := id; { the first window takes focus }
  AddWindow := True;
end;

procedure TWindowManager.RemoveWindow(id: TPgWindowId);
var
  idx, i: LongInt;
begin
  idx := IndexOf(id);
  if idx < 0 then exit;
  for i := idx to High(FFrames) - 1 do
    FFrames[i] := FFrames[i + 1];
  SetLength(FFrames, Length(FFrames) - 1);
  if FDragId = id then begin FDrag := wdNone; FDragId := 0; end;
  { focus falls to the new top window when the focused one is gone }
  if FFocus = id then FFocus := TopWindow;
end;

procedure TWindowManager.SetBounds(id: TPgWindowId; const bounds: TRect);
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx >= 0 then begin
    FFrames[idx].Bounds := bounds;
    { a normal window's bounds are also its restore target }
    if FFrames[idx].State = wsNormal then FFrames[idx].NormalBounds := bounds;
  end;
end;

function TWindowManager.GetBounds(id: TPgWindowId; out bounds: TRect): Boolean;
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx < 0 then begin bounds := Rect(0, 0, 0, 0); exit(False); end;
  bounds := FFrames[idx].Bounds;
  GetBounds := True;
end;

procedure TWindowManager.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx >= 0 then begin
    FFrames[idx].HitProc := proc;
    FFrames[idx].HitUser := user;
  end;
end;

procedure TWindowManager.SetTitleBarHeight(id: TPgWindowId; h: LongInt);
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx >= 0 then FFrames[idx].TitleBarH := h;
end;

procedure TWindowManager.SetSurface(w, h: LongInt);
begin
  FSurfW := w;
  FSurfH := h;
end;

function TWindowManager.StateOf(id: TPgWindowId): TWmWinState;
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx < 0 then StateOf := wsNormal else StateOf := FFrames[idx].State;
end;

{ the collapsed rect: the normal top-left and width, rolled up to collapsedH. }
function CollapsedRect(const nb: TRect; collapsedH: LongInt): TRect;
begin
  CollapsedRect := Rect(nb.Left, nb.Top, nb.Right, nb.Top + collapsedH);
end;

procedure TWindowManager.Maximize(id: TPgWindowId);
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx < 0 then exit;
  if FFrames[idx].State = wsMaximized then begin Restore(id); exit; end;
  if FFrames[idx].State = wsNormal then
    FFrames[idx].NormalBounds := FFrames[idx].Bounds;
  FFrames[idx].State := wsMaximized;
  FFrames[idx].Bounds := Rect(0, 0, FSurfW, FSurfH);
end;

procedure TWindowManager.Collapse(id: TPgWindowId; collapsedH: LongInt);
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx < 0 then exit;
  if FFrames[idx].State = wsCollapsed then begin Restore(id); exit; end;
  if FFrames[idx].State = wsNormal then
    FFrames[idx].NormalBounds := FFrames[idx].Bounds;
  FFrames[idx].CollapsedH := collapsedH;
  FFrames[idx].State := wsCollapsed;
  FFrames[idx].Bounds := CollapsedRect(FFrames[idx].NormalBounds, collapsedH);
end;

procedure TWindowManager.Iconify(id: TPgWindowId);
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx < 0 then exit;
  if FFrames[idx].State = wsIconified then exit;   { already hidden }
  if FFrames[idx].State = wsNormal then
    FFrames[idx].NormalBounds := FFrames[idx].Bounds;
  FFrames[idx].PreIconState := FFrames[idx].State;
  FFrames[idx].State := wsIconified;
  { a drag in progress on this window ends when it vanishes }
  if FDragId = id then begin FDrag := wdNone; FDragId := 0; end;
end;

procedure TWindowManager.Restore(id: TPgWindowId);
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx < 0 then exit;
  case FFrames[idx].State of
    wsMaximized, wsCollapsed, wsSnapped:
      begin
        FFrames[idx].State := wsNormal;
        FFrames[idx].Bounds := FFrames[idx].NormalBounds;
      end;
    wsIconified:
      case FFrames[idx].PreIconState of
        wsMaximized:
          begin
            FFrames[idx].State := wsMaximized;
            FFrames[idx].Bounds := Rect(0, 0, FSurfW, FSurfH);
          end;
        wsCollapsed:
          begin
            FFrames[idx].State := wsCollapsed;
            FFrames[idx].Bounds :=
              CollapsedRect(FFrames[idx].NormalBounds, FFrames[idx].CollapsedH);
          end;
        wsSnapped:
          begin
            FFrames[idx].State := wsSnapped;
            FFrames[idx].Bounds := SnapRectFor(FFrames[idx].SnapZone);
          end;
      else
        begin
          FFrames[idx].State := wsNormal;
          FFrames[idx].Bounds := FFrames[idx].NormalBounds;
        end;
      end;
  end;
end;

function TWindowManager.Iconified(out ids: TPgWindowIdArray): LongInt;
var
  i, n: LongInt;
begin
  n := 0;
  SetLength(ids, Length(FFrames));
  for i := 0 to High(FFrames) do
    if FFrames[i].InUse and (FFrames[i].State = wsIconified) then begin
      ids[n] := FFrames[i].Id;
      Inc(n);
    end;
  SetLength(ids, n);
  Iconified := n;
end;

function TWindowManager.Focus: TPgWindowId;
begin
  Focus := FFocus;
end;

procedure TWindowManager.SetFocus(id: TPgWindowId);
begin
  if IndexOf(id) >= 0 then FFocus := id;
end;

procedure TWindowManager.CycleFocus(forward: Boolean);
var
  order: TPgWindowIdArray;
  i, j, n, cur: LongInt;
  tmp: TPgWindowId;
  target: TPgWindowId;
begin
  { the stable cycle order is by id, so raising a window does not reshuffle it }
  n := 0;
  SetLength(order, Length(FFrames));
  for i := 0 to High(FFrames) do
    if FFrames[i].InUse then begin order[n] := FFrames[i].Id; Inc(n); end;
  SetLength(order, n);
  if n = 0 then exit;
  for i := 1 to n - 1 do           { insertion sort, ascending by id }
    for j := i downto 1 do
      if order[j] < order[j - 1] then begin
        tmp := order[j]; order[j] := order[j - 1]; order[j - 1] := tmp;
      end else break;

  cur := -1;
  for i := 0 to n - 1 do if order[i] = FFocus then begin cur := i; break; end;
  if forward then cur := (cur + 1) mod n
  else cur := (cur - 1 + n) mod n;
  target := order[cur];

  if StateOf(target) = wsIconified then Restore(target);
  BringToFront(target);
  FFocus := target;
end;

function TWindowManager.SnapZoneAt(x, y: LongInt): TWmSnap;
var
  nearL, nearR, nearT, nearB: Boolean;
begin
  SnapZoneAt := snNone;
  if (FSurfW <= 0) or (FSurfH <= 0) then exit;
  nearL := x <= FSnapMargin;
  nearR := x >= FSurfW - FSnapMargin;
  nearT := y <= FSnapMargin;
  nearB := y >= FSurfH - FSnapMargin;
  if nearT and nearL then SnapZoneAt := snTopLeft
  else if nearT and nearR then SnapZoneAt := snTopRight
  else if nearB and nearL then SnapZoneAt := snBottomLeft
  else if nearB and nearR then SnapZoneAt := snBottomRight
  else if nearL then SnapZoneAt := snLeft
  else if nearR then SnapZoneAt := snRight
  else if nearT then SnapZoneAt := snTop;
  { the bottom edge alone does nothing }
end;

function TWindowManager.SnapRectFor(zone: TWmSnap): TRect;
var
  hw, hh: LongInt;
begin
  hw := FSurfW div 2;
  hh := FSurfH div 2;
  case zone of
    snLeft:        SnapRectFor := Rect(0, 0, hw, FSurfH);
    snRight:       SnapRectFor := Rect(hw, 0, FSurfW, FSurfH);
    snTop:         SnapRectFor := Rect(0, 0, FSurfW, FSurfH);
    snTopLeft:     SnapRectFor := Rect(0, 0, hw, hh);
    snTopRight:    SnapRectFor := Rect(hw, 0, FSurfW, hh);
    snBottomLeft:  SnapRectFor := Rect(0, hh, hw, FSurfH);
    snBottomRight: SnapRectFor := Rect(hw, hh, FSurfW, FSurfH);
  else
    SnapRectFor := Rect(0, 0, 0, 0);
  end;
end;

function TWindowManager.DragSnapZone: TWmSnap;
begin
  if FDrag = wdMove then DragSnapZone := FDragSnap else DragSnapZone := snNone;
end;

{ Tile a window to a snap zone, remembering its floating bounds to restore to.
  The top edge maximizes; the others snap to a half or a quadrant. }
procedure TWindowManager.ApplySnap(idx: LongInt; zone: TWmSnap);
begin
  if zone = snNone then exit;
  if FFrames[idx].State = wsNormal then
    FFrames[idx].NormalBounds := FFrames[idx].Bounds;
  if zone = snTop then begin
    FFrames[idx].State := wsMaximized;
    FFrames[idx].Bounds := Rect(0, 0, FSurfW, FSurfH);
  end else begin
    FFrames[idx].State := wsSnapped;
    FFrames[idx].SnapZone := zone;
    FFrames[idx].Bounds := SnapRectFor(zone);
  end;
end;

{ Pull a maximized or snapped window back to its floating size under the pointer,
  so a drag off an edge restores it. The pointer keeps its grab on the title. }
procedure TWindowManager.UnsnapForDrag(idx, x, y: LongInt);
var
  nw, nh: LongInt;
begin
  if not (FFrames[idx].State in [wsMaximized, wsSnapped]) then exit;
  nw := RectW(FFrames[idx].NormalBounds);
  nh := RectH(FFrames[idx].NormalBounds);
  FFrames[idx].State := wsNormal;
  { keep the horizontal grab proportional, so the title stays under the pointer }
  if RectW(FFrames[idx].Bounds) > 0 then
    FGrabX := Round(FGrabX * nw / RectW(FFrames[idx].Bounds));
  if FGrabX > nw - 1 then FGrabX := nw - 1;
  FFrames[idx].Bounds := Rect(x - FGrabX, y - FGrabY,
                              x - FGrabX + nw, y - FGrabY + nh);
  FFrames[idx].NormalBounds := FFrames[idx].Bounds;
end;

procedure TWindowManager.BringToFront(id: TPgWindowId);
begin
  BringIndexToFront(IndexOf(id));
end;

function TWindowManager.WindowAt(x, y: LongInt): TPgWindowId;
var
  idx: LongInt;
begin
  idx := TopAt(x, y);
  if idx < 0 then WindowAt := 0 else WindowAt := FFrames[idx].Id;
end;

function TWindowManager.TopWindow: TPgWindowId;
begin
  if Length(FFrames) = 0 then TopWindow := 0
  else TopWindow := FFrames[High(FFrames)].Id;
end;

function TWindowManager.Count: LongInt;
begin
  Count := Length(FFrames);
end;

function TWindowManager.FrameByZ(z: LongInt; out f: TWmFrame): Boolean;
begin
  if (z < 0) or (z > High(FFrames)) then begin
    FillChar(f, SizeOf(f), 0);
    exit(False);
  end;
  f := FFrames[z];
  FrameByZ := True;
end;

function TWindowManager.Dragging: Boolean;
begin
  Dragging := FDrag <> wdNone;
end;

{ Set the dragged edge or corner to the pointer, clamped so the window keeps at
  least the minimum size. The opposite edge stays put. }
procedure TWindowManager.ApplyResize(idx, x, y: LongInt);
var
  r: TRect;
begin
  r := FFrames[idx].Bounds;
  if FDragKind in LeftKinds then begin
    if x > r.Right - FMinW then x := r.Right - FMinW;
    r.Left := x;
  end;
  if FDragKind in RightKinds then begin
    if x < r.Left + FMinW then x := r.Left + FMinW;
    r.Right := x;
  end;
  if FDragKind in TopKinds then begin
    if y > r.Bottom - FMinH then y := r.Bottom - FMinH;
    r.Top := y;
  end;
  if FDragKind in BottomKinds then begin
    if y < r.Top + FMinH then y := r.Top + FMinH;
    r.Bottom := y;
  end;
  FFrames[idx].Bounds := r;
  if FFrames[idx].State = wsNormal then FFrames[idx].NormalBounds := r;
end;

function TWindowManager.MouseDown(x, y: LongInt): TWmResult;
var
  idx: LongInt;
  r: TRect;
  hit: TPgHitKind;
begin
  FillChar(MouseDown, SizeOf(MouseDown), 0);
  idx := TopAt(x, y);
  if idx < 0 then begin MouseDown.Action := wmNone; exit; end;

  { click-to-raise: every press on a window brings it to the front and focuses it }
  BringIndexToFront(idx);
  idx := High(FFrames);                 { the window is now on top }
  FFocus := FFrames[idx].Id;
  r := FFrames[idx].Bounds;
  MouseDown.Window := FFrames[idx].Id;
  MouseDown.LocalX := x - r.Left;
  MouseDown.LocalY := y - r.Top;

  if Assigned(FFrames[idx].HitProc) then
    hit := FFrames[idx].HitProc(MouseDown.LocalX, MouseDown.LocalY,
      RectW(r), RectH(r), FFrames[idx].HitUser)
  else
    hit := phNormal;

  case hit of
    phDrag:
      begin
        FDrag := wdMove;
        FDragId := FFrames[idx].Id;
        FGrabX := x - r.Left;
        FGrabY := y - r.Top;
        FDragSnap := snNone;
        MouseDown.Action := wmConsumed;
      end;
    phResizeTL, phResizeT, phResizeTR, phResizeR,
    phResizeBR, phResizeB, phResizeBL, phResizeL:
      begin
        FDrag := wdResize;
        FDragId := FFrames[idx].Id;
        FDragKind := hit;
        MouseDown.Action := wmConsumed;
      end;
    phCollapse:
      begin
        Collapse(FFrames[idx].Id, FFrames[idx].TitleBarH);
        MouseDown.Action := wmConsumed;
      end;
    phIconify:
      begin
        Iconify(FFrames[idx].Id);
        MouseDown.Action := wmConsumed;
      end;
  else
    { a plain click: the window is raised, and the content still gets the press }
    MouseDown.Action := wmPass;
  end;
end;

function TWindowManager.MouseMove(x, y: LongInt): TWmResult;
var
  idx: LongInt;
  r: TRect;
begin
  FillChar(MouseMove, SizeOf(MouseMove), 0);
  if FDrag = wdMove then begin
    idx := IndexOf(FDragId);
    if idx >= 0 then begin
      { a drag pulls a maximized or snapped window back to its floating size }
      if FFrames[idx].State in [wsMaximized, wsSnapped] then
        UnsnapForDrag(idx, x, y)
      else begin
        r := FFrames[idx].Bounds;
        r := Rect(x - FGrabX, y - FGrabY,
                  x - FGrabX + RectW(r), y - FGrabY + RectH(r));
        FFrames[idx].Bounds := r;
        FFrames[idx].NormalBounds := r;
      end;
      { record the snap zone under the pointer, for the preview and the release }
      FDragSnap := SnapZoneAt(x, y);
    end;
    MouseMove.Window := FDragId;
    MouseMove.Action := wmConsumed;
    exit;
  end;
  if FDrag = wdResize then begin
    idx := IndexOf(FDragId);
    if idx >= 0 then ApplyResize(idx, x, y);
    MouseMove.Window := FDragId;
    MouseMove.Action := wmConsumed;
    exit;
  end;
  { no drag: a plain hover; hand it to the window under the pointer }
  idx := TopAt(x, y);
  if idx < 0 then begin MouseMove.Action := wmNone; exit; end;
  r := FFrames[idx].Bounds;
  MouseMove.Window := FFrames[idx].Id;
  MouseMove.LocalX := x - r.Left;
  MouseMove.LocalY := y - r.Top;
  MouseMove.Action := wmPass;
end;

function TWindowManager.MouseUp(x, y: LongInt): TWmResult;
var
  idx: LongInt;
  r: TRect;
begin
  FillChar(MouseUp, SizeOf(MouseUp), 0);
  if FDrag <> wdNone then begin
    { a move that ended in a snap zone tiles the window to that edge }
    if (FDrag = wdMove) and (FDragSnap <> snNone) then begin
      idx := IndexOf(FDragId);
      if idx >= 0 then ApplySnap(idx, FDragSnap);
    end;
    MouseUp.Window := FDragId;
    MouseUp.Action := wmConsumed;
    FDrag := wdNone;
    FDragId := 0;
    FDragSnap := snNone;
    exit;
  end;
  idx := TopAt(x, y);
  if idx < 0 then begin MouseUp.Action := wmNone; exit; end;
  r := FFrames[idx].Bounds;
  MouseUp.Window := FFrames[idx].Id;
  MouseUp.LocalX := x - r.Left;
  MouseUp.LocalY := y - r.Top;
  MouseUp.Action := wmPass;
end;

end.
