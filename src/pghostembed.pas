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

interface

uses
  pgcanvas, pghost, pgwm, pgsubcanvas;

type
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
    FInQ:     array of TPgEvent;
    FOutQ:    array of TPgEvent;
    FCapture: TPgWindowId;      { a window holding a content mouse drag, or 0 }
    function IndexOf(id: TPgWindowId): LongInt;
    function OriginOf(id: TPgWindowId; out ox, oy: LongInt): Boolean;
    procedure OutPush(const ev: TPgEvent);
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
  end;

implementation

constructor TEmbeddedHost.Create(base: TCanvas; surfW, surfH: LongInt);
begin
  inherited Create;
  FBase := base;
  FSurfW := surfW;
  FSurfH := surfH;
  FWm := TWindowManager.Create;
  FNextId := 1;
  FNextX := 24;
  FNextY := 24;
  FCapture := 0;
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
  SetLength(FOutQ, Length(FOutQ) + 1);
  FOutQ[High(FOutQ)] := ev;
end;

{ ---- windows ---- }

function TEmbeddedHost.OpenWindow(const title: String; w, h: LongInt): TPgWindowId;
var
  rec: TEmbWindow;
  x, y: LongInt;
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

  SetLength(FWindows, Length(FWindows) + 1);
  FWindows[High(FWindows)] := rec;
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
  i: LongInt;
  f: TWmFrame;
begin
  PaintOrder := nil;
  SetLength(PaintOrder, FWm.Count);
  for i := 0 to FWm.Count - 1 do
    if FWm.FrameByZ(i, f) then PaintOrder[i] := f.Id
    else PaintOrder[i] := 0;
end;

{ ---- events ---- }

procedure TEmbeddedHost.PushEvent(const ev: TPgEvent);
begin
  SetLength(FInQ, Length(FInQ) + 1);
  FInQ[High(FInQ)] := ev;
end;

{ Build a window-local copy of a raw event: same fields, but targeted at win
  with coordinates shifted into that window. }
procedure TEmbeddedHost.ProcessMouseDown(const raw: TPgEvent);
var
  res: TWmResult;
  ev: TPgEvent;
begin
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
      ;   { the manager took it (raise/move/resize), or it hit the bare surface }
  end;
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
begin
  if FWm.Dragging then begin
    FWm.MouseUp(raw.X, raw.Y);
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
  case raw.Kind of
    peMouseDown: ProcessMouseDown(raw);
    peMouseMove: ProcessMouseMove(raw);
    peMouseUp:   ProcessMouseUp(raw);
    peMouseWheel, peKeyDown, peKeyUp, peTextInput:
      begin
        { input with no surface point of its own goes to the top window }
        ev := raw;
        if ev.Window = 0 then ev.Window := FWm.TopWindow;
        if ev.Window <> 0 then OutPush(ev);
      end;
  else
    { quit, window, and expose events pass straight through }
    OutPush(raw);
  end;
end;

function TEmbeddedHost.PollEvent(out ev: TPgEvent): Boolean;
var
  i: LongInt;
begin
  { drain raw input into the output queue until it has something to hand back }
  while (Length(FOutQ) = 0) and (Length(FInQ) > 0) do begin
    ProcessOne(FInQ[0]);
    for i := 0 to High(FInQ) - 1 do FInQ[i] := FInQ[i + 1];
    SetLength(FInQ, Length(FInQ) - 1);
  end;
  if Length(FOutQ) = 0 then begin
    FillChar(ev, SizeOf(ev), 0);
    ev.Text := '';
    exit(False);
  end;
  ev := FOutQ[0];
  for i := 0 to High(FOutQ) - 1 do FOutQ[i] := FOutQ[i + 1];
  SetLength(FOutQ, Length(FOutQ) - 1);
  PollEvent := True;
end;

end.
