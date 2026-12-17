{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgthemesprite;

{** A sprite theme: a TTheme drawn from a folder of PNG sprites.

  This proves the chrome seam carries a hand-drawn game-UI look, not just the
  rectangle-and-bevel themes. It loads a kit's PNGs through pgimage and draws each
  widget with DrawNineSlice or DrawImage, so the whole chrome is the artist's,
  not the toolkit's. A sprite with 9-slice margins in the kit's
  nine_slice_margins.json stretches by those margins; one without is stretched
  whole; a widget the kit does not cover (a menu, a stepper arrow, a focus ring)
  is drawn from the kit's palette with a few flat shapes, so coverage is complete.

  The theme owns the images it loads and frees them when it is destroyed. A
  backend tracks the GPU handles it built for them on its own, so freeing the
  theme (and its images) before the canvas is safe.

  It is built against the Classic Dark Fantasy RPG UI Kit (CC0) laid out under a
  base folder, but it names sprites by the kit's ids, so another kit with the
  same ids drops in. A missing sprite falls back to a flat fill, so a partial set
  still runs. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgvec;

type
  TSpriteTheme = class(TTheme)
  private
    FDir:  String;
    FJson: String;
    FSlots: array of record
      Id:    String;
      Img:   TImage;
      M:     TNineMargins;
      Nine:  Boolean;
      Tried: Boolean;
    end;
    function  Slot(const id: String): LongInt;
    { the loaded image for a sprite id, or nil when the sprite is missing }
    function  SprImage(const id: String): TImage;
    { draw sprite id into r: 9-slice when it has margins, stretched whole when
      not, a flat fallback when the sprite is missing }
    procedure Spr(cv: TCanvas; const r: TRect; const id: String; tint: TColor);
    function  Has(const id: String): Boolean;
    { draw glyph id centred in r at its natural size (never upscaled), tinted }
    procedure Glyph(cv: TCanvas; const r: TRect; const id: String; tint: TColor);
    procedure TextMid(cv: TCanvas; const r: TRect; const s: String; col: TColor;
      role: TFontRole = frLabel);
    procedure Tri(cv: TCanvas; cx, cy, half: LongInt; dir: LongInt; col: TColor);
  public
    {** load sprites from dir, reading 9-slice margins from
      dir/nine_slice_margins.json. }
    constructor Create(const dir: String);
    destructor Destroy; override;

    function TitleBarHeight: LongInt; override;
    function BorderWidth: LongInt; override;
    function ResizeMargin: LongInt; override;
    function MenuBarHeight: LongInt; override;
    function MenuItemHeight: LongInt; override;
    function ScrollbarSize: LongInt; override;
    procedure DrawWindow(cv: TCanvas; const wc: TWindowChrome); override;
    procedure DrawMenuBar(cv: TCanvas; const r: TRect); override;
    procedure DrawMenuTitle(cv: TCanvas; const r: TRect; const caption: String;
                            open: Boolean); override;
    procedure DrawMenuPanel(cv: TCanvas; const r: TRect); override;
    procedure DrawMenuItem(cv: TCanvas; const r: TRect; const caption: String;
                           enabled, highlighted, separator: Boolean); override;
    procedure DrawButton(cv: TCanvas; const r: TRect; const caption: String;
                         pressed, isDefault, enabled: Boolean); override;
    procedure DrawFocusRing(cv: TCanvas; const r: TRect); override;
    procedure DrawPanel(cv: TCanvas; const r: TRect); override;
    procedure DrawDialog(cv: TCanvas; const r: TRect); override;
    procedure DrawIcon(cv: TCanvas; x, y: LongInt; const g: TIconGlyph;
                       scale: LongInt; selected: Boolean); override;
    procedure DrawTile(cv: TCanvas; const r: TRect; const caption: String;
                       const g: TIconGlyph; scale: LongInt;
                       selected: Boolean); override;
    procedure DrawGroupBox(cv: TCanvas; const r: TRect; const caption: String); override;
    procedure DrawHeaderCell(cv: TCanvas; const r: TRect; const caption: String;
                             sorted, asc: Boolean); override;
    procedure DrawTwisty(cv: TCanvas; const r: TRect; expanded: Boolean;
                         ink: TColor); override;
    procedure DrawField(cv: TCanvas; const r: TRect; focused: Boolean); override;
    procedure DrawCheckBox(cv: TCanvas; const r: TRect; checked: Boolean); override;
    procedure DrawRadio(cv: TCanvas; const r: TRect; selected: Boolean); override;
    procedure DrawStepper(cv: TCanvas; const r: TRect; upHot, dnHot: Boolean); override;
    procedure DrawDropArrow(cv: TCanvas; const r: TRect); override;
    procedure DrawSash(cv: TCanvas; const r: TRect); override;
    procedure DrawSlot(cv: TCanvas; const r: TRect; hot, filled: Boolean); override;
    procedure DrawSlider(cv: TCanvas; const r, knob: TRect); override;
    procedure DrawProgress(cv: TCanvas; const r, fill: TRect); override;
    procedure DrawTab(cv: TCanvas; const r: TRect; const caption: String; active: Boolean); override;
    procedure DrawScrollbar(cv: TCanvas; const bar, thumb: TRect); override;
    function CloseBoxRect(const wc: TWindowChrome): TRect; override;
    function ZoomBoxRect(const wc: TWindowChrome): TRect; override;
    function IconifyBoxRect(const wc: TWindowChrome): TRect; override;
    function TextInk: TColor; override;
    function SelectionBg: TColor; override;
    function SelectedTextInk: TColor; override;
    procedure DrawOrb(cv: TCanvas; const r: TRect; fillNum, fillDen: LongInt;
                      liquid: TOrbLiquid); override;
  end;

implementation

uses
  SysUtils, pgimage;

const
  { the kit palette, opaque $AARRGGBB, for text and the flat gap-fills }
  clObsidian  = TColor($FF121014);
  clSlate     = TColor($FF1C1A21);
  clStoneDark = TColor($FF2E2B29);
  clStoneMid  = TColor($FF4A443F);
  clIronDark  = TColor($FF2C2F36);
  clBrassMid  = TColor($FF9E7C40);
  clBrass     = TColor($FFDEBA6A);
  clGold      = TColor($FFFAE096);
  clIvory     = TColor($FFECE4D4);
  clInk       = TColor($FF241A12);
  clDisabled  = TColor($FF6C645C);

  { sprite ids, the kit's own }
  idWindow   = 'windows_panels/panel_stone_ornate';
  idDialog   = 'windows_panels/dialog_frame';
  idTooltip  = 'windows_panels/panel_tooltip';
  idWell     = 'windows_panels/panel_recessed_well';
  idIron     = 'windows_panels/panel_iron_dark';
  idBtn      = 'buttons_tabs/btn_primary_normal';
  idBtnDown  = 'buttons_tabs/btn_primary_pressed';
  idBtnOff   = 'buttons_tabs/btn_primary_disabled';
  idTabOn    = 'buttons_tabs/tab_active';
  idTabOff   = 'buttons_tabs/tab_inactive';
  idField    = 'controls_widgets/input_normal';
  idFieldOn  = 'controls_widgets/input_focus';
  idChkOff   = 'controls_widgets/checkbox_unchecked';
  idChkOn    = 'controls_widgets/checkbox_checked';
  idRadOff   = 'controls_widgets/radio_unchecked';
  idRadOn    = 'controls_widgets/radio_checked';
  idSlTrack  = 'controls_widgets/slider_track';
  idSlKnob   = 'controls_widgets/slider_grabber_normal';
  idSbTrack  = 'controls_widgets/scrollbar_track_v';
  idSbGrab   = 'controls_widgets/scrollbar_grabber_v';
  idBarTrack = 'controls_widgets/loading_bar_track';
  idBarFill  = 'controls_widgets/loading_bar_fill';
  idDrop     = 'controls_widgets/dropdown_normal';
  idGClose   = 'controls_widgets/glyph_close';
  idGPlus    = 'controls_widgets/glyph_plus';
  idGMinus   = 'controls_widgets/glyph_minus';
  idSlotN    = 'slots_inventory/slot_normal';
  idSlotH    = 'slots_inventory/slot_hover';
  idSlotS    = 'slots_inventory/slot_selected';
  idOrbBack  = 'hud_bars_globes/globe_socket_back';
  idOrbGlass = 'hud_bars_globes/globe_glass_overlay';
  idOrbBezel = 'hud_bars_globes/globe_bezel_ornate';
  idLiqCrim  = 'hud_bars_globes/globe_liquid_crimson';
  idLiqCob   = 'hud_bars_globes/globe_liquid_cobalt';
  idLiqEmer  = 'hud_bars_globes/globe_liquid_emerald';
  idLiqGold  = 'hud_bars_globes/globe_liquid_gold';

{ ---- lifetime and sprite cache ---- }

constructor TSpriteTheme.Create(const dir: String);
begin
  inherited Create;
  FDir := dir;
  FJson := dir + DirectorySeparator + 'nine_slice_margins.json';
end;

destructor TSpriteTheme.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FSlots) do
    FSlots[i].Img.Free;
  inherited Destroy;
end;

function TSpriteTheme.Slot(const id: String): LongInt;
var
  i, n: LongInt;
begin
  for i := 0 to High(FSlots) do
    if FSlots[i].Id = id then begin Slot := i; exit; end;
  n := Length(FSlots);
  SetLength(FSlots, n + 1);
  FSlots[n].Id := id;
  FSlots[n].Img := PgLoadPng(FDir + DirectorySeparator + id + '.png');
  FSlots[n].Nine := PgReadNineMargins(FJson, id, FSlots[n].M);
  FSlots[n].Tried := True;
  Slot := n;
end;

function TSpriteTheme.Has(const id: String): Boolean;
begin
  Has := FSlots[Slot(id)].Img <> nil;
end;

function TSpriteTheme.SprImage(const id: String): TImage;
var
  s: LongInt;
begin
  s := Slot(id);   { Slot may grow FSlots, so resolve the index before indexing }
  SprImage := FSlots[s].Img;
end;

procedure TSpriteTheme.Spr(cv: TCanvas; const r: TRect; const id: String;
  tint: TColor);
var
  s: LongInt;
begin
  s := Slot(id);
  if FSlots[s].Img = nil then begin
    cv.FillRect(r, clStoneDark);
    cv.FrameRect(r, clBrassMid);
    exit;
  end;
  if FSlots[s].Nine then
    cv.DrawNineSlice(r, FSlots[s].Img, FSlots[s].M, tint)
  else
    cv.DrawImage(r, FSlots[s].Img, Rect(0, 0, FSlots[s].Img.W, FSlots[s].Img.H), tint);
end;

procedure TSpriteTheme.Glyph(cv: TCanvas; const r: TRect; const id: String;
  tint: TColor);
var
  s, gw, gh, dw, dh, gx, gy: LongInt;
  img: TImage;
begin
  s := Slot(id);
  img := FSlots[s].Img;
  if img = nil then exit;
  gw := img.W; gh := img.H;
  dw := gw; if dw > RectW(r) then dw := RectW(r);
  dh := gh; if dh > RectH(r) then dh := RectH(r);
  gx := r.Left + (RectW(r) - dw) div 2;
  gy := r.Top + (RectH(r) - dh) div 2;
  cv.DrawImage(Rect(gx, gy, gx + dw, gy + dh), img, Rect(0, 0, gw, gh), tint);
end;

procedure TSpriteTheme.TextMid(cv: TCanvas; const r: TRect; const s: String;
  col: TColor; role: TFontRole = frLabel);
var
  tx, ty: LongInt;
begin
  tx := r.Left + (RectW(r) - cv.TextWidth(s, role)) div 2;
  ty := r.Top + (RectH(r) - cv.TextHeight(role)) div 2;
  cv.DrawText(tx, ty, s, col, role);
end;

{ a small filled triangle, dir 0 up, 1 down, 2 left, 3 right }
procedure TSpriteTheme.Tri(cv: TCanvas; cx, cy, half: LongInt; dir: LongInt;
  col: TColor);
var
  p: array[0..2] of TPoint;
begin
  case dir of
    0: begin p[0] := Pt(cx, cy - half); p[1] := Pt(cx - half, cy + half);
             p[2] := Pt(cx + half, cy + half); end;
    1: begin p[0] := Pt(cx - half, cy - half); p[1] := Pt(cx + half, cy - half);
             p[2] := Pt(cx, cy + half); end;
    2: begin p[0] := Pt(cx - half, cy); p[1] := Pt(cx + half, cy - half);
             p[2] := Pt(cx + half, cy + half); end;
  else
    begin p[0] := Pt(cx - half, cy - half); p[1] := Pt(cx + half, cy);
          p[2] := Pt(cx - half, cy + half); end;
  end;
  cv.FillPoly(p, col);
end;

{ ---- geometry ---- }

function TSpriteTheme.TitleBarHeight: LongInt; begin TitleBarHeight := 30; end;
function TSpriteTheme.BorderWidth: LongInt; begin BorderWidth := 12; end;
function TSpriteTheme.ResizeMargin: LongInt; begin ResizeMargin := 6; end;
function TSpriteTheme.MenuBarHeight: LongInt; begin MenuBarHeight := 22; end;
function TSpriteTheme.MenuItemHeight: LongInt; begin MenuItemHeight := 20; end;
function TSpriteTheme.ScrollbarSize: LongInt; begin ScrollbarSize := 18; end;

function TSpriteTheme.CloseBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfClose in wc.Flags then CloseBoxRect := Rect(wc.W - 26, 7, wc.W - 8, 25)
  else CloseBoxRect := Rect(0, 0, 0, 0);
end;

function TSpriteTheme.ZoomBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfZoom in wc.Flags then ZoomBoxRect := Rect(wc.W - 50, 7, wc.W - 32, 25)
  else ZoomBoxRect := Rect(0, 0, 0, 0);
end;

function TSpriteTheme.IconifyBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfMinimize in wc.Flags then IconifyBoxRect := Rect(wc.W - 74, 7, wc.W - 56, 25)
  else IconifyBoxRect := Rect(0, 0, 0, 0);
end;

{ ---- chrome ---- }

procedure TSpriteTheme.DrawWindow(cv: TCanvas; const wc: TWindowChrome);
var
  tb, zb: TRect;
begin
  Spr(cv, Rect(0, 0, wc.W, wc.H), idWindow, clWhite);
  tb := Rect(0, 0, wc.W, TitleBarHeight);
  if wc.Active then TextMid(cv, tb, wc.Title, clGold, frTitle)
  else TextMid(cv, tb, wc.Title, clBrass, frTitle);

  if wfMinimize in wc.Flags then begin
    zb := IconifyBoxRect(wc);
    cv.FillRect(Rect(zb.Left + 3, zb.Bottom - 6, zb.Right - 3, zb.Bottom - 4), clBrass);
  end;
  if wfZoom in wc.Flags then begin
    zb := ZoomBoxRect(wc);
    cv.FrameRect(zb, clBrass);
  end;
  if wfClose in wc.Flags then begin
    if Has(idGClose) then Glyph(cv, CloseBoxRect(wc), idGClose, clBrass)
    else begin
      zb := CloseBoxRect(wc);
      cv.FrameRect(zb, clBrass);
    end;
  end;

  { the resize grip, a few brass ticks in the corner }
  if (wfGrow in wc.Flags) and (wc.H > TitleBarHeight + 20) then begin
    cv.HLine(wc.W - 14, wc.W - 6, wc.H - 6, clBrassMid);
    cv.HLine(wc.W - 10, wc.W - 6, wc.H - 9, clBrassMid);
    cv.HLine(wc.W - 8, wc.W - 6, wc.H - 12, clBrassMid);
  end;
end;

procedure TSpriteTheme.DrawMenuBar(cv: TCanvas; const r: TRect);
begin
  Spr(cv, r, idIron, clWhite);
  cv.HLine(r.Left, r.Right - 1, r.Bottom - 1, clBrassMid);
end;

procedure TSpriteTheme.DrawMenuTitle(cv: TCanvas; const r: TRect;
  const caption: String; open: Boolean);
begin
  if open then begin
    cv.FillRect(r, clBrassMid);
    TextMid(cv, r, caption, clInk);
  end else
    TextMid(cv, r, caption, clIvory);
end;

procedure TSpriteTheme.DrawMenuPanel(cv: TCanvas; const r: TRect);
begin
  Spr(cv, r, idTooltip, clWhite);
end;

procedure TSpriteTheme.DrawMenuItem(cv: TCanvas; const r: TRect;
  const caption: String; enabled, highlighted, separator: Boolean);
var
  midY, ty: LongInt;
begin
  if separator then begin
    midY := (r.Top + r.Bottom) div 2;
    cv.HLine(r.Left + 6, r.Right - 6, midY, clBrassMid);
    exit;
  end;
  ty := r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2;
  if highlighted and enabled then begin
    cv.FillRect(r, clBrassMid);
    cv.DrawText(r.Left + 14, ty, caption, clInk, frLabel);
  end else if enabled then
    cv.DrawText(r.Left + 14, ty, caption, clIvory, frLabel)
  else
    cv.DrawText(r.Left + 14, ty, caption, clDisabled, frLabel);
end;

procedure TSpriteTheme.DrawButton(cv: TCanvas; const r: TRect;
  const caption: String; pressed, isDefault, enabled: Boolean);
var
  col: TColor;
begin
  if pressed then Spr(cv, r, idBtnDown, clWhite)
  else if not enabled then Spr(cv, r, idBtnOff, clWhite)
  else Spr(cv, r, idBtn, clWhite);
  if isDefault then cv.FrameRect(Inset(r, 2), clGold);
  if enabled then col := clIvory else col := clDisabled;
  TextMid(cv, r, caption, col);
end;

procedure TSpriteTheme.DrawFocusRing(cv: TCanvas; const r: TRect);
var
  fr: TRect;
  x, y: LongInt;
begin
  fr := Inset(r, 3);
  x := fr.Left;
  while x < fr.Right do begin
    cv.HLine(x, x, fr.Top, clGold);
    cv.HLine(x, x, fr.Bottom - 1, clGold);
    x := x + 2;
  end;
  y := fr.Top;
  while y < fr.Bottom do begin
    cv.VLine(fr.Left, y, y, clGold);
    cv.VLine(fr.Right - 1, y, y, clGold);
    y := y + 2;
  end;
end;

procedure TSpriteTheme.DrawPanel(cv: TCanvas; const r: TRect);
begin
  Spr(cv, r, idWell, clWhite);
end;

procedure TSpriteTheme.DrawDialog(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(Rect(r.Left + 4, r.Bottom, r.Right + 4, r.Bottom + 4), clObsidian);
  cv.FillRect(Rect(r.Right, r.Top + 4, r.Right + 4, r.Bottom + 4), clObsidian);
  Spr(cv, r, idDialog, clWhite);
end;

procedure TSpriteTheme.DrawIcon(cv: TCanvas; x, y: LongInt; const g: TIconGlyph;
  scale: LongInt; selected: Boolean);
var
  paperTone, inkTone: TColor;
  rr: TRect;
begin
  if selected then begin paperTone := clBrass; inkTone := clInk; end
  else begin paperTone := clSlate; inkTone := clIvory; end;
  if (g.Vec <> nil) and (Length(g.Ink) = 0) then begin
    rr := Rect(x, y, x + g.W * scale, y + g.H * scale);
    if selected then cv.FillRect(rr, paperTone);
    PgDrawIcon(cv, g.Vec, rr, inkTone);
    exit;
  end;
  if Length(g.Paper) > 0 then
    cv.DrawBitmap(x, y, g.W, g.H, g.RowBytes, g.Paper, 0, scale, paperTone);
  if Length(g.Ink) > 0 then
    cv.DrawBitmap(x, y, g.W, g.H, g.RowBytes, g.Ink, 0, scale, inkTone);
end;

procedure TSpriteTheme.DrawTile(cv: TCanvas; const r: TRect;
  const caption: String; const g: TIconGlyph; scale: LongInt; selected: Boolean);
var
  iw, ih, ix, iy, tw, th, tx, ty: LongInt;
  tr: TRect;
begin
  iw := g.W * scale; ih := g.H * scale;
  ix := r.Left + (RectW(r) - iw) div 2;
  iy := r.Top + 4;
  DrawIcon(cv, ix, iy, g, scale, selected);
  tw := cv.TextWidth(caption, frLabel); th := cv.TextHeight(frLabel);
  tx := r.Left + (RectW(r) - tw) div 2;
  ty := iy + ih + 3;
  tr := Rect(tx - 3, ty - 1, tx + tw + 3, ty + th + 1);
  if selected then begin
    cv.FillRect(tr, clBrassMid);
    cv.DrawText(tx, ty, caption, clInk, frLabel);
  end else
    cv.DrawText(tx, ty, caption, clIvory, frLabel);
end;

procedure TSpriteTheme.DrawGroupBox(cv: TCanvas; const r: TRect; const caption: String);
var
  capH, midY, tw: LongInt;
begin
  capH := cv.TextHeight(frHeading);
  if capH <= 0 then capH := 12;
  midY := r.Top + capH div 2;
  cv.FrameRect(Rect(r.Left, midY, r.Right, r.Bottom), clBrassMid);
  if caption <> '' then begin
    tw := cv.TextWidth(caption, frHeading);
    cv.FillRect(Rect(r.Left + 8, midY, r.Left + 12 + tw, midY + 1), clObsidian);
    cv.DrawText(r.Left + 10, r.Top, caption, clBrass, frHeading);
  end;
end;

procedure TSpriteTheme.DrawHeaderCell(cv: TCanvas; const r: TRect;
  const caption: String; sorted, asc: Boolean);
var
  ty, cy: LongInt;
begin
  cv.FillRect(r, clStoneDark);
  cv.HLine(r.Left, r.Right, r.Top, clStoneMid);
  cv.HLine(r.Left, r.Right, r.Bottom - 1, clObsidian);
  cv.VLine(r.Right - 1, r.Top, r.Bottom, clObsidian);
  ty := r.Top + (RectH(r) - cv.TextHeight(frHeading)) div 2;
  cv.DrawText(r.Left + 6, ty, caption, clIvory, frHeading);
  if sorted then begin
    cy := (r.Top + r.Bottom) div 2;
    if asc then Tri(cv, r.Right - 10, cy, 4, 0, clBrass)
    else Tri(cv, r.Right - 10, cy, 4, 1, clBrass);
  end;
end;

procedure TSpriteTheme.DrawTwisty(cv: TCanvas; const r: TRect; expanded: Boolean;
  ink: TColor);
var
  cx, cy: LongInt;
begin
  if expanded and Has(idGMinus) then Glyph(cv, r, idGMinus, clBrass)
  else if (not expanded) and Has(idGPlus) then Glyph(cv, r, idGPlus, clBrass)
  else begin
    cx := (r.Left + r.Right) div 2; cy := (r.Top + r.Bottom) div 2;
    if expanded then Tri(cv, cx, cy, 4, 1, clBrass)
    else Tri(cv, cx, cy, 4, 3, clBrass);
  end;
end;

procedure TSpriteTheme.DrawField(cv: TCanvas; const r: TRect; focused: Boolean);
begin
  if focused then Spr(cv, r, idFieldOn, clWhite)
  else Spr(cv, r, idField, clWhite);
end;

procedure TSpriteTheme.DrawCheckBox(cv: TCanvas; const r: TRect; checked: Boolean);
begin
  if checked then Spr(cv, r, idChkOn, clWhite)
  else Spr(cv, r, idChkOff, clWhite);
end;

procedure TSpriteTheme.DrawRadio(cv: TCanvas; const r: TRect; selected: Boolean);
begin
  if selected then Spr(cv, r, idRadOn, clWhite)
  else Spr(cv, r, idRadOff, clWhite);
end;

procedure TSpriteTheme.DrawStepper(cv: TCanvas; const r: TRect; upHot, dnHot: Boolean);
var
  mid, cx: LongInt;
  up, dn: TRect;
begin
  mid := (r.Top + r.Bottom) div 2;
  cx := (r.Left + r.Right) div 2;
  up := Rect(r.Left, r.Top, r.Right, mid);
  dn := Rect(r.Left, mid, r.Right, r.Bottom);
  if upHot then cv.FillRect(up, clStoneMid) else cv.FillRect(up, clStoneDark);
  if dnHot then cv.FillRect(dn, clStoneMid) else cv.FillRect(dn, clStoneDark);
  cv.FrameRect(up, clBrassMid);
  cv.FrameRect(dn, clBrassMid);
  Tri(cv, cx, (up.Top + up.Bottom) div 2, 3, 0, clBrass);
  Tri(cv, cx, (dn.Top + dn.Bottom) div 2, 3, 1, clBrass);
end;

procedure TSpriteTheme.DrawDropArrow(cv: TCanvas; const r: TRect);
var
  cx, cy: LongInt;
begin
  Spr(cv, r, idDrop, clWhite);
  cx := (r.Left + r.Right) div 2;
  cy := (r.Top + r.Bottom) div 2;
  Tri(cv, cx, cy, 4, 1, clBrass);
end;

procedure TSpriteTheme.DrawSash(cv: TCanvas; const r: TRect);
begin
  Spr(cv, r, idIron, clWhite);
end;

procedure TSpriteTheme.DrawSlot(cv: TCanvas; const r: TRect; hot, filled: Boolean);
begin
  if filled then Spr(cv, r, idSlotS, clWhite)
  else if hot then Spr(cv, r, idSlotH, clWhite)
  else Spr(cv, r, idSlotN, clWhite);
end;

procedure TSpriteTheme.DrawSlider(cv: TCanvas; const r, knob: TRect);
var
  horiz: Boolean;
  groove: TRect;
  cx, cy: LongInt;
begin
  horiz := RectW(r) > RectH(r);
  if horiz then begin
    cy := (r.Top + r.Bottom) div 2;
    groove := Rect(r.Left, cy - 4, r.Right, cy + 4);
  end else begin
    cx := (r.Left + r.Right) div 2;
    groove := Rect(cx - 4, r.Top, cx + 4, r.Bottom);
  end;
  Spr(cv, groove, idSlTrack, clWhite);
  Spr(cv, knob, idSlKnob, clWhite);
end;

procedure TSpriteTheme.DrawProgress(cv: TCanvas; const r, fill: TRect);
begin
  Spr(cv, r, idBarTrack, clWhite);
  if RectW(fill) > 0 then Spr(cv, fill, idBarFill, clWhite);
end;

procedure TSpriteTheme.DrawTab(cv: TCanvas; const r: TRect; const caption: String;
  active: Boolean);
var
  col: TColor;
begin
  if active then begin Spr(cv, r, idTabOn, clWhite); col := clGold; end
  else begin Spr(cv, r, idTabOff, clWhite); col := clIvory; end;
  TextMid(cv, r, caption, col);
end;

procedure TSpriteTheme.DrawScrollbar(cv: TCanvas; const bar, thumb: TRect);
var
  a, cx, cy: LongInt;
  b1, b2: TRect;
  horiz: Boolean;
begin
  a := ScrollbarSize;
  horiz := RectW(bar) > RectH(bar);
  Spr(cv, bar, idSbTrack, clWhite);
  if horiz then begin
    b1 := Rect(bar.Left, bar.Top, bar.Left + a, bar.Bottom);
    b2 := Rect(bar.Right - a, bar.Top, bar.Right, bar.Bottom);
  end else begin
    b1 := Rect(bar.Left, bar.Top, bar.Right, bar.Top + a);
    b2 := Rect(bar.Left, bar.Bottom - a, bar.Right, bar.Bottom);
  end;
  cx := (b1.Left + b1.Right) div 2; cy := (b1.Top + b1.Bottom) div 2;
  if horiz then Tri(cv, cx, cy, 4, 2, clBrass) else Tri(cv, cx, cy, 4, 0, clBrass);
  cx := (b2.Left + b2.Right) div 2; cy := (b2.Top + b2.Bottom) div 2;
  if horiz then Tri(cv, cx, cy, 4, 3, clBrass) else Tri(cv, cx, cy, 4, 1, clBrass);
  Spr(cv, thumb, idSbGrab, clWhite);
end;

function TSpriteTheme.TextInk: TColor;
begin
  TextInk := clIvory;
end;

function TSpriteTheme.SelectionBg: TColor;
begin
  SelectionBg := clBrassMid;
end;

function TSpriteTheme.SelectedTextInk: TColor;
begin
  SelectedTextInk := clInk;
end;

procedure TSpriteTheme.DrawOrb(cv: TCanvas; const r: TRect;
  fillNum, fillDen: LongInt; liquid: TOrbLiquid);
var
  img: TImage;
  liqId: String;
  fh: LongInt;
  dst, src: TRect;
begin
  if fillDen <= 0 then fillDen := 1;
  if fillNum < 0 then fillNum := 0;
  if fillNum > fillDen then fillNum := fillDen;
  { the socket sits behind, the liquid fills from the base, the glass sheen and
    the ornate bezel ride on top }
  Spr(cv, r, idOrbBack, clWhite);
  case liquid of
    olCobalt:  liqId := idLiqCob;
    olEmerald: liqId := idLiqEmer;
    olGold:    liqId := idLiqGold;
  else         liqId := idLiqCrim;
  end;
  img := SprImage(liqId);
  if (img <> nil) and (fillNum > 0) then begin
    fh := (RectH(r) * fillNum) div fillDen;
    dst := Rect(r.Left, r.Bottom - fh, r.Right, r.Bottom);
    { the matching bottom band of the liquid image, so the level rises from the
      base rather than scaling the whole liquid into the band }
    src := Rect(0, img.H - (img.H * fillNum) div fillDen, img.W, img.H);
    cv.DrawImage(dst, img, src, clWhite);
  end;
  Spr(cv, r, idOrbGlass, clWhite);
  Spr(cv, r, idOrbBezel, clWhite);
end;

end.
