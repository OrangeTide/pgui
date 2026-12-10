# PGUI Roadmap

The toolkit has working chrome, a few widgets, menus in both modes, keyboard
focus with Tab traversal, a context popup, and the canvas, theme, and host
seams. This file plans the work from there to two headline components: a simple
editable rich-text area, and a Finder-style file-manager window in the System 7
style. Everything between builds those two from small reusable widgets.

The work is grouped into arcs. Each arc is a set of milestones that ship
together and leave the tree green. The order lets the two headline components
land as early as their prerequisites allow.

## Principles carried through the arcs

Drawn from a study of the birdie-gui C toolkit, and from what already works
here:

- Shared engines live in their own units, not inside a widget class. A program
  that does not use a widget does not pay for its engine.
- Data widgets are model-driven. The widget holds no copy of the data; it asks
  a small set of callbacks for count and contents on layout. Selection and
  expand state key off a stable id so they survive a refresh.
- One scroll helper, not one per widget. A list, a tree, a table, and an icon
  view share the same offset-plus-clip-plus-scrollbar code.
- Fix the gaps birdie left: its text widgets do not wrap and have no undo, and
  its layout has no measure pass. This plan adds all three.

## Arc 1 - Composition foundation

The architectural arc. Decided with the project owner: add a layout pass rather
than keep positioning every child by hand. Existing absolute-positioned widgets
keep working in a fixed mode.

- M1.1 Layout pass. Preferred size (`MinW`/`MinH`), a grow weight, anchor and
  pack, padding and gap, a top-down arrange, and a content-size query. A `TBox`
  row or column container.
- M1.2 `TPanel` and `TGroupBox`, trivial once layout exists.
- M1.3 `TScrollBar`, standalone, drag and wheel, firing a position callback.
- M1.4 A shared scroll helper: offset, clip, and a scrollbar gutter, reused by
  the scrollview, list, tree, and table.
- M1.5 `TScrollView`, a clipping viewport over a content panel.
- M1.6 `TSlider`, a normalized value with arrow-key drive.

## Arc 2 - Text input and the rich-text area

Delivers the first headline component. Needs only M1.1 ahead of it.

- M2.1 Host-seam text input: text-input events, clipboard get and set, and an
  IME caret rect, threaded through the canvas and host seams.
- M2.2 A text-edit engine unit: caret, selection, insert and delete, word
  movement, clipboard, scroll, a length cap, and password masking. Add undo and
  redo. It stays a unit, not a widget.
- M2.3 `TTextField` and `TInputLine`, single-line, over the engine.
- M2.4 `TTextArea`, multi-line, with soft wrap. Wrap keeps a break index
  recomputed on edit and on width change, and moves the caret by visual line.
- M2.5 Styled runs: a list of non-overlapping runs, each with a start, an end,
  style flags (bold, italic, underline, strike), and a foreground and
  background. A run carries a layer so a later highlight can sit over user
  style without erasing it. This is the simple rich text, layered onto the text
  area.

## Arc 3 - Selection and navigation widgets

- M3.1 Form controls: `TCheckBox`, `TRadioGroup`, `TSpinner`.
- M3.2 `TList`: selectable rows, single click to select, double click or Return
  to activate, on the shared scroll helper.
- M3.3 `TCombo`: a closed box that opens a floating list through the popup layer
  the menus already use.
- M3.4 `TTabBar` and `TTabView`: a tab strip plus overlapping panes, where
  switching hides and shows and costs nothing.
- M3.5 `TSplit`: two panes and a draggable sash, keeping its ratio across a
  resize, using the pointer capture that already exists.

## Arc 4 - Dialogs

- M4.1 A modal stack in the window and shell layer: a dimmed backdrop, Escape to
  close.
- M4.2 `TDialog`: a titled panel, a content column, and a right-aligned button
  row where the default button takes Return and the cancel button takes Escape.
  Field rows and groups.
- M4.3 `TNotice`: an alert built on the dialog.

## Arc 5 - Data views

- M5.1 An icon-and-label cell, and theme support for a two-tone glyph that
  inverts on selection, matching the desktop look.
- M5.2 `TTable`: columns with a fixed or growing width, alignment, and numeric
  sort, model-driven, with selection that survives a sort.
