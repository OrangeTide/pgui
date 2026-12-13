{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgscroll;

{** The scroll area: the shared base behind the scroll view and the data
  views, and the widget-tree scroll view built on it. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgwidget, pgcontrols;

type
  {** A vertical scroll area: the shared base behind a scroll view and, later,
    the list, tree, and table. It owns a vertical scrollbar in a gutter on the
    right, computes the viewport (its box minus the gutter), keeps the scroll
    offset in step with the bar, clips the content to the viewport, and routes
    the wheel to the bar. A subclass supplies three things: the content extent
    (ContentExtent), how to lay the content out at the current offset
    (LayoutContent), and how to paint it (PaintContent). The scrollbar is a
    child, so the window's own dispatch drives a drag; the area only reads the
    bar's Position each layout. }
  TScrollArea = class(TWidget)
  protected
    FTheme:   TTheme;
    FVBar:    TScrollBar;
    FHBar:    TScrollBar;     { the horizontal bar, used only when FHScroll }
    FScrollY: LongInt;
    FScrollX: LongInt;
    FHScroll: Boolean;        { a subclass sets this to reserve a bottom gutter }
    function Gutter: LongInt;
    {** total content height in pixels; the subclass reports it. }
    function ContentExtent(cv: TCanvas): LongInt; virtual; abstract;
    {** total content width in pixels, read only when FHScroll is set; the
      subclass reports it. The base returns 0, so with no override there is
      nothing to scroll horizontally. }
    function ContentWidth(cv: TCanvas): LongInt; virtual;
    {** lay the content into the viewport (self-local, 0,0 at the top-left) at
      the current ScrollY. The default does nothing, for a subclass that only
      draws. }
    procedure LayoutContent(const vp: TRect; cv: TCanvas); virtual;
    {** paint the content, already clipped to the viewport vp (window pixels),
      offset by ScrollY. }
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); virtual; abstract;
    {** the height of a fixed header band at the top that does not scroll. The
      base reports zero; a table reserves a column-title row. }
    function HeaderExtent: LongInt; virtual;
    {** paint the header band, in window pixels. The base draws nothing. }
    procedure PaintHeader(cv: TCanvas; theme: TTheme; const hr: TRect); virtual;
  public
    constructor Create(AParent: TWidget; ATheme: TTheme);
    procedure Arrange(const r: TRect; cv: TCanvas); override;
    procedure Paint(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseWheel(var e: TUIEvent); override;
    {** scroll so the given content pixel is at the top, clamped to the range. }
    procedure ScrollTo(y: LongInt);
    {** scroll so the given content pixel is at the left, clamped to the range. }
    procedure ScrollToX(x: LongInt);
    property ScrollY: LongInt read FScrollY;
    property ScrollX: LongInt read FScrollX;
  end;
  {** A scroll view: a scroll area whose content is a widget tree. Add widgets to
    Content, a column box that sizes to its children; when it is taller than the
    viewport the bar scrolls it. }
  TScrollView = class(TScrollArea)
  private
    FContent: TBox;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure LayoutContent(const vp: TRect; cv: TCanvas); override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    constructor Create(AParent: TWidget; ATheme: TTheme);
    property Content: TBox read FContent;
  end;

implementation

uses
  SysUtils;

{ ---- TScrollArea ---- }

constructor TScrollArea.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FScrollY := 0;
  FScrollX := 0;
  FHScroll := False;
  FVBar := TScrollBar.Create(Self, soVert, ATheme);
  FHBar := TScrollBar.Create(Self, soHoriz, ATheme);
  FHBar.Visible := False;
end;

function TScrollArea.Gutter: LongInt;
begin
  Gutter := FTheme.ScrollbarSize;
end;

function TScrollArea.ContentWidth(cv: TCanvas): LongInt;
begin
  ContentWidth := 0;   { no horizontal overflow unless a subclass reports one }
end;

procedure TScrollArea.LayoutContent(const vp: TRect; cv: TCanvas);
begin
  { the default draws without child widgets, so there is nothing to place }
end;

function TScrollArea.HeaderExtent: LongInt;
begin
  HeaderExtent := 0;
end;

procedure TScrollArea.PaintHeader(cv: TCanvas; theme: TTheme; const hr: TRect);
begin
  { the default has no header }
end;

procedure TScrollArea.Arrange(const r: TRect; cv: TCanvas);
var
  g, hg, vpW, vpH, hdr, bodyH, ext, cw: LongInt;
begin
  FBounds := r;
  g := Gutter;
  hdr := HeaderExtent;
  hg := 0;
  if FHScroll then hg := g;      { reserve a bottom gutter for the horizontal bar }
  FHBar.Visible := FHScroll;
  vpW := RectW(r) - g;
  if vpW < 0 then vpW := 0;
  vpH := RectH(r) - hg;
  bodyH := vpH - hdr;
  if bodyH < 0 then bodyH := 0;
  { the vertical bar fills the right gutter, between the header and the corner }
  FVBar.Arrange(Rect(RectW(r) - g, hdr, RectW(r), RectH(r) - hg), cv);
  ext := ContentExtent(cv);
  FVBar.SetRange(ext, bodyH);
  FScrollY := FVBar.Position;
  if FHScroll then begin
    { the horizontal bar fills the bottom gutter, left of the corner }
    FHBar.Arrange(Rect(0, RectH(r) - hg, vpW, RectH(r)), cv);
    cw := ContentWidth(cv);
    FHBar.SetRange(cw, vpW);
    FScrollX := FHBar.Position;
  end;
  LayoutContent(Rect(0, hdr, vpW, hdr + bodyH), cv);
end;

procedure TScrollArea.Paint(cv: TCanvas; theme: TTheme);
var
  ar, vp: TRect;
  g, hdr, hg: LongInt;
begin
  if not FVisible then exit;
  Draw(cv, theme);
  ar := AbsRect;
  g := Gutter;
  hdr := HeaderExtent;
  hg := 0;
  if FHScroll then hg := g;
  if hdr > 0 then
    PaintHeader(cv, theme, Rect(ar.Left, ar.Top, ar.Right - g, ar.Top + hdr));
  vp := Rect(ar.Left, ar.Top + hdr, ar.Right - g, ar.Bottom - hg);
  cv.SetClip(vp);                 { nests inside the window's content clip }
  PaintContent(cv, theme, vp);
  cv.ClearClip;
  FVBar.Paint(cv, theme);         { the bars sit in the gutters, unclipped by vp }
  if FHScroll then FHBar.Paint(cv, theme);
end;

procedure TScrollArea.OnMouseWheel(var e: TUIEvent);
begin
  { Shift with the wheel pans horizontally where that is enabled; otherwise the
    wheel scrolls vertically. The next layout reads the bar's new Position. }
  if FHScroll and e.Shift then
    FHBar.OnMouseWheel(e)
  else
    FVBar.OnMouseWheel(e);
end;

procedure TScrollArea.ScrollTo(y: LongInt);
begin
  FVBar.Position := y;            { clamps to the range set by the last layout }
  FScrollY := FVBar.Position;
end;

procedure TScrollArea.ScrollToX(x: LongInt);
begin
  FHBar.Position := x;            { clamps to the range set by the last layout }
  FScrollX := FHBar.Position;
end;

{ ---- TScrollView ---- }

constructor TScrollView.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FContent := TBox.Create(Self, bdColumn);
end;

function TScrollView.ContentExtent(cv: TCanvas): LongInt;
begin
  ContentExtent := FContent.Measure(cv).Y;
end;

procedure TScrollView.LayoutContent(const vp: TRect; cv: TCanvas);
var
  ext: LongInt;
begin
  { the content column fills the viewport width and takes its natural height,
    offset up by the scroll position }
  ext := FContent.Measure(cv).Y;
  FContent.Arrange(Rect(0, -FScrollY, RectW(vp), -FScrollY + ext), cv);
end;

procedure TScrollView.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
begin
  FContent.Paint(cv, theme);
end;

end.
