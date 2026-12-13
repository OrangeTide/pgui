# PGUI API reference

This reference lists the units a program uses, the public classes in each, and
their methods, properties, and events. It is a map, not a full specification: the
source carries a documentation comment on every public type, and the signatures
there are authoritative. For a walk-through, see the [tutorial](tutorial.md); for
the design, [DESIGN.md](../DESIGN.md).

Conventions used below:

- A widget constructor takes its parent first (`AParent: TWidget`); a widget with
  no parent (`nil`) is a free root you free yourself.
- Controls that draw through the theme take a `theme: TTheme` argument.
- An event is a procedure `procedure(sender: TWidget)` assigned to a field such as
  `OnClick`. The sender is the widget that fired. Reach the owning object through
  the widget's `Data` field.
- Sizes and points are `LongInt` window pixels.

## Units at a glance

| Unit | What it holds |
|---|---|
| `pgcanvas` | geometry (`TPoint`, `TRect`), colours, the `TCanvas` drawing surface |
| `pgfontcanvas` | `TFontCanvas`, the reusable text layer a backend subclasses |
| `pgcanvasmem` | `TMemCanvas`, the portable software canvas into an RGBA buffer |
| `pgtheme` | `TTheme`, `TSystem7Theme`, `TWinXpTheme`, `PgMakeTheme`, window flags, icon glyph record |
| `pghost` | `TWindowHost`, the window-host seam, and its event records |
| `pghostsdl` | `TSdlHost`, the native SDL3 host |
| `pghostembed` | `TEmbeddedHost`, the embedded host over one caller surface |
| `pginput` | engine key mapping (`PgKeyFromChar`, `PgKeyFromGlfw`) and event constructors |
| `pgembed` | `TEmbeddedUI`, the embedding facade (Feed, Pump, Paint) |
| `pgwm` | `TWindowManager`, the in-surface window manager for the embedded host |
| `pgsubcanvas` | `TSubCanvas`, the offset-and-clip canvas each embedded window draws through |
| `pgfontnative` | the FreeType text backend (linked, no public API) |
| `pgfontembed` | the stb_truetype text backend for an embedded build (linked, no public API) |
| `pgfontfind` | `PgFindFont`, the default-font discovery |
| `pgui` | the widget set, windows, dialogs, layout box |
| `pgapp` | `TApp`, the shell, and the one event loop |
| `pgmenu` | the menu model (`TMenuBar`, `TMenu`, `TMenuItem`) and menu view |
| `pgconfig` | `TPgConfig`, the git-style config reader |
| `pgtextedit` | `TTextEdit`, the text buffer behind the editing widgets |
| `pgsyntax` | `TSyntax`, a pluggable highlighter |
| `pgicons` | built-in icon glyphs (vector-backed) and a bitmap glyph builder |
| `pgvec` | `PgVecFind`, `PgDrawIcon`, the built-in CC0 vector icon set (`.xvh`) |
| `pgclip` | clipboard get and set |
| `pgversion` | `PGUIVersion`, the build's version string |
| `pgfs` | `TFsModel`, the filesystem model, and its provider seam |
| `pgbrowse` | `TBrowseModel` and `TFsBrowser`, the abstract browse model behind the Finder |
| `pgfinder` | `TFinderWindow`, the Finder composite |
| `pgfiledlg` | `TFileDialog`, the open/save composite |

## pgcanvas

Geometry and the drawing surface. A widget draws by calling methods on the
`TCanvas` it is given.

Types:

- `TPoint` = `record X, Y: LongInt end`. Build with `Pt(x, y)`.
- `TRect` = `record Left, Top, Right, Bottom: LongInt end`. Build with
  `Rect(l, t, r, b)`. Right and Bottom are exclusive.
- `TColor` = `LongWord`, packed `$AARRGGBB`.

Rect helpers: `RectW(r)`, `RectH(r)` (width, height), `PtInRect(r, p)`,
`Inset(r, d)`, `IntersectRect(a, b)`.

Colours: `clBlack`, `clWhite`, `clLtGray`, `clGray`, `clDkGray`, `clParch` (the
parchment background).

`TCanvas` methods (all in window pixels):

