{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgcontrols;

{** Labels, layout boxes, and the simple controls: button, scrollbar, slider,
  progress bar, check box, radio group, spinner, the inventory item and action
  widgets, and the icon cell. Each rests on TWidget alone. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgwidget;

type
  {** A line of static text. }
  TLabel = class(TWidget)
  public
    Caption:   String;
    { the text colour. It defaults to clDefault, which draws in the theme's
      TextInk, so a label reads on a dark theme without the application setting
      a colour; set it to override the theme for one label. }
    TextColor: TColor;
    { which font the label draws in. It defaults to frLabel; set it to frHeading
      for a section title, or to any other role, and the canvas picks that font
      (falling back to the body font when the host bound none to the role). }
    Role:      TFontRole;
    constructor Create(AParent: TWidget; const ACaption: String; l, t: LongInt);
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
  end;

  {** A layout container: it arranges its children along one axis, a row or a
    column, sizing them from their preferred sizes and sharing the leftover
    space among the children that grow. Pad is the inset on every side, Gap is
    the space between children, Pack places the group along the main axis when
    nothing grows, and Align sizes and places each child across the minor axis.
    Mark a box AlignFill to have it fill its parent, the usual way to pin a
    layout to a window's content area. }
  TBox = class(TWidget)
  private
    FDir:   TBoxDir;
    FPadL, FPadT, FPadR, FPadB: LongInt;
    FGap:   LongInt;
    FPack:  TBoxPack;
    FAlign: TBoxAlign;
    function GetPad: LongInt;
    procedure SetPad(v: LongInt);
  public
    constructor Create(AParent: TWidget; ADir: TBoxDir);
    function Measure(cv: TCanvas): TPoint; override;
    procedure Arrange(const r: TRect; cv: TCanvas); override;
    property Dir:   TBoxDir   read FDir   write FDir;
    { Pad sets the inset on all four sides at once; the per-side properties set
      one edge, for a container that reserves room on one side, like a caption. }
    property Pad:       LongInt read GetPad write SetPad;
    property PadLeft:   LongInt read FPadL  write FPadL;
    property PadTop:    LongInt read FPadT  write FPadT;
    property PadRight:  LongInt read FPadR  write FPadR;
    property PadBottom: LongInt read FPadB  write FPadB;
    property Gap:   LongInt   read FGap   write FGap;
    property Pack:  TBoxPack  read FPack  write FPack;
    property Align: TBoxAlign read FAlign write FAlign;
  end;

  {** A plain panel: a layout box that draws a themed background and frame. Set
    Transparent to use it only to group and lay out, drawing nothing itself. }
  TPanel = class(TBox)
  private
    FTransparent: Boolean;
  public
    constructor Create(AParent: TWidget; ADir: TBoxDir);
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    property Transparent: Boolean read FTransparent write FTransparent;
  end;

  {** A group box: a captioned, etched frame around a column of children. It
    reserves a caption band at the top and insets the content inside the frame,
    so children added to it stack below the caption. }
  TGroupBox = class(TBox)
  public
    Caption: String;
    constructor Create(AParent: TWidget; const ACaption: String);
    procedure Draw(cv: TCanvas; theme: TTheme); override;
  end;

  {** A scrollbar: a draggable thumb in a track with an arrow box at each end.

    It models a content extent and a viewport page through SetRange, and reports
    the scroll offset through Position, from 0 to Total minus Page. Dragging the
    thumb, clicking the track to page, clicking an end arrow to step a line, and
    the mouse wheel all move Position and fire OnScroll; setting Position in code
    clamps but does not fire. A host reads Position to scroll its content, the
    way a scroll view does. The breadth comes from the theme, so a vertical bar
    measures a fixed width and a horizontal bar a fixed height. }
  TScrollBar = class(TWidget)
  private
    FTheme:    TTheme;
    FOrient:   TScrollOrient;
    FTotal:    LongInt;
    FPage:     LongInt;
    FPos:      LongInt;
    FLineStep: LongInt;
    FDragging: Boolean;
    FDragGrab: LongInt;     { pointer offset inside the thumb while dragging }
    function Arrow: LongInt;
    function TrackRect: TRect;
    function ThumbLen: LongInt;
    function ThumbRect: TRect;
    procedure ChangePos(v: LongInt);   { clamp and fire OnScroll on a change }
    procedure SetPos(v: LongInt);      { clamp without firing, for code }
  public
    OnScroll: TNotifyProc;
    constructor Create(AParent: TWidget; AOrient: TScrollOrient; ATheme: TTheme);
    {** set the content extent and the viewport page; clamps Position to fit. }
    procedure SetRange(total, page: LongInt);
    {** the largest Position, Total minus Page, never below zero. }
    function MaxPos: LongInt;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnMouseWheel(var e: TUIEvent); override;
    property Orient:   TScrollOrient read FOrient;
    property Position: LongInt read FPos write SetPos;
    property Total:    LongInt read FTotal;
    property Page:     LongInt read FPage;
    { pixels one arrow click or one wheel notch moves Position; default 16. }
    property LineStep: LongInt read FLineStep write FLineStep;
  end;
  {** A slider: a knob dragged along a track to pick a value in an integer range.

    The value runs from Min to Max; a press or a drag moves the knob to the
    pointer, and the arrow keys nudge it by Step. A horizontal slider rises to
    the right, a vertical one rises upward. It takes keyboard focus, draws a
    focus ring, and fires OnChange when the value changes. The breadth comes from
    a fixed thickness so a box gives it a sensible cross size. }
  TSlider = class(TWidget)
  private
    FTheme:    TTheme;
    FOrient:   TScrollOrient;
    FMin:      LongInt;
    FMax:      LongInt;
    FValue:    LongInt;
    FStep:     LongInt;
    FDragging: Boolean;
    function KnobRect: TRect;
    procedure ValueFromPoint(const p: TPoint);
    procedure SetValue(v: LongInt);
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; AOrient: TScrollOrient; ATheme: TTheme);
    {** set the value range; clamps Value to fit. }
    procedure SetRange(amin, amax: LongInt);
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Orient: TScrollOrient read FOrient;
    property Min:    LongInt read FMin;
    property Max:    LongInt read FMax;
    property Value:  LongInt read FValue write SetValue;
    { how far one arrow-key press moves the value; default 1. }
    property Step:   LongInt read FStep write FStep;
  end;

  {** A progress bar: a determinate, horizontal value display.

    It shows how far Value has moved from Min to Max as a left-anchored fill in a
    track. Unlike a slider it is output only: it takes no focus and handles no
    mouse or keyboard, so a caller just sets Value and the bar repaints. The look
    comes from the theme (DrawProgress), so the same bar reads as a System 7
    thermometer or a segmented Luna bar. The breadth is a fixed thickness, so a
    box gives it a sensible cross size while it grows along its length. For a
    control with a different shape, color, or animation, subclass TWidget and
    draw it yourself; see examples/gamebars.pas. }
  TProgressBar = class(TWidget)
  private
    FTheme: TTheme;
    FMin:   LongInt;
    FMax:   LongInt;
    FValue: LongInt;
    function FillRect: TRect;
    procedure SetValue(v: LongInt);
  public
    constructor Create(AParent: TWidget; ATheme: TTheme);
    {** set the value range; clamps Value to fit. }
    procedure SetRange(amin, amax: LongInt);
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    property Min:   LongInt read FMin;
    property Max:   LongInt read FMax;
    property Value: LongInt read FValue write SetValue;
  end;
  {** One inventory item: an icon, a name, a stack count, and a caller tag. An empty
    slot is one whose Filled is false. }
  TInvItem = record
    Glyph:  TIconGlyph;
    Name:   String;
    Count:  LongInt;
    Tag:    LongInt;
    Filled: Boolean;
  end;

  {** A single inventory slot: one engraved cell showing an optional item's icon and
    stack count. A click fires OnActivate. It is the one-cell building block; the
    grid below draws its own cells, so this serves a standalone slot like an
    equipment or tool slot. }
  TItemSlot = class(TWidget)
  private
    FTheme: TTheme;
    FItem:  TInvItem;
  public
    OnActivate: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    procedure SetItem(const glyph: TIconGlyph; const name: String;
                      count: LongInt = 1; tag: LongInt = 0);
    procedure ClearItem;
    function Item: TInvItem;
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
  end;

  {** A grid of inventory slots with drag and drop between them.

    Each cell is an engraved slot that draws an item's icon and, for a stack, its
    count. Pressing on a filled slot picks the item up; dragging carries its icon
    under the pointer; releasing over another slot moves it there, swapping with
    whatever was there, and fires OnChange. A double click on a slot fires
    OnActivate (use the item). The grid draws its own slots and the dragged icon, so
    it holds no child widget. The tile glyphs are the pgicons set, or any TIconGlyph.}
  TItemGrid = class(TWidget)
  private
    FTheme:    TTheme;
    FRows:     LongInt;
    FCols:     LongInt;
    FSlot:     LongInt;
    FPad:      LongInt;
    FItems:    array of TInvItem;
    FHot:      LongInt;
    FDragFrom: LongInt;
    FDragging: Boolean;
    FDragPos:  TPoint;
    FLastIdx:  LongInt;
    FLastTime: TDateTime;
    FActive:   LongInt;        { slot last picked up or activated }
    function SlotRect(i: LongInt): TRect;      { self-local }
    function SlotAt(const p: TPoint): LongInt;  { window point -> index or -1 }
    procedure DrawItem(cv: TCanvas; theme: TTheme; const r: TRect; const it: TInvItem);
  public
    OnActivate: TNotifyProc;
    OnChange:   TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; rows, cols: LongInt);
    procedure SetItem(i: LongInt; const glyph: TIconGlyph; const name: String;
                      count: LongInt = 1; tag: LongInt = 0);
    procedure ClearItem(i: LongInt);
    function SlotCount: LongInt;
    function Item(i: LongInt): TInvItem;
    {** the slot last picked up or activated, for a callback to read. }
    function HotSlot: LongInt;
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    property Rows: LongInt read FRows;
    property Cols: LongInt read FCols;
  end;

  {** An action bar: a row of slots, each with a hotkey digit.

    It is a one-row item holder where pressing a number key, or clicking a slot,
    fires OnUse with that slot. The slot the key or click chose is LastUsed. It
    takes keyboard focus so the digit keys reach it, and draws the hotkey in the
    corner of each slot. A hotbar for a game, or a quick-action strip. }
  TActionBar = class(TWidget)
  private
    FTheme:   TTheme;
    FSlot:    LongInt;
    FPad:     LongInt;
    FItems:   array of TInvItem;
    FHot:     LongInt;
    FLastUsed: LongInt;
    function SlotRect(i: LongInt): TRect;
    function SlotAt(const p: TPoint): LongInt;
    procedure Use(i: LongInt);
  public
    OnUse: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; count: LongInt);
    procedure SetSlot(i: LongInt; const glyph: TIconGlyph; const name: String;
                      tag: LongInt = 0);
    procedure ClearSlot(i: LongInt);
    function SlotCount: LongInt;
    function Item(i: LongInt): TInvItem;
    function AcceptsFocus: Boolean; override;
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    {** the slot the last key or click used, or -1. }
    property LastUsed: LongInt read FLastUsed;
  end;
  {** A push button. OnClick fires on a release inside the button. }
  TButton = class(TWidget)
  private
    FPressed: Boolean;
  public
    Caption:   String;
    IsDefault: Boolean;
    OnClick:   TNotifyProc;
    Tag:       LongInt;
    constructor Create(AParent: TWidget; const ACaption: String; l, t, w, h: LongInt);
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    function AcceptsFocus: Boolean; override;
    property Pressed: Boolean read FPressed;
  end;
  {** A checkbox with a caption. A click or Space toggles it and fires OnChange. }
  TCheckBox = class(TWidget)
  private
    FTheme:   TTheme;
    FChecked: Boolean;
    procedure SetChecked(v: Boolean);
  public
    Caption:  String;
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; const ACaption: String; l, t: LongInt);
    function AcceptsFocus: Boolean; override;
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Checked: Boolean read FChecked write SetChecked;
  end;

  {** A vertical group of radio buttons, one selected at a time. A click or the
    arrow keys move the selection and fire OnChange. }
  TRadioGroup = class(TWidget)
  private
    FTheme:    TTheme;
    FItems:    array of String;
    FSelected: LongInt;
    procedure SetSelected(v: LongInt);
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t: LongInt);
    procedure AddItem(const s: String);
    function Count: LongInt;
    function ItemText(i: LongInt): String;
    function AcceptsFocus: Boolean; override;
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;

  {** A number box with up and down arrows. A click on an arrow or the Up and Down
    keys step the value by Step, clamped to the range, and fire OnChange. }
  TSpinner = class(TWidget)
  private
    FTheme: TTheme;
    FMin, FMax, FStep, FValue: LongInt;
    procedure SetValue(v: LongInt);
    function StepperRect: TRect;
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
    procedure SetRange(amin, amax: LongInt);
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Min:   LongInt read FMin;
    property Max:   LongInt read FMax;
    property Value: LongInt read FValue write SetValue;
    property Step:  LongInt read FStep write FStep;
  end;
  {** An icon-and-label cell: a desktop tile with a glyph above a caption. A click
    selects it and fires OnSelect; a click on the already-selected cell, or Return
    or Space while focused, fires OnActivate (the open gesture). The theme draws it
    through DrawTile, inverting the tones when selected. It is the reusable unit the
    icon grid tiles; on its own it is one labelled icon, like a desktop shortcut.

    Set Glyph to the icon to draw and Scale to magnify it. Measure sizes the cell
    to the icon and caption, so a box or grid can lay a set of them out. }
  TIconCell = class(TWidget)
  private
    FTheme: TTheme;
  public
    Caption:    String;
    Glyph:      TIconGlyph;
    Scale:      LongInt;
    Selected:   Boolean;
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; const ACaption: String);
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    function AcceptsFocus: Boolean; override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
  end;

