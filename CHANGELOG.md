# Changelog

All notable changes to PGUI are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.5.6] - 2026-12-16

### Changed

- `TTabView` draws its content panel through `TTheme.DrawPanel` instead of a
  hardcoded white fill with a black frame, so a theme controls the tab body
  surface. The light themes render their panel colour (System 7 light gray, XP
  beige) and the sprite theme its stone well, so a dark theme no longer shows a
  white panel under the tabs.

## [0.5.5] - 2026-12-16

### Added

- `TTheme.SelectionBg` and `TTheme.SelectedTextInk`: the fill behind a selected
  run of text or a selected row, and the ink for text drawn on it. Widgets that
  highlight a selection draw through them, so a theme controls its own selection
  colour. The base is a black fill with white text (unchanged for the light
  themes); `TSpriteTheme` uses a brass highlight with dark ink.

### Changed

- The text-bearing widgets that still hardcoded their ink and selection colour
  now draw through the theme: `TCombo`, `TTextField`, `TList`, `TTable`, and
  `TTree` (and the multi-line `TTextArea`). They route body text through
  `TTheme.TextInk` and the selection highlight through the new `SelectionBg` /
  `SelectedTextInk`, so a dark theme renders a readable field, list, and
  selection. The light themes are unchanged, since the base colours match the
  former hardcoded values.

## [0.5.4] - 2026-12-16

### Changed

- Runtime PNG loading is now pure Pascal. `pgimage` decodes through the vendored
  `ppng` unit, a single-file baseline PNG decoder with its own inflate, in place
  of the `pgimage_stb.c` glue over `stb_image.h`. PNG loading no longer needs a C
  toolchain, and it can no longer clash at link with a consumer that embeds its
  own stb_image (a mesh or texture loader often does), so the `STB_IMAGE_STATIC`
  workaround is gone. The `pgimage` API (`PgLoadPng`, `PgLoadPngFromMemory`) is
  unchanged.
- The remaining widgets that hardcoded their text ink now draw it through
  `TTheme.TextInk`, so a dark theme controls it: the action bar's slot hotkey and
  the captions of `TCheckBox`, `TRadioGroup`, and `TStepper`. They were black on
  any theme before, unreadable on a dark panel.

### Removed

- `csrc/pgimage_stb.c`, `csrc/pgimage.h`, and the vendored `csrc/stb_image.h`,
  replaced by the pure-Pascal `ppng` decoder.

## [0.5.3] - 2026-12-15

### Added

- A crystal orb gauge. `TTheme.DrawOrb(cv, r, fillNum, fillDen, liquid)` draws a
  round HUD fill meter (health, mana and the like) filled from the bottom in one
  of four liquid colours (`TOrbLiquid`). The base theme draws a simple framed
  gauge; `TSpriteTheme` composites the kit's layered globe art (socket, liquid
  clipped to the fill level, glass overlay, ornate bezel), so the dark-fantasy
  theme maps the kit's crystal orbs. The globe sprites ship under
  `assets/themes/darkfantasy/hud_bars_globes`.

## [0.5.2] - 2026-12-15

### Added

- Item icons from a colour image. `TIconGlyph` gains an optional `Img`
  field; when set, the item widgets (`TItemGrid`, `TItemSlot`, `TActionBar`)
  draw it through `DrawImage` scaled into the icon box, in place of the vector
  or bitmap glyph, so an item icon can be a sprite from a kit. The stack-count
  badge now draws in the theme's `TextInk` rather than a hardcoded `clBlack`,
  so it reads on a dark theme.

### Fixed

- The `pgicons` glyph builders (`PgBuildGlyph`, `VecGlyph`) zero-init the glyph
  record, so a new `TIconGlyph` field is nil rather than stack garbage.

## [0.5.1] - 2026-12-15

### Fixed

- The embedded stb_image in the `pgimage` C glue is now compiled static
  (`STB_IMAGE_STATIC`), so it no longer clashes at link time with a consumer
  that embeds its own copy of stb_image, as a model or texture loader often
  does.

### Added

- A theme default text ink. `TTheme.TextInk` returns the foreground colour for
  application text on the theme's content surface, `clBlack` in the base and the
  light themes and `clIvory` in the sprite theme. `TLabel` now defaults its
  `TextColor` to the new `clDefault` sentinel, which draws in `TextInk`, so a
  label reads on a dark theme without the application colouring each one; setting
  `TextColor` still overrides the theme for a single label. A `tests/gamescreen`
  shot test composes a game overlay (inventory grid, character panel, hotbar)
  through the sprite theme and confirms the labels read from the theme ink.

## [0.5.0] - 2026-12-15

### Added

