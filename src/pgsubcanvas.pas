{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgsubcanvas;

{** A sub-canvas: a TCanvas that draws into a rectangle of another canvas.

  The embedded host gives every virtual window one of these. It wraps a base
  canvas (the one surface the game owns) and offsets all drawing by the window's
  top-left, so the widget tree draws in window-local coordinates. A clip call is
  forwarded to the base (offset too), where the base clip stack intersects it.
  The shell brackets each window's paint with a clip to the window's rect (see
  TApp.PaintWindow), so a window cannot spill past itself onto a neighbour. It
  owns nothing: it borrows the base canvas and translates each call through to it.

  Because it names only the TCanvas seam, the base can be any backend, so the
  embedded host stays backend-neutral and a stub canvas drives it headless. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas;

type
  TSubCanvas = class(TCanvas)
  private
    FBase: TCanvas;
    FOX, FOY: LongInt;     { the window's top-left in base coordinates }
    function OffRect(const r: TRect): TRect;
  protected
    { never reached: SetClip and ClearClip are overridden to forward, so the
      base clip machinery here is unused. Present because TCanvas needs them. }
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    {** draw into base, offset so window-local (0,0) lands at (ox, oy). }
    constructor Create(base: TCanvas; ox, oy: LongInt);
    {** move the window's origin, so one sub-canvas follows a window the WM
      drags without a rebuild. }
    procedure SetOrigin(ox, oy: LongInt);

    procedure SetClip(const r: TRect); override;
    procedure ClearClip; override;
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override; overload;
    function  TextWidth(const s: String): LongInt; override; overload;
    function  TextHeight: LongInt; override; overload;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor; role: TFontRole); override; overload;
    function  TextWidth(const s: String; role: TFontRole): LongInt; override; overload;
    function  TextHeight(role: TFontRole): LongInt; override; overload;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
    procedure DrawImage(const dst: TRect; img: TImage; const src: TRect;
                        tint: TColor); override;
    property OriginX: LongInt read FOX;
    property OriginY: LongInt read FOY;
  end;

implementation

constructor TSubCanvas.Create(base: TCanvas; ox, oy: LongInt);
begin
  inherited Create;
  FBase := base;
  FOX := ox;
  FOY := oy;
end;

procedure TSubCanvas.SetOrigin(ox, oy: LongInt);
begin
  FOX := ox;
  FOY := oy;
end;

function TSubCanvas.OffRect(const r: TRect): TRect;
begin
  OffRect := Rect(r.Left + FOX, r.Top + FOY, r.Right + FOX, r.Bottom + FOY);
end;

procedure TSubCanvas.DoApplyClip(const r: TRect); begin end;
procedure TSubCanvas.DoDisableClip; begin end;

procedure TSubCanvas.SetClip(const r: TRect);
begin
  if FBase <> nil then FBase.SetClip(OffRect(r));
end;

procedure TSubCanvas.ClearClip;
begin
  if FBase <> nil then FBase.ClearClip;
end;

procedure TSubCanvas.FillRect(const r: TRect; c: TColor);
begin
  if FBase <> nil then FBase.FillRect(OffRect(r), c);
end;

procedure TSubCanvas.FrameRect(const r: TRect; c: TColor);
begin
  if FBase <> nil then FBase.FrameRect(OffRect(r), c);
end;

procedure TSubCanvas.HLine(x1, x2, y: LongInt; c: TColor);
begin
  if FBase <> nil then FBase.HLine(x1 + FOX, x2 + FOX, y + FOY, c);
end;

procedure TSubCanvas.VLine(x, y1, y2: LongInt; c: TColor);
begin
  if FBase <> nil then FBase.VLine(x + FOX, y1 + FOY, y2 + FOY, c);
end;

procedure TSubCanvas.DrawText(x, y: LongInt; const s: String; c: TColor);
begin
  if FBase <> nil then FBase.DrawText(x + FOX, y + FOY, s, c);
end;

function TSubCanvas.TextWidth(const s: String): LongInt;
begin
  if FBase <> nil then TextWidth := FBase.TextWidth(s) else TextWidth := 0;
end;

function TSubCanvas.TextHeight: LongInt;
begin
  if FBase <> nil then TextHeight := FBase.TextHeight else TextHeight := 0;
end;

procedure TSubCanvas.DrawText(x, y: LongInt; const s: String; c: TColor; role: TFontRole);
begin
  if FBase <> nil then FBase.DrawText(x + FOX, y + FOY, s, c, role);
end;

function TSubCanvas.TextWidth(const s: String; role: TFontRole): LongInt;
begin
  if FBase <> nil then TextWidth := FBase.TextWidth(s, role) else TextWidth := 0;
end;

function TSubCanvas.TextHeight(role: TFontRole): LongInt;
begin
  if FBase <> nil then TextHeight := FBase.TextHeight(role) else TextHeight := 0;
end;

procedure TSubCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt;
  const bits: array of Byte; ofs, scale: LongInt; ink: TColor);
begin
  if FBase <> nil then
    FBase.DrawBitmap(x + FOX, y + FOY, w, h, rowBytes, bits, ofs, scale, ink);
end;

procedure TSubCanvas.DrawImage(const dst: TRect; img: TImage; const src: TRect;
  tint: TColor);
begin
  if FBase <> nil then FBase.DrawImage(OffRect(dst), img, src, tint);
end;

end.
