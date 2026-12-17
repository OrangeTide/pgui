{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgtheme;

{** The chrome seam, and the System 7 theme.

  A theme draws every border, title bar, button face, and the rest, so the
  widget tree never draws chrome itself. It draws only through TCanvas, so it is
  renderer-neutral. The same theme draws a window whether the window is a real OS
  window (native backend) or a drawn-in-surface window (embedded backend),
  because it works from a plain TWindowChrome descriptor, not from a widget or a
  window system.

  For client-side decorations the theme also reports geometry: where the title
  bar and the close and zoom boxes sit, and how wide the resize grab is. The host
  turns that geometry into the hit test that drives drag-move and resize, so the
  theme stays the single source of truth for where the chrome's parts are.

  A window draws at its own origin. Each native window is its own surface
  starting at (0,0), so the descriptor carries only a size, not a position, and
  there is no drop shadow: the OS compositor owns that. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgvec;

type
  TWindowFlag  = (wfClose, wfZoom, wfGrow, wfDrag, wfMinimize);
  TWindowFlags = set of TWindowFlag;

  {** What a theme needs to draw a window's chrome. W and H are the window size;
    the chrome is drawn from (0,0). }
  TWindowChrome = record
    W, H:   LongInt;
    Title:  String;
    Flags:  TWindowFlags;
    Active: Boolean;
  end;

  {** A desktop icon as two 1-bit planes of the same W by H size. Paper fills the
    icon's solid body, drawn in the light paper tone; Ink is the outline and the
    interior detail, drawn in the dark ink tone. A selected icon swaps the tones,
    so the body goes dark and the detail light, matching the System 7 look. An
    empty Paper (zero length) draws the ink alone, for a line-only glyph.

    RowBytes is the stride of each plane; bit 7 of a byte is the leftmost column.
    Scale magnifies the glyph by an integer, so one 16 by 16 glyph serves a small
    list row and a large desktop tile. }
  TIconGlyph = record
    W, H, RowBytes: LongInt;
    Ink:   array of Byte;
    Paper: array of Byte;
    { When Vec is set (and no bitmap planes are present) the glyph is drawn from
      scalable vector art instead of the Ink/Paper bitmap. W and H still drive
      layout: the vector is scaled into a W*scale by H*scale box. }
    Vec:   PPgVecIcon;
    { When Img is set, the item widgets (grid, slot, action bar) draw it as a
      colour image scaled into the W*scale by H*scale box, in place of the vector
      or bitmap, so an item icon can be a sprite from a kit. The image is drawn
      with its own colours; tint a monochrome one into its pixels at load. The
      caller owns the image and frees it after the canvas or backend. }
    Img:   TImage;
  end;

  {** The liquid in a crystal orb gauge, which picks its colour. }
  TOrbLiquid = (olCrimson, olCobalt, olEmerald, olGold);

  {** The abstract theme. The Draw methods paint; the Rect methods report where
    parts sit, for hit testing and layout. }
  TTheme = class
  public
    function TitleBarHeight: LongInt; virtual; abstract;
    function BorderWidth: LongInt; virtual; abstract;
    { grab width of a resize edge, in pixels }
    function ResizeMargin: LongInt; virtual; abstract;
    { height of the menu bar strip }
    function MenuBarHeight: LongInt; virtual; abstract;
    { height of one regular item row in a dropped menu }
    function MenuItemHeight: LongInt; virtual; abstract;
    { breadth of a scrollbar, and the length of its end arrow boxes }
    function ScrollbarSize: LongInt; virtual; abstract;

    procedure DrawWindow(cv: TCanvas; const wc: TWindowChrome); virtual; abstract;

    { ---- menu bar ---- }
    { the bar strip across r }
    procedure DrawMenuBar(cv: TCanvas; const r: TRect); virtual; abstract;
    { a title in the bar; open is true while its menu is dropped }
    procedure DrawMenuTitle(cv: TCanvas; const r: TRect; const caption: String;
                            open: Boolean); virtual; abstract;
    { the floating box a dropped menu draws its items in }
    procedure DrawMenuPanel(cv: TCanvas; const r: TRect); virtual; abstract;
    { one item row; a separator draws a divider and ignores caption }
    procedure DrawMenuItem(cv: TCanvas; const r: TRect; const caption: String;
                           enabled, highlighted, separator: Boolean); virtual; abstract;

    procedure DrawButton(cv: TCanvas; const r: TRect; const caption: String;
                         pressed, isDefault, enabled: Boolean); virtual; abstract;
    { the keyboard-focus marker a focused control draws inside its rect }
    procedure DrawFocusRing(cv: TCanvas; const r: TRect); virtual; abstract;
    procedure DrawPanel(cv: TCanvas; const r: TRect); virtual; abstract;
    {** a modal dialog frame: a light panel with a bold double border and a drop
      shadow, so it reads as floating over the dimmed content behind it. }
    procedure DrawDialog(cv: TCanvas; const r: TRect); virtual; abstract;
    {** draw an icon glyph with its top-left at (x, y), magnified by scale. When
      selected, the paper and ink tones swap so the body darkens. }
    procedure DrawIcon(cv: TCanvas; x, y: LongInt; const g: TIconGlyph;
                       scale: LongInt; selected: Boolean); virtual; abstract;
    {** draw an icon-and-label tile in r: the glyph centred near the top and the
      caption centred below it. A selected tile draws the icon selected and the
      caption in inverted text on a dark highlight. }
    procedure DrawTile(cv: TCanvas; const r: TRect; const caption: String;
                       const g: TIconGlyph; scale: LongInt;
                       selected: Boolean); virtual; abstract;
    { an etched frame with a caption set into the top edge }
    procedure DrawGroupBox(cv: TCanvas; const r: TRect; const caption: String); virtual; abstract;
    {** draw a table column header cell: a raised grey cell with the caption and,
      when the table is sorted on this column, a small triangle (up for ascending,
      down for descending) at the right. }
    procedure DrawHeaderCell(cv: TCanvas; const r: TRect; const caption: String;
                             sorted, asc: Boolean); virtual; abstract;
    {** draw a tree disclosure twisty centred in r in the given ink: a small
      triangle pointing right when collapsed, down when expanded. }
    procedure DrawTwisty(cv: TCanvas; const r: TRect; expanded: Boolean;
                         ink: TColor); virtual; abstract;
    { a text field's box: a white well with a frame, heavier when focused }
    procedure DrawField(cv: TCanvas; const r: TRect; focused: Boolean); virtual; abstract;
    { a checkbox box, filled when checked }
    procedure DrawCheckBox(cv: TCanvas; const r: TRect; checked: Boolean); virtual; abstract;
    { a radio button, with a centre mark when selected }
    procedure DrawRadio(cv: TCanvas; const r: TRect; selected: Boolean); virtual; abstract;
    { an up and a down arrow box filling r, split across the middle }
    procedure DrawStepper(cv: TCanvas; const r: TRect; upHot, dnHot: Boolean); virtual; abstract;
    { a combo's drop button: a box with a down arrow }
    procedure DrawDropArrow(cv: TCanvas; const r: TRect); virtual; abstract;
    { the draggable sash between two split panes }
    procedure DrawSash(cv: TCanvas; const r: TRect); virtual; abstract;
    procedure DrawSlot(cv: TCanvas; const r: TRect; hot, filled: Boolean); virtual; abstract;
    { a slider: a groove along r with a knob at the value position }
    procedure DrawSlider(cv: TCanvas; const r, knob: TRect); virtual; abstract;
    { a progress bar: a track r with the filled sub-rect fill (left-anchored).
      The widget computes fill from its value; the theme only paints. }
    procedure DrawProgress(cv: TCanvas; const r, fill: TRect); virtual; abstract;
    procedure DrawTab(cv: TCanvas; const r: TRect; const caption: String; active: Boolean); virtual; abstract;
    procedure DrawScrollbar(cv: TCanvas; const bar, thumb: TRect); virtual; abstract;

    { ---- geometry, derived from a chrome descriptor ---- }
    { the title bar strip across the top }
    function TitleBarRect(const wc: TWindowChrome): TRect; virtual;
    { the content area below the title bar, inside the border }
    function ContentRect(const wc: TWindowChrome): TRect; virtual;
    { the close box, or an empty rect when the window has no close box }
    function CloseBoxRect(const wc: TWindowChrome): TRect; virtual;
    { the zoom box, or an empty rect when the window has no zoom box }
    function ZoomBoxRect(const wc: TWindowChrome): TRect; virtual;
    { the iconify box, or empty when the window has none }
    function IconifyBoxRect(const wc: TWindowChrome): TRect; virtual;
    { the default ink for application text on the theme's content surface. A
      widget whose text colour is left clDefault draws in this, so a dark theme
      reads without the application colouring every label. The base is clBlack,
      right for the light themes; a dark theme overrides it. }
    function TextInk: TColor; virtual;
    { the fill behind a selected run of text or a selected list row, and the ink
      for text drawn on it. A widget that highlights a selection (text entry,
      combo, list) draws through these so a theme controls its own selection
      colour. The base is a black fill with white text, right for the light
      themes; a dark theme overrides them. }
    function SelectionBg: TColor; virtual;
    function SelectedTextInk: TColor; virtual;
    { a crystal orb gauge filling r, filled fillNum/fillDen from the bottom in the
      liquid colour: a round HUD meter for health, mana and the like. The base
      draws a simple framed gauge; a kit theme draws its layered globe art. }
    procedure DrawOrb(cv: TCanvas; const r: TRect; fillNum, fillDen: LongInt;
                      liquid: TOrbLiquid); virtual;
  end;

  {** The System 7 theme: white windows, a lined title bar with racing stripes
    when active, square boxes with a black outline. }
  TSystem7Theme = class(TTheme)
  public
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
  end;

  {** The Windows XP (Luna) theme: a blue gradient title bar with the caption at
    the left and a red close button at the right, beige controls, gradient button
    faces, and sunken white wells. It composes its gradients from rows of FillRect,
    so it needs no canvas primitive System 7 does not. Rounded corners and the
    glossy glass highlight are out of reach of the rectangle-and-line canvas, so
    they are left out; the gradients and the blue palette carry the look. }
  TWinXpTheme = class(TTheme)
  private
    procedure Bevel(cv: TCanvas; const r: TRect; sunken: Boolean);
  public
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
  end;

{** Make a theme from a name, for the `theme` config key. `winxp` gives the Luna
  theme; `system7`, an empty string, or anything else gives the System 7 theme.
  The caller owns the result and frees it. }
function PgMakeTheme(const name: String): TTheme;

implementation

uses
  SysUtils;

{ ---- TTheme geometry defaults ---- }

function TTheme.TitleBarRect(const wc: TWindowChrome): TRect;
begin
  TitleBarRect := Rect(0, 0, wc.W, TitleBarHeight);
end;

function TTheme.ContentRect(const wc: TWindowChrome): TRect;
begin
  ContentRect := Rect(BorderWidth, TitleBarHeight + 1,
                      wc.W - BorderWidth, wc.H - BorderWidth);
end;

function TTheme.TextInk: TColor;
begin
  TextInk := clBlack;
end;

function TTheme.SelectionBg: TColor;
begin
  SelectionBg := clBlack;
end;

function TTheme.SelectedTextInk: TColor;
begin
  SelectedTextInk := clWhite;
end;

procedure TTheme.DrawOrb(cv: TCanvas; const r: TRect; fillNum, fillDen: LongInt;
  liquid: TOrbLiquid);
var
  col: TColor;
  fh: LongInt;
begin
  if fillDen <= 0 then fillDen := 1;
  if fillNum < 0 then fillNum := 0;
  if fillNum > fillDen then fillNum := fillDen;
  case liquid of
    olCobalt:  col := TColor($FF2A5BCC);
    olEmerald: col := TColor($FF2AAA55);
    olGold:    col := TColor($FFD8B24A);
  else         col := TColor($FFCC2A2A);   { olCrimson }
  end;
  cv.FillRect(r, clLtGray);                 { the socket behind the fill }
  fh := (RectH(r) * fillNum) div fillDen;
  if fh > 0 then
    cv.FillRect(Rect(r.Left, r.Bottom - fh, r.Right, r.Bottom), col);
  cv.FrameRect(r, clBlack);
end;

function TTheme.CloseBoxRect(const wc: TWindowChrome): TRect;
begin
  CloseBoxRect := Rect(0, 0, 0, 0);
end;

function TTheme.ZoomBoxRect(const wc: TWindowChrome): TRect;
begin
  ZoomBoxRect := Rect(0, 0, 0, 0);
end;

function TTheme.IconifyBoxRect(const wc: TWindowChrome): TRect;
begin
  IconifyBoxRect := Rect(0, 0, 0, 0);
end;

{ ---- TSystem7Theme ---- }

function TSystem7Theme.TitleBarHeight: LongInt;
begin
  TitleBarHeight := 24;
end;

function TSystem7Theme.BorderWidth: LongInt;
begin
  BorderWidth := 2;
end;

function TSystem7Theme.ResizeMargin: LongInt;
begin
  ResizeMargin := 5;
end;

function TSystem7Theme.MenuBarHeight: LongInt;
begin
  MenuBarHeight := 20;
end;

function TSystem7Theme.MenuItemHeight: LongInt;
begin
  MenuItemHeight := 18;
end;

function TSystem7Theme.ScrollbarSize: LongInt;
begin
  ScrollbarSize := 16;
end;

function TSystem7Theme.CloseBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfClose in wc.Flags then
    CloseBoxRect := Rect(6, 6, 18, 18)
  else
    CloseBoxRect := Rect(0, 0, 0, 0);
end;

function TSystem7Theme.ZoomBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfZoom in wc.Flags then
    ZoomBoxRect := Rect(wc.W - 18, 6, wc.W - 6, 18)
  else
    ZoomBoxRect := Rect(0, 0, 0, 0);
end;

function TSystem7Theme.IconifyBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfMinimize in wc.Flags then
    IconifyBoxRect := Rect(wc.W - 34, 6, wc.W - 22, 18)
  else
    IconifyBoxRect := Rect(0, 0, 0, 0);
end;

procedure TSystem7Theme.DrawWindow(cv: TCanvas; const wc: TWindowChrome);
var
  tb, cb, zb, gb: TRect;
  cx, tw, i, yy, lStripe, rStripe, rboxL: LongInt;
begin
  { body and outer frame }
  cv.FillRect(Rect(0, 0, wc.W, wc.H), clWhite);
  cv.FrameRect(Rect(0, 0, wc.W, wc.H), clBlack);

  { title bar }
  tb := Rect(0, 0, wc.W, TitleBarHeight);
  cv.FillRect(tb, clWhite);
  cv.HLine(0, wc.W - 1, TitleBarHeight, clBlack);

  { racing stripes, only on the focused window, since the stripes are how a
    System 7 title bar shows it is active. They run between the boxes, not under
    them: start past the close box on the left and stop before the leftmost box
    on the right. }
  if wc.Active then begin
    if wfClose in wc.Flags then lStripe := CloseBoxRect(wc).Right + 4
    else lStripe := tb.Left + 6;
    rboxL := wc.W - 6;
    if wfZoom in wc.Flags then rboxL := ZoomBoxRect(wc).Left;
    if wfMinimize in wc.Flags then rboxL := IconifyBoxRect(wc).Left;
    rStripe := rboxL - 4;
    i := 0;
    yy := tb.Top + 5;
    while i < 6 do begin
      if rStripe > lStripe then cv.HLine(lStripe, rStripe, yy, clBlack);
      yy := yy + 2;
      Inc(i);
    end;
  end;

  { title text on a knockout, so the stripes do not run through it }
  tw := cv.TextWidth(wc.Title, frTitle);
  cx := (wc.W - tw) div 2;
  cv.FillRect(Rect(cx - 6, tb.Top + 3, cx + tw + 6, TitleBarHeight - 4), clWhite);
  cv.DrawText(cx, tb.Top + (TitleBarHeight - cv.TextHeight(frTitle)) div 2, wc.Title, clBlack, frTitle);

  { close box: a plain hollow square at the left, the System 7 close control }
  if wfClose in wc.Flags then begin
    cb := CloseBoxRect(wc);
    cv.FillRect(cb, clWhite);
    cv.FrameRect(cb, clBlack);
  end;

  { zoom box: a hollow square with a smaller hollow square tucked into its
    top-left corner, the System 7 zoom (maximize) control }
  if wfZoom in wc.Flags then begin
    zb := ZoomBoxRect(wc);
    cv.FillRect(zb, clWhite);
    cv.FrameRect(zb, clBlack);
    cv.FrameRect(Rect(zb.Left + 2, zb.Top + 2, zb.Left + 8, zb.Top + 8), clBlack);
  end;

  { iconify box: a hollow square with a low bar, for minimize to the strip.
    System 7 had no such control; it is here for the embedded window manager. }
  if wfMinimize in wc.Flags then begin
    zb := IconifyBoxRect(wc);
    cv.FillRect(zb, clWhite);
    cv.FrameRect(zb, clBlack);
    cv.FillRect(Rect(zb.Left + 3, zb.Bottom - 5, zb.Right - 3, zb.Bottom - 3), clBlack);
  end;

  { grow box in the bottom-right corner: two overlapping square outlines, the
    classic Mac resize-corner look. Only drawn when the window is tall enough to
    have a content area below the title bar. }
  if (wfGrow in wc.Flags) and (wc.H > TitleBarHeight + 18) then begin
    gb := Rect(wc.W - 16, wc.H - 16, wc.W, wc.H);
    cv.FillRect(gb, clWhite);
    cv.FrameRect(gb, clBlack);
    cv.FrameRect(Rect(gb.Left + 3, gb.Top + 3, gb.Left + 9, gb.Top + 9), clBlack);
    cv.FillRect(Rect(gb.Right - 8, gb.Bottom - 8, gb.Right - 2, gb.Bottom - 2), clWhite);
    cv.FrameRect(Rect(gb.Right - 8, gb.Bottom - 8, gb.Right - 2, gb.Bottom - 2), clBlack);
  end;
end;

{ ---- menu bar ---- }

procedure TSystem7Theme.DrawMenuBar(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(r, clWhite);
  cv.HLine(r.Left, r.Right - 1, r.Bottom - 1, clBlack);
end;

procedure TSystem7Theme.DrawMenuTitle(cv: TCanvas; const r: TRect;
  const caption: String; open: Boolean);
var
  tx: LongInt;
begin
  tx := r.Left + (RectW(r) - cv.TextWidth(caption, frLabel)) div 2;
  if open then begin
    { inverted: black field, white text, the classic pulled-down look }
    cv.FillRect(r, clBlack);
    cv.DrawText(tx, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clWhite, frLabel);
  end else
    cv.DrawText(tx, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clBlack, frLabel);
end;

procedure TSystem7Theme.DrawMenuPanel(cv: TCanvas; const r: TRect);
begin
  { white box with a black frame, plus a one-pixel drop shadow on the right and
    bottom so it reads as floating over the content }
  cv.HLine(r.Left + 2, r.Right, r.Bottom, clDkGray);
  cv.VLine(r.Right, r.Top + 2, r.Bottom, clDkGray);
  cv.FillRect(r, clWhite);
  cv.FrameRect(r, clBlack);
end;

procedure TSystem7Theme.DrawMenuItem(cv: TCanvas; const r: TRect;
  const caption: String; enabled, highlighted, separator: Boolean);
var
  midY: LongInt;
begin
  if separator then begin
    midY := (r.Top + r.Bottom) div 2;
    cv.HLine(r.Left + 2, r.Right - 3, midY, clGray);
    exit;
  end;
  if highlighted and enabled then begin
    cv.FillRect(r, clBlack);
    cv.DrawText(r.Left + 14, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clWhite, frLabel);
  end else if enabled then
    cv.DrawText(r.Left + 14, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clBlack, frLabel)
  else
    cv.DrawText(r.Left + 14, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clGray, frLabel);
end;

procedure TSystem7Theme.DrawButton(cv: TCanvas; const r: TRect; const caption: String;
  pressed, isDefault, enabled: Boolean);
var
  cx, cy: LongInt;
begin
  if isDefault then
    cv.FrameRect(Rect(r.Left - 3, r.Top - 3, r.Right + 3, r.Bottom + 3), clBlack);
  if pressed then cv.FillRect(r, clLtGray) else cv.FillRect(r, clWhite);
  cv.FrameRect(r, clBlack);
  cx := (r.Left + r.Right) div 2 - cv.TextWidth(caption, frLabel) div 2;
  cy := (r.Top + r.Bottom) div 2 - cv.TextHeight(frLabel) div 2;
  cv.DrawText(cx, cy, caption, clBlack, frLabel);
end;

procedure TSystem7Theme.DrawFocusRing(cv: TCanvas; const r: TRect);
var
  fr: TRect;
  x, y: LongInt;
begin
  { a dotted rectangle inset inside the control, the keyboard-focus marker }
  fr := Inset(r, 3);
  x := fr.Left;
  while x < fr.Right do begin
    cv.HLine(x, x, fr.Top, clBlack);
    cv.HLine(x, x, fr.Bottom - 1, clBlack);
    x := x + 2;
  end;
  y := fr.Top;
  while y < fr.Bottom do begin
    cv.VLine(fr.Left, y, y, clBlack);
    cv.VLine(fr.Right - 1, y, y, clBlack);
    y := y + 2;
  end;
end;

procedure TSystem7Theme.DrawPanel(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(r, clLtGray);
  cv.FrameRect(r, clBlack);
end;

procedure TSystem7Theme.DrawDialog(cv: TCanvas; const r: TRect);
begin
  { a soft drop shadow two pixels down and right }
  cv.FillRect(Rect(r.Left + 3, r.Bottom, r.Right + 3, r.Bottom + 3), clDkGray);
  cv.FillRect(Rect(r.Right, r.Top + 3, r.Right + 3, r.Bottom + 3), clDkGray);
  { the light body with a bold double black frame }
  cv.FillRect(r, clLtGray);
  cv.FrameRect(r, clBlack);
  cv.FrameRect(Inset(r, 2), clBlack);
end;

procedure TSystem7Theme.DrawIcon(cv: TCanvas; x, y: LongInt;
  const g: TIconGlyph; scale: LongInt; selected: Boolean);
var
  paperTone, inkTone: TColor;
  r: TRect;
begin
  if selected then begin paperTone := clBlack; inkTone := clWhite; end
  else begin paperTone := clWhite; inkTone := clBlack; end;
  if (g.Vec <> nil) and (Length(g.Ink) = 0) then begin
    { scalable vector glyph: fill the box on selection so the strokes invert
      cleanly, the way the paper plane does for a bitmap glyph }
    r := Rect(x, y, x + g.W * scale, y + g.H * scale);
    if selected then cv.FillRect(r, paperTone);
    PgDrawIcon(cv, g.Vec, r, inkTone);
    exit;
  end;
  if Length(g.Paper) > 0 then
    cv.DrawBitmap(x, y, g.W, g.H, g.RowBytes, g.Paper, 0, scale, paperTone);
  if Length(g.Ink) > 0 then
    cv.DrawBitmap(x, y, g.W, g.H, g.RowBytes, g.Ink, 0, scale, inkTone);
end;

procedure TSystem7Theme.DrawTile(cv: TCanvas; const r: TRect;
  const caption: String; const g: TIconGlyph; scale: LongInt;
  selected: Boolean);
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
    cv.FillRect(tr, clBlack);
    cv.DrawText(tx, ty, caption, clWhite, frLabel);
  end else
    cv.DrawText(tx, ty, caption, clBlack, frLabel);
end;

procedure TSystem7Theme.DrawGroupBox(cv: TCanvas; const r: TRect; const caption: String);
var
  capH, midY, tw: LongInt;
  fr: TRect;
begin
  { an etched rectangle whose top edge runs through the middle of the caption,
    with the caption text breaking the line at the top-left }
  capH := cv.TextHeight(frHeading);
  if capH <= 0 then capH := 12;
  midY := r.Top + capH div 2;
  fr := Rect(r.Left, midY, r.Right, r.Bottom);
  cv.FrameRect(fr, clGray);
  if caption <> '' then begin
    tw := cv.TextWidth(caption, frHeading);
    { clear the frame's top line behind the caption, then draw it }
    cv.FillRect(Rect(r.Left + 8, midY, r.Left + 12 + tw, midY + 1), clWhite);
    cv.DrawText(r.Left + 10, r.Top, caption, clBlack, frHeading);
  end;
end;

{ the sort-direction indicator, drawn from the CC0 filter-asc / filter-desc
  vector icons (shorter-to-longer bars for ascending, the reverse for
  descending). The icon pointers are into the static pgvec table, so they are
  looked up once and cached. Shared by both themes' header cells. }
var
  gSortAsc: PPgVecIcon = nil;
  gSortDesc: PPgVecIcon = nil;

procedure DrawSortGlyph(cv: TCanvas; const r: TRect; asc: Boolean; ink: TColor);
var
  ic: PPgVecIcon;
  sz, top: LongInt;
begin
  if asc then begin
    if gSortAsc = nil then gSortAsc := PgVecFind('filter-asc');
    ic := gSortAsc;
  end else begin
    if gSortDesc = nil then gSortDesc := PgVecFind('filter-desc');
    ic := gSortDesc;
  end;
  if ic = nil then exit;
  sz := RectH(r) - 8;
  if sz > 14 then sz := 14;
  if sz < 8 then sz := 8;
  top := r.Top + (RectH(r) - sz) div 2;
  PgDrawIcon(cv, ic, Rect(r.Right - sz - 4, top, r.Right - 4, top + sz), ink);
end;

procedure TSystem7Theme.DrawHeaderCell(cv: TCanvas; const r: TRect;
  const caption: String; sorted, asc: Boolean);
var
  th, ty: LongInt;
begin
  cv.FillRect(r, clLtGray);
  { a light top-left, dark bottom-right, so the cell reads as slightly raised }
  cv.HLine(r.Left, r.Right, r.Top, clWhite);
  cv.HLine(r.Left, r.Right, r.Bottom - 1, clDkGray);
  cv.VLine(r.Right - 1, r.Top, r.Bottom, clDkGray);
  th := cv.TextHeight(frHeading);
  if th <= 0 then th := 12;
  ty := r.Top + (RectH(r) - th) div 2;
  cv.DrawText(r.Left + 4, ty, caption, clBlack, frHeading);
  if sorted then DrawSortGlyph(cv, r, asc, clBlack);
end;

procedure TSystem7Theme.DrawTwisty(cv: TCanvas; const r: TRect; expanded: Boolean;
  ink: TColor);
var
  cx, cy, i: LongInt;
begin
  { a 7-pixel triangle, pointing down when expanded and right when collapsed }
  if expanded then begin
    cx := r.Left + (RectW(r) - 7) div 2;
    cy := r.Top + (RectH(r) - 4) div 2;
    for i := 0 to 3 do cv.HLine(cx + i, cx + 6 - i, cy + i, ink);
  end else begin
    cx := r.Left + (RectW(r) - 4) div 2;
    cy := r.Top + (RectH(r) - 7) div 2;
    for i := 0 to 3 do cv.VLine(cx + i, cy + i, cy + 7 - i, ink);
  end;
end;

procedure TSystem7Theme.DrawField(cv: TCanvas; const r: TRect; focused: Boolean);
begin
  cv.FillRect(r, clWhite);
  cv.FrameRect(r, clBlack);
  { a focused field doubles its frame inward, the keyboard-focus cue }
  if focused then cv.FrameRect(Inset(r, 1), clBlack);
end;

procedure TSystem7Theme.DrawCheckBox(cv: TCanvas; const r: TRect; checked: Boolean);
begin
  cv.FillRect(r, clWhite);
  cv.FrameRect(r, clBlack);
  if checked then cv.FillRect(Inset(r, 3), clBlack);
end;

procedure TSystem7Theme.DrawRadio(cv: TCanvas; const r: TRect; selected: Boolean);
var
  cx, cy, rad, y, half: LongInt;
begin
  { a round-ish button: a framed box with the corners trimmed, a dot when on }
  cx := (r.Left + r.Right) div 2;
  cy := (r.Top + r.Bottom) div 2;
  rad := RectW(r) div 2;
  cv.FillRect(r, clWhite);
  for y := r.Top to r.Bottom - 1 do begin
    half := rad;
    if (y = r.Top) or (y = r.Bottom - 1) then half := rad - 2
    else if (y = r.Top + 1) or (y = r.Bottom - 2) then half := rad - 1;
    cv.HLine(cx - half, cx + half - 1, y, clBlack);
  end;
  cv.FillRect(Inset(r, 2), clWhite);
  if selected then cv.FillRect(Inset(r, 4), clBlack);
end;

procedure TSystem7Theme.DrawStepper(cv: TCanvas; const r: TRect; upHot, dnHot: Boolean);
var
  mid, cx: LongInt;
  up, dn: TRect;

  procedure Arrow(const box: TRect; pointUp: Boolean);
  var
    yc, k, j: LongInt;
  begin
    yc := (box.Top + box.Bottom) div 2;
    for j := 0 to 3 do begin
      if pointUp then k := 3 - j else k := j;
      cv.HLine(cx - k, cx + k, yc - 2 + j, clBlack);
    end;
  end;

begin
  mid := (r.Top + r.Bottom) div 2;
  cx := (r.Left + r.Right) div 2;
  up := Rect(r.Left, r.Top, r.Right, mid);
  dn := Rect(r.Left, mid, r.Right, r.Bottom);
  if upHot then cv.FillRect(up, clLtGray) else cv.FillRect(up, clWhite);
  if dnHot then cv.FillRect(dn, clLtGray) else cv.FillRect(dn, clWhite);
  cv.FrameRect(up, clBlack);
  cv.FrameRect(dn, clBlack);
  Arrow(up, True);
  Arrow(dn, False);
end;

procedure TSystem7Theme.DrawDropArrow(cv: TCanvas; const r: TRect);
var
  cx, cy, j: LongInt;
begin
  cv.FillRect(r, clWhite);
  cv.FrameRect(r, clBlack);
  cx := (r.Left + r.Right) div 2;
  cy := (r.Top + r.Bottom) div 2;
  for j := 0 to 3 do
    cv.HLine(cx - (3 - j), cx + (3 - j), cy - 2 + j, clBlack);   { a down arrow }
end;

procedure TSystem7Theme.DrawSash(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(r, clLtGray);
  cv.FrameRect(r, clGray);
end;

procedure TSystem7Theme.DrawSlot(cv: TCanvas; const r: TRect; hot, filled: Boolean);
begin
  cv.FillRect(r, clParch);
  { engraved look: dark top and left, light bottom and right }
  cv.HLine(r.Left, r.Right - 1, r.Top, clDkGray);
  cv.VLine(r.Left, r.Top, r.Bottom - 1, clDkGray);
  cv.HLine(r.Left, r.Right - 1, r.Bottom - 1, clGray);
  cv.VLine(r.Right - 1, r.Top, r.Bottom - 1, clGray);
end;

procedure TSystem7Theme.DrawSlider(cv: TCanvas; const r, knob: TRect);
var
  horiz: Boolean;
  groove: TRect;
  cx, cy: LongInt;
begin
  { a recessed groove along the long axis, with a raised knob over it }
  horiz := RectW(r) > RectH(r);
  if horiz then begin
    cy := (r.Top + r.Bottom) div 2;
    groove := Rect(r.Left + 2, cy - 2, r.Right - 2, cy + 2);
  end else begin
    cx := (r.Left + r.Right) div 2;
    groove := Rect(cx - 2, r.Top + 2, cx + 2, r.Bottom - 2);
  end;
  cv.FillRect(groove, clLtGray);
  cv.FrameRect(groove, clGray);
  cv.FillRect(knob, clWhite);
  cv.FrameRect(knob, clBlack);
end;

procedure TSystem7Theme.DrawProgress(cv: TCanvas; const r, fill: TRect);
begin
  { a sunken white well with a solid dark-gray thermometer fill }
  cv.FillRect(r, clWhite);
  if RectW(fill) > 0 then cv.FillRect(fill, clDkGray);
  cv.FrameRect(r, clBlack);
end;

procedure TSystem7Theme.DrawTab(cv: TCanvas; const r: TRect; const caption: String; active: Boolean);
var
  cx: LongInt;
begin
  if active then cv.FillRect(r, clWhite) else cv.FillRect(r, clLtGray);
  cv.FrameRect(r, clBlack);
  cx := (r.Left + r.Right) div 2 - cv.TextWidth(caption, frLabel) div 2;
  cv.DrawText(cx, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clBlack, frLabel);
end;

procedure TSystem7Theme.DrawScrollbar(cv: TCanvas; const bar, thumb: TRect);
var
  a: LongInt;
  b1, b2: TRect;
  horiz: Boolean;
begin
  { a wider-than-tall bar is horizontal; arrows sit at the two ends }
  a := ScrollbarSize;
  horiz := RectW(bar) > RectH(bar);
  cv.FillRect(bar, clLtGray);
  cv.FrameRect(bar, clBlack);
  if horiz then begin
    b1 := Rect(bar.Left, bar.Top, bar.Left + a, bar.Bottom);
    b2 := Rect(bar.Right - a, bar.Top, bar.Right, bar.Bottom);
  end else begin
    b1 := Rect(bar.Left, bar.Top, bar.Right, bar.Top + a);
    b2 := Rect(bar.Left, bar.Bottom - a, bar.Right, bar.Bottom);
  end;
  cv.FillRect(b1, clWhite); cv.FrameRect(b1, clBlack);
  cv.FillRect(b2, clWhite); cv.FrameRect(b2, clBlack);
  if horiz then begin
    cv.FillRect(Rect(b1.Left + 6, b1.Top + 5, b1.Left + 9, b1.Bottom - 5), clDkGray);
    cv.FillRect(Rect(b2.Right - 9, b2.Top + 5, b2.Right - 6, b2.Bottom - 5), clDkGray);
  end else begin
    cv.FillRect(Rect(b1.Left + 5, b1.Top + 6, b1.Right - 5, b1.Top + 9), clDkGray);
    cv.FillRect(Rect(b2.Left + 5, b2.Bottom - 9, b2.Right - 5, b2.Bottom - 6), clDkGray);
  end;
  cv.FillRect(thumb, clWhite);
  cv.FrameRect(thumb, clBlack);
end;

{ ---- TWinXpTheme (Luna) ---- }

const
  { the Luna palette, all opaque $AARRGGBB }
  clXpTitleTop   = TColor($FF3A93FF);   { active title gradient, top (light) }
  clXpTitleBot   = TColor($FF0A52D6);   { active title gradient, bottom (dark) }
  clXpTitleTopIn = TColor($FFB0C4DE);   { inactive title gradient, top }
  clXpTitleBotIn = TColor($FF8098B8);   { inactive title gradient, bottom }
  clXpBorder     = TColor($FF0054E3);   { the blue window frame }
  clXpBorderIn   = TColor($FF9DB9D6);   { the frame when inactive }
  clXpBg         = TColor($FFECE9D8);   { the beige control background }
  clXpFaceTop    = TColor($FFFFFFFF);   { button face gradient, top }
  clXpFaceBot    = TColor($FFC7D0DB);   { button face gradient, bottom }
  clXpFacePrTop  = TColor($FFB5C0CC);   { pressed button, top (darker) }
  clXpFacePrBot  = TColor($FFDCE2E8);   { pressed button, bottom }
  clXpBtnLine    = TColor($FF003C74);   { the dark button outline }
  clXpHi         = TColor($FF316AC5);   { selection and menu highlight }
  clXpHiText     = clWhite;
  clXpField      = clWhite;
  clXpShadow     = TColor($FF808080);   { sunken-well top-left }
  clXpLight      = clWhite;             { sunken-well bottom-right }
  clXpGroove     = TColor($FFD4D0C8);
  clXpCloseTop   = TColor($FFF4A28F);   { close button gradient, top }
  clXpCloseBot   = TColor($FFC1361F);   { close button gradient, bottom }
  clXpText       = clBlack;
  clXpDisText    = TColor($FF8C8C8C);
  clXpProgress   = TColor($FF1BA01B);   { the segmented progress-bar green }

{ one colour a fraction t of the way from a to b, per channel, t in 0..255 }
function Lerp(a, b: TColor; t: LongInt): TColor;
var
  ar, ag, ab, br, bg, bb, rr, gg, bbv: LongInt;
begin
  ar := (a shr 16) and $FF; ag := (a shr 8) and $FF; ab := a and $FF;
  br := (b shr 16) and $FF; bg := (b shr 8) and $FF; bb := b and $FF;
  rr := ar + (br - ar) * t div 255;
  gg := ag + (bg - ag) * t div 255;
  bbv := ab + (bb - ab) * t div 255;
  Lerp := TColor($FF000000) or (rr shl 16) or (gg shl 8) or bbv;
end;

{ a vertical gradient from cTop at the top row to cBot at the bottom, one FillRect
  row at a time, so it uses no primitive the canvas lacks }
procedure VGrad(cv: TCanvas; const r: TRect; cTop, cBot: TColor);
var
  y, h, t: LongInt;
begin
  h := RectH(r);
  if h <= 1 then begin cv.FillRect(r, cTop); exit; end;
  for y := r.Top to r.Bottom - 1 do begin
    t := (y - r.Top) * 255 div (h - 1);
    cv.HLine(r.Left, r.Right - 1, y, Lerp(cTop, cBot, t));
  end;
end;

{ a 3D edge: a raised or sunken one-pixel bevel around r }
procedure TWinXpTheme.Bevel(cv: TCanvas; const r: TRect; sunken: Boolean);
var
  tl, br: TColor;
begin
  if sunken then begin tl := clXpShadow; br := clXpLight; end
  else begin tl := clXpLight; br := clXpShadow; end;
  cv.HLine(r.Left, r.Right - 1, r.Top, tl);
  cv.VLine(r.Left, r.Top, r.Bottom - 1, tl);
  cv.HLine(r.Left, r.Right - 1, r.Bottom - 1, br);
  cv.VLine(r.Right - 1, r.Top, r.Bottom - 1, br);
end;

function TWinXpTheme.TitleBarHeight: LongInt; begin TitleBarHeight := 28; end;
function TWinXpTheme.BorderWidth: LongInt; begin BorderWidth := 3; end;
function TWinXpTheme.ResizeMargin: LongInt; begin ResizeMargin := 4; end;
function TWinXpTheme.MenuBarHeight: LongInt; begin MenuBarHeight := 20; end;
function TWinXpTheme.MenuItemHeight: LongInt; begin MenuItemHeight := 20; end;
function TWinXpTheme.ScrollbarSize: LongInt; begin ScrollbarSize := 17; end;

function TWinXpTheme.CloseBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfClose in wc.Flags then
    CloseBoxRect := Rect(wc.W - 26, 6, wc.W - 6, 23)
  else
    CloseBoxRect := Rect(0, 0, 0, 0);
end;

function TWinXpTheme.ZoomBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfZoom in wc.Flags then
    ZoomBoxRect := Rect(wc.W - 48, 6, wc.W - 28, 23)
  else
    ZoomBoxRect := Rect(0, 0, 0, 0);
end;

function TWinXpTheme.IconifyBoxRect(const wc: TWindowChrome): TRect;
begin
  if wfMinimize in wc.Flags then
    IconifyBoxRect := Rect(wc.W - 70, 6, wc.W - 50, 23)
  else
    IconifyBoxRect := Rect(0, 0, 0, 0);
end;

procedure TWinXpTheme.DrawWindow(cv: TCanvas; const wc: TWindowChrome);
var
  tb, cb, zb, gb: TRect;
  i, ty, gx, gy: LongInt;
  frame: TColor;
begin
  if wc.Active then frame := clXpBorder else frame := clXpBorderIn;

  { the blue frame shows at the edges; the beige body fills inside it }
  cv.FillRect(Rect(0, 0, wc.W, wc.H), frame);
  cv.FillRect(Rect(3, TitleBarHeight, wc.W - 3, wc.H - 3), clXpBg);

  { the title bar: a full-width blue gradient }
  tb := Rect(0, 0, wc.W, TitleBarHeight);
  if wc.Active then VGrad(cv, tb, clXpTitleTop, clXpTitleBot)
  else VGrad(cv, tb, clXpTitleTopIn, clXpTitleBotIn);

  { the caption at the left, white, with a faint shadow for legibility }
  ty := tb.Top + (TitleBarHeight - cv.TextHeight(frTitle)) div 2;
  cv.DrawText(9, ty + 1, wc.Title, clXpBtnLine, frTitle);
  cv.DrawText(8, ty, wc.Title, clWhite, frTitle);

  { close button: a red gradient with a white X }
  if wfClose in wc.Flags then begin
    cb := CloseBoxRect(wc);
    VGrad(cv, cb, clXpCloseTop, clXpCloseBot);
    cv.FrameRect(cb, clXpBtnLine);
    gx := (cb.Left + cb.Right) div 2;
    gy := (cb.Top + cb.Bottom) div 2;
    for i := -3 to 3 do begin
      cv.HLine(gx + i, gx + i, gy + i, clWhite);
      cv.HLine(gx + i, gx + i, gy - i, clWhite);
    end;
  end;

  { zoom (maximize) button: a blue face with a square glyph }
  if wfZoom in wc.Flags then begin
    zb := ZoomBoxRect(wc);
    if wc.Active then VGrad(cv, zb, clXpTitleTop, clXpTitleBot)
    else VGrad(cv, zb, clXpTitleTopIn, clXpTitleBotIn);
    cv.FrameRect(zb, clXpBtnLine);
    gb := Rect(zb.Left + 5, zb.Top + 4, zb.Right - 5, zb.Bottom - 4);
    cv.FrameRect(gb, clWhite);
    cv.HLine(gb.Left, gb.Right - 1, gb.Top + 1, clWhite);   { the title band }
  end;

  { iconify (minimize) button: a blue face with a low bar }
  if wfMinimize in wc.Flags then begin
    zb := IconifyBoxRect(wc);
    if wc.Active then VGrad(cv, zb, clXpTitleTop, clXpTitleBot)
    else VGrad(cv, zb, clXpTitleTopIn, clXpTitleBotIn);
    cv.FrameRect(zb, clXpBtnLine);
    cv.FillRect(Rect(zb.Left + 5, zb.Bottom - 7, zb.Right - 5, zb.Bottom - 4), clWhite);
  end;

  { a resize grip of grey dots in the bottom-right corner }
  if wfGrow in wc.Flags then begin
    gb := Rect(wc.W - 14, wc.H - 14, wc.W - 3, wc.H - 3);
    for i := 0 to 2 do
      cv.FillRect(Rect(gb.Right - 2 - i * 4, gb.Bottom - 2 - i * 4,
                       gb.Right - i * 4, gb.Bottom - i * 4), clXpShadow);
  end;
end;

procedure TWinXpTheme.DrawMenuBar(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(r, clXpBg);
  cv.HLine(r.Left, r.Right - 1, r.Bottom - 1, clXpGroove);
end;

procedure TWinXpTheme.DrawMenuTitle(cv: TCanvas; const r: TRect;
  const caption: String; open: Boolean);
var
  tx: LongInt;
begin
  tx := r.Left + (RectW(r) - cv.TextWidth(caption, frLabel)) div 2;
  if open then begin
    cv.FillRect(r, clXpHi);
    cv.DrawText(tx, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clXpHiText, frLabel);
  end else
    cv.DrawText(tx, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clXpText, frLabel);
end;

procedure TWinXpTheme.DrawMenuPanel(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(r, clWhite);
  { the pale left gutter strip XP menus carry }
  cv.FillRect(Rect(r.Left, r.Top, r.Left + 22, r.Bottom), clXpBg);
  cv.FrameRect(r, clXpGroove);
end;

procedure TWinXpTheme.DrawMenuItem(cv: TCanvas; const r: TRect;
  const caption: String; enabled, highlighted, separator: Boolean);
var
  midY: LongInt;
begin
  if separator then begin
    midY := (r.Top + r.Bottom) div 2;
    cv.HLine(r.Left + 24, r.Right - 3, midY, clXpGroove);
    exit;
  end;
  if highlighted and enabled then begin
    cv.FillRect(r, clXpHi);
    cv.DrawText(r.Left + 26, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clXpHiText, frLabel);
  end else if enabled then
    cv.DrawText(r.Left + 26, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clXpText, frLabel)
  else
    cv.DrawText(r.Left + 26, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clXpDisText, frLabel);
end;

procedure TWinXpTheme.DrawButton(cv: TCanvas; const r: TRect; const caption: String;
  pressed, isDefault, enabled: Boolean);
var
  cx, cy: LongInt;
  tcol: TColor;
begin
  if pressed then VGrad(cv, r, clXpFacePrTop, clXpFacePrBot)
  else if not enabled then cv.FillRect(r, clXpBg)
  else VGrad(cv, r, clXpFaceTop, clXpFaceBot);
  cv.FrameRect(r, clXpBtnLine);
  { a default or focused-looking button gets an inner blue ring }
  if isDefault then cv.FrameRect(Inset(r, 1), clXpBorder);
  cx := (r.Left + r.Right) div 2 - cv.TextWidth(caption, frLabel) div 2;
  cy := (r.Top + r.Bottom) div 2 - cv.TextHeight(frLabel) div 2;
  if pressed then begin Inc(cx); Inc(cy); end;
  if enabled then tcol := clXpText else tcol := clXpDisText;
  cv.DrawText(cx, cy, caption, tcol, frLabel);
end;

procedure TWinXpTheme.DrawFocusRing(cv: TCanvas; const r: TRect);
var
  fr: TRect;
  x, y: LongInt;
begin
  fr := Inset(r, 3);
  x := fr.Left;
  while x < fr.Right do begin
    cv.HLine(x, x, fr.Top, clXpBtnLine);
    cv.HLine(x, x, fr.Bottom - 1, clXpBtnLine);
    x := x + 2;
  end;
  y := fr.Top;
  while y < fr.Bottom do begin
    cv.VLine(fr.Left, y, y, clXpBtnLine);
    cv.VLine(fr.Right - 1, y, y, clXpBtnLine);
    y := y + 2;
  end;
end;

procedure TWinXpTheme.DrawPanel(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(r, clXpBg);
  cv.FrameRect(r, clXpGroove);
end;

procedure TWinXpTheme.DrawDialog(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(Rect(r.Left + 3, r.Bottom, r.Right + 3, r.Bottom + 3), clXpShadow);
  cv.FillRect(Rect(r.Right, r.Top + 3, r.Right + 3, r.Bottom + 3), clXpShadow);
  cv.FillRect(r, clXpBg);
  cv.FrameRect(r, clXpBorder);
  cv.FrameRect(Inset(r, 1), clXpBorder);
end;

procedure TWinXpTheme.DrawIcon(cv: TCanvas; x, y: LongInt;
  const g: TIconGlyph; scale: LongInt; selected: Boolean);
begin
  { XP does not swap the glyph tones; selection is a blue wash the tile draws,
    so here the glyph is always paper-light, ink-dark. }
  if selected then
    cv.FillRect(Rect(x - 2, y - 2, x + g.W * scale + 2, y + g.H * scale + 2), clXpHi);
  if (g.Vec <> nil) and (Length(g.Ink) = 0) then begin
    PgDrawIcon(cv, g.Vec, Rect(x, y, x + g.W * scale, y + g.H * scale), clXpText);
    exit;
  end;
  if Length(g.Paper) > 0 then
    cv.DrawBitmap(x, y, g.W, g.H, g.RowBytes, g.Paper, 0, scale, clWhite);
  if Length(g.Ink) > 0 then
    cv.DrawBitmap(x, y, g.W, g.H, g.RowBytes, g.Ink, 0, scale, clXpText);
end;

procedure TWinXpTheme.DrawTile(cv: TCanvas; const r: TRect;
  const caption: String; const g: TIconGlyph; scale: LongInt;
  selected: Boolean);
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
    cv.FillRect(tr, clXpHi);
    cv.DrawText(tx, ty, caption, clXpHiText, frLabel);
  end else
    cv.DrawText(tx, ty, caption, clXpText, frLabel);
end;

procedure TWinXpTheme.DrawGroupBox(cv: TCanvas; const r: TRect; const caption: String);
var
  capH, midY, tw: LongInt;
  fr: TRect;
begin
  capH := cv.TextHeight(frHeading);
  if capH <= 0 then capH := 12;
  midY := r.Top + capH div 2;
  fr := Rect(r.Left, midY, r.Right, r.Bottom);
  cv.FrameRect(fr, clXpGroove);
  if caption <> '' then begin
    tw := cv.TextWidth(caption, frHeading);
    cv.FillRect(Rect(r.Left + 8, midY, r.Left + 12 + tw, midY + 1), clXpBg);
    cv.DrawText(r.Left + 10, r.Top, caption, clXpBorder, frHeading);
  end;
end;

procedure TWinXpTheme.DrawHeaderCell(cv: TCanvas; const r: TRect;
  const caption: String; sorted, asc: Boolean);
var
  th, ty: LongInt;
begin
  VGrad(cv, r, clXpFaceTop, clXpFaceBot);
  cv.VLine(r.Right - 1, r.Top, r.Bottom - 1, clXpGroove);
  cv.HLine(r.Left, r.Right - 1, r.Bottom - 1, clXpGroove);
  th := cv.TextHeight(frHeading);
  if th <= 0 then th := 12;
  ty := r.Top + (RectH(r) - th) div 2;
  cv.DrawText(r.Left + 4, ty, caption, clXpText, frHeading);
  if sorted then DrawSortGlyph(cv, r, asc, clXpBorder);
end;

procedure TWinXpTheme.DrawTwisty(cv: TCanvas; const r: TRect; expanded: Boolean;
  ink: TColor);
var
  bx: TRect;
  cx, cy: LongInt;
begin
  { the XP tree node box: a bordered square with a minus when open, a plus when
    closed. ink is ignored; the box is its own colour. }
  bx := Rect(r.Left + (RectW(r) - 9) div 2, r.Top + (RectH(r) - 9) div 2,
             r.Left + (RectW(r) - 9) div 2 + 9, r.Top + (RectH(r) - 9) div 2 + 9);
  cv.FillRect(bx, clWhite);
  cv.FrameRect(bx, clXpShadow);
  cx := (bx.Left + bx.Right) div 2;
  cy := (bx.Top + bx.Bottom) div 2;
  cv.HLine(bx.Left + 2, bx.Right - 3, cy, clXpText);
  if not expanded then cv.VLine(cx, bx.Top + 2, bx.Bottom - 3, clXpText);
end;

procedure TWinXpTheme.DrawField(cv: TCanvas; const r: TRect; focused: Boolean);
begin
  cv.FillRect(r, clXpField);
  Bevel(cv, r, True);
  if focused then cv.FrameRect(r, clXpBorder);
end;

procedure TWinXpTheme.DrawCheckBox(cv: TCanvas; const r: TRect; checked: Boolean);
var
  cx, cy, i: LongInt;
begin
  cv.FillRect(r, clXpField);
  Bevel(cv, r, True);
  if checked then begin
    { a blue check mark: a short down-stroke then a longer up-stroke }
    cx := r.Left + RectW(r) div 2 - 1;
    cy := r.Top + RectH(r) div 2 + 2;
    for i := 0 to 2 do cv.VLine(cx - 2 + i, cy - 2 + i, cy + i, clXpBorder);
    for i := 0 to 4 do cv.VLine(cx + 1 + i, cy - i, cy + 2 - i, clXpBorder);
  end;
end;

procedure TWinXpTheme.DrawRadio(cv: TCanvas; const r: TRect; selected: Boolean);
var
  cx, cy, rad, y, half: LongInt;
begin
  cx := (r.Left + r.Right) div 2;
  cy := (r.Top + r.Bottom) div 2;
  rad := RectW(r) div 2;
  cv.FillRect(r, clXpBg);
  for y := r.Top to r.Bottom - 1 do begin
    half := rad;
    if (y = r.Top) or (y = r.Bottom - 1) then half := rad - 2
    else if (y = r.Top + 1) or (y = r.Bottom - 2) then half := rad - 1;
    cv.HLine(cx - half, cx + half - 1, y, clXpShadow);
  end;
  cv.FillRect(Inset(r, 2), clXpField);
  if selected then cv.FillRect(Inset(r, 4), clXpBorder);
end;

procedure TWinXpTheme.DrawStepper(cv: TCanvas; const r: TRect; upHot, dnHot: Boolean);
var
  mid, cx: LongInt;
  up, dn: TRect;

  procedure Arrow(const box: TRect; pointUp: Boolean);
  var
    yc, k, j: LongInt;
  begin
    yc := (box.Top + box.Bottom) div 2;
    for j := 0 to 3 do begin
      if pointUp then k := 3 - j else k := j;
      cv.HLine(cx - k, cx + k, yc - 2 + j, clXpText);
    end;
  end;

begin
  mid := (r.Top + r.Bottom) div 2;
  cx := (r.Left + r.Right) div 2;
  up := Rect(r.Left, r.Top, r.Right, mid);
  dn := Rect(r.Left, mid, r.Right, r.Bottom);
  if upHot then VGrad(cv, up, clXpFacePrTop, clXpFacePrBot)
  else VGrad(cv, up, clXpFaceTop, clXpFaceBot);
  if dnHot then VGrad(cv, dn, clXpFacePrTop, clXpFacePrBot)
  else VGrad(cv, dn, clXpFaceTop, clXpFaceBot);
  cv.FrameRect(up, clXpBtnLine);
  cv.FrameRect(dn, clXpBtnLine);
  Arrow(up, True);
  Arrow(dn, False);
end;

procedure TWinXpTheme.DrawDropArrow(cv: TCanvas; const r: TRect);
var
  cx, cy, j: LongInt;
begin
  VGrad(cv, r, clXpFaceTop, clXpFaceBot);
  cv.FrameRect(r, clXpBtnLine);
  cx := (r.Left + r.Right) div 2;
  cy := (r.Top + r.Bottom) div 2;
  for j := 0 to 3 do
    cv.HLine(cx - (3 - j), cx + (3 - j), cy - 2 + j, clXpText);
end;

procedure TWinXpTheme.DrawSash(cv: TCanvas; const r: TRect);
begin
  cv.FillRect(r, clXpBg);
  cv.FrameRect(r, clXpGroove);
end;

procedure TWinXpTheme.DrawSlot(cv: TCanvas; const r: TRect; hot, filled: Boolean);
begin
  cv.FillRect(r, clXpField);
  Bevel(cv, r, True);
end;

procedure TWinXpTheme.DrawSlider(cv: TCanvas; const r, knob: TRect);
var
  horiz: Boolean;
  groove: TRect;
  cx, cy: LongInt;
begin
  horiz := RectW(r) > RectH(r);
  if horiz then begin
    cy := (r.Top + r.Bottom) div 2;
    groove := Rect(r.Left + 2, cy - 2, r.Right - 2, cy + 2);
  end else begin
    cx := (r.Left + r.Right) div 2;
    groove := Rect(cx - 2, r.Top + 2, cx + 2, r.Bottom - 2);
  end;
  cv.FillRect(groove, clXpField);
  Bevel(cv, groove, True);
  VGrad(cv, knob, clXpFaceTop, clXpFaceBot);
  cv.FrameRect(knob, clXpBtnLine);
end;

procedure TWinXpTheme.DrawProgress(cv: TCanvas; const r, fill: TRect);
const
  SegW = 8;   { chunk width }
  SegGap = 2; { gap between chunks }
var
  inner, seg: TRect;
  x, top, bot, fillRight: LongInt;
begin
  { a beveled white trough filled with discrete green chunks, the Luna look }
  cv.FillRect(r, clXpField);
  Bevel(cv, r, True);
  inner := Inset(r, 2);
  top := inner.Top;
  bot := inner.Bottom;
  fillRight := fill.Right;
  if fillRight > inner.Right then fillRight := inner.Right;
  x := inner.Left;
  while x + SegW <= fillRight do begin
    seg := Rect(x, top, x + SegW, bot);
    cv.FillRect(seg, clXpProgress);
    x := x + SegW + SegGap;
  end;
  { a partial final chunk so low values still show something }
  if (x < fillRight) and (fillRight - x >= 2) then
    cv.FillRect(Rect(x, top, fillRight, bot), clXpProgress);
end;

procedure TWinXpTheme.DrawTab(cv: TCanvas; const r: TRect; const caption: String; active: Boolean);
var
  cx: LongInt;
begin
  if active then VGrad(cv, r, clXpFaceTop, clXpFaceBot)
  else cv.FillRect(r, clXpBg);
  cv.FrameRect(r, clXpGroove);
  if active then cv.HLine(r.Left + 1, r.Right - 2, r.Top, clXpBorder);
  cx := (r.Left + r.Right) div 2 - cv.TextWidth(caption, frLabel) div 2;
  cv.DrawText(cx, r.Top + (RectH(r) - cv.TextHeight(frLabel)) div 2, caption, clXpText, frLabel);
end;

procedure TWinXpTheme.DrawScrollbar(cv: TCanvas; const bar, thumb: TRect);
var
  a: LongInt;
  b1, b2: TRect;
  horiz: Boolean;
begin
  a := ScrollbarSize;
  horiz := RectW(bar) > RectH(bar);
  cv.FillRect(bar, clXpBg);
  if horiz then begin
    b1 := Rect(bar.Left, bar.Top, bar.Left + a, bar.Bottom);
    b2 := Rect(bar.Right - a, bar.Top, bar.Right, bar.Bottom);
  end else begin
    b1 := Rect(bar.Left, bar.Top, bar.Right, bar.Top + a);
    b2 := Rect(bar.Left, bar.Bottom - a, bar.Right, bar.Bottom);
  end;
  VGrad(cv, b1, clXpFaceTop, clXpFaceBot); cv.FrameRect(b1, clXpBtnLine);
  VGrad(cv, b2, clXpFaceTop, clXpFaceBot); cv.FrameRect(b2, clXpBtnLine);
  if horiz then begin
    cv.FillRect(Rect(b1.Left + 6, b1.Top + 5, b1.Left + 9, b1.Bottom - 5), clXpText);
    cv.FillRect(Rect(b2.Right - 9, b2.Top + 5, b2.Right - 6, b2.Bottom - 5), clXpText);
  end else begin
    cv.FillRect(Rect(b1.Left + 5, b1.Top + 6, b1.Right - 5, b1.Top + 9), clXpText);
    cv.FillRect(Rect(b2.Left + 5, b2.Bottom - 9, b2.Right - 5, b2.Bottom - 6), clXpText);
  end;
  VGrad(cv, thumb, clXpFaceTop, clXpFaceBot);
  cv.FrameRect(thumb, clXpBtnLine);
end;

{ ---- the theme factory ---- }

function PgMakeTheme(const name: String): TTheme;
begin
  if LowerCase(Trim(name)) = 'winxp' then PgMakeTheme := TWinXpTheme.Create
  else PgMakeTheme := TSystem7Theme.Create;
end;

end.
