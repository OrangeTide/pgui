# PGUI Roadmap

When this plan began, the toolkit had working chrome, a few widgets, menus in
both modes, keyboard focus with Tab traversal, a context popup, and the canvas,
theme, and host seams. This file planned the work from there to two headline
components: a simple editable rich-text area, and a Finder-style file-manager
window in the System 7 style. Everything between builds those two from small
reusable widgets.

The work is grouped into arcs. Each arc is a set of milestones that ship
together and leave the tree green. The order lets the two headline components
land as early as their prerequisites allow.

**Status.** Every arc below is built, Arcs 1 through 26, and the tree is green.
What remains is deferred detail, noted per arc: HiDPI on the OS-native backends
(they run at 1x), a GitHub Action that attaches the lite bundle to a release, and
a macOS app bundle. The arcs are kept here as the record of how the toolkit was
built and why.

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

## Arc 9 - Embedded backend and the meta window manager (done)

The headline of the game-GUI origin, deferred until the multi-window backend was
proven. In the multi-window backend each PGUI window is a real OS window and the OS
window manager owns geometry, drag-move, resize, and stacking (handed off through
`SDL_SetWindowHitTest`). The embedded backend has none of that: many PGUI windows
live inside one surface a game owns, so PGUI manages them itself. This arc built
that window manager and the embedded host. Done.

- M9.1 (done) The in-surface window manager, `pgwm`. A standalone
  `TWindowManager`, pure geometry: the z-stack, click-to-raise, title-bar
  drag-move, and edge or corner resize with a minimum-size clamp, with no host or
  canvas so `tests/wm.pas` drives it headless. Decided and recorded (DESIGN.md):
  the multi-window backend always delegates to the OS WM and never opts into `pgwm`;
  `PaintOrder` returns empty there, so the multi-window path is unchanged.
- M9.2 (done) `pghostembed`, the embedded host over one caller-supplied `TCanvas`.
  It opens no OS window: `OpenWindow` cascades a virtual window rect, `CanvasOf`
  hands back a `TSubCanvas` (offset-and-clip decorator) onto the shared surface,
  `PushEvent`/`PollEvent` run raw surface events through the manager and return
  window-local ones, and `Present` is a no-op since the game presents the surface.
  `TApp.PaintAll` paints in the host's `PaintOrder`. `tests/embed.pas` drives the
  whole path headless through `TApp`.
- M9.3 (done) The `stb_truetype` font scheme. `csrc/pgfont_stb.c` behind the flat
  C API (`csrc/pgfont.h`), a vendored public-domain `stb_truetype.h` compiled in,
  bound as `pgfontembed`, so a game links no FreeType. One glue per build;
  `tests/fontstb.pas` renders through it.
- M9.4 (done) The backend select. A program picks the backend by the units it
  names and the one glue object its Make rule links, not a global define; the
  `example-embedded` rule links the stb glue and the multi-window rules link FreeType.
  This settles the "Build flags" question and the backend-select `TBD`.
- M9.5 (done) `examples/embedded.pas`: one SDL window hosting three PGUI windows
  the manager stacks, raises, moves, and resizes, with stb text over a desktop.
  Verified headless through its `--shot` and the `tests/embed.pas`/`tests/wm.pas`
  logic checks.

## Arc 10 - Versioning cleanup

One authoritative version, surfaced in the library, the docs, and the build. This
replaces the stale claim in DESIGN.md that the version "derives from the git tag",
which was never built.

- M10.1 A tracked `version.mk` as the single source of truth, with the git tag
  only refining it, so a vendored or tagless tree still produces a sane string. A
  `release-check` target that fails when `version.mk` and the tag disagree.
- M10.2 A `PGUIVersion` constant in the library (a small generated include kept in
  step with `version.mk`, not a hand-edited duplicate), so a program can report
  the version it built against.
- M10.3 Thread the version through the docs and the build: the man page `.TH`
  line, the README, and the CHANGELOG (its Unreleased entries move under the
  tagged version when one is cut). Correct the DESIGN.md build note to the real
  scheme.

## Arc 11 - Windows port (done)

PGUI builds and runs on Windows, tested under Wine so the suite needs no Windows
host. macOS stays deferred (see DESIGN.md Non-Goals). M11.1 through M11.5 are done,
so the whole suite, the Finder, and the file dialog run on Windows.

- M11.1 (done) Cross-build to Win64 with FPC's own backend and the installed win64
  RTL. SDL3 links by import (no import library); `SDL3.dll` is fetched from the SDL
  release at build time and never committed.
- M11.2 (done) Font discovery on Windows. `pgfontfind` gained a Windows branch (the
  system Fonts directory, then the bundled asset); fontconfig and the Unix paths are
  Linux-only. `PGUI_FONT` still overrides.
- M11.3 (done) Run the suite under Wine. `make wine-check` cross-builds the logic
  tests, the SDL3 binding, and the GUI render tests, and runs them under Wine (the
  render tests under Xvfb with the software renderer, which reads back where the D3D
  path does not). FreeType is built static for Win64 with mingw; the glue links the
  same way as the multi-window build. A CI `wine` job runs it.
- M11.4 (done) The chrome renders under Wine: `hostwin --shot` draws the System 7
  frame and FreeType text through the cross-built stack, confirmed from the shot.
  The OS-driven drag-move and resize path (`SDL_SetWindowHitTest`) is not exercised
  by the headless shot, the same limit the Linux check records for a synthetic
  pointer.
