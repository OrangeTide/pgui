{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pghostembed;

{** The embedded window host: TWindowHost over one caller-owned surface.

  A game already owns a window and a surface. The embedded host draws every PGUI
  window into that one surface instead of opening OS windows, so a game can host
  a tree of PGUI windows inside its own frame. It opens no OS window and names no
  renderer: the caller passes a TCanvas over its surface, and the host hands each
  PGUI window a TSubCanvas offset and clipped onto that shared surface.

  Because the OS gives none of the usual window management here, the host runs a
  pgwm TWindowManager: it stacks the windows, raises one on a press, and moves or
  resizes one from a title-bar or edge drag, all inside the surface. The caller
  feeds raw surface events in through PushEvent (in surface pixels); PollEvent
  runs them through the manager and returns window-targeted events in window-
  local pixels, swallowing the presses the manager used to move or resize.

  The caller drives its own loop: clear the surface, run TApp.Pump or feed events
  and call TApp.PaintAll, then present its surface. PaintOrder gives the shell
  the manager's back-to-front order so overlapping windows composite correctly. }

{$mode objfpc}{$H+}
{$modeswitch advancedrecords}

interface

uses
  pgcanvas, pghost, pgwm, pgsubcanvas, pgtheme;

const
  { Fixed capacity of each event queue. The ring never grows past this, so the
    host does no per-event allocation. The input queue rejects a push past the
    cap (caller backpressure). The output queue only ever holds one input
    event's fan-out, which is bounded by the window count, so this ceiling sits
    far above any realistic embedded window count. }
  EmbQueueCap = 1024;

type
  { A fixed-capacity FIFO ring of events: O(1) push and pop, no shifting and no
    allocation. Head is the oldest item; Count items follow it, wrapping. }
  TEventRing = record
  private
    FBuf:   array[0 .. EmbQueueCap - 1] of TPgEvent;
    FHead:  LongInt;
    FCount: LongInt;
  public
    procedure Clear;
    { Append ev. Returns False and drops ev when the ring is already full. }
    function Push(const ev: TPgEvent): Boolean;
    { Remove the oldest event into ev. Returns False when the ring is empty. }
    function Pop(out ev: TPgEvent): Boolean;
    property Count: LongInt read FCount;
  end;

  TEmbWindow = record
    Id:     TPgWindowId;
    Canvas: TSubCanvas;
    Title:  String;
    W, H:   LongInt;
    InUse:  Boolean;
  end;

  TEmbeddedHost = class(TWindowHost)
  private
    FBase:    TCanvas;          { the game's surface canvas, borrowed }
    FSurfW:   LongInt;
    FSurfH:   LongInt;
    FWm:      TWindowManager;
    FWindows: array of TEmbWindow;
    FNextId:  TPgWindowId;
    FNextX, FNextY: LongInt;    { the cascade origin for the next window }
    FInQ:     TEventRing;        { raw caller input, drained in FIFO order }
    FOutQ:    TEventRing;        { window-targeted events waiting for the caller }
    FCapture: TPgWindowId;      { a window holding a content mouse drag, or 0 }
    FLastFocus: TPgWindowId;    { the last focus we emitted events for }
    FStripH:  LongInt;          { the icon strip height along the bottom }
    function IndexOf(id: TPgWindowId): LongInt;
    function OriginOf(id: TPgWindowId; out ox, oy: LongInt): Boolean;
    function TitleOf(id: TPgWindowId): String;
    procedure OutPush(const ev: TPgEvent);
    procedure EmitResize(id: TPgWindowId);
    procedure EmitFocusChange;
    function StripSlotRect(i: LongInt): TRect;
    function StripHit(x, y: LongInt; out id: TPgWindowId): Boolean;
    procedure ProcessOne(const raw: TPgEvent);
    procedure ProcessMouseDown(const raw: TPgEvent);
    procedure ProcessMouseMove(const raw: TPgEvent);
    procedure ProcessMouseUp(const raw: TPgEvent);
  public
    {** draw into base, a canvas over the caller's surface of the given size. }
    constructor Create(base: TCanvas; surfW, surfH: LongInt);
    destructor Destroy; override;

    {** the manager, exposed so a caller can inspect or seed the stack. }
    property Wm: TWindowManager read FWm;

    {** feed one raw surface event, coordinates in surface pixels. The caller
      maps its own input (SDL and the rest) to TPgEvent and pushes it here. }
    procedure PushEvent(const ev: TPgEvent);

    function OpenWindow(const title: String; w, h: LongInt): TPgWindowId; override;
    procedure CloseWindow(id: TPgWindowId); override;
    function CanvasOf(id: TPgWindowId): TCanvas; override;
    procedure SetTitle(id: TPgWindowId; const title: String); override;
    procedure GetWindowSize(id: TPgWindowId; out w, h: LongInt); override;
    procedure SetWindowSize(id: TPgWindowId; w, h: LongInt); override;
    procedure SetWindowPosition(id: TPgWindowId; x, y: LongInt); override;
    procedure SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer); override;
    procedure Present(id: TPgWindowId); override;
    function PollEvent(out ev: TPgEvent): Boolean; override;
    function WindowCount: LongInt; override;
    function PaintOrder: TPgWindowIdArray; override;

    {** draw the window-manager decorations the caller composites over the windows,
      after TApp.PaintAll and before presenting the surface: a focus ring on the
      focused window, the icon strip of iconified windows along the bottom, and the
      snap preview outline during a drag to an edge. }
    procedure DrawDecorations(theme: TTheme);
    {** the icon strip height, so a caller can keep its content clear of it. }
    property StripHeight: LongInt read FStripH;
  end;

implementation

constructor TEmbeddedHost.Create(base: TCanvas; surfW, surfH: LongInt);
begin
  inherited Create;
  FBase := base;
  FSurfW := surfW;
  FSurfH := surfH;
  FWm := TWindowManager.Create;
  FWm.SetSurface(surfW, surfH);
  FNextId := 1;
  FNextX := 24;
  FNextY := 24;
  FCapture := 0;
  FLastFocus := 0;
  FStripH := 26;
  FInQ.Clear;
  FOutQ.Clear;
end;

procedure TEventRing.Clear;
begin
  FHead := 0;
  FCount := 0;
end;

function TEventRing.Push(const ev: TPgEvent): Boolean;
begin
  if FCount >= EmbQueueCap then exit(False);
  FBuf[(FHead + FCount) mod EmbQueueCap] := ev;
  Inc(FCount);
  Push := True;
end;

function TEventRing.Pop(out ev: TPgEvent): Boolean;
begin
  if FCount = 0 then begin
    ev := Default(TPgEvent);
    exit(False);
  end;
  ev := FBuf[FHead];
  FBuf[FHead] := Default(TPgEvent);   { release the held Text reference }
  FHead := (FHead + 1) mod EmbQueueCap;
  Dec(FCount);
  Pop := True;
end;

destructor TEmbeddedHost.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then FWindows[i].Canvas.Free;
  FWm.Free;
  inherited Destroy;
end;

function TEmbeddedHost.IndexOf(id: TPgWindowId): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse and (FWindows[i].Id = id) then exit(i);
  IndexOf := -1;
end;

function TEmbeddedHost.OriginOf(id: TPgWindowId; out ox, oy: LongInt): Boolean;
var
  b: TRect;
begin
  ox := 0; oy := 0;
  if not FWm.GetBounds(id, b) then exit(False);
  ox := b.Left;
  oy := b.Top;
  OriginOf := True;
end;

procedure TEmbeddedHost.OutPush(const ev: TPgEvent);
begin
  { The output ring holds one input event's fan-out, bounded by the window
    count, so a push past the cap means far more windows than the host serves. }
  FOutQ.Push(ev);
end;

{ Tell the shell a window changed size, so it re-lays-out at the new bounds. }
procedure TEmbeddedHost.EmitResize(id: TPgWindowId);
var
  b: TRect;
  re: TPgEvent;
begin
  if not FWm.GetBounds(id, b) then exit;
  re := Default(TPgEvent);
  re.Kind := peWindowResized;
  re.Window := id;
  re.W := RectW(b);
  re.H := RectH(b);
  OutPush(re);
end;

{ When the manager's focus moved, reconcile every window's active look: blur all
  the windows except the focused one, then focus that one. Blurring all the rest
  (not just the previously focused window) keeps exactly one window showing the
  active title bar, even for windows that opened and never held focus. }
procedure TEmbeddedHost.EmitFocusChange;
var
  now_: TPgWindowId;
  i: LongInt;
  ev: TPgEvent;
begin
  now_ := FWm.Focus;
  if now_ = FLastFocus then exit;
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse and (FWindows[i].Id <> now_) then begin
      ev := Default(TPgEvent);
      ev.Kind := peWindowBlur;
      ev.Window := FWindows[i].Id;
      OutPush(ev);
    end;
  if now_ <> 0 then begin
    ev := Default(TPgEvent);
    ev.Kind := peWindowFocus;
    ev.Window := now_;
    OutPush(ev);
  end;
  FLastFocus := now_;
end;

{ The i-th slot in the icon strip along the bottom of the surface. }
function TEmbeddedHost.StripSlotRect(i: LongInt): TRect;
const
  SlotW = 124;
  SlotGap = 4;
var
  x: LongInt;
begin
  x := SlotGap + i * (SlotW + SlotGap);
  StripSlotRect := Rect(x, FSurfH - FStripH + 2, x + SlotW, FSurfH - 2);
end;

{ A point in a strip slot that belongs to an iconified window; id is set to it. }
function TEmbeddedHost.StripHit(x, y: LongInt; out id: TPgWindowId): Boolean;
var
  ids: TPgWindowIdArray;
  n, i: LongInt;
begin
  id := 0;
  StripHit := False;
  if y < FSurfH - FStripH then exit;        { above the strip }
  n := FWm.Iconified(ids);
  for i := 0 to n - 1 do
    if PtInRect(StripSlotRect(i), Pt(x, y)) then begin
      id := ids[i];
      exit(True);
    end;
end;

{ ---- windows ---- }

function TEmbeddedHost.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
var
  rec: TEmbWindow;
  x, y, i, slot: LongInt;
begin
  FillChar(rec, SizeOf(rec), 0);
  rec.Id := FNextId;
  Inc(FNextId);
  rec.Title := title;
  rec.W := w;
  rec.H := h;
  rec.InUse := True;

  { cascade the next window, wrapping before it runs off the surface }
  x := FNextX;
  y := FNextY;
  if (FSurfW > 0) and (x + w > FSurfW) then x := 8;
  if (FSurfH > 0) and (y + h > FSurfH) then y := 8;
  FNextX := x + 24;
  FNextY := y + 24;

  rec.Canvas := TSubCanvas.Create(FBase, x, y);
  FWm.AddWindow(rec.Id, Rect(x, y, x + w, y + h));

  { reuse a slot a closed window left behind, so repeatedly opening and closing
    windows does not grow the array without bound; only extend it when every
    slot is in use. }
  slot := -1;
  for i := 0 to High(FWindows) do
    if not FWindows[i].InUse then begin
      slot := i;
      break;
    end;
  if slot < 0 then begin
    SetLength(FWindows, Length(FWindows) + 1);
    slot := High(FWindows);
  end;
  FWindows[slot] := rec;
  OpenWindow := rec.Id;
end;

procedure TEmbeddedHost.CloseWindow(id: TPgWindowId);
var
  i: LongInt;
begin
  i := IndexOf(id);
  if i < 0 then exit;
  FWindows[i].Canvas.Free;
  FWindows[i].Canvas := nil;
  FWindows[i].InUse := False;
  FWm.RemoveWindow(id);
  if FCapture = id then FCapture := 0;
end;

function TEmbeddedHost.CanvasOf(id: TPgWindowId): TCanvas;
var
  i, ox, oy: LongInt;
begin
  i := IndexOf(id);
  if i < 0 then exit(nil);
  { keep the sub-canvas origin on the window's current place, since the manager
    moves it. }
  if OriginOf(id, ox, oy) then FWindows[i].Canvas.SetOrigin(ox, oy);
  CanvasOf := FWindows[i].Canvas;
end;

procedure TEmbeddedHost.SetTitle(id: TPgWindowId; const title: String);
var
  i: LongInt;
begin
  i := IndexOf(id);
  if i >= 0 then FWindows[i].Title := title;
end;

procedure TEmbeddedHost.GetWindowSize(id: TPgWindowId; out w, h: LongInt);
var
  b: TRect;
begin
  w := 0; h := 0;
  if FWm.GetBounds(id, b) then begin w := RectW(b); h := RectH(b); end;
end;

procedure TEmbeddedHost.SetWindowSize(id: TPgWindowId; w, h: LongInt);
var
  b: TRect;
  i: LongInt;
begin
  if not FWm.GetBounds(id, b) then exit;
  FWm.SetBounds(id, Rect(b.Left, b.Top, b.Left + w, b.Top + h));
  i := IndexOf(id);
  if i >= 0 then begin FWindows[i].W := w; FWindows[i].H := h; end;
end;

procedure TEmbeddedHost.SetWindowPosition(id: TPgWindowId; x, y: LongInt);
var
  b: TRect;
begin
  if not FWm.GetBounds(id, b) then exit;
  FWm.SetBounds(id, Rect(x, y, x + RectW(b), y + RectH(b)));
end;

procedure TEmbeddedHost.SetHitTest(id: TPgWindowId; proc: TPgHitTest; user: Pointer);
begin
  FWm.SetHitTest(id, proc, user);
end;


function TEmbeddedHost.TitleOf(id: TPgWindowId): String;
var
  i: LongInt;
begin
  i := IndexOf(id);
  if i >= 0 then TitleOf := FWindows[i].Title else TitleOf := '';
end;

procedure TEmbeddedHost.Present(id: TPgWindowId);
begin
  { all windows share the caller's surface; the caller presents it. Nothing to
    flip per window. }
end;

function TEmbeddedHost.WindowCount: LongInt;
var
  i, n: LongInt;
begin
  n := 0;
  for i := 0 to High(FWindows) do
    if FWindows[i].InUse then Inc(n);
  WindowCount := n;
end;

function TEmbeddedHost.PaintOrder: TPgWindowIdArray;
var
  i, n: LongInt;
  f: TWmFrame;
begin
  { back-to-front, but iconified windows do not paint as windows (they show only
    in the icon strip) }
  PaintOrder := nil;
  SetLength(PaintOrder, FWm.Count);
  n := 0;
  for i := 0 to FWm.Count - 1 do
    if FWm.FrameByZ(i, f) and (f.State <> wsIconified) then begin
      PaintOrder[n] := f.Id;
      Inc(n);
    end;
  SetLength(PaintOrder, n);
end;

{ ---- decorations the caller composites over the windows ---- }

procedure TEmbeddedHost.DrawDecorations(theme: TTheme);
var
  b, slot: TRect;
  ids: TPgWindowIdArray;
  n, i: LongInt;
  zone: TWmSnap;
  title: String;
begin
  { the snap preview outline, under a drag toward an edge }
  zone := FWm.DragSnapZone;
  if zone <> snNone then begin
    b := FWm.SnapRectFor(zone);
    FBase.FrameRect(b, clBlack);
    FBase.FrameRect(Rect(b.Left + 1, b.Top + 1, b.Right - 1, b.Bottom - 1), clWhite);
    FBase.FrameRect(Rect(b.Left + 2, b.Top + 2, b.Right - 2, b.Bottom - 2), clBlack);
  end;

  { the focus ring on the focused window, when it is in the workspace }
  if (FWm.Focus <> 0) and (FWm.StateOf(FWm.Focus) <> wsIconified)
     and FWm.GetBounds(FWm.Focus, b) then
    theme.DrawFocusRing(FBase, Rect(b.Left - 2, b.Top - 2, b.Right + 2, b.Bottom + 2));

  { the icon strip of iconified windows along the bottom }
  n := FWm.Iconified(ids);
  if n > 0 then begin
    FBase.FillRect(Rect(0, FSurfH - FStripH, FSurfW, FSurfH), clLtGray);
    FBase.HLine(0, FSurfW - 1, FSurfH - FStripH, clDkGray);
    for i := 0 to n - 1 do begin
      slot := StripSlotRect(i);
      FBase.FillRect(slot, clWhite);
      FBase.FrameRect(slot, clBlack);
      title := TitleOf(ids[i]);
      if title = '' then title := 'Window';
      FBase.DrawText(slot.Left + 6,
                     slot.Top + (RectH(slot) - FBase.TextHeight) div 2,
                     title, clBlack);
    end;
  end;
end;

{ ---- events ---- }

procedure TEmbeddedHost.PushEvent(const ev: TPgEvent);
begin
  { Fixed-capacity input: when the caller floods events past the cap, drop this
    one rather than let the queue grow without bound. }
  FInQ.Push(ev);
end;

{ Build a window-local copy of a raw event: same fields, but targeted at win
  with coordinates shifted into that window. }
procedure TEmbeddedHost.ProcessMouseDown(const raw: TPgEvent);
var
  res: TWmResult;
  ev: TPgEvent;
  stripId, wid: TPgWindowId;
  before, after: TRect;
  haveBefore: Boolean;
begin
  { a press on an iconified window's strip icon restores and raises it }
  if StripHit(raw.X, raw.Y, stripId) then begin
    FWm.Restore(stripId);
    FWm.BringToFront(stripId);
    FWm.SetFocus(stripId);
    EmitResize(stripId);
    EmitFocusChange;
    exit;
  end;

  { remember the window under the pointer, so an iconify box press that
    changes its size can tell the shell to re-lay it out }
  wid := FWm.WindowAt(raw.X, raw.Y);
  haveBefore := (wid <> 0) and FWm.GetBounds(wid, before);

  res := FWm.MouseDown(raw.X, raw.Y);
  case res.Action of
    wmPass:
      begin
        FCapture := res.Window;    { capture the content drag until release }
        ev := raw;
        ev.Window := res.Window;
        ev.X := res.LocalX;
        ev.Y := res.LocalY;
        OutPush(ev);
      end;
    wmConsumed, wmNone:
      ;   { the manager took it (raise/move/resize/iconify), or the surface }
  end;

  { an iconify-from-maximized box press changes the window size }
  if haveBefore and FWm.GetBounds(wid, after) and
     ((RectW(before) <> RectW(after)) or (RectH(before) <> RectH(after))) then
    EmitResize(wid);
  EmitFocusChange;
end;

procedure TEmbeddedHost.ProcessMouseMove(const raw: TPgEvent);
var
  ev, re: TPgEvent;
  ox, oy: LongInt;
  before, after: TRect;
  target: TPgWindowId;
begin
  if FWm.Dragging then begin
    { a move or resize in progress: let the manager update geometry, and emit a
      resize event when the size changed so the shell re-lays-out. }
    FWm.GetBounds(FWm.TopWindow, before);
    FWm.MouseMove(raw.X, raw.Y);
    if FWm.GetBounds(FWm.TopWindow, after) and
       ((RectW(before) <> RectW(after)) or (RectH(before) <> RectH(after))) then
    begin
      FillChar(re, SizeOf(re), 0);
      re.Kind := peWindowResized;
      re.Window := FWm.TopWindow;
      re.W := RectW(after);
      re.H := RectH(after);
      OutPush(re);
    end;
    exit;
  end;
  if FCapture <> 0 then begin
    if OriginOf(FCapture, ox, oy) then begin
      ev := raw;
      ev.Window := FCapture;
      ev.X := raw.X - ox;
      ev.Y := raw.Y - oy;
      OutPush(ev);
    end;
    exit;
  end;
  { no drag: a plain hover to the window under the pointer }
  target := FWm.WindowAt(raw.X, raw.Y);
  if (target <> 0) and OriginOf(target, ox, oy) then begin
    ev := raw;
    ev.Window := target;
    ev.X := raw.X - ox;
    ev.Y := raw.Y - oy;
    OutPush(ev);
  end;
end;

procedure TEmbeddedHost.ProcessMouseUp(const raw: TPgEvent);
var
  ev: TPgEvent;
  ox, oy: LongInt;
  wid: TPgWindowId;
  before, after: TRect;
begin
  if FWm.Dragging then begin
    { the dragged window is on top; a release in a snap zone tiles it }
    wid := FWm.TopWindow;
    FWm.GetBounds(wid, before);
    FWm.MouseUp(raw.X, raw.Y);
    if FWm.GetBounds(wid, after) and
       ((RectW(before) <> RectW(after)) or (RectH(before) <> RectH(after))) then
      EmitResize(wid);
    exit;
  end;
  if FCapture <> 0 then begin
    if OriginOf(FCapture, ox, oy) then begin
      ev := raw;
      ev.Window := FCapture;
      ev.X := raw.X - ox;
      ev.Y := raw.Y - oy;
      OutPush(ev);
    end;
    FCapture := 0;
    exit;
  end;
  FWm.MouseUp(raw.X, raw.Y);
end;

procedure TEmbeddedHost.ProcessOne(const raw: TPgEvent);
var
  ev: TPgEvent;
begin
  { Ctrl+Tab cycles the window focus, forward, or backward with Shift. The manager
    raises and, for an iconified target, restores the next window. }
  if (raw.Kind = peKeyDown) and raw.Ctrl and (raw.Key = PgKeyTab) then begin
    FWm.CycleFocus(not raw.Shift);
    EmitResize(FWm.Focus);     { a restored window re-lays-out at its bounds }
    EmitFocusChange;
    exit;
  end;

  case raw.Kind of
    peMouseDown: ProcessMouseDown(raw);
    peMouseMove: ProcessMouseMove(raw);
    peMouseUp:   ProcessMouseUp(raw);
    peMouseWheel, peKeyDown, peKeyUp, peTextInput:
      begin
        { input with no surface point of its own goes to the focused window }
        ev := raw;
        if ev.Window = 0 then ev.Window := FWm.Focus;
        if ev.Window = 0 then ev.Window := FWm.TopWindow;
        if ev.Window <> 0 then OutPush(ev);
      end;
  else
    { quit, window, and expose events pass straight through }
    OutPush(raw);
  end;
  EmitFocusChange;
end;

function TEmbeddedHost.PollEvent(out ev: TPgEvent): Boolean;
var
  raw: TPgEvent;
begin
  { Drain raw input through the manager until the output ring has something to
    hand back. Both rings dequeue in O(1), so a burst of events costs linear
    time, not quadratic. }
  while (FOutQ.Count = 0) and FInQ.Pop(raw) do
    ProcessOne(raw);
  PollEvent := FOutQ.Pop(ev);
end;

end.