| Method | Does |
|---|---|
| `FillRect(r, c)` | fill a rectangle |
| `FrameRect(r, c)` | outline a rectangle |
| `HLine(x1, x2, y, c)` / `VLine(x, y1, y2, c)` | a horizontal or vertical line |
| `DrawText(x, y, s, c)` | draw a string with its top-left at (x, y) |
| `TextWidth(s): LongInt` | the pixel width of a string |
| `TextHeight: LongInt` | the line height |
| `SetClip(r)` / `ClearClip` | push and pop a clip rectangle |
| `DrawBitmap(...)` | blit a byte bitmap |
| `FillPoly(pts, c)` | fill a polygon (even-odd), the default built on `HLine` |
| `DrawCoverage(x, y, w, h, cov, ink)` | composite an 8-bit coverage mask tinted to ink (anti-aliased on a blending backend; the icons draw through it) |

## pgfontcanvas and pgcanvasmem

`TCanvas` is the bare seam. A backend rarely implements it from scratch:
`pgfontcanvas.TFontCanvas` is a subclass that already carries the whole text
layer (glyph rasterizing, the glyph cache, and the `DrawText`/`TextWidth`/
`TextHeight` layout), and draws `FrameRect`, `HLine`, and `VLine` through
`FillRect`. A backend subclasses it and supplies only a few primitives:

- `FillRect(r, c)` - fill a rectangle.
- `DoApplyClip(r)` / `DoDisableClip` - set or clear the hard clip.
- `DrawSprite(dstX, dstY, s, ink)` - composite an 8-bit coverage sprite tinted to
  `ink`. `s^.Backend` is a scratch slot the backend may fill with a cached handle
  (a GPU texture) and release from `DoFreeGlyph`; a software backend reads
  `s^.Cov`.

`pgcanvasmem.TMemCanvas: TFontCanvas` is the portable reference backend, into a
32-bit RGBA buffer with no SDL and no display:

- `constructor Create(face: TFontFace; w, h)` - a buffer canvas of that size.
- `Clear(c)` - fill the whole buffer with one colour.
- `Pixels: Pointer` - the buffer base: `w*h` LongWords, row-major, each
  `$AARRGGBB`. `Pitch: LongInt` is the row stride in bytes. A game uploads this as
  a texture each frame. `Width` and `Height` report the size.

## pgtheme

- `TWindowFlag` = `(wfClose, wfZoom, wfGrow, wfDrag, wfMinimize)`;
  `TWindowFlags` is a set of them. `wfMinimize` adds an iconify box to the title
  bar, for the embedded window manager.
- `TIconGlyph` - a small glyph. It is either a two-plane (ink and paper) bitmap, or
  vector-backed (a `Vec` reference into the `pgvec` set, drawn as scalable strokes).
  Build through `pgicons`.
- `TTheme` - the abstract look. It reports metrics (`TitleBarHeight`,
  `BorderWidth`, `MenuBarHeight`, `ScrollbarSize`, and so on) and draws every
  chrome and control part (`DrawWindow`, `DrawButton`, `DrawField`,
  `DrawCheckBox`, `DrawMenuBar`, `DrawTile`, `DrawSlider`, `DrawProgress`, and the
  rest). A custom
  widget calls these so it matches the toolkit. Title-bar box geometry comes from
  `CloseBoxRect`, `ZoomBoxRect`, and `IconifyBoxRect`, each empty unless the
  window carries the matching flag.
- `TSystem7Theme: TTheme` - the classic System 7 look. Create one and hand it to
  the app: `theme := TSystem7Theme.Create;`.
- `TWinXpTheme: TTheme` - the Windows XP (Luna) look: a blue gradient title bar
  with a right-side red close button, beige controls, gradient button faces, and
  sunken white wells.
- `PgMakeTheme(name): TTheme` - make a theme from a name for the `theme` config
  key. `winxp` gives the XP theme; `system7`, an empty string, or anything else
  gives System 7. The caller frees the result. Typical use:
  `theme := PgMakeTheme(cfg.GetApp(PgAppName, 'theme', 'system7'));`.

## pghost and pghostsdl

`pghost` is the native-window seam. `TWindowHost` is the abstract host: it opens
and closes OS windows, hands out a `TCanvas` per window, presents frames, reports
events through `PollEvent`, and runs hit testing for drag and resize. An app does
not call it directly; `TApp` drives it. A hit test returns a `TPgHitKind`: `phDrag`
over the title, a `phResize*` over an edge or corner, `phIconify` over the iconify
box, else `phNormal`.

`pghostsdl.TSdlHost: TWindowHost` is the SDL3 implementation:

- `constructor Create(fontSize: LongInt)` - the default-font host. It finds a
  system font through `PgFindFont`.