- M5.3 `TTree`: an indented outline with twisties and keyboard expand and
  collapse.

## Arc 6 - Filesystem and the Finder window

Delivers the second headline component.

- M6.1 A filesystem model unit, UI-free, over `SysUtils` directory walking:
  places, sort, an extension filter, a hidden toggle, make-folder, and recents.
  The platform calls sit behind a seam so a test injects synthetic entries. It
  has no widget dependency and can start alongside Arc 1.
- M6.2 An icon set: the monochrome glyphs of the desktop, as PGUI glyphs.
- M6.3 `TIconView`: a grid of icon cells with selection, rubber-band select,
  double-click to open, and inline rename through the text engine.
- M6.4 `TFinderWindow`: the composite. A menu bar, an icon-grid body in a
  scrollview, and an optional places sidebar, reading one node tree as its data
  model. The minimalist System 7 folder window.
- M6.5 `TFileDialog`: open and save, composed from the table, a list sidebar, a
  path field, a filter combo, the notice, and the filesystem model. It is the
  integration test for the stack below it.

## Arc 7 - Code editor and syntax

After the rich-text area. Optional.

- M7.1 `TEditor`: a row-API buffer with style runs for code, on the Arc 2
  engine.
- M7.2 A syntax unit: a state-machine highlighter returning spans, kept separate
  from the widget.
- M7.3 `TFindBar`: a live search bound to an editor.

## Arc 8 - Item widgets

Deferred, from the earlier roadmap. Lower priority than the two headline
components, but the tile draw from M5.1 feeds them.

- `TItemSlot` and `TItemGrid`: a tile grid with drag and drop between slots.
- `TActionBar`: a hotbar with a hotkey per slot.

## Arc 9 - Embedded backend and the meta window manager

The headline of the game-GUI origin, deferred until the native backend was
proven. In the native backend each PGUI window is a real OS window and the OS
window manager owns geometry, drag-move, resize, and stacking (handed off through
`SDL_SetWindowHitTest`). The embedded backend has none of that: many PGUI windows
live inside one surface a game owns, so PGUI has to manage them itself. This arc
builds that window manager and the embedded host.

- M9.1 The in-surface window manager, in the shell. Z-order and stacking of the
  app's windows, click-to-raise, title-bar drag to move a window within the host
  surface, and grow-grip resize, none of which the native path needs because the
  OS does them. The native backend keeps delegating to the OS WM; this logic is
  for the embedded case and is proven first through a headless harness that drives
  it without a real WM. Decide and record whether the native backend ever opts
  into the PGUI WM or always delegates.
- M9.2 `pghostembed`, the embedded host over one caller-supplied surface. It
  implements `TWindowHost` without opening any OS window: `OpenWindow` places a
  virtual window rect in the surface, `CanvasOf` hands back a clipped, offset
  sub-canvas onto the shared surface, `PollEvent` drains events the game feeds in,
  and `Present` composites. No `SDL_CreateWindow`.
- M9.3 The `stb_truetype` font scheme. A second glue (`csrc/pgfont_stb.c`) behind
  the existing flat C API (`csrc/pgfont.h`), bound as a `pgfontembed` unit, so a
  game links no FreeType. One glue links per build.
- M9.4 The backend-select build flag. A compile-time define picks `pghostembed`
  plus `pgfontembed` over the native pair, with Make targets for each build. This
  settles the "Build flags" open question and the backend-select `TBD` in
  DESIGN.md.
- M9.5 An embedded example and test: one SDL window hosting several PGUI windows
  the PGUI WM stacks, raises, moves, and resizes, verified headless like the rest
  of the suite.

## Dependency spine

Arc 1 unblocks all. Arc 2 is independent after M1.1. The Finder in Arc 6 needs
Arc 1, the list in Arc 3, and the icon cell and table in Arc 5. The file dialog
needs Arcs 2 through 5. The filesystem model (M6.1) and the icon set (M6.2) have
no widget dependency and can run alongside Arc 1. Arc 9 needs the whole widget
core and the shell (Arcs 1 through 8), since it hosts the finished windows inside
a surface; its one genuinely new piece is the window manager in M9.1.
