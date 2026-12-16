/* SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense */
/* pgimage_stb.c : PNG decoding behind the flat pgimage C API, via stb_image. */

/* A game that embeds PGUI links this to load a theme's sprite PNGs with no
 * extra library: stb_image is a single public-domain header, compiled in here
 * with only the PNG decoder and no stdio. stb hands back straight-alpha RGBA
 * bytes, which this packs in place into the 0xAARRGGBB words the canvas draws. */

#include "pgimage.h"

#define STBI_ONLY_PNG
#define STBI_NO_STDIO
#define STBI_NO_LINEAR
#define STBI_NO_HDR
/* Static so this embedded copy of stb_image never clashes at link time with a
 * consumer that embeds its own (a model or texture loader often does): the stbi_*
 * symbols become internal to this translation unit. */
#define STB_IMAGE_STATIC
#define STB_IMAGE_IMPLEMENTATION
#include "stb_image.h"

unsigned int *
pgimage_load_png_mem(const void *data, int len, int *w, int *h)
{
    unsigned char *rgba;
    unsigned int *out;
    int x, y, comp, i, n;

    if (w) *w = 0;
    if (h) *h = 0;
    if (!data || len <= 0) return NULL;

    /* force four channels: stb fills alpha with 255 for a PNG that has none */
    rgba = stbi_load_from_memory((const stbi_uc *)data, len, &x, &y, &comp, 4);
    if (!rgba) return NULL;

    /* Pack each RGBA quad into one 0xAARRGGBB word, in place: a word covers the
     * same four bytes it is built from, and all four are read before the write,
     * so the overlap is safe. The shifts make the result endian-independent. */
    out = (unsigned int *)rgba;
    n = x * y;
    for (i = 0; i < n; i++) {
        unsigned int r = rgba[i * 4 + 0];
        unsigned int g = rgba[i * 4 + 1];
        unsigned int b = rgba[i * 4 + 2];
        unsigned int a = rgba[i * 4 + 3];
        out[i] = (a << 24) | (r << 16) | (g << 8) | b;
    }

    if (w) *w = x;
    if (h) *h = y;
    return out;
}

void
pgimage_free(unsigned int *pixels)
{
    stbi_image_free(pixels);
}
