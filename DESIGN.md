# PGUI Design

A retained-mode GUI toolkit in FreePascal. It grows out of a game GUI
that drew fake windows over a single canvas, and turns that into a shell that
opens real OS windows. The same core also runs embedded inside a game, so the
toolkit serves both cases from one widget tree.

This document records the decisions and the shape of the code. It is the spec,
not a tutorial. Where a thing is not decided yet it says `TBD`.

## Decisions

These are settled. The rest of the document builds on them.

- **Windowing.** Each top-level PGUI window is a real OS window in the SDL3
  backend's multi-window mode. The host OS window manager places and stacks them.
- **Decorations.** Client-side. PGUI asks for borderless OS windows and draws
  the frame, title bar, and resize itself, through `TTheme`. The same chrome
  code serves the embedded mode, so a window looks identical either way.
- **Host backend is a seam, chosen at compile time.** The widget tree names only
  `TWindowHost`. The SDL3 backend supplies it two ways: multi-window opens an OS
  window for each PGUI window, and embedded draws PGUI windows inside a surface
  the host already owns, with PGUI's own window manager. A game build links only
  the embedded mode and never pulls in OS-window creation. OS-native backends sit
  behind the same seam: Cocoa, X11, and Win32 are built; see Backends
  below.
- **Rendering.** SDL3's 2D renderer, one `SDL_Renderer` per window. The canvas
  seam needs only rectangles, lines, text, and 1-bit bitmaps, so there is no
  reason to carry OpenGL and a loader. Each window draws into a render-target
  texture rather than straight into the back buffer; `Present` blits that texture
  and shows it. This keeps a headless screenshot valid on every backend: a back
  buffer is undefined once presented on Metal and Direct3D, while the texture
  persists, and the texture has a fixed size, so a read-back after a resize sees
  no viewport lag.
- **Text.** Scalable antialiased fonts, not a bitmap font. The rasterizer is
  owned by the backend: FreeType for the desktop (multi-window) build,
  `stb_truetype` for the embedded game case, both behind one flat C API and one
  `TFontFace`. PGUI ships one open UI font so text looks the same everywhere.
- **SDL3 binding, two layers.** A thin raw `external 'SDL3'` binding at the
  bottom, merged from the jumpboy and chasm sources and extended. A thin
  optional convenience layer on top.
- **Object model.** LCL is the inspiration, not a compatibility target. Keep
  component ownership (an owner frees what it owns). Match LCL class and method
  names only where a component is genuinely the same thing. Do not force a name
  that does not fit.
- **Platforms, first version.** All through the SDL3 backend: Linux/X11 first,
  then Windows, which is tested under Wine so the suite needs no Windows host
  (Arc 11), then macOS, where the SDL3 backend builds natively on Apple Silicon
  with the whole suite green (FPC and SDL3 from Homebrew). The system menu bar is
  done (a Cocoa bridge), and the three OS-native backends with no SDL are all built:
  Cocoa (`pghostcocoa`), X11 (`pghostx11`, Xlib), and Win32 (`pghostwin32`, GDI,
  cross-built and tested under Wine); a `make macapp` target packages any built
  binary into a double-clickable macOS `.app`. Wayland is a later stretch
  goal; on Wayland we run as an X11 client for now, which XWayland still supports
  well.
- **License.** Multi-licensed: `0BSD OR CC0-1.0 OR Unlicense`. Every source
  file carries the SPDX line `SPDX-License-Identifier: 0BSD OR CC0-1.0 OR
  Unlicense` at the top, in a comment appropriate to the file. This is project
  policy and it overrides the global rule against machine-written license
  notices.

## Backends

A backend is the code under the `TWindowHost` and `TCanvas` seams: it opens
windows (or hosts them in a surface), pumps OS events, draws pixels, and shows
them. The widget tree, the shell, the themes, and the composites never name one.
The SDL3 backend ships in two modes, and three OS-native backends (X11, Win32,
Cocoa) are built beside it, all behind the same two seams.

### Vocabulary

"Backend" names the technology under the seams; "mode" names how a backend
presents windows. Reserve "native" for an OS-native backend (X11, Win32, Cocoa),
not for the SDL3 one, which opens real OS windows but goes through SDL.

### The SDL3 backend

- **SDL3, multi-window.** `pghostsdl`. One borderless OS window per PGUI window,
  drawn by SDL3's 2D renderer, the OS window manager owning placement and
  stacking. The desktop-app case. Runs on Linux/X11, Windows, and macOS.
- **SDL3, embedded.** `pghostembed`. One surface the host owns, with PGUI's own
  in-surface window manager. The embedded mode names no renderer: the surface can
  be SDL3, a game's own GL layer, or the software canvas. The game case.

### The drawing core already exists

The canvas seam has a complete software implementation: `pgcanvasmem.TMemCanvas`,
a `TFontCanvas` into a 32-bit RGBA buffer. It draws the whole UI, fills, clips,
blends, and antialiased text, with no SDL and no display. `enginedemo` paints the
full widget tree through it and writes a PPM. This is the lever for every backend
below: the pixels are already done.

So a new backend splits into two very unequal parts.

- **Pixels.** Reuse `TMemCanvas`. A GPU path (GL, Metal, Direct3D) is only an
  optional accelerated present, which uploads one texture and blits it, and an
  optional accelerated `FillRect`. For a System 7 UI of rectangles, lines, and
  glyph sprites, software drawing with a blit to the window is fast enough, so a
  GPU is never required for correctness.
- **Window, events, present.** The only genuinely new, per-OS code: open and size
  a window, pump and translate the OS event stream into `TPgEvent`, and put the
  RGBA buffer on screen. For X11 that is Xlib or xcb with `XShmPutImage`; for
  Win32 a DIB section with `BitBlt`; for Cocoa an `NSWindow` and a blit to a layer.

That makes the "framebuffer backend" not a separate low-priority item but the
shared substrate. `TMemCanvas` is it, and each OS backend is window-and-event glue
on top.

### The OS-native backends

All three are built, each window-and-event glue over the shared `TMemCanvas`, with
no SDL. HiDPI (1x for now) and a GPU present path stay deferred on each.

- **X11.** Built, as `pghostx11`: `TWindowHost` over Xlib, drawing each window's
  `TMemCanvas` RGBA buffer into an `XImage` and blitting it with `XPutImage`, no
  SDL, for a lightweight Linux app. Native window and input only (option (a) of the
  drawing model): FreeType text through `pgfontft`, the same software stack the
  SDL desktop build uses. The window is borderless (`_MOTIF_WM_HINTS`) with
  client-side chrome; drag-move and resize go through `_NET_WM_MOVERESIZE` where
  the WM offers it, else a manual pointer-tracking fallback. Input translates the X
  queue (`XLookupString` for keys), the clipboard wires to the `CLIPBOARD`
  selection, and HiDPI is deferred (it runs at 1x). A GPU present with `XShmPutImage`
  or GL stays optional. ROADMAP Arc 22.
- **Win32.** Built, as `pghostwin32`: `TWindowHost` over the Win32 GDI API with no
  SDL, for a Windows app with no SDL dependency. Each window's `TMemCanvas` RGBA
  buffer is blitted with `StretchDIBits` through a top-down `BI_RGB` DIB (the
  `$AARRGGBB` buffer is BGRA in memory, so no channel swap), with FreeType text
  through `pgfontft`. Native window and input only (option (a) of the drawing
  model). Input is translated in the window procedure (`WM_*` to the seam's events,
  keys through a virtual-key map, `WM_CHAR` to text); the window is a frameless
  `WS_POPUP` (the frame removed in `WM_NCCALCSIZE`) whose chrome hit test drives
  Windows' own move and resize loop through `WM_NCHITTEST`, with a min-size clamp in
  `WM_GETMINMAXINFO`; and the clipboard uses `CF_UNICODETEXT`. HiDPI is deferred
  (1x). Cross-built to Win64 and tested under Wine. ROADMAP Arc 22.
- **Cocoa (macOS).** Built, as `pghostcocoa`: `TWindowHost` over `NSApplication`
  and `NSWindow` with no SDL, reusing the menu bridge for the system bar. Native
  window and input only: it draws through the software canvas (`TMemCanvas`),
  presenting each frame as a `CGImage` in an `NSImageView`, and does not drive
  Cocoa's own text or vector drawing. That is option (a) of the drawing model, the
  settled choice (see the Drawing Model section). The borderless window with
  client-side chrome (drag and a manual resize, since AppKit has no hit-test for
  resize) and the event translation were the work, not the pixels. The clipboard
  wires to `NSPasteboard`; HiDPI is deferred (it runs at 1x). Metal stays a later
  accelerated present, never required. ROADMAP Arc 25; it is the template for X11
  and Win32.

