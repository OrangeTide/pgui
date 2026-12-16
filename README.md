# PGUI

A retained-mode GUI toolkit for Free Pascal, drawn in the minimalist style
of a classic System 7 Macintosh. It gives a Pascal program real windows, a menu
bar, the usual controls, and two larger composites, a Finder-style file window and
a small code editor, over a renderer-neutral core. An SDL3 backend ships with it.

![A file browser built on the Finder window composite](docs/images/ex-browser.png)

The widget code names no window system; the SDL3 backend runs it two ways:

- **As a desktop app.** In multi-window mode the backend opens a real OS window
  for each PGUI window, and the host window manager owns drag-move, resize, and
  stacking while PGUI draws the chrome and the content. This is the standalone
  application case.
- **Embedded in a game.** In embedded mode PGUI composites its windows inside one
  surface the game already owns, with its own in-surface window manager: stacking,
  raise, move, resize, maximize, iconify, keyboard window cycling, and
  snap-to-edge tiling. The game draws the frame; PGUI draws its windows into it.

The backend is a seam, so three OS-native backends sit beside SDL3: X11 (Xlib),
Win32 (GDI), and Cocoa. Each opens a real OS window and takes its input, then
draws the shared software canvas straight to the screen with no SDL. See
[DESIGN.md](DESIGN.md) for the backend plan.