- `constructor Create(const fontPath: String; fontSize: LongInt)` - a host with
  an explicit font file.
- `property Ready: Boolean` - false when SDL or the font failed to start. Check it
  before using the host.
- `function SaveShot(id, path): Boolean` - write a window's pixels to a BMP, used
  by the headless screenshot tests.

## pghostembed, pgwm, and pgsubcanvas

The embedded backend hosts many PGUI windows inside one surface a game owns.

- `pghostembed.TEmbeddedHost: TWindowHost` - `constructor Create(base: TCanvas;
  surfW, surfH)` draws into the caller's surface canvas. It opens no OS window:
  `CanvasOf` returns a `TSubCanvas` onto the surface, `PushEvent(ev)` feeds one raw
  surface event (surface pixels), `PollEvent` returns window-local events after the
  window manager has seen them, and `PaintOrder` gives the shell the back-to-front
  order (iconified windows excluded). `property Wm` exposes the manager.
  `DrawDecorations(theme)` composites the manager's decorations over the windows
  after `PaintAll`: the focus ring, the icon strip of iconified windows along the
  bottom (click a slot to restore), and the snap preview outline during a drag.
  Ctrl+Tab (push a key event) cycles the focus. `property StripHeight` is the strip
  height, to keep content clear of it.
- `pgwm.TWindowManager` - the in-surface window manager, pure geometry: `AddWindow`,
  `RemoveWindow`, `SetBounds`/`GetBounds`, `SetHitTest`, `BringToFront`,
  `WindowAt`, `TopWindow`, `FrameByZ`, and the `MouseDown`/`MouseMove`/`MouseUp`
  interaction that raises, moves, and resizes. It names no host or canvas. For
  window-manager comforts it also carries: `SetSurface(w, h)`; the window states
  (`StateOf`, `Maximize`, `Iconify`, `Restore`, `Iconified`), a toggle for
  maximize; a focus apart from the z-top (`Focus`,
  `SetFocus`, `CycleFocus(forward)`); and snapping on a drag to an edge
  (`SnapZoneAt`, `SnapRectFor`, `DragSnapZone`, `property SnapMargin`).
- `pgsubcanvas.TSubCanvas: TCanvas` - an offset-and-clip decorator over a base
  canvas, so an embedded window draws in window-local coordinates. `SetOrigin`
  moves it when the manager drags a window.

A program picks the backend by the units it names: `pghostsdl` with `pgfontnative`
for the native build, or `pghostembed` with `pgfontembed` for an embedded one. See
`examples/embedded.pas`.

## pginput and pgembed

For driving the embedded host from a game engine (its own renderer, no SDL). See
`docs/embedding.md` for the full flow and `examples/enginedemo.pas`.

`pginput` turns an engine's input into the events the host feeds on:

- `PgKeyFromChar(c): LongInt` - an ASCII character to the USB HID usage id the seam
  names (`pghost` promises a few: `PgKeyReturn`, `PgKeyEscape`, `PgKeyTab`, the
  arrows; `pginput` names more: `PgKeySpace`, `PgKeyBackspace`, `PgKeyDelete`,
  `PgKeyHome`, `PgKeyEnd`, `PgKeyPageUp`, `PgKeyPageDown`, `PgKeyF1`..`PgKeyF12`).
- `PgKeyFromGlfw(key): LongInt` - a GLFW key code to that id. raylib shares GLFW's
  numbering, so the one mapper covers both. Returns 0 when nothing fits.
- Event constructors: `PgMouseDownEv`, `PgMouseUpEv`, `PgMoveEv`, `PgWheelEv`,
  `PgKeyDownEv`, `PgKeyUpEv`, `PgTextEv`, `PgQuitEv`. A typed character is a
  `PgKeyDownEv` (for shortcuts and editing keys) plus a `PgTextEv` (the character).

`pgembed.TEmbeddedUI` wraps the host and the shell so a frame is a few calls:

- `constructor Create(surface: TCanvas; theme; surfW, surfH)` - builds the host and
  the app over the surface; frees them, but not the surface or theme.
- `Feed(ev)` - push one surface event. `Pump` - drain them into the widgets.
- `Paint(backdrop)` - clear to a colour, paint the windows, then the decorations.
  `PaintOver` - the same without clearing, for a GUI over a scene already drawn.
- `Alive: Boolean` - false once the last window closes. `property App`, `property
  Host` - the shell and host, for building windows and reading state.

