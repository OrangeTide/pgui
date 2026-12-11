/* SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense */
/* pgfont_ft.c : FreeType glyph rasterizer behind the flat pgfont C API. */

/* This is the native backend's font scheme. It renders a glyph to an 8-bit
 * alpha coverage bitmap; the Pascal side (pgfont.pas) owns the atlas and the
 * compositing. The embedded backend supplies its own pgfont_* using
 * stb_truetype, so the two never link together: one glue per build. */

#include "pgfont.h"

#include <stdlib.h>
#include <string.h>

#include <ft2build.h>
#include FT_FREETYPE_H

/* The baked fallback font, committed and found through the Makefile's include
 * path (-Iassets/fonts). Shared with the stb glue; only one glue links. */
#include "pgfont_fallback.h"

const unsigned char *
pgfont_fallback_data(int *len)
{
    if (len) *len = (int) pgfont_fallback_ttf_len;
    return pgfont_fallback_ttf;
}

struct pgfont {
    FT_Face face;
    unsigned char *data;    /* owned copy; FreeType reads it lazily */
};

/* One shared library handle, opened on first use. Not thread safe, which
 * matches the single-threaded GUI loop. */
static FT_Library ft_lib;

static int
ensure_lib(void)
{
    if (ft_lib) return 0;
    return FT_Init_FreeType(&ft_lib) == 0 ? 0 : -1;
}

pgfont *
pgfont_open_mem(const void *data, int len, int pixel_size)
{
    pgfont *f;

    if (!data || len <= 0 || pixel_size <= 0) return NULL;
    if (ensure_lib() != 0) return NULL;

    f = calloc(1, sizeof(*f));
    if (!f) return NULL;

    f->data = malloc((size_t)len);
    if (!f->data) {
        free(f);
        return NULL;
    }
    memcpy(f->data, data, (size_t)len);

    if (FT_New_Memory_Face(ft_lib, f->data, len, 0, &f->face) != 0) {
        free(f->data);
        free(f);
        return NULL;
    }
    if (FT_Set_Pixel_Sizes(f->face, 0, (FT_UInt)pixel_size) != 0) {
        FT_Done_Face(f->face);
        free(f->data);
        free(f);
        return NULL;
    }
    return f;
}

void
pgfont_close(pgfont *f)
{
    if (!f) return;
    if (f->face) FT_Done_Face(f->face);
    free(f->data);
    free(f);
}

/* Face metrics in whole pixels. The 26.6 fixed-point values are shifted down
 * by 6. FreeType reports the descender as negative, so negate it to return a
 * positive depth below the baseline. */
int
pgfont_ascent(pgfont *f)
{
    if (!f) return 0;
    return (int)(f->face->size->metrics.ascender >> 6);
}

int
pgfont_descent(pgfont *f)
{
    if (!f) return 0;
    return (int)(-(f->face->size->metrics.descender >> 6));
}

int
pgfont_line_height(pgfont *f)
{
    if (!f) return 0;
    return (int)(f->face->size->metrics.height >> 6);
}

int
pgfont_advance(pgfont *f, int codepoint)
{
    if (!f) return 0;
    if (FT_Load_Char(f->face, (FT_ULong)codepoint, FT_LOAD_DEFAULT) != 0)
        return 0;
    return (int)(f->face->glyph->advance.x >> 6);
}

int
pgfont_kern(pgfont *f, int left, int right)
{
    FT_UInt gl, gr;
    FT_Vector k;

    if (!f || !FT_HAS_KERNING(f->face)) return 0;
    gl = FT_Get_Char_Index(f->face, (FT_ULong)left);
    gr = FT_Get_Char_Index(f->face, (FT_ULong)right);
    if (gl == 0 || gr == 0) return 0;
    if (FT_Get_Kerning(f->face, gl, gr, FT_KERNING_DEFAULT, &k) != 0)
        return 0;
    return (int)(k.x >> 6);
}

const unsigned char *
pgfont_render(pgfont *f, int codepoint, int *w, int *h, int *pitch,
              int *left, int *top, int *advance)
{
    FT_GlyphSlot g;

    if (w) *w = 0;
    if (h) *h = 0;
    if (pitch) *pitch = 0;
    if (left) *left = 0;
    if (top) *top = 0;
    if (advance) *advance = 0;
    if (!f) return NULL;

    if (FT_Load_Char(f->face, (FT_ULong)codepoint, FT_LOAD_RENDER) != 0)
        return NULL;

    g = f->face->glyph;
    if (advance) *advance = (int)(g->advance.x >> 6);
    if (left) *left = g->bitmap_left;
    if (top) *top = g->bitmap_top;

    /* A space or other empty glyph has no bitmap, but its advance still
     * matters, so report the metrics and a NULL buffer. */
    if (g->bitmap.width == 0 || g->bitmap.rows == 0)
        return NULL;

    if (w) *w = (int)g->bitmap.width;
    if (h) *h = (int)g->bitmap.rows;
    if (pitch) *pitch = g->bitmap.pitch;
    return g->bitmap.buffer;
}