### The macOS menu bar

SDL3 has no application-menu-bar API. It has `SDL_Tray`, a status-bar item with a
popup, but nothing for the Apple-style top menu, so a real menu bar needs Cocoa.

There are two ways to reach it, and they are independent. A full Cocoa backend
would give the menu bar along with native windowing. Short of that, an SDL3 macOS
app is already a Cocoa app, so a bridge sets `NSApp.mainMenu` through Cocoa, which
FPC reaches with Objective-Pascal (`{$modeswitch objectivec1}` and `CocoaAll`): it
maps the `pgmenu` model to `NSMenu` and routes a selection back as a PGUI command.
This bridge is built, as `pgmenumac` (Arc 21). It plugs into `TApp` through two
hooks, so `pgapp` stays Cocoa-free, the same seam pattern as the clipboard: a
program links `pgmenumac` and runs in top mode, and `top` menu-mode then means the
real system bar on macOS rather than PGUI's own drawn strip. A full Cocoa backend
later supersedes it.

### Sequencing

The menu-bar bridge and all three OS-native backends are done, each built as
window-and-event glue over `TMemCanvas`, with a GPU present path left optional
since software drawing proved fast enough. Cocoa came first (Arc 25) and was the
template for X11 and Win32 (Arc 22). Under this vocabulary `pgfontft` is a
slight misnomer (it is the FreeType wiring for the desktop build, not an OS-native
thing) and is a candidate for a later rename.

## Drawing Model

The shared drawing core described first is real and in the code. The
native-drawing extension after it is a recorded possibility, not a plan: the
native backends draw through the software canvas (decision below), and the push
model stays on the shelf. The software canvas earns its place either way.

### What every backend shares today

The widget tree and `pgtheme` draw only through `TCanvas` (`pgcanvas`). That
interface is the shared vocabulary, and it is where sharing belongs: the
composition logic, how a button, a bevel, a scrollbar is assembled from
primitives, is written once against the seam and runs on any backend.

Underneath, there is one shared drawing routine, `TFontCanvas` (`pgfontcanvas`).
It is a software text-and-coverage engine. It rasterizes glyphs through a
`TFontFace`, caches them, lays a string out (advance, kerning, baseline), and
reduces a backend to three calls: `FillRect`, `DrawSprite` (composite an 8-bit
coverage mask tinted to one ink), and the clip hooks. Vector icons take the same
path: `FillPoly` and `DrawCoverage` turn a shape into coverage and the backend
blits it. `TMemCanvas` and `TSdlCanvas` both subclass it.

So the one common drawing routine today is CPU rasterization. The backend only
composites finished masks. This is deliberate and worth keeping: it is the
portable fallback, it runs headless, and for a System 7 UI of rectangles, lines,
and glyph sprites it is fast enough that no backend needs a GPU for correctness.

### Why the shared routine forecloses native quality

By the time drawing reaches a backend it is an 8-bit coverage bitmap PGUI already
hinted and anti-aliased itself. The OS never sees the string, the font, or the
path. That blocks two things.

- Native vector. `FillPoly` is integer points, even-odd, scanline, with no
  anti-aliased edges, no float coordinates, no curves, no stroke width, and no
  transform. A native path on Quartz or Direct2D is float, curved, and
  gamma-correct for free.
- Native subpixel text. Subpixel rendering needs the glyph composited against a
  known opaque surface with the display's known subpixel geometry. A
  pre-rasterized grayscale mask cannot carry that. Subpixel only happens if the
  backend draws the string itself onto the window surface.

So the native backends cannot reach native quality by extending `TFontCanvas`. It
stays one implementation, the fallback. A native path has to sit beside it, at a
higher altitude.

### The two seam models

- Pull, today. `TFontCanvas` pulls glyph coverage from `TFontFace` and composites
  it. Portable, works on the framebuffer, grayscale only, no OS text features.
  This is the model for the SDL software path and any future framebuffer backend.
- Push, native. `DrawText(x, y, s, color)` goes straight to the backend, which
  calls CoreText, DirectWrite, or Pango with Cairo. The backend owns layout,
  hinting, subpixel, and the system font. A path primitive goes to the native
  vector API the same way.

The widgets and the theme already call `DrawText`, `TextWidth`, and `FillPoly`.
The interface barely changes. What changes is who implements each call underneath.

### The costs, which are the decisions

1. Measurement couples to the device. If the OS lays text out, then `TextWidth`
   and `TextHeight` must come from the same place that draws, or layout and pixels
   disagree. Today those answer from a bare `TFontFace` with no canvas. Native
   forces every measurement through a live backend font. The native measure calls
   are synchronous (`CTLineGetTypographicBounds`, DirectWrite `GetMetrics`), so it
   works, but any layout code that measures without a canvas in hand has to be
   found and rerouted.
2. Units and DPI. To exploit native vector you want float logical coordinates and
   a scale factor. PGUI is integer and pixel-exact end to end. A native backend
   can still draw at integer device pixels and simply give better anti-aliasing
   and text, so this can be deferred. Real resolution independence is a larger,
   separate change.
3. Capability negotiation. Either the vocabulary stays the intersection of every
   target, which is safe but limited, or `TCanvas` advertises capabilities and
   `pgtheme` degrades where one is missing. The plan that fits the current code:
   keep the integer pixel-exact primitives as the contract every backend must
   meet, and add an optional native-text and native-path capability. Where it is
   present the calls route to the OS; where it is absent they fall back to the
   coverage engine. Theme code does not branch; it gets better output where the
   backend can give it.

### Subpixel, in practice

Subpixel is the weakest part of the motivation, because the platforms disagree.

- macOS removed subpixel anti-aliasing in Mojave (2018). CoreText is grayscale
  everywhere now, which is right on a Retina panel. The macOS gain is gamma-aware
  grayscale, proper hinting, and the real system font, not subpixel.
- Windows DirectWrite and GDI still do ClearType subpixel, a real gain on a 1x
  monitor.
- Linux with Cairo, Pango, and fontconfig does subpixel when the user configured
  it, and fontconfig owns the LCD filter and the cell order. Delegating to it gets
  the user's setting without PGUI knowing the panel layout, which was the point.

And a hard constraint ties it together. Subpixel is only safe when the backend
draws text directly onto the opaque window surface at integer pixel positions. It
is incompatible with a GPU glyph atlas and with translucent or transformed
surfaces. So native subpixel and the shared coverage-sprite cache are mutually
exclusive by construction, another reason the native path has to be a separate
seam.

### The decision

A native backend can be built two ways.

- (a) Native window and input, PGUI's software canvas for pixels. Simpler, and the
  result looks like the software canvas everywhere, which is a little rough on
  text.
- (b) Native drawing as well, the push model above, for native-quality
  anti-aliasing and text per platform.

macOS takes (a): the Cocoa backend is native window and input over the software
canvas, as Arc 25 scopes it. The push model is not built for it. The X11 and Win32
backends (Arc 22) take (a) as well, unless a later decision revisits it.

(b) stays a recorded possibility, not a plan. It may be over-tuned for a System 7
toolkit whose look is deliberately flat and rectangular. If it is ever wanted, the
canvas seam needs the push-model vocabulary (backend `DrawText`, backend text
measurement, float path fill and stroke) before any backend adopts it, so each one
implements the same agreed interface. That would be its own arc ahead of such a
backend in the dependency order. Until and unless that happens, the software
canvas carries the drawing on every platform.

## Image Primitives and Sprite Themes

The canvas seam draws only flat fills, lines, text, 1-bit bitmaps, and
single-colour coverage sprites. That is enough for the System 7 and Luna themes,
which are built from rectangles and bevels, but it cannot draw a full-colour
image. A game UI kit, such as a dark-fantasy RPG skin, ships its look as RGBA
sprites meant to be stretched with 9-slice. To let a developer adapt such a kit
into a `TTheme`, the seam gains one colour-image primitive and a 9-slice helper
built on it.

### The resource and the primitives

A `TImage` is a caller-owned RGBA resource: `W` by `H` straight-alpha
`$AARRGGBB` pixels, a sampling filter, and a `Backend` slot the active backend
fills with its cached GPU handle on first draw. The canvas borrows an image the
way it borrows a `TFontFace`, and frees nothing the caller passes.

```
TImageFilter = (ifNearest, ifLinear);
TImage       = class W, H: LongInt; Pixels: array of LongWord;
                     Filter: TImageFilter; Backend: Pointer; end;
TNineMargins = record L, T, R, B: LongInt; end;   { source-pixel insets }
```

