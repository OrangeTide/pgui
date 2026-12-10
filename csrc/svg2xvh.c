/* SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense */
/* svg2xvh.c : convert an SVG to an .xvh monochrome stroke vector header. */

/* A build-time host tool, not part of the toolkit. It parses an SVG with the
 * vendored nanosvg (zlib, single header), flattens every path's cubic beziers to
 * polylines, and writes an .xvh header: the icon's viewBox, its stroke width, and
 * a list of polyline subpaths, all in fixed point (viewBox units times ten). The
 * .xvh is committed and compiled into the project the way the font glue is. The
 * runtime (pgvec) strokes the polylines at any size, so the icon scales.
 *
 * Usage: svg2xvh <in.svg> <name> [out.xvh]
 *   name is the C identifier prefix for the generated symbols (and the icon's
 *   lookup name). With no out path it writes to stdout. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

#define NANOSVG_IMPLEMENTATION
#include "nanosvg.h"

/* fixed-point scale: viewBox units are stored times ten, so 0.1 is the step. */
#define XVH_FIX 10.0f
/* flatness tolerance for the bezier subdivision, in viewBox units. */
#define XVH_TOL 0.15f

struct pts {
    short *v;      /* x,y pairs */
    int n;         /* number of points (pairs) */
    int cap;
};

static void pts_push(struct pts *p, float x, float y)
{
    short sx = (short) lrintf(x * XVH_FIX);
    short sy = (short) lrintf(y * XVH_FIX);
    /* drop a point identical to the previous one, so a run stays short */
    if (p->n > 0 && p->v[(p->n - 1) * 2] == sx && p->v[(p->n - 1) * 2 + 1] == sy)
        return;
    if (p->n >= p->cap) {
        p->cap = p->cap ? p->cap * 2 : 64;
        p->v = realloc(p->v, (size_t) p->cap * 2 * sizeof *p->v);
        if (!p->v) { perror("realloc"); exit(1); }
    }
    p->v[p->n * 2] = sx;
    p->v[p->n * 2 + 1] = sy;
    p->n++;
}

/* Recursively flatten one cubic bezier, emitting the far endpoint when the curve
 * is flat enough. The near endpoint is assumed already emitted. */
static void flatten_cubic(struct pts *p, float x0, float y0, float x1, float y1,
                          float x2, float y2, float x3, float y3, int depth)
{
    float dx, dy, d2, d3;

    if (depth >= 10) { pts_push(p, x3, y3); return; }

    /* distance of the two control points from the chord, a flatness measure */
    dx = x3 - x0;
    dy = y3 - y0;
    d2 = fabsf((x1 - x3) * dy - (y1 - y3) * dx);
    d3 = fabsf((x2 - x3) * dy - (y2 - y3) * dx);
    if ((d2 + d3) * (d2 + d3) < XVH_TOL * XVH_TOL * (dx * dx + dy * dy)) {
        pts_push(p, x3, y3);
        return;
    }

    /* de Casteljau split at the midpoint */
    {
        float x01 = (x0 + x1) * 0.5f, y01 = (y0 + y1) * 0.5f;
        float x12 = (x1 + x2) * 0.5f, y12 = (y1 + y2) * 0.5f;
        float x23 = (x2 + x3) * 0.5f, y23 = (y2 + y3) * 0.5f;
        float xa = (x01 + x12) * 0.5f, ya = (y01 + y12) * 0.5f;
        float xb = (x12 + x23) * 0.5f, yb = (y12 + y23) * 0.5f;
        float xm = (xa + xb) * 0.5f, ym = (ya + yb) * 0.5f;
        flatten_cubic(p, x0, y0, x01, y01, xa, ya, xm, ym, depth + 1);
        flatten_cubic(p, xm, ym, xb, yb, x23, y23, x3, y3, depth + 1);
    }
}