## pgfontfind

- `function PgFindFont(const prefer: String = ''): String` - a readable TTF path,
  or `''`. It tries `PGUI_FONT`, then fontconfig (`fc-match`), then an asset beside
  the executable, then common system paths.

## pgui

The widget set. The base and the layout container come first, then the controls,
then windows and dialogs.

### Events and keys

- `TNotifyProc = procedure(sender: TWidget)` - the shape of every widget event.
- `TMenuCommandProc = procedure(sender: TWidget; command: LongInt)` - a window's
  menu-command handler.
- `TUIEvent` - one input event: `Kind`, `Pos`, `Button` (0 left, 1 middle, 2
  right), `Key` (a USB HID scancode), `Wheel`, `Text`, `Shift`, `Ctrl`, and
  `Handled`. A custom widget sets `Handled := True` to consume a key or wheel.
- Key constants: `UIKeyTab`, `UIKeyReturn`, `UIKeyEscape`, `UIKeySpace`,
  `UIKeyBackspace`, `UIKeyHome`, `UIKeyEnd`, the arrows, and the letter codes for
  the Ctrl shortcuts (`UIKeyA`, `UIKeyC`, `UIKeyV`, `UIKeyX`, `UIKeyY`, `UIKeyZ`).

### TWidget

The base class: ownership, bounds, hit testing, painting, and events.

- `constructor Create(AParent: TWidget)` - registers with the parent, which then
  owns and frees it.
- Tree: `AddChild(w)`, `RemoveChild(w)` (detach without freeing), `ChildCount`,
  `Child[i]`, `Parent`, `Root`.
- Geometry: `AbsRect` (window-pixel rect), `SetBounds(l, t, r, b)`, `Bounds`,
  `HitTest(p)`.
- Layout: `Measure(cv): TPoint` (preferred size), `Arrange(r, cv)` (place self and
  children), `SetPreferred(w, h)`, `MinW`, `MinH`, `Grow`, `AlignFill`. Override
  `Measure` for a non-default size, `Arrange` only for a container.
- Paint: `Paint(cv, theme)` (self then children), `Draw(cv, theme)` (self only,
  the one to override). Drawing uses `AbsRect`.
- Focus: `AcceptsFocus: Boolean` (override, return True to join the Tab order),
  `IsFocused`.
- Input (all overridable, all `var e: TUIEvent`): `OnMouseDown`, `OnMouseUp`,
  `OnMouseMove`, `OnMouseWheel`, `OnKeyDown`, `OnTextInput`.
- `Data: Pointer`, `Visible`, `Enabled`.

### TBox

A layout container. Lays children along one axis.

- `constructor Create(AParent: TWidget; ADir: TBoxDir)` - `bdRow` or `bdColumn`.
- `Pad` (all four insets), `PadLeft`/`PadTop`/`PadRight`/`PadBottom`, `Gap`,
  `Pack` (`bpStart`/`bpCenter`/`bpEnd`), `Align` (`baStart`/`baCenter`/`baEnd`/
  `baStretch`), `Dir`.
- A child fills with its own `Grow` (a main-axis weight) and `AlignFill` (fill
  both axes).

### Layout spacing and fitting a window

Two rules keep padding consistent across a variety of window content, so a
hand-built window reads like the dialogs instead of every caller inventing its
own numbers.

- Standard spacing constants: `PgPad` (16, the inset from a window or dialog
  frame to its content), `PgGap` (12, between stacked content groups),
  `PgGapSmall` (8, between closely related rows), `PgButtonGap` (10, between the
  buttons in a button row). The dialogs use these; use them for a hand-built
  window too. The usual shape is a column box filling the content with
  `Pad := PgPad; Gap := PgGap`, and a button row with `Gap := PgButtonGap`.
- `TWindow.FitContent(cv, minWidth = 0, minHeight = 0)` sizes the window so its
  content area equals the content's measured preferred size, keeping the chrome
  and menu inset. So the outer padding holds whatever the content is, instead of
  it spilling past a guessed window size. Measure with any canvas that reports
  the right text metrics (the window's own, or a `TMemCanvas` over the same font
  if you want the window to open already at the fitted size). The dialogs and
  modals already size to their content this way; `FitContent` gives a plain
  `TWindow` the same behaviour.

### Containers and panels

- `TPanel: TBox` - a box that draws a themed background and frame. `Transparent`
  drops the drawing and uses it only to group.
