/* SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense */
/* pgvec_art.c : the built-in vector icon table behind the pgvec C API. */

/* It includes the cooked .xvh headers (each a set of static const arrays) and
 * lists them in one table. The .xvh files are found through the include path the
 * Makefile sets (-Iassets/icons). To add an icon: cook its .xvh (make icons-cook),
 * then add an #include and a table row here. The object is named pgvec_art.o so it
 * does not collide with the Pascal unit pgvec's own compiled object. It links no
 * libc: a tiny name compare stands in for strcmp. */

#include "pgvec.h"

static int name_eq(const char *a, const char *b)
{
    while (*a && *a == *b) { a++; b++; }
    return *a == *b;
}

#include "folder.xvh"
#include "file_text.xvh"
#include "file_program.xvh"
#include "disk.xvh"
#include "computer.xvh"
#include "upload.xvh"

#define ICON(nm, id) \
    { nm, id##_pts, id##_sub, id##_closed, id##_nsub, id##_vw, id##_vh, id##_sw }

static const pgvec_icon ICONS[] = {
    ICON("folder",       folder),
    ICON("file-text",    file_text),
    ICON("file-program", file_program),
    ICON("disk",         disk),
    ICON("computer",     computer),
    ICON("upload",       upload),
};

#define NICONS ((int) (sizeof ICONS / sizeof ICONS[0]))

int pgvec_count(void)
{
    return NICONS;
}

const pgvec_icon *pgvec_at(int i)
{
    if (i < 0 || i >= NICONS) return 0;
    return &ICONS[i];
}

const pgvec_icon *pgvec_find(const char *name)
{
    int i;
    if (!name) return 0;
    for (i = 0; i < NICONS; i++)
        if (name_eq(ICONS[i].name, name)) return &ICONS[i];
    return 0;
}
