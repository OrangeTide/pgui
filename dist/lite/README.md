# PGUI lite (embedded SDL3)

A reduced, drop-in copy of PGUI for embedding the toolkit in a game or app over
SDL3. PGUI composites its windows inside one surface you already own and runs its
own in-surface window manager: stacking, move, resize, maximize, iconify, keyboard
window cycling, and snap-to-edge tiling. You draw the frame; PGUI draws its windows
into it.

This is one flat directory with no build system of its own. Add the files to your
own build and point your compiler at this one directory.

## What is here

- The Pascal units: the widget core and layout, the two themes (System 7 and
  Windows XP), the embedded host and its window manager, the subcanvas, the SDL3
  canvas and the SDL3 binding, and the stb_truetype font glue.
- The C glue and its headers: `pgfont_stb.c` (stb_truetype) and `pgvec_art.c` (the
  vector icon table), with `pgfont.h`, `pgvec.h`, and the vendored
  `stb_truetype.h`.
- The baked assets: `pgfont_fallback.h`, a small font compiled in as a last
  resort, and the `.xvh` icon headers the vector table includes.
- `embedded.pas`, a worked example that hosts several PGUI windows in one SDL
  window, and `build.sh`, which builds it.

It leaves out the multi-window SDL host, the OS-native X11, Win32, and Cocoa
backends, FreeType, the Finder and file-dialog composites, and the Windows
cross-build. Take the full PGUI source if you want those.

## Requirements

- Free Pascal 3.2 or newer.
- A C compiler for the two glue files.
- SDL3 with its development files.

## Building

Run `./build.sh`, which builds the example. It compiles the two C files to
objects and then compiles the program with everything in this directory:

    cc -c -O2 -I. pgfont_stb.c -o pgfont_stb.o
    cc -c -O2 -I. pgvec_art.c  -o pgvec_art.o
    fpc -Mobjfpc -Sh -O2 -Fu. -Fo. -Fl<sdl3-libdir> embedded.pas

`-Fu.` puts the units on the search path, `-Fo.` finds the two objects, and
`-Fl<sdl3-libdir>` points the linker at your SDL3. On macOS add `-k-lSDL3`, since
Free Pascal does not emit it from the binding's `external 'SDL3'` there. To build
your own program, pass its source to `build.sh` in place of the default, or copy
the `fpc` line and swap the file.

## License

The code is machine-written and in the public domain. Each PGUI file carries its
SPDX line, `0BSD OR CC0-1.0 OR Unlicense`; pick whichever you prefer.
`stb_truetype.h` is public domain under its own notice.

This bundle is cut from PGUI: https://github.com/OrangeTide/pgui