- `TGroupBox: TBox` - a captioned, etched frame. `Caption`. Children stack below
  the caption band.
- `TScrollView: TScrollArea` - a scroll area whose content is a widget tree. Add
  widgets to `Content` (a `TBox`).
- `TTabView` - a tab strip over panes. `AddPane(caption): TBox` returns the pane to
  fill; `Count`, `Selected`, `OnChange`.
- `TSplit` - two panes with a draggable sash. `Create(parent, theme, dir)` with
  `spLeftRight` or `spTopBottom`; `PaneA`, `PaneB` (each a `TBox`), `Ratio` (in
  thousandths), `SashSize`, `MinSize`, `OnChange`.

### Simple controls

- `TLabel` - static text. `Create(parent, caption, l, t)`; `Caption`, `TextColor`.
- `TButton` - `Create(parent, caption, l, t, w, h)`; `Caption`, `IsDefault`,
  `Tag`, `OnClick`, `Pressed`.
- `TCheckBox` - `Create(parent, theme, caption, l, t)`; `Checked`, `OnChange`.
- `TRadioGroup` - `Create(parent, theme, l, t)`; `AddItem(s)`, `Count`,
  `ItemText(i)`, `Selected`, `OnChange`.
- `TSpinner` - a number box. `Create(parent, theme, l, t, w, h)`;
  `SetRange(min, max)`, `Value`, `Step`, `Min`, `Max`, `OnChange`.
- `TSlider` - `Create(parent, orient, theme)` with `soVert`/`soHoriz`;
  `SetRange(min, max)`, `Value`, `Step`, `OnChange`.
- `TProgressBar` - a determinate, horizontal value display, output only (no focus,
  no mouse). `Create(parent, theme)`; `SetRange(min, max)`, `Value`. The look comes
  from the theme (`DrawProgress`). For a different shape, color, or motion, write
  your own widget instead; see `examples/gamebars.pas`.
- `TCombo` - a drop-down. `Create(parent, theme, l, t, w, h)`; `AddItem(s)`,
  `Count`, `ItemText(i)`, `Selected`, `OnChange`.
- `TTabBar` - a bare tab strip. `AddTab(s)`, `Selected`, `OnChange` (use `TTabView`
  for tabs plus panes).

### Text input

- `TTextField` - a single editable line. `Create(parent, theme, l, t, w, h)`;
  `Text`, `SetText(s)`, `MaxLen`, `IsInputLine`, `ForceFocus`, `Edit` (the
  `TTextEdit`), `OnChange`, `OnAccept` (Return).
- `TInputLine: TTextField` - a command line whose Return fires `OnAccept` then
  clears.
- `TTextArea: TScrollArea` - a wrapping multi-line box. `Text`, `SetText(s)`,
  `VisLineCount`, `VisLineText(i)`, `Edit`, `OnChange`.
- `TEditor: TTextArea` - a non-wrapping code editor with a row API: `LineCount`,
  `LineText(i)`, `CaretLine`, `CaretCol`, `GotoLineCol(line, col)`,
  `ApplyStyles(runs)` (syntax colours from `pgsyntax`), `ClearStyles`. It turns on
  the horizontal bar, so a long line pans into view as the caret reaches it.
- `TFindBar: TBox` - a find bar bound to an editor. `Create(parent, theme, editor)`;
  `Live`, `FindNext`, `FindPrev`, `MatchCount`, `Query`.

### Lists and grids

- `TList: TScrollArea` - a scrolling list of text rows. `AddItem(s)`, `Clear`,
  `Count`, `ItemText(i)`, `Selected`, `SetSelected(v)`, `Deselect`, `OnSelect`,
  `OnActivate` (double click or Return).
- `TTable: TScrollArea` - a sortable, column table.
  `AddColumn(title, width, grow, align, numeric): LongInt`,
  `AddRow(cells): LongInt` (returns a stable Id), `Clear`, `RowCount`,
  `ColumnCount`, `CellAt(row, col)`, `RowId(row)`, `SetRowTag`/`RowTag`,
  `SortBy(col)`, `SelectId(id)`, `Selected`, `SortColumn`, `SortAscending`,
  `OnSelect`, `OnActivate`. Selection follows a row's Id across a sort.
