# Examples

Small programs that use PGUI, meant to be run by hand. They are built with the
project `Makefile` from the repository root.

- `hello.pas` - the smallest real app: one window, a label, and a button. Copy it
  as the starting point for your own program.
- `counter.pas` - a beginner example: a count and three buttons in a column box,
  laid out rather than placed by hand. Shows the box layout and callbacks.
- `form.pas` - an intermediate example: a group box of controls (a checkbox, a
  radio group, a combo, a slider, a spinner) with a Save that pops a notice and a
  Cancel that quits. Shows the controls, a row layout, and a modal.
- `browser.pas` - an advanced example: the Finder composite on the real
  filesystem, read-only, with a menu (Home, Up, toggle hidden, Quit) and a status
  line. Shows a composite widget, a menu, and a filesystem model.
- `gallery.pas` - a window with the System 7 chrome, labels, buttons, and a menu
  bar wired through the app. Buttons and menu items open a second window, change a
  status line, or quit. Pass `frame` or `top` to pick the menu-bar mode, or set
  `menubar` in the config file. Pass `--theme system7` or `--theme winxp` to pick
  the theme (or set `theme` under `[pgui "gallery"]` or `[pgui]` in the config).
  With `--shot` it saves a screenshot; `--out path` directs where. `make run-themes`
  uses these to render the gallery in every theme and save a PNG of each to
  `docs/images/`.
- `inventory.pas` - the Finder over abstract data, not files: a game inventory
  (categories of items) in the same `TFinderWindow` the file browser uses, through a
  `pgbrowse` model. Enter a category, select an item, or jump with a place. A second
  window shows the same data as a details table (`TBrowseTable`) with the model's own
  columns (Name, Type, Qty). Pass `--shot` to render one frame to each of
  `build/inventory.bmp` and `build/inventory-details.bmp`.
- `embedded.pas` - the embedded backend: one SDL window hosting three PGUI windows
  on one surface, which PGUI's own window manager stacks, raises, drags, and
  resizes. It links the stb_truetype text backend, not FreeType. Drag a title bar
  to move a window, the bottom-right grip to resize, and click a lower window to
  raise it. Pass `--shot` to render one frame to `build/embedded.bmp`.
- `enginedemo.pas` - driving PGUI the way a game engine would, with no SDL. It
  renders the GUI into a portable `TMemCanvas` buffer, composites it over a scene,
  feeds a synthetic click through the `pginput` and `pgembed` helpers, and writes
  the frame to `build/enginedemo.ppm`. Pass `--theme system7` or `--theme winxp`
  to render the embedded GUI under either theme (default system7). See
  [docs/embedding.md](../docs/embedding.md) for the full engine-integration recipe.
- `gamebars.pas` - write your own widget. It defines `TGameBar`, a HUD life and
  mana bar declared in the program rather than the library, that subclasses
  `TWidget` and draws straight to the canvas instead of through the theme: a
  leaning parallelogram in its own tint, with the fill easing toward the value
  and a brighter band sweeping across it. A stock `TProgressBar` sits below for
  contrast. Click Damage, Heal, Spend, or Regen and watch the fill ease to the
  new level; the window sets `Animated` so it keeps repainting with no events.
  Pass `--shot` to render one frame (with the motion frozen) to
  `build/gamebars.bmp`, `--out path` to direct it, `--theme system7|winxp` for the
  chrome.
- `fonts.pas` - per-role fonts. A canvas maps a text role (title, heading,
  label, body) to a face, and the host binds a font to each role with
  `SetRoleFont`, so the chrome and widgets draw in different fonts: a blocky CC0
  display face for the title and headings, a pixel face for labels, and a plain
  readable face for body text. A role with no face falls back to the body font.
  Pass `--shot` to render one frame to `build/fonts.bmp`, `--theme winxp|sprite`
  for the chrome.
- `vecicons.pas` - the vector icon set (`pgvec`): a labeled catalog of every
  built-in icon, each drawn and named, so one glance shows the whole CC0 set and
  that the strokes stay crisp. It links the icon-art object. Pass `--shot` to render
  one frame to `build/vecicons.bmp`.

The three graded examples (`counter`, `form`, `browser`) are the ones the
[tutorial](../docs/tutorial.md) draws its snippets from.

## Build

```
make examples          # build every example into build/
make example-hello     # build just one
```

## Run

`make run-<name>` builds an example and launches it on your current `DISPLAY`:

```
make run-hello
make run-counter
make run-form
make run-browser
make run-gallery
make run-gamebars
make run-embedded
make run-inventory
```

`make run-%` passes no arguments. To run with arguments (a menu mode, say), build
first and launch the binary directly:

```
make example-gallery
DISPLAY=:1 build/gallery top
```

Use your own X server, not your desktop's screen `:0`. For a throwaway server:

```
Xephyr -screen 1024x768 :1 &      # GL-accelerated nested server
# or, headless:
Xvfb :1 -screen 0 1024x768x24 &
DISPLAY=:1 build/gallery
```

A window manager is optional for clicking buttons and menus. It is needed only to
drag or resize a window, since PGUI hands those to the host window manager through
a hit test.

`Tab` and `Shift-Tab` move keyboard focus between a window's buttons, drawing a
focus ring on the focused one; `Space` or `Return` presses it.

The menu bar also takes the keyboard, in either mode. Press `F10` to focus the
bar, then `Left`/`Right` to move between titles, `Down`/`Up` through a menu's
items, `Enter` to choose, and `Escape` to back out.

## Fonts

The examples let the host find a font on its own, so there is no path to set. To
force a particular font, set `PGUI_FONT` to a `.ttf` file:

```
PGUI_FONT=/path/to/Some.ttf build/hello
```
