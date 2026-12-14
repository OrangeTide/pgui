# PGUI Roadmap

PGUI grew from working chrome, a few widgets, and the canvas, theme, and host
seams into a full toolkit built around two headline components: a simple editable
rich-text area, and a Finder-style file-manager window in the System 7 style.
Everything else builds those two from small reusable widgets.

**Status.** The planned work is built. All 26 arcs shipped, the tree is green,
and the latest tagged release is v0.3.0. This file now tracks what is left and
the ideas not yet scheduled. The full development history, arc by arc, is in the
git log and [CHANGELOG.md](CHANGELOG.md); the architecture and the decisions
behind it are in [DESIGN.md](DESIGN.md).

## Releases

- **v0.3.0** (2026-12-13, shipped). A review-driven round of correctness,
  performance, structure, and host-robustness work on the shipped toolkit: the
  `pgui` unit split into eight topical units, a focus use-after-free fix, Ctrl
  editing shortcuts through every backend, O(n log n) table sort, linear and
  incremental text wrap, delta-based undo, the embedded host's linear event
  drain and slot reuse, Win32 mouse capture and Unicode input and title, and the
  X11 INCR clipboard, visual check, and UTF-8 input and title. See the detail
  below.
- **v0.2.0** (2026-12-13, shipped). Everything past the SDL3 toolkit: the
  engine-agnostic embedding path and the retained draw-list GPU seam with OpenGL
  and Vulkan backends, the native X11, Win32, and Cocoa hosts, the Windows and
  macOS ports, vector icons, the embedded window manager, and the lite source
  bundle.
- **v0.1.0** (2026-12-09, shipped). The widget toolkit on the SDL3 host: the
  composition core, the rich-text area, the Finder and file dialog, the code
  editor, dialogs and menus, and the System 7 theme.

## In v0.3.0

A project-wide review of the shipped toolkit drove a round of correctness,
performance, and structure work. The per-change detail is in
[CHANGELOG.md](CHANGELOG.md) under 0.3.0.

- **Structure.** The widget core was split out of the single 5,900-line `pgui`
  unit into eight topical units (`pgwidget`, `pgcontrols`, `pgtextentry`,
  `pgscroll`, `pgtextview`, `pgdataview`, `pgwindow`, `pgcontainer`); `pgui` stays
  an umbrella that re-exports them, so no consumer changed.
- **Correctness.** Fixed a focus and mouse-capture use-after-free when a widget is
  freed, and got the Ctrl editing shortcuts (copy, paste, select-all, undo) to the
  widgets through the app shell and the native X11, Win32, and Cocoa backends. The
  Cocoa path is read-verified only and awaits a run on the Mac host.
- **Performance.** The table sorts in O(n log n) with keys extracted once; the text
  area wraps a line in time linear in its length and re-wraps only the edited line
  on a keystroke; and undo is recorded as bounded per-edit deltas instead of a full
  copy of the text on every edit.
- **Host robustness from the review** (done): the embedded host now drains its
  event queues in linear time through fixed-capacity rings and reuses closed
  window slots; the Win32 host captures the mouse through a drag and takes astral
  text through a Unicode window; the X11 host reads large pastes over the INCR
  protocol, fails clearly on an unsupported visual, and takes composed and
  non-ASCII text as UTF-8 through an input method. The lower-priority items noted
  in the review were cleared afterward: the syntax highlighter ends a string at
  the line end, the config reader keeps a section header with a trailing comment
  and a `#rrggbb` value, the save dialog asks before overwriting a filter-hidden
  file, a widget detaches from its parent when freed directly, and the embedded
  font's FP-exception mask is documented.

## Remaining work

All deferred by choice; none is a current commitment.

- **Fractional and per-monitor HiDPI.** Integer HiDPI is done: the software canvas
  takes a scale factor, the three OS-native backends render at device resolution
  and map input back to logical pixels, and `PGUI_SCALE` overrides the detected
  factor (see the changelog). What is left is fractional scaling (1.5x), which the
  integer-only geometry rounds today, and following a window live as it moves
  between monitors of different density. The SDL backend still runs at 1x and
  keeps its own high-DPI story.
- **Lite-bundle release automation.** `make lite` builds the lite embedding source
  bundle and its tarball on demand. A GitHub Action to build it on a tag and attach
  it to the release is not wired yet (Arc 26).
- **macOS app bundle.** A double-clickable `.app` with an icon and `Info.plist`.
  Out of scope for now (see DESIGN.md Non-Goals).
- **Icon gap-fillers.** A few game-specific icons were deferred because SVG Repo is
  bot-walled. The owner supplies line SVGs later, cooked through `svg2xvh` the way
  the rest of the set was (Arc 18).

## Ideas, not scheduled

- A Wayland-native backend. PGUI runs as an X11 client under XWayland for now.
- A GPU present path (GL, Metal, or Direct3D) for any OS-native backend, if
  software blitting ever proves too slow. It is never required for correctness: a
  System 7 UI of rectangles, lines, and glyph sprites draws fast in software.
- Rename `pgfontnative`, a slight misnomer. It is the FreeType wiring for the
  desktop build, not an OS-native thing.