- M11.5 (done) Windows filesystem support, so the Finder and file dialog work on
  Windows. `pgfs` gained a computer root (`FsComputerRoot`) that lists the drive
  letters through a new `TFsProvider.Roots`, a `ChildPath` that joins with the
  platform separator and turns a drive like `C:` into the root `C:\`, and an `Up`
  that steps from a drive root back to the drives view. `AddDefaultPlaces` reads
  `USERPROFILE` on Windows. The Finder and file dialog join through `ChildPath`
  instead of a raw separator, and their tests are path-neutral (a `P()` helper maps
  `/` to the native separator), so both are back in the Windows render set. A
  Windows-only block in `tests/fs.pas` checks the drives view under Wine.

Arc 11 is complete. Independent of Arc 9; needs only the multi-window backend (Arcs 1
through 8).

## Arc 12 - Auto menu-mode detection (done)

The `auto` menu mode resolves from the platform instead of always falling back to
`frame`. Done.

- M12.1 (done) A shared resolver in the shell, `PgMenuMode`, so a program maps a
  `menubar` value to a mode in one line, through `TPgConfig.GetApp` for the per-app
  fallback, without reimplementing the rule. The gallery uses it.
- M12.2 (done) Platform detection, `PgAutoMenuMode`: a Linux desktop that
  advertises the DBus app-menu registrar resolves to `top` (asked through `gdbus`),
  macOS to `top` (the branch exists though macOS is deferred), Windows and the rest
  to `frame`. Only the mode is chosen; the system-bar integration stays a non-goal.
- M12.3 (done) A `menumode` test over the values, the platform default, and the
  per-app override, in `make check` and the Wine run.

## Arc 13 - Windows XP theme (done)

A second theme behind the `TTheme` seam, the Luna look, to prove the seam carries
a genuinely different style and to pair the System 7 desktop with a retro XP one.
Done.

- M13.1 (done) Investigated. Luna needs over System 7: vertical gradients (title
  bar, button faces, scrollbar thumb), a blue palette, a right-side red close
  button, and `+`/`-` tree boxes. Decision: the gradients compose from rows of
  `FillRect` inside the theme, so the canvas seam needs nothing new (M13.3 adds
  nothing). Rounded corners and the glossy glass highlight are out of reach of the
  rectangle-and-line canvas (no arc, no blend-aware fill) and are omitted; the
  gradients and the palette carry the look.
- M13.2 (done) `TWinXpTheme` implements every `TTheme` metric, `Draw*`, and the
  chrome geometry, with a `VGrad` row-gradient helper and a `Bevel` edge helper.
  `PgMakeTheme(name)` selects it from the `theme` config key (`winxp`, else
  System 7); the gallery example reads it through `cfg.GetApp(PgAppName, 'theme',
  'system7')`.
- M13.3 (done, empty) Not needed: M13.1 found the primitives enough, so no canvas
  change.
- M13.4 (done) `tests/winxp.pas` renders a widget gallery (chrome, checkbox, radio
  group, spinner, field, slider, buttons) under the XP theme to `build/winxp.bmp`,
  and checks the factory; wired into `check` and the Wine GUI set. The gallery
  example also renders under the theme with `theme = winxp` in the config.

## Arc 14 - Config subsection overrides

A `[pgui "app"]` subsection overrides the general `[pgui]` section, so a user
keeps common settings in `[pgui]` and tweaks one app without copying the rest.
The reader already resolves subsection-first (`TPgConfig.GetFallback` checks
`[section "sub"]`, then `[section]`, then the default); what is missing is an app
identity and PGUI's startup using it, since the shell reads `[pgui]` with an empty
subsection today.

- M14.1 An app identity the lookup keys on. The app supplies a name at startup;
  with none, fall back to the `ParamStr(0)` basename. Decide the source and where
  it is set.
- M14.2 Route PGUI's own startup settings (`menubar`, `theme`) through
  `GetFallback` with that identity, so `[pgui "myapp"]` overrides `[pgui]`.
- M14.3 Settle and document the resolved key list and the override order in the
  DESIGN config section, closing the open question and the `TBD`.
- M14.4 A test over override, fallback, and default for a named app.

Independent; needs only `pgconfig` and the shell, both built.

## Arc 15 - Horizontal scrolling in the text views (done)

The non-wrapping editor can reach text past the right edge. Today `TEditor` breaks
lines only at newlines, so a long line runs off the right with no way to scroll to
it; `TScrollArea` carries a vertical bar only. (`TTextField` already scrolls
itself, and `TTextArea` wraps, so neither needs this.) Done.

- M15.1 (done) An opt-in horizontal bar in `TScrollArea` (`FHScroll`), a bottom
  gutter mirroring the vertical one, off by default so the wrapping views keep
  only the vertical bar. The viewport shrinks for whichever bars show.
- M15.2 (done) `TTextArea.ContentWidth` reports the widest line, and `TEditor`
  (which sets `FHScroll`) paints offset by `ScrollX`, mapping a click's x through
  the offset in `OnMouseDown` and `OnMouseMove`.
- M15.3 (done) The caret follows horizontally: `EnsureCaretVisibleH` runs on every
  key move and on an edit, so Left, Right, Home, and End keep the caret in view,
  and a Shift-wheel pans.
- M15.4 (done) `tests/hscroll.pas`, a stub-canvas logic test for a long line: the
  caret reaches the end, `ScrollX` leaves zero, and a click at the left visible
  edge lands well into the line rather than on the first character.

Built on the scroll area and the text engine (Arcs 1 and 2); independent of the
other pending arcs.

## Arc 16 - Abstract-data browser (generalize the Finder) (done)

The Finder is a file browser, but nothing about browsing, selecting, and entering
a tree of named items is specific to files. The same widget now drives a list of
contact entries, configured profiles, or a game's inventory. `TFinderWindow` was
welded to `TFsModel` and read `TFsEntry` directly; this arc lifted it onto an
abstract collection model, with the filesystem as one implementation. Done.

- M16.1 (done) The abstract browse model, `pgbrowse.TBrowseModel`: an item has a
  display name, a container flag (enter) versus leaf (open), and an icon glyph, and
  the model navigates by `EnterItem`/`Up`, a `LocationLabel`, and places
  (`PlaceCount`/`PlaceName`/`GoToPlace`). Decided and recorded (DESIGN.md): an
  adapter, `TFsBrowser`, wraps `TFsModel` rather than refactoring `pgfs`, so `pgfs`
  stays UI-free (no theme or icon dependency) and the icon mapping lives in the
  adapter. The file behavior did not regress.
- M16.2 (done) The Finder over the abstract model. `TFinderWindow` binds a
  `TBrowseModel`, reading an item's name, container flag, and icon rather than a
  `TFsEntry`. A convenience constructor still takes a `TFsModel` and wraps it in a
  `TFsBrowser`, and the `Model` property returns the underlying filesystem model, so
  the file browser and its shot are unchanged. The icon comes from the item.
- M16.3 (done) Generic columns, so a details view reads any model's fields.
  `TBrowseModel` gains a columns seam: `ColumnCount`, `ColumnTitle`, `ColumnWidth`,
  `ColumnRightAlign`, and `ItemCell`, defaulting to a single Name column so a model
  overrides them only to show more. `TFsBrowser` supplies the file columns (Name,
  Size, Kind), and the file dialog's table now reads the model's columns instead of
  hardcoding them. `pgfinder.TBrowseTable` is a details (table) view of any browse
  model, the same navigation as the Finder but rows and columns from the model, so a
  contacts, profile, or inventory model shows its own fields. `tests/browse.pas` and
  `examples/inventory.pas` drive it with a three-column (Name, Type, Qty) inventory.
- M16.4 (done) `tests/browse.pas` drives the Finder over a synthetic in-memory
  inventory with no disk, entering a category, opening a leaf, a place jump, and up.
  `examples/inventory.pas` shows the Finder over a game inventory under SDL, with a
  `--shot`. Both prove the widget is data-agnostic.

Built on the Finder (Arc 6) and the icon view (Arc 5); independent of the other
arcs.

## Arc 17 - Window-manager friendliness (done)

The embedded window manager (Arc 9) moves, resizes, and raises windows, but a
game that hosts PGUI windows still lacks the comforts a desktop expects:
iconify and maximize, keyboard window switching, and snapping a window to an
edge. This arc fills that in. It is an embedded-backend arc: the multi-window backend
delegates all of this to the real OS window manager and gains nothing here, so
the whole arc lives in `pgwm`, `pghostembed`, and the chrome. The seam stays
pure geometry where it can, so the state machine and the snapping are headless
tested, and the host and theme only add compositing and hit targets on top.

Decision to record in DESIGN: the multi-window host never opts into any of this; only
the embedded host manages its own windows, as with the rest of `pgwm`.

- M17.1 Window states in the WM (done). `pgwm.TWindowManager` gains a per-frame state
  (`wsNormal`, `wsCollapsed`, `wsMaximized`, `wsIconified`) and the moves between
  them. Collapse is the System 7 window-shade: roll the window up to its title bar
  and back. Maximize fills the workspace and remembers the normal bounds; the
  maximize action again restores those bounds (a toggle). Iconify turns the window
  into an icon, hiding it from the workspace; restoring it (by clicking its icon,
  M17.4, or by cycling focus to it, M17.2) returns it to its prior state and
  bounds. The WM learns the surface size (`SetSurface(w, h)`) so maximize has an
  extent to fill. A collapsed window keeps its title-bar hit area but reports its
  rolled-up height to the compositor; an iconified window drops out of the window
  paint and hit set (it shows only in the icon strip). Headless tested in
  `tests/wm.pas`.
- M17.2 Focus distinct from z-top (done). The WM tracks a focused window separately from
  the topmost paint, so an always-on-top palette can sit above the focused window
  without stealing its active look. API: `Focus`/`SetFocus`, and the active or
  inactive chrome (`TWindowChrome.Active`, already present) follows focus, not the
  paint order. `CycleFocus(forward)` raises and focuses the next window, for the
  keyboard path in M17.4. The cycle list includes iconified windows: cycling to one
  restores it from its icon, so the keyboard reaches every window, hidden or not.
- M17.3 Snap and tile on drag (done). During a move drag, a pointer that reaches a
  surface edge snaps the window to a half (left or right edge), a quadrant
  (corner), or the full surface (top edge), with a snap-zone threshold and a
  restore when the drag pulls back out. Pure geometry in `pgwm`, so the snap
  targets and the hysteresis are headless tested with no compositor.
- M17.4 Chrome and compositor (done). The title bar gains a collapse box and an iconify
  box, with new hit kinds (`phCollapse`, `phIconify`) the hit test returns and
  both themes (`TSystem7Theme`, `TWinXpTheme`) draw. The embedded compositor
  (`pghostembed`) draws a focus ring on the focused window via the theme's
  `DrawFocusRing`, shows iconified windows as a clickable strip of icons along a
  surface edge that restores a window on click, routes the box clicks to the WM,
  and maps a window-cycle key (Ctrl+Tab, or Cmd+backtick where that reads better)
  to `CycleFocus`. A snap preview outline follows M17.3 during a drag.
- M17.5 Example and tests (done). `examples/embedded.pas` grows into a small
  window-manager playground: several windows a visitor can collapse, maximize,
  iconify to the strip, cycle with the keyboard, and snap to the edges, under one
  SDL surface, with a `--shot`. `tests/wm.pas` and `tests/embed.pas` cover the new
  states, focus, cycling, and snapping. DESIGN, `docs/reference.md`, and the
  CHANGELOG record the arc.
- M17.6 Show the two faces of the toolkit (done). Cap the arc with fresh screenshots and
  a README pass that makes it plain to a GitHub visitor that PGUI is both a desktop
  GUI toolkit and an engine a game embeds: the multi-window backend for a standalone
  System 7 app, and the embedded backend for PGUI windows composited inside a
  game's own surface. Capture the embedded playground (and the desktop examples)
  to images, and write the README embedded-usage section around them so the dual
  use is obvious above the fold.

Built on the embedded backend and the window manager (Arc 9) and the chrome and
themes (Arc 1, Arc 13); independent of the other arcs. Multi-window backend unaffected.

## Arc 18 - Vector icons (done)

The icon set is the last machine-authored art in the toolkit: `pgicons` builds its
glyphs from ASCII art in source, and they are bitmaps, so they do not scale. This
arc replaces them with a native monochrome vector pipeline, so icons are drawn from
human-made art (CC0 and similarly licensed) and stay crisp at any size.

The shape of it, decided with Jon:

- A small embedded vector format, `.xvh` (X Vector Header), in the style of `.xbm`:
  a C header that compiles into the project. Where `.xbm` stores pixels, `.xvh`
  stores strokes (polylines in a normalized box), monochrome. The cooked `.xvh`
  art is committed to the repo.
- A host tool `svg2xvh` (in C, since it is a build-time tool) converts an SVG to an
  `.xvh` header. It may depend on a third-party SVG parser; it uses vendored
  `nanosvg.h` (zlib, single-header, the stb pattern), flattening the SVG's curves
  to polylines at conversion.
- The art compiles in the way the font glue already does: a `.c` includes the
  `.xvh` headers and exposes a flat C API, built to a `.o` and linked into Pascal
  with `{$L}` and `external`.
- Rendering is native and scalable: the canvas gains one primitive (a filled convex
  polygon), and the icon runtime flattens an `.xvh` path, expands each stroke
  segment to a quad of the scaled stroke width, and fills it. Non-antialiased and
  crisp, which suits the spare look, and it draws at any size.

Licensing: Jon authorized PD, CC0, and the SVG Repo license for icons here. A
`CREDITS.md` points to the original authors as a courtesy. Sources: the CC0 set in
`REF/orangetide.neocities.org/icons/`, with gaps filled from the SVG Repo
collections (operating-system monocolor, monochrome-common, commonly-used-line,
file-folder-and-email) and the PandaSuite free navigation icons.

- M18.1 (done) The `.xvh` format and the `svg2xvh` tool. Vendor `nanosvg.h`, define the
  `.xvh` header layout (a monochrome stroke icon: a viewBox, a default stroke
  width, and a list of polyline subpaths), and write the C tool that parses an SVG,
  flattens its paths, and emits the header. Prove it on a few icons.
- M18.2 (done) The canvas vector primitive. Add a filled convex polygon (`FillPoly`, a
  triangle fan) to `TCanvas`, implemented in the SDL canvas (`SDL_RenderGeometry`),
  forwarded by the sub-canvas, and a no-op in the stub. A test covers it.
- M18.3 (done) The vector icon runtime. A `pgvec` unit binds the compiled `.xvh` data
  through the C glue, and a stroke renderer flattens a path, expands it to
  scaled-width quads, and fills them through the canvas, drawing an icon into any
  target rect. Headless and visual tests.
- M18.4 (done) Cook and commit the icon set. Convert the orangetide CC0 icons to
  `.xvh` (the full 28-icon line set), commit them, wire the build (the `.xvh` to
  `.o` step, and an `svg2xvh` step a maintainer runs to recook from source), and
  write `CREDITS.md`. The SVG Repo gap-fillers were deferred: svgrepo sits behind
  bot protection that refuses an automated fetch, and Jon chose to ship the CC0
  line set as the deliverable. Game-specific icons (keyboard, mouse, gamepad,
  trophy, map, inventory) are left for a later pass when a source is at hand.
- M18.5 (done) Swap the set in. The Finder, the icon view, and the item widgets
  draw the vector icons (the file dialog is a text table, so it shows none);
  refresh the screenshots; update DESIGN, `docs/reference.md`, the CHANGELOG, and
  the README; retire the ASCII-art glyphs.

Built on the icon view and Finder (Arcs 5, 6) and the canvas seam (Arc 1); the new
C glue mirrors the font pipeline (Arc 9, M9.3). It touches the canvas, so both
backends gain the one new primitive.

## Arc 19 - Engine-agnostic embedding API (done)

The embedded backend (Arc 9) lets a game host PGUI windows inside one surface, but
as shipped the only concrete canvas is `TSdlCanvas`, which owns an SDL3 renderer,
and the one example opens its own SDL window and runs its own loop. A real game
does not want that: it already has a window, an event loop, and a 2D layer over its
own GL (or other) renderer, and it wants to draw the GUI through that, inside its 3D
view. Adoption hinges on making the canvas seam and the input path genuinely
engine-agnostic, so a studio can drive PGUI from its own renderer and loop without
linking SDL at all.

The groundwork is already there and the arc leans on it: `pghostembed` names no SDL
(it is pure geometry and compositing over a caller's `TCanvas`), input arrives
through `PushEvent(TPgEvent)`, and the frame is the caller's (`TApp.Pump` then
`PaintAll`), not PGUI's. Two things block a clean engine port. First, `TSdlCanvas`
carries the whole text stack (glyph rasterizing, caching, layout, kerning, the
baseline), so a game implementing its own canvas would have to reimplement text.
Second, there is no portable canvas to copy from or render into, and no written
contract for what a canvas and an input feed must provide.

- M19.1 (done) Factor the text layer out of the canvas. Move glyph rasterizing, the glyph
  cache, and the `DrawText`/`TextWidth`/`TextHeight` layout (advance, kerning,
  baseline) and `DrawBitmap` into a reusable base, `TFontCanvas`, implemented over a
  small set of abstract primitives: fill a rect, fill a polygon, and blit an
  alpha-coverage sprite (a glyph or a 1-bit bitmap). `TSdlCanvas` becomes a thin
  subclass that implements only those primitives through SDL. After this a game
  implements a handful of renderer calls, not a text engine.
- M19.2 (done) A portable buffer canvas with no SDL. `pgcanvasmem.TMemCanvas` renders into
  a 32-bit RGBA pixel buffer: the reference implementation of the seam, engine-
  agnostic (a game uploads the buffer as a texture each frame), and the thing that
  lets rendered tests run with no SDL and no display. It subclasses `TFontCanvas`,
  so it needs only the fill and coverage primitives.
- M19.3 (done) Input and integration helpers. A mapping from common engine keysyms to the
  `PgKey` HID usage codes the seam promises (so a game on GLFW, raylib, or its own
  input can feed events), with the event-feeding, text-input, and clipboard
  contracts written down. A thin embedding facade so one engine frame is a few clear
  calls (feed events, pump, paint into the canvas, draw decorations), without the
  caller reaching into `TApp` and host internals.
- M19.4 (done) An engine-style example and the embedding guide. An example that drives PGUI
  the way an engine would: render the GUI into a `TMemCanvas` buffer and composite it
  over a scene (standing in for the engine's 2D layer), feeding synthetic input, with
  a `--shot`. A docs page, "Embedding PGUI in a game engine," covering the canvas
  contract, the input feed, the text story, and the per-frame flow, with both the
  buffer-upload and the draw-through-GL approaches. Update DESIGN, the reference, and
  the README so the engine path is first-class, not a footnote.
- M19.5 (done, as a recipe) A real GL example. If GL or raylib bindings are available, an
  example that draws PGUI through an actual GL 2D layer over a 3D view, to prove the
  path end to end rather than only describe it. Otherwise this stays a written recipe
  in the guide.

Built on the embedded backend and the canvas seam (Arc 9, Arc 1) and the font
pipeline (M9.3). The refactor keeps the multi-window SDL path working; its payoff
is that the embedded path no longer needs SDL at all.

## Arc 20 - macOS port over the SDL3 backend (done)

The SDL3 backend builds and runs natively on macOS (Apple Silicon), and the whole
suite passes. No new widget code; the work was making the existing backend and
build portable to Darwin.

- M20.1 (done) Link and build. FPC does not emit `-lSDL3` from `external 'SDL3'`
  on Darwin, so the Makefile names the library to the linker there, detects Darwin
  through `uname`, and builds the C glue for the compiler's own deployment target.
  Raising the target with `-WM` is avoided, since FPC 3.2.2 then emits a misaligned
  thread-variable table that the current `ld` rejects.
- M20.2 (done) Screenshots on Metal. A back buffer read after Present is undefined
  on Metal, so each window now draws into a render-target texture that Present
  blits, and `SaveShot` reads the texture. This is backend-neutral and also removes
  the resize viewport-lag workaround.
- M20.3 (done) Fonts and the embedded rasterizer. `pgfontfind` maps a family to a
  shipped macOS system font, since macOS has no fontconfig. `pgfontembed` masks the
  FP exceptions the stb_truetype rasterizer would otherwise trap on AArch64.
- M20.4 (done) Run the suite. macOS has no Xvfb, so the GUI tests run against the
  window server as a background app, which adds no Dock icon and does not steal
  focus. `make check` is green.

Independent of the embedded arcs; needs the multi-window backend and the build
(Arcs 1 through 8), and reuses the cross-build lessons from Arc 11.

## Arc 21 - macOS system menu bar, Cocoa bridge (done)

A real Apple-style menu bar on the SDL3 backend, without a native backend. SDL3
has no application-menu API, but an SDL3 macOS app is a Cocoa app, so the bridge
drives `NSApp.mainMenu` through Cocoa. A program opts in by linking `pgmenumac`
and running in top menu mode; the widget code and the `TMenuBar` it builds are
unchanged.

- M21.1 (done) Talk to Cocoa from FPC through Objective-Pascal (`{$modeswitch
  objectivec1}` and the `CocoaAll` unit), not raw `objc_msgSend`. `pgmenumac`
  builds an `NSMenu` and attaches it with `[NSApp setMainMenu:]`; one hidden
  `objcclass` target carries the action for every item.
- M21.2 (done) Map the `pgmenu` model to `NSMenu` and `NSMenuItem`: a submenu per
  PGUI menu, each item's command as the tag, separators, and a disabled item left
  without a target so AppKit greys it. A synthesized application menu comes first
  (the macOS convention) with a Quit item on Cmd-Q. The model carries no
  accelerators, so there are no other key equivalents to map.
- M21.3 (done) Route a selection back through the shell. The item action records
  the command; `TApp` drains it each `Pump` and calls the active window's
  `OnCommand`, so application code is unchanged. The app menu's Quit reports the
  reserved `PgMenuQuitCommand`, which `TApp` turns into Quit. In top mode with the
  hook installed, `TApp` draws no strip of its own and exposes `NativeMenuBar` so
  an app knows the OS owns the bar.

The bridge plugs into `TApp` through two hooks (`PgNativeMenuSetHook`,
`PgNativeMenuPollHook`), so `pgapp` stays backend-neutral and Cocoa-free, the same
seam pattern as the clipboard. Tests: `macmenu` checks the built `NSMenu` and that
firing an item delivers its command (macOS only; skips elsewhere); `menunative`
drives the `TApp` integration with stub hooks on every platform; and `menuapp`
links the bridge, so `make check` on macOS installs the real menu bar end to end.
The visible bar cannot be screenshotted (it is outside the window, and a headless
or background run does not display it), so the tests verify structure and
dispatch, not the drawn bar.

Running the bar surfaced a shell gap, fixed here: in a multi-window app the one
top-mode bar follows the active window and emptied when a menu-less window gained
focus. `TApp.DefaultMenu` is a fallback bar every window inherits until it sets
its own, across both menu modes, so a new window is never menu-less. Tested in
`menunative`.

Needs the menu model and the shell (Arc 1) and the macOS SDL3 build (Arc 20).
Independent of the native backends below.

## Arc 22 - OS-native backends over the software canvas (X11 and Win32 built)

OS-native backends beside SDL3, behind the same `TWindowHost` and `TCanvas` seams,
for apps that want no SDL dependency and for the deepest platform fit. The pixels
are already solved: `pgcanvasmem.TMemCanvas` draws the whole UI in software. A
native backend is then window-and-event glue that blits that RGBA buffer to an OS
window, with a GPU present path added only where software proves too slow. See
DESIGN.md Backends.

Targets, roughly in order of payoff:

- X11 over Xlib or xcb, presenting with `XShmPutImage`. GL optional.
- Win32 over the Win32 API, presenting a DIB with `BitBlt`. GL optional.
- Cocoa over `NSApplication` and `NSWindow`, which also brings the native menu bar
  (the Arc 21 bridge is reused) and is where Metal, if any, would go. Scoped as
  Arc 25.

Cocoa went first (Arc 25) and is the template. X11 followed and is built (X1
through X4, X6; X5 HiDPI deferred by design), and Win32 is now built as well (W1
through W4, W6; W5 deferred). Each needs the widget core and the canvas seam
(Arcs 1 through 8) and the software canvas (Arc 19); none needs the others. With
all three built, Arc 22 is complete.

### X11 (Xlib) - built (X1-X4, X6; X5 deferred)

A `TWindowHost` over Xlib, drawing `pgcanvasmem.TMemCanvas` to a window with
`XPutImage` and no SDL, for a lightweight Linux app. FreeType text through
`pgfontnative`, as the SDL desktop build uses. It follows the Cocoa host's shape:
software pixels, native window and input only (option (a) of the drawing model).
Built and tested on Linux under Xvfb, so it needs no new hardware.

- X1 Pixels on screen. Done, as `pghostx11` and the `x11` shot test. It opens a
  window, wraps each window's `TMemCanvas` RGBA buffer in an `XImage` (whose data
  pointer is the canvas's own, cleared before the struct is freed so the buffer is
  not), and implements `OpenWindow`, `CloseWindow`, `CanvasOf`, and `Present`
  (`XPutImage` then `XFlush`). `SaveShot` writes the buffer to a PNG through
  `fpwritepng`, so a shot needs no mapped window. The `$AARRGGBB` buffer maps
  straight to a little-endian TrueColor visual, so no channel swap. Built and run
  under Xvfb; the binary links Xlib and FreeType, no SDL.
- X2 Input. Done. `PollEvent` pulls X events until one translates: `ButtonPress`/
  `Release` to mouse down/up (X buttons 1/2/3 to the seam's 0/1/2, buttons 4/5 to a
  wheel event), `MotionNotify` to a move, `KeyPress`/`Release` through
  `XLookupString` (the promised nav keysyms, including shift-Tab, to the HID
  scancodes, any other printable press to `peTextInput`, a control shortcut
  suppressing the text), `ConfigureNotify` to `peWindowResized` (rebuilding the
  canvas to the new size as a side effect), the `WM_DELETE_WINDOW` client message
  (registered with `XSetWMProtocols`) to `peWindowClose`, `FocusIn`/`Out` to
  focus/blur, and a final `Expose` to `peWindowExpose`. The `x11` test synthesizes
  each event onto the host's own server connection with `XSendEvent` and asserts the
  translation, so the real queue and `XLookupString` are exercised headlessly.
- X3 Borderless chrome. Done. The window is stripped of WM decorations through
  `_MOTIF_WM_HINTS` (decorations 0) at open. A left press the chrome hit test
  reports as a drag or a resize edge begins a move or resize and is consumed (not
  reported to the app); a press elsewhere is a normal mouse down. Where the WM
  advertises `_NET_WM_MOVERESIZE` in `_NET_SUPPORTED`, the drag is handed to the
  WM (it grabs the pointer); otherwise the host tracks the pointer itself from the
  motion events, calling `XMoveWindow`/`XMoveResizeWindow`, with the resize going
  through a pure geometry function (`PgX11Resize`) and a min-size clamp. A manual
  resize relies on the server's `ConfigureNotify` to rebuild the canvas.
  `SetTitle`, `GetWindowSize`, `SetWindowSize`, and `SetWindowPosition` are in. The
  `x11` test checks `PgX11Resize` with known deltas and the clamp, that a chrome
  press is consumed while a content press is reported, and that a synthetic move
  and resize move and resize the real window under Xvfb (the WM-less manual path).
- X4 Platform fit. Done. The clipboard is wired to the `CLIPBOARD` selection
  through the `pgclip` hooks: a hidden 1x1 window owns the selection (so copy and
  paste outlive any one PGUI window), `ClipSet` takes ownership and serves later
  `SelectionRequest`s (`TARGETS`, `UTF8_STRING`, `STRING`), and `ClipGet` returns
  the owned text directly or else converts the selection and waits briefly for the
  owner's `SelectionNotify`, answering requests meanwhile. The new `x11app` test
  runs the whole shell over the X11 host (`TApp`, widgets, a frame-mode menu, the
  clipboard) and checks the round-trip; the `x11` host test also drives the real
  cross-client serve-and-convert path a second window raises.
- X5 HiDPI. Deferred by design, the same cross-backend change the Cocoa host
  defers (see the Drawing Model section in `DESIGN.md`); 1x for now.
- X6 Build and tests. Done. The `pghostx11` unit builds with `NATIVE_FPCFLAGS`
  (no `-lSDL3`); Xlib auto-links, so the `x11` and `x11app` binaries carry only
  `libX11` and `libfreetype`, no SDL, which is the point of a native backend. The
  `x11` shot-and-input test and the `x11app` shell test are Linux-only (exit 77
  elsewhere) and run under Xvfb in `make check`.

### Win32 (GDI) - built (W1-W4, W6; W5 deferred)

A `TWindowHost` over the Win32 API, drawing `pgcanvasmem.TMemCanvas` into a window
with `StretchDIBits` and no SDL, for a Windows app with no SDL dependency. FreeType
text through `pgfontnative`, as the SDL Windows build uses. It follows the Cocoa and
X11 hosts' shape: software pixels, native window and input only (option (a) of the
drawing model). Cross-built to Win64 with FPC and tested under Wine, reusing the
Arc 11 cross-build so it needs no Windows host.

- W1 Pixels on screen. Done, as `pghostwin32` and the `win32` shot test. It
  registers a window class, opens a window, keeps a `TMemCanvas` RGBA buffer per
  window, and implements `OpenWindow`, `CloseWindow`, `CanvasOf`, and `Present`
  (`StretchDIBits` of the buffer through a top-down `BITMAPINFO`, no channel swap
  since the `$AARRGGBB` buffer is BGRA in memory, exactly a 32bpp `BI_RGB` DIB).
  `SaveShot` writes the buffer to a PNG through `fpwritepng`, so a shot needs no
  visible window. Cross-built to Win64 and run under Wine; the binary links the OS
  GDI and FreeType, no SDL. Windows only: off Windows it compiles to a skip stub.
- W2 Input. Done. The window procedure translates the messages into a FIFO that
  `PollEvent` drains after pumping the queue: `WM_LBUTTONDOWN`/`UP` and the middle
  and right pairs to mouse down/up (seam buttons 0/1/2), `WM_MOUSEMOVE` to a move,
  `WM_MOUSEWHEEL` to a wheel event (the delta over `WHEEL_DELTA`, screen point
  mapped to the client), `WM_KEYDOWN`/`UP` through a virtual-key map (the promised
  nav keys to HID scancodes), `WM_CHAR` to `peTextInput` (printable only, so the
  control codes for Return/Tab/Escape and any Ctrl shortcut are suppressed),
  `WM_SIZE` to `peWindowResized` (rebuilding the canvas), `WM_CLOSE` to
  `peWindowClose` (not destroying the window), `WM_PAINT` to `peWindowExpose` (after
  validating and blitting), and `WM_SETFOCUS`/`WM_KILLFOCUS` to focus/blur. The
  `win32` test posts each message to the real window with `SendMessage` and asserts
  the translation, so the window procedure runs for real under Wine.
- W3 Borderless chrome. Done. The window is a frameless `WS_POPUP or WS_THICKFRAME`
  whose frame is stripped by returning 0 from `WM_NCCALCSIZE`, so the client fills
  the window and the canvas maps one-to-one, while `WS_THICKFRAME` keeps Windows'
  native resize available. `WM_NCHITTEST` consults the chrome hit test and maps a
  drag area to `HTCAPTION` and an edge or corner to the `HT*` codes, so Windows runs
  its own move and resize loop; `WM_GETMINMAXINFO` sets the min-size clamp
  (`ptMinTrackSize`). `SetTitle`, `GetWindowSize`, `SetWindowSize`, and
  `SetWindowPosition` are in. The live loop needs a real pointer, so the `win32`
  test checks the `WM_NCHITTEST` mapping (a title point to `HTCAPTION`, a corner to
  `HTBOTTOMRIGHT`, content to `HTCLIENT`), the clamp, and that the window is
  frameless.
- W4 Platform fit. Done. The clipboard is wired to the `pgclip` hooks through the
  Win32 clipboard API: `ClipSet` opens the clipboard, writes a `CF_UNICODETEXT`
  global (UTF-8 converted to UTF-16), and hands it to `SetClipboardData`; `ClipGet`
  reads the `CF_UNICODETEXT` global back and returns UTF-8. The synchronous API
  needs none of the X11 selection dance. The new `win32app` test runs the whole
  shell over the Win32 host (`TApp`, widgets, a frame-mode menu, the clipboard) and
  checks the round-trip, under Wine.
- W5 HiDPI. Deferred by design, the same cross-backend change the Cocoa and X11
  hosts defer (see the Drawing Model section in `DESIGN.md`); 1x for now.
- W6 Build and tests. Done. The `pghostwin32` unit cross-builds to Win64 with FPC
  (no SDL); the `win32` shot-input-chrome test and the `win32app` shell test are
  Windows-only (exit 77 elsewhere) and run under Wine in `make wine-check` (added to
  `WINGUITESTS`). The exes import only the OS DLLs (gdi32, user32, kernel32) and
  link FreeType static, no SDL. The native build (`make check`) builds the stubs so
  they keep compiling and skip.

## Arc 23 - Run a binary from any directory (robust font paths) (built)

A PGUI program should find its font no matter the working directory it runs from.
Most examples take the font through `TSdlHost.Create(size)`, which calls
`PgFindFont` and works from anywhere, but several tests (and any app that copies
them) pass a hardcoded `assets/fonts/DejaVuSans.ttf` relative to the current
directory, so run from elsewhere the face fails to open and text comes out blank.
Hardened:

- Done. When a host is given an explicit font path it cannot open, it now falls
  back through the new `pgfont.PgOpenFace` to `PgFindFont` instead of running with
  an invalid face, and `Ready` reflects the font that actually opened. All four
  hosts (SDL3, X11, Win32, Cocoa) share this; the SDL host now checks face
  validity too, which it did not before.
- Done. `PgFindFont`'s vendored-font step resolves against the executable's real
  directory (via `/proc/self/exe` on Linux, `GetModuleFileName` on Windows,
  `_NSGetExecutablePath` on macOS), not `ParamStr(0)` or the working directory, so
  an in-tree or installed binary finds the bundled font from anywhere.
- Done. The tests no longer hardcode `assets/fonts/DejaVuSans.ttf`; each takes the
  font through the font-finding host constructor, the way the examples do. A new
  `x11` check asserts a bad explicit path falls back to a found font.

Needed only the font discovery and the host (Arcs 1, 10); was independent of the
others.

## Arc 24 - Embedded fallback font (built)

A small, stripped-down font is compiled into the toolkit as a last resort, so a
program always renders text even with no system font and no asset file present (a
fresh machine, a single-file deploy, a bare or new OS). `TFontFace` already opened
a face from memory (`pgfont_open_mem`), and the `.xvh` icon pipeline was the
precedent for compiling a cooked asset into an object, so the shape was known:
subset a license-clean font, bake it to a compiled-in byte table, and fall back to
it when the search finds nothing.

- Done. The source font is the vendored DejaVu Sans (Bitstream Vera license, so
  no new license to vet). It is subset to the UI glyph set (ASCII, Latin-1, and a
  few common punctuation marks) with `pyftsubset`, which shrinks 760 KB to about
  34 KB. The subset `.ttf` is committed.
- Done. A new host tool `bin2c` (C, like `svg2xvh`) bakes the subset `.ttf` into a
  committed C header (`assets/fonts/pgfont_fallback.h`), a `static const` byte
  array the font glue compiles in, mirroring `pgvec_art.o`. The cook step is the
  `font-cook` make target; both outputs are committed, so a normal build never
  runs `pyftsubset`.
- Done. Both glues (`pgfont_ft.c`, `pgfont_stb.c`) expose `pgfont_fallback_data`.
  The final fallback is wired in `pgfont.PgOpenFace`, after the explicit path and
  `PgFindFont` (so after the environment variable, the platform search, and the
  vendored file), and the font-finding host constructors route through it. A new
  `PgFallbackFace` opens the embedded font directly, and the `fallbackfont` test
  checks it renders with no file on disk.

Needed the font layer (Arc 1, M9.3) and the asset-cooking pattern (Arc 18);
was independent of the others.

## Arc 25 - macOS native backend, Cocoa (built; HiDPI deferred)

A `TWindowHost` implemented directly on Cocoa, so a desktop app on macOS needs no
SDL dependency and gets the deepest platform fit, and so the window-and-event glue
here becomes the template the X11 and Win32 backends (Arc 22) follow. The SDL3
backend stays; this is an alternative a program selects by linking `pghostcocoa`
instead of `pghostsdl`. The pixels are reused, not rewritten: a
`pgcanvasmem.TMemCanvas` per window draws the whole UI in software (with FreeType
text through `pgfontnative`, as the SDL desktop build does), and the host only
opens the window, pumps events, and blits the buffer. The menu bar reuses the
Arc 21 bridge (`pgmenumac`), and the clipboard wires the `pgclip` hooks to
`NSPasteboard`.

Decisions recorded: the window is borderless with fully client-side chrome and a
manual resize, matching PGUI's model and the SDL backend (AppKit has no
hit-test-for-resize, so drag-move uses `performWindowDragWithEvent:` and resize is
a tracking loop); the frame reaches the screen as a `CGImage` over the TMemCanvas
buffer assigned to a layer-backed `NSView` (Metal stays a later accelerated
present, never required); text and the canvas are the existing software stack,
unchanged. This backend is native window and input only: it draws through the
software canvas and does not drive Cocoa's own text or vector drawing. That is
option (a) of the drawing model, the settled choice; see the Drawing Model section
in `DESIGN.md` for why the native push model is left on the shelf.

- M25.1 Pixels on screen. Done, as `pghostcocoa` and the `cocoa` shot test.
  Bootstrap `NSApplication` (accessory activation policy so no Dock icon,
  finishLaunching), open one borderless `NSWindow` whose content view is an
  `NSImageView`, and implement `OpenWindow`, `CloseWindow`, `CanvasOf`, and
  `Present`. Present builds an NSImage from the `TMemCanvas` RGBA buffer through a
  CGImage and sets it on the view. SaveShot writes the same image as a PNG, so a
  shot needs no visible window. Note: FPC's Cocoa binding has no
  `initWithBitmapDataPlanes` for `NSBitmapImageRep`, so the buffer reaches AppKit
  through `CGImageCreate` (CoreGraphics, via `MacOSAll`) and `initWithCGImage`.
  Verified on the arm64 Mac: the shot shows the System 7 chrome and text, and the
  full suite stays green.
- M25.2 Input. Done. A `TPgContentView` (an `NSImageView` subclass) overrides the
  mouse, wheel, and key methods, and a `TPgWinDelegate` reports close, resize,
  focus, and blur; both enqueue translated `TPgEvent`s into a FIFO that `PollEvent`
  drains after pumping the native queue. Keys map through the virtual key code:
  Return, Escape, Tab, F10, and the arrows become the promised scancodes, and
  anything else arrives as `peTextInput` (a command or control shortcut suppresses
  the text, for the menu bar and later work). Mouse points convert to top-left
  window pixels. The `cocoa` test checks the translation by feeding synthesized
  NSEvents to the view, since the OS routing of real device events cannot be driven
  headless (the Arc 21 limit). Two deviations from the plan: `peWindowExpose` is
  not emitted (no loop-free Cocoa hook; the app repaints on open and when dirty),
  and letter scancodes for editor shortcuts wait for a later milestone. An FPC
  3.2.2 codegen bug (internal error 2009092303) forbids a same-unit objcclass as a
  record field assigned into a dynamic array, so the window record holds the view
  and delegate as their framework base types and casts back.
- M25.3 Borderless chrome. Done. The content view consults the chrome hit test on
  a press: a title hit begins a drag-move, an edge or corner hit begins a resize,
  and the later mouse-dragged events track it through AppKit's implicit capture, so
  no nested loop blocks the app and a resize repaints live. Both are manual frame
  math (`performWindowDragWithEvent:` is not in the FPC binding), with a min-size
  clamp that keeps the fixed edge put. `SetTitle`, `GetWindowSize`, `SetWindowSize`,
  and `SetWindowPosition` are in. The resize geometry is a pure function
  (`PgCocoaResize`) the test checks with known deltas and the clamp; the live drag
  and resize need a real pointer, so they are not driven headless.
- M25.4 Platform fit. Done. The clipboard is wired to `NSPasteboard` through the
  `pgclip` hooks, so copy and paste round-trip. The activation policy is regular by
  default, which gives a real app the Dock icon and the system menu bar; setting
  `SDL_MAC_BACKGROUND_APP` (the switch the SDL build already uses) makes it an
  accessory instead, with no Dock icon, for a tool or a headless run. The system
  menu bar needs nothing host-specific: `pgmenumac` sets `NSApp.mainMenu` through
  the `TApp` hooks whatever the host is. The new `cocoaapp` test runs the whole
  shell over the Cocoa host (TApp, widgets, a top-mode menu, the clipboard) and
  checks the clipboard round-trip and that the native menu bar is active, proving
  the host meets the shell's `TWindowHost` contract.
- M25.5 HiDPI. Deferred by design, not built in this arc. Real HiDPI means
  rendering at the backing scale with the whole draw path scaled, and PGUI is
  integer and pixel-exact end to end (see the Drawing Model section in
  `DESIGN.md`, which records resolution independence as a larger, separate change).
  The SDL backend has the same gap, so a Cocoa-only version would diverge from the
  shared draw path; it should be solved once for both backends, as its own arc. For
  now the Cocoa host runs at 1x logical size, soft on a Retina display.
- M25.6 Build and tests. Done. `pghostcocoa` builds with `-framework Cocoa` and,
  through `COCOA_FPCFLAGS`, links no SDL3: the `cocoa` binary carries only
  `Cocoa.framework` and `libfreetype`, which is the point of a native backend. The
  `cocoa` shot and input test and the `cocoaapp` shell test are macOS-only (exit 77
  elsewhere) and wired into `make check` as background apps, so a run adds no Dock
  icon. The shell test (`cocoaapp`) is how the existing GUI stack runs on this host:
  it drives `TApp`, the widgets, the menu, and the clipboard through the Cocoa host.

Window dragging, resize, and the visible menu bar cannot be driven headless (the
same limit as Arc 21), so the tests cover the buffer shot, event translation, and
structure, not the interactive window behaviors.

Needs the widget core and the canvas seam (Arcs 1 through 8), the software canvas
(Arc 19), the macOS SDL3 build's lessons (Arc 20), and the menu bridge (Arc 21).
The largest arc since Arc 9. Independent of the X11 and Win32 backends.

## Arc 26 - Lite source amalgamation for the embedded SDL3 variant (built; release automation deferred)

A reduced, drop-in source release for the embedded backend over SDL3, for a game
or app that wants to vendor PGUI into its own build with no PGUI Makefile. Not a
single-file header in the C sense, but one flat directory holding only the source
the embedded SDL3 target needs, each file keeping its SPDX line, so a user adds the
files to their own build tool and points it at the one directory.

- Done. The dependency closure is the transitive `uses` closure of the embedded
  SDL3 demo (`examples/embedded.pas`): 20 Pascal units (the widget core, layout,
  both themes, the embedded host and its window manager, the subcanvas, the SDL3
  canvas and binding, and the stb_truetype font glue) plus the C glue they link
  (`pgfont_stb.c`, `pgvec_art.c`) with their headers and the baked `.xvh` icon and
  fallback-font headers. It leaves out the multi-window SDL host, the native X11,
  Win32, and Cocoa backends, FreeType, and the Windows cross-build. The icon and
  Finder composites are left out too: the bundle stays to the core widgets and the
  window manager, since the embedded demo (its basis) uses no composite. A game
  that wants the Finder takes the full source.
- Done. The `make lite` target copies that closure into a flat
  `build/lite/pgui-lite/` with a `README.md` build note and a runnable `build.sh`
  (compile the two C files, then the units with one `-Fu .`, link SDL3). It is
  checked by compiling the bundle on its own in a throwaway copy with no `src/` in
  reach, so a future dependency that outgrows the listed closure fails the build.
- Done. `make lite` also packages the bundle as `pgui-lite-<version>.tar.gz`, the
  manual release asset to post beside the full release.
- Deferred. A GitHub Action that builds the amalgamation on a tag and attaches it
  to the release is not wired yet; the bundle is produced on demand by `make lite`.

Needed the embedded backend (Arc 9), the SDL3 canvas and binding, and the release
process (Arc 10); was independent of the other arcs.

## Dependency spine

Arc 1 unblocks all. Arc 2 is independent after M1.1. The Finder in Arc 6 needs
Arc 1, the list in Arc 3, and the icon cell and table in Arc 5. The file dialog
needs Arcs 2 through 5. The filesystem model (M6.1) and the icon set (M6.2) have
no widget dependency and can run alongside Arc 1. Arc 9 needs the whole widget
core and the shell (Arcs 1 through 8), since it hosts the finished windows inside
a surface; its one genuinely new piece is the window manager in M9.1. Arcs 10
through 15 are independent of each other and of Arc 9, and each needs only parts
already built: the multi-window backend, the shell, the scroll area, or the text engine.
Arc 16 builds on the Finder (Arc 6) and generalizes it, so it needs Arcs 5 and 6.
Arc 17 extends the embedded window manager (Arc 9) and the chrome and themes (Arc
1, Arc 13), and leaves the multi-window backend untouched. Arc 18 replaces the icon set
with a vector pipeline on the canvas seam (Arc 1) and the font-glue pattern (M9.3).
Arc 19 makes the embedding API engine-agnostic by factoring the text layer off the
canvas (Arc 1) and adding a portable canvas, so the embedded backend (Arc 9) no
longer needs SDL. Arc 20 ports the SDL3 multi-window backend to macOS and needs
only that backend and the build. Arc 21 adds a macOS menu bar through a Cocoa
bridge, on top of Arc 20 and the menu model (Arc 1). Arc 22 opens the way to
OS-native backends, which stand on the software canvas from Arc 19 and the widget
core (Arcs 1 through 8) and are independent of each other. Arc 23 hardened the font
lookup against the working directory, and Arc 24 added a compiled-in fallback font;
both touch only the font discovery and the build (Arcs 1, 10, 18) and are
independent of each other and of the backends. Arc 25 scopes the first OS-native
backend, Cocoa on macOS, standing on the software canvas (Arc 19), the SDL3 macOS
lessons (Arc 20), and the menu bridge (Arc 21); it is the template for the X11 and
Win32 backends left in Arc 22.
