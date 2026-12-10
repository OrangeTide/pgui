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
  pgcanvas;

type
  TWindowFlag  = (wfClose, wfZoom, wfGrow, wfDrag);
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
  end;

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
    procedure DrawTab(cv: TCanvas; const r: TRect; const caption: String; active: Boolean); override;
    procedure DrawScrollbar(cv: TCanvas; const bar, thumb: TRect); override;
    function CloseBoxRect(const wc: TWindowChrome): TRect; override;
    function ZoomBoxRect(const wc: TWindowChrome): TRect; override;
  end;

implementation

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

function TTheme.CloseBoxRect(const wc: TWindowChrome): TRect;
begin
  CloseBoxRect := Rect(0, 0, 0, 0);
end;

function TTheme.ZoomBoxRect(const wc: TWindowChrome): TRect;
begin
  ZoomBoxRect := Rect(0, 0, 0, 0);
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

procedure TSystem7Theme.DrawWindow(cv: TCanvas; const wc: TWindowChrome);
var
  tb, cb, zb, gb: TRect;
  cx, tw, i, yy: LongInt;
begin
  { body and outer frame }
  cv.FillRect(Rect(0, 0, wc.W, wc.H), clWhite);
  cv.FrameRect(Rect(0, 0, wc.W, wc.H), clBlack);

  { title bar }
  tb := Rect(0, 0, wc.W, TitleBarHeight);
  cv.FillRect(tb, clWhite);
  cv.HLine(0, wc.W - 1, TitleBarHeight, clBlack);

  { racing stripes when the window is active }
  if wc.Active then begin
    i := 0;
    yy := tb.Top + 5;
    while i < 6 do begin
      cv.HLine(tb.Left + 22, tb.Right - 22, yy, clBlack);
      yy := yy + 2;
      Inc(i);
    end;
  end;

  { title text on a knockout, so the stripes do not run through it }
  tw := cv.TextWidth(wc.Title);
  cx := (wc.W - tw) div 2;
  cv.FillRect(Rect(cx - 6, tb.Top + 3, cx + tw + 6, TitleBarHeight - 4), clWhite);
  cv.DrawText(cx, tb.Top + (TitleBarHeight - cv.TextHeight) div 2, wc.Title, clBlack);

  { close box }
  if wfClose in wc.Flags then begin
    cb := CloseBoxRect(wc);
    cv.FillRect(cb, clWhite);
    cv.FrameRect(cb, clBlack);
  end;

  { zoom box, a small square nested in a larger one }
  if wfZoom in wc.Flags then begin
    zb := ZoomBoxRect(wc);
    cv.FillRect(zb, clWhite);
    cv.FrameRect(zb, clBlack);
    cv.FrameRect(Rect(zb.Left + 2, zb.Top + 2, zb.Left + 7, zb.Top + 7), clBlack);
  end;

  { grow box in the bottom-right corner }
  if wfGrow in wc.Flags then begin
    gb := Rect(wc.W - 16, wc.H - 16, wc.W, wc.H);
    cv.FillRect(gb, clWhite);
    cv.FrameRect(gb, clBlack);
    for i := 0 to 2 do
      cv.FillRect(Rect(gb.Right - 5 - i * 4, gb.Bottom - 5 - i * 4,
                       gb.Right - 3 - i * 4, gb.Bottom - 3 - i * 4), clDkGray);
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
  tx := r.Left + (RectW(r) - cv.TextWidth(caption)) div 2;
  if open then begin
    { inverted: black field, white text, the classic pulled-down look }
    cv.FillRect(r, clBlack);
    cv.DrawText(tx, r.Top + (RectH(r) - cv.TextHeight) div 2, caption, clWhite);
  end else
    cv.DrawText(tx, r.Top + (RectH(r) - cv.TextHeight) div 2, caption, clBlack);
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
    cv.DrawText(r.Left + 14, r.Top + (RectH(r) - cv.TextHeight) div 2, caption, clWhite);
  end else if enabled then
    cv.DrawText(r.Left + 14, r.Top + (RectH(r) - cv.TextHeight) div 2, caption, clBlack)
  else
    cv.DrawText(r.Left + 14, r.Top + (RectH(r) - cv.TextHeight) div 2, caption, clGray);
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
  cx := (r.Left + r.Right) div 2 - cv.TextWidth(caption) div 2;
  cy := (r.Top + r.Bottom) div 2 - cv.TextHeight div 2;
  cv.DrawText(cx, cy, caption, clBlack);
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
begin
  if selected then begin paperTone := clBlack; inkTone := clWhite; end
  else begin paperTone := clWhite; inkTone := clBlack; end;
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
  tw := cv.TextWidth(caption); th := cv.TextHeight;
  tx := r.Left + (RectW(r) - tw) div 2;
  ty := iy + ih + 3;
  tr := Rect(tx - 3, ty - 1, tx + tw + 3, ty + th + 1);
  if selected then begin
    cv.FillRect(tr, clBlack);
    cv.DrawText(tx, ty, caption, clWhite);
  end else
    cv.DrawText(tx, ty, caption, clBlack);
end;

procedure TSystem7Theme.DrawGroupBox(cv: TCanvas; const r: TRect; const caption: String);
var
  capH, midY, tw: LongInt;
  fr: TRect;
begin
  { an etched rectangle whose top edge runs through the middle of the caption,
    with the caption text breaking the line at the top-left }
  capH := cv.TextHeight;
  if capH <= 0 then capH := 12;
  midY := r.Top + capH div 2;
  fr := Rect(r.Left, midY, r.Right, r.Bottom);
  cv.FrameRect(fr, clGray);
  if caption <> '' then begin
    tw := cv.TextWidth(caption);
    { clear the frame's top line behind the caption, then draw it }
    cv.FillRect(Rect(r.Left + 8, midY, r.Left + 12 + tw, midY + 1), clWhite);
    cv.DrawText(r.Left + 10, r.Top, caption, clBlack);
  end;
end;

procedure TSystem7Theme.DrawHeaderCell(cv: TCanvas; const r: TRect;
  const caption: String; sorted, asc: Boolean);
var
  th, ty, i, cx, cy: LongInt;
begin
  cv.FillRect(r, clLtGray);
  { a light top-left, dark bottom-right, so the cell reads as slightly raised }
  cv.HLine(r.Left, r.Right, r.Top, clWhite);
  cv.HLine(r.Left, r.Right, r.Bottom - 1, clDkGray);
  cv.VLine(r.Right - 1, r.Top, r.Bottom, clDkGray);
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  ty := r.Top + (RectH(r) - th) div 2;
  cv.DrawText(r.Left + 4, ty, caption, clBlack);
  if sorted then begin
    { a small 5-wide triangle at the right, pointing up for ascending }
    cx := r.Right - 11;
    cy := r.Top + (RectH(r) - 3) div 2;
    for i := 0 to 2 do
      if asc then cv.HLine(cx + i, cx + 5 - i, cy + i, clBlack)
      else cv.HLine(cx + i, cx + 5 - i, cy + 2 - i, clBlack);
  end;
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

procedure TSystem7Theme.DrawTab(cv: TCanvas; const r: TRect; const caption: String; active: Boolean);
var
  cx: LongInt;
begin
  if active then cv.FillRect(r, clWhite) else cv.FillRect(r, clLtGray);
  cv.FrameRect(r, clBlack);
  cx := (r.Left + r.Right) div 2 - cv.TextWidth(caption) div 2;
  cv.DrawText(cx, r.Top + (RectH(r) - cv.TextHeight) div 2, caption, clBlack);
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

end.
