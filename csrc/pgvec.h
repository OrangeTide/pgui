/* SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense */
/* pgvec.h : the flat C API the Pascal side binds for the vector icons. */

/* The cooked .xvh stroke icons are static const arrays in headers; this glue
 * includes them, lists them in one table, and exposes that table through a few
 * functions. The Pascal unit pgvec binds these and strokes the polylines through
 * the canvas, so an icon scales to any size. All coordinates are in viewBox units
 * times ten (fixed point), the format svg2xvh writes. */

#ifndef PGVEC_H
#define PGVEC_H

typedef struct {
    const char *name;             /* the icon's lookup name */
    const short *pts;             /* x,y pairs, viewBox units x10 */
    const unsigned short *sub;    /* nsub+1 subpath start indices, in points */
    const unsigned char *closed;  /* nsub flags: 1 when the subpath is closed */
    int nsub;                     /* number of subpaths */
    short vw, vh;                 /* viewBox size, units x10 */
    short sw;                     /* stroke width, units x10 */
} pgvec_icon;

/* the number of built-in vector icons */
int pgvec_count(void);
/* the i-th icon, or NULL when i is out of range */
const pgvec_icon *pgvec_at(int i);
/* the icon with this name, or NULL when there is none */
const pgvec_icon *pgvec_find(const char *name);

#endif /* PGVEC_H */
