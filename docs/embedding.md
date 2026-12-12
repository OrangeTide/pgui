# Embedding PGUI in a game engine

A game already owns a window, an event loop, and a renderer. It does not want
PGUI to open a second window or run its own loop. The embedded backend lets the
game host a tree of PGUI windows inside one surface it already has, drawn through
its own renderer, fed from its own input, with no SDL linked at all.

This guide covers the four things an engine integration needs: the canvas
contract (how PGUI draws), the two ways to wire a renderer to it, the input feed
(how the engine's pointer and keyboard reach the widgets), and the per-frame flow.
Two runnable examples match the two ways to wire a renderer.
[`examples/enginedemo.pas`](../examples/enginedemo.pas) links no SDL: it renders
the GUI into a buffer, composites it over a scene, feeds a synthetic click, and
writes the frame out. [`examples/enginegl.pas`](../examples/enginegl.pas) draws
the GUI through raw OpenGL over a live scene (a spinning triangle); SDL opens the
window and the GL context, but the GUI never touches the SDL renderer.

## The canvas contract

PGUI draws everything through one abstract surface, `pgcanvas.TCanvas`. You could
implement it from scratch, but you would have to write a text engine. Instead
subclass `pgfontcanvas.TFontCanvas`, which already carries the whole text layer:
glyph rasterizing, the glyph cache, and the string layout (advance, kerning,
baseline). It draws `FrameRect`, `HLine`, and `VLine` through `FillRect`, so a
backend supplies only three things:

- `FillRect(r, c)` fills a rectangle. `c` is `$AARRGGBB`; honor its alpha.
- `DoApplyClip(r)` and `DoDisableClip` set and clear a hard clip rectangle. PGUI
  computes the nesting; you just apply the one rect it hands you.
- `DrawSprite(dstX, dstY, s, ink)` composites an 8-bit coverage sprite at a
  top-left point, tinted to `ink`. The sprite `s^.Cov` is `s^.W * s^.H` bytes of
  coverage, row-major, one byte per pixel; `s^.Backend` is a scratch pointer the
  backend owns, so it can cache a GPU handle on first draw and release it from
  `DoFreeGlyph`.

That is the contract. A glyph and a scaled 1-bit bitmap both arrive as coverage
sprites, so one `DrawSprite` serves text and icons.

## Two ways to wire a renderer

### Buffer upload (the portable path)

The simplest integration uses the canvas PGUI already ships:
`pgcanvasmem.TMemCanvas`. It renders into a 32-bit RGBA buffer with no GPU calls.
Each frame the game paints the GUI into the buffer, uploads the buffer to a
texture, and draws that texture over its scene (a full-screen quad, or a sub-rect).

```pascal
cv := TMemCanvas.Create(face, surfW, surfH);
...
cv.Clear(TColor($00000000));   { transparent, so the scene shows through }
ui.PaintOver;                  { paint the GUI into the buffer }
{ upload cv.Pixels (surfW*surfH LongWords, $AARRGGBB, pitch cv.Pitch) to a
  texture and draw it over the frame }
```

`cv.Pixels` is the buffer base, `cv.Pitch` the row stride in bytes. The pixel
value is a `$AARRGGBB` LongWord; map it to your texture's format when you upload
(for an SDL3 texture, `SDL_PIXELFORMAT_ARGB8888` on a little-endian host matches).
This path costs one texture upload per frame, which is cheap next to a 3D scene,
and it works on any renderer that can draw a textured quad.

### Draw through your renderer (the direct path)

To skip the buffer and draw straight through the engine's 2D layer, subclass
`TFontCanvas` and implement the three primitives against your renderer:

- `FillRect` becomes a filled quad in your renderer's immediate 2D mode.
- `DrawSprite` uploads the coverage to a small single-channel (alpha or red-only)
  texture, cached in `s^.Backend`, and draws it as a tinted quad; free it in
  `DoFreeGlyph`.
- The clip hooks set your renderer's scissor rectangle.

[`src/pgcanvasgl.pas`](../src/pgcanvasgl.pas) is a worked reference: a
`TFontCanvas` that draws straight through OpenGL, with a rectangle as one GL quad
and a glyph as a cached `GL_ALPHA` texture tinted by `glColor`. Copy its
structure and swap the GL calls for your renderer's; `enginegl.pas` drives it
over a live GL scene. The SDL renderer canvas in
[`src/pgcanvassdl.pas`](../src/pgcanvassdl.pas) is the same shape against SDL's
2D API, if that is closer to your engine.

![PGUI windows drawn through OpenGL over a spinning triangle](images/enginegl.png)

The direct path avoids the per-frame buffer copy and lets the GUI share the
engine's texture atlas and batching. It is more code than the buffer path; start
with the buffer and move to this only if the upload shows up in a profile.

## The input feed

The embedded host takes input as `pghost.TPgEvent` records in surface pixels,
pushed through the facade's `Feed` (or `TEmbeddedHost.PushEvent`). The host runs
them through its window manager and routes them to the right window. Build the
events with `pginput`, so you never fill the record by hand:

```pascal
ui.Feed(PgMouseDownEv(mx, my, 0));     { button 0 left, 1 middle, 2 right }
ui.Feed(PgMouseUpEv(mx, my, 0));
ui.Feed(PgMoveEv(mx, my));
ui.Feed(PgWheelEv(mx, my, delta));
```

Keys are named by USB HID usage id, not by the engine's own codes. Map the
engine's key to that id before feeding it:

- `PgKeyFromGlfw(key)` maps a GLFW key code. raylib shares GLFW's numbering, so
  the one mapper covers both engines. It returns 0 when nothing fits.
- `PgKeyFromChar(c)` maps an ASCII character, for an engine that reports
  characters rather than key codes.

```pascal
hid := PgKeyFromGlfw(glfwKey);
if hid <> 0 then ui.Feed(PgKeyDownEv(hid, shiftHeld, ctrlHeld));
```

### Text and clipboard

A key press that should type a character is two events. The `peKeyDown` drives
shortcuts and the editing keys (arrows, Backspace, Delete, Home, End); the typed
character arrives as a separate `peTextInput`, built with `PgTextEv`. Feeding
only the key down types nothing. On GLFW this matches its two callbacks: the key
callback sends the `PgKeyDownEv`, the character callback sends the `PgTextEv`.

```pascal
{ GLFW key callback }     ui.Feed(PgKeyDownEv(PgKeyFromGlfw(key), shift, ctrl));
{ GLFW char callback }    ui.Feed(PgTextEv(Utf8OfCodepoint(codepoint)));
```

The clipboard is the `pgclip` seam. Set its two hooks to bridge the engine's OS
clipboard, and copy and paste in the text widgets work:

```pascal
PgClipGetHook := @MyEngineClipboardGet;   { function: String }
PgClipSetHook := @MyEngineClipboardSet;   { procedure(const s: String) }
```

Leave them nil for no clipboard; the widgets still run.

## The per-frame flow

`pgembed.TEmbeddedUI` bundles the host and the shell so a frame is a few calls.
Build it once over your canvas and theme, then build windows through its `App`:

```pascal
ui := TEmbeddedUI.Create(cv, theme, surfW, surfH);
w  := ui.App.NewWindow('Panel', [wfClose, wfDrag, wfGrow], 240, 160);
...add widgets to w.Content...
```

Each frame:

```pascal
while EnginePollEvent(e) do
  ui.Feed(TranslateToPgEvent(e));   { your mapping, built with pginput }
ui.Pump;                            { events into the widgets }
ui.Paint(clDesktop);                { clear, paint windows, draw decorations }
{ or ui.PaintOver to leave a scene you already drew in the buffer }
{ then upload the buffer, or present your surface }
```

`Paint` clears the surface to a backdrop first; `PaintOver` leaves it alone, for a
GUI floating over a scene. `ui.Alive` is false once the last window closes, a
convenient loop condition. The hosted windows behave like a small desktop on their
own: drag by the title bar, resize by the grips, raise on a click, iconify from
the title boxes, cycle with Ctrl+Tab, and snap to an edge by dragging there. All
of that is the window manager the embedded host runs; you only feed it input and
paint.

![PGUI rendered into a buffer and composited over a game scene](images/enginedemo.png)

The theme is a drop-in choice. The same demo under the WinXP theme (`enginedemo
--theme winxp`) proves the embedded path is theme-agnostic: only the theme passed
to `TEmbeddedUI.Create` changes.

![The same embedded GUI under the WinXP theme](images/enginedemo-winxp.png)

## A note on the native backend

None of this touches the native path. A desktop app still uses `pghostsdl` with
`pgfontnative`, where SDL owns the window and the loop and the font comes from
FreeType. The embedded path is the one that drops SDL; the two share the whole
widget set, the shell, and the themes without change.
