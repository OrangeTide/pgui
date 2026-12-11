/* SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense */
/* pgfont.h : flat C API for a glyph rasterizer, shared by every backend. */

/* The host backend picks the implementation at build time. The native backend
 * compiles pgfont_ft.c (FreeType); the embedded backend compiles a
 * stb_truetype glue. Both expose exactly these symbols, so the Pascal binding
 * in pgfont.pas is the same regardless of which one is linked. Only one is
 * linked per build. */

#ifndef PGFONT_H
#define PGFONT_H

/* An opaque face opened at one pixel size. */
typedef struct pgfont pgfont;

/** Open a face from an in-memory font file at a pixel size.
 *
 * The bytes are copied, so the caller need not keep them. Returns NULL when
 * the data is unreadable or the size is not positive.
 */
pgfont *pgfont_open_mem(const void *data, int len, int pixel_size);

/** Close a face and free everything it holds. NULL is ignored. */
void pgfont_close(pgfont *f);

/* Face metrics, in whole pixels. descent is a positive depth below the
 * baseline; line_height is the recommended baseline-to-baseline distance. */
int pgfont_ascent(pgfont *f);
int pgfont_descent(pgfont *f);
int pgfont_line_height(pgfont *f);

/** Horizontal advance of a codepoint, in pixels. Returns 0 on failure. */
int pgfont_advance(pgfont *f, int codepoint);

/** Kerning adjustment between two codepoints, in pixels, 0 when the face has
 * none. */
int pgfont_kern(pgfont *f, int left, int right);

/** Render a codepoint to an 8-bit alpha coverage bitmap.
 *
 * Fills the out parameters: w and h are the bitmap size, pitch its row stride,
 * left and top the bearings from the pen (left) and baseline (top), and
 * advance the pen step. Returns a pointer to the alpha buffer, owned by the
 * face and valid until the next call on the same face, or NULL for an empty
 * glyph such as a space. The out parameters, advance included, are still set
 * when the buffer is NULL.
 */
const unsigned char *pgfont_render(pgfont *f, int codepoint, int *w, int *h,
                                   int *pitch, int *left, int *top,
                                   int *advance);

/** The compiled-in fallback font: a subset TrueType baked into the glue object.
 *
 * Sets *len to the byte length (0 when no font is baked in) and returns a
 * pointer to the bytes, valid for the life of the program. It is the last
 * resort, opened with pgfont_open_mem when no font file is found on disk, so a
 * program renders text even on a bare machine or a single-file deploy.
 */
const unsigned char *pgfont_fallback_data(int *len);

#endif /* PGFONT_H */