Two entry points sit on the seam. `DrawImage(dst, img, src, tint)` draws the
`src` sub-rect of `img` scaled into `dst`, multiplying every sampled pixel by
`tint`. A `tint` of `clWhite` is identity, and the tint's alpha fades the whole
sprite, which is where hover and disabled states come from. Like `FillPoly` and
`DrawCoverage`, it has a default in the base `TCanvas`, a per-pixel
nearest-sampled fallback through `FillRect`, so every backend draws an image
from the one primitive it already has, and a concrete backend overrides it for
speed, alpha quality, and device-resolution sampling. `DrawNineSlice(dst, img,
margins, tint)` is backend-neutral: it splits the source and destination into
nine regions by the margins and calls `DrawImage` per region, corners one to
one, edges stretched on one axis, centre on both.

### Where colour pixels come from

There is no C image decoder in the tree, only stb_truetype for fonts and nanosvg
for the cook-time icon path. Runtime PNG decoding is pure Pascal: the vendored
`ppng` unit, a single-file baseline PNG decoder with its own inflate, depending
only on the RTL. A `pgimage` unit wraps it as `PgLoadPng` (asking ppng for RGBA
and packing it into the canvas's `$AARRGGBB` words), so a developer points the
theme at the kit's `png/` folder and it loads, and parses the kit's
`nine_slice_margins.json` through FPC's bundled `fpjson`. Keeping the decoder in
Pascal means PNG loading needs no C toolchain and cannot clash at link with a
consumer that embeds its own stb_image (a mesh or texture loader often does). A
`TImage` can also be built from a raw RGBA buffer, so compile-time embedding
through `bin2c` stays available and the decoder stays optional.

### The two seam models carry it differently

The software canvas (`pgcanvasmem`) and the SDL canvas draw an image directly: a
sampled, tinted blend into the pixel buffer, or an RGBA texture tinted with
SDL's colour and alpha modulation, the same path the coverage sprite already
takes. The GPU draw-list (`pgdrawlist`) is the one that needs a real change,
because its whole design is one single-channel (R8) coverage atlas replayed
through one tint shader, and a colour image has no place in an R8 atlas.

The chosen path keeps that atlas untouched and adds a second image path beside
it. A draw command gains an image reference, nil for the existing coverage path.
An image draw records a quad with the image's own texture coordinates and the
tint as its vertex colour, and breaks the open command when the image changes,
the way a clip change already breaks it. The backend uploads each image to its
own GPU texture, cached in the image's `Backend` slot, and binds it for that
command through a second program whose shader samples the texture and multiplies
by the vertex colour. The glyph-and-solid bulk of a frame, which is almost all of
it, runs through the unchanged coverage path with full batching; only the few
image commands bind a texture. Large sprites are their own textures, so they are
not forced through the glyph-sized paged atlas. A backend tracks the GPU handles
it builds for images, not the images themselves, and frees those handles in its
own destructor while its context is still current, the lifetime rule the atlas
and buffers already follow. Tracking the handles rather than the images means an
image can be freed before the backend, so a theme that owns its images and is
freed ahead of the canvas is safe.

The alternative, promoting the single atlas to RGBA8 so one shader serves
glyphs, solids, and images alike, is conceptually cleaner but was not taken: the
atlas is paged in bands tuned for glyph-sized coverage, so it cannot hold a large
sprite, and it would quadruple the memory and every glyph write to serve a
handful of images.

### A sprite theme is still just a theme

`TSpriteTheme` is a `TTheme` subclass that holds the loaded images and margins
and implements each `Draw` method as a `DrawNineSlice` or `DrawImage` call, so
nothing in the widget tree changes. The theme interface limit stands: a theme
reskins only the parts PGUI already asks it to draw, and the fixed geometry, such
as title-bar height and scrollbar breadth, still comes from the theme's reported
numbers, not from any sprite's size.

### Build order

The CPU and SDL paths come first and already give a working sprite theme: the
`pgcanvas` types and the `DrawNineSlice` default, then `TMemCanvas.DrawImage`
with a rendered pixel test, then `pgimage` and the stb glue, then
`TSdlCanvas.DrawImage`. The draw-list command extension, the GL image program,
and the matching Vulkan pipeline are a later pass that does not change the API.

## Fonts by Role

A game wants more than one font: a thematic, hard-to-read display face for the
window title and section headings, and a plain readable face for the data a
player reads and types. The toolkit carries this as a small set of text roles on
the drawing seam, not as a font argument threaded through every widget.

### The role seam

`TFontRole` names five roles: `frBody` (the readable default, for data and entry
text), `frLabel` (control labels), `frHeading` (section and group captions),
`frTitle` (the window title bar) and `frMono` (fixed pitch). `TCanvas` gains an
overloaded `DrawText`, `TextWidth` and `TextHeight` that take a role; the no-role
versions stay and mean `frBody`. The role overloads are virtual with a default
that forwards to the no-role version, so a canvas that knows nothing of roles,
and every existing stub canvas, keeps one font with no change. `TFontCanvas`
overrides them: it holds a face and glyph cache per role, and a role with no
face bound falls back to `frBody`. A measurement and the draw it positions must
pass the same role, or centring drifts.

Overloading rather than a defaulted parameter is deliberate. A derived canvas
overrides the no-role method with `override` and no `overload` keyword, the
existing stub style, and still compiles when the base gains the overloaded
sibling. So the seam widened without touching the twenty-odd canvases that
implement it.

### Who names the role

The theme names a role at each chrome text site: the title in `frTitle`, group
and header captions in `frHeading`, menu, button, tab and tile text in
`frLabel`. The widgets do the same for their own text: `TLabel` carries a `Role`
property (default `frLabel`) so a plain label is promoted to a heading by
setting it to `frHeading`, check-box and radio captions draw in `frLabel`, and
data text (entries, list and table rows, spinners, badges) stays on the no-role
path, which is `frBody`. Menu and popup layout measure captions in `frLabel` so
their widths match what the theme draws.

### Who binds the font

A native host owns its faces, so it owns the role fonts too.
`TWindowHost.SetRoleFont(role, path, size)` records a font per role; the
`pgrolefont.TRoleFontSet` helper opens each face at a canvas's device scale and
binds it, and the four native hosts apply it to every canvas they create, a
resize rebuild included, so the fonts survive. The faces are the host's for its
lifetime. The abstract host and the embedded host stay free of the font backend:
the base `SetRoleFont` is a no-op, and an embedded game, which owns the base
canvas, calls that canvas's own `SetRoleFont` instead. Set the roles before a
window opens; a window picks up the roles in force when its canvas is built.

## Internal Architecture

### Three seams

The core widget tree names no renderer, no chrome, and no window system. Three
abstract classes carry everything platform-specific, and each has swappable
implementations.

1. **`TCanvas` -- the drawing seam.** Rectangles, framed rectangles, lines,
   text (in a font per role, so the title, headings, labels and body can differ),
   1-bit bitmaps, colour images (with a 9-slice helper), and a clip rectangle.
   The widget tree draws only through this. The SDL3 renderer backs it.
2. **`TTheme` -- the chrome seam.** Every border, title bar, button face, slot,
   tab, and scrollbar is drawn here, never by the widget. This is also what
   draws window decorations, so client-side chrome is just the theme drawing a
   frame. The System 7 theme is the first one; a retro Windows XP (Luna) theme is
   the second (`TWinXpTheme`), which proves the seam carries a genuinely different
   style. A program picks one with `PgMakeTheme(name)` from the `theme` config key
   (`system7` or `winxp`).
3. **`TWindowHost` -- the window seam.** Creates and destroys host windows,
   gives each one a canvas, pumps input, and reports window events (resize,
   close, focus). The multi-window and embedded backends implement it.

The first two seams come straight from the game GUI, which proved them across a
backend swap, a font swap, a theme swap, and a language port. The third seam is
new, and it is where the multi-window and embedded cases diverge.

### The multi-window and embedded hosts

These are the two hosts that ship today. Both are reached through the SDL3
backend, though the embedded one names no renderer and runs over any surface. The
OS-native backends add more hosts behind the same seam: Cocoa (`pghostcocoa`),
X11 (`pghostx11`), and Win32 (`pghostwin32`) are all built; see Backends above.

**Multi-window.** One OS window per top-level PGUI window, created borderless
through SDL3. The host OS window manager owns placement and stacking. PGUI draws
the frame and handles drag-move and resize with `SDL_SetWindowHitTest`, so the OS
WM performs the move or resize on a borderless window without PGUI tracking the
pointer itself. Each window owns one `SDL_Renderer` and one canvas.

**Embedded.** One host surface, supplied by the game. `pghostembed` opens no OS
window: the caller passes a `TCanvas` over its surface, and the host draws every
PGUI window into a sub-region of it. `OpenWindow` places a virtual window rect in
the surface and cascades the next one; `CanvasOf` hands back a `TSubCanvas`, an
offset-and-clip decorator over the shared canvas, so the widget tree draws in
window-local coordinates and cannot reach another window; `Present` is a no-op,
since the game presents the one surface. Because the OS gives no window
management here, the host runs its own, in `pgwm` (see below). The caller feeds
raw surface events through `PushEvent`; `PollEvent` runs them through the manager
and returns window-local events, so the shell above sees the same stream it sees
in multi-window mode. Because the host names only the `TCanvas` seam, the base can
be any renderer, and a stub canvas drives the whole path headless.

The embedded path is engine-agnostic by design: nothing on it names SDL. A game
drives it from its own renderer in one of two ways. The portable one paints the
GUI into `pgcanvasmem.TMemCanvas`, an RGBA buffer the game uploads as a texture
each frame. The direct one subclasses `pgfontcanvas.TFontCanvas` over the engine's
own 2D layer, implementing only `FillRect`, the clip hooks, and a coverage-sprite
blit, since `TFontCanvas` already carries the text layer. Input arrives through
`pginput`, which maps GLFW/raylib and ASCII keys to the HID ids the seam names,
and `pgembed.TEmbeddedUI` wraps the host and shell so a frame is Feed, Pump, Paint.
The multi-window SDL path is untouched; the two share the widgets, the shell, and
the themes. See `docs/embedding.md`.

The API a caller writes against is nearly identical across the two. Opening a
window, adding widgets, and reading events look the same. The host a program
gets is settled by the units it names, `pghostembed` with `pgfontembed` for the
embedded build or `pghostsdl` with `pgfontft` for the multi-window one, and by
the one glue object its Make rule links; there is no single global define to flip.
Only one font glue links per build, since both export the same `pgfont_*` symbols.

### The meta-window-manager

The name is real in the embedded backend, where PGUI genuinely manages window
geometry and z-order inside one surface. That logic lives in `pgwm`, a standalone
`TWindowManager` that is pure geometry: it holds an ordered list of window frames
with a per-window chrome hit test, keeps the z-order, and runs the interaction
state machine for click-to-raise, title-bar drag-move, and edge or corner resize
with a minimum-size clamp. It names no host and no canvas, so it is driven and
checked headless. The embedded host owns one and hands the shell its back-to-front
order through `PaintOrder`, which `TApp.PaintAll` paints in, so overlapping windows
composite correctly. The chrome hit test the manager consults is the same one the
multi-window path registers for the OS, so a title drag or an edge resize means the
same thing either way.

Decided: the multi-window backend never opts into the PGUI window manager. The OS window
manager already owns geometry, stacking, and desktop integration (the taskbar,
alt-tab, multiple monitors), so duplicating it there would fight the OS. `pgwm`
exists only for the embedded case, where there is no OS WM to delegate to.
`PaintOrder` returns empty in the multi-window host, which tells the shell the
paint order does not matter, so the multi-window path is unchanged.

The window-manager comforts a desktop expects live on the same seam, and for the
same reason: the multi-window backend gets them from the OS, so they are embedded-only.
`pgwm` carries a per-window state (normal, maximized, iconified, snapped) with the
toggles between them; a focus apart from the z-top, so an always-on-top window can
sit above the focused one without taking its active look; a keyboard cycle through
the windows by a stable id order, which restores an iconified window it reaches;
and snapping on a drag to a surface edge (a half, a quadrant, or a full-surface
maximize), with a pull-back-out that restores the floating size. All of it stays
pure geometry, so it is checked headless. The chrome adds an iconify box (the
`phIconify` hit kind both themes draw), and the embedded host composites the
decorations the OS would otherwise draw: the focus ring, an icon strip for
iconified windows, and a snap preview.

In the multi-window backend the OS WM owns geometry, so the meta-WM layer is thin. There
it owns the application-wide set of windows, picks the menu-bar mode at startup,
routes the menu bar to the active window, and runs the shared event pump across
every window.

This is the `pgapp` module. `TApp` owns the windows, the shared pump, and the
host binding. The `MenuMode` property picks where menu bars are drawn. In
`frame` mode the bar draws below each window's own title bar and its commands go
to that window. In `top` mode one shared strip window, pinned to the top-left and
borderless, reflects the active window's menus: it opens on the first top-mode
`SetMenu`, follows focus so it always shows the active window's bar, grows down
to hold a dropped panel, and delivers a chosen command to that window's
`OnCommand`. A window with no menu leaves the strip empty. Because one window has
no screen-width query, the strip is `StripWidth` wide (default 640) rather than
the full screen, the single-window stand-in for a desktop-spanning bar.

The menu bar takes the keyboard in both modes. `F10` focuses the bar on its first
title; then `Left` and `Right` move between titles, `Down` drops the selected
menu (or steps through its items), `Up` steps the other way, `Enter` chooses the
highlighted item, and `Escape` closes an open menu or, with none open, drops the
focus. In top mode the keys arrive at whichever window holds OS focus, usually the
active document, so the app routes them to the shared strip without the strip
needing focus of its own; in frame mode they drive that window's own bar and the
dropped panel overlays its content. The bar reads only an abstract `TMenuKey`, so
`pgmenu` stays free of any backend's scancodes; the app maps the host key codes
(`PgKey*` in `pghost`) to it.

One owner shows the keyboard focus at a time. The app is the single arbiter: when
a bar takes focus it clears the owning window's `FocusVisible`, so the widget
focus ring hides, and restores it when the bar gives the focus back, leaving the
focus target itself untouched so the ring returns to the same widget. While a bar
holds the focus it swallows the keys, so `Tab` does not move widget focus
underneath an open menu. This holds across windows in top mode, where the strip
and the focused document are different windows.

### Module layout

Core, no SDL, no OS:

- `pgcanvas` -- the drawing seam. The abstract `TCanvas`, the geometry types
  (`TColor`, `TPoint`, `TRect`), the geometry helpers, and the colour constants.
  `SetClip` and `ClearClip` are a nesting pair: `SetClip` clips to the
  intersection of its rect and the current clip and `ClearClip` restores the
  previous one, so a widget clips inside its parent's clip without knowing it.
  The base keeps the clip stack; a backend implements only `DoApplyClip` and
  `DoDisableClip`.
- `pgui` -- widget core. `TWidget` is the base: component ownership (an owner
  frees what it owns), a parent-relative bounds, Paint and Draw, and mouse and
  key handlers. An app writes its own widget by subclassing `TWidget` and
  overriding `Measure` and `Draw`: the new widget joins the tree, lays out, and
  paints like a built-in. A built-in draws through `TTheme` so it matches the
  chrome, but a custom widget is free to draw straight to the `TCanvas` instead,
  which is how a game gives a control its own look; `examples/gamebars.pas` does
  this for an animated life and mana bar. `TWindow` is the top-level widget: it draws the chrome through
  `TTheme`, lays a content tree inside the frame, and runs the window's own event
  dispatch with a capture model, handling the close and zoom boxes while the host
  owns drag-move and resize. A window also tracks keyboard focus: `Tab` and
  `Shift-Tab` move it between the widgets that take focus (a widget overrides
  `AcceptsFocus`; disabled and hidden ones are skipped), the focused control draws
  a focus ring, and `Space` or `Return` presses a focused button. `TLabel` and
  `TButton` are in. `TPopupMenu` is a floating context menu shown at a point with
  `ShowAt`: while open the window routes all input to it as a modal, a click or
  the keyboard chooses an item and fires its command, and a click outside or
  `Escape` dismisses it. It reuses the menu item model from `pgmenu`, so a bar and
  a popup share one model, and draws its panel through the theme.

  Layout is two-phase and optional. A widget reports a preferred size through
  `Measure`, and a parent places it with `Arrange`, which takes a parent-relative
  rect and lays out the children. The base `Arrange` is absolute: it leaves each
  child at the bounds it was built with, so a widget positioned by hand stays put,
  and only a child marked `AlignFill` stretches to fill its parent. `TBox` is the
  layout container: it arranges its children along a row or a column from their
  preferred sizes, insets by `Pad`, spaces by `Gap`, shares the leftover main-axis
  space among the children whose `Grow` is set, packs a non-growing group with
  `Pack`, and sizes each child across the minor axis with `Align`. Inside a box a
  child marked `AlignFill` fills both axes: the box stretches it across the minor
  axis whatever its `Align`, and hands it a share of the leftover main-axis space as
  if it grew, so one `AlignFill` child fills the box and a composite need not also
  set `Grow`. A box marked `AlignFill` pins a layout to the window content area. `TWindow.Paint` runs the
  layout each frame (and `PerformLayout` exposes it for a test), so a box settles
  without the app asking. The measure pass also lets a window size itself to its
  content: `TWindow.FitContent` resizes the window so the content area equals the
  content's preferred size, so a dialog's outer padding holds whatever it holds,
  instead of the content spilling past a guessed window size. The dialogs and
  modals already do this (they measure their root box and centre it); `FitContent`
  gives a plain window the same. Standard spacing constants (`PgPad`, `PgGap`,
  `PgGapSmall`, `PgButtonGap`) keep a hand-built window reading like the dialogs
  rather than each caller inventing its own numbers. This fixes the gap noted in `ROADMAP.md`: unlike the
  study toolkit, the tree has a measure pass, so a content-sized widget such as a
  scroll view can size itself from its children. `TPanel` is a box that draws a
  themed surface, and `TGroupBox` is a box that draws an etched frame with a
  caption set into the top edge and reserves a caption band through per-side
  padding. `TScrollBar` is a standalone bar with a draggable thumb and an arrow
  box at each end: it models a content extent and a viewport page through
  `SetRange`, reports the scroll offset through `Position`, and fires `OnScroll`
  when a drag, a track page, an arrow step, or the wheel moves it. A host reads
  `Position` to scroll its content. `TScrollArea` is the shared base behind a
  scroll view and, later, the list, tree, and table: it owns a vertical scrollbar
  in a right-hand gutter, computes the viewport, keeps the scroll offset in step
  with the bar, clips the content to the viewport, and routes the wheel to the
  bar. A subclass supplies the content extent, how to lay the content out at the
  offset, and how to paint it, so the scroll machinery is written once, not once
  per widget. `TScrollView` is the widget-content subclass: add widgets to its
  `Content` column and the bar scrolls them when they overflow. `TSlider` picks
  an integer value in a range: a press or a drag moves the knob to the pointer,
  the arrow keys nudge it by `Step`, it takes keyboard focus and draws a focus
  ring, and it fires `OnChange`. A horizontal slider rises to the right and a
  vertical one upward. `TProgressBar` is the output counterpart: a determinate
  horizontal bar that shows a value in a range as a left-anchored fill, with no
  focus, mouse, or keyboard. Its look comes from the theme (`DrawProgress`), a
  System 7 thermometer or a segmented Luna bar. `TTextField` is a single-line editor over the `pgtextedit`
  engine: it draws a white well with the text, a caret, and an inverted
  selection, scrolls to keep the caret in view, and handles typing, the
  navigation keys (Shift extends, Ctrl steps by word), Backspace and Delete, and
  the Ctrl shortcuts (select-all, copy, cut, paste, undo, redo). A click sets the
  caret and a drag selects. `TInputLine` is the command-line variant whose Return
  fires `OnAccept` and clears. The engine (`pgtextedit`) is a backend-neutral unit
  holding the UTF-8 text, caret, selection, and undo; its clipboard goes through
  the `pgclip` seam the host wires, so the widget tree still names no backend.
  Typed characters reach the focus through a `uiTextInput` event the window
  routes, the same path as a key. `TTextArea` is the multi-line editor: it is a
  scroll area that draws the text itself, wrapping each hard line to the viewport
  width with soft word wrap, scrolling vertically through the inherited bar, and
  mapping a click or an arrow to a caret offset through the wrap. Up and Down move
  by visual line, Return inserts a newline, and the rest of the editing keys match
  the field. It reuses the one scroll implementation rather than growing its own.
  The engine carries styled runs for simple rich text: a sorted, non-overlapping
  list of `{range, style}` where a style sets bold, italic, underline, strike, and
  a foreground and background. Editing shifts and clips the runs so a style stays
  on its text, and undo restores them. The text area renders a line split by run,
  drawing bold as a double strike and underline and strike as rules, with the
  selection inverting over the top. `TCheckBox`, `TRadioGroup`, and `TSpinner` are
  the form controls: a captioned box that toggles on a click or Space; a vertical
  set of radio buttons where a click or the arrow keys move the one selection; and
  a number box whose arrows and the Up and Down keys step a clamped value. Each
  takes focus and fires `OnChange`. `TList` is a scrolling list of selectable
  rows, built on the scroll area: a click selects a row and fires `OnSelect`, a
  click on the selected row or Return fires `OnActivate`, and the arrow keys move
  the selection and keep it in view. `TCombo` is a closed box showing the current
  item that drops a floating list when clicked; the list is a popup menu of the
  items, reusing the popup layer, and choosing one or pressing an arrow while
  closed changes the selection. `TTabBar` is a strip of folder tabs where a click
  or the Left and Right keys move the active tab; `TTabView` stacks it over a set
  of overlapping panes and shows only the active one, so switching costs nothing.
  `AddPane` returns the pane, a column box the app fills. `TSplit` holds two panes
  with a draggable sash, side by side or stacked: the sash keeps its ratio across
  a resize, dragging it moves the split, and a minimum size bounds each pane. The
  sash is not a child widget; the split hit-tests the gap between the panes, so a
  press there starts the drag through the window's capture.

  `TModal` is a modal overlay: a self-contained widget tree a window centres over
  its dimmed content and routes all input to while it is open. It owns its own
  focus and mouse capture, kept apart from the window's, so the content behind it
  keeps its focus for when the modal closes. A standalone tree (parent nil), so its
  `AbsRect` is window-absolute, the same trick `TPopupMenu` uses; `IsFocused`
  recognises a modal root as well as a window, so a control inside a modal shows a
  focus ring. The window holds a stack (`PushModal`/`PopModal`/`TopModal`), dims
  the content with a translucent fill, and in `Dispatch` hands every event to the
  top modal before the chrome or content see it. A popup still wins over a modal,
  so a combo inside a dialog drops its list. `TModal.Dispatch` sets capture and
  focus on a click, walks the focusables on Tab, fires the default widget on
  Return and the cancel widget on Escape. `TDialog` builds on it: a titled frame
  (the new `TTheme.DrawDialog`, a light panel with a bold double border and a drop
  shadow) around a caption, a content box the caller fills, and a right-aligned
  button row. `AddButton` marks a button the default or the cancel. `TNotice` is an
  alert: a dialog with a message and an OK button, optionally a Cancel, firing
  `OnOK` or `OnCancel` and closing either way.

  `TIconCell` is a desktop tile: a glyph above a caption, selectable. A click
  selects it and fires `OnSelect`; a click on the already-selected cell, or Return
  or Space while focused, fires `OnActivate`, the open gesture. The theme draws it
  through `DrawTile`. It is the reusable unit the icon grid in Arc 6 will tile; on
  its own it is one labelled icon. The glyph is a `TIconGlyph`, two 1-bit planes:
  Paper fills the body in the light tone, Ink draws the outline and detail in the
  dark tone, and a selected cell swaps the tones so the body darkens, the System 7
  look. `DrawIcon` paints a glyph alone; both scale a small glyph up by an integer.

  `TTable` is a model-driven table on the scroll area. `AddColumn` gives a column
  a fixed width, a grow share of the leftover width, an alignment, and a
  numeric-sort flag; `AddRow` adds a row of cell strings and returns a stable Id. A
  click on a header sorts by that column and clicking it again reverses the order,
  numeric or by text per the column. Selection is tracked by a row's stable Id, so
  it follows the row across a sort rather than staying on an index. The header sits
  in a fixed band the scroll area now reserves: `TScrollArea` grew a `HeaderExtent`
  and a `PaintHeader` hook, zero by default, so the body scrolls under a frozen
  header without the table reimplementing the scroll machinery. The same hook will
  serve the tree and any later header.

  `TTree` is an indented outline on the scroll area. Build it by adding nodes under
  Root, a hidden node whose children are the top level; each `TTreeNode` carries a
  caption, a tag, an expanded flag, and children. The tree flattens the expanded
  nodes into the scrolling body and draws a disclosure twisty (the theme's new
  `DrawTwisty`) on each node with children. A click on a twisty toggles it; the
  arrow keys move the selection, Right expands a collapsed node or steps into its
  first child, and Left collapses an expanded node or steps out to its parent.
  Selection is tracked by node identity, so it survives an expand or collapse.

  `TIconView` is a grid of labelled icon tiles on the scroll area, the body of the
  Finder window. Add items with AddItem (a name, a glyph, a tag). A click
  selects one tile and clears the rest, Shift or Ctrl with the click toggles a tile,
  and a drag on the empty background rubber-bands a rectangle and selects the tiles
  it covers. A double click (timed through the clock) or Return fires OnActivate;
  the arrow keys move a single selection around the grid. `BeginRename` opens an
  inline editor over a tile's label, a standalone `TTextField` the view drives and
  paints itself: Return commits and fires OnRename, Escape cancels, a click away
  commits. For that the field grew a `ForceFocus` flag so it draws its caret while
  the view, not the window, owns the keyboard. The view custom-draws its tiles, like
  the list and table, rather than holding a child widget per tile.

  `TEditor` is a code editor: a `TTextArea` that breaks lines only at newlines, so a
  long line runs off the right rather than wrapping. On the area's editing it adds a
  row API (LineCount, LineText, CaretLine, CaretCol, GotoLineCol) and ApplyStyles,
  which loads a set of style runs, a highlighter's output, onto the engine so the
  text draws coloured. The non-wrap mode is a flag on `TTextArea`, so the area and
  the editor share one engine and one renderer. Because a long line no longer
  wraps, the editor turns on `TScrollArea`'s horizontal bar: `TTextArea.ContentWidth`
  reports the widest line, the paint and the click map through a horizontal
  `ScrollX`, and the caret pans the view as it reaches the right edge. The bar is
  opt-in, so the wrapping area keeps only its vertical bar.

  `TFindBar` is a search strip bound to an editor: a query field, Previous and Next
  buttons, and a match count, in a row. Typing searches live, selecting the first
  match at or after the current one and wrapping at the ends; Next and Previous step
  through the matches. The search is case-insensitive and drives the editor through
  the engine's caret and selection, so a match is selected and scrolled into view.

  The inventory item widgets share a `TInvItem` (an icon glyph, a name, a stack
  count, a tag). `TItemSlot` is a single engraved cell showing one item. `TItemGrid`
  is a grid of cells with drag and drop: pressing a filled slot picks the item up,
  the drag carries its icon under the pointer, and a drop over another slot swaps
  them and fires OnChange; a double click activates a slot. `TActionBar` is a one-row
  holder where a number key or a click uses the matching slot (OnUse), drawn with the
  hotkey digit in each corner, a hotbar for a game or a quick-action strip. All three
  draw through the theme's `DrawSlot` and the two-tone `DrawIcon` from Arc 5.

  The game GUI this toolkit grows out of, with LCL naming as inspiration, is the
  source of the model. It draws only through `pgcanvas` and `pgtheme`, so it names
  no backend; the shell binds it to a host window. The widget arcs are recorded in
  `ROADMAP.md`.
- `pgtheme` -- the chrome seam and two themes. The abstract `TTheme` draws from a
  plain `TWindowChrome` descriptor, not a widget, so it serves both backends and is
  usable before the widget tree exists. It also reports chrome geometry (title bar,
  close and zoom boxes, resize margin), which the host turns into the client-side
  hit test. `TWindowFlag`/`TWindowFlags` live here too; the window widget reuses
  them. `TSystem7Theme` is the black-on-white Mac look; `TWinXpTheme` is the
  Windows XP (Luna) look: a blue gradient title bar with a right-side red close
  button, beige controls, gradient button faces, and sunken white wells. A theme
  is chosen through `PgMakeTheme(name)` keyed on the `theme` config value.

  The Luna look needed gradients, a blue palette, a red close button, and `+`/`-`
  tree boxes over System 7. The gradients compose from rows of `FillRect` inside
  the theme, so the canvas seam stayed as it was: no new primitive. True rounded
  corners and the glossy glass highlight are out of reach of a rectangle-and-line
  canvas with no arc or blend-aware fill, so they are omitted; the gradients and
  the palette carry the look. That was the Arc 13 investigation's finding.
- `pgmenu` -- the menu bar: the model (`TMenuBar`, `TMenu`, `TMenuItem`) and a
  `TMenuView` that lays the bar out, draws it through `TTheme`, hit-tests the
  pointer, and reports the command an item fires. The view is mode-agnostic: it
  draws the bar and a dropped panel onto one canvas, and the shell decides which
  window hosts it. The `TTheme` menu methods (`DrawMenuBar`, `DrawMenuTitle`,
  `DrawMenuPanel`, `DrawMenuItem`, and the `MenuBarHeight`/`MenuItemHeight`
  metrics) keep the look in the theme.
- `pgmenumac` -- the macOS system menu bar (Arc 21). On Darwin it mirrors a
  `TMenuBar` into an `NSMenu` through Cocoa and attaches it with
  `[NSApp setMainMenu:]`, and registers the `TApp` native-menu hooks so top mode
  uses the OS bar instead of PGUI's drawn strip. Empty stubs elsewhere, so a
  program can name it unconditionally.
- `pgconfig` -- the gitconfig-style settings reader. `TPgConfig` parses
  [section] and [section "subsection"] headers, key = value lines, repeated keys,
  and # or ; comments (whole-line and inline). Section and key names compare
  case-insensitively, subsections exactly. It finds the file under XDG, expands a
  leading ~ and $VAR in path values, and falls back from a specific section to
  the general one. The file is optional: every lookup returns its default when
  the file or key is absent.
- `pgfs` -- the filesystem model, UI-free, for the icon view, Finder window, and
  file dialog to share. `TFsModel` reads one directory through a provider seam and
  keeps a filtered, sorted view: folders before files, then by name, size, kind, or
  time, with an extension filter, a hidden-file toggle, make-folder, parent
  navigation, caller-supplied places, and a recents list. The provider is where
  the platform lives: `TRealFsProvider` walks the disk with SysUtils, and a test
  injects a synthetic provider, so the model runs with no disk. It names no widget.
  `AddDefaultPlaces` reads `HOME` (or `USERPROFILE` on Windows) from the
  environment, so no machine path is in the source. Paths are platform-correct on
  Windows as well as Unix: `ChildPath` joins with the native separator, the computer
  root (`FsComputerRoot`) lists the drive letters through the provider's `Roots`, a
  drive like `C:` becomes the root `C:\`, and `Up` from a drive root returns to the
  drives view. The Finder and file dialog join through `ChildPath` rather than a raw
  separator, so they navigate correctly on both.
- `pgicons` -- the desktop icon set: folder, open folder, document, app, disk, and
  an up arrow, as `TIconGlyph` values the icon view and Finder window draw. The
  built-in glyphs are vector-backed: each references a CC0 icon in the `pgvec` set,
  so it stays crisp at any size (the ASCII-art bitmaps it used to carry are retired).
  `PgBuildGlyph` still builds a bitmap glyph from ASCII art (a `#` is ink, a `.` is
  body, a space is transparent) for a caller that wants one, and the theme draws
  either kind. `IconForEntry` maps a `pgfs` entry to a glyph, so a view asks for an
  icon by kind and name without a case statement of its own.
