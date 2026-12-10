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

  TWmFrame = record
    Id:      TPgWindowId;
    Bounds:  TRect;
    HitProc: TPgHitTest;
    HitUser: Pointer;
    InUse:   Boolean;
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
    function IndexOf(id: TPgWindowId): LongInt;
    function TopAt(x, y: LongInt): LongInt;    { z-index of the topmost window at a point, or -1 }
    procedure BringIndexToFront(idx: LongInt);
    procedure ApplyResize(idx, x, y: LongInt);
  public
    constructor Create;

    {** add a window on top of the stack. False if the id is already present. }
    function AddWindow(id: TPgWindowId; const bounds: TRect): Boolean;
    procedure RemoveWindow(id: TPgWindowId);
    procedure SetBounds(id: TPgWindowId; const bounds: TRect);
    function GetBounds(id: TPgWindowId; out bounds: TRect): Boolean;
    procedure SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);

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
    if FFrames[i].InUse and PtInRect(FFrames[i].Bounds, Pt(x, y)) then exit(i);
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
  f.InUse := True;
  SetLength(FFrames, Length(FFrames) + 1);
  FFrames[High(FFrames)] := f;     { newest on top }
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
end;

procedure TWindowManager.SetBounds(id: TPgWindowId; const bounds: TRect);
var
  idx: LongInt;
begin
  idx := IndexOf(id);
  if idx >= 0 then FFrames[idx].Bounds := bounds;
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

  { click-to-raise: every press on a window brings it to the front }
  BringIndexToFront(idx);
  idx := High(FFrames);                 { the window is now on top }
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
      r := FFrames[idx].Bounds;
      r := Rect(x - FGrabX, y - FGrabY,
                x - FGrabX + RectW(r), y - FGrabY + RectH(r));
      FFrames[idx].Bounds := r;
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
    MouseUp.Window := FDragId;
    MouseUp.Action := wmConsumed;
    FDrag := wdNone;
    FDragId := 0;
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