- Colour images on the canvas. A `TImage` resource and `DrawImage` draw a
  sub-rectangle of an image into a destination rectangle, scaled and tinted, and
  a `DrawNineSlice` helper stretches a bordered image by fixed margins. They draw
  on the portable software canvas, the SDL renderer, and the retained GPU
  draw-list on both backends (OpenGL and Vulkan); the draw-list carries image
  pixels on a second per-image texture path separate from the coverage atlas the
  glyphs and icons share. The backends track their own GPU handles, so a theme
  owns and frees its images independently. A new `pgimage` unit loads a PNG into
  an image through stb_image (`PgLoadPng`, `PgLoadPngFromMemory`), and reads a
  9-slice kit's margins (`PgReadNineMargins`).

- A sprite theme, `pgthemesprite.TSpriteTheme`. It is a `TTheme` that draws the
  whole chrome from a kit of PNG sprites, 9-slicing frames and buttons so they
  stretch cleanly, so a game skins the interface with its own art rather than the
  primitive-drawn looks. A CC0 dark-fantasy asset set ships under
  `assets/themes/darkfantasy` as an example kit.

- Fonts by role. A `TFontRole` (body, label, heading, title, mono) on the canvas,
  with role-aware `DrawText`, `TextWidth` and `TextHeight` overloads that pick a
  font per role; `TFontCanvas` holds a face and glyph cache per role and falls
  back to the body font where a role is unset, so one font stays the default. The
  three built-in themes and the sprite theme draw the window title in the title
  role, captions in the heading role and menu, button and tab text in the label
  role; `TLabel` gains a `Role` so a label can be promoted to a heading; and a
  native host binds a font to a role for every window with
  `TWindowHost.SetRoleFont`, backed by the new `pgrolefont` helper. A `fonts`
  example shows the chrome and widgets in different CC0 Kenney fonts under any
  theme.

- The lite embedding bundle now includes `pgimage` and `pgthemesprite` and the
  stb_image glue, so a game that embeds PGUI can draw images, use a 9-slice, and
  skin the chrome from its own PNG kit.

## [0.4.0] - 2026-12-14

### Added

- A `make macapp` target packages a built binary into a double-clickable macOS
  `.app` bundle, through the reusable `dist/macapp/make-app.sh`. It is
  parameterized by the binary, bundle name, identifier, and an optional icon (a
  `.icns`, or a square `.png` it builds into one with `iconutil` and `sips`), so
  any program bundles the same way. macOS only; off Darwin the target skips.

- Sixteen vector icons, cooked from CC0 line SVGs through `svg2xvh` into the
  built-in set, which is now 91: a directional arrow family (up, down, left,
  right, the two lower diagonals, the two-way horizontal and vertical pairs, and
  a diagonal-out expand) and the game-leaning icons the roadmap had deferred
  (achievement, bag-lock, bag-work, test-tube, file-certificate, file-signed,
  trash-alert). This clears the icon gap-fillers item.

- A release workflow (`.github/workflows/release.yml`) builds the lite embedding
  bundle on a version tag and attaches its tarball, with a SHA-256 checksum, to
  the GitHub release. It checks the tag against the `VERSION` file and runs the
  same `make lite` verify build CI uses, so the published bundle is one that
  compiles on its own. This finishes the Arc 26 release automation.

- HiDPI support for the three OS-native backends (X11, Win32, Cocoa). The software
  canvas takes a scale factor: the widget tree and the theme keep drawing in
  logical pixels, while the backing buffer and the glyph rasterization run at
  device resolution, so text and lines are crisp on a Retina or high-DPI display
  rather than magnified. The glyph boundary table stays indexed by the real text
  and the logical text metrics divide the device metrics back down, so layout is
  unchanged. Each host sizes its window and buffer at the device resolution, opens
  its font at the device size, maps input back to logical pixels, and presents at
  device resolution; the X11 host reads the factor from `Xft.dpi`, Win32 from the
  system DPI, and Cocoa from the backing scale factor. `PGUI_SCALE` overrides the
  detected factor. Scale is an integer: a fractional display factor is rounded, so
  the pixel geometry stays exact. The SDL and embedded backends are unchanged. A
  new headless `hidpi` test covers the canvas, and the `x11`, `win32`, and `cocoa`
  host tests each run again at scale 2.

- `TTextField` takes an optional `EchoChar`, for a password field. When it is set,
  the field draws that one glyph per character in place of the real text, and
  suppresses Copy and Cut so the hidden text cannot be lifted from the clipboard;
  editing, `OnChange`, and `Text` still see the real content. Empty (the default)
  echoes the text literally, as before. The glyph boundary table stays indexed by
  the real text while its pixel columns measure the masked glyphs, so the caret,
  click hit-test, and selection stay correct when the echo glyph is a different
  byte width than the character it stands in for. The `textfield` test covers the
  masking, the clipboard suppression, and a click landing on the right offset
  through a multibyte echo glyph.

### Changed

- The FreeType font-glue unit `pgfontnative` is renamed `pgfontft`. The name
  described it as an OS-native thing, but it is the desktop build's FreeType
  wiring, the counterpart to the embedded `pgfontembed`. A program that names
  the unit in its `uses` clause updates the one word.