- `pgvec` -- the built-in vector icon set, the one piece of art in the toolkit that
  is not machine-written. The icons are CC0 line SVGs cooked into `.xvh`, a small
  stroke-vector header format (monochrome polylines in a normalized box), by the
  host tool `svg2xvh` (which parses SVG with vendored `nanosvg`). The cooked headers
  compile into one object through a C glue file, the same pattern as the font glue.
  `PgDrawIcon` renders an icon by flattening each stroke to quads of the scaled
  width into a supersampled coverage mask, then box-downsampling it to 8-bit
  coverage and blitting it through the canvas `DrawCoverage` primitive. A backend
  that can blend (any `TFontCanvas`) anti-aliases the icon the same way it draws a
  glyph; the base canvas falls back to a solid threshold fill. So an icon is crisp
  and smooth at any size. The icon set and the format are the subject of Arc 18;
  see `ROADMAP.md`.
- `pgbrowse` -- the abstract browse model, so the Finder is not welded to files.
  `TBrowseModel` is a navigable collection: an item has a display name, a container
  flag (enter) or leaf (open), and an icon glyph, and the model navigates by
  `EnterItem`/`Up`, a `LocationLabel`, and places. An application supplies one to
  show contacts, profiles, or a game inventory in the Finder. The filesystem is one
  model, through the `TFsBrowser` adapter that wraps a `TFsModel`. The decision was
  an adapter rather than refactoring `pgfs`: `pgfs` stays UI-free (no theme or icon
  dependency), and the icon mapping (from `pgicons`) lives in the adapter. The model
  also carries columns for a details view (`ColumnCount`, `ColumnTitle`,
  `ColumnWidth`, `ColumnRightAlign`, `ItemCell`), defaulting to a single Name column
  so a model overrides them only to show more fields. The defaults live on the base
  class, not an abstract method, so an existing model keeps working; `TFsBrowser`
  overrides them for the file columns (Name, Size, Kind). The file dialog reads a
  model's columns instead of hardcoding them, which is what lets a non-file model
  present its own fields.