- `TTree: TScrollArea` - an outline. Build under `Root` (a hidden node);
  `TTreeNode.AddChild(caption)` returns a child, with `Caption`, `Tag`, `Expanded`,
  `ChildCount`, `Child(i)`. The tree has `Clear`, `Refresh`, `VisibleCount`,
  `SelectNode(n)`, `Selected`, `OnSelect`, `OnActivate`.
- `TIconView: TScrollArea` - a grid of labelled icon tiles.
  `AddItem(name, glyph, tag): LongInt`, `Clear`, `Count`, `ItemName(i)`,
  `ItemTag(i)`, `IsSelected(i)`, `SelectedIndex`, `SelectIndex(i)`,
  `BeginRename(i)` (inline edit), `Renaming`, `OnSelect`, `OnActivate`, `OnRename`.
- `TIconCell` - one labelled icon tile (a desktop shortcut).
  `Create(parent, theme, caption)`; `Caption`, `Glyph`, `Scale`, `Selected`,
  `OnSelect`, `OnActivate`.

### Inventory widgets

- `TItemSlot` - one engraved slot. `SetItem(glyph, name, count, tag)`,
  `ClearItem`, `Item`, `OnActivate`.
- `TItemGrid` - a grid of slots. `Create(parent, theme, count)`,
  `SetSlot(i, glyph, name, tag)`, `ClearSlot(i)`, `SlotCount`, `Item(i)`,
  `OnChange`.
- `TActionBar` - a numbered hot-bar. `SetSlot(...)`, `ClearSlot(i)`, `SlotCount`,
  `Item(i)`, `LastUsed`, `OnUse` (a click or a number key).

### Scrolling

- `TScrollBar` - `Create(parent, orient, theme)`; `SetRange(total, page)`,
  `Position`, `MaxPos`, `Total`, `Page`, `LineStep`, `OnScroll`.
- `TScrollArea` - the base behind the lists, tree, table, icon view, and text
  area. A subclass overrides `ContentExtent`, `LayoutContent`, `PaintContent`, and
  optionally `HeaderExtent`/`PaintHeader`. `ScrollTo(y)`, `ScrollY`. A subclass
  that overrides `ContentWidth` and opts into the horizontal bar also gets
  `ScrollToX(x)` and `ScrollX`, with a bottom gutter and a Shift-wheel to pan.

### TWindow

The top-level widget. One maps to one OS window.

- `constructor Create(theme, title, flags, w, h)` - usually built for you by
  `TApp.NewWindow`.
- `Content` - add widgets here.
- `Dispatch(e)` - route one event (the app calls it).
- `FocusNext(backward)` - Tab moves focus.
- Modals: `PushModal(m)`, `PopModal(m)`, `TopModal`, `ModalCount`. A modal calls
  these itself.
- `Resize(w, h)`, `SetTitle(s)`, `PerformLayout(cv)`, `ContentRect`,
  `MenuBarRect`.
- `FitContent(cv, minWidth = 0, minHeight = 0)` - size the window to its
  content's preferred size, keeping the chrome inset, so the outer padding holds.
  See "Layout spacing and fitting a window" above.
- `Title`, `Flags`, `Active`, `Focus`, `OnClose`, `OnZoom`, `OnCommand`.
- `Animated` - set True to opt into continuous repaint: `TApp.Run` marks the
  window dirty every frame, so a time-based widget animates with no events. Off by
  default; it paints a frame every `IdleMs` while set, so turn it on only while
  something moves. A widget reads the clock itself (`SysUtils.Now`); the toolkit
  keeps no timer. See `examples/gamebars.pas`.

### Modals and dialogs

- `TPopupMenu` - a floating context menu. `Create(theme)`;
  `AddItem(caption, command, enabled): TMenuItem`, `AddSeparator`,
  `ShowAt(win, x, y)`, `Close`, `IsOpen`, `OnCommand`.
- `TModal` - the base modal overlay. A subclass builds a child tree and names the
  default and cancel widgets. `ShowModal(win)`, `CloseModal`, `IsOpen`.
- `TDialog: TModal` - a titled dialog. `Create(theme, title)`; add controls to
  `Content`; `AddButton(caption, isDefault, isCancel): TButton` (wire its
  `OnClick`, then call `CloseModal`).
- `TNotice: TDialog` - an alert. `Create(theme, title, message, withCancel)`;
  `OnOK`, `OnCancel`. `ShowModal(win)` to show.

## pgapp

- `TMenuMode` = `(mmFrame, mmTop)` - the menu bar below each title bar, or one
  shared strip on top.