int main(int argc, char **argv)
{
    const char *inpath, *name, *outpath;
    NSVGimage *img;
    NSVGshape *shape;
    NSVGpath *path;
    FILE *out;
    struct pts *subs = NULL;
    char *closed = NULL;
    int nsub = 0, cap = 0, i, total;

    if (argc < 3) {
        fprintf(stderr, "usage: %s <in.svg> <name> [out.xvh]\n", argv[0]);
        return 2;
    }
    inpath = argv[1];
    name = argv[2];
    outpath = argc > 3 ? argv[3] : NULL;

    img = nsvgParseFromFile(inpath, "px", 96.0f);
    if (!img) {
        fprintf(stderr, "%s: cannot parse %s\n", argv[0], inpath);
        return 1;
    }

    /* flatten every path of every shape into one subpath each */
    for (shape = img->shapes; shape; shape = shape->next) {
        for (path = shape->paths; path; path = path->next) {
            struct pts sp = {0};
            int seg, nseg;

            if (path->npts < 1) continue;
            pts_push(&sp, path->pts[0], path->pts[1]);
            nseg = (path->npts - 1) / 3;
            for (seg = 0; seg < nseg; seg++) {
                float *q = &path->pts[seg * 3 * 2];
                flatten_cubic(&sp, q[0], q[1], q[2], q[3],
                              q[4], q[5], q[6], q[7], 0);
            }
            if (sp.n < 2) { free(sp.v); continue; }

            if (nsub >= cap) {
                cap = cap ? cap * 2 : 16;
                subs = realloc(subs, (size_t) cap * sizeof *subs);
                closed = realloc(closed, (size_t) cap * sizeof *closed);
                if (!subs || !closed) { perror("realloc"); return 1; }
            }
            subs[nsub] = sp;
            closed[nsub] = path->closed;
            nsub++;
        }
    }

    out = outpath ? fopen(outpath, "w") : stdout;
    if (!out) { perror(outpath); return 1; }

    fprintf(out, "/* %s.xvh : monochrome stroke vector icon,"
                 " generated by svg2xvh. Do not edit. */\n", name);
    fprintf(out, "/* Source SVG: %s */\n\n", inpath);
    fprintf(out, "#define %s_vw %d\n", name, (int) lrintf(img->width * XVH_FIX));
    fprintf(out, "#define %s_vh %d\n", name, (int) lrintf(img->height * XVH_FIX));
    {
        float sw = 1.0f;
        if (img->shapes) sw = img->shapes->strokeWidth;
        if (sw <= 0.0f) sw = 1.0f;
        fprintf(out, "#define %s_sw %d\n", name, (int) lrintf(sw * XVH_FIX));
    }
    fprintf(out, "#define %s_nsub %d\n\n", name, nsub);

    fprintf(out, "static const short %s_pts[] = {\n", name);
    total = 0;
    for (i = 0; i < nsub; i++) {
        int j;
        fprintf(out, "    /* subpath %d%s */\n", i, closed[i] ? ", closed" : "");
        for (j = 0; j < subs[i].n; j++)
            fprintf(out, "    %d,%d,\n", subs[i].v[j * 2], subs[i].v[j * 2 + 1]);
        total += subs[i].n;
    }
    fprintf(out, "};\n\n");

    /* subpath start indices in points; the last entry is the total count */
    fprintf(out, "static const unsigned short %s_sub[] = { 0", name);
    {
        int run = 0;
        for (i = 0; i < nsub; i++) { run += subs[i].n; fprintf(out, ", %d", run); }
    }
    fprintf(out, " };\n");
    fprintf(out, "static const unsigned char %s_closed[] = {", name);
    for (i = 0; i < nsub; i++) fprintf(out, "%s%d", i ? ", " : " ", closed[i]);
    fprintf(out, "%s};\n", nsub ? " " : " ");

    if (out != stdout) fclose(out);

    fprintf(stderr, "%s: %d subpath(s), %d point(s)\n", name, nsub, total);

    for (i = 0; i < nsub; i++) free(subs[i].v);
    free(subs);
    free(closed);
    nsvgDelete(img);
    return 0;
}