- `pgfinder` -- the Finder window, the minimalist System 7 folder window, composed
  from the widgets below it. `TFinderWindow` is a layout box the app drops into a
  window's content: an Up button and a location label across the top, then a split
  with a places sidebar (a `TList` of bookmarks) and an icon grid (`TIconView`). It
  reads a `pgbrowse.TBrowseModel`, so the items, places, and navigation come from the
  shared model, and a synthetic model drives it with no disk. A convenience
  constructor takes a `TFsModel` and wraps it in a `TFsBrowser`, so the file browser
  is unchanged; another takes any browse model for application data. Double-clicking
  a container enters it, opening a leaf fires `OnOpenFile`, a places click navigates,
  and Up goes to the parent. The menu bar is the window's own, set through the app
  shell. `TBrowseTable` is the same composite with a `TTable` in place of the icon
  grid, built from the model's columns, so a non-file model (contacts, profiles, an
  inventory) shows its own fields in a details view.
- `pgfiledlg` -- the open and save dialog, the integration test for the widget
  stack. `TFileDialog` is a modal (`TDialog`) composed from a places list, a
  sortable `TTable` of entries, a `TTextField` for the name, a `TCombo` filter, the
  overwrite `TNotice`, and the `TFsModel`. Open mode picks an existing file; save
  mode types a name and confirms an overwrite through the notice, which stacks as a
  second modal over the dialog. Every piece is a widget from an earlier arc, so the
  dialog is where they meet. `OnAccept` fires with `ResultPath` and the dialog
  closes.
