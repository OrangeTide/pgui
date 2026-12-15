/* SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense */
/* pgimage.h : the flat C API for decoding an image to packed RGBA pixels. */

#ifndef PGIMAGE_H
#define PGIMAGE_H

/* Decode a PNG held in memory to width*height packed pixels, one unsigned
 * 32-bit word each, 0xAARRGGBB with straight (non-premultiplied) alpha,
 * row-major from the top. Returns the buffer and sets *w and *h, or NULL on
 * failure with *w and *h zeroed. The caller frees the buffer with
 * pgimage_free. */
unsigned int *pgimage_load_png_mem(const void *data, int len, int *w, int *h);

/* Free a buffer returned by pgimage_load_png_mem. */
void pgimage_free(unsigned int *pixels);

#endif /* PGIMAGE_H */