- A different text-buffer representation, an array of lines, if the editor is ever
  aimed at very large single buffers. For ordinary source files the contiguous
  string with incremental re-wrap and delta undo is enough. A gap buffer was
  weighed and set aside: it optimizes caret-local byte edits, which are not the
  bottleneck, and fights the offset-based, per-line design the rest of the engine
  rests on.

## Principles carried through the arcs

Drawn from a study of the birdie-gui C toolkit, and from what already works here:

- Shared engines live in their own units, not inside a widget class. A program
  that does not use a widget does not pay for its engine.
- Data widgets are model-driven. The widget holds no copy of the data; it asks a
  small set of callbacks for count and contents on layout. Selection and expand
  state key off a stable id so they survive a refresh.
- One scroll helper, not one per widget. A list, a tree, a table, and an icon view
  share the same offset-plus-clip-plus-scrollbar code.
- Fix the gaps birdie left: its text widgets do not wrap and have no undo, and its
  layout has no measure pass. This plan added all three.

## Shipped

The 26 arcs, in build order. Each shipped together and left the tree green; the
detail is in the git log and the changelog.

- **Arc 1 - Composition foundation.** The widget tree, a two-phase Measure/Arrange
  layout, the flexbox-like box container, keyboard focus with Tab traversal, and
  mouse and key dispatch.
- **Arc 2 - Text input and the rich-text area.** The first headline component: the
  text-edit engine, `TTextField` and `TInputLine`, the wrapping `TTextArea`, caret
  and selection, undo and redo, and clipboard cut, copy, and paste.
- **Arc 3 - Selection and navigation widgets.** Form controls (`TCheckBox`,
  `TRadioGroup`, `TSpinner`), `TList`, and `TCombo` over the popup layer, on the
  shared scroll helper.
- **Arc 4 - Dialogs.** The modal stack with a dimmed backdrop, `TDialog`, `TNotice`
  and alerts, and the floating `TPopupMenu`.
- **Arc 5 - Data views.** The icon-and-label cell, the sortable `TTable` with stable
  row ids, and the `TTree` outline.
- **Arc 6 - Filesystem and the Finder window.** The second headline component: the
  `pgfs` model, the icon set, `TIconView`, the Finder composite, and the open/save
  file dialog.
- **Arc 7 - Code editor and syntax.** `TEditor` with syntax highlighting and a live
  find bar.
- **Arc 8 - Item widgets.** `TItemSlot` and `TItemGrid`, a tile grid with drag and
  drop between slots, and `TActionBar`, a hotbar with a hotkey per slot.
- **Arc 9 - Embedded backend and the meta window manager.** `pghostembed`: PGUI
  composites its windows inside one host surface with its own in-surface window
  manager.
- **Arc 10 - Versioning cleanup.** One authoritative version in the `VERSION` file,
  surfaced through `pgversion` and the build.
- **Arc 11 - Windows port.** PGUI cross-compiles to Win64 and the suite runs under
  Wine, so it needs no Windows host.
- **Arc 12 - Auto menu-mode detection.** The `auto` menu mode resolves from the
  platform instead of always falling back to frame mode.
- **Arc 13 - Windows XP theme.** A second theme behind the `TTheme` seam, the Luna
  look, proving the seam carries a different look.
- **Arc 14 - Config subsection overrides.** A `[pgui "app"]` subsection overrides
  the general `[pgui]` section, so one config serves many apps.
- **Arc 15 - Horizontal scrolling in the text views.** The non-wrapping editor
  reaches text past the right edge.
- **Arc 16 - Abstract-data browser.** Generalizes the Finder into a browser over
  any hierarchical data, not just the filesystem.
- **Arc 17 - Window-manager friendliness.** The embedded window manager gains
  maximize, iconify, keyboard window cycling, and snap-to-edge tiling.
- **Arc 18 - Vector icons.** `pgvec`: a monochrome stroke-vector icon format
  (`.xvh`) cooked from CC0 SVGs by `svg2xvh`, replacing the last machine-authored
  art.
- **Arc 19 - Engine-agnostic embedding API.** Factors the text layer off the canvas
  and adds the portable software canvas, so the embedded backend needs no SDL.
- **Arc 20 - macOS port over the SDL3 backend.** The SDL3 backend builds and runs
  natively on Apple Silicon with the whole suite green.
- **Arc 21 - macOS system menu bar, Cocoa bridge.** `pgmenumac`: a real Apple-style
  menu bar in `top` mode through a Cocoa bridge, with no native backend.
- **Arc 22 - OS-native backends over the software canvas.** `pghostx11` (Xlib) and
  `pghostwin32` (GDI): native window and input over the software canvas, no SDL.
  HiDPI deferred.
- **Arc 23 - Robust font paths.** A binary finds its font from any working
  directory, resolving the vendored font against the real executable path.
- **Arc 24 - Embedded fallback font.** A subset of DejaVu Sans baked into the glue,
  so a program renders text with no font file anywhere.
- **Arc 25 - macOS native backend, Cocoa.** `pghostcocoa`: a `TWindowHost` on
  `NSWindow` with no SDL, the template for the X11 and Win32 hosts. HiDPI deferred.
- **Arc 26 - Lite source amalgamation.** `make lite` cuts a flat, drop-in source
  bundle for embedding PGUI in a game, with a buffer example and two GPU examples
  (OpenGL and Vulkan) on the retained draw-list seam, and no SDL 2D renderer.
  Release automation deferred.