- `TApp` - the shell and the single event loop.
  - `constructor Create(host: TWindowHost; theme: TTheme)`.
  - `NewWindow(title, flags, w, h): TWindow`.
  - `SetMenu(w, bar)` - give a window a menu bar (the app takes ownership).
  - `CloseWindow(w)`, `Invalidate(w)`, `WindowCount`.
  - `Run` - the event loop; returns when the last window closes.
  - `Pump` - one loop iteration, for a host-embedded caller.
  - `Quit` - end the loop.
  - `Theme`, `MenuMode`, `IdleMs`.
- `PgMenuMode(setting): TMenuMode` - map a `menubar` config value (`frame`, `top`,
  or `auto`) to a mode; `auto`, empty, or unknown follow the platform.
- `PgAutoMenuMode: TMenuMode` - the platform default for `auto`: `top` on macOS and
  a global-menu Linux desktop, `frame` elsewhere.

## pgmenu

The menu model, shared by the menu bar and popup menus.

- `TMenuItem` - `Caption`, a `Command`, an `Enabled` flag.
- `TMenu` - `AddItem(caption, command, enabled): TMenuItem`, `AddSeparator`,
  `Items[i]`, `Count`.
- `TMenuBar` - `AddMenu(title): TMenu`, `Menus[i]`, `Count`.
- `TMenuView` - the drawing and hit-testing of a bar; the shell drives it. Most
  programs use `TMenuBar` through `TApp.SetMenu` and never touch the view.

## pgconfig

A reader for the git-style config file (`PgConfigFile`), used for the menu mode
and other settings.

- `TPgConfig` - `Create`, `CreateFromFile(path)`, `LoadFile(path)`,
  `Get(section, subsection, key, default)`, `GetFallback(...)`,
  `GetApp(app, key, default)` (a `[pgui]` setting with a per-app `[pgui "app"]`
  override), `GetValues(...)`, `Subsections(section)`, `GetPath(...)`, `ConfigDir`,
  `Loaded`.
- `PgExpandPath(p)`, `PgConfigDir`, `PgConfigFile`, `PgAppName(explicit)` (the app
  identity for `GetApp`: the explicit name, else the executable base name).

## pgtextedit

- `TTextEdit` - the text buffer behind the editing widgets: caret, selection,
  edit operations, undo and redo, and style runs. `SetText(s)`, `Text`, `Caret`,
  `Anchor`, `HasSelection`, `SelectionRange(out a, b)`, `SelectedText`,
  `Insert(s)`, `DeleteBack`, `DeleteForward`, the `Move*` navigators, `SelectAll`,
  `Cut`/`Copy`/`Paste`, `Undo`/`Redo`/`CanUndo`/`CanRedo`, `AddStyle`,
  `ClearStyles`, `StyleAt`, `MaxLen`.
- `TStyleRun`, `TRichStyle` - a coloured span and its attributes.
  `DefaultRichStyle`.

A program usually drives this through `TTextField`, `TTextArea`, or `TEditor`
rather than directly.

## pgsyntax

- `TSyntax` - a pluggable highlighter. `Create`, `SetPalette(p)`,
  `AddKeyword(kw)`, `SetKeywords(kws)`, `Highlight(text): TStyleRunArray`,
  `Palette`.
- `PascalSyntax: TSyntax` - a ready Pascal highlighter.
- `DefaultSyntaxPalette: TSyntaxPalette`.

Feed the output to `TEditor.ApplyStyles`.

## pgicons

Built-in glyphs and a bitmap glyph builder. The stock glyphs are vector-backed
(each references a `pgvec` icon), so they scale cleanly.

- `PgBuildGlyph(rows): TIconGlyph` - build a bitmap glyph from an array of pixel-row
  strings.
- `IconFolder`, `IconFolderOpen`, `IconDocument`, `IconApp`, `IconDisk`,
  `IconUp` - the stock glyphs.
- `IconForEntry(kind, name): TIconGlyph` - the right glyph for a filesystem entry.

## pgvec

The built-in vector icon set: monochrome stroke art cooked from CC0 SVGs into the
`.xvh` format and compiled in. Rendered natively through the canvas and anti-aliased
on any backend that can blend, so icons stay crisp and smooth at any size.

- `PgVecCount: LongInt` - how many icons are built in.
- `PgVecAt(i): PPgVecIcon` - the icon at an index, or `nil`.
- `PgVecFind(name): PPgVecIcon` - the icon by name (for example `folder`,
  `file-text`, `settings`, `user`), or `nil`.