The look is deliberately spare, and a second theme (Windows XP Luna) ships
alongside System 7. The code is machine-written and in the public domain (see
[License](#license)).

## Features

- A full widget set: labels, buttons, check boxes, radio groups, spinners, sliders,
  scroll bars and views, single- and multi-line text, lists, combos, tabs, split
  panes, trees, and tables.
- A two-phase layout pass (`Measure` then `Arrange`) with a flexbox-like box
  container: padding, gaps, packing, per-axis alignment, grow weights, and fill.
- Composites built from the widgets: modal dialogs and alerts, an icon grid with
  drag-select and inline rename, a Finder-style file window, an open/save file
  dialog, a code editor with syntax highlighting, and a live find bar.
- A menu bar that runs either below the title bar (frame mode) or as one shared
  strip at the top (top mode), chosen at startup. On macOS, linking `pgmenumac`
  puts top mode in the real system menu bar through a Cocoa bridge, with no change
  to the widget code.
- A renderer-neutral core: widgets draw only through a `TCanvas` and a `TTheme`, so
  the toolkit names no backend. An SDL3 backend ships with it, and a portable
  software canvas renders the same UI into a plain pixel buffer with no SDL at all.
- Four window-host backends behind one seam: SDL3, and three OS-native hosts that
  draw the software canvas directly, X11 (Xlib), Win32 (GDI), and Cocoa, each with
  no SDL.
- Two modes behind one seam: the SDL3 backend runs multi-window, opening an OS
  window for each PGUI window, or embedded, compositing PGUI windows inside a
  game's surface with its own window manager (maximize, iconify, keyboard cycling,
  snap-to-edge).
- Two primitive-drawn themes, the classic System 7 look and a Windows XP (Luna)
  look, chosen at startup from a config key, plus a sprite theme (`TSpriteTheme`)
  that skins the whole chrome from a kit of PNG sprites, so a game themes the UI
  with its own art.
- Colour images on the canvas: `TImage` with `DrawImage` and a 9-slice helper,
  loaded from PNG, drawn on the software canvas, the SDL renderer, and the GPU
  draw-list (OpenGL and Vulkan) alike. The sprite theme is built on these.
- Fonts by role: the title, headings, labels and body text each draw in their own
  font. A role with no font set falls back to the body font, so one font stays
  the default; a native host binds them with `SetRoleFont`.
- Scalable vector icons (`pgvec`): a monochrome stroke format (`.xvh`) cooked
  from CC0 line art, anti-aliased through the canvas so icons stay crisp at any size.
  The Finder, icon view, and file dialog draw from a 75-icon CC0 set.
- Inventory item widgets (slot, grid, action bar) for game-style UIs.
- A gitconfig-style settings reader, a clipboard seam, and a UI-free filesystem
  model with a provider seam so it is testable with no disk.
- No font path in the source: the host finds a system font on its own.

## Embedding in a game

A game already owns a window and a surface, so the embedded backend draws PGUI
windows into that one surface rather than opening OS windows. PGUI runs its own
in-surface window manager, so the hosted windows behave like a little desktop:
drag by the title bar, resize by the grips, raise on a click, iconify
from the title boxes, cycle with Ctrl+Tab, and snap to a screen edge by dragging
there.

![Several PGUI windows managed inside one game surface](docs/images/embedded.png)

A game build links `pghostembed` and `pgfontembed` (an stb_truetype text backend,
so no FreeType), hands the host a `TCanvas` over its surface, and each frame clears
the surface, calls `TApp.PaintAll`, and `host.DrawDecorations(theme)` to composite
the focus ring, the icon strip, and the snap preview. The widget code is the same
as the multi-window build. See [examples/embedded.pas](examples/embedded.pas).

The embedded path is engine-agnostic: it needs no SDL. A game can drive PGUI from
its own renderer and input. `pgcanvasmem.TMemCanvas` renders the GUI into an RGBA
buffer the game uploads as a texture (or you subclass `pgfontcanvas.TFontCanvas`
to draw straight through your own 2D layer), `pginput` maps an engine's keys and
pointer to PGUI events, and `pgembed.TEmbeddedUI` makes one frame a Feed, Pump,
Paint. [examples/enginedemo.pas](examples/enginedemo.pas) does exactly this with
no SDL, compositing the GUI over a scene:

![PGUI rendered into a buffer over a game scene](docs/images/enginedemo.png)

The theme is a drop-in choice; the same demo runs under the WinXP theme with
`enginedemo --theme winxp`:

![The same embedded GUI under the WinXP theme](docs/images/enginedemo-winxp.png)

For a GPU engine there is a retained draw-list seam: PGUI records the whole frame
into one vertex and index buffer against one glyph atlas, and a backend replays it
in a few batched draws. [examples/enginegl.pas](examples/enginegl.pas) replays it
through the game's own OpenGL over a live scene, with SDL opening only the window
and the GL context; [examples/enginevk.pas](examples/enginevk.pas) replays the
same draw list through Vulkan, headless, with no SDL, proof the seam is not
GL-specific (a Direct3D 12 or Metal backend follows the same shape). The full
recipe for all three is in [docs/embedding.md](docs/embedding.md). To vendor just
this engine-embedding path, `make lite` cuts a flat, drop-in source bundle of the
examples and the units they need (see
[Installing and consuming](#installing-and-consuming)).

## Theming

A theme is the look: it draws every window frame, button face, and control from a
plain descriptor, so the widgets stay look-neutral. Two ship with PGUI, and the
same program renders in either with no code change.

| | |
|---|---|
| ![System 7 theme](docs/images/theme-system7.png) | ![Windows XP theme](docs/images/theme-winxp.png) |
| `TSystem7Theme`, the classic Macintosh look | `TWinXpTheme`, the Windows XP (Luna) look |

Pick a theme by name and hand it to the app:

```pascal
theme := PgMakeTheme('winxp');       { or 'system7'; the app frees it }
app   := TApp.Create(host, theme);
```

Or leave the choice to a config file, so a user can set it without a rebuild. The
`theme` key under `[pgui]` (or a per-app `[pgui "myapp"]` subsection) selects it:

```pascal
cfg := TPgConfig.Create;
theme := PgMakeTheme(cfg.GetApp(PgAppName, 'theme', 'system7'));
cfg.Free;
```

Render the gallery in each theme to compare them, which also refreshes the two
screenshots above:

```sh
make run-themes    # renders the gallery in every theme, saves a PNG of each
```

A custom look is a new `TTheme` subclass: override its `Draw*` methods and metrics.
The two shipped themes are the worked examples. See
[the design notes](DESIGN.md) for the seam.

## Screenshots

| | |
|---|---|
| ![Finder window](docs/images/finder.png) | ![File dialog](docs/images/filedlg.png) |
| The Finder-style file window | The open/save file dialog |
| ![Code editor with find bar](docs/images/findbar.png) | ![Form controls](docs/images/controls.png) |
| A code editor with syntax highlighting and a find bar | Form controls |
| ![Data table](docs/images/table.png) | ![Tree outline](docs/images/tree.png) |
| A sortable data table | A tree outline |
| ![Windows XP theme](docs/images/winxp.png) | ![Embedded window manager](docs/images/embedded.png) |
| The Windows XP (Luna) theme | The embedded window manager |

## Requirements

- Free Pascal Compiler (FPC) 3.2.2 or newer.
- SDL3, with development headers, for the SDL3 backend.
- FreeType2, with development headers, for font rasterizing.
- A C compiler and `pkg-config` to build the small font-glue object.
- A display to run a program: X11 on Linux, or the native window server on macOS
  and Windows. On Linux a window manager is optional, needed only to drag or
  resize a window; on macOS and Windows the system supplies one.

On macOS the dependencies come from Homebrew:

```sh
brew install fpc sdl3 freetype pkg-config
```

The test suite also uses ImageMagick (`convert`) to convert and compare the
captured frames, and on Linux `Xvfb` to run the GUI headlessly. The library and
examples do not need either.

## Building

From the repository root:

```sh
make            # build the library units, tests, and examples into build/
make check      # build and run the whole test suite, capturing every screen
make examples   # build just the example programs
```

The build compiles the Pascal units into `build/` and a small C object
(`build/pgfont_ft.o`) that wraps the FreeType rasterizer. SDL3 and FreeType are
located through `pkg-config`, so no machine path is baked in. The Makefile reads
`uname` and adjusts: on Linux `make check` runs the GUI tests under Xvfb, and on
macOS it runs them against the window server as a background app, so a test run
adds no Dock icon and does not steal focus.

## Quick start

The smallest real program opens a window with a label and a button:

```pascal
program hello;
{$mode objfpc}{$H+}
uses SysUtils, pgtheme, pghostsdl, pgfontft, pgui, pgapp;

var
  host:  TSdlHost;
  theme: TTheme;
  app:   TApp;
  win:   TWindow;
  lbl:   TLabel;

procedure OnClick(sender: TWidget);
begin
  lbl.Caption := 'Clicked.';
end;

begin
  host  := TSdlHost.Create(15);          { 15px text; the host finds a font }
  theme := TSystem7Theme.Create;
  app   := TApp.Create(host, theme);

  win := app.NewWindow('Hello PGUI', [wfClose, wfZoom, wfDrag], 320, 160);
  lbl := TLabel.Create(win.Content, 'Press the button.', 16, 16);
  with TButton.Create(win.Content, 'Click me', 16, 52, 100, 28) do
    OnClick := @OnClick;

  app.Run;                               { closing the window ends the loop }

  app.Free; theme.Free; host.Free;
end.
```

See [the tutorial](docs/tutorial.md) for a walk through layout, menus, dialogs, and
writing your own widgets.

## Examples

The `examples/` directory holds complete, runnable programs, from a few lines to a
working file browser. Build one and run it on an X display:

```sh
make run-counter   # a count label and +/- buttons: layout and callbacks
make run-form      # a settings form: the form controls and a modal notice
make run-browser   # a file browser on the real filesystem, with a menu
make run-hello     # the minimal template
make run-gallery   # chrome, buttons, and a menu bar in both modes
make run-inventory # the Finder over abstract data (a game inventory)
make run-gamebars  # a custom animated widget: game life and mana bars
make run-embedded  # many PGUI windows managed inside one game surface
```

| | | |
|---|---|---|
| ![counter](docs/images/ex-counter.png) | ![form](docs/images/ex-form.png) | ![browser](docs/images/ex-browser.png) |
| `counter` | `form` | `browser` |

An app is not limited to the built-in widgets. Subclass `TWidget`, override
`Measure` and `Draw`, and draw straight to the canvas to give a control its own
look. [examples/gamebars.pas](examples/gamebars.pas) does this for a game HUD:
leaning life and mana bars that ease toward their value and sweep a highlight,
beside the stock `TProgressBar` for contrast.

![Custom game HUD bars animating beside the stock progress bar](docs/images/gamebars.gif)

`make run-<name>` launches on your current `DISPLAY`. Run PGUI on your own X server,
not your desktop screen `:0`; a throwaway one works:

```sh
Xephyr -screen 1024x768 :1 &      # GL-accelerated nested server
DISPLAY=:1 make run-browser
```

See [examples/README.md](examples/README.md) for the keyboard controls and the
font override.

## Documentation

- [Tutorial and quick start](docs/tutorial.md) - a guided introduction: windows,
  simple widgets, layout and packing, multiple windows, composites, and how to
  write and compose your own widgets.
- [API reference](docs/reference.md) - the units, classes, methods, and events.
- [Design notes](DESIGN.md) - the architecture, the seams, and the reasoning.
- A man page, `pgui(3)`, installs with the library (`man 3 pgui`).

The [docs index](docs/README.md) links these together.

## Installing and consuming

PGUI is distributed as source units, since a compiled FPC `.ppu` is tied to one
compiler version. Install it, then build a program against it with the flags the
installed `pgui-flags` helper prints:

```sh
make install PREFIX=$HOME/.local        # or /usr/local with sudo
fpc $(pgui-flags) myapp.pas             # build a program against it
```

`pgui-flags` prints the unit path, the prebuilt font object, and the SDL library
path, resolved through `pkg-config` when it runs. You can also vendor the `src/` and
`csrc/` directories into your own tree and point FPC at them. See "Consuming PGUI"
in [DESIGN.md](DESIGN.md).

For a game that embeds PGUI, `make lite` cuts a smaller drop-in bundle: one flat
directory with only the source the three engine examples need, the worked
examples, and a `build.sh` build note, packaged as `pgui-lite-<version>.tar.gz`.
None of the examples use SDL's 2D renderer: one draws the GUI into a buffer with
no SDL at all, one through the game's own OpenGL, and one through Vulkan headless.
It leaves out the SDL renderer canvas and the multi-window host, the OS-native
backends, FreeType, the composites, and the Windows cross-build. Add its files to
your own build and point FPC at the one directory.

## Architecture

PGUI is built behind seams so the widgets stay independent of any backend:

- `pgcanvas` - the drawing seam (`TCanvas`): rectangles, lines, text, bitmaps, and a
  nesting clip stack. A backend implements it.
- `pgtheme` - the chrome and look seam (`TTheme`) and the System 7 theme: it draws
  every border, button face, and control from a plain descriptor, not a widget.
- `pgui` - the widget core: the tree, layout, hit testing, focus, and every widget.
- `pghost` / `pghostsdl` - the window-host seam and its SDL3 implementation.
- `pghostx11` / `pghostwin32` / `pghostcocoa` - OS-native hosts, the third through
  fifth implementations of the host seam: each opens a real OS window, takes its
  input, and draws the software canvas to the screen with no SDL.
- `pghostembed` / `pgwm` - the embedded host and its in-surface window manager, the
  second implementation of the host seam, for a game surface.
- `pgapp` - the shell (`TApp`): owns the windows, runs one event pump, binds each
  window to a host window, and drives the menu bar.

Models and composites (`pgtextedit`, `pgmenu`, `pgfs`, `pgbrowse`, `pgicons`,
`pgfinder`, `pgfiledlg`, `pgsyntax`) sit on top. The full map is in
[DESIGN.md](DESIGN.md).

## Status

PGUI works and is tested: every widget has a headless logic test and a rendered
screenshot check, all wired into `make check`. It is young, so expect rough edges.
It runs on Linux/X11, on macOS, and on Windows, all through the SDL3 backend. The
macOS build is native to Apple Silicon (FPC and SDL3 from Homebrew) and the whole
suite passes there. The Windows build cross-compiles with FPC and is tested under
Wine (`make wine-check`), the Finder and file dialog included. The SDL3 backend
runs in both modes, multi-window and embedded; the text views scroll horizontally;
and two themes are available. On macOS, top-mode menus can use the real system
menu bar through a Cocoa bridge (`pgmenumac`). Three OS-native backends are also
built and tested beside SDL3: X11 over Xlib, Win32 over GDI, and Cocoa. Each opens
a real OS window and takes its input, then draws the software canvas to the screen
with no SDL, and each carries borderless System 7 chrome with native move and
resize, plus clipboard support. The API may still shift.

The current version is 0.4.0 (the `VERSION` file holds the number, and a build
reports it through `PGUIVersion` in the `pgversion` unit). The
[changelog](CHANGELOG.md) records what has landed.

## License

This project is offered under `0BSD OR CC0-1.0 OR Unlicense`: use it however you like.
The most files are machine-written and carry no copyright.