- `pgsyntax` -- a syntax highlighter, a state machine kept apart from the editor.
  `TSyntax` scans source text and returns style runs (pgtextedit's `TStyleRun`) for
  comments, strings, numbers, and a configurable keyword set, which the editor loads
  with ApplyStyles. The comment and string forms are Pascal's; `PascalSyntax` comes
  preloaded with the keyword set, and `AddKeyword` builds a highlighter for another
  language that shares those lexical forms. It holds no widget, so it is testable on
  a plain string.

Window host seam:

- `pghost` -- abstract `TWindowHost` and the event types it reports.
- `pghostsdl` -- the SDL3 multi-window backend.
- `pghostembed` -- embedded backend, PGUI's own window manager.
- `pginput` -- feeding input from any engine. Maps an ASCII character or a
  GLFW/raylib key code to the USB HID usage id the seam names, and gives
  constructors for the TPgEvent records a caller feeds. Names no engine.
- `pgembed` -- the embedding facade. `TEmbeddedUI` bundles the embedded host and
  the shell so one engine frame is Feed, Pump, Paint, without reaching into
  `TApp` or host internals.

Shell:

- `pgapp` -- the meta-window-manager. `TApp` owns the application-wide set of
  windows, runs one shared event pump across all of them, and binds each pgui
  `TWindow` to a host window: it opens the host window, registers the chrome hit
  test so the OS performs drag-move and resize, translates host events into widget
  events and routes them to the right window, and repaints a window when it
  changes. By default a window repaints only when something marks it dirty, so an
  idle app does no work; a window with `Animated` set is re-dirtied every frame,
  which is how a time-based widget keeps moving with no events. A window close is deferred to the end of the event drain, so a widget
  can close its own window from a callback without a use-after-free. `SetMenu`
  gives a window a `pgmenu` bar, honoring `MenuMode`. In `frame` mode the shell
  reserves a strip below the title bar (`TWindow.MenuInset`), draws the bar there,
  and routes the window's mouse events to it first. In `top` mode one shared strip
  window follows the active window, grows for a dropped panel, and routes its own
  events. Either way a chosen command goes to the window's `OnCommand`. A window
  with no bar of its own falls back to `DefaultMenu`, one bar the app sets that
  every menu-less window inherits, so a new window is never menu-less; this
  matters most in `top` mode, where the one bar follows the active window and
  would otherwise empty when a menu-less window gains focus. `pgapp` names only
  the abstract `TWindowHost`, so the same shell drives the multi-window and
  embedded backends.

Canvas text layer (backend-neutral):

- `pgfontcanvas` -- `TFontCanvas`, the reusable text layer. It owns the glyph
  rasterizing, the glyph cache, and the string layout (advance, kerning,
  baseline), and draws `FrameRect`, `HLine`, and `VLine` through `FillRect`. A
  backend subclasses it and supplies only `FillRect`, the clip hooks, and
  `DrawSprite` (composite an 8-bit coverage sprite tinted to one colour). So a
  new backend implements a handful of renderer calls, not a text engine.
- `pgcanvasmem` -- `TMemCanvas`, a portable software canvas into a 32-bit RGBA
  buffer, with no SDL and no display. It is the reference backend of the seam:
  a game paints the GUI into the buffer and uploads it as a texture, and
  rendered tests run headless against it. It subclasses `TFontCanvas` and
  supplies only `FillRect`, the clip hooks, and `DrawSprite` (a software
  source-over blend).

SDL3 and canvas (SDL3 build only):

- `sdl3` -- thin raw binding.
- `sdl3util` -- thin convenience layer over `sdl3`.
- `pgcanvassdl` -- a thin `TFontCanvas` over `SDL_Renderer`: it fills rects,
  sets the clip, and uploads each coverage sprite to a cached texture that SDL
  tints to the ink colour.

### Text

The font rasterizer is owned by the host backend, so each backend brings the
scheme that fits its environment. Both schemes expose one flat C API
(`csrc/pgfont.h`), which `pgfont` binds once as `TFontFace`. The canvas owns the
glyph atlas and the compositing and does not care which rasterizer is behind the
face. Only one glue links per build.

- Desktop (multi-window) build: FreeType, through `csrc/pgfont_ft.c` and
  `pgfontft`, which links the glue object and `libfreetype`. Hinted,
  antialiased, DPI-ready.
- Embedded build: `stb_truetype.h`, through its own glue, for a game that wants no
  external font dependency.

PGUI ships one open UI font under `assets/fonts` (DejaVu Sans by default,
swappable), so every platform renders the same text without font discovery. The
old 1-bit bitmap font is dropped.

The multi-window backend masks the FPU exceptions at init (`SetExceptionMask`), since
SDL and the graphics drivers do floating point that FPC would otherwise trap.

## Menu Bar Modes

The menu bar mode is a startup option, read from config. Three values.

- `frame`. The menu bar draws inside each window's chrome, below the title bar.
  This is the normal mode on Windows and on Linux desktops that do not export a
  global menu.
- `top`. A dedicated menu bar runs across the top. In the multi-window backend PGUI
  owns it as a separate borderless window pinned to the top of the screen, and
  it reflects the active window's menus. This is the classic Macintosh layout.
- `auto`. Pick the mode from the platform. macOS gets `top` and will later map
  to the real system menu bar. A Linux desktop that advertises the global-menu
  service gets `top` and will later export its menus to the panel. Everything
  else gets `frame`.

The shell resolves `auto` from the platform. `PgMenuMode` maps a `menubar` value
(`frame`, `top`, or `auto`) to a mode, and `PgAutoMenuMode` picks the platform
default: `top` on macOS and on a Linux desktop that advertises the DBus app-menu
registrar (asked through `gdbus`, so no DBus binding is pulled in), `frame`
elsewhere, including Windows. A program reads the value with the per-app fallback
and resolves it in one line, so no app reimplements the rule. `top` still draws
PGUI's own bar rather than integrating with a system bar: drawing our own top bar
means `top` mode is testable under Xephyr without a global-menu panel and without
macOS. The macOS system-bar integration and the Linux global-menu export over DBus
stay deferred, so `auto` only chooses the mode.

## Config Format

A gitconfig-style reader, merged from the two sketches in `REF/`. From
`gitcfg.pas`: section and subsection headers, `key = value` lines, repeated keys,
`#` and `;` comments, case-insensitive section and key names, exact-match
subsections. From `mdconfig.pas`: XDG directory discovery, a leading `~` and
`$VAR` expansion in values, and a lookup that falls back from a specific section
to a general one.

Config lives at `$XDG_CONFIG_HOME/pgui/config` (default
`~/.config/pgui/config`). It is optional. Every lookup returns its default when
the file or key is absent.

The settings PGUI itself reads at startup, in the `[pgui]` section: `menubar`
(`frame`, `top`, or `auto`) and `theme`.

A program overrides those for itself in a `[pgui "app"]` subsection, where `app`
is its identity (the explicit name a program passes, else the executable's base
name, from `PgAppName`). The resolution is subsection first, then the general
section, then the default: `GetApp(app, key, default)` reads `[pgui "app"]`, falls
to `[pgui]`, then returns the default. So a user keeps common settings in `[pgui]`
and tweaks one app without copying the rest. Subsection names match exactly, as in
git, so the name's case matters.

```
[pgui]
    menubar = frame      ; frame | top | auto
    theme   = system7    ; system7 | winxp

[pgui "editor"]
    menubar = top        ; the editor alone gets the top bar
```

The key list is `menubar` and `theme` for now, and grows with the shell. A
per-window subsection is not a separate scheme: a window-specific setting, if one
is ever needed, would be another subsection under the same resolution.

## Install Modes

PGUI installs four ways, the first three selected at build time by a `PREFIX`.

- **Global.** `PREFIX=/usr/local`, units and the shared pieces under the system
  tree.
- **User.** `PREFIX=~/.local`, the same layout under the user's home.
- **Vendored.** Copied into a project's source tree and built with it, no
  install step. This is how a game consumes the embedded backend.
- **Lite bundle.** `make lite` cuts a flat, drop-in subset for embedding PGUI in
  a game, packaged as `pgui-lite-<version>.tar.gz`. A reduced vendored release;
  see "Consuming PGUI" below.

## Consuming PGUI

PGUI is distributed as source units. An FPC `.ppu` is tied to one compiler
version, so the sources are authoritative: a consumer compiles the units into its
own build. `make install` lays them out under `PREFIX`:

- `share/pgui/src` -- the `.pas` units.
- `share/pgui/csrc` -- the C glue source and header.
- `lib/pgui/pgfont_ft.o` -- the prebuilt FreeType glue object, and
  `lib/pgui/pgfont_stb.o`, the stb_truetype one for an embedded build. A program
  links whichever its backend needs; only one per build.
- `share/pgui/assets/fonts` -- the bundled font, found at run time by the font
  discovery (see `pgfontfind`) when no `PGUI_FONT` or system font is set. The
  discovery resolves this step against the running binary's real directory (asked
  of the OS, not `ParamStr(0)`), so an installed or in-tree binary finds the font
  from any working directory. A host handed an explicit path it cannot open falls
  back to the same discovery through `pgfont.PgOpenFace`, rather than running with
  an invalid face. When no font file is found at all, `PgOpenFace` falls back to a
  font compiled into the toolkit: a subset of DejaVu Sans (ASCII, Latin-1, common
  punctuation; about 34 KB) baked by the `bin2c` host tool into a committed C
  header the font glue links (`pgfont_fallback_data`), so a program renders text on
  a bare machine or a single-file deploy with no font anywhere. `make font-cook`
  recooks it; `pgfont.PgFallbackFace` opens it directly.
