#!/bin/sh
# Build the PGUI lite example. This is the embedded SDL3 bundle's whole build:
# compile the two C glue files to objects, then compile the example with the
# units and objects found in this one directory. Use it as the pattern for your
# own program: replace embedded.pas with your source.
#
# Needs Free Pascal (fpc), a C compiler (cc), and SDL3 with its dev files.
# Override CC, FPC, or SDL_LIBDIR in the environment if the defaults miss.
set -e
cd "$(dirname "$0")"

CC=${CC:-cc}
FPC=${FPC:-fpc}
SDL_LIBDIR=${SDL_LIBDIR:-$(pkg-config --variable=libdir sdl3 2>/dev/null || true)}
SRC=${1:-embedded.pas}

$CC -c -O2 -I. pgfont_stb.c -o pgfont_stb.o
$CC -c -O2 -I. pgvec_art.c  -o pgvec_art.o

FLAGS="-Mobjfpc -Sh -O2 -Fu. -Fo."
if [ -n "$SDL_LIBDIR" ]; then
    FLAGS="$FLAGS -Fl$SDL_LIBDIR -k-rpath -k$SDL_LIBDIR"
fi
# FPC does not emit -lSDL3 from `external 'SDL3'` on macOS, so name it there.
if [ "$(uname)" = "Darwin" ]; then
    FLAGS="$FLAGS -k-lSDL3"
fi

$FPC $FLAGS "$SRC"
echo "built ./$(basename "$SRC" .pas)"
