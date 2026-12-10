# PGUI

A native retained-mode GUI toolkit for Free Pascal, drawn in the minimalist style
of a classic System 7 Macintosh. It gives a Pascal program real windows, a menu
bar, the usual controls, and two larger composites, a Finder-style file window and
a small code editor, over a renderer-neutral core with an SDL3 backend.

![A file browser built on the Finder window composite](docs/images/ex-browser.png)

PGUI is a top-level shell toolkit, not a widget set embedded in a game: multiple
windows are in scope, and the host window manager owns drag-move and resize while
PGUI draws the chrome and the content. The look is deliberately spare. The code is
machine-written and in the public domain (see [License](#license)).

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
  strip at the top (top mode), chosen at startup.
- A renderer-neutral core: widgets draw only through a `TCanvas` and a `TTheme`, so
  the toolkit names no backend. A native SDL3 backend ships with it.
- Inventory item widgets (slot, grid, action bar) for game-style UIs.
- A gitconfig-style settings reader, a clipboard seam, and a UI-free filesystem
  model with a provider seam so it is testable with no disk.
- No font path in the source: the host finds a system font on its own.

## Screenshots

| | |
|---|---|
| ![Finder window](docs/images/finder.png) | ![File dialog](docs/images/filedlg.png) |
| The Finder-style file window | The open/save file dialog |
| ![Code editor with find bar](docs/images/findbar.png) | ![Form controls](docs/images/controls.png) |
| A code editor with syntax highlighting and a find bar | Form controls |
| ![Data table](docs/images/table.png) | ![Tree outline](docs/images/tree.png) |
| A sortable data table | A tree outline |

## Requirements

- Free Pascal Compiler (FPC) 3.2.2 or newer.
- SDL3, with development headers, for the native backend.
- FreeType2, with development headers, for font rasterizing.
- A C compiler and `pkg-config` to build the small font-glue object.
- An X11 display to run a program. A window manager is optional, and is needed only
  to drag or resize a window.

The test suite also uses `Xvfb` and ImageMagick (`convert`) to run and capture the
GUI headlessly, but the library and examples do not need them.

## Building

From the repository root:

```sh
make            # build the library units, tests, and examples into build/
make check      # build and run the whole test suite (headless, under Xvfb)
make examples   # build just the example programs
```

The build compiles the Pascal units into `build/` and a small C object
(`build/pgfont_ft.o`) that wraps the FreeType rasterizer. SDL3 and FreeType are
located through `pkg-config`, so no machine path is baked in.

## Quick start

The smallest real program opens a window with a label and a button:

```pascal
program hello;
{$mode objfpc}{$H+}
uses SysUtils, pgtheme, pghostsdl, pgfontnative, pgui, pgapp;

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
```

| | | |
|---|---|---|
| ![counter](docs/images/ex-counter.png) | ![form](docs/images/ex-form.png) | ![browser](docs/images/ex-browser.png) |
| `counter` | `form` | `browser` |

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

## Architecture

PGUI is built behind seams so the widgets stay independent of any backend:

- `pgcanvas` - the drawing seam (`TCanvas`): rectangles, lines, text, bitmaps, and a
  nesting clip stack. A backend implements it.
- `pgtheme` - the chrome and look seam (`TTheme`) and the System 7 theme: it draws
  every border, button face, and control from a plain descriptor, not a widget.
- `pgui` - the widget core: the tree, layout, hit testing, focus, and every widget.
- `pghost` / `pghostsdl` - the window-host seam and its SDL3 implementation.
- `pgapp` - the shell (`TApp`): owns the windows, runs one event pump, binds each
  window to a host window, and drives the menu bar.

Models and composites (`pgtextedit`, `pgmenu`, `pgfs`, `pgicons`, `pgfinder`,
`pgfiledlg`, `pgsyntax`) sit on top. The full map is in [DESIGN.md](DESIGN.md).

## Status

PGUI works and is tested: every widget has a headless logic test and a rendered
screenshot check, all wired into `make check`. It is young, so expect rough edges.
It runs on Linux/X11 and on Windows: the Windows build cross-compiles with FPC and
is tested under Wine (`make wine-check`), though the Finder and file dialog are not
Windows-ready yet (the filesystem model is Unix-shaped). macOS is deferred.
Known limits: the SDL3 backend is the only one shipped (an embedded backend is
planned behind the same seam), there is no horizontal scrolling in the text views,
and the theme is System 7 only. The API may still shift.

The current version is 0.1.0 (unreleased; `version.mk` holds the number, and a
build reports it through `PGUIVersion` in the `pgversion` unit). The
[changelog](CHANGELOG.md) records what has landed.

## License

The code is machine-written and carries no copyright. Every source file is offered
under `0BSD OR CC0-1.0 OR Unlicense`: use it however you like.