- `bin/pgui-flags` -- a script that prints the FPC flags to build against the
  install: the unit path (`-Fu`), the glue object path (`-Fo`), and the SDL
  library path and rpath, resolved from `pkg-config` each time it runs. The glue
  links FreeType through a `{$LINKLIB}` in the units, so that needs no flag.

Build a program against an install, giving your own output directory so your
units land there and not in the read-only install:

```
fpc $(pgui-flags) -FUbuild -FEbuild myapp.pas
```

A user install goes the same way with `make install PREFIX=$HOME/.local`, with
`$HOME/.local/bin` on `PATH` so `pgui-flags` is found. `DESTDIR` stages the tree
for a package. `make uninstall` removes it.

To vendor instead, copy `src` and `csrc` into the project and build the units
with it, mirroring the flags in this repo's `Makefile`.

For a game that embeds PGUI, `make lite` cuts a smaller drop-in bundle: one flat
directory with only the units the three engine examples need (the transitive
`uses` closure of `enginedemo.pas`, `enginegl.pas`, and `enginevk.pas`), the C
glue they link, the baked `.xvh`, SPIR-V, and fallback-font headers, the worked
examples, and a `build.sh` build note. None of the examples use SDL's 2D renderer:
one draws the GUI into a buffer with no SDL at all, one through the game's own
OpenGL (SDL opening only the window and the GL context), and one through Vulkan
headless with no SDL. The GL and Vulkan examples share one retained draw-list
recorder and differ only in the backend. It leaves out the SDL renderer canvas and
the multi-window host, the native backends, FreeType, the composites, and the
Windows cross-build. The target compiles the bundle on its own
in a throwaway copy, with no `src` in reach, so it catches a dependency that
outgrows the listed closure, then packages it as `pgui-lite-<version>.tar.gz`.