### Fixed

- The syntax highlighter ends a string at the line end. A Pascal string cannot
  span lines, but the scanner ran an opening quote on to the next quote anywhere
  later, so one stray quote coloured the rest of the buffer as a string. It now
  stops at a newline as well as at the closing quote. The `editor` test covers an
  unterminated quote not bleeding onto the next line.
- The config reader no longer loses a section whose header has a trailing comment,
  and keeps a `#rrggbb` value. A `[section]` line with a comment after the `]` was
  not recognised as a header, so the keys under it bound to the previous section;
  the reader now reads the name between the brackets wherever the `]` sits. And an
  inline comment is now a `#` or `;` only when whitespace precedes it, so a value
  that is itself such a token, like a `#rrggbb` colour, is kept whole instead of
  truncating to empty. The `config` test covers both.
- The save dialog no longer overwrites a filtered-out file without asking. The
  overwrite check scanned the filtered view (`FModel.Count`/`Entry`), so saving
  over a file the active format filter hid skipped the "Replace?" prompt and
  replaced it silently. The model now answers `HasFile` from its full listing,
  independent of the filter, and the dialog's overwrite check uses it. The
  `filedlg` test covers saving over a filter-hidden file.
- A widget no longer double-frees when a child is freed directly. `TWidget`
  tracked its parent but `Destroy` never detached from it, so freeing a child on
  its own (not through the parent's `RemoveChild`) left the parent holding a
  dangling pointer that it freed a second time when it was destroyed. `Destroy`
  now removes the widget from its parent's child list, and frees its own children
  from a list it clears first so a child's detach cannot disturb the walk. The
  `destroy` test covers the direct-free case.

## [0.3.0] - 2026-12-13

### Changed

- The embedded host (`pghostembed`) drains its event queues in linear time. It
  dequeued by deleting the front of a dynamic array, which shifted every
  remaining event down one slot, so draining a burst of N events cost O(n^2). The
  input and output queues are now fixed-capacity ring buffers with O(1) push and
  pop and no per-event allocation. The input queue drops the newest event when
  the caller floods it past the cap, giving the host a bounded depth instead of
  unbounded growth.
- The text-edit engine (`pgtextedit`) records undo as per-edit deltas with a
  bounded history, instead of a full copy of the whole text on every edit. Each
  undo step now stores only the changed span (the removed and inserted text) plus
  the caret and a run snapshot, so typing in a large buffer no longer retains a
  full copy of it per keystroke, and the history is capped so a long session no
  longer grows without end. Undo and redo restore the text, caret, and styles
  exactly as before, and a typing run still collapses to one step.
- The text area (`TTextArea`) re-wraps only the edited line on a keystroke, not
  the whole buffer. An edit now re-wraps the hard line(s) it touched and shifts
  the visual lines after them by the edit's length change, so a keystroke's cost
  no longer scales with document size, only with the edited line. The engine
  (`pgtextedit`) reports the byte range of the last edit (`LastEdit`) for the
  widget to splice. A full re-wrap still runs on a width change or the first
  layout.
- The text area (`TTextArea`) wraps a line in time linear in its length. The wrap
  scan measured the whole line prefix from its start on every character, which is
  O(L^2) per hard line and bit hardest in the non-wrapping editor, where a long
  line never breaks and the prefix grew to the whole line. It now keeps a running
  width and measures only the one or two codepoints each step adds, kerning
  included, so the result is identical but the cost is linear. An 80k-character
  line drops from seconds to milliseconds.
- The table (`TTable`) sorts in O(n log n). It used an insertion sort that was
  O(n^2) and parsed a numeric cell with `StrToFloatDef` on every comparison, so a
  header click on a large table froze the UI. It now extracts each row's sort key
  once and runs a stable bottom-up merge sort over row indices, so equal keys keep
  their prior order in either direction. A worst-case 60k-row sort drops from
  minutes to tens of milliseconds.
- The widget core was split out of the single `pgui` unit into eight topical
  units: `pgwidget` (the base widget and the shared event, callback, enum, and
  constant types), `pgcontrols`, `pgtextentry`, `pgscroll`, `pgtextview`,
  `pgdataview`, `pgwindow`, and `pgcontainer`. `pgui` is now a thin umbrella that
  re-exports every public name, so a program that uses `pgui` is unchanged. The
  one true reference cycle (the window, the modal, and the popup menu) stays
  inside `pgwindow`. The 5,900-line file had grown hard to navigate and review.
- The retained draw-list atlas (`pgdrawlist`) is now a stack of fixed-height
  pages with least-recently-used eviction, so a run heavy in distinct glyphs
  (CJK or dynamic text) keeps the atlas bounded instead of growing VRAM without
  end. A glyph records the page and generation it packed under and re-packs if
  its page was recycled since. The bookkeeping is per page, not per glyph. A new
  headless test, `make drawlist`, drives far more distinct coverage than one page
  holds across many frames and checks the atlas does not grow with the frame
  count.

### Fixed

- The Win32 host holds the mouse through a drag. It set no capture, so a press
  that dragged outside the window stopped delivering moves and never saw the
  release, leaving a scrollbar, slider, selection, or window drag stuck the
  moment the pointer left the window. The host now captures the pointer while a
  button is down and releases it when the last button comes up.
- The Win32 host enters characters above the basic plane. The window was an ANSI
  class, so `WM_CHAR` carried code-page bytes and could not represent an astral
  character (an emoji, say) at all. The window is now a Unicode class, and the
  host combines the UTF-16 surrogate pair such a character arrives as into one
  text event instead of two broken halves.
- The X11 host fails with a clear message on an unsupported visual. It wrapped
  its 32-bit canvas in an XImage assuming a TrueColor visual at depth 24 or 32
  (the modern default); on an 8-bit palette or 16-bit visual that rendered
  garbage or raised a BadMatch later. It now checks the default visual at startup
  and reports the mismatch instead.
- The X11 host delivers non-ASCII and composed text as UTF-8. It looked keys up
  with `XLookupString`, which returns Latin-1 bytes and knows nothing of dead
  keys or an input method, so an accented letter arrived as a stray byte and a
  composed character not at all. The host now opens an input method, gives each
  window an input context, and looks presses up with `Xutf8LookupString`, so a
  dead-key sequence or an accented key becomes the right UTF-8 text. It falls
  back to the plain lookup when no input method is running, so ASCII still works.
- The X11 host sets the window title as UTF-8. It stored only the legacy
  `WM_NAME`, which expects Latin-1, so a non-ASCII title went out as mojibake. It
  now sets `_NET_WM_NAME` as UTF-8, which modern window managers and taskbars
  read, and keeps the legacy name as a fallback.
- The X11 host reads a clipboard paste larger than one transfer. A big selection
  arrives through the INCR protocol, which `ClipGet` did not handle, so a paste
  over roughly 256 KB came back wrong. The host now gathers the INCR chunks until
  the transfer ends. Verified against a one-megabyte paste.
- The embedded host reuses a closed window's slot. `OpenWindow` always appended
  and `CloseWindow` only marked a slot free, so repeatedly opening and closing
  windows grew the array without bound and every scan walked the dead slots.
  A new window now takes the first free slot and extends the array only when all
  are in use.
- A window no longer keeps a dangling pointer to a freed widget. The window and
  a modal held raw keyboard-focus and mouse-capture pointers, and nothing cleared
  them when a widget was freed, so a callback that rebuilt its own subtree left
  the next mouse or key event to dereference freed memory. `TWidget.Destroy` now
  asks the root window or modal to drop any focus or capture reference to the
  widget going away, and each widget runs this so a whole subtree is covered. A
  new headless test, `make destroy`, drives the case.
- The Ctrl modifier reaches the widgets through the app shell. `TApp` copied only
  the Shift modifier from a host key event, so every Ctrl editing shortcut and
  Ctrl-arrow word move was dead when input ran through the shell, even on a
  backend that reported Ctrl held.
- The native backends deliver the Ctrl editing shortcuts to the widgets, not only
  the SDL backend. The X11, Win32, and Cocoa key handlers mapped only the
  navigation keys, so a letter or digit press dropped out entirely once the
  shortcut modifier was held, and copy, paste, select-all, and undo never reached
  a text widget. A press with Ctrl held (or Command on macOS) is now delivered as
  a key press carrying the letter's or digit's HID id, while a plain press stays
  text, so typing is unchanged.
- An embedded window no longer paints past its own rect. The offset sub-canvas
  (`pgsubcanvas`) never clipped, and nothing else did, so on the shared surface a
  window could draw over a neighbour, the icon strip, or the window above.
  `TApp.PaintWindow` now clips each window's paint to its rect, which the widgets
  nest within. On a native host the canvas is the whole window surface, so the
  clip costs nothing and matches what the OS window already does.
- The embedded window manager (`pgwm`) moves focus off a window it hides.
  Iconifying the focused window, or removing it, left focus on it (removal fell
  to the top window even when that was iconified), so keys and text routed to a
  window the user could not see. Focus now falls to the topmost non-iconified
  window, and the host emits the blur and focus events because the focused id
  actually changes.
- The multi-line text area (`TTextArea`) keeps the caret in view after an edit.
  `Changed` marked the wrap stale but then scrolled to the caret using the line
  layout from before the edit, so pressing Enter on the bottom visible line left
  the caret one line below the viewport until the next keypress. The wrap is now
  rebuilt before the caret-visibility scroll, and a sentinel line plus a rewrap
  at the top of the key handler keep Home and End from indexing an empty or stale
  line list.
- The text-edit engine (`pgtextedit`) no longer records an undo step for a
  no-op. `Insert` at a full `MaxLen` field, `DeleteBack` at the caret start, and
  `DeleteForward` at the end pushed an undo record and cleared the redo stack
  without changing the text, so one Undo appeared to do nothing and the user had
  to press it twice. Each now returns before touching the undo stack when the
  call changes nothing. The `MaxLen` clamp also backs off to a UTF-8 boundary, so
  filling a field no longer truncates a multibyte character into an invalid half.
- The software canvas (`pgcanvasmem`) composites correctly over a non-opaque
  pixel. Its blend did not weight the destination colour by the destination
  alpha or divide by the output alpha, so drawing onto a transparent or
  semi-transparent buffer darkened the colour (opaque white at half alpha stored
  `$80808080` instead of `$80FFFFFF`). A GUI uploaded as a straight-alpha texture
  over a game scene got dim text and grey halos. The over is now a correct
  straight-alpha source-over; compositing onto an opaque pixel is unchanged.
- Text now renders as UTF-8. `pgfontcanvas.DrawText` and `TextWidth` decoded
  each byte as a codepoint, so non-ASCII showed as per-byte Latin-1 mojibake and
  the pen advance disagreed with the UTF-8-aware `pgtextedit` engine. They now
  walk whole UTF-8 sequences, so a multibyte character is one glyph with one
  advance, and a codepoint at or above `GlyphCacheMax` actually reaches the
  draw-live path (and the atlas).
- Editing keys work on the native backends. `MapX11Key`, `MapWin32Key`, and
  `MapMacKey` did not map Backspace, forward Delete, Home, or End, so only the
  SDL host delivered them and text could not be edited on the X11, Win32, or
  Cocoa hosts. They are mapped now, and the text gates drop DEL (`0x7F`) and, on
  Cocoa, the function-key private-use range, which the hosts had let through as
  text.
- The OpenGL backend (`pgbackendgl`) saves and restores every piece of GL state
  it changes (program, vertex array, buffers, active texture and binding, blend
  function and equation and the blend, cull, depth-test, and scissor-test
  enables, unpack alignment and row length, viewport, and scissor box), so a game
  that owns the context finds it untouched after a frame. It also restores on the
  no-geometry early-out. It forces the blend equation to `GL_FUNC_ADD` and the
  unpack row length to 0 while it draws, so the GUI composites and the atlas
  uploads correctly whatever the caller left set, rather than inheriting a
  non-additive equation or a nonzero row length.

## [0.2.0] - 2026-12-13

### Added

- An engine-agnostic embedding path, so a game can drive PGUI from its own
  renderer with no SDL. `pgfontcanvas.TFontCanvas` factors the text layer (glyph
  rasterizing, the cache, layout) out of the canvas, so a backend implements only
  `FillRect`, the clip hooks, and a coverage-sprite blit. `pgcanvasmem.TMemCanvas`
  is the portable reference backend into an RGBA buffer (no SDL, no display).
  `pginput` maps GLFW/raylib and ASCII keys to the seam's HID ids and builds the
  events, and `pgembed.TEmbeddedUI` makes one frame a Feed, Pump, Paint. The
  `enginedemo` example and `docs/embedding.md` show the whole path.
- Per-frame lifecycle hooks on the canvas seam: `TCanvas.BeginFrame(surfW, surfH)`
  and `EndFrame`, default no-ops that `pgembed.TEmbeddedUI` calls around every
  paint. A GPU driver sets its frame state and builds resources lazily in them, so
  the embedder drives a software or GPU driver through one path and never names
  the concrete backend. Existing backends are unaffected.
- A retained draw-list seam for GPU backends (`pgdrawlist`). `TDrawListCanvas` is
  a `TFontCanvas` that records a frame into one vertex buffer, one index buffer,
  and a command list (split only on clip changes) against one `R8` coverage atlas
  with a white texel, so a solid fill and a glyph share one branchless shader and
  one texture. A backend implements a single method, `TPgDrawBackend.RenderFrame`:
  upload the atlas on a version change, upload the geometry, set one ortho
  transform, and draw each command's index range at its base vertex. Indices are
  16-bit with a per-command base vertex, so there is no frame-wide vertex cap.
- Two worked backends on that seam. `pgbackendgl.TGLBackend` replays the draw list
  through core-profile OpenGL 3.3 (one shader, streaming vertex and index buffers,
  one `GL_R8` atlas texture, scissor clipping); it runs in a core profile,
  including the 3.2+ core a modern macOS app must request, and ports to GLES 3 and
  WebGL 2 with a shader version change. GL entry points load at runtime through a
  small loader (`pgopengl`), so no OpenGL library is linked. `pgbackendvk.TVkBackend`
  replays the same draw list through Vulkan (minimal bindings in `pgvulkan`, loaded
  at runtime via `dynlibs`, with the shaders baked to SPIR-V in `pgvkshaders.inc`
  by `make shaders-cook`), proving the seam is not GL-specific. The `enginegl`
  example drives the GL backend over a live core-GL scene (a spinning triangle)
  with SDL opening only the window and the GL context, for which the SDL3 binding
  gained the GL context calls; the headless `enginevk` example drives the Vulkan
  backend with no SDL. Verified rendering identical on Mesa lavapipe and an NVIDIA
  driver.
- The embedded backend: PGUI windows hosted inside one surface a game owns. The
  `pgwm` window manager stacks, raises, moves, and resizes them; `pghostembed` is
  the host over a caller-supplied canvas, drawing each window through a
  `pgsubcanvas` offset-and-clip canvas; `pgfontembed` is the stb_truetype text
  backend, so a game links no FreeType. The `examples/embedded.pas` demo hosts
  three PGUI windows in one SDL window.
- Window-manager friendliness for the embedded backend: per-window states
  (maximize, iconify) with toggles, a focus tracked apart from the
  z-top, keyboard window cycling with Ctrl+Tab, and snap-to-edge tiling on a drag
  (halves, quadrants, and a top-edge maximize). The title bar gains an iconify
  box both themes draw; the embedded host composites the focus ring, an
  icon strip for iconified windows, and a snap preview through
  `TEmbeddedHost.DrawDecorations`. The `examples/embedded.pas` demo is now a small
  window-manager playground. Also widened the keyboard focus ring on the checkbox
  and radio group, which clipped their box and label.
- Native vector icons (`pgvec`): a monochrome stroke-vector format (`.xvh`) cooked
  from CC0 SVGs by the host tool `svg2xvh` and compiled in, rendered through a new
  canvas `FillPoly` primitive so icons stay crisp at any size. The built-in desktop
  icons (the Finder, the icon view, the file dialog) are drawn from this CC0 set,
  retiring the ASCII-art bitmap glyphs.
- An abstract browse model (`pgbrowse`), so the Finder window drives any data, not
  only files: a `TBrowseModel` of named items (container or leaf, with an icon) and
  navigation. The filesystem is one model, through the `TFsBrowser` adapter.
  `TFinderWindow` binds a `TBrowseModel`; the `TFsModel` constructor still works. The
  `examples/inventory.pas` demo shows the Finder over a game inventory.
- Generic columns for a details view: `TBrowseModel` carries `ColumnCount`,
  `ColumnTitle`, `ColumnWidth`, `ColumnRightAlign`, and `ItemCell`, defaulting to a
  single Name column. `TFsBrowser` supplies the file columns (Name, Size, Kind), and
  the file dialog reads a model's columns instead of hardcoding them.
  `pgfinder.TBrowseTable` is a details (table) view of any browse model, so a
  non-file model shows its own fields; `examples/inventory.pas` adds a details
  window over the inventory (Name, Type, Qty).
- Windows filesystem support, so the Finder and file dialog work on Windows: `pgfs`
  gained a computer root that lists the drive letters, a `ChildPath` that joins with
  the native separator and turns a drive `C:` into the root `C:\`, an `Up` from a
  drive root to the drives view, and `USERPROFILE` as the home place. The Finder and
  file dialog are back in the Windows (Wine) render set.
- Horizontal scrolling in the editor: `TScrollArea` grew an opt-in horizontal bar
  with a bottom gutter, and `TEditor` turns it on so a long line pans into view as
  the caret reaches the right edge (`ScrollX`, `ScrollToX`, Shift-wheel to pan).
- A second theme, `TWinXpTheme`, the Windows XP (Luna) look: a blue gradient title
  bar with a right-side red close button, beige controls, gradient button faces,
  and sunken wells. `PgMakeTheme(name)` selects a theme from the `theme` config
  key (`system7` or `winxp`). The gradients compose from rows of `FillRect`, so the
  canvas seam is unchanged.
- An auto menu-mode: `PgMenuMode` resolves the `TApp` menu-bar placement from the
  `menu` config key, where `auto` follows the platform (top on macOS and a
  global-menu Linux desktop, frame otherwise).
- A Windows port: FPC cross-compiles to Win64 and the suite runs under Wine
  (`make wine-check`), with the SDL3 binding, Windows font discovery, and the
  System 7 chrome and widgets rendering through SDL3 and a Win64 FreeType.
- A macOS port, native on Apple Silicon (FPC and SDL3 from Homebrew), with the
  whole suite green. The SDL host now draws each window into a render-target
  texture and blits it on Present, so a headless screenshot reads back correctly
  on Metal, where a presented back buffer is undefined. Font discovery maps a
  family to a shipped system font, since macOS has no fontconfig. The embedded
  (stb_truetype) backend masks the FP exceptions its rasterizer would otherwise
  trap. The Makefile detects Darwin: it names the SDL3 library to the linker,
  runs the GUI tests against the window server as a background app in place of
  Xvfb, and builds the C glue for the compiler's own deployment target.
- A macOS system menu bar, through a Cocoa bridge (`pgmenumac`). SDL3 has no
  application-menu API, but an SDL3 macOS app is a Cocoa app, so the bridge mirrors
  a `TMenuBar` into an `NSMenu` with Objective-Pascal and attaches it with
  `[NSApp setMainMenu:]`. It plugs into `TApp` through two hooks, so `pgapp` stays
  backend-neutral: a program links `pgmenumac` and runs in top menu mode, and the
  menu lives in the real system bar instead of PGUI's drawn strip, with selections
  delivered to the usual `OnCommand` and `TApp.NativeMenuBar` reporting the OS owns
  the bar. Other platforms link an empty stub.
- `TApp.DefaultMenu`: a fallback menu bar every window inherits until it sets its
  own, so a new window is never menu-less. It works in both menu modes and shows
  through the macOS system bar, which keeps a multi-window app's menu from
  emptying when a menu-less window becomes active. The app owns the commands,
  delivered to whichever window is active.
- A Win32-native window backend (`pghostwin32`), a `TWindowHost` over the Win32 GDI
  API with no SDL: the `win32` and `win32app` exes import only the OS DLLs (gdi32,
  user32, kernel32) and link FreeType static. Each window's software canvas
  (`TMemCanvas`) RGBA buffer is blitted with `StretchDIBits` through a top-down
  `BI_RGB` DIB (the `$AARRGGBB` buffer is BGRA in memory, so no channel swap), which
  is option (a) of the drawing model. Input is translated in the window procedure
  (`WM_*` messages to the seam's events, virtual keys to HID scancodes, `WM_CHAR` to
  text); the window is a frameless `WS_POPUP` (the frame removed in `WM_NCCALCSIZE`)
  whose chrome hit test drives Windows' own move and resize loop through
  `WM_NCHITTEST`, with a min-size clamp in `WM_GETMINMAXINFO`; and the clipboard uses
  `CF_UNICODETEXT`. A program selects it by linking `pghostwin32` in place of
  `pghostsdl`. The `win32app` test runs the whole shell over it, and the `win32` test
  drives synthetic messages and `WM_NCHITTEST` through the window procedure. HiDPI is
  deferred (1x). Cross-built to Win64 and tested under Wine (`make wine-check`). See
  `DESIGN.md`.
- An X11-native window backend (`pghostx11`), a `TWindowHost` over Xlib with no
  SDL: the `x11` and `x11app` binaries link only `libX11` and `libfreetype`. Each
  window's software canvas (`TMemCanvas`) RGBA buffer is wrapped in an `XImage` and
  blitted with `XPutImage`, which is option (a) of the drawing model (native window
  and input, not native drawing). Input translates the X queue (`XLookupString`
  for keys, the wheel from buttons 4/5, resize from `ConfigureNotify`,
  `WM_DELETE_WINDOW` to close); the window is borderless (`_MOTIF_WM_HINTS`) with
  client-side chrome whose drag and resize use `_NET_WM_MOVERESIZE` where the WM
  offers it, else a manual pointer-tracking fallback with a min-size clamp; and the
  clipboard is wired to the `CLIPBOARD` selection. A program selects it by linking
  `pghostx11` in place of `pghostsdl`. The `x11app` test runs the whole shell
  (`TApp`, widgets, a menu, the clipboard) over it, and the `x11` test drives
  synthetic input, chrome, and the clipboard serve/convert through the real server
  queue under Xvfb. HiDPI is deferred (1x for now). Linux only. See `DESIGN.md`.
- A macOS-native window backend (`pghostcocoa`), the first OS-native host, over
  `NSApplication` and `NSWindow` with no SDL: the `cocoa` binary links only
  `Cocoa.framework` and `libfreetype`. It draws through the software canvas
  (`TMemCanvas`), presenting each frame as a `CGImage` in an `NSImageView`, which is
  option (a) of the drawing model (native window and input, not native drawing).
  Input is translated from the content view and a window delegate into the seam's
  events; the borderless chrome drags and resizes from the hit test with a
  min-size clamp; and the clipboard is wired to `NSPasteboard`. A program selects
  it by linking `pghostcocoa` in place of `pghostsdl`. The `cocoaapp` test runs the
  whole shell (`TApp`, widgets, the system menu bar, the clipboard) over it. HiDPI
  is deferred: the backend runs at 1x logical size for now. See `DESIGN.md`.
- An embedded fallback font, so a program renders text even with no system font
  and no asset file anywhere (a bare machine, a single-file deploy). DejaVu Sans is
  subset to the UI glyph set (ASCII, Latin-1, common punctuation; about 34 KB) and
  baked into a committed C header the font glue links, mirroring the `.xvh` icon
  table. `pgfont.PgOpenFace` falls back to it after the disk search fails, and
  `PgFallbackFace` opens it directly. A new host tool `bin2c` bakes the header and
  `make font-cook` recooks it; the `fallbackfont` test renders from it with no file
  on disk.
- A lite source amalgamation for embedding PGUI in a game, built by `make lite`.
  It cuts a flat, drop-in directory with only the source the engine examples
  need (their transitive `uses` closure, the C glue files, their headers, the
  baked `.xvh` and fallback-font headers, and a `VERSION` file), the worked
  examples, and a `build.sh` build note, so a game vendors it with no PGUI
  Makefile. No example uses SDL's 2D renderer: `enginedemo` draws the GUI into a
  buffer with no SDL at all, `enginegl` draws it through the game's own OpenGL
  with SDL opening only the window and the GL context, and `enginevk` renders it
  headless through Vulkan. The target verifies the bundle compiles on its own,
  with no `src` in reach, then packages it as `pgui-lite-<version>.tar.gz`. It
  leaves out the SDL renderer canvas and the multi-window host, the native
  backends, FreeType, the composites, and the Windows cross-build.

### Fixed

- Robust font paths, so a binary finds its font from any working directory.
  `PgFindFont`'s vendored-font step now resolves against the running binary's real
  directory, asked of the OS (`/proc/self/exe` on Linux, `GetModuleFileName` on
  Windows, `_NSGetExecutablePath` on macOS), instead of `ParamStr(0)` or the
  current directory. A host given an explicit font path it cannot open falls back
  to that discovery through the new `pgfont.PgOpenFace`, rather than running with
  an invalid face, and `Ready` now reflects the font that actually opened (the
  SDL3 host did not check face validity before). The tests no longer hardcode a
  relative `assets/fonts/DejaVuSans.ttf`; each takes the font through the
  font-finding host constructor, as the examples do.

### Changed

- The version now lives in a plain one-line `VERSION` file instead of the
  makefile fragment `version.mk`, so a consumer can read the release without
  running the build, and the lite bundle ships it.

## [0.1.0] - 2026-12-09

### Added

- The widget core: `TWidget` with ownership, parent-relative bounds, hit testing,
  a two-phase layout (`Measure` and `Arrange`), and mouse and key dispatch.
- The layout box `TBox`: a row or column with padding, a gap, packing, alignment,
  a per-child grow weight, and `AlignFill` to fill both axes.
- Containers: `TPanel`, `TGroupBox`, `TScrollView`, `TTabView`, and `TSplit`.
- Scrolling: `TScrollBar` and the shared `TScrollArea` behind the lists, tree,
  table, icon view, and text widgets.
- Text input over a text-edit engine (`pgtextedit`): `TTextField`, `TInputLine`,
  the wrapping `TTextArea`, caret and selection, undo and redo, and clipboard
  cut, copy, and paste. Host-seam text input and clipboard in `pgclip`.
- Form controls: `TButton`, `TLabel`, `TCheckBox`, `TRadioGroup`, `TSpinner`,
  `TSlider`, and `TCombo`.
- Selection views: `TList`, sortable `TTable` with stable row ids, and the
  `TTree` outline with twisties.
- Dialogs: the modal stack in `TWindow`, `TModal`, `TDialog`, `TNotice`, and the
  floating `TPopupMenu`.
- Icon views: a two-plane glyph (`TIconGlyph`), the built-in glyph set
  (`pgicons`), `TIconCell`, and the `TIconView` grid with rubber-band select and
  inline rename.
- The filesystem model (`pgfs`) with a provider seam, and the `TFinderWindow` and
  `TFileDialog` composites built on it.
- The code editor: `TEditor` with a row API and style runs, a pluggable
  highlighter (`pgsyntax`) with a Pascal highlighter, and the `TFindBar` live
  search.
- Item widgets: `TItemSlot`, `TItemGrid`, and `TActionBar`.
- The menu model (`pgmenu`) and the `TApp` shell with one event loop and a
  frame-mode or top-mode menu bar.
- The native backend: the window-host seam (`pghost`), the SDL3 host
  (`pghostsdl`), the FreeType text backend (`pgfontnative`), and default-font
  discovery (`pgfontfind`), so a host needs no hardcoded font path.
- The System 7 theme (`TSystem7Theme`) behind the `TTheme` seam, and the config
  reader (`pgconfig`).
- Build and install: a Makefile that builds the toolkit, tests, and examples,
  `make check` to run the suite headless, `make install` to a PREFIX with a
  `pgui-flags` helper for consumers, and the installable `pgui(3)` man page.
- Documentation: the README, a tutorial, an API reference, the man page, a docs
  index, and three graded example programs (`counter`, `form`, `browser`).
- Project infrastructure: a CI workflow running `make check`, `CONTRIBUTING.md`,
  and a tracked `commit-msg` hook installed with `make hooks`.
