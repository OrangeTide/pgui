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

#include "apps.xvh"
#include "archive.xvh"
#include "bookmark.xvh"
#include "calendar.xvh"
#include "clock.xvh"
#include "cloud.xvh"
#include "command_line.xvh"
#include "computer.xvh"
#include "disk.xvh"
#include "document_edit.xvh"
#include "download.xvh"
#include "file_archive.xvh"
#include "file_program.xvh"
#include "file_text.xvh"
#include "file.xvh"
#include "folder.xvh"
#include "globe.xvh"
#include "home.xvh"
#include "key.xvh"
#include "link.xvh"
#include "lock.xvh"
#include "mail.xvh"
#include "menu.xvh"
#include "settings.xvh"
#include "terminal.xvh"
#include "trash.xvh"
#include "upload.xvh"
#include "user.xvh"

#define ICON(nm, id) \
    { nm, id##_pts, id##_sub, id##_closed, id##_nsub, id##_vw, id##_vh, id##_sw }

static const pgvec_icon ICONS[] = {
    ICON("apps",          apps),
    ICON("archive",       archive),
    ICON("bookmark",      bookmark),
    ICON("calendar",      calendar),
    ICON("clock",         clock),
    ICON("cloud",         cloud),
    ICON("command-line",  command_line),
    ICON("computer",      computer),
    ICON("disk",          disk),
    ICON("document-edit", document_edit),
    ICON("download",      download),
    ICON("file-archive",  file_archive),
    ICON("file-program",  file_program),
    ICON("file-text",     file_text),
    ICON("file",          file),
    ICON("folder",        folder),
    ICON("globe",         globe),
    ICON("home",          home),
    ICON("key",           key),
    ICON("link",          link),
    ICON("lock",          lock),
    ICON("mail",          mail),
    ICON("menu",          menu),
    ICON("settings",      settings),
    ICON("terminal",      terminal),
    ICON("trash",         trash),
    ICON("upload",        upload),
    ICON("user",          user),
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