## Build

FreePascal and GNU Make. A program selects the host by the units it names
and the glue object its Make rule links, so the multi-window shell and an embedded
game build from the same widget core without touching it. The multi-window suite
links the FreeType glue (`pgfont_ft.o`) and uses `pghostsdl`; the embedded example links the
stb_truetype glue (`pgfont_stb.o`) through `example-embedded` and uses
`pghostembed`. SDL3 is a dependency of the multi-window backend only; the embedded host
needs only a caller-supplied canvas, though the example happens to use SDL3 to
provide one.

The version is a tracked `VERSION` file as the single source of truth, which the
git tag only refines: a tagged clean tree reports the bare number, any other tree
gets a `-dev-g<sha>` suffix, and a tree with no git falls back to the number. The
build generates it into `src/pgversion.inc`, which the `pgversion` unit exposes as
`PGUIVersion`, so a program reads the version it built against. `make
release-check` guards a release: the tag, the tree, and the docs must agree.

`make` builds the tests and examples; `make check` runs them (headless, under a
virtual framebuffer). `make examples` builds just the hand-run examples, and
`make run-<name>` launches one. `make install` installs for consumption; see
"Consuming PGUI" above.

## First Milestone

One window with a menu bar, on the multi-window backend, Linux/X11. It proves the
window seam and the chrome before any more widgets go on top. Done when:

1. The multi-window backend opens one borderless OS window through SDL3.
2. PGUI draws the System 7 frame: title bar, close box, zoom box, grow box.
3. Drag-move and resize work through the hit-test path.
4. A menu bar renders in both `frame` and `top` modes, and `top` is testable
   under Xephyr.
5. At least one menu drops down, and selecting an item delivers an event the
   host reads.
6. Config read at startup picks the menu-bar mode and the theme.
7. It builds with FPC and SDL3 and runs under Xephyr.

Status. Items 1, 2, 4, 5, and 6 are in and verified from headless runs: the
`hostwin` test draws the System 7 frame, the `menubar` test drops a menu and
fires a command in both `frame` and `top` modes, and it now reads `pgconfig` at
startup to pick the mode and theme (an explicit `frame`/`top` argument overrides
the file, which the check and a quick Xephyr run use). Item 3's hit-test routing
is verified interactively under Xvfb with icewm: the title bar and every resize
edge and corner are consumed by SDL for move and resize, while content presses
reach the app. The windows render live and the menu opens, highlights on hover,
and fires a command from a real pointer. The one piece a synthetic pointer cannot
drive is the window physically relocating: icewm's interactive move follows real
pointer motion, not warps, so the final move and resize want a hands-on check
with a real mouse. The `top`
mode draws PGUI's own strip pinned to the top and grows it to hold a dropped
panel, since one window cannot float a panel over a desktop; a separate popup
window and the global-menu integrations are deferred.

The shell now routes the menu bar through the app layer in both modes
(`menuapp`). In `frame` mode the bar sits below the title bar; in `top` mode one
shared strip follows the active window, grows for a dropped panel, and delivers
the command. Both paths are verified: the headless shots show the bar and a
command reaching `OnCommand`, and an interactive run under Xvfb with icewm drops
the `top` strip's File menu, opens a child window from New Doc, and shrinks the
strip, all from a real pointer.

## Non-Goals

For the first version. None of these is rejected forever; each is out of scope
now.

- Wayland-native support. We run under XWayland.
- Native OS decorations. All chrome is client-side.
- A published-property model and a form-description format for a visual
  designer. This is the heaviest part of LCL and it is not in.
- LCL drop-in compatibility.
- Global-menu integration with the Linux DBus app-menu. `top` mode draws PGUI's
  own bar there. On macOS the Cocoa bridge already uses the real system bar.

## Open Questions

- **Build flags.** Settled: a program selects its backend by the units it names
  and the C glue object its build links, with no backend-select define; the Make
  target names follow the unit and example names.
