{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program gamebars;

{** Write your own widget: a game HUD bar beside the stock progress bar.

  The toolkit ships TProgressBar, a plain value display drawn through the theme.
  A game usually wants its own look instead: a red life bar, a blue mana bar, a
  shape and a motion that match the art. This example shows how. It defines
  TGameBar, a widget declared here in the program rather than in the library,
  that subclasses TWidget and draws straight to the canvas, ignoring the theme.

  Each bar is a leaning parallelogram over a dark track, filled in its own tint,
  with two bits of animation: the fill eases toward the value when it changes,
  and a brighter band sweeps across the filled part. The window sets Animated, so
  TApp.Run keeps repainting it with no events, and the bar reads the clock each
  frame to advance the motion. The stock TProgressBar sits below for contrast.

  Run it with `make run-gamebars`; click Damage, Heal, Spend, or Regen and watch
  the fill ease to the new level. `make run-gamebars ARGS=--shot` renders one
  frame to build/gamebars.bmp. A screenshot freezes the motion for a stable
  image; the sweep is only visible running live. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgcanvas, pgtheme, pghostsdl, pgfontnative, pgui, pgapp;

const
  clLife = TColor($FFCC2A2A);   { life-bar red }
  clMana = TColor($FF2277DD);   { mana-bar blue }
  clTrack = TColor($FF202830);  { the recessed track behind a bar }
  SweepSecs = 1.6;              { seconds for one highlight sweep }

{ ---- the custom widget ---- }

type
  TGameBar = class(TWidget)
  private
    FMin, FMax, FValue: LongInt;
    FTint:    TColor;
    FCaption: String;
    FDisplay: Double;      { eased fill fraction, 0..1, chases the value }
    FLast:    TDateTime;   { clock at the previous frame, for the ease step }
    FFrozen:  Double;      { >= 0 pins the sweep phase, for a stable screenshot }
    function FracTarget: Double;
    function SweepPhase: Double;
  public
    constructor Create(AParent: TWidget; const ACaption: String; ATint: TColor);
    procedure SetRange(amin, amax: LongInt);
    procedure SetValue(v: LongInt);
    procedure Freeze(phase: Double);   { snap the fill and pin the sweep }
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    property Value: LongInt read FValue write SetValue;
  end;

{ mix a color toward white by amt (0..1) }
function Lighten(c: TColor; amt: Double): TColor;
var
  r, g, b: LongInt;
begin
  r := (c shr 16) and $FF;
  g := (c shr 8) and $FF;
  b := c and $FF;
  r := r + Round((255 - r) * amt);
  g := g + Round((255 - g) * amt);
  b := b + Round((255 - b) * amt);
  Lighten := $FF000000 or (LongWord(r) shl 16) or (LongWord(g) shl 8) or LongWord(b);
end;

constructor TGameBar.Create(AParent: TWidget; const ACaption: String; ATint: TColor);
begin
  inherited Create(AParent);
  FMin := 0;
  FMax := 100;
  FValue := FMax;
  FTint := ATint;
  FCaption := ACaption;
  FDisplay := 1.0;
  FLast := Now;
  FFrozen := -1;
  FMinW := 180;
  FMinH := 26;
end;

procedure TGameBar.SetRange(amin, amax: LongInt);
begin
  if amax < amin then amax := amin;
  FMin := amin;
  FMax := amax;
  SetValue(FValue);
end;

procedure TGameBar.SetValue(v: LongInt);
begin
  if v < FMin then v := FMin;
  if v > FMax then v := FMax;
  FValue := v;
end;

procedure TGameBar.Freeze(phase: Double);
begin
  FFrozen := phase;
  FDisplay := FracTarget;   { skip the ease so the shot is deterministic }
end;

function TGameBar.FracTarget: Double;
var
  den: LongInt;
begin
  den := FMax - FMin;
  if den <= 0 then den := 1;
  FracTarget := (FValue - FMin) / den;
end;

function TGameBar.SweepPhase: Double;
begin
  if FFrozen >= 0 then SweepPhase := FFrozen
  else SweepPhase := Frac((Now * 86400.0) / SweepSecs);
end;

procedure TGameBar.Draw(cv: TCanvas; theme: TTheme);
var
  ar: TRect;
  skew, xr, sx, sw, ty, den, left, top, bot: LongInt;
  target, dt, k, fillW: Double;
  now_: TDateTime;
  lit: TColor;
  vs: String;
begin
  ar := AbsRect;
  left := ar.Left;
  top := ar.Top;
  bot := ar.Bottom;
  skew := RectH(ar) div 3;

  { ease the displayed fraction toward the value; a bigger gap or a longer
    frame moves it further, so it settles smoothly. }
  if FFrozen < 0 then begin
    now_ := Now;
    dt := (now_ - FLast) * 86400.0;
    FLast := now_;
    if dt < 0 then dt := 0;
    k := dt * 6.0;             { approach rate }
    if k > 1 then k := 1;
    target := FracTarget;
    FDisplay := FDisplay + (target - FDisplay) * k;
  end;

  { the recessed track: the full leaning parallelogram }
  cv.FillPoly([Pt(left + skew, top), Pt(ar.Right, top),
               Pt(ar.Right - skew, bot), Pt(left, bot)], clTrack);

  { the fill: the same shape cut off at the displayed fraction, so its leading
    edge leans like the ends. }
  xr := left + skew + Round(FDisplay * (ar.Right - (left + skew)));
  if xr > left + skew then
    cv.FillPoly([Pt(left + skew, top), Pt(xr, top),
                 Pt(xr - skew, bot), Pt(left, bot)], FTint);

  { the sweep: a brighter band riding across the filled part }
  fillW := FDisplay * (ar.Right - (left + skew));
  if fillW > 16 then begin
    lit := Lighten(FTint, 0.45);
    sw := 7;
    sx := left + skew + Round(SweepPhase * (fillW - sw));
    cv.FillPoly([Pt(sx + skew, top), Pt(sx + sw + skew, top),
                 Pt(sx + sw, bot), Pt(sx, bot)], lit);
  end;

  { a thin frame and the HUD text }
  cv.FillPoly([Pt(left + skew, top), Pt(ar.Right, top),
               Pt(ar.Right, top + 1), Pt(left + skew, top + 1)], clBlack);
  den := RectH(ar);
  ty := top + (den - cv.TextHeight) div 2;
  cv.DrawText(left + skew + 6, ty, FCaption, clWhite);
  vs := IntToStr(FValue) + '/' + IntToStr(FMax);
  cv.DrawText(ar.Right - cv.TextWidth(vs) - 8, ty, vs, clWhite);
end;

{ ---- the application ---- }

var
  host:  TSdlHost;
  theme: TTheme;
  app:   TApp;
  lifeBar, manaBar: TGameBar;

procedure OnDamage(sender: TWidget); begin lifeBar.Value := lifeBar.Value - 15; end;
procedure OnHeal(sender: TWidget);   begin lifeBar.Value := lifeBar.Value + 15; end;
procedure OnSpend(sender: TWidget);  begin manaBar.Value := manaBar.Value - 20; end;
procedure OnRegen(sender: TWidget);  begin manaBar.Value := manaBar.Value + 20; end;

function MakeButton(parent: TWidget; const cap: String; cb: TNotifyProc): TButton;
begin
  MakeButton := TButton.Create(parent, cap, 0, 0, 78, 28);
  MakeButton.SetPreferred(78, 28);
  MakeButton.OnClick := cb;
end;

var
  win:   TWindow;
  col, row: TBox;
  stock: TProgressBar;
  shot, topMode: Boolean;
  i: LongInt;
  a, themeArg, outArg, shotPath, themeName: String;
begin
  shot := False;
  topMode := False;
  themeArg := '';
  outArg := '';
  i := 1;
  while i <= ParamCount do begin
    a := ParamStr(i);
    if a = '--shot' then shot := True
    else if a = 'top' then topMode := True
    else if a = 'frame' then topMode := False
    else if (a = '--theme') and (i < ParamCount) then
      begin Inc(i); themeArg := ParamStr(i); end
    else if (a = '--out') and (i < ParamCount) then
      begin Inc(i); outArg := ParamStr(i); end;
    Inc(i);
  end;
  if themeArg <> '' then themeName := themeArg else themeName := 'system7';

  host := TSdlHost.Create(15);
  if not host.Ready then begin
    WriteLn('host init failed (no display, or no font found)');
    host.Free;
    Halt(2);
  end;
  theme := PgMakeTheme(themeName);
  app := TApp.Create(host, theme);
  if topMode then app.MenuMode := mmTop;

  win := app.NewWindow('Game Bars', [wfClose, wfZoom, wfDrag], 380, 240);
  win.Animated := True;   { keep repainting so the bars animate without events }

  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 16;
  col.Gap := 10;

  TLabel.Create(col, 'Custom HUD bars (TGameBar), defined in the app:', 0, 0);

  lifeBar := TGameBar.Create(col, 'LIFE', clLife);
  lifeBar.AlignFill := True;
  lifeBar.Value := 72;

  manaBar := TGameBar.Create(col, 'MANA', clMana);
  manaBar.AlignFill := True;
  manaBar.Value := 48;

  TLabel.Create(col, 'Stock TProgressBar, drawn by the theme:', 0, 0);
  stock := TProgressBar.Create(col, theme);
  stock.AlignFill := True;
  stock.SetPreferred(0, 16);
  stock.Value := 65;

  row := TBox.Create(col, bdRow);
  row.Gap := 8;
  row.Pack := bpStart;
  MakeButton(row, 'Damage', @OnDamage);
  MakeButton(row, 'Heal',   @OnHeal);
  MakeButton(row, 'Spend',  @OnSpend);
  MakeButton(row, 'Regen',  @OnRegen);

  if shot then begin
    lifeBar.Freeze(0.35);
    manaBar.Freeze(0.6);
    app.PaintAll;
    shotPath := 'build/gamebars.bmp';
    if outArg <> '' then shotPath := outArg;
    if host.SaveShot(app.HostId(win), shotPath) then
      WriteLn('wrote ', shotPath)
    else
      WriteLn('screenshot failed');
    app.Free; theme.Free; host.Free;
    WriteLn('ok');
    Halt(0);
  end;

  app.Run;

  app.Free;
  theme.Free;
  host.Free;
  WriteLn('ok');
end.
