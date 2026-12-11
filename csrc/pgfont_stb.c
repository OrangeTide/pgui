/* SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense */
/* pgfont_stb.c : stb_truetype glyph rasterizer behind the flat pgfont C API. */

/* This is the embedded backend's font scheme, the counterpart of pgfont_ft.c.
 * A game that embeds PGUI links this instead of FreeType, so it needs no extra
 * library: stb_truetype is a single public-domain header, compiled in here. It
 * renders a glyph to an 8-bit alpha coverage bitmap, exactly the contract the
 * Pascal side (pgfont.pas) binds. The two glues never link together: one per
 * build. */

#include "pgfont.h"

#include <stdlib.h>
#include <string.h>

#define STB_TRUETYPE_IMPLEMENTATION
#include "stb_truetype.h"

/* The baked fallback font, committed and found through the Makefile's include
 * path (-Iassets/fonts). Shared with the FreeType glue; only one glue links. */
#include "pgfont_fallback.h"

const unsigned char *
pgfont_fallback_data(int *len)
{
    if (len) *len = (int) pgfont_fallback_ttf_len;
    return pgfont_fallback_ttf;
}

struct pgfont {
    stbtt_fontinfo info;
    unsigned char *data;     /* owned copy; stb reads it for the face's life */
    float          scale;    /* font units to pixels, for the chosen size */
    int            ascent;   /* precomputed metrics, in whole pixels */
    int            descent;
    int            line_height;
    unsigned char *glyph;    /* last rendered bitmap, owned by stb, freed next */
};

pgfont *
pgfont_open_mem(const void *data, int len, int pixel_size)
{
    pgfont *f;
    int asc, desc, gap;

    if (!data || len <= 0 || pixel_size <= 0) return NULL;

    f = calloc(1, sizeof(*f));
    if (!f) return NULL;

    f->data = malloc((size_t)len);
    if (!f->data) {
        free(f);
        return NULL;
    }
    memcpy(f->data, data, (size_t)len);

    if (!stbtt_InitFont(&f->info, f->data,
                        stbtt_GetFontOffsetForIndex(f->data, 0))) {
        free(f->data);
        free(f);
        return NULL;
    }

    /* Map the em square to pixel_size pixels, matching the FreeType glue's
     * FT_Set_Pixel_Sizes, so both backends size a face the same way. */
    f->scale = stbtt_ScaleForMappingEmToPixels(&f->info, (float)pixel_size);

    stbtt_GetFontVMetrics(&f->info, &asc, &desc, &gap);
    f->ascent = (int)(asc * f->scale + 0.5f);
    f->descent = (int)(-desc * f->scale + 0.5f);   /* desc is negative */
    f->line_height = (int)((asc - desc + gap) * f->scale + 0.5f);
    return f;
}

void
pgfont_close(pgfont *f)
{
    if (!f) return;
    if (f->glyph) stbtt_FreeBitmap(f->glyph, NULL);
    free(f->data);
    free(f);
}

int
pgfont_ascent(pgfont *f)
{
    return f ? f->ascent : 0;
}

int
pgfont_descent(pgfont *f)
{
    return f ? f->descent : 0;
}

int
pgfont_line_height(pgfont *f)
{
    return f ? f->line_height : 0;
}

int
pgfont_advance(pgfont *f, int codepoint)
{
    int adv, lsb;

    if (!f) return 0;
    stbtt_GetCodepointHMetrics(&f->info, codepoint, &adv, &lsb);
    return (int)(adv * f->scale + 0.5f);
}

int
pgfont_kern(pgfont *f, int left, int right)
{
    int k;

    if (!f) return 0;
    k = stbtt_GetCodepointKernAdvance(&f->info, left, right);
    if (k == 0) return 0;
    return (int)(k * f->scale + (k > 0 ? 0.5f : -0.5f));
}

const unsigned char *
pgfont_render(pgfont *f, int codepoint, int *w, int *h, int *pitch,
              int *left, int *top, int *advance)
{
    int bw, bh, xoff, yoff, adv, lsb;

    if (w) *w = 0;
    if (h) *h = 0;
    if (pitch) *pitch = 0;
    if (left) *left = 0;
    if (top) *top = 0;
    if (advance) *advance = 0;
    if (!f) return NULL;

    /* free the previous glyph: the contract hands back a buffer valid only
     * until the next call on the same face. */
    if (f->glyph) {
        stbtt_FreeBitmap(f->glyph, NULL);
        f->glyph = NULL;
    }

    stbtt_GetCodepointHMetrics(&f->info, codepoint, &adv, &lsb);
    if (advance) *advance = (int)(adv * f->scale + 0.5f);

    bw = 0;
    bh = 0;
    xoff = 0;
    yoff = 0;
    f->glyph = stbtt_GetCodepointBitmap(&f->info, 0, f->scale, codepoint,
                                        &bw, &bh, &xoff, &yoff);

    /* left is the pen bearing; stb's yoff is measured down from the baseline to
     * the top row, so the baseline-up bearing FreeType reports is its negation. */
    if (left) *left = xoff;
    if (top) *top = -yoff;

    /* A space or other empty glyph has no bitmap, but its advance still
     * matters, so report the metrics and a NULL buffer. */
    if (!f->glyph || bw == 0 || bh == 0)
        return NULL;

    if (w) *w = bw;
    if (h) *h = bh;
    if (pitch) *pitch = bw;    /* stb packs rows tight, so the pitch is the width */
    return f->glyph;
}