- `PgDrawIcon(cv, icon, r, color)` - draw an icon scaled into a rect, aspect
  preserved and centered, stroked in one color.

## pgclip

- `ClipGet: String` - the clipboard text.
- `ClipSet(s)` - set the clipboard text.

## pgversion

- `PGUIVersion: String` - the version the program built against, for example
  `0.2.0` on a tagged build or `0.2.0-dev-g<sha>` otherwise. Generated from
  the `VERSION` file and the git tag at build time.

## pgfs

The filesystem model behind the Finder and the file dialog.

- `TFsKind` = `(fkFolder, fkFile)`; `TFsEntry` - a directory entry (`Name`,
  `Kind`, size, mtime).
- `TFsSortKey` = `(fsName, fsSize, fsKind, fsMTime)`.
- `TFsProvider` - the disk seam: `ReadDir`, `MakeDir`, `DirExists`, and `Roots`
  (the drive letters on Windows, empty elsewhere). `TRealFsProvider` walks the real
  disk; a synthetic subclass drives a test.
- `TFsModel` - the model. `Create(provider = nil)` (nil uses the real disk),
  `GoToPath(path)`, `Up`, `Refresh`, `SetSort(key, asc)`,
  `SetFilter(exts)`/`ClearFilter`, `MakeFolder(name)`, `ChildPath(name)` (a child's
  path, joined with the platform separator; a drive `C:` becomes `C:\`),
  `AtComputerRoot`, `AddPlace(name, path)`, `AddDefaultPlaces`,
  `PlaceCount`/`Place(i)`, `RecentCount`/`Recent(i)`, `Count`/`Entry(i)`, `Path`,
  `SortKey`, `ShowHidden`, `MaxRecent`.
- `FsComputerRoot` - the computer-root path: a drives view on Windows (where
  `GoToPath` accepts it and `Up` from a drive root lands on it), unused on Unix.
- `FsExt(name): String` - a file's extension.

## pgbrowse

The abstract browse model, so the Finder drives any data, not only files.

- `TBrowseModel` - a navigable collection. `Count`, `ItemName(i)`,
  `ItemIsContainer(i)`, `ItemIcon(i)`, `EnterItem(i)` (True if it navigated into a
  container, False for a leaf to open), `Up`, `LocationLabel`,
  `PlaceCount`/`PlaceName(i)`/`GoToPlace(i)`. For a details (table) view it also
  carries columns: `ColumnCount`, `ColumnTitle(c)`, `ColumnWidth(c)`,
  `ColumnRightAlign(c)`, and `ItemCell(i, c)`, defaulting to one left-aligned Name
  column whose cell is the item name, so a model overrides them only to show more
  fields. Subclass it for application data.
- `TFsBrowser: TBrowseModel` - adapts a `pgfs.TFsModel` to the model, supplying the
  file icons and the file columns (Name, Size, Kind). `Create(fs, ownFs = False)`;
  `Fs` is the wrapped model.

## pgfinder

- `TFinderWindow: TBox` - the Finder composite (an Up button, a location label, a
  places sidebar, and an icon grid over a `TBrowseModel`).
  `Create(parent, theme, model: TFsModel)` wraps a filesystem model;
  `Create(parent, theme, browse: TBrowseModel)` drives application data.
  `Reload`, `Navigate(path)` (filesystem only), `UpDir`, `SelectedName`, `Browse`,
  `Model` (the filesystem model, or nil), `View`, `Places`, `OnOpenFile`.
- `TBrowseTable: TBox` - a details (table) view of any browse model: the same Up
  button, location label, and places sidebar, but a `TTable` built from the model's
  columns instead of an icon grid. `Create(parent, theme, browse: TBrowseModel)`
  (the caller owns the model), `Reload`, `UpDir`, `SelectedItem` (the selected row's
  item index, or -1), `Browse`, `Table`, `Places`, `OnOpenItem`.

## pgfiledlg

- `TFileMode` = `(fmOpen, fmSave)`.
- `TFileDialog: TDialog` - the open/save composite.
  `Create(theme, model, mode)`, `AddFilter(caption, exts)`, `Navigate(path)`,
  `Mode`, `Model`, `ResultPath`, `Table`, `Places`, `PathField`, `Filter`,
  `OnAccept` (fires with `ResultPath`). Show it with `ShowModal(win)`.
