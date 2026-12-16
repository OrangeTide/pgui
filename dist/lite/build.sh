#!/bin/sh
# Build the PGUI lite examples. This is the embedded bundle's whole build:
# compile the two C glue files to objects, then compile each example with the
# units and objects found in this one directory. Use it as the pattern for your
# own program: pass your source as an argument, or copy an fpc line and swap the
# file.
#
# Three examples ship, none using the SDL 2D renderer. They share one retained
# draw-list recorder (pgdrawlist) and differ only in the backend that replays it:
#   enginedemo.pas  draws the GUI into a buffer; it links no SDL.
#   enginegl.pas    draws the GUI through raw OpenGL; SDL opens the window and
#                   the GL context, so this one links SDL3.
#   enginevk.pas    draws the GUI through Vulkan, headless; it links no SDL and
#                   loads libvulkan at run time.
#
# Needs Free Pascal (fpc) and a C compiler (cc). The OpenGL example also needs
# SDL3 with its dev files; GL entry points are loaded at runtime, so no OpenGL
# library is linked. The Vulkan example loads libvulkan at runtime, so it links
# no Vulkan library either; it needs a Vulkan driver only to run. Override CC,
# FPC, or SDL_LIBDIR in the environment if the defaults miss.
set -e
cd "$(dirname "$0")"

CC=${CC:-cc}
FPC=${FPC:-fpc}
SDL_LIBDIR=${SDL_LIBDIR:-$(pkg-config --variable=libdir sdl3 2>/dev/null || true)}

$CC -c -O2 -I. pgfont_stb.c  -o pgfont_stb.o
$CC -c -O2 -I. pgvec_art.c   -o pgvec_art.o
# pgimage_stb.o backs pgimage (colour-image loading and drawing); none of the
# three examples use it, but it is built so a program that uses pgimage, or the
# pgthemesprite sprite theme, links.
$CC -c -O2 -I. pgimage_stb.c -o pgimage_stb.o

FLAGS="-Mobjfpc -Sh -O2 -Fu. -Fo."
if [ -n "$SDL_LIBDIR" ]; then
    FLAGS="$FLAGS -Fl$SDL_LIBDIR -k-rpath -k$SDL_LIBDIR"
fi
# FPC does not emit -lSDL3 from `external 'SDL3'` on macOS, so name it there.
if [ "$(uname)" = "Darwin" ]; then
    FLAGS="$FLAGS -k-lSDL3"
fi

# Build the sources named on the command line, or all three examples by default.
if [ "$#" -gt 0 ]; then
    SRCS="$*"
else
    SRCS="enginedemo.pas enginegl.pas enginevk.pas"
fi

for src in $SRCS; do
    $FPC $FLAGS "$src"
    echo "built ./$(basename "$src" .pas)"
done
