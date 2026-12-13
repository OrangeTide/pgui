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
  widget's AbsRect is in the same pixels the host reports for a pointer event.

  The core was split into topical units (pgwidget, pgcontrols, pgtextentry,
  pgscroll, pgtextview, pgdataview, pgwindow, pgcontainer). This unit is an
  umbrella that re-exports every public name from them, so a program that uses
  pgui sees the same surface as before. New code may use the specific units
  directly. }

{$mode objfpc}{$H+}

interface

uses
  pgwidget, pgcontrols, pgtextentry, pgscroll, pgtextview,
  pgdataview, pgwindow, pgcontainer;

type
  { core (pgwidget) }
  TUIEventKind     = pgwidget.TUIEventKind;
  TUIEvent         = pgwidget.TUIEvent;
  TNotifyProc      = pgwidget.TNotifyProc;
  TMenuCommandProc = pgwidget.TMenuCommandProc;
  TBoxDir          = pgwidget.TBoxDir;
  TBoxPack         = pgwidget.TBoxPack;
  TBoxAlign        = pgwidget.TBoxAlign;
  TScrollOrient    = pgwidget.TScrollOrient;
  TSplitDir        = pgwidget.TSplitDir;
  TColAlign        = pgwidget.TColAlign;
  TWidget          = pgwidget.TWidget;

  { simple controls and layout (pgcontrols) }
  TLabel       = pgcontrols.TLabel;
  TBox         = pgcontrols.TBox;
  TPanel       = pgcontrols.TPanel;
  TGroupBox    = pgcontrols.TGroupBox;
  TScrollBar   = pgcontrols.TScrollBar;
  TSlider      = pgcontrols.TSlider;
  TProgressBar = pgcontrols.TProgressBar;
  TInvItem     = pgcontrols.TInvItem;
  TItemSlot    = pgcontrols.TItemSlot;
  TItemGrid    = pgcontrols.TItemGrid;
  TActionBar   = pgcontrols.TActionBar;
  TButton      = pgcontrols.TButton;
  TCheckBox    = pgcontrols.TCheckBox;
  TRadioGroup  = pgcontrols.TRadioGroup;
  TSpinner     = pgcontrols.TSpinner;
  TIconCell    = pgcontrols.TIconCell;

  { single-line text entry (pgtextentry) }
  TTextField   = pgtextentry.TTextField;
  TInputLine   = pgtextentry.TInputLine;

  { scroll area and view (pgscroll) }
  TScrollArea  = pgscroll.TScrollArea;
  TScrollView  = pgscroll.TScrollView;

  { multi-line text (pgtextview) }
  TVisLine     = pgtextview.TVisLine;
  TTextArea    = pgtextview.TTextArea;
  TEditor      = pgtextview.TEditor;
  TFindBar     = pgtextview.TFindBar;

  { data views (pgdataview) }
  TList        = pgdataview.TList;
  TTableColumn = pgdataview.TTableColumn;
  TTableRow    = pgdataview.TTableRow;
  TTable       = pgdataview.TTable;
  TTreeNode    = pgdataview.TTreeNode;
  TTree        = pgdataview.TTree;
  TIconItem    = pgdataview.TIconItem;
  TIconView    = pgdataview.TIconView;

  { window and overlays (pgwindow) }
  TWindow      = pgwindow.TWindow;
  TPopupMenu   = pgwindow.TPopupMenu;
  TModal       = pgwindow.TModal;
  TDialog      = pgwindow.TDialog;
  TNotice      = pgwindow.TNotice;

  { containers and choosers (pgcontainer) }
  TCombo       = pgcontainer.TCombo;
  TTabBar      = pgcontainer.TTabBar;
  TTabView     = pgcontainer.TTabView;
  TSplit       = pgcontainer.TSplit;

const
  { TUIEventKind values }
  uiMouseDown  = pgwidget.uiMouseDown;
  uiMouseUp    = pgwidget.uiMouseUp;
  uiMouseMove  = pgwidget.uiMouseMove;
  uiMouseWheel = pgwidget.uiMouseWheel;
  uiKeyDown    = pgwidget.uiKeyDown;
  uiKeyUp      = pgwidget.uiKeyUp;
  uiTextInput  = pgwidget.uiTextInput;

  { layout enum values }
  bdRow      = pgwidget.bdRow;
  bdColumn   = pgwidget.bdColumn;
  bpStart    = pgwidget.bpStart;
  bpCenter   = pgwidget.bpCenter;
  bpEnd      = pgwidget.bpEnd;
  baStart    = pgwidget.baStart;
  baCenter   = pgwidget.baCenter;
  baEnd      = pgwidget.baEnd;
  baStretch  = pgwidget.baStretch;
  soVert     = pgwidget.soVert;
  soHoriz    = pgwidget.soHoriz;
  spLeftRight = pgwidget.spLeftRight;
  spTopBottom = pgwidget.spTopBottom;
  caLeft     = pgwidget.caLeft;
  caRight    = pgwidget.caRight;
  caCenter   = pgwidget.caCenter;

  { key scancodes the widget layer reads from a uiKeyDown }
  UIKeyA          = pgwidget.UIKeyA;
  UIKeyC          = pgwidget.UIKeyC;
  UIKeyV          = pgwidget.UIKeyV;
  UIKeyX          = pgwidget.UIKeyX;
  UIKeyY          = pgwidget.UIKeyY;
  UIKeyZ          = pgwidget.UIKeyZ;
  UIKeyReturn     = pgwidget.UIKeyReturn;
  UIKeyEscape     = pgwidget.UIKeyEscape;
  UIKeyBackspace  = pgwidget.UIKeyBackspace;
  UIKeyTab        = pgwidget.UIKeyTab;
  UIKeySpace      = pgwidget.UIKeySpace;
  UIKeyHome       = pgwidget.UIKeyHome;
  UIKeyDelete     = pgwidget.UIKeyDelete;
  UIKeyEnd        = pgwidget.UIKeyEnd;
  UIKeyArrowRight = pgwidget.UIKeyArrowRight;
  UIKeyArrowLeft  = pgwidget.UIKeyArrowLeft;
  UIKeyArrowDown  = pgwidget.UIKeyArrowDown;
  UIKeyArrowUp    = pgwidget.UIKeyArrowUp;
  UIKey1          = pgwidget.UIKey1;
  UIKey9          = pgwidget.UIKey9;
  UIKey0          = pgwidget.UIKey0;

  { standard layout spacing }
  PgPad       = pgwidget.PgPad;
  PgGap       = pgwidget.PgGap;
  PgGapSmall  = pgwidget.PgGapSmall;
  PgButtonGap = pgwidget.PgButtonGap;

implementation

end.