implementation

uses
  SysUtils;

{ ---- TLabel ---- }

constructor TLabel.Create(AParent: TWidget; const ACaption: String; l, t: LongInt);
begin
  inherited Create(AParent);
  Caption := ACaption;
  TextColor := clDefault;    { fall back to the theme's ink until the app sets one }
  Role := frLabel;
  SetBounds(l, t, l + 100, t + 16);
end;

function TLabel.Measure(cv: TCanvas): TPoint;
var
  w, h: LongInt;
begin
  w := FMinW;
  if w = 0 then w := cv.TextWidth(Caption, Role);
  h := FMinH;
  if h = 0 then begin
    h := cv.TextHeight(Role);
    if h = 0 then h := 16;
  end;
  Measure := Pt(w, h);
end;

procedure TLabel.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
  ink: TColor;
begin
  r := AbsRect;
  if TextColor = clDefault then ink := theme.TextInk else ink := TextColor;
  cv.DrawText(r.Left, r.Top, Caption, ink, Role);
end;

{ ---- TBox ---- }

constructor TBox.Create(AParent: TWidget; ADir: TBoxDir);
begin
  inherited Create(AParent);
  FDir := ADir;
  FPadL := 0; FPadT := 0; FPadR := 0; FPadB := 0;
  FGap := 0;
  FPack := bpStart;
  FAlign := baStretch;
end;

function TBox.GetPad: LongInt;
begin
  GetPad := FPadL;   { the common case sets all four the same }
end;

procedure TBox.SetPad(v: LongInt);
begin
  FPadL := v; FPadT := v; FPadR := v; FPadB := v;
end;

function TBox.Measure(cv: TCanvas): TPoint;
var
  i, n, mainT, crossM, cmain, ccross: LongInt;
  sz: TPoint;
  row: Boolean;
begin
  row := FDir = bdRow;
  mainT := 0;
  crossM := 0;
  n := 0;
  for i := 0 to High(FChildren) do begin
    if not FChildren[i].Visible then continue;
    sz := FChildren[i].Measure(cv);
    if row then begin cmain := sz.X; ccross := sz.Y; end
            else begin cmain := sz.Y; ccross := sz.X; end;
    mainT := mainT + cmain;
    if ccross > crossM then crossM := ccross;
    Inc(n);
  end;
  if n > 0 then mainT := mainT + FGap * (n - 1);
  if row then
    Measure := Pt(mainT + FPadL + FPadR, crossM + FPadT + FPadB)
  else
    Measure := Pt(crossM + FPadL + FPadR, mainT + FPadT + FPadB);
  if FMinW > Measure.X then Measure.X := FMinW;
  if FMinH > Measure.Y then Measure.Y := FMinH;
end;

procedure TBox.Arrange(const r: TRect; cv: TCanvas);
var
  i, n, mainAvail, crossAvail, padMain, padCross: LongInt;
  total, grows, extra, pos: LongInt;
  cmain, ccross, crossPos, eff: LongInt;
  sz: TPoint;
  row: Boolean;

  { the child's effective main-axis grow weight. An AlignFill child fills both
    axes, so when it sets no explicit Grow it still takes a share of the leftover
    main space, as if it grew. }
  function EffGrow(w: TWidget): LongInt;
  begin
    EffGrow := w.Grow;
    if (EffGrow = 0) and w.AlignFill then EffGrow := 1;
  end;

begin
  FBounds := r;    { a box owns its children's bounds; no inherited absolute pass }
  row := FDir = bdRow;
  if row then begin
    mainAvail := RectW(r) - FPadL - FPadR;  padMain := FPadL;
    crossAvail := RectH(r) - FPadT - FPadB; padCross := FPadT;
  end else begin
    mainAvail := RectH(r) - FPadT - FPadB;  padMain := FPadT;
    crossAvail := RectW(r) - FPadL - FPadR; padCross := FPadL;
  end;

  { first pass: total preferred main extent and the grow weights }
  total := 0;
  grows := 0;
  n := 0;
  for i := 0 to High(FChildren) do begin
    if not FChildren[i].Visible then continue;
    sz := FChildren[i].Measure(cv);
    if row then total := total + sz.X else total := total + sz.Y;
    grows := grows + EffGrow(FChildren[i]);
    Inc(n);
  end;
  if n > 0 then total := total + FGap * (n - 1);
  extra := mainAvail - total;
  if extra < 0 then extra := 0;

  { place the group along the main axis; when nothing grows, Pack moves it }
  pos := padMain;
  if (grows = 0) and (extra > 0) then
    case FPack of
      bpCenter: pos := padMain + extra div 2;
      bpEnd:    pos := padMain + extra;
    end;

  { second pass: size and place each child }
  for i := 0 to High(FChildren) do begin
    if not FChildren[i].Visible then continue;
    sz := FChildren[i].Measure(cv);
    if row then cmain := sz.X else cmain := sz.Y;
    eff := EffGrow(FChildren[i]);
    if (eff > 0) and (grows > 0) then
      cmain := cmain + extra * eff div grows;

    if FChildren[i].AlignFill then begin
      { fill the cross axis too, whatever the box's own alignment }
      ccross := crossAvail;
      crossPos := padCross;
    end else
    case FAlign of
      baStretch: begin ccross := crossAvail; crossPos := padCross; end;
      baCenter:  begin
                   if row then ccross := sz.Y else ccross := sz.X;
                   crossPos := padCross + (crossAvail - ccross) div 2;
                 end;
      baEnd:     begin
                   if row then ccross := sz.Y else ccross := sz.X;
                   crossPos := padCross + (crossAvail - ccross);
                 end;
    else { baStart }
      if row then ccross := sz.Y else ccross := sz.X;
      crossPos := padCross;
    end;

    if row then
      FChildren[i].Arrange(Rect(pos, crossPos, pos + cmain, crossPos + ccross), cv)
    else
      FChildren[i].Arrange(Rect(crossPos, pos, crossPos + ccross, pos + cmain), cv);
    pos := pos + cmain + FGap;
  end;
end;

{ ---- TPanel ---- }

constructor TPanel.Create(AParent: TWidget; ADir: TBoxDir);
begin
  inherited Create(AParent, ADir);
  FTransparent := False;
end;

procedure TPanel.Draw(cv: TCanvas; theme: TTheme);
begin
  if not FTransparent then theme.DrawPanel(cv, AbsRect);
end;

{ ---- TGroupBox ---- }

const
  GroupInset   = 10;   { inset of the content inside the frame on three sides }
  GroupCapBand = 20;   { height reserved at the top for the caption }

constructor TGroupBox.Create(AParent: TWidget; const ACaption: String);
begin
  inherited Create(AParent, bdColumn);
  Caption := ACaption;
  PadLeft := GroupInset;
  PadRight := GroupInset;
  PadBottom := GroupInset;
  PadTop := GroupCapBand;
end;

procedure TGroupBox.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawGroupBox(cv, AbsRect, Caption);
end;

{ ---- TScrollBar ---- }

const
  ScrollMinThumb = 16;   { a thumb never shrinks below this, so it stays grabbable }

constructor TScrollBar.Create(AParent: TWidget; AOrient: TScrollOrient; ATheme: TTheme);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FOrient := AOrient;
  FTotal := 0;
  FPage := 0;
  FPos := 0;
  FLineStep := 16;
  FDragging := False;
  { fix the breadth so a box gives the bar a sensible thickness }
  if AOrient = soVert then FMinW := FTheme.ScrollbarSize
                      else FMinH := FTheme.ScrollbarSize;
end;

function TScrollBar.Arrow: LongInt;
begin
  Arrow := FTheme.ScrollbarSize;
end;

function TScrollBar.MaxPos: LongInt;
begin
  MaxPos := FTotal - FPage;
  if MaxPos < 0 then MaxPos := 0;
end;

function TScrollBar.TrackRect: TRect;
var
  ar: TRect;
  a: LongInt;
begin
  ar := AbsRect;
  a := Arrow;
  if FOrient = soHoriz then
    TrackRect := Rect(ar.Left + a, ar.Top, ar.Right - a, ar.Bottom)
  else
    TrackRect := Rect(ar.Left, ar.Top + a, ar.Right, ar.Bottom - a);
end;

function TScrollBar.ThumbLen: LongInt;
var
  tr: TRect;
  tl, raw: LongInt;
begin
  tr := TrackRect;
  if FOrient = soHoriz then tl := RectW(tr) else tl := RectH(tr);
  if tl < 0 then tl := 0;
  if (FTotal <= FPage) or (FTotal <= 0) then
    ThumbLen := tl
  else begin
    raw := tl * FPage div FTotal;
    if raw < ScrollMinThumb then raw := ScrollMinThumb;
    if raw > tl then raw := tl;
    ThumbLen := raw;
  end;
end;

function TScrollBar.ThumbRect: TRect;
var
  tr: TRect;
  tl, len, off, mp: LongInt;
begin
  tr := TrackRect;
  len := ThumbLen;
  if FOrient = soHoriz then tl := RectW(tr) else tl := RectH(tr);
  mp := MaxPos;
  if mp > 0 then off := (tl - len) * FPos div mp else off := 0;
  if FOrient = soHoriz then
    ThumbRect := Rect(tr.Left + off, tr.Top + 1, tr.Left + off + len, tr.Bottom - 1)
  else
    ThumbRect := Rect(tr.Left + 1, tr.Top + off, tr.Right - 1, tr.Top + off + len);
end;

procedure TScrollBar.ChangePos(v: LongInt);
var
  mp: LongInt;
begin
  mp := MaxPos;
  if v < 0 then v := 0;
  if v > mp then v := mp;
  if v <> FPos then begin
    FPos := v;
    if Assigned(OnScroll) then OnScroll(Self);
  end;
end;

procedure TScrollBar.SetPos(v: LongInt);
var
  mp: LongInt;
begin
  mp := MaxPos;
  if v < 0 then v := 0;
  if v > mp then v := mp;
  FPos := v;
end;

procedure TScrollBar.SetRange(total, page: LongInt);
begin
  if total < 0 then total := 0;
  if page < 0 then page := 0;
  FTotal := total;
  FPage := page;
  if FPos > MaxPos then FPos := MaxPos;
end;

procedure TScrollBar.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawScrollbar(cv, AbsRect, ThumbRect);
end;

procedure TScrollBar.OnMouseDown(var e: TUIEvent);
var
  p: TPoint;
  ar, th: TRect;
  a, m, thumbStart: LongInt;
begin
  if FTotal <= FPage then exit;   { the whole content fits; nothing to scroll }
  p := e.Pos;
  ar := AbsRect;
  a := Arrow;
  if FOrient = soHoriz then begin
    if PtInRect(Rect(ar.Left, ar.Top, ar.Left + a, ar.Bottom), p) then begin ChangePos(FPos - FLineStep); exit; end;
    if PtInRect(Rect(ar.Right - a, ar.Top, ar.Right, ar.Bottom), p) then begin ChangePos(FPos + FLineStep); exit; end;
    m := p.X;
  end else begin
    if PtInRect(Rect(ar.Left, ar.Top, ar.Right, ar.Top + a), p) then begin ChangePos(FPos - FLineStep); exit; end;
    if PtInRect(Rect(ar.Left, ar.Bottom - a, ar.Right, ar.Bottom), p) then begin ChangePos(FPos + FLineStep); exit; end;
    m := p.Y;
  end;
  th := ThumbRect;
  if PtInRect(th, p) then begin
    FDragging := True;
    if FOrient = soHoriz then thumbStart := th.Left else thumbStart := th.Top;
    FDragGrab := m - thumbStart;
  end else begin
    { a press in the track past the thumb pages toward the click }
    if FOrient = soHoriz then begin
      if p.X < th.Left then ChangePos(FPos - FPage) else ChangePos(FPos + FPage);
    end else begin
      if p.Y < th.Top then ChangePos(FPos - FPage) else ChangePos(FPos + FPage);
    end;
  end;
end;

procedure TScrollBar.OnMouseMove(var e: TUIEvent);
var
  tr: TRect;
  tl, len, denom, newoff, m: LongInt;
begin
  if not FDragging then exit;
  tr := TrackRect;
  len := ThumbLen;
  if FOrient = soHoriz then begin tl := RectW(tr); m := e.Pos.X; newoff := (m - FDragGrab) - tr.Left; end
                       else begin tl := RectH(tr); m := e.Pos.Y; newoff := (m - FDragGrab) - tr.Top; end;
  denom := tl - len;
  if denom <= 0 then exit;
  ChangePos(newoff * MaxPos div denom);
end;

procedure TScrollBar.OnMouseUp(var e: TUIEvent);
begin
  FDragging := False;
end;

procedure TScrollBar.OnMouseWheel(var e: TUIEvent);
begin
  if FTotal <= FPage then exit;
  ChangePos(FPos - e.Wheel * FLineStep);
  e.Handled := True;
end;

{ ---- TSlider ---- }

const
  SliderKnob = 12;   { the knob's length along the track }

constructor TSlider.Create(AParent: TWidget; AOrient: TScrollOrient; ATheme: TTheme);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FOrient := AOrient;
  FMin := 0;
  FMax := 100;
  FValue := 0;
  FStep := 1;
  FDragging := False;
  if AOrient = soHoriz then FMinH := 20 else FMinW := 20;
end;

function TSlider.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TSlider.SetRange(amin, amax: LongInt);
begin
  if amax < amin then amax := amin;
  FMin := amin;
  FMax := amax;
  if FValue < FMin then FValue := FMin;
  if FValue > FMax then FValue := FMax;
end;

procedure TSlider.SetValue(v: LongInt);
begin
  if v < FMin then v := FMin;
  if v > FMax then v := FMax;
  if v <> FValue then begin
    FValue := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

function TSlider.KnobRect: TRect;
var
  ar: TRect;
  den, num, len, off: LongInt;
begin
  ar := AbsRect;
  den := FMax - FMin;
  if den <= 0 then den := 1;
  num := FValue - FMin;
  if FOrient = soHoriz then begin
    len := RectW(ar) - SliderKnob;
    if len < 0 then len := 0;
    off := len * num div den;
    KnobRect := Rect(ar.Left + off, ar.Top, ar.Left + off + SliderKnob, ar.Bottom);
  end else begin
    len := RectH(ar) - SliderKnob;
    if len < 0 then len := 0;
    off := len * num div den;   { higher value sits higher up }
    KnobRect := Rect(ar.Left, ar.Bottom - SliderKnob - off, ar.Right, ar.Bottom - off);
  end;
end;

procedure TSlider.ValueFromPoint(const p: TPoint);
var
  ar: TRect;
  den, len, rel: LongInt;
begin
  ar := AbsRect;
  den := FMax - FMin;
  if FOrient = soHoriz then begin
    len := RectW(ar) - SliderKnob;
    if len <= 0 then exit;
    rel := p.X - ar.Left - SliderKnob div 2;
  end else begin
    len := RectH(ar) - SliderKnob;
    if len <= 0 then exit;
    rel := (ar.Bottom - SliderKnob div 2) - p.Y;   { up is more }
  end;
  if rel < 0 then rel := 0;
  if rel > len then rel := len;
  SetValue(FMin + rel * den div len);
end;

procedure TSlider.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawSlider(cv, AbsRect, KnobRect);
  if FEnabled and IsFocused then theme.DrawFocusRing(cv, AbsRect);
end;

procedure TSlider.OnMouseDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  FDragging := True;
  ValueFromPoint(e.Pos);
end;

procedure TSlider.OnMouseMove(var e: TUIEvent);
begin
  if FDragging then ValueFromPoint(e.Pos);
end;

procedure TSlider.OnMouseUp(var e: TUIEvent);
begin
  FDragging := False;
end;

procedure TSlider.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowRight, UIKeyArrowUp:
      begin SetValue(FValue + FStep); e.Handled := True; end;
    UIKeyArrowLeft, UIKeyArrowDown:
      begin SetValue(FValue - FStep); e.Handled := True; end;
  end;
end;

{ ---- TProgressBar ---- }

const
  ProgressThick = 16;   { the bar's fixed cross size }

constructor TProgressBar.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FMin := 0;
  FMax := 100;
  FValue := 0;
  FMinH := ProgressThick;   { preferred height; width grows with the box }
end;

procedure TProgressBar.SetRange(amin, amax: LongInt);
begin
  if amax < amin then amax := amin;
  FMin := amin;
  FMax := amax;
  if FValue < FMin then FValue := FMin;
  if FValue > FMax then FValue := FMax;
end;

procedure TProgressBar.SetValue(v: LongInt);
begin
  if v < FMin then v := FMin;
  if v > FMax then v := FMax;
  FValue := v;
end;

function TProgressBar.FillRect: TRect;
var
  ar: TRect;
  den, num, len: LongInt;
begin
  ar := AbsRect;
  den := FMax - FMin;
  if den <= 0 then den := 1;
  num := FValue - FMin;
  if num < 0 then num := 0;
  if num > den then num := den;
  len := RectW(ar) * num div den;
  FillRect := Rect(ar.Left, ar.Top, ar.Left + len, ar.Bottom);
end;

procedure TProgressBar.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawProgress(cv, AbsRect, FillRect);
end;

{ ---- inventory items ---- }

const
  ItemSlotSize = 40;
  ItemSlotPad  = 3;
  ItemIconScale = 2;

procedure DrawInvItem(cv: TCanvas; theme: TTheme; const r: TRect; const it: TInvItem);
var
  iw, ih, ix, iy, tw, th: LongInt;
  s: String;
begin
  if not it.Filled then exit;
  iw := it.Glyph.W * ItemIconScale;
  ih := it.Glyph.H * ItemIconScale;
  ix := r.Left + (RectW(r) - iw) div 2;
  iy := r.Top + (RectH(r) - ih) div 2;
  if it.Glyph.Img <> nil then
    cv.DrawImage(Rect(ix, iy, ix + iw, iy + ih), it.Glyph.Img,
                 Rect(0, 0, it.Glyph.Img.W, it.Glyph.Img.H), clWhite)
  else
    theme.DrawIcon(cv, ix, iy, it.Glyph, ItemIconScale, False);
  if it.Count > 1 then begin
    s := IntToStr(it.Count);
    tw := cv.TextWidth(s, frBody);
    th := cv.TextHeight(frBody);
    if th <= 0 then th := 12;
    cv.DrawText(r.Right - tw - 3, r.Bottom - th - 1, s, theme.TextInk, frBody);
  end;
end;

{ ---- TItemSlot ---- }

constructor TItemSlot.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FItem.Filled := False;
  SetPreferred(ItemSlotSize, ItemSlotSize);
end;

procedure TItemSlot.SetItem(const glyph: TIconGlyph; const name: String;
  count, tag: LongInt);
begin
  FItem.Glyph := glyph;
  FItem.Name := name;
  FItem.Count := count;
  FItem.Tag := tag;
  FItem.Filled := True;
end;

procedure TItemSlot.ClearItem;
begin
  FItem.Filled := False;
end;

function TItemSlot.Item: TInvItem;
begin
  Item := FItem;
end;

function TItemSlot.Measure(cv: TCanvas): TPoint;
begin
  Measure := Pt(ItemSlotSize, ItemSlotSize);
end;

procedure TItemSlot.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawSlot(cv, AbsRect, False, FItem.Filled);
  DrawInvItem(cv, theme, AbsRect, FItem);
end;

procedure TItemSlot.OnMouseDown(var e: TUIEvent);
begin
  if Assigned(OnActivate) then OnActivate(Self);
end;

{ ---- TItemGrid ---- }

constructor TItemGrid.Create(AParent: TWidget; ATheme: TTheme; rows, cols: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FRows := rows;
  FCols := cols;
  FSlot := ItemSlotSize;
  FPad := ItemSlotPad;
  SetLength(FItems, rows * cols);
  FHot := -1;
  FDragFrom := -1;
  FLastIdx := -1;
  FActive := -1;
  SetPreferred(cols * FSlot + (cols + 1) * FPad, rows * FSlot + (rows + 1) * FPad);
end;

function TItemGrid.SlotRect(i: LongInt): TRect;
var
  col, row, l, t: LongInt;
begin
  col := i mod FCols;
  row := i div FCols;
  l := FPad + col * (FSlot + FPad);
  t := FPad + row * (FSlot + FPad);
  SlotRect := Rect(l, t, l + FSlot, t + FSlot);
end;

function TItemGrid.SlotAt(const p: TPoint): LongInt;
var
  i, lx, ly: LongInt;
begin
  SlotAt := -1;
  lx := p.X - AbsRect.Left;
  ly := p.Y - AbsRect.Top;
  for i := 0 to High(FItems) do
    if PtInRect(SlotRect(i), Pt(lx, ly)) then exit(i);
end;

procedure TItemGrid.SetItem(i: LongInt; const glyph: TIconGlyph; const name: String;
  count, tag: LongInt);
begin
  if (i < 0) or (i > High(FItems)) then exit;
  FItems[i].Glyph := glyph;
  FItems[i].Name := name;
  FItems[i].Count := count;
  FItems[i].Tag := tag;
  FItems[i].Filled := True;
end;

procedure TItemGrid.ClearItem(i: LongInt);
begin
  if (i >= 0) and (i <= High(FItems)) then FItems[i].Filled := False;
end;

function TItemGrid.SlotCount: LongInt;
begin
  SlotCount := Length(FItems);
end;

function TItemGrid.Item(i: LongInt): TInvItem;
begin
  Item := FItems[i];
end;

function TItemGrid.HotSlot: LongInt;
begin
  HotSlot := FActive;
end;

function TItemGrid.Measure(cv: TCanvas): TPoint;
begin
  Measure := Pt(FCols * FSlot + (FCols + 1) * FPad,
                FRows * FSlot + (FRows + 1) * FPad);
end;

procedure TItemGrid.DrawItem(cv: TCanvas; theme: TTheme; const r: TRect;
  const it: TInvItem);
begin
  DrawInvItem(cv, theme, r, it);
end;

procedure TItemGrid.Draw(cv: TCanvas; theme: TTheme);
var
  i: LongInt;
  sr, ar: TRect;
begin
  ar := AbsRect;
  for i := 0 to High(FItems) do begin
    sr := SlotRect(i);
    sr := Rect(ar.Left + sr.Left, ar.Top + sr.Top,
               ar.Left + sr.Right, ar.Top + sr.Bottom);
    theme.DrawSlot(cv, sr, (i = FHot) and FDragging, FItems[i].Filled);
    if not (FDragging and (i = FDragFrom)) then
      DrawItem(cv, theme, sr, FItems[i]);
  end;
  if FDragging and (FDragFrom >= 0) then begin
    sr := Rect(FDragPos.X - FSlot div 2, FDragPos.Y - FSlot div 2,
               FDragPos.X + FSlot div 2, FDragPos.Y + FSlot div 2);
    DrawItem(cv, theme, sr, FItems[FDragFrom]);
  end;
end;

procedure TItemGrid.OnMouseDown(var e: TUIEvent);
var
  idx: LongInt;
  now_: TDateTime;
begin
  idx := SlotAt(e.Pos);
  if idx < 0 then exit;
  now_ := Now;
  if (idx = FLastIdx) and ((now_ - FLastTime) * 86400 < 0.4) then begin
    FActive := idx;
    if Assigned(OnActivate) then OnActivate(Self);
    FLastIdx := -1;
    exit;
  end;
  FLastIdx := idx;
  FLastTime := now_;
  if FItems[idx].Filled then begin
    FDragFrom := idx;
    FDragging := True;
    FDragPos := e.Pos;
    FHot := idx;
    FActive := idx;
  end;
end;

procedure TItemGrid.OnMouseMove(var e: TUIEvent);
begin
  if FDragging then begin
    FDragPos := e.Pos;
    FHot := SlotAt(e.Pos);
  end;
end;

procedure TItemGrid.OnMouseUp(var e: TUIEvent);
var
  tgt: LongInt;
  tmp: TInvItem;
begin
  if not FDragging then exit;
  tgt := SlotAt(e.Pos);
  if (tgt >= 0) and (tgt <> FDragFrom) then begin
    tmp := FItems[tgt];
    FItems[tgt] := FItems[FDragFrom];
    FItems[FDragFrom] := tmp;
    FActive := tgt;
    if Assigned(OnChange) then OnChange(Self);
  end;
  FDragging := False;
  FDragFrom := -1;
  FHot := -1;
end;

{ ---- TActionBar ---- }

constructor TActionBar.Create(AParent: TWidget; ATheme: TTheme; count: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FSlot := ItemSlotSize;
  FPad := ItemSlotPad;
  SetLength(FItems, count);
  FHot := -1;
  FLastUsed := -1;
  SetPreferred(count * FSlot + (count + 1) * FPad, FSlot + 2 * FPad);
end;

function TActionBar.SlotRect(i: LongInt): TRect;
var
  l: LongInt;
begin
  l := FPad + i * (FSlot + FPad);
  SlotRect := Rect(l, FPad, l + FSlot, FPad + FSlot);
end;

function TActionBar.SlotAt(const p: TPoint): LongInt;
var
  i, lx, ly: LongInt;
begin
  SlotAt := -1;
  lx := p.X - AbsRect.Left;
  ly := p.Y - AbsRect.Top;
  for i := 0 to High(FItems) do
    if PtInRect(SlotRect(i), Pt(lx, ly)) then exit(i);
end;

procedure TActionBar.SetSlot(i: LongInt; const glyph: TIconGlyph; const name: String;
  tag: LongInt);
begin
  if (i < 0) or (i > High(FItems)) then exit;
  FItems[i].Glyph := glyph;
  FItems[i].Name := name;
  FItems[i].Count := 1;
  FItems[i].Tag := tag;
  FItems[i].Filled := True;
end;

procedure TActionBar.ClearSlot(i: LongInt);
begin
  if (i >= 0) and (i <= High(FItems)) then FItems[i].Filled := False;
end;

function TActionBar.SlotCount: LongInt;
begin
  SlotCount := Length(FItems);
end;

function TActionBar.Item(i: LongInt): TInvItem;
begin
  Item := FItems[i];
end;

function TActionBar.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

function TActionBar.Measure(cv: TCanvas): TPoint;
begin
  Measure := Pt(Length(FItems) * FSlot + (Length(FItems) + 1) * FPad, FSlot + 2 * FPad);
end;

procedure TActionBar.Use(i: LongInt);
begin
  FLastUsed := i;
  if Assigned(OnUse) then OnUse(Self);
end;

procedure TActionBar.Draw(cv: TCanvas; theme: TTheme);
var
  i: LongInt;
  sr, ar: TRect;
  key: String;
begin
  ar := AbsRect;
  for i := 0 to High(FItems) do begin
    sr := SlotRect(i);
    sr := Rect(ar.Left + sr.Left, ar.Top + sr.Top,
               ar.Left + sr.Right, ar.Top + sr.Bottom);
    theme.DrawSlot(cv, sr, i = FHot, FItems[i].Filled);
    DrawInvItem(cv, theme, sr, FItems[i]);
    if i < 9 then key := IntToStr(i + 1)
    else if i = 9 then key := '0'
    else key := '';
    if key <> '' then cv.DrawText(sr.Left + 2, sr.Top + 1, key, theme.TextInk, frBody);
  end;
  if IsFocused then theme.DrawFocusRing(cv, ar);
end;

procedure TActionBar.OnMouseDown(var e: TUIEvent);
var
  idx: LongInt;
begin
  idx := SlotAt(e.Pos);
  if idx >= 0 then Use(idx);
end;

procedure TActionBar.OnKeyDown(var e: TUIEvent);
var
  slot: LongInt;
begin
  slot := -1;
  if (e.Key >= UIKey1) and (e.Key <= UIKey9) then slot := e.Key - UIKey1
  else if e.Key = UIKey0 then slot := 9;
  if (slot >= 0) and (slot < Length(FItems)) then begin
    Use(slot);
    e.Handled := True;
  end;
end;

{ ---- TButton ---- }

constructor TButton.Create(AParent: TWidget; const ACaption: String; l, t, w, h: LongInt);
begin
  inherited Create(AParent);
  Caption := ACaption;
  OnClick := nil;
  Tag := 0;
  SetBounds(l, t, l + w, t + h);
end;

procedure TButton.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawButton(cv, AbsRect, Caption, FPressed, IsDefault, FEnabled);
  if FEnabled and IsFocused then theme.DrawFocusRing(cv, AbsRect);
end;

procedure TButton.OnMouseDown(var e: TUIEvent);
begin
  if FEnabled then FPressed := True;
end;

procedure TButton.OnMouseUp(var e: TUIEvent);
begin
  FPressed := False;
  if FEnabled and PtInRect(AbsRect, e.Pos) and (OnClick <> nil) then
    OnClick(Self);
end;

procedure TButton.OnKeyDown(var e: TUIEvent);
begin
  { a focused button presses on Space or Return, the keyboard click }
  if FEnabled and ((e.Key = UIKeySpace) or (e.Key = UIKeyReturn)) then begin
    e.Handled := True;
    if OnClick <> nil then OnClick(Self);
  end;
end;

function TButton.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

{ ---- TCheckBox ---- }

const
  CheckBoxBox = 13;   { the tick box size }

constructor TCheckBox.Create(AParent: TWidget; ATheme: TTheme; const ACaption: String; l, t: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  Caption := ACaption;
  FChecked := False;
  SetBounds(l, t, l + 120, t + 16);
  FMinH := 16;
end;

function TCheckBox.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TCheckBox.SetChecked(v: Boolean);
begin
  if v <> FChecked then begin
    FChecked := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

function TCheckBox.Measure(cv: TCanvas): TPoint;
begin
  Measure := Pt(CheckBoxBox + 6 + cv.TextWidth(Caption, frLabel), 16);
end;

procedure TCheckBox.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
begin
  r := AbsRect;
  theme.DrawCheckBox(cv, Rect(r.Left, r.Top + 1, r.Left + CheckBoxBox, r.Top + 1 + CheckBoxBox), FChecked);
  cv.DrawText(r.Left + CheckBoxBox + 6, r.Top + 1, Caption, theme.TextInk, frLabel);
  { the ring wraps the box and label, so outset it past the control's tight bounds }
  if FEnabled and IsFocused then theme.DrawFocusRing(cv, Inset(r, -3));
end;

procedure TCheckBox.OnMouseUp(var e: TUIEvent);
begin
  if FEnabled and PtInRect(AbsRect, e.Pos) then SetChecked(not FChecked);
end;

procedure TCheckBox.OnKeyDown(var e: TUIEvent);
begin
  if FEnabled and (e.Key = UIKeySpace) then begin
    SetChecked(not FChecked);
    e.Handled := True;
  end;
end;

{ ---- TRadioGroup ---- }

const
  RadioRow = 18;   { height of one option row }
  RadioBox = 13;

constructor TRadioGroup.Create(AParent: TWidget; ATheme: TTheme; l, t: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FSelected := -1;
  SetBounds(l, t, l + 120, t + RadioRow);
end;

procedure TRadioGroup.AddItem(const s: String);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := s;
  if FSelected < 0 then FSelected := 0;
end;

function TRadioGroup.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TRadioGroup.ItemText(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemText := FItems[i] else ItemText := '';
end;

function TRadioGroup.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TRadioGroup.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FItems) then v := High(FItems);
  if v <> FSelected then begin
    FSelected := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

function TRadioGroup.Measure(cv: TCanvas): TPoint;
var
  i, w, tw: LongInt;
begin
  w := 0;
  for i := 0 to High(FItems) do begin
    tw := cv.TextWidth(FItems[i], frLabel);
    if tw > w then w := tw;
  end;
  Measure := Pt(RadioBox + 6 + w, RadioRow * Length(FItems));
end;

procedure TRadioGroup.Draw(cv: TCanvas; theme: TTheme);
var
  r, br: TRect;
  i, y: LongInt;
begin
  r := AbsRect;
  for i := 0 to High(FItems) do begin
    y := r.Top + i * RadioRow;
    br := Rect(r.Left, y + 2, r.Left + RadioBox, y + 2 + RadioBox);
    theme.DrawRadio(cv, br, i = FSelected);
    cv.DrawText(r.Left + RadioBox + 6, y + 2, FItems[i], theme.TextInk, frLabel);
  end;
  { the ring wraps every row and its label, so outset it past the tight bounds }
  if FEnabled and IsFocused then theme.DrawFocusRing(cv, Inset(r, -3));
end;

procedure TRadioGroup.OnMouseDown(var e: TUIEvent);
var
  idx: LongInt;
begin
  if not FEnabled then exit;
  idx := (e.Pos.Y - AbsRect.Top) div RadioRow;
  if (idx >= 0) and (idx <= High(FItems)) then SetSelected(idx);
end;

procedure TRadioGroup.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowUp, UIKeyArrowLeft:   begin SetSelected(FSelected - 1); e.Handled := True; end;
    UIKeyArrowDown, UIKeyArrowRight: begin SetSelected(FSelected + 1); e.Handled := True; end;
  end;
end;

{ ---- TSpinner ---- }

const
  SpinArrowW = 14;   { width of the arrow column }

constructor TSpinner.Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FMin := 0;
  FMax := 100;
  FStep := 1;
  FValue := 0;
  SetBounds(l, t, l + w, t + h);
  FMinH := h;
end;

function TSpinner.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TSpinner.SetRange(amin, amax: LongInt);
begin
  if amax < amin then amax := amin;
  FMin := amin;
  FMax := amax;
  if FValue < FMin then FValue := FMin;
  if FValue > FMax then FValue := FMax;
end;

procedure TSpinner.SetValue(v: LongInt);
begin
  if v < FMin then v := FMin;
  if v > FMax then v := FMax;
  if v <> FValue then begin
    FValue := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

function TSpinner.StepperRect: TRect;
var
  r: TRect;
begin
  r := AbsRect;
  StepperRect := Rect(r.Right - SpinArrowW, r.Top, r.Right, r.Bottom);
end;

procedure TSpinner.Draw(cv: TCanvas; theme: TTheme);
var
  r, fr: TRect;
begin
  r := AbsRect;
  fr := Rect(r.Left, r.Top, r.Right - SpinArrowW, r.Bottom);
  theme.DrawField(cv, fr, FEnabled and IsFocused);
  cv.DrawText(fr.Left + 5, fr.Top + (RectH(fr) - cv.TextHeight(frBody)) div 2, IntToStr(FValue), theme.TextInk, frBody);
  theme.DrawStepper(cv, StepperRect, False, False);
end;

procedure TSpinner.OnMouseDown(var e: TUIEvent);
var
  sr: TRect;
begin
  if not FEnabled then exit;
  sr := StepperRect;
  if PtInRect(sr, e.Pos) then begin
    if e.Pos.Y < (sr.Top + sr.Bottom) div 2 then SetValue(FValue + FStep)
    else SetValue(FValue - FStep);
  end;
end;

procedure TSpinner.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowUp:   begin SetValue(FValue + FStep); e.Handled := True; end;
    UIKeyArrowDown: begin SetValue(FValue - FStep); e.Handled := True; end;
  end;
end;

{ ---- TIconCell ---- }

constructor TIconCell.Create(AParent: TWidget; ATheme: TTheme;
  const ACaption: String);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  Caption := ACaption;
  Scale := 2;
  Selected := False;
  OnSelect := nil;
  OnActivate := nil;
end;

function TIconCell.Measure(cv: TCanvas): TPoint;
var
  iw, tw, w: LongInt;
begin
  iw := Glyph.W * Scale;
  tw := cv.TextWidth(Caption);
  if iw > tw then w := iw else w := tw;
  Measure := Pt(w + 16, 4 + Glyph.H * Scale + 3 + cv.TextHeight + 5);
end;

procedure TIconCell.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawTile(cv, AbsRect, Caption, Glyph, Scale, Selected);
end;

function TIconCell.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TIconCell.OnMouseDown(var e: TUIEvent);
var
  was: Boolean;
begin
  was := Selected;
  Selected := True;
  if OnSelect <> nil then OnSelect(Self);
  if was and (OnActivate <> nil) then OnActivate(Self);
end;

procedure TIconCell.OnKeyDown(var e: TUIEvent);
begin
  if (e.Key = UIKeyReturn) or (e.Key = UIKeySpace) then begin
    if OnActivate <> nil then OnActivate(Self);
    e.Handled := True;
  end;
end;

end.
