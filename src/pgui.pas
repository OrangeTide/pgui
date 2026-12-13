{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgui;

{** The widget core.

  A widget tree, drawn through TCanvas and TTheme, naming no renderer, no window
  system, and no backend. The model comes from the game GUI this toolkit grows
  out of, with LCL as the naming inspiration, not a compatibility target.

  TWidget is the base: it owns its children (an owner frees what it owns), holds a
  parent-relative bounds, and has Paint (self then children) and Draw (self only)
  plus mouse and key handlers. TWindow is the top-level widget. In the native
  backend it maps to one real OS window: it draws the chrome through the theme,
  lays a content tree inside the frame, and dispatches the window's own events to
  that tree. The OS window manager performs drag-move and resize through the
  host's hit test, so TWindow never tracks the pointer for those. It does handle
  the close and zoom boxes, since those sit in the title bar but are not drag
  regions.

  Coordinates are window pixels. A top-level window is the root at (0,0), so a
  widget's AbsRect is in the same pixels the host reports for a pointer event. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, StrUtils, pgcanvas, pgtheme, pgmenu, pgtextedit;

type
  TUIEventKind = (
    uiMouseDown, uiMouseUp, uiMouseMove, uiMouseWheel,
    uiKeyDown, uiKeyUp, uiTextInput
  );

  {** One widget-level event, in window pixels. Button is 0 left, 1 middle, 2
    right. Key is a scancode. Text holds a uiTextInput's characters. Shift and
    Ctrl report the modifier held. Set Handled to stop a wheel event bubbling. }
  TUIEvent = record
    Kind:    TUIEventKind;
    Pos:     TPoint;
    Button:  LongInt;
    Key:     LongInt;
    Wheel:   LongInt;
    Text:    String;
    Shift:   Boolean;
    Ctrl:    Boolean;
    Handled: Boolean;
  end;

const
  { The key codes the widget layer reads from a uiKeyDown, the USB HID usage ids
    the host reports in Key. Tab moves focus; Space and Return press a focused
    button. The host seam carries the same values (see pghost). }
  UIKeyA          = 4;    { letter scancodes, for the Ctrl editing shortcuts }
  UIKeyC          = 6;
  UIKeyV          = 25;
  UIKeyX          = 27;
  UIKeyY          = 28;
  UIKeyZ          = 29;
  UIKeyReturn     = 40;
  UIKeyEscape     = 41;
  UIKeyBackspace  = 42;
  UIKeyTab        = 43;
  UIKeySpace      = 44;
  UIKeyHome       = 74;
  UIKeyDelete     = 76;   { forward delete }
  UIKeyEnd        = 77;
  UIKeyArrowRight = 79;
  UIKeyArrowLeft  = 80;
  UIKeyArrowDown  = 81;
  UIKeyArrowUp    = 82;

  UIKey1          = 30;   { the digit-row scancodes 1..9 then 0 }
  UIKey9          = 38;
  UIKey0          = 39;

  { Standard layout spacing, so a hand-built window reads the same as the
    dialogs instead of every caller inventing its own numbers. A window's
    content is a column box with Pad = PgPad and Gap = PgGap; a button row
    uses PgButtonGap; closely related rows inside a group use PgGapSmall.
    Pair these with TWindow.FitContent to size the window to its content, and
    the outer padding holds for any content. }
  PgPad       = 16;   { inset from a window or dialog frame to its content }
  PgGap       = 12;   { gap between stacked content groups }
  PgGapSmall  = 8;    { tighter gap, between closely related rows }
  PgButtonGap = 10;   { gap between the buttons in a button row }

type

  TWidget = class;

  {** A click or value-change callback. A plain procedure so a test can pass a
    global; a method wrapper covers the object case. }
  TNotifyProc = procedure(sender: TWidget);

  {** A menu command, delivered to the window whose menu fired it. }
  TMenuCommandProc = procedure(sender: TWidget; command: LongInt);

  {** A box lays its children along one axis: a left-to-right row, or a
    top-to-bottom column. }
  TBoxDir = (bdRow, bdColumn);

  {** Where a box places the children as a group along its main axis when they
    do not fill it and none of them grows. }
  TBoxPack = (bpStart, bpCenter, bpEnd);

  {** How a box sizes and places each child across its minor axis. baStretch
    fills the minor axis; the others keep the child's preferred minor size and
    pin it to the start, the centre, or the end. }
  TBoxAlign = (baStart, baCenter, baEnd, baStretch);

  {** The axis a scrollbar runs along. }
  TScrollOrient = (soVert, soHoriz);

  {** How a split divides its area: two panes side by side, or stacked. }
  TSplitDir = (spLeftRight, spTopBottom);

  {** How a table column aligns its cell text. }
  TColAlign = (caLeft, caRight, caCenter);

  {** The base widget: ownership, bounds, hit testing, painting, and events. }
  TWidget = class
  protected
    FParent:   TWidget;
    FChildren: array of TWidget;
    FBounds:   TRect;       { parent-relative }
    FVisible:  Boolean;
    FEnabled:  Boolean;
    FMinW:     LongInt;     { preferred width, 0 means use the current bounds }
    FMinH:     LongInt;     { preferred height, 0 means use the current bounds }
    FGrow:     LongInt;     { share of a box's leftover main-axis space, 0 none }
    FAlignFill: Boolean;    { fill the parent's box rather than keep own bounds }
    function GetChild(i: LongInt): TWidget;
  public
    { caller data, e.g. a back-reference the shell stashes so a plain callback
      can find its owner through the sender widget. }
    Data: Pointer;
    constructor Create(AParent: TWidget);
    destructor Destroy; override;

    procedure AddChild(w: TWidget);
    procedure RemoveChild(w: TWidget);     { detach without freeing }
    function ChildCount: LongInt;
    property Child[i: LongInt]: TWidget read GetChild;

    {** the widget's rect in window pixels. }
    function AbsRect: TRect;
    {** the deepest visible widget under a point, or nil. }
    function HitTest(const p: TPoint): TWidget; virtual;
    {** the top-level ancestor (a TWindow for a mounted tree). }
    function Root: TWidget;

    {** whether the widget can take keyboard focus. False in the base; a control
      like a button overrides it. Traversal also checks Visible and Enabled. }
    function AcceptsFocus: Boolean; virtual;
    {** whether this widget is the focus of its window, for a focus ring. }
    function IsFocused: Boolean;

    {** the widget's preferred size for layout. The base reports the explicit
      preferred size, or the current bounds size where that is unset. A box and
      a text-measuring widget override it. }
    function Measure(cv: TCanvas): TPoint; virtual;
    {** place the widget into the parent-relative rect r and lay out its
      children. The base takes r and leaves each child where it sits (absolute
      placement), except a child marked AlignFill, which it stretches to fill.
      A layout container like a box overrides this to position its children. }
    procedure Arrange(const r: TRect; cv: TCanvas); virtual;
    {** set the preferred size a box reads through Measure. Zero on an axis
      falls back to the current bounds extent on that axis. }
    procedure SetPreferred(w, h: LongInt);

    procedure Paint(cv: TCanvas; theme: TTheme); virtual;  { self then children }
    procedure Draw(cv: TCanvas; theme: TTheme); virtual;   { self only; default none }

    procedure OnMouseDown(var e: TUIEvent); virtual;
    procedure OnMouseUp(var e: TUIEvent); virtual;
    procedure OnMouseMove(var e: TUIEvent); virtual;
    procedure OnMouseWheel(var e: TUIEvent); virtual;
    procedure OnKeyDown(var e: TUIEvent); virtual;
    {** typed characters, from a uiTextInput. The window routes it to the focus. }
    procedure OnTextInput(var e: TUIEvent); virtual;

    procedure SetBounds(l, t, r, b: LongInt);
    property Bounds:  TRect   read FBounds;
    property Visible: Boolean read FVisible write FVisible;
    property Enabled: Boolean read FEnabled write FEnabled;
    property Parent:  TWidget read FParent;
    { preferred size a box reads; read-only, set through SetPreferred. }
    property MinW: LongInt read FMinW;
    property MinH: LongInt read FMinH;
    { share of a box's leftover main-axis space; 0 keeps the preferred size. }
    property Grow: LongInt read FGrow write FGrow;
    { fill the parent's box on both axes rather than keep the set bounds: a box
      stretches the child across its cross axis whatever the box's own Align, and
      hands it a share of the leftover main-axis space as if it grew. }
    property AlignFill: Boolean read FAlignFill write FAlignFill;
  end;

  {** A line of static text. }
  TLabel = class(TWidget)
  public
    Caption:   String;
    TextColor: TColor;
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

  {** One visual line of a wrapped text area: a byte range of the text, and
    whether it ends at a hard newline rather than a soft wrap. }
  TVisLine = record
    Start, Stop: LongInt;
    Hard:        Boolean;
  end;

  {** A multi-line text area over the text-edit engine, with soft word wrap.

    It is a scroll area that draws the text itself: it wraps each hard line to the
    viewport width, scrolls vertically through the inherited bar, and maps a click
    or an arrow to a caret offset through the wrap. It handles typing, Return for
    a newline, the navigation keys (Up and Down move by visual line, Home and End
    reach the line ends, Shift extends, Ctrl steps by word), Backspace and Delete,
    and the Ctrl editing shortcuts. }
  TTextArea = class(TScrollArea)
  private
    FEdit:     TTextEdit;
    FLines:    array of TVisLine;
    FWrapW:    LongInt;
    FLineH:    LongInt;
    FDirty:    Boolean;
    FDragging: Boolean;
    FNoWrap:   Boolean;     { an editor breaks lines only at newlines }
    FCv:       TCanvas;     { the last canvas, for measuring outside Paint }
    procedure AddLine(a, b: LongInt; hard: Boolean);
    procedure Rewrap(cv: TCanvas; wrapW: LongInt);
    procedure EnsureWrap;
    function LineOfCaret: LongInt;
    function CaretXInLine(cv: TCanvas; lineIdx, off: LongInt): LongInt;
    function OffsetInLine(cv: TCanvas; lineIdx, xpix: LongInt): LongInt;
    procedure VerticalMove(delta: LongInt; extend: Boolean);
    procedure EnsureCaretVisibleV;
    procedure EnsureCaretVisibleH;
    procedure Changed;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    function ContentWidth(cv: TCanvas): LongInt; override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    destructor Destroy; override;
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    procedure OnTextInput(var e: TUIEvent); override;
    function Text: String;
    procedure SetText(const s: String);
    {** the number of visual (wrapped) lines, valid after a layout. }
    function VisLineCount: LongInt;
    {** the text of one visual line. }
    function VisLineText(i: LongInt): String;
    property Edit: TTextEdit read FEdit;
  end;

  {** A code editor: a non-wrapping text area with a line-based API and style runs
    for syntax colouring, on the Arc 2 text engine.

    It is a TTextArea that breaks lines only at newlines, so a long line runs off
    the right rather than wrapping. On top of the area's editing it adds a row API
    (LineCount, LineText, CaretLine, CaretCol, GotoLineCol) and ApplyStyles, which
    loads a set of style runs, the output of a highlighter (see pgsyntax), onto the
    engine so the text draws coloured. The highlighter is a separate unit, so the
    editor stays free of any one language. }
  TEditor = class(TTextArea)
  public
    constructor Create(AParent: TWidget; ATheme: TTheme);
    {** the number of text lines (hard newlines plus one). }
    function LineCount: LongInt;
    {** the text of line i (0-based), without its newline. }
    function LineText(i: LongInt): String;
    {** the caret's line and column (0-based). }
    function CaretLine: LongInt;
    function CaretCol: LongInt;
    {** move the caret to a line and column, clamped into range. }
    procedure GotoLineCol(line, col: LongInt);
    {** replace the engine's style runs with these, for syntax colouring. }
    procedure ApplyStyles(const runs: array of TStyleRun);
    {** drop all style runs, back to plain text. }
    procedure ClearStyles;
  end;

  {** A scrolling list of selectable text rows. A click selects a row and fires
    OnSelect; a click on the already-selected row, or Return, fires OnActivate;
    the arrow keys move the selection and keep it in view. }
  TList = class(TScrollArea)
  private
    FItems:    array of String;
    FSelected: LongInt;
    FRowH:     LongInt;
    procedure Activate;
    procedure EnsureSelectedVisible;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    procedure AddItem(const s: String);
    procedure Clear;
    function Count: LongInt;
    function ItemText(i: LongInt): String;
    procedure SetSelected(v: LongInt);
    {** clear the selection so no row is highlighted; the next click on any row is
      a change and fires OnSelect. }
    procedure Deselect;
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;

  {** One table column: a title, a base width, a grow share of the leftover width,
    an alignment, and whether it sorts as a number rather than as text. }
  TTableColumn = record
    Title:   String;
    Width:   LongInt;
    Grow:    LongInt;
    Align:   TColAlign;
    Numeric: Boolean;
  end;

  {** One table row: its cells, a stable identity that a sort preserves, and a
    caller tag. }
  TTableRow = record
    Cells: array of String;
    Id:    LongInt;
    Tag:   LongInt;
  end;

  {** A model-driven table: titled columns over a scrolling body of rows.

    Add columns with AddColumn (a fixed width, a grow share, an alignment, and a
    numeric-sort flag) and rows with AddRow. A click on a header sorts by that
    column and clicking it again reverses the order; the sort is numeric when the
    column is numeric, otherwise by text. Selection is tracked by a row's stable
    identity, so it follows the row across a sort rather than staying on an index.
    A click selects a row and fires OnSelect; a click on the selected row, or
    Return, fires OnActivate; the arrow keys move the selection. It is built on the
    scroll area, with the header in the fixed band the area reserves. }
  TTable = class(TScrollArea)
  private
    FCols:    array of TTableColumn;
    FRows:    array of TTableRow;    { in display order }
    FColX:    array of LongInt;      { cached left edges, one past the last }
    FRowH:    LongInt;
    FHeaderH: LongInt;
    FSelId:   LongInt;               { selected row's Id, or -1 }
    FNextId:  LongInt;
    FSortCol: LongInt;               { -1 for unsorted }
    FSortAsc: Boolean;
    FLastW:   LongInt;
    procedure ComputeCols(w: LongInt);
    function SelIndex: LongInt;
    procedure Activate;
    procedure EnsureSelectedVisible;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure LayoutContent(const vp: TRect; cv: TCanvas); override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
    function HeaderExtent: LongInt; override;
    procedure PaintHeader(cv: TCanvas; theme: TTheme; const hr: TRect); override;
  public
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    {** add a column; returns its index. }
    function AddColumn(const aTitle: String; aWidth: LongInt; aGrow: LongInt = 0;
                       aAlign: TColAlign = caLeft; aNumeric: Boolean = False): LongInt;
    {** add a row of cell strings; returns the row's stable Id. }
    function AddRow(const cells: array of String): LongInt;
    procedure Clear;
    function RowCount: LongInt;
    function ColumnCount: LongInt;
    {** the cell text at a display row and column. }
    function CellAt(row, col: LongInt): String;
    {** the stable Id of a display row, or -1 out of range. }
    function RowId(row: LongInt): LongInt;
    {** a row's caller tag, set and read by its stable Id. }
    procedure SetRowTag(id, tag: LongInt);
    function RowTag(id: LongInt): LongInt;
    {** sort by a column, reversing the order if already sorted on it. }
    procedure SortBy(col: LongInt);
    {** select the row with this Id (or -1 for none), firing OnSelect. }
    procedure SelectId(id: LongInt);
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    {** the selected row's stable Id, or -1. }
    property Selected: LongInt read FSelId write SelectId;
    { the sorted column, or -1; read-only. }
    property SortColumn: LongInt read FSortCol;
    property SortAscending: Boolean read FSortAsc;
  end;

  {** One node of a tree outline: a caption, a caller tag, an expanded flag, and
    child nodes. AddChild appends a child and returns it. The tree owns the whole
    node graph and frees it. }
  TTreeNode = class
  private
    FChildren: array of TTreeNode;
    FParent:   TTreeNode;
  public
    Caption:  String;
    Tag:      LongInt;
    Expanded: Boolean;
    destructor Destroy; override;
    function AddChild(const ACaption: String): TTreeNode;
    function ChildCount: LongInt;
    function Child(i: LongInt): TTreeNode;
    function HasChildren: Boolean;
    property Parent: TTreeNode read FParent;
  end;

  {** A tree outline: an indented list of nodes with disclosure twisties.

    Build it by adding nodes under Root (a hidden node whose children are the top
    level). A click on a node's twisty expands or collapses it; a click on the row
    selects it and fires OnSelect, a click on the selected row or Return fires
    OnActivate. The arrow keys move the selection; Right expands a collapsed node
    or steps into its first child, and Left collapses an expanded node or steps out
    to its parent. It is built on the scroll area, flattening the expanded nodes
    into the scrolling body, and tracks selection by node identity so it survives
    an expand or collapse. }
  TTree = class(TScrollArea)
  private
    FRoot:    TTreeNode;
    FFlatNodes: array of TTreeNode;
    FDepth:   array of LongInt;
    FRowH:    LongInt;
    FIndent:  LongInt;
    FTwistW:  LongInt;
    FSelNode: TTreeNode;
    procedure Flatten;
    procedure AddSubtree(n: TTreeNode; depth: LongInt);
    function SelIndex: LongInt;
    procedure Activate;
    procedure EnsureSelectedVisible;
    procedure Toggle(n: TTreeNode);
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    destructor Destroy; override;
    procedure Clear;
    {** rebuild the flattened visible list after changing the tree directly. }
    procedure Refresh;
    {** the number of currently visible (expanded-into) rows. }
    function VisibleCount: LongInt;
    {** select a node (or nil for none), firing OnSelect. }
    procedure SelectNode(n: TTreeNode);
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    {** the hidden root; add top-level nodes as its children. }
    property Root: TTreeNode read FRoot;
    {** the selected node, or nil. }
    property Selected: TTreeNode read FSelNode write SelectNode;
  end;

  TTextField = class;

  {** One item in an icon view: a caption, an icon glyph, a caller tag, and whether
    it is selected. }
  TIconItem = record
    Name:     String;
    Glyph:    TIconGlyph;
    Tag:      LongInt;
    Selected: Boolean;
  end;

  {** An icon view: a grid of labelled icon tiles over a scrolling body.

    Add items with AddItem. A click selects one tile and clears the rest; Shift or
    Ctrl with the click toggles a tile into the selection; a drag on the empty
    background rubber-bands a rectangle and selects the tiles it covers. A double
    click on a tile, or Return, fires OnActivate (open). The arrow keys move a
    single selection around the grid. BeginRename opens an inline editor over a
    tile's label, over the text engine; Return commits and fires OnRename, Escape
    cancels, and a click elsewhere commits. It is built on the scroll area and lays
    the tiles out in as many columns as the width allows. }
  TIconView = class(TScrollArea)
  private
    FItems:    array of TIconItem;
    FTileW:    LongInt;
    FTileH:    LongInt;
    FScale:    LongInt;
    FCols:     LongInt;
    FAnchor:   LongInt;           { last clicked index, for arrow moves }
    FBanding:  Boolean;
    FBandA:    TPoint;            { rubber band corners, in content coords }
    FBandB:    TPoint;
    FLastIdx:  LongInt;           { last clicked tile, for double-click }
    FLastTime: TDateTime;
    FEdit:     TTextField;
    FRenaming: Boolean;
    FRenameIx: LongInt;
    function ColsFor(w: LongInt): LongInt;
    function TileRect(i: LongInt): TRect;      { content-local }
    function IndexAt(cx, cy: LongInt): LongInt; { content-local point }
    procedure SelectOnly(i: LongInt);
    procedure BandSelect;
    procedure CommitRename;
    procedure CancelRename;
    procedure Activate;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure LayoutContent(const vp: TRect; cv: TCanvas); override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    OnRename:   TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    destructor Destroy; override;
    function AddItem(const name: String; const g: TIconGlyph; tag: LongInt = 0): LongInt;
    procedure Clear;
    function Count: LongInt;
    function ItemName(i: LongInt): String;
    function ItemTag(i: LongInt): LongInt;
    function IsSelected(i: LongInt): Boolean;
    {** the first selected tile, or -1. }
    function SelectedIndex: LongInt;
    procedure SelectIndex(i: LongInt);
    {** open an inline editor over tile i's label. }
    procedure BeginRename(i: LongInt);
    function Renaming: Boolean;
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    procedure OnTextInput(var e: TUIEvent); override;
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

  {** A single-line text field over the text-edit engine.

    It draws a white well with the text, a caret when focused, and an inverted
    selection, and scrolls horizontally to keep the caret in view. It takes
    typed characters, the navigation keys (with Shift to extend a selection and
    Ctrl for word steps and the Home and End jumps), Backspace and Delete, and
    the Ctrl editing shortcuts A, C, X, V, Z, and Y. A click sets the caret and a
    drag selects. Return fires OnAccept. OnChange fires whenever the text
    changes. The engine is reachable through Edit for a caller that needs it. }
  TTextField = class(TWidget)
  private
    FTheme:     TTheme;
    FEdit:      TTextEdit;
    FScrollX:   LongInt;
    FInputLine: Boolean;
    FDragging:  Boolean;
    FGlyphOff:  array of LongInt;   { byte offset of each character boundary }
    FGlyphX:    array of LongInt;   { pixel x of each boundary from the text start }
    function InnerRect: TRect;
    procedure Relayout(cv: TCanvas);
    function PixelAt(off: LongInt): LongInt;
    function CaretPixel: LongInt;
    function OffsetAtPixel(xrel: LongInt): LongInt;
    procedure EnsureCaretVisible;
    procedure Changed;
    function GetMaxLen: LongInt;
    procedure SetMaxLen(v: LongInt);
  public
    OnChange: TNotifyProc;
    OnAccept: TNotifyProc;
    { draw as focused (caret and all) even when it is not the window's focus, for
      an owner that drives the field itself, like an inline rename editor. }
    ForceFocus: Boolean;
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
    destructor Destroy; override;
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    procedure OnTextInput(var e: TUIEvent); override;
    function Text: String;
    procedure SetText(const s: String);
    property Edit: TTextEdit read FEdit;
    { byte cap on the text, 0 for no limit. }
    property MaxLen: LongInt read GetMaxLen write SetMaxLen;
    { Return clears the field (a command line) rather than keeping the text. }
    property IsInputLine: Boolean read FInputLine write FInputLine;
  end;

  {** A command line: a text field whose Return fires OnAccept and then clears. }
  TInputLine = class(TTextField)
  public
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
  end;

  {** A find bar bound to an editor: a query field, Previous and Next buttons, and a
    match count, laid out in a row.

    Typing in the field searches live, selecting the first match at or after the
    caret and wrapping to the top when none follow. Next and Previous step through
    the matches, and the label shows how many there are. The search is
    case-insensitive. It drives the editor through the text engine's caret and
    selection, so a found match is selected and scrolled into view. }
  TFindBar = class(TBox)
  private
    FEditor: TEditor;
    FQuery:  TTextField;
    FPrev:   TButton;
    FNext:   TButton;
    FStatus: TLabel;
    function FindFrom(const needle: String; start: LongInt; forward: Boolean): LongInt;
    procedure Select(a, b: LongInt);
    procedure UpdateStatus;
    procedure Step(forward: Boolean; fromCaret: Boolean);
  public
    constructor Create(AParent: TWidget; ATheme: TTheme; AEditor: TEditor);
    {** re-run the live search from the caret, selecting the first match. }
    procedure Live;
    procedure FindNext;
    procedure FindPrev;
    {** how many times the current query occurs in the text. }
    function MatchCount: LongInt;
    property Query: TTextField read FQuery;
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

  TPopupMenu = class;
  TModal = class;

  {** A combo box: a closed box showing the current item that drops a floating
    list when clicked. The list is a popup menu of the items; choosing one, or
    the arrow keys while closed, changes the selection and fires OnChange. }
  TCombo = class(TWidget)
  private
    FTheme:    TTheme;
    FItems:    array of String;
    FSelected: LongInt;
    FPopup:    TPopupMenu;
    procedure OpenList;
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
    destructor Destroy; override;
    procedure AddItem(const s: String);
    function Count: LongInt;
    function ItemText(i: LongInt): String;
    procedure SetSelected(v: LongInt);
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;

  {** A strip of folder tabs, one active. A click or the Left and Right keys move
    the active tab and fire OnChange. }
  TTabBar = class(TWidget)
  private
    FTheme:    TTheme;
    FItems:    array of String;
    FSelected: LongInt;
    FTabX:     array of LongInt;   { left x of each tab, from the bar left }
    procedure Relayout(cv: TCanvas);
    procedure SetSelected(v: LongInt);
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t: LongInt);
    procedure AddTab(const s: String);
    function Count: LongInt;
    function TabText(i: LongInt): String;
    function AcceptsFocus: Boolean; override;
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;

  {** A tab view: a tab bar over a stack of overlapping panes, one shown at a
    time. AddPane adds a tab and returns the pane, a column box to fill; choosing
    a tab shows that pane and hides the rest. }
  TTabView = class(TWidget)
  private
    FTheme:    TTheme;
    FBar:      TTabBar;
    FPanes:    array of TBox;
    FSelected: LongInt;
    procedure Sync;
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    function AddPane(const caption: String): TBox;
    function Count: LongInt;
    procedure SetSelected(v: LongInt);
    procedure Arrange(const r: TRect; cv: TCanvas); override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;

  {** Two panes with a draggable sash between them, side by side or stacked. The
    sash keeps its ratio across a resize; dragging it moves the split, bounded so
    neither pane falls below MinSize. Fill PaneA and PaneB, each a column box. }
  TSplit = class(TWidget)
  private
    FTheme:    TTheme;
    FDir:      TSplitDir;
    FPaneA:    TBox;
    FPaneB:    TBox;
    FRatio:    LongInt;      { first pane's share in thousandths, 0..1000 }
    FSashW:    LongInt;
    FMinSize:  LongInt;
    FDragging: Boolean;
    FSashRect: TRect;        { self-local, cached for hit testing }
    procedure SetRatio(v: LongInt);
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme; ADir: TSplitDir);
    procedure Arrange(const r: TRect; cv: TCanvas); override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    property PaneA: TBox read FPaneA;
    property PaneB: TBox read FPaneB;
    { the first pane's share, in thousandths (500 is an even split). }
    property Ratio: LongInt read FRatio write SetRatio;
    property SashSize: LongInt read FSashW write FSashW;
    property MinSize:  LongInt read FMinSize write FMinSize;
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

  {** The top-level window: chrome plus a content tree, and its own event pump.

    Build it at the host window's size, add widgets to Content, Paint it into the
    host canvas each frame, and feed it the window's events through Dispatch. The
    host still owns drag-move and resize; this handles the close and zoom boxes
    and the content widgets. Call Resize when the host window changes size. }
  TWindow = class(TWidget)
  private
    FTitle:   String;
    FFlags:   TWindowFlags;
    FActive:  Boolean;
    FTheme:   TTheme;
    FContent:   TWidget;
    FCapture:   TWidget;
    FFocus:     TWidget;
    FFocusVisible: Boolean;
    FPopup:     TPopupMenu;   { the open modal popup, or nil }
    FModals:    array of TModal; { the modal stack, topmost last }
    FMenuInset: LongInt;
    FOnClose:   TNotifyProc;
    FOnZoom:    TNotifyProc;
    FOnCommand: TMenuCommandProc;
    function Chrome: TWindowChrome;
    procedure UpdateContentBounds;
    procedure SetMenuInset(v: LongInt);
    procedure PaintModals(cv: TCanvas; theme: TTheme);
  public
    constructor Create(ATheme: TTheme; const ATitle: String;
                       AFlags: TWindowFlags; w, h: LongInt);
    procedure Paint(cv: TCanvas; theme: TTheme); override;
    {** route one window event to the chrome boxes or the content tree. }
    procedure Dispatch(var e: TUIEvent); reintroduce;
    {** move keyboard focus to the next focusable widget in tree order, or the
      previous one when backward, wrapping. Tab and Shift-Tab call this. }
    procedure FocusNext(backward: Boolean);
    {** register the modal popup the window routes events to, or nil to clear it.
      A popup calls this from ShowAt and Close; a caller rarely needs it. }
    procedure SetPopup(p: TPopupMenu);
    {** the open modal popup, or nil. }
    property ActivePopup: TPopupMenu read FPopup;
    {** push a modal onto the window's stack; the window dims the content and
      routes all input to the topmost modal. A modal calls this from ShowModal. }
    procedure PushModal(m: TModal);
    {** pop a modal off the stack; a modal calls this from CloseModal. }
    procedure PopModal(m: TModal);
    {** the topmost open modal, or nil. }
    function TopModal: TModal;
    {** how many modals are on the stack. }
    function ModalCount: LongInt;
    {** the host window resized: take the new pixel size. }
    procedure Resize(w, h: LongInt);
    procedure SetTitle(const s: String);
    {** lay out the content tree into the current content area. Paint calls this
      each frame, so a box fills and arranges without the app asking; call it
      directly when a layout must settle before a paint, such as in a test. }
    procedure PerformLayout(cv: TCanvas);

    {** size the window so its content area equals the content's preferred size.
      It measures the content tree (a padded root box reports its children plus
      its own padding) and grows or shrinks the window to fit, keeping the chrome
      inset and any menu inset. So a dialog's outer padding is honoured whatever
      it holds, instead of the content spilling past a guessed window size. Pass
      minWidth and minHeight to keep the window at least that big (0 for none). }
    procedure FitContent(cv: TCanvas; minWidth: LongInt = 0; minHeight: LongInt = 0);

    {** the content area, below the title bar and any menu-bar inset. }
    function ContentRect: TRect;
    {** the strip reserved for a menu bar, empty when MenuInset is zero. }
    function MenuBarRect: TRect;

    property Content: TWidget read FContent;
    property Title:   String  read FTitle;
    property Flags:   TWindowFlags read FFlags;
    property Active:  Boolean read FActive write FActive;
    property Focus:   TWidget read FFocus write FFocus;
    { whether this window's focus ring shows. The shell clears it while a menu
      bar holds the application's keyboard focus, so only one owner looks focused
      at a time, and restores it when the menu closes. The focus target itself
      (Focus) is unchanged, so the ring returns to the same widget. }
    property FocusVisible: Boolean read FFocusVisible write FFocusVisible;
  public
    { opt in to continuous repaint. While True, TApp.Run marks this window dirty
      every frame, so a time-based widget (a progress sweep, a game bar) keeps
      animating with no events. Off by default; it paints a frame every IdleMs
      while set, so turn it on only while something actually moves. }
    Animated: Boolean;
    { pixels reserved below the title bar for a menu bar the shell draws. }
    property MenuInset: LongInt read FMenuInset write SetMenuInset;
    property OnClose:   TNotifyProc read FOnClose write FOnClose;
    property OnZoom:    TNotifyProc read FOnZoom write FOnZoom;
    property OnCommand: TMenuCommandProc read FOnCommand write FOnCommand;
  end;

  {** A popup (context) menu: a floating list of items shown at a point.

    Build it with AddItem and AddSeparator, then ShowAt(window, x, y) to pop it
    up, for example from a right-click or a menu button. While it is open the
    window routes all input to it: a click or Return on an enabled item fires its
    command through OnCommand and closes it, the arrow keys and the pointer move
    the highlight, and a click outside or Escape dismisses it. It draws its panel
    through the theme, the same look as a menu bar's dropped panel, over the
    window content. It reuses the menu item model (`TMenu`), so a bar and a popup
    share one model. }
  TPopupMenu = class(TWidget)
  private
    FMenu:     TMenu;         { owned; holds the items }
    FTheme:    TTheme;
    FWin:      TWindow;       { the window it is shown in, while open }
    FOpen:     Boolean;
    FHot:      LongInt;       { highlighted item, or -1 }
    FAnchor:   TPoint;        { where ShowAt placed the top-left }
    FMeasured: Boolean;
    FPanelW:   LongInt;
    FOnCommand: TMenuCommandProc;
    procedure DoLayout(cv: TCanvas);
    function ItemRect(i: LongInt): TRect;
    function HotItemAt(mx, my: LongInt): LongInt;
    function StepHot(from, dir: LongInt): LongInt;
    procedure Fire;
  public
    constructor Create(ATheme: TTheme);
    destructor Destroy; override;
    function AddItem(const caption: String; command: LongInt;
                     aEnabled: Boolean = True): TMenuItem;
    function AddSeparator: TMenuItem;
    {** pop up at a window point (window pixels); the window routes input here. }
    procedure ShowAt(win: TWindow; x, y: LongInt);
    procedure Close;
    function IsOpen: Boolean;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    { the window calls these while the popup is the active modal. Each returns
      True when the popup consumed the event. }
    function MouseDown(mx, my: LongInt): Boolean;
    function MouseMove(mx, my: LongInt): Boolean;
    function MouseUp(mx, my: LongInt): Boolean;
    function KeyPress(k: TMenuKey): Boolean;
    property Items: TMenu read FMenu;
    property OnCommand: TMenuCommandProc read FOnCommand write FOnCommand;
  end;

  {** The base for a modal overlay: a self-contained widget tree that a window
    centres over its dimmed content and routes all input to while it is open.

    A modal owns its own focus and mouse capture, independent of the window's, so
    the content behind it keeps its focus for when the modal closes. ShowModal
    pushes it onto the window's stack and gives focus to the default widget or the
    first focusable one; CloseModal pops it. Dispatch routes a window event to the
    widget tree: a click sets capture and focus, Tab walks the focusables, Return
    fires the default widget, and Escape fires the cancel widget. A subclass builds
    the content tree as children and names the default and cancel widgets. }
  TModal = class(TWidget)
  protected
    FTheme:   TTheme;
    FWin:     TWindow;
    FCapture: TWidget;
    FFocus:   TWidget;
    procedure FocusStep(backward: Boolean);
    {** the widget Return fires, or nil. The base returns nil; a dialog names its
      default button. }
    function DefaultWidget: TWidget; virtual;
    {** the widget Escape fires, or nil. The base returns nil; a dialog names its
      cancel button. }
    function CancelWidget: TWidget; virtual;
    procedure FireButton(w: TWidget);
  public
    constructor Create(ATheme: TTheme);
    {** centre over the window, push onto its modal stack, and take focus. }
    procedure ShowModal(win: TWindow);
    {** pop off the window's stack and release it. }
    procedure CloseModal;
    function IsOpen: Boolean;
    {** the window's preferred placement reads this; a subclass sizes its tree. }
    function Measure(cv: TCanvas): TPoint; override;
    procedure Arrange(const r: TRect; cv: TCanvas); override;
    {** the window routes one event here while the modal is on top. }
    procedure Dispatch(var e: TUIEvent); reintroduce;
    { the modal's own keyboard focus, read by a widget's IsFocused. }
    property Focus: TWidget read FFocus write FFocus;
  end;

  {** A titled modal dialog: a caption, a content box the caller fills, and a
    right-aligned row of buttons. AddButton adds a button and can mark it the
    default (fired by Return) or the cancel (fired by Escape). The caller wires
    each button's OnClick, which typically reads the content and calls CloseModal.

    Content is the box to add controls to; it stacks them in a column. The dialog
    sizes itself to its content through the layout pass. }
  TDialog = class(TModal)
  private
    FRoot:    TBox;        { column: title, content, buttons }
    FContent: TBox;        { the caller's controls }
    FButtons: TBox;        { the right-aligned button row }
    FDefault: TButton;
    FCancel:  TButton;
    FTitle:   TLabel;
  protected
    function DefaultWidget: TWidget; override;
    function CancelWidget: TWidget; override;
  public
    constructor Create(ATheme: TTheme; const ATitle: String);
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    {** add a button to the row; isDefault marks the Return target and isCancel
      the Escape target. Returns the button so the caller wires OnClick. }
    function AddButton(const caption: String; isDefault: Boolean = False;
                       isCancel: Boolean = False): TButton;
    {** the box the caller adds controls to. }
    property Content: TBox read FContent;
  end;

  {** An alert: a dialog with a message and an OK button (and optionally Cancel).
    OnOK fires when OK is pressed, OnCancel when Cancel or Escape dismisses it;
    either way it closes. A caller shows it with ShowModal and reads the outcome
    through the callbacks. }
  TNotice = class(TDialog)
  private
    FMsg:    TLabel;
    FOK:     TButton;
    FCancelBtn: TButton;
  public
    OnOK:     TNotifyProc;
    OnCancel: TNotifyProc;
    constructor Create(ATheme: TTheme; const ATitle, AMessage: String;
                       withCancel: Boolean = False);
  end;

implementation

{ a UTF-8 continuation byte, shared by the text widgets for boundary stepping }
function Utf8Cont(b: Byte): Boolean;
begin
  Utf8Cont := (b and $C0) = $80;
end;

function RichStyleEq(const a, b: TRichStyle): Boolean;
begin
  RichStyleEq := (a.Bold = b.Bold) and (a.Italic = b.Italic) and
                 (a.Underline = b.Underline) and (a.Strike = b.Strike) and
                 (a.Fg = b.Fg) and (a.Bg = b.Bg);
end;

{ ---- TWidget ---- }

constructor TWidget.Create(AParent: TWidget);
begin
  inherited Create;
  FVisible := True;
  FEnabled := True;
  FBounds := Rect(0, 0, 0, 0);
  FMinW := 0;
  FMinH := 0;
  FGrow := 0;
  FAlignFill := False;
  FParent := AParent;
  if AParent <> nil then AParent.AddChild(Self);
end;

destructor TWidget.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FChildren) do
    FChildren[i].Free;
  inherited Destroy;
end;

procedure TWidget.AddChild(w: TWidget);
begin
  SetLength(FChildren, Length(FChildren) + 1);
  FChildren[High(FChildren)] := w;
end;

procedure TWidget.RemoveChild(w: TWidget);
var
  i, j: LongInt;
begin
  for i := 0 to High(FChildren) do
    if FChildren[i] = w then begin
      for j := i to High(FChildren) - 1 do
        FChildren[j] := FChildren[j + 1];
      SetLength(FChildren, Length(FChildren) - 1);
      exit;
    end;
end;

function TWidget.ChildCount: LongInt;
begin
  ChildCount := Length(FChildren);
end;

function TWidget.GetChild(i: LongInt): TWidget;
begin
  GetChild := FChildren[i];
end;

procedure TWidget.SetBounds(l, t, r, b: LongInt);
begin
  FBounds := Rect(l, t, r, b);
end;

procedure TWidget.SetPreferred(w, h: LongInt);
begin
  FMinW := w;
  FMinH := h;
end;

function TWidget.Measure(cv: TCanvas): TPoint;
var
  mw, mh: LongInt;
begin
  mw := FMinW;
  if mw = 0 then mw := RectW(FBounds);
  mh := FMinH;
  if mh = 0 then mh := RectH(FBounds);
  Measure := Pt(mw, mh);
end;

procedure TWidget.Arrange(const r: TRect; cv: TCanvas);
var
  i: LongInt;
  cr: TRect;
begin
  { base placement is absolute: take our rect, then let each child keep its own
    bounds, or fill our local box when it asks to. Recurse so a nested layout
    container arranges its own children. }
  FBounds := r;
  for i := 0 to High(FChildren) do begin
    if not FChildren[i].FVisible then continue;
    if FChildren[i].FAlignFill then
      cr := Rect(0, 0, RectW(r), RectH(r))
    else
      cr := FChildren[i].FBounds;
    FChildren[i].Arrange(cr, cv);
  end;
end;

function TWidget.AbsRect: TRect;
var
  p: TWidget;
  r: TRect;
begin
  r := FBounds;
  p := FParent;
  while p <> nil do begin
    r.Left := r.Left + p.FBounds.Left;
    r.Right := r.Right + p.FBounds.Left;
    r.Top := r.Top + p.FBounds.Top;
    r.Bottom := r.Bottom + p.FBounds.Top;
    p := p.FParent;
  end;
  AbsRect := r;
end;

function TWidget.Root: TWidget;
var
  p: TWidget;
begin
  p := Self;
  while p.FParent <> nil do p := p.FParent;
  Root := p;
end;

function TWidget.AcceptsFocus: Boolean;
begin
  AcceptsFocus := False;
end;

function TWidget.IsFocused: Boolean;
var
  r: TWidget;
begin
  r := Root;
  if r is TWindow then
    IsFocused := TWindow(r).FocusVisible and (TWindow(r).Focus = Self)
  else if r is TModal then
    IsFocused := TModal(r).Focus = Self
  else
    IsFocused := False;
end;

function TWidget.HitTest(const p: TPoint): TWidget;
var
  i: LongInt;
  r: TWidget;
begin
  if (not FVisible) or (not PtInRect(AbsRect, p)) then exit(nil);
  for i := High(FChildren) downto 0 do begin
    r := FChildren[i].HitTest(p);
    if r <> nil then exit(r);
  end;
  HitTest := Self;
end;

procedure TWidget.Paint(cv: TCanvas; theme: TTheme);
var
  i: LongInt;
begin
  if not FVisible then exit;
  Draw(cv, theme);
  for i := 0 to High(FChildren) do
    FChildren[i].Paint(cv, theme);
end;

procedure TWidget.Draw(cv: TCanvas; theme: TTheme); begin end;
procedure TWidget.OnMouseDown(var e: TUIEvent); begin end;
procedure TWidget.OnMouseUp(var e: TUIEvent); begin end;
procedure TWidget.OnMouseMove(var e: TUIEvent); begin end;
procedure TWidget.OnMouseWheel(var e: TUIEvent); begin end;
procedure TWidget.OnKeyDown(var e: TUIEvent); begin end;
procedure TWidget.OnTextInput(var e: TUIEvent); begin end;

{ ---- TLabel ---- }

constructor TLabel.Create(AParent: TWidget; const ACaption: String; l, t: LongInt);
begin
  inherited Create(AParent);
  Caption := ACaption;
  TextColor := clBlack;
  SetBounds(l, t, l + 100, t + 16);
end;

function TLabel.Measure(cv: TCanvas): TPoint;
var
  w, h: LongInt;
begin
  w := FMinW;
  if w = 0 then w := cv.TextWidth(Caption);
  h := FMinH;
  if h = 0 then begin
    h := cv.TextHeight;
    if h = 0 then h := 16;
  end;
  Measure := Pt(w, h);
end;

procedure TLabel.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
begin
  r := AbsRect;
  cv.DrawText(r.Left, r.Top, Caption, TextColor);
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
    if not FChildren[i].FVisible then continue;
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
    EffGrow := w.FGrow;
    if (EffGrow = 0) and w.FAlignFill then EffGrow := 1;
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
    if not FChildren[i].FVisible then continue;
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
    if not FChildren[i].FVisible then continue;
    sz := FChildren[i].Measure(cv);
    if row then cmain := sz.X else cmain := sz.Y;
    eff := EffGrow(FChildren[i]);
    if (eff > 0) and (grows > 0) then
      cmain := cmain + extra * eff div grows;

    if FChildren[i].FAlignFill then begin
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

{ ---- TTextArea ---- }

const
  TextAreaPad = 4;   { inset of the text inside the viewport }

constructor TTextArea.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FEdit := TTextEdit.Create;
  FWrapW := 0;
  FLineH := 14;
  FDirty := True;
  FDragging := False;
  FCv := nil;
  AddLine(0, 0, True);   { a sentinel line, so FLines is never empty before the
                           first layout and a Home/End lookup cannot index past it }
end;

destructor TTextArea.Destroy;
begin
  FEdit.Free;
  inherited Destroy;
end;

function TTextArea.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TTextArea.AddLine(a, b: LongInt; hard: Boolean);
var
  n: LongInt;
begin
  n := Length(FLines);
  SetLength(FLines, n + 1);
  FLines[n].Start := a;
  FLines[n].Stop := b;
  FLines[n].Hard := hard;
end;

procedure TTextArea.Rewrap(cv: TCanvas; wrapW: LongInt);
var
  s: String;
  len, i, nl, lineStart, j, nb, lastBreak, w: LongInt;
begin
  SetLength(FLines, 0);
  s := FEdit.Text;
  len := Length(s);
  FWrapW := wrapW;
  FDirty := False;
  i := 0;
  repeat
    nl := i;
    while (nl < len) and (s[nl + 1] <> #10) do Inc(nl);   { end of the hard line }
    lineStart := i;
    lastBreak := -1;
    j := i;
    while j < nl do begin
      nb := j + 1;
      while (nb < nl) and Utf8Cont(Byte(s[nb + 1])) do Inc(nb);
      w := cv.TextWidth(System.Copy(s, lineStart + 1, nb - lineStart));
      if (w > wrapW) and (j > lineStart) then begin
        if lastBreak > lineStart then begin
          AddLine(lineStart, lastBreak, False);
          lineStart := lastBreak;
        end else begin
          AddLine(lineStart, j, False);
          lineStart := j;
        end;
        lastBreak := -1;
        j := lineStart;
        continue;
      end;
      if s[j + 1] = ' ' then lastBreak := nb;
      j := nb;
    end;
    AddLine(lineStart, nl, True);
    i := nl + 1;
  until nl >= len;
  if Length(FLines) = 0 then AddLine(0, 0, True);
end;

{ Rebuild the wrap and line height from the current text and bounds if they are
  stale. Needs a canvas to measure with; FCv is the last one seen, nil before the
  first layout, in which case this is a no-op and the sentinel line stands. Both
  the layout pass (ContentExtent) and an edit (Changed) call it, so the caret-line
  lookups never read a wrap from before the edit. }
procedure TTextArea.EnsureWrap;
var
  ww: LongInt;
begin
  if FCv = nil then exit;
  if FNoWrap then
    ww := 1000000               { break only at newlines }
  else begin
    ww := RectW(FBounds) - Gutter - 2 * TextAreaPad;
    if ww < 1 then ww := 1;
  end;
  if FDirty or (ww <> FWrapW) then Rewrap(FCv, ww);
  FLineH := FCv.TextHeight + 3;
  if FLineH < 8 then FLineH := 14;
end;

function TTextArea.ContentExtent(cv: TCanvas): LongInt;
begin
  FCv := cv;
  EnsureWrap;
  ContentExtent := Length(FLines) * FLineH + 2 * TextAreaPad;
end;

function TTextArea.ContentWidth(cv: TCanvas): LongInt;
var
  s: String;
  i, w, widest: LongInt;
begin
  { the widest visual line, for the horizontal bar an editor turns on. The lines
    are the current wrap (for a non-wrap editor, the hard lines). }
  s := FEdit.Text;
  widest := 0;
  for i := 0 to High(FLines) do begin
    w := cv.TextWidth(System.Copy(s, FLines[i].Start + 1,
                                  FLines[i].Stop - FLines[i].Start));
    if w > widest then widest := w;
  end;
  ContentWidth := widest + 2 * TextAreaPad;
end;

function TTextArea.LineOfCaret: LongInt;
var
  i, res: LongInt;
begin
  res := 0;
  for i := 0 to High(FLines) do
    if FLines[i].Start <= FEdit.Caret then res := i;
  LineOfCaret := res;
end;

function TTextArea.CaretXInLine(cv: TCanvas; lineIdx, off: LongInt): LongInt;
begin
  CaretXInLine := cv.TextWidth(System.Copy(FEdit.Text, FLines[lineIdx].Start + 1,
                                           off - FLines[lineIdx].Start));
end;

function TTextArea.OffsetInLine(cv: TCanvas; lineIdx, xpix: LongInt): LongInt;
var
  s: String;
  ln: TVisLine;
  k, best, bestd, d, w: LongInt;
begin
  s := FEdit.Text;
  ln := FLines[lineIdx];
  best := ln.Start;
  bestd := MaxLongint;
  k := ln.Start;
  while True do begin
    w := cv.TextWidth(System.Copy(s, ln.Start + 1, k - ln.Start));
    d := Abs(w - xpix);
    if d < bestd then begin bestd := d; best := k; end;
    if k >= ln.Stop then break;
    Inc(k);
    while (k < ln.Stop) and Utf8Cont(Byte(s[k + 1])) do Inc(k);
  end;
  OffsetInLine := best;
end;

procedure TTextArea.VerticalMove(delta: LongInt; extend: Boolean);
var
  li, x, target: LongInt;
begin
  if FCv = nil then exit;
  li := LineOfCaret;
  x := CaretXInLine(FCv, li, FEdit.Caret);
  target := li + delta;
  if target < 0 then target := 0;
  if target > High(FLines) then target := High(FLines);
  FEdit.SetCaret(OffsetInLine(FCv, target, x), extend);
end;

procedure TTextArea.EnsureCaretVisibleV;
var
  li, lineTop, vpH: LongInt;
begin
  li := LineOfCaret;
  lineTop := TextAreaPad + li * FLineH;
  vpH := RectH(AbsRect) - HeaderExtent;
  if FHScroll then vpH := vpH - Gutter;   { leave room for the horizontal bar }
  if lineTop < FScrollY then
    ScrollTo(lineTop)
  else if lineTop + FLineH > FScrollY + vpH then
    ScrollTo(lineTop + FLineH - vpH);
end;

procedure TTextArea.EnsureCaretVisibleH;
var
  li, cx, vpW, margin: LongInt;
begin
  if (not FHScroll) or (FCv = nil) then exit;
  li := LineOfCaret;
  cx := TextAreaPad + CaretXInLine(FCv, li, FEdit.Caret);
  vpW := RectW(AbsRect) - Gutter;
  margin := 8;    { keep a little room past the caret so the next glyph shows }
  if cx - margin < FScrollX then
    ScrollToX(cx - margin)
  else if cx + margin > FScrollX + vpW then
    ScrollToX(cx + margin - vpW);
end;

procedure TTextArea.Changed;
begin
  FDirty := True;
  EnsureWrap;   { rebuild the wrap now, so the caret-visibility scroll below and
                  the next LineOfCaret use lines from after this edit, not before }
  EnsureCaretVisibleV;
  EnsureCaretVisibleH;
  if Assigned(OnChange) then OnChange(Self);
end;

procedure TTextArea.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TTextArea.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  s: String;
  i, textLeft, lineY, th, a, b, segA, segB, xA, xB, caretLine, cx: LongInt;
  foc: Boolean;

  { draw one line's text, split into segments by style run }
  procedure DrawStyledLine(lstart, lstop, ly: LongInt);
  var
    k, nb, segStart, segX, w: LongInt;
    cur, st: TRichStyle;

    procedure Flush(upto: LongInt);
    var
      seg: String;
      fg: TColor;
      sw, baseY: LongInt;
    begin
      if upto <= segStart then exit;
      seg := System.Copy(s, segStart + 1, upto - segStart);
      sw := cv.TextWidth(seg);
      baseY := ly + 1;
      if cur.Bg <> 0 then cv.FillRect(Rect(textLeft + segX, ly, textLeft + segX + sw, ly + FLineH), cur.Bg);
      fg := cur.Fg;
      if fg = 0 then fg := clBlack;
      cv.DrawText(textLeft + segX, baseY, seg, fg);
      if cur.Bold then cv.DrawText(textLeft + segX + 1, baseY, seg, fg);   { faux bold }
      if cur.Underline then cv.HLine(textLeft + segX, textLeft + segX + sw - 1, baseY + th, fg);
      if cur.Strike then cv.HLine(textLeft + segX, textLeft + segX + sw - 1, baseY + th div 2, fg);
      segX := segX + sw;
    end;

  begin
    segStart := lstart;
    segX := 0;
    cur := FEdit.StyleAt(lstart);
    k := lstart;
    while k < lstop do begin
      nb := k + 1;
      while (nb < lstop) and Utf8Cont(Byte(s[nb + 1])) do Inc(nb);
      st := FEdit.StyleAt(k);
      if not RichStyleEq(st, cur) then begin
        Flush(k);
        segStart := k;
        cur := st;
      end;
      k := nb;
    end;
    Flush(lstop);
  end;

begin
  s := FEdit.Text;
  textLeft := vp.Left + TextAreaPad - FScrollX;   { pan horizontally when enabled }
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  foc := FEnabled and IsFocused;
  caretLine := LineOfCaret;
  if FEdit.HasSelection then FEdit.SelectionRange(a, b) else begin a := 0; b := 0; end;
  for i := 0 to High(FLines) do begin
    lineY := vp.Top + TextAreaPad - FScrollY + i * FLineH;
    if lineY + FLineH < vp.Top then continue;
    if lineY > vp.Bottom then break;
    { the styled line text }
    DrawStyledLine(FLines[i].Start, FLines[i].Stop, lineY);
    { the selection inverts over the top }
    if FEdit.HasSelection then begin
      segA := a; if segA < FLines[i].Start then segA := FLines[i].Start;
      segB := b; if segB > FLines[i].Stop then segB := FLines[i].Stop;
      if segA < segB then begin
        xA := cv.TextWidth(System.Copy(s, FLines[i].Start + 1, segA - FLines[i].Start));
        xB := cv.TextWidth(System.Copy(s, FLines[i].Start + 1, segB - FLines[i].Start));
        cv.FillRect(Rect(textLeft + xA, lineY, textLeft + xB, lineY + FLineH), clBlack);
        cv.DrawText(textLeft + xA, lineY + 1, System.Copy(s, segA + 1, segB - segA), clWhite);
      end;
    end;
    { caret }
    if foc and (not FEdit.HasSelection) and (i = caretLine) then begin
      cx := textLeft + CaretXInLine(cv, i, FEdit.Caret);
      cv.VLine(cx, lineY, lineY + FLineH - 2, clBlack);
    end;
  end;
end;

function TTextArea.Text: String;
begin
  Text := FEdit.Text;
end;

procedure TTextArea.SetText(const s: String);
begin
  FEdit.SetText(s);
  FDirty := True;
  ScrollTo(0);
  if Assigned(OnChange) then OnChange(Self);
end;

procedure TTextArea.OnMouseDown(var e: TUIEvent);
var
  ar: TRect;
  li, x: LongInt;
begin
  if (not FEnabled) or (FCv = nil) then exit;
  ar := AbsRect;
  li := (e.Pos.Y - ar.Top - TextAreaPad + FScrollY) div FLineH;
  if li < 0 then li := 0;
  if li > High(FLines) then li := High(FLines);
  x := e.Pos.X - (ar.Left + TextAreaPad) + FScrollX;
  FEdit.SetCaret(OffsetInLine(FCv, li, x), e.Shift);
  FDragging := True;
end;

procedure TTextArea.OnMouseMove(var e: TUIEvent);
var
  ar: TRect;
  li, x: LongInt;
begin
  if (not FDragging) or (FCv = nil) then exit;
  ar := AbsRect;
  li := (e.Pos.Y - ar.Top - TextAreaPad + FScrollY) div FLineH;
  if li < 0 then li := 0;
  if li > High(FLines) then li := High(FLines);
  x := e.Pos.X - (ar.Left + TextAreaPad) + FScrollX;
  FEdit.SetCaret(OffsetInLine(FCv, li, x), True);
end;

procedure TTextArea.OnMouseUp(var e: TUIEvent);
begin
  FDragging := False;
end;

procedure TTextArea.OnKeyDown(var e: TUIEvent);
var
  ext, ctrl: Boolean;
begin
  if not FEnabled then exit;
  ext := e.Shift;
  ctrl := e.Ctrl;
  EnsureWrap;   { Home/End and the vertical move read FLines; keep it current }
  case e.Key of
    UIKeyArrowLeft:  if ctrl then FEdit.MoveWordLeft(ext) else FEdit.MoveLeft(ext);
    UIKeyArrowRight: if ctrl then FEdit.MoveWordRight(ext) else FEdit.MoveRight(ext);
    UIKeyArrowUp:    VerticalMove(-1, ext);
    UIKeyArrowDown:  VerticalMove(1, ext);
    UIKeyHome:       FEdit.SetCaret(FLines[LineOfCaret].Start, ext);
    UIKeyEnd:        FEdit.SetCaret(FLines[LineOfCaret].Stop, ext);
    UIKeyBackspace:  begin FEdit.DeleteBack; Changed; end;
    UIKeyDelete:     begin FEdit.DeleteForward; Changed; end;
    UIKeyReturn:     begin FEdit.Insert(#10); Changed; end;
    UIKeyA: if ctrl then FEdit.SelectAll else exit;
    UIKeyC: if ctrl then FEdit.Copy else exit;
    UIKeyX: if ctrl then begin FEdit.Cut; Changed; end else exit;
    UIKeyV: if ctrl then begin FEdit.Paste; Changed; end else exit;
    UIKeyZ: if ctrl then begin FEdit.Undo; Changed; end else exit;
    UIKeyY: if ctrl then begin FEdit.Redo; Changed; end else exit;
  else
    exit;
  end;
  EnsureCaretVisibleV;    { a plain caret move: keep it in view }
  EnsureCaretVisibleH;
  e.Handled := True;
end;

procedure TTextArea.OnTextInput(var e: TUIEvent);
begin
  if not FEnabled then exit;
  if e.Text = '' then exit;
  if (Length(e.Text) = 1) and (Ord(e.Text[1]) < 32) then exit;
  FEdit.Insert(e.Text);
  Changed;
  e.Handled := True;
end;

function TTextArea.VisLineCount: LongInt;
begin
  VisLineCount := Length(FLines);
end;

function TTextArea.VisLineText(i: LongInt): String;
begin
  if (i < 0) or (i > High(FLines)) then exit('');
  VisLineText := System.Copy(FEdit.Text, FLines[i].Start + 1, FLines[i].Stop - FLines[i].Start);
end;

{ ---- TEditor ---- }

constructor TEditor.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FNoWrap := True;
  FHScroll := True;   { long lines run off the right, so offer a horizontal bar }
end;

function TEditor.LineCount: LongInt;
var
  s: String;
  i, n: LongInt;
begin
  s := FEdit.Text;
  n := 1;
  for i := 1 to Length(s) do
    if s[i] = #10 then Inc(n);
  LineCount := n;
end;

function TEditor.LineText(i: LongInt): String;
var
  s: String;
  k, start, len: LongInt;
begin
  LineText := '';
  s := FEdit.Text;
  len := Length(s);
  k := 0;
  start := 0;
  while (start < len) and (k < i) do begin
    if s[start + 1] = #10 then Inc(k);
    Inc(start);
  end;
  if k < i then exit;              { fewer lines than i }
  k := start;
  while (k < len) and (s[k + 1] <> #10) do Inc(k);
  LineText := System.Copy(s, start + 1, k - start);
end;

function TEditor.CaretLine: LongInt;
var
  s: String;
  i, n: LongInt;
begin
  s := FEdit.Text;
  n := 0;
  for i := 1 to FEdit.Caret do
    if (i <= Length(s)) and (s[i] = #10) then Inc(n);
  CaretLine := n;
end;

function TEditor.CaretCol: LongInt;
var
  s: String;
  i, lineStart: LongInt;
begin
  s := FEdit.Text;
  lineStart := 0;
  for i := 1 to FEdit.Caret do
    if (i <= Length(s)) and (s[i] = #10) then lineStart := i;
  CaretCol := FEdit.Caret - lineStart;
end;

procedure TEditor.GotoLineCol(line, col: LongInt);
var
  s: String;
  i, len, k, lineStart, lineLen: LongInt;
begin
  s := FEdit.Text;
  len := Length(s);
  k := 0;
  lineStart := 0;
  i := 0;
  while (i < len) and (k < line) do begin
    if s[i + 1] = #10 then begin Inc(k); lineStart := i + 1; end;
    Inc(i);
  end;
  { length of this line }
  lineLen := 0;
  while (lineStart + lineLen < len) and (s[lineStart + lineLen + 1] <> #10) do
    Inc(lineLen);
  if col < 0 then col := 0;
  if col > lineLen then col := lineLen;
  FEdit.SetCaret(lineStart + col, False);
  FDirty := True;
end;

procedure TEditor.ApplyStyles(const runs: array of TStyleRun);
var
  i: LongInt;
begin
  FEdit.ClearStyles;
  for i := 0 to High(runs) do
    FEdit.AddStyle(runs[i].A, runs[i].B, runs[i].Style);
end;

procedure TEditor.ClearStyles;
begin
  FEdit.ClearStyles;
end;

{ ---- TList ---- }

const
  ListPad = 2;   { inset of the rows inside the viewport }

constructor TList.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FSelected := -1;
  FRowH := 16;
end;

procedure TList.AddItem(const s: String);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := s;
  if FSelected < 0 then FSelected := 0;
end;

procedure TList.Clear;
begin
  SetLength(FItems, 0);
  FSelected := -1;
end;

function TList.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TList.ItemText(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemText := FItems[i] else ItemText := '';
end;

function TList.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

function TList.ContentExtent(cv: TCanvas): LongInt;
begin
  FRowH := cv.TextHeight + 4;
  if FRowH < 8 then FRowH := 16;
  ContentExtent := Length(FItems) * FRowH + 2 * ListPad;
end;

procedure TList.EnsureSelectedVisible;
var
  rowTop, vpH: LongInt;
begin
  if FSelected < 0 then exit;
  rowTop := ListPad + FSelected * FRowH;
  vpH := RectH(AbsRect);
  if rowTop < FScrollY then ScrollTo(rowTop)
  else if rowTop + FRowH > FScrollY + vpH then ScrollTo(rowTop + FRowH - vpH);
end;

procedure TList.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FItems) then v := High(FItems);
  if v <> FSelected then begin
    FSelected := v;
    EnsureSelectedVisible;
    if Assigned(OnSelect) then OnSelect(Self);
  end;
end;

procedure TList.Deselect;
begin
  FSelected := -1;
end;

procedure TList.Activate;
begin
  if (FSelected >= 0) and Assigned(OnActivate) then OnActivate(Self);
end;

procedure TList.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TList.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  i, rowY, th, textLeft: LongInt;
begin
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  textLeft := vp.Left + ListPad + 2;
  for i := 0 to High(FItems) do begin
    rowY := vp.Top + ListPad - FScrollY + i * FRowH;
    if rowY + FRowH < vp.Top then continue;
    if rowY > vp.Bottom then break;
    if i = FSelected then begin
      cv.FillRect(Rect(vp.Left, rowY, vp.Right, rowY + FRowH), clBlack);
      cv.DrawText(textLeft, rowY + (FRowH - th) div 2, FItems[i], clWhite);
    end else
      cv.DrawText(textLeft, rowY + (FRowH - th) div 2, FItems[i], clBlack);
  end;
end;

procedure TList.OnMouseDown(var e: TUIEvent);
var
  row: LongInt;
begin
  if not FEnabled then exit;
  row := (e.Pos.Y - AbsRect.Top - ListPad + FScrollY) div FRowH;
  if (row < 0) or (row > High(FItems)) then exit;
  if row = FSelected then Activate
  else SetSelected(row);
end;

procedure TList.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowUp:   begin SetSelected(FSelected - 1); e.Handled := True; end;
    UIKeyArrowDown: begin SetSelected(FSelected + 1); e.Handled := True; end;
    UIKeyReturn:    begin Activate; e.Handled := True; end;
  end;
end;

{ ---- TTable ---- }

const
  TablePad = 4;   { cell text inset }

constructor TTable.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FRowH := 16;
  FHeaderH := 20;
  FSelId := -1;
  FNextId := 1;
  FSortCol := -1;
  FSortAsc := True;
  FLastW := -1;
end;

function TTable.AddColumn(const aTitle: String; aWidth: LongInt; aGrow: LongInt;
  aAlign: TColAlign; aNumeric: Boolean): LongInt;
begin
  SetLength(FCols, Length(FCols) + 1);
  with FCols[High(FCols)] do begin
    Title := aTitle; Width := aWidth; Grow := aGrow;
    Align := aAlign; Numeric := aNumeric;
  end;
  FLastW := -1;    { force a recompute of the edges }
  AddColumn := High(FCols);
end;

function TTable.AddRow(const cells: array of String): LongInt;
var
  i, n: LongInt;
begin
  n := Length(FRows);
  SetLength(FRows, n + 1);
  SetLength(FRows[n].Cells, Length(cells));
  for i := 0 to High(cells) do FRows[n].Cells[i] := cells[i];
  FRows[n].Id := FNextId;
  FRows[n].Tag := FNextId;
  Inc(FNextId);
  if FSelId < 0 then FSelId := FRows[n].Id;
  AddRow := FRows[n].Id;
end;

procedure TTable.Clear;
begin
  SetLength(FRows, 0);
  FSelId := -1;
end;

function TTable.RowCount: LongInt;
begin
  RowCount := Length(FRows);
end;

function TTable.ColumnCount: LongInt;
begin
  ColumnCount := Length(FCols);
end;

function TTable.CellAt(row, col: LongInt): String;
begin
  CellAt := '';
  if (row < 0) or (row > High(FRows)) then exit;
  if (col < 0) or (col > High(FRows[row].Cells)) then exit;
  CellAt := FRows[row].Cells[col];
end;

function TTable.RowId(row: LongInt): LongInt;
begin
  if (row >= 0) and (row <= High(FRows)) then RowId := FRows[row].Id
  else RowId := -1;
end;

procedure TTable.SetRowTag(id, tag: LongInt);
var
  i: LongInt;
begin
  for i := 0 to High(FRows) do
    if FRows[i].Id = id then begin FRows[i].Tag := tag; exit; end;
end;

function TTable.RowTag(id: LongInt): LongInt;
var
  i: LongInt;
begin
  RowTag := 0;
  for i := 0 to High(FRows) do
    if FRows[i].Id = id then exit(FRows[i].Tag);
end;

function TTable.SelIndex: LongInt;
var
  i: LongInt;
begin
  SelIndex := -1;
  if FSelId < 0 then exit;
  for i := 0 to High(FRows) do
    if FRows[i].Id = FSelId then exit(i);
end;

procedure TTable.ComputeCols(w: LongInt);
var
  c, totFixed, totGrow, extra, give, x: LongInt;
begin
  SetLength(FColX, Length(FCols) + 1);
  totFixed := 0; totGrow := 0;
  for c := 0 to High(FCols) do begin
    Inc(totFixed, FCols[c].Width);
    Inc(totGrow, FCols[c].Grow);
  end;
  extra := w - totFixed;
  if extra < 0 then extra := 0;
  x := 0;
  FColX[0] := 0;
  for c := 0 to High(FCols) do begin
    give := 0;
    if (totGrow > 0) and (FCols[c].Grow > 0) then
      give := (extra * FCols[c].Grow) div totGrow;
    Inc(x, FCols[c].Width + give);
    FColX[c + 1] := x;
  end;
  { let the last column take any rounding slack so the edges reach w }
  if (Length(FCols) > 0) and (totGrow > 0) and (FColX[High(FColX)] < w) then
    FColX[High(FColX)] := w;
  FLastW := w;
end;

function TTable.ContentExtent(cv: TCanvas): LongInt;
begin
  FRowH := cv.TextHeight + 4;
  if FRowH < 8 then FRowH := 16;
  ContentExtent := Length(FRows) * FRowH;
end;

procedure TTable.LayoutContent(const vp: TRect; cv: TCanvas);
begin
  ComputeCols(RectW(vp));
end;

function TTable.HeaderExtent: LongInt;
begin
  HeaderExtent := FHeaderH;
end;

function TTable.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TTable.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TTable.PaintHeader(cv: TCanvas; theme: TTheme; const hr: TRect);
var
  c: LongInt;
  cell: TRect;
begin
  if Length(FColX) <> Length(FCols) + 1 then ComputeCols(RectW(hr));
  for c := 0 to High(FCols) do begin
    cell := Rect(hr.Left + FColX[c], hr.Top, hr.Left + FColX[c + 1], hr.Bottom);
    theme.DrawHeaderCell(cv, cell, FCols[c].Title, c = FSortCol, FSortAsc);
  end;
end;

procedure TTable.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  i, c, rowY, th, cellL, cellR, tx, tw: LongInt;
  sel: LongInt;
  txt: String;
  ink: TColor;
begin
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  sel := SelIndex;
  for i := 0 to High(FRows) do begin
    rowY := vp.Top - FScrollY + i * FRowH;
    if rowY + FRowH < vp.Top then continue;
    if rowY > vp.Bottom then break;
    if i = sel then begin
      cv.FillRect(Rect(vp.Left, rowY, vp.Right, rowY + FRowH), clBlack);
      ink := clWhite;
    end else
      ink := clBlack;
    for c := 0 to High(FCols) do begin
      if c > High(FRows[i].Cells) then break;
      txt := FRows[i].Cells[c];
      cellL := vp.Left + FColX[c];
      cellR := vp.Left + FColX[c + 1];
      tw := cv.TextWidth(txt);
      case FCols[c].Align of
        caRight:  tx := cellR - TablePad - tw;
        caCenter: tx := cellL + (cellR - cellL - tw) div 2;
      else
        tx := cellL + TablePad;
      end;
      cv.DrawText(tx, rowY + (FRowH - th) div 2, txt, ink);
    end;
  end;
end;

procedure TTable.EnsureSelectedVisible;
var
  idx, rowTop, bodyH: LongInt;
begin
  idx := SelIndex;
  if idx < 0 then exit;
  rowTop := idx * FRowH;
  bodyH := RectH(AbsRect) - FHeaderH;
  if rowTop < FScrollY then ScrollTo(rowTop)
  else if rowTop + FRowH > FScrollY + bodyH then ScrollTo(rowTop + FRowH - bodyH);
end;

procedure TTable.SelectId(id: LongInt);
begin
  if id <> FSelId then begin
    FSelId := id;
    EnsureSelectedVisible;
    if Assigned(OnSelect) then OnSelect(Self);
  end;
end;

procedure TTable.Activate;
begin
  if (FSelId >= 0) and Assigned(OnActivate) then OnActivate(Self);
end;

procedure TTable.SortBy(col: LongInt);
var
  i, j: LongInt;
  key: TTableRow;

  function Less(const a, b: TTableRow): Boolean;
  var
    sa, sb: String;
    na, nb: Double;
    cmp: LongInt;
  begin
    sa := ''; sb := '';
    if col <= High(a.Cells) then sa := a.Cells[col];
    if col <= High(b.Cells) then sb := b.Cells[col];
    if FCols[col].Numeric then begin
      na := StrToFloatDef(sa, 0);
      nb := StrToFloatDef(sb, 0);
      if na < nb then cmp := -1 else if na > nb then cmp := 1 else cmp := 0;
    end else
      cmp := CompareText(sa, sb);
    if FSortAsc then Less := cmp < 0 else Less := cmp > 0;
  end;

begin
  if (col < 0) or (col > High(FCols)) then exit;
  if col = FSortCol then FSortAsc := not FSortAsc
  else begin FSortCol := col; FSortAsc := True; end;
  { insertion sort: stable, so equal keys keep their prior order }
  for i := 1 to High(FRows) do begin
    key := FRows[i];
    j := i - 1;
    while (j >= 0) and Less(key, FRows[j]) do begin
      FRows[j + 1] := FRows[j];
      Dec(j);
    end;
    FRows[j + 1] := key;
  end;
end;

procedure TTable.OnMouseDown(var e: TUIEvent);
var
  ar: TRect;
  localX, c, row: LongInt;
begin
  if not FEnabled then exit;
  ar := AbsRect;
  if e.Pos.Y < ar.Top + FHeaderH then begin
    { a header click sorts by the column under the pointer }
    localX := e.Pos.X - ar.Left;
    for c := 0 to High(FCols) do
      if (localX >= FColX[c]) and (localX < FColX[c + 1]) then begin
        SortBy(c);
        EnsureSelectedVisible;
        exit;
      end;
    exit;
  end;
  row := (e.Pos.Y - (ar.Top + FHeaderH) + FScrollY) div FRowH;
  if (row < 0) or (row > High(FRows)) then exit;
  if row = SelIndex then Activate
  else SelectId(FRows[row].Id);
end;

procedure TTable.OnKeyDown(var e: TUIEvent);
var
  idx: LongInt;
begin
  if not FEnabled then exit;
  idx := SelIndex;
  case e.Key of
    UIKeyArrowUp:
      begin
        if idx > 0 then SelectId(FRows[idx - 1].Id);
        e.Handled := True;
      end;
    UIKeyArrowDown:
      begin
        if (idx >= 0) and (idx < High(FRows)) then SelectId(FRows[idx + 1].Id);
        e.Handled := True;
      end;
    UIKeyReturn:
      begin Activate; e.Handled := True; end;
  end;
end;

{ ---- TTreeNode ---- }

destructor TTreeNode.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FChildren) do FChildren[i].Free;
  inherited Destroy;
end;

function TTreeNode.AddChild(const ACaption: String): TTreeNode;
var
  n: TTreeNode;
begin
  n := TTreeNode.Create;
  n.Caption := ACaption;
  n.FParent := Self;
  SetLength(FChildren, Length(FChildren) + 1);
  FChildren[High(FChildren)] := n;
  AddChild := n;
end;

function TTreeNode.ChildCount: LongInt;
begin
  ChildCount := Length(FChildren);
end;

function TTreeNode.Child(i: LongInt): TTreeNode;
begin
  Child := FChildren[i];
end;

function TTreeNode.HasChildren: Boolean;
begin
  HasChildren := Length(FChildren) > 0;
end;

{ ---- TTree ---- }

const
  TreePad = 2;   { inset of the rows inside the viewport }

constructor TTree.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FRoot := TTreeNode.Create;
  FRoot.Expanded := True;
  FRowH := 16;
  FIndent := 16;
  FTwistW := 14;
  FSelNode := nil;
end;

destructor TTree.Destroy;
begin
  FRoot.Free;
  inherited Destroy;
end;

procedure TTree.Clear;
begin
  FRoot.Free;
  FRoot := TTreeNode.Create;
  FRoot.Expanded := True;
  FSelNode := nil;
  SetLength(FFlatNodes, 0);
  SetLength(FDepth, 0);
end;

procedure TTree.AddSubtree(n: TTreeNode; depth: LongInt);
var
  i: LongInt;
begin
  SetLength(FFlatNodes, Length(FFlatNodes) + 1);
  SetLength(FDepth, Length(FDepth) + 1);
  FFlatNodes[High(FFlatNodes)] := n;
  FDepth[High(FDepth)] := depth;
  if n.Expanded then
    for i := 0 to n.ChildCount - 1 do AddSubtree(n.Child(i), depth + 1);
end;

procedure TTree.Flatten;
var
  i: LongInt;
begin
  SetLength(FFlatNodes, 0);
  SetLength(FDepth, 0);
  for i := 0 to FRoot.ChildCount - 1 do AddSubtree(FRoot.Child(i), 0);
  if (FSelNode = nil) and (Length(FFlatNodes) > 0) then FSelNode := FFlatNodes[0];
end;

procedure TTree.Refresh;
begin
  Flatten;
end;

function TTree.VisibleCount: LongInt;
begin
  VisibleCount := Length(FFlatNodes);
end;

function TTree.SelIndex: LongInt;
var
  i: LongInt;
begin
  SelIndex := -1;
  if FSelNode = nil then exit;
  for i := 0 to High(FFlatNodes) do
    if FFlatNodes[i] = FSelNode then exit(i);
end;

function TTree.ContentExtent(cv: TCanvas): LongInt;
begin
  Flatten;
  FRowH := cv.TextHeight + 4;
  if FRowH < 8 then FRowH := 16;
  ContentExtent := Length(FFlatNodes) * FRowH + 2 * TreePad;
end;

function TTree.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TTree.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TTree.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  i, rowY, th, x, textLeft: LongInt;
  sel: LongInt;
  n: TTreeNode;
  ink: TColor;
begin
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  sel := SelIndex;
  for i := 0 to High(FFlatNodes) do begin
    rowY := vp.Top + TreePad - FScrollY + i * FRowH;
    if rowY + FRowH < vp.Top then continue;
    if rowY > vp.Bottom then break;
    n := FFlatNodes[i];
    x := vp.Left + TreePad + FDepth[i] * FIndent;
    textLeft := x + FTwistW + 2;
    if i = sel then begin
      cv.FillRect(Rect(vp.Left, rowY, vp.Right, rowY + FRowH), clBlack);
      ink := clWhite;
    end else
      ink := clBlack;
    if n.HasChildren then
      theme.DrawTwisty(cv, Rect(x, rowY, x + FTwistW, rowY + FRowH), n.Expanded, ink);
    cv.DrawText(textLeft, rowY + (FRowH - th) div 2, n.Caption, ink);
  end;
end;

procedure TTree.EnsureSelectedVisible;
var
  idx, rowTop, vpH: LongInt;
begin
  idx := SelIndex;
  if idx < 0 then exit;
  rowTop := TreePad + idx * FRowH;
  vpH := RectH(AbsRect);
  if rowTop < FScrollY then ScrollTo(rowTop)
  else if rowTop + FRowH > FScrollY + vpH then ScrollTo(rowTop + FRowH - vpH);
end;

procedure TTree.SelectNode(n: TTreeNode);
begin
  if n <> FSelNode then begin
    FSelNode := n;
    EnsureSelectedVisible;
    if Assigned(OnSelect) then OnSelect(Self);
  end;
end;

procedure TTree.Activate;
begin
  if (FSelNode <> nil) and Assigned(OnActivate) then OnActivate(Self);
end;

procedure TTree.Toggle(n: TTreeNode);
begin
  if not n.HasChildren then exit;
  n.Expanded := not n.Expanded;
  Flatten;
end;

procedure TTree.OnMouseDown(var e: TUIEvent);
var
  row, x, localX: LongInt;
  n: TTreeNode;
begin
  if not FEnabled then exit;
  row := (e.Pos.Y - AbsRect.Top - TreePad + FScrollY) div FRowH;
  if (row < 0) or (row > High(FFlatNodes)) then exit;
  n := FFlatNodes[row];
  x := TreePad + FDepth[row] * FIndent;
  localX := e.Pos.X - AbsRect.Left;
  if n.HasChildren and (localX >= x) and (localX < x + FTwistW) then begin
    Toggle(n);
    exit;
  end;
  if n = FSelNode then Activate
  else SelectNode(n);
end;

procedure TTree.OnKeyDown(var e: TUIEvent);
var
  idx: LongInt;
  n: TTreeNode;
begin
  if not FEnabled then exit;
  idx := SelIndex;
  if idx < 0 then exit;
  n := FFlatNodes[idx];
  case e.Key of
    UIKeyArrowUp:
      begin
        if idx > 0 then SelectNode(FFlatNodes[idx - 1]);
        e.Handled := True;
      end;
    UIKeyArrowDown:
      begin
        if idx < High(FFlatNodes) then SelectNode(FFlatNodes[idx + 1]);
        e.Handled := True;
      end;
    UIKeyArrowRight:
      begin
        if n.HasChildren and (not n.Expanded) then Toggle(n)
        else if n.HasChildren and (idx < High(FFlatNodes)) then
          SelectNode(FFlatNodes[idx + 1]);
        e.Handled := True;
      end;
    UIKeyArrowLeft:
      begin
        if n.HasChildren and n.Expanded then Toggle(n)
        else if (n.Parent <> nil) and (n.Parent <> FRoot) then
          SelectNode(n.Parent);
        e.Handled := True;
      end;
    UIKeyReturn:
      begin Activate; e.Handled := True; end;
  end;
end;

{ ---- TIconView ---- }

constructor TIconView.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FScale := 2;
  FTileW := 78;
  FTileH := 58;
  FCols := 1;
  FAnchor := -1;
  FLastIdx := -1;
  FRenaming := False;
  FEdit := TTextField.Create(nil, ATheme, 0, 0, FTileW, 20);
end;

destructor TIconView.Destroy;
begin
  FEdit.Free;
  inherited Destroy;
end;

function TIconView.AddItem(const name: String; const g: TIconGlyph; tag: LongInt): LongInt;
var
  n: LongInt;
begin
  n := Length(FItems);
  SetLength(FItems, n + 1);
  FItems[n].Name := name;
  FItems[n].Glyph := g;
  FItems[n].Tag := tag;
  FItems[n].Selected := False;
  AddItem := n;
end;

procedure TIconView.Clear;
begin
  SetLength(FItems, 0);
  FAnchor := -1;
  FLastIdx := -1;
  CancelRename;
end;

function TIconView.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TIconView.ItemName(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemName := FItems[i].Name else ItemName := '';
end;

function TIconView.ItemTag(i: LongInt): LongInt;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemTag := FItems[i].Tag else ItemTag := 0;
end;

function TIconView.IsSelected(i: LongInt): Boolean;
begin
  IsSelected := (i >= 0) and (i <= High(FItems)) and FItems[i].Selected;
end;

function TIconView.SelectedIndex: LongInt;
var
  i: LongInt;
begin
  SelectedIndex := -1;
  for i := 0 to High(FItems) do
    if FItems[i].Selected then exit(i);
end;

function TIconView.ColsFor(w: LongInt): LongInt;
begin
  ColsFor := w div FTileW;
  if ColsFor < 1 then ColsFor := 1;
end;

function TIconView.TileRect(i: LongInt): TRect;
var
  col, row: LongInt;
begin
  col := i mod FCols;
  row := i div FCols;
  TileRect := Rect(col * FTileW, row * FTileH,
                   col * FTileW + FTileW, row * FTileH + FTileH);
end;

function TIconView.IndexAt(cx, cy: LongInt): LongInt;
var
  col, row, i: LongInt;
begin
  IndexAt := -1;
  if (cx < 0) or (cy < 0) then exit;
  col := cx div FTileW;
  if col >= FCols then exit;
  row := cy div FTileH;
  i := row * FCols + col;
  if (i >= 0) and (i <= High(FItems)) then IndexAt := i;
end;

procedure TIconView.SelectOnly(i: LongInt);
var
  k: LongInt;
begin
  for k := 0 to High(FItems) do FItems[k].Selected := k = i;
  FAnchor := i;
  if Assigned(OnSelect) then OnSelect(Self);
end;

procedure TIconView.SelectIndex(i: LongInt);
begin
  SelectOnly(i);
end;

procedure TIconView.BandSelect;
var
  i: LongInt;
  band, ov: TRect;
begin
  band := Rect(FBandA.X, FBandA.Y, FBandB.X, FBandB.Y);
  if band.Right < band.Left then begin i := band.Left; band.Left := band.Right; band.Right := i; end;
  if band.Bottom < band.Top then begin i := band.Top; band.Top := band.Bottom; band.Bottom := i; end;
  for i := 0 to High(FItems) do begin
    ov := IntersectRect(TileRect(i), band);
    FItems[i].Selected := (RectW(ov) > 0) and (RectH(ov) > 0);
  end;
  if Assigned(OnSelect) then OnSelect(Self);
end;

procedure TIconView.Activate;
begin
  if (SelectedIndex >= 0) and Assigned(OnActivate) then OnActivate(Self);
end;

function TIconView.ContentExtent(cv: TCanvas): LongInt;
var
  rows: LongInt;
begin
  FCols := ColsFor(RectW(FBounds) - Gutter);
  if Length(FItems) = 0 then exit(0);
  rows := (Length(FItems) + FCols - 1) div FCols;
  ContentExtent := rows * FTileH;
end;

procedure TIconView.LayoutContent(const vp: TRect; cv: TCanvas);
begin
  FCols := ColsFor(RectW(vp));
end;

function TIconView.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TIconView.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TIconView.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  i, sx, sy, th, labelY: LongInt;
  tr, band: TRect;
begin
  for i := 0 to High(FItems) do begin
    tr := TileRect(i);
    sy := vp.Top + tr.Top - FScrollY;
    if sy + FTileH < vp.Top then continue;
    if sy > vp.Bottom then break;
    sx := vp.Left + tr.Left;
    if FRenaming and (i = FRenameIx) then
      { draw the icon but leave the label to the editor below }
      theme.DrawIcon(cv, sx + (FTileW - FItems[i].Glyph.W * FScale) div 2, sy + 4,
                     FItems[i].Glyph, FScale, FItems[i].Selected)
    else
      theme.DrawTile(cv, Rect(sx, sy, sx + FTileW, sy + FTileH),
                     FItems[i].Name, FItems[i].Glyph, FScale, FItems[i].Selected);
  end;
  if FBanding then begin
    band := Rect(vp.Left + FBandA.X, vp.Top + FBandA.Y - FScrollY,
                 vp.Left + FBandB.X, vp.Top + FBandB.Y - FScrollY);
    cv.FrameRect(band, clBlack);
  end;
  if FRenaming then begin
    tr := TileRect(FRenameIx);
    th := cv.TextHeight;
    if th <= 0 then th := 12;
    sx := vp.Left + tr.Left;
    labelY := vp.Top + tr.Top - FScrollY + 4 + FScale * FItems[FRenameIx].Glyph.H + 1;
    FEdit.SetBounds(sx + 4, labelY - 3, sx + FTileW - 4, labelY - 3 + th + 6);
    FEdit.ForceFocus := True;
    FEdit.Paint(cv, theme);
  end;
end;

procedure TIconView.BeginRename(i: LongInt);
begin
  if (i < 0) or (i > High(FItems)) then exit;
  FRenaming := True;
  FRenameIx := i;
  FEdit.SetText(FItems[i].Name);
  FEdit.Edit.SelectAll;
end;

function TIconView.Renaming: Boolean;
begin
  Renaming := FRenaming;
end;

procedure TIconView.CommitRename;
begin
  if not FRenaming then exit;
  FItems[FRenameIx].Name := FEdit.Text;
  FRenaming := False;
  FEdit.ForceFocus := False;
  if Assigned(OnRename) then OnRename(Self);
end;

procedure TIconView.CancelRename;
begin
  FRenaming := False;
  FEdit.ForceFocus := False;
end;

procedure TIconView.OnMouseDown(var e: TUIEvent);
var
  cx, cy, idx: LongInt;
  now_: TDateTime;
begin
  if not FEnabled then exit;
  if FRenaming then begin
    if PtInRect(FEdit.AbsRect, e.Pos) then begin
      FEdit.OnMouseDown(e);
      exit;
    end;
    CommitRename;
  end;
  cx := e.Pos.X - AbsRect.Left;
  cy := e.Pos.Y - AbsRect.Top + FScrollY;
  idx := IndexAt(cx, cy);
  if idx >= 0 then begin
    now_ := Now;
    if (idx = FLastIdx) and ((now_ - FLastTime) * 86400 < 0.4) then begin
      Activate;
      FLastIdx := -1;
      exit;
    end;
    if e.Shift or e.Ctrl then begin
      FItems[idx].Selected := not FItems[idx].Selected;
      FAnchor := idx;
      if Assigned(OnSelect) then OnSelect(Self);
    end else
      SelectOnly(idx);
    FLastIdx := idx;
    FLastTime := now_;
  end else begin
    { a press on the background starts a rubber band }
    FBanding := True;
    FBandA := Pt(cx, cy);
    FBandB := FBandA;
    if not (e.Shift or e.Ctrl) then SelectOnly(-1);
  end;
end;

procedure TIconView.OnMouseMove(var e: TUIEvent);
begin
  if FRenaming then begin FEdit.OnMouseMove(e); exit; end;
  if FBanding then begin
    FBandB := Pt(e.Pos.X - AbsRect.Left, e.Pos.Y - AbsRect.Top + FScrollY);
    BandSelect;
  end;
end;

procedure TIconView.OnMouseUp(var e: TUIEvent);
begin
  if FRenaming then begin FEdit.OnMouseUp(e); exit; end;
  FBanding := False;
end;

procedure TIconView.OnKeyDown(var e: TUIEvent);
var
  idx, n: LongInt;
begin
  if not FEnabled then exit;
  if FRenaming then begin
    case e.Key of
      UIKeyEscape: begin CancelRename; e.Handled := True; end;
      UIKeyReturn: begin CommitRename; e.Handled := True; end;
    else
      FEdit.OnKeyDown(e);
    end;
    exit;
  end;
  idx := SelectedIndex;
  n := Length(FItems);
  case e.Key of
    UIKeyArrowLeft:  if idx > 0 then SelectOnly(idx - 1);
    UIKeyArrowRight: if (idx >= 0) and (idx < n - 1) then SelectOnly(idx + 1);
    UIKeyArrowUp:    if idx - FCols >= 0 then SelectOnly(idx - FCols);
    UIKeyArrowDown:  if (idx >= 0) and (idx + FCols < n) then SelectOnly(idx + FCols);
    UIKeyReturn:     Activate;
  else
    exit;
  end;
  e.Handled := True;
end;

procedure TIconView.OnTextInput(var e: TUIEvent);
begin
  if FRenaming then FEdit.OnTextInput(e);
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
  theme.DrawIcon(cv, ix, iy, it.Glyph, ItemIconScale, False);
  if it.Count > 1 then begin
    s := IntToStr(it.Count);
    tw := cv.TextWidth(s);
    th := cv.TextHeight;
    if th <= 0 then th := 12;
    cv.DrawText(r.Right - tw - 3, r.Bottom - th - 1, s, clBlack);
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
    if key <> '' then cv.DrawText(sr.Left + 2, sr.Top + 1, key, clDkGray);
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

{ ---- TTextField ---- }

constructor TTextField.Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FEdit := TTextEdit.Create;
  FScrollX := 0;
  FInputLine := False;
  FDragging := False;
  SetBounds(l, t, l + w, t + h);
  FMinH := h;   { keep the height in a box; the width may stretch }
end;

destructor TTextField.Destroy;
begin
  FEdit.Free;
  inherited Destroy;
end;

function TTextField.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

function TTextField.InnerRect: TRect;
var
  r: TRect;
begin
  r := AbsRect;
  InnerRect := Rect(r.Left + 5, r.Top + 2, r.Right - 5, r.Bottom - 2);
end;

procedure TTextField.Relayout(cv: TCanvas);
var
  s: String;
  len, off, n: LongInt;

  procedure AddStop(o: LongInt);
  begin
    n := Length(FGlyphOff);
    SetLength(FGlyphOff, n + 1);
    SetLength(FGlyphX, n + 1);
    FGlyphOff[n] := o;
    FGlyphX[n] := cv.TextWidth(System.Copy(s, 1, o));
  end;

begin
  s := FEdit.Text;
  len := Length(s);
  SetLength(FGlyphOff, 0);
  SetLength(FGlyphX, 0);
  AddStop(0);
  off := 0;
  while off < len do begin
    Inc(off);
    while (off < len) and Utf8Cont(Byte(s[off + 1])) do Inc(off);
    AddStop(off);
  end;
end;

function TTextField.PixelAt(off: LongInt): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FGlyphOff) do
    if FGlyphOff[i] = off then exit(FGlyphX[i]);
  if Length(FGlyphX) > 0 then PixelAt := FGlyphX[High(FGlyphX)]
  else PixelAt := 0;
end;

function TTextField.CaretPixel: LongInt;
begin
  CaretPixel := PixelAt(FEdit.Caret);
end;

function TTextField.OffsetAtPixel(xrel: LongInt): LongInt;
var
  i, best, bestd, d: LongInt;
begin
  if Length(FGlyphOff) = 0 then exit(0);
  best := 0;
  bestd := MaxLongint;
  for i := 0 to High(FGlyphX) do begin
    d := Abs(FGlyphX[i] - xrel);
    if d < bestd then begin bestd := d; best := FGlyphOff[i]; end;
  end;
  OffsetAtPixel := best;
end;

procedure TTextField.EnsureCaretVisible;
var
  cx, iw: LongInt;
begin
  cx := CaretPixel;
  iw := RectW(InnerRect);
  if cx - FScrollX < 0 then FScrollX := cx;
  if cx - FScrollX > iw then FScrollX := cx - iw;
  if FScrollX < 0 then FScrollX := 0;
end;

procedure TTextField.Changed;
begin
  if Assigned(OnChange) then OnChange(Self);
end;

function TTextField.GetMaxLen: LongInt;
begin
  GetMaxLen := FEdit.MaxLen;
end;

procedure TTextField.SetMaxLen(v: LongInt);
begin
  FEdit.MaxLen := v;
end;

function TTextField.Text: String;
begin
  Text := FEdit.Text;
end;

procedure TTextField.SetText(const s: String);
begin
  FEdit.SetText(s);
  FScrollX := 0;
  Changed;
end;

procedure TTextField.Draw(cv: TCanvas; theme: TTheme);
var
  ir: TRect;
  s: String;
  a, b, xa, xb, tx, ty, th: LongInt;
  foc: Boolean;
begin
  Relayout(cv);
  EnsureCaretVisible;
  foc := FEnabled and (IsFocused or ForceFocus);
  theme.DrawField(cv, AbsRect, foc);
  ir := InnerRect;
  s := FEdit.Text;
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  ty := ir.Top + (RectH(ir) - th) div 2;
  tx := ir.Left - FScrollX;
  cv.SetClip(ir);
  if FEdit.HasSelection then begin
    FEdit.SelectionRange(a, b);
    xa := PixelAt(a);
    xb := PixelAt(b);
    cv.FillRect(Rect(tx + xa, ir.Top, tx + xb, ir.Bottom), clBlack);
    cv.DrawText(tx, ty, s, clBlack);
    cv.DrawText(tx + xa, ty, System.Copy(s, a + 1, b - a), clWhite);
  end else begin
    cv.DrawText(tx, ty, s, clBlack);
    if foc then
      cv.VLine(tx + CaretPixel, ir.Top + 1, ir.Bottom - 2, clBlack);
  end;
  cv.ClearClip;
end;

procedure TTextField.OnMouseDown(var e: TUIEvent);
var
  xrel: LongInt;
begin
  if not FEnabled then exit;
  xrel := e.Pos.X - InnerRect.Left + FScrollX;
  FEdit.SetCaret(OffsetAtPixel(xrel), e.Shift);
  FDragging := True;
end;

procedure TTextField.OnMouseMove(var e: TUIEvent);
var
  xrel: LongInt;
begin
  if not FDragging then exit;
  xrel := e.Pos.X - InnerRect.Left + FScrollX;
  FEdit.SetCaret(OffsetAtPixel(xrel), True);
end;

procedure TTextField.OnMouseUp(var e: TUIEvent);
begin
  FDragging := False;
end;

procedure TTextField.OnKeyDown(var e: TUIEvent);
var
  ext, ctrl: Boolean;
begin
  if not FEnabled then exit;
  ext := e.Shift;
  ctrl := e.Ctrl;
  case e.Key of
    UIKeyArrowLeft:
      if ctrl then FEdit.MoveWordLeft(ext) else FEdit.MoveLeft(ext);
    UIKeyArrowRight:
      if ctrl then FEdit.MoveWordRight(ext) else FEdit.MoveRight(ext);
    UIKeyHome:      FEdit.MoveHome(ext);
    UIKeyEnd:       FEdit.MoveEnd(ext);
    UIKeyBackspace: begin FEdit.DeleteBack; Changed; end;
    UIKeyDelete:    begin FEdit.DeleteForward; Changed; end;
    UIKeyReturn:
      begin
        if Assigned(OnAccept) then OnAccept(Self);
        if FInputLine then begin FEdit.SetText(''); Changed; end;
      end;
    UIKeyA: if ctrl then FEdit.SelectAll else exit;
    UIKeyC: if ctrl then FEdit.Copy else exit;
    UIKeyX: if ctrl then begin FEdit.Cut; Changed; end else exit;
    UIKeyV: if ctrl then begin FEdit.Paste; Changed; end else exit;
    UIKeyZ: if ctrl then begin FEdit.Undo; Changed; end else exit;
    UIKeyY: if ctrl then begin FEdit.Redo; Changed; end else exit;
  else
    exit;   { not a key we handle; leave it for others }
  end;
  e.Handled := True;
end;

procedure TTextField.OnTextInput(var e: TUIEvent);
begin
  if not FEnabled then exit;
  if e.Text = '' then exit;
  if (Length(e.Text) = 1) and (Ord(e.Text[1]) < 32) then exit;   { skip controls }
  FEdit.Insert(e.Text);
  Changed;
  e.Handled := True;
end;

{ ---- TInputLine ---- }

constructor TInputLine.Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
begin
  inherited Create(AParent, ATheme, l, t, w, h);
  FInputLine := True;
end;

{ ---- TFindBar ---- }

procedure FindQueryChanged(sender: TWidget);
begin
  TFindBar(TWidget(sender).Data).Live;
end;

procedure FindNextClicked(sender: TWidget);
begin
  TFindBar(TWidget(sender).Data).FindNext;
end;

procedure FindPrevClicked(sender: TWidget);
begin
  TFindBar(TWidget(sender).Data).FindPrev;
end;

constructor TFindBar.Create(AParent: TWidget; ATheme: TTheme; AEditor: TEditor);
begin
  inherited Create(AParent, bdRow);
  FEditor := AEditor;
  Gap := 6;
  Align := baCenter;
  TLabel.Create(Self, 'Find:', 0, 0);
  FQuery := TTextField.Create(Self, ATheme, 0, 0, 140, 22);
  FQuery.SetPreferred(140, 22);
  FQuery.Grow := 1;
  FQuery.Data := Self;
  FQuery.OnChange := @FindQueryChanged;
  FPrev := TButton.Create(Self, '<', 0, 0, 28, 22);
  FPrev.SetPreferred(28, 22);
  FPrev.Data := Self;
  FPrev.OnClick := @FindPrevClicked;
  FNext := TButton.Create(Self, '>', 0, 0, 28, 22);
  FNext.SetPreferred(28, 22);
  FNext.Data := Self;
  FNext.OnClick := @FindNextClicked;
  FStatus := TLabel.Create(Self, '', 0, 0);
  FStatus.SetPreferred(78, 16);
end;

function TFindBar.FindFrom(const needle: String; start: LongInt; forward: Boolean): LongInt;
var
  hay, nee: String;
  p, last: LongInt;
begin
  FindFrom := -1;
  nee := LowerCase(needle);
  if nee = '' then exit;
  hay := LowerCase(FEditor.Edit.Text);
  if forward then begin
    { first match at or after start (0-based), wrapping to the top }
    p := PosEx(nee, hay, start + 1);
    if p = 0 then p := PosEx(nee, hay, 1);
    if p > 0 then FindFrom := p - 1;
  end else begin
    { last match that begins before start }
    last := 0;
    p := PosEx(nee, hay, 1);
    while (p > 0) and (p - 1 < start) do begin
      last := p;
      p := PosEx(nee, hay, p + 1);
    end;
    if last = 0 then begin
      { none before: wrap to the last match in the text }
      p := PosEx(nee, hay, 1);
      while p > 0 do begin last := p; p := PosEx(nee, hay, p + 1); end;
    end;
    if last > 0 then FindFrom := last - 1;
  end;
end;

procedure TFindBar.Select(a, b: LongInt);
begin
  FEditor.Edit.SetCaret(a, False);
  FEditor.Edit.SetCaret(b, True);
  FEditor.EnsureCaretVisibleV;
end;

function TFindBar.MatchCount: LongInt;
var
  hay, nee: String;
  p, n: LongInt;
begin
  MatchCount := 0;
  nee := LowerCase(FQuery.Text);
  if nee = '' then exit;
  hay := LowerCase(FEditor.Edit.Text);
  n := 0;
  p := PosEx(nee, hay, 1);
  while p > 0 do begin
    Inc(n);
    p := PosEx(nee, hay, p + 1);
  end;
  MatchCount := n;
end;

procedure TFindBar.UpdateStatus;
var
  n: LongInt;
begin
  n := MatchCount;
  if FQuery.Text = '' then FStatus.Caption := ''
  else if n = 0 then FStatus.Caption := 'none'
  else FStatus.Caption := IntToStr(n) + ' found';
end;

procedure TFindBar.Step(forward: Boolean; fromCaret: Boolean);
var
  needle: String;
  startPos, a, b: LongInt;
begin
  needle := FQuery.Text;
  if needle = '' then begin UpdateStatus; exit; end;
  if fromCaret then begin
    { a live search anchors on the current match's start, so typing more narrows
      in place rather than jumping ahead }
    if FEditor.Edit.HasSelection then begin
      FEditor.Edit.SelectionRange(a, b);
      startPos := a;
    end else
      startPos := FEditor.Edit.Caret;
  end else if forward then
    startPos := FEditor.Edit.Caret + 1
  else begin
    { search before the current match, so Previous does not re-find it }
    if FEditor.Edit.HasSelection then begin
      FEditor.Edit.SelectionRange(a, b);
      startPos := a;
    end else
      startPos := FEditor.Edit.Caret;
  end;
  a := FindFrom(needle, startPos, forward);
  if a >= 0 then begin
    b := a + Length(needle);
    Select(a, b);
  end;
  UpdateStatus;
end;

procedure TFindBar.Live;
begin
  Step(True, True);
end;

procedure TFindBar.FindNext;
begin
  Step(True, False);
end;

procedure TFindBar.FindPrev;
begin
  Step(False, False);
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
  Measure := Pt(CheckBoxBox + 6 + cv.TextWidth(Caption), 16);
end;

procedure TCheckBox.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
begin
  r := AbsRect;
  theme.DrawCheckBox(cv, Rect(r.Left, r.Top + 1, r.Left + CheckBoxBox, r.Top + 1 + CheckBoxBox), FChecked);
  cv.DrawText(r.Left + CheckBoxBox + 6, r.Top + 1, Caption, clBlack);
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
    tw := cv.TextWidth(FItems[i]);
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
    cv.DrawText(r.Left + RadioBox + 6, y + 2, FItems[i], clBlack);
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
  cv.DrawText(fr.Left + 5, fr.Top + (RectH(fr) - cv.TextHeight) div 2, IntToStr(FValue), clBlack);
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

{ ---- TCombo ---- }

const
  ComboArrowW = 18;

procedure ComboCommand(sender: TWidget; command: LongInt);
var
  c: TCombo;
begin
  { sender is the popup; its Data back-reference is the combo that opened it }
  c := TCombo(sender.Data);
  if c <> nil then c.SetSelected(command);
end;

constructor TCombo.Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FSelected := -1;
  FPopup := nil;
  SetBounds(l, t, l + w, t + h);
  FMinH := h;
end;

destructor TCombo.Destroy;
begin
  FPopup.Free;
  inherited Destroy;
end;

procedure TCombo.AddItem(const s: String);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := s;
  if FSelected < 0 then FSelected := 0;
end;

function TCombo.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TCombo.ItemText(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemText := FItems[i] else ItemText := '';
end;

procedure TCombo.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FItems) then v := High(FItems);
  if v <> FSelected then begin
    FSelected := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

function TCombo.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TCombo.OpenList;
var
  i: LongInt;
  ar: TRect;
  w: TWidget;
begin
  w := Root;
  if not (w is TWindow) then exit;
  FPopup.Free;
  FPopup := TPopupMenu.Create(FTheme);
  FPopup.Data := Self;
  FPopup.OnCommand := @ComboCommand;
  for i := 0 to High(FItems) do FPopup.AddItem(FItems[i], i);
  ar := AbsRect;
  FPopup.ShowAt(TWindow(w), ar.Left, ar.Bottom);
end;

procedure TCombo.Draw(cv: TCanvas; theme: TTheme);
var
  r, br: TRect;
  s: String;
begin
  r := AbsRect;
  theme.DrawField(cv, r, FEnabled and IsFocused);
  br := Rect(r.Right - ComboArrowW, r.Top, r.Right, r.Bottom);
  theme.DrawDropArrow(cv, br);
  if (FSelected >= 0) and (FSelected <= High(FItems)) then s := FItems[FSelected] else s := '';
  cv.DrawText(r.Left + 5, r.Top + (RectH(r) - cv.TextHeight) div 2, s, clBlack);
end;

procedure TCombo.OnMouseDown(var e: TUIEvent);
begin
  if FEnabled then OpenList;
end;

procedure TCombo.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowUp:   begin SetSelected(FSelected - 1); e.Handled := True; end;
    UIKeyArrowDown: begin SetSelected(FSelected + 1); e.Handled := True; end;
    UIKeyReturn, UIKeySpace: begin OpenList; e.Handled := True; end;
  end;
end;

{ ---- TTabBar / TTabView ---- }

const
  TabH   = 22;   { the tab strip height }
  TabPad = 14;   { horizontal padding inside a tab }

constructor TTabBar.Create(AParent: TWidget; ATheme: TTheme; l, t: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FSelected := -1;
  SetBounds(l, t, l + 100, t + TabH);
  FMinH := TabH;
end;

procedure TTabBar.AddTab(const s: String);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := s;
  if FSelected < 0 then FSelected := 0;
end;

function TTabBar.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TTabBar.TabText(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then TabText := FItems[i] else TabText := '';
end;

function TTabBar.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TTabBar.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FItems) then v := High(FItems);
  if v <> FSelected then begin
    FSelected := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

procedure TTabBar.Relayout(cv: TCanvas);
var
  i, x: LongInt;
begin
  SetLength(FTabX, Length(FItems) + 1);
  x := 0;
  for i := 0 to High(FItems) do begin
    FTabX[i] := x;
    x := x + cv.TextWidth(FItems[i]) + TabPad * 2;
  end;
  FTabX[Length(FItems)] := x;
end;

function TTabBar.Measure(cv: TCanvas): TPoint;
begin
  Relayout(cv);
  if Length(FTabX) = 0 then Measure := Pt(0, TabH)
  else Measure := Pt(FTabX[High(FTabX)], TabH);
end;

procedure TTabBar.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
  i: LongInt;
begin
  Relayout(cv);
  r := AbsRect;
  for i := 0 to High(FItems) do
    theme.DrawTab(cv, Rect(r.Left + FTabX[i], r.Top, r.Left + FTabX[i + 1], r.Top + TabH),
                  FItems[i], i = FSelected);
  if FEnabled and IsFocused then theme.DrawFocusRing(cv, r);
end;

procedure TTabBar.OnMouseDown(var e: TUIEvent);
var
  x, i: LongInt;
begin
  if not FEnabled then exit;
  x := e.Pos.X - AbsRect.Left;
  for i := 0 to High(FItems) do
    if (x >= FTabX[i]) and (x < FTabX[i + 1]) then begin
      SetSelected(i);
      exit;
    end;
end;

procedure TTabBar.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowLeft:  begin SetSelected(FSelected - 1); e.Handled := True; end;
    UIKeyArrowRight: begin SetSelected(FSelected + 1); e.Handled := True; end;
  end;
end;

procedure TabBarChanged(sender: TWidget);
var
  tv: TTabView;
begin
  tv := TTabView(sender.Data);
  if tv <> nil then tv.SetSelected(TTabBar(sender).Selected);
end;

constructor TTabView.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FSelected := -1;
  FBar := TTabBar.Create(Self, ATheme, 0, 0);
  FBar.Data := Self;
  FBar.OnChange := @TabBarChanged;
end;

function TTabView.AddPane(const caption: String): TBox;
var
  pane: TBox;
begin
  FBar.AddTab(caption);
  pane := TBox.Create(Self, bdColumn);
  SetLength(FPanes, Length(FPanes) + 1);
  FPanes[High(FPanes)] := pane;
  if FSelected < 0 then FSelected := 0;
  Sync;
  AddPane := pane;
end;

function TTabView.Count: LongInt;
begin
  Count := Length(FPanes);
end;

procedure TTabView.Sync;
var
  i: LongInt;
begin
  for i := 0 to High(FPanes) do FPanes[i].Visible := (i = FSelected);
end;

procedure TTabView.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FPanes) then v := High(FPanes);
  if v <> FSelected then begin
    FSelected := v;
    Sync;
    FBar.Selected := v;   { already v after a bar click, so this does not loop }
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

procedure TTabView.Arrange(const r: TRect; cv: TCanvas);
var
  i: LongInt;
begin
  FBounds := r;
  FBar.Arrange(Rect(0, 0, RectW(r), TabH), cv);
  for i := 0 to High(FPanes) do
    FPanes[i].Arrange(Rect(0, TabH - 1, RectW(r), RectH(r)), cv);
end;

procedure TTabView.Draw(cv: TCanvas; theme: TTheme);
var
  r, cr: TRect;
begin
  r := AbsRect;
  cr := Rect(r.Left, r.Top + TabH - 1, r.Right, r.Bottom);
  cv.FillRect(cr, clWhite);
  cv.FrameRect(cr, clBlack);
end;

{ ---- TSplit ---- }

constructor TSplit.Create(AParent: TWidget; ATheme: TTheme; ADir: TSplitDir);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FDir := ADir;
  FRatio := 500;
  FSashW := 6;
  FMinSize := 32;
  FDragging := False;
  FPaneA := TBox.Create(Self, bdColumn);
  FPaneB := TBox.Create(Self, bdColumn);
end;

procedure TSplit.SetRatio(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > 1000 then v := 1000;
  if v <> FRatio then begin
    FRatio := v;
    if Assigned(OnChange) then OnChange(Self);
  end;
end;

procedure TSplit.Arrange(const r: TRect; cv: TCanvas);
var
  avail, a: LongInt;
begin
  FBounds := r;
  if FDir = spLeftRight then begin
    avail := RectW(r) - FSashW;
    a := avail * FRatio div 1000;
    if a < FMinSize then a := FMinSize;
    if a > avail - FMinSize then a := avail - FMinSize;
    if a < 0 then a := 0;
    FPaneA.Arrange(Rect(0, 0, a, RectH(r)), cv);
    FSashRect := Rect(a, 0, a + FSashW, RectH(r));
    FPaneB.Arrange(Rect(a + FSashW, 0, RectW(r), RectH(r)), cv);
  end else begin
    avail := RectH(r) - FSashW;
    a := avail * FRatio div 1000;
    if a < FMinSize then a := FMinSize;
    if a > avail - FMinSize then a := avail - FMinSize;
    if a < 0 then a := 0;
    FPaneA.Arrange(Rect(0, 0, RectW(r), a), cv);
    FSashRect := Rect(0, a, RectW(r), a + FSashW);
    FPaneB.Arrange(Rect(0, a + FSashW, RectW(r), RectH(r)), cv);
  end;
end;

procedure TSplit.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
begin
  r := AbsRect;
  theme.DrawSash(cv, Rect(r.Left + FSashRect.Left, r.Top + FSashRect.Top,
                          r.Left + FSashRect.Right, r.Top + FSashRect.Bottom));
end;

procedure TSplit.OnMouseDown(var e: TUIEvent);
var
  r, sash: TRect;
begin
  r := AbsRect;
  sash := Rect(r.Left + FSashRect.Left, r.Top + FSashRect.Top,
               r.Left + FSashRect.Right, r.Top + FSashRect.Bottom);
  if PtInRect(sash, e.Pos) then FDragging := True;
end;

procedure TSplit.OnMouseMove(var e: TUIEvent);
var
  avail, a: LongInt;
begin
  if not FDragging then exit;
  if FDir = spLeftRight then begin
    avail := RectW(AbsRect) - FSashW;
    a := e.Pos.X - AbsRect.Left - FSashW div 2;
  end else begin
    avail := RectH(AbsRect) - FSashW;
    a := e.Pos.Y - AbsRect.Top - FSashW div 2;
  end;
  if avail > 0 then SetRatio(a * 1000 div avail);
end;

procedure TSplit.OnMouseUp(var e: TUIEvent);
begin
  FDragging := False;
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

{ ---- TWindow ---- }

constructor TWindow.Create(ATheme: TTheme; const ATitle: String;
  AFlags: TWindowFlags; w, h: LongInt);
begin
  inherited Create(nil);
  FTheme := ATheme;
  FTitle := ATitle;
  FFlags := AFlags;
  FActive := True;
  FFocusVisible := True;
  SetBounds(0, 0, w, h);
  FContent := TWidget.Create(Self);
  UpdateContentBounds;
end;

function TWindow.Chrome: TWindowChrome;
begin
  Chrome.W := RectW(FBounds);
  Chrome.H := RectH(FBounds);
  Chrome.Title := FTitle;
  Chrome.Flags := FFlags;
  Chrome.Active := FActive;
end;

function TWindow.ContentRect: TRect;
var
  r: TRect;
begin
  r := FTheme.ContentRect(Chrome);
  Inc(r.Top, FMenuInset);
  ContentRect := r;
end;

function TWindow.MenuBarRect: TRect;
var
  r: TRect;
begin
  r := FTheme.ContentRect(Chrome);
  MenuBarRect := Rect(r.Left, r.Top, r.Right, r.Top + FMenuInset);
end;

procedure TWindow.UpdateContentBounds;
var
  cr: TRect;
begin
  cr := ContentRect;
  FContent.SetBounds(cr.Left, cr.Top, cr.Right, cr.Bottom);
end;

procedure TWindow.SetMenuInset(v: LongInt);
begin
  FMenuInset := v;
  UpdateContentBounds;
end;

procedure TWindow.Resize(w, h: LongInt);
begin
  SetBounds(0, 0, w, h);
  UpdateContentBounds;
end;

procedure TWindow.SetTitle(const s: String);
begin
  FTitle := s;
end;

procedure TWindow.PerformLayout(cv: TCanvas);
begin
  FContent.Arrange(ContentRect, cv);
end;

procedure TWindow.FitContent(cv: TCanvas; minWidth: LongInt = 0; minHeight: LongInt = 0);
var
  i: LongInt;
  pref, sz: TPoint;
  cr: TRect;
  insetW, insetH, newW, newH: LongInt;
begin
  { the content's preferred size: the bounding size of the content container's
    children. The usual tree is one AlignFill root box, whose Measure already
    folds in its padding, gaps, and children. }
  pref := Pt(0, 0);
  for i := 0 to High(FContent.FChildren) do begin
    if not FContent.FChildren[i].FVisible then continue;
    sz := FContent.FChildren[i].Measure(cv);
    if sz.X > pref.X then pref.X := sz.X;
    if sz.Y > pref.Y then pref.Y := sz.Y;
  end;

  { the chrome inset is the window minus its content area (title bar, borders,
    and any menu inset, since ContentRect already excludes the menu strip). For
    the shipped themes this inset does not depend on the window size, so measuring
    it at the current size is sound. }
  cr := ContentRect;
  insetW := RectW(FBounds) - RectW(cr);
  insetH := RectH(FBounds) - RectH(cr);

  newW := pref.X + insetW;
  newH := pref.Y + insetH;
  if newW < minWidth then newW := minWidth;
  if newH < minHeight then newH := minHeight;
  Resize(newW, newH);
end;

procedure TWindow.Paint(cv: TCanvas; theme: TTheme);
var
  cr: TRect;
begin
  if not FVisible then exit;
  theme.DrawWindow(cv, Chrome);
  cr := ContentRect;              { below the title bar and any menu inset }
  { a window too short to have a content area below the title bar draws only its
    chrome. Painting it would leak past the empty clip. }
  if (RectW(cr) > 0) and (RectH(cr) > 0) then begin
    PerformLayout(cv);           { settle the layout before drawing content }
    cv.SetClip(cr);               { keep content inside the frame }
    FContent.Paint(cv, theme);
    cv.ClearClip;
  end;
  PaintModals(cv, theme);
  { the modal popup floats over everything, unclipped }
  if (FPopup <> nil) and FPopup.IsOpen then FPopup.Draw(cv, theme);
end;

procedure TWindow.PaintModals(cv: TCanvas; theme: TTheme);
var
  i: LongInt;
  cr, mr: TRect;
  sz: TPoint;
  m: TModal;
begin
  if Length(FModals) = 0 then exit;
  cr := ContentRect;
  { dim the content so the top modal stands out }
  cv.FillRect(cr, TColor($60000000));
  for i := 0 to High(FModals) do begin
    m := FModals[i];
    sz := m.Measure(cv);
    mr := Rect((RectW(cr) - sz.X) div 2 + cr.Left,
               (RectH(cr) - sz.Y) div 2 + cr.Top,
               (RectW(cr) - sz.X) div 2 + cr.Left + sz.X,
               (RectH(cr) - sz.Y) div 2 + cr.Top + sz.Y);
    m.Arrange(mr, cv);
    m.Paint(cv, theme);
  end;
end;

procedure TWindow.PushModal(m: TModal);
begin
  SetLength(FModals, Length(FModals) + 1);
  FModals[High(FModals)] := m;
end;

procedure TWindow.PopModal(m: TModal);
var
  i, j: LongInt;
begin
  for i := 0 to High(FModals) do
    if FModals[i] = m then begin
      for j := i to High(FModals) - 1 do
        FModals[j] := FModals[j + 1];
      SetLength(FModals, Length(FModals) - 1);
      exit;
    end;
end;

function TWindow.TopModal: TModal;
begin
  if Length(FModals) > 0 then TopModal := FModals[High(FModals)]
  else TopModal := nil;
end;

function TWindow.ModalCount: LongInt;
begin
  ModalCount := Length(FModals);
end;

procedure TWindow.SetPopup(p: TPopupMenu);
begin
  FPopup := p;
end;

procedure TWindow.FocusNext(backward: Boolean);
var
  list: array of TWidget;
  i, idx, n: LongInt;

  procedure Collect(w: TWidget);
  var
    k: LongInt;
  begin
    if not w.Visible then exit;   { skip a hidden subtree whole }
    if (w <> Self) and w.AcceptsFocus and w.Enabled then begin
      SetLength(list, Length(list) + 1);
      list[High(list)] := w;
    end;
    for k := 0 to w.ChildCount - 1 do Collect(w.Child[k]);
  end;

begin
  SetLength(list, 0);
  Collect(FContent);
  n := Length(list);
  if n = 0 then begin FFocus := nil; exit; end;
  idx := -1;
  for i := 0 to n - 1 do
    if list[i] = FFocus then begin idx := i; break; end;
  if backward then begin
    if idx <= 0 then idx := n - 1 else Dec(idx);
  end else begin
    if (idx < 0) or (idx >= n - 1) then idx := 0 else Inc(idx);
  end;
  FFocus := list[idx];
end;

procedure TWindow.Dispatch(var e: TUIEvent);
var
  hit: TWidget;
  wc: TWindowChrome;
  mk: TMenuKey;
begin
  { a modal popup swallows every event while it is open }
  if (FPopup <> nil) and FPopup.IsOpen then begin
    case e.Kind of
      uiMouseDown: FPopup.MouseDown(e.Pos.X, e.Pos.Y);
      uiMouseMove: FPopup.MouseMove(e.Pos.X, e.Pos.Y);
      uiMouseUp:   FPopup.MouseUp(e.Pos.X, e.Pos.Y);
      uiKeyDown:
        begin
          case e.Key of
            UIKeyArrowUp:   mk := mkUp;
            UIKeyArrowDown: mk := mkDown;
            UIKeyReturn:    mk := mkEnter;
            UIKeyEscape:    mk := mkEscape;
          else
            mk := mkPass;
          end;
          FPopup.KeyPress(mk);
        end;
    end;
    e.Handled := True;
    exit;
  end;
  { a modal overlay takes every event while it is on top }
  if Length(FModals) > 0 then begin
    FModals[High(FModals)].Dispatch(e);
    e.Handled := True;
    exit;
  end;
  case e.Kind of
    uiMouseDown:
      begin
        wc := Chrome;
        { the title bar's boxes come through as normal clicks, since the host
          hit test marks them non-draggable }
        if (wfClose in FFlags) and PtInRect(FTheme.CloseBoxRect(wc), e.Pos) then begin
          if FOnClose <> nil then FOnClose(Self);
          exit;
        end;
        if (wfZoom in FFlags) and PtInRect(FTheme.ZoomBoxRect(wc), e.Pos) then begin
          if FOnZoom <> nil then FOnZoom(Self);
          exit;
        end;
        hit := FContent.HitTest(e.Pos);
        if (hit <> nil) and (hit <> FContent) then begin
          FCapture := hit;
          { focus follows a click only onto a widget that takes focus, so a
            click on a label or the backdrop leaves the focus where it was }
          if hit.AcceptsFocus and hit.Enabled then FFocus := hit;
          hit.OnMouseDown(e);
        end;
      end;
    uiMouseMove:
      if FCapture <> nil then FCapture.OnMouseMove(e);
    uiMouseUp:
      if FCapture <> nil then begin
        FCapture.OnMouseUp(e);
        FCapture := nil;
      end;
    uiMouseWheel:
      begin
        hit := FContent.HitTest(e.Pos);
        while (hit <> nil) and (hit <> Self) do begin
          hit.OnMouseWheel(e);
          if e.Handled then break;
          hit := hit.Parent;
        end;
      end;
    uiKeyDown:
      if e.Key = UIKeyTab then begin
        FocusNext(e.Shift);
        e.Handled := True;
      end else if FFocus <> nil then
        FFocus.OnKeyDown(e);
    uiTextInput:
      if FFocus <> nil then FFocus.OnTextInput(e);
  end;
end;

{ ---- TPopupMenu ---- }

const
  PopupTextPad  = 14;   { left inset of an item's text, room for a mark }
  PopupRightPad = 20;   { right inset past the widest item's text }
  PopupSep      = 7;    { height of a separator row }

constructor TPopupMenu.Create(ATheme: TTheme);
begin
  inherited Create(nil);     { standalone, so AbsRect is window-absolute }
  FTheme := ATheme;
  FMenu := TMenu.Create;
  FWin := nil;
  FOpen := False;
  FVisible := False;
  FHot := -1;
  FMeasured := False;
  FOnCommand := nil;
end;

destructor TPopupMenu.Destroy;
begin
  FMenu.Free;
  inherited Destroy;
end;

function TPopupMenu.AddItem(const caption: String; command: LongInt;
  aEnabled: Boolean): TMenuItem;
begin
  AddItem := FMenu.AddItem(caption, command, aEnabled);
end;

function TPopupMenu.AddSeparator: TMenuItem;
begin
  AddSeparator := FMenu.AddSeparator;
end;

procedure TPopupMenu.ShowAt(win: TWindow; x, y: LongInt);
begin
  FWin := win;
  FAnchor := Pt(x, y);
  FOpen := True;
  FVisible := True;
  FHot := -1;
  FMeasured := False;
  FBounds := Rect(x, y, x, y);
  if win <> nil then win.SetPopup(Self);
end;

procedure TPopupMenu.Close;
begin
  if not FOpen then exit;
  FOpen := False;
  FVisible := False;
  if FWin <> nil then FWin.SetPopup(nil);
  FWin := nil;
end;

function TPopupMenu.IsOpen: Boolean;
begin
  IsOpen := FOpen;
end;

procedure TPopupMenu.DoLayout(cv: TCanvas);
var
  i, w, tw, h: LongInt;
begin
  w := 0;
  for i := 0 to FMenu.Count - 1 do
    if not FMenu.Items[i].Separator then begin
      tw := cv.TextWidth(FMenu.Items[i].Caption);
      if tw > w then w := tw;
    end;
  FPanelW := w + PopupTextPad + PopupRightPad;
  h := 0;
  for i := 0 to FMenu.Count - 1 do
    if FMenu.Items[i].Separator then h := h + PopupSep
    else h := h + FTheme.MenuItemHeight;
  FBounds := Rect(FAnchor.X, FAnchor.Y, FAnchor.X + FPanelW, FAnchor.Y + h + 2);
  FMeasured := True;
end;

function TPopupMenu.ItemRect(i: LongInt): TRect;
var
  y, j: LongInt;
begin
  y := FBounds.Top + 1;   { inside the top frame }
  for j := 0 to i - 1 do
    if FMenu.Items[j].Separator then y := y + PopupSep
    else y := y + FTheme.MenuItemHeight;
  if FMenu.Items[i].Separator then
    ItemRect := Rect(FBounds.Left + 1, y, FBounds.Right - 1, y + PopupSep)
  else
    ItemRect := Rect(FBounds.Left + 1, y, FBounds.Right - 1, y + FTheme.MenuItemHeight);
end;

function TPopupMenu.HotItemAt(mx, my: LongInt): LongInt;
var
  j: LongInt;
begin
  HotItemAt := -1;
  for j := 0 to FMenu.Count - 1 do
    if (not FMenu.Items[j].Separator) and FMenu.Items[j].Enabled then
      if PtInRect(ItemRect(j), Pt(mx, my)) then exit(j);
end;

function TPopupMenu.StepHot(from, dir: LongInt): LongInt;
var
  n, i, idx: LongInt;
begin
  StepHot := -1;
  n := FMenu.Count;
  if n = 0 then exit;
  idx := from;
  for i := 0 to n - 1 do begin
    idx := idx + dir;
    if idx < 0 then idx := n - 1;
    if idx >= n then idx := 0;
    if (not FMenu.Items[idx].Separator) and FMenu.Items[idx].Enabled then exit(idx);
  end;
end;

procedure TPopupMenu.Fire;
var
  cmd: LongInt;
begin
  if (FHot < 0) or (FHot >= FMenu.Count) then exit;
  if FMenu.Items[FHot].Separator or (not FMenu.Items[FHot].Enabled) then exit;
  cmd := FMenu.Items[FHot].Command;
  Close;   { close first, so the handler may open another popup }
  if Assigned(FOnCommand) then FOnCommand(Self, cmd);
end;

procedure TPopupMenu.Draw(cv: TCanvas; theme: TTheme);
var
  i: LongInt;
  it: TMenuItem;
  r: TRect;
begin
  if not FOpen then exit;
  DoLayout(cv);
  theme.DrawMenuPanel(cv, FBounds);
  for i := 0 to FMenu.Count - 1 do begin
    it := FMenu.Items[i];
    r := ItemRect(i);
    theme.DrawMenuItem(cv, r, it.Caption, it.Enabled, i = FHot, it.Separator);
  end;
end;

function TPopupMenu.MouseDown(mx, my: LongInt): Boolean;
begin
  MouseDown := False;
  if not FOpen then exit;
  MouseDown := True;
  if not FMeasured then exit;         { no layout yet; the first paint sets it }
  if PtInRect(FBounds, Pt(mx, my)) then
    FHot := HotItemAt(mx, my)
  else
    Close;                            { a press outside dismisses }
end;

function TPopupMenu.MouseMove(mx, my: LongInt): Boolean;
begin
  MouseMove := False;
  if not FOpen then exit;
  MouseMove := True;
  if FMeasured then FHot := HotItemAt(mx, my);
end;

function TPopupMenu.MouseUp(mx, my: LongInt): Boolean;
var
  h: LongInt;
begin
  MouseUp := False;
  if not FOpen then exit;
  MouseUp := True;
  if not FMeasured then exit;
  h := HotItemAt(mx, my);
  if h >= 0 then begin
    FHot := h;
    Fire;
  end else if not PtInRect(FBounds, Pt(mx, my)) then
    Close;
end;

function TPopupMenu.KeyPress(k: TMenuKey): Boolean;
begin
  KeyPress := True;   { modal: a key never leaks past an open popup }
  case k of
    mkDown:   FHot := StepHot(FHot, 1);
    mkUp:     FHot := StepHot(FHot, -1);
    mkEnter:  Fire;
    mkEscape: Close;
  end;
end;

{ ---- TModal ---- }

constructor TModal.Create(ATheme: TTheme);
begin
  inherited Create(nil);     { standalone, so AbsRect is window-absolute }
  FTheme := ATheme;
  FWin := nil;
  FCapture := nil;
  FFocus := nil;
  FVisible := True;
end;

function TModal.DefaultWidget: TWidget;
begin
  DefaultWidget := nil;
end;

function TModal.CancelWidget: TWidget;
begin
  CancelWidget := nil;
end;

procedure TModal.FireButton(w: TWidget);
begin
  if (w <> nil) and (w is TButton) and w.Enabled and
     (TButton(w).OnClick <> nil) then
    TButton(w).OnClick(w);
end;

procedure TModal.FocusStep(backward: Boolean);
var
  list: array of TWidget;
  i, idx, n: LongInt;

  procedure Collect(w: TWidget);
  var
    k: LongInt;
  begin
    if not w.Visible then exit;
    if (w <> Self) and w.AcceptsFocus and w.Enabled then begin
      SetLength(list, Length(list) + 1);
      list[High(list)] := w;
    end;
    for k := 0 to w.ChildCount - 1 do Collect(w.Child[k]);
  end;

begin
  SetLength(list, 0);
  Collect(Self);
  n := Length(list);
  if n = 0 then begin FFocus := nil; exit; end;
  idx := -1;
  for i := 0 to n - 1 do
    if list[i] = FFocus then begin idx := i; break; end;
  if backward then begin
    if idx <= 0 then idx := n - 1 else Dec(idx);
  end else begin
    if (idx < 0) or (idx >= n - 1) then idx := 0 else Inc(idx);
  end;
  FFocus := list[idx];
end;

procedure TModal.ShowModal(win: TWindow);
begin
  FWin := win;
  if DefaultWidget <> nil then FFocus := DefaultWidget
  else begin
    FFocus := nil;
    FocusStep(False);          { first focusable }
  end;
  win.PushModal(Self);
end;

procedure TModal.CloseModal;
begin
  if FWin <> nil then FWin.PopModal(Self);
  FWin := nil;
end;

function TModal.IsOpen: Boolean;
begin
  IsOpen := FWin <> nil;
end;

function TModal.Measure(cv: TCanvas): TPoint;
begin
  if ChildCount > 0 then Measure := Child[0].Measure(cv)
  else Measure := inherited Measure(cv);
end;

procedure TModal.Arrange(const r: TRect; cv: TCanvas);
begin
  FBounds := r;
  if ChildCount > 0 then
    Child[0].Arrange(Rect(0, 0, RectW(r), RectH(r)), cv);
end;

procedure TModal.Dispatch(var e: TUIEvent);
var
  hit: TWidget;
begin
  case e.Kind of
    uiMouseDown:
      begin
        hit := HitTest(e.Pos);
        if (hit <> nil) and (hit <> Self) then begin
          FCapture := hit;
          if hit.AcceptsFocus and hit.Enabled then FFocus := hit;
          hit.OnMouseDown(e);
        end;
      end;
    uiMouseMove:
      if FCapture <> nil then FCapture.OnMouseMove(e);
    uiMouseUp:
      if FCapture <> nil then begin
        FCapture.OnMouseUp(e);
        FCapture := nil;
      end;
    uiMouseWheel:
      begin
        hit := HitTest(e.Pos);
        while (hit <> nil) and (hit <> Self) do begin
          hit.OnMouseWheel(e);
          if e.Handled then break;
          hit := hit.Parent;
        end;
      end;
    uiKeyDown:
      if e.Key = UIKeyTab then
        FocusStep(e.Shift)
      else if (e.Key = UIKeyReturn) and (DefaultWidget <> nil) then
        FireButton(DefaultWidget)
      else if (e.Key = UIKeyEscape) and (CancelWidget <> nil) then
        FireButton(CancelWidget)
      else if FFocus <> nil then
        FFocus.OnKeyDown(e);
    uiTextInput:
      if FFocus <> nil then FFocus.OnTextInput(e);
  end;
end;

{ ---- TDialog ---- }

constructor TDialog.Create(ATheme: TTheme; const ATitle: String);
begin
  inherited Create(ATheme);
  FRoot := TBox.Create(Self, bdColumn);
  FRoot.Pad := PgPad;         { the standard spacing, shared with hand-built windows }
  FRoot.Gap := PgGap;
  FRoot.Align := baStretch;
  FDefault := nil;
  FCancel := nil;
  FTitle := nil;
  if ATitle <> '' then begin
    FTitle := TLabel.Create(FRoot, ATitle, 0, 0);
  end;
  FContent := TBox.Create(FRoot, bdColumn);
  FContent.Gap := PgGapSmall;
  FContent.Align := baStretch;
  FContent.Grow := 1;
  FButtons := TBox.Create(FRoot, bdRow);
  FButtons.Gap := PgButtonGap;
  FButtons.Pack := bpEnd;
end;

function TDialog.DefaultWidget: TWidget;
begin
  DefaultWidget := FDefault;
end;

function TDialog.CancelWidget: TWidget;
begin
  CancelWidget := FCancel;
end;

procedure TDialog.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawDialog(cv, AbsRect);
end;

function TDialog.AddButton(const caption: String; isDefault: Boolean;
  isCancel: Boolean): TButton;
var
  b: TButton;
begin
  b := TButton.Create(FButtons, caption, 0, 0, 72, 22);
  b.SetPreferred(72, 22);
  b.IsDefault := isDefault;
  if isDefault then FDefault := b;
  if isCancel then FCancel := b;
  AddButton := b;
end;

{ ---- TNotice ---- }

procedure NoticeOK(sender: TWidget);
var
  n: TNotice;
begin
  n := TNotice(sender.Data);
  if n.OnOK <> nil then n.OnOK(n);
  n.CloseModal;
end;

procedure NoticeCancel(sender: TWidget);
var
  n: TNotice;
begin
  n := TNotice(sender.Data);
  if n.OnCancel <> nil then n.OnCancel(n);
  n.CloseModal;
end;

constructor TNotice.Create(ATheme: TTheme; const ATitle, AMessage: String;
  withCancel: Boolean);
begin
  inherited Create(ATheme, ATitle);
  OnOK := nil;
  OnCancel := nil;
  FMsg := TLabel.Create(Content, AMessage, 0, 0);
  FCancelBtn := nil;
  if withCancel then
    FCancelBtn := AddButton('Cancel', False, True);
  FOK := AddButton('OK', True, False);
  FOK.Data := Self;
  FOK.OnClick := @NoticeOK;
  if FCancelBtn <> nil then begin
    FCancelBtn.Data := Self;
    FCancelBtn.OnClick := @NoticeCancel;
  end;
end;

end.
