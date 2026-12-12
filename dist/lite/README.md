# PGUI lite (embedded)

A reduced, drop-in copy of PGUI for embedding the toolkit in a game or app. PGUI
composites its windows inside one surface you already own and runs its own
in-surface window manager: stacking, move, resize, maximize, iconify, keyboard
window cycling, and snap-to-edge tiling. You draw the frame; PGUI draws its
windows into it.

Neither example in this bundle uses SDL's 2D renderer, because a game drives its
own. There are two ways to put the GUI on screen, one per example:

- Into a buffer (`enginedemo.pas`). PGUI renders into a 32-bit RGBA buffer with
  no GPU calls and no SDL at all. You upload that buffer to a texture and draw it
  over your scene. This is the portable path; it runs anywhere you can draw a
  textured quad.
- Through your OpenGL (`enginegl.pas`). PGUI draws its rectangles and glyphs as
  GL quads straight into the framebuffer, over whatever the game drew, with no
  intermediate buffer. Here SDL only opens the window and the GL context; the GUI
  never goes through the SDL renderer.

This is one flat directory with no build system of its own. Add the files to your
own build and point your compiler at this one directory.

## What is here

- The Pascal units: the widget core and layout, the two themes (System 7 and
  Windows XP), the embedded host and its window manager, the subcanvas, the
  portable memory canvas and the direct OpenGL canvas with its runtime GL loader,
  the input helpers and the embed facade, the SDL3 binding (used only by the
  OpenGL example, for the window and context), and the stb_truetype font glue.
- The C glue and its headers: `pgfont_stb.c` (stb_truetype) and `pgvec_art.c` (the
  vector icon table), with `pgfont.h`, `pgvec.h`, and the vendored
  `stb_truetype.h`.
- The baked assets: `pgfont_fallback.h`, a small font compiled in as a last
  resort, and the `.xvh` icon headers the vector table includes.
- Two worked examples and `build.sh`, which builds them. `enginedemo.pas` hosts
  PGUI windows in a buffer over a scene, with no SDL. `enginegl.pas` hosts them
  over a live OpenGL scene (a spinning triangle) drawn through the game's own GL.

It leaves out the SDL 2D renderer canvas and the multi-window SDL host, the
OS-native X11, Win32, and Cocoa backends, FreeType, the Finder and file-dialog
composites, and the Windows cross-build. Take the full PGUI source if you want
those.

## Requirements

- Free Pascal 3.2 or newer.
- A C compiler for the two glue files.
- For the OpenGL example only, SDL3 with its development files. GL entry points
  are loaded at runtime through `SDL_GL_GetProcAddress`, so no OpenGL library is
  linked and Free Pascal's OpenGL units are not needed. The buffer example needs
  neither SDL nor OpenGL.

## Building

Run `./build.sh`, which builds both examples. It compiles the two C files to
objects and then compiles each program with everything in this directory:

    cc -c -O2 -I. pgfont_stb.c -o pgfont_stb.o
    cc -c -O2 -I. pgvec_art.c  -o pgvec_art.o
    fpc -Mobjfpc -Sh -O2 -Fu. -Fo. -Fl<sdl3-libdir> enginedemo.pas
    fpc -Mobjfpc -Sh -O2 -Fu. -Fo. -Fl<sdl3-libdir> enginegl.pas

`-Fu.` puts the units on the search path, `-Fo.` finds the two objects, and
`-Fl<sdl3-libdir>` points the linker at your SDL3 (needed only by the OpenGL
example; harmless for the other). On macOS add `-k-lSDL3`, since Free Pascal does
not emit it from the binding's `external 'SDL3'` there. To build your own
program, pass its source to `build.sh`, or copy an `fpc` line and swap the file.

## License

The code is machine-written and in the public domain. Each PGUI file carries its
SPDX line, `0BSD OR CC0-1.0 OR Unlicense`; pick whichever you prefer.
`stb_truetype.h` is public domain under its own notice.

This bundle is cut from PGUI: https://github.com/OrangeTide/pgui
