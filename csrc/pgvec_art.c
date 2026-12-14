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

#include "achievement.xvh"
#include "align_center.xvh"
#include "align_left.xvh"
#include "align_right.xvh"
#include "apps.xvh"
#include "archive.xvh"
#include "arrow_down.xvh"
#include "arrow_down_left.xvh"
#include "arrow_down_right.xvh"
#include "arrow_left.xvh"
#include "arrow_left_right.xvh"
#include "arrow_right.xvh"
#include "arrow_up.xvh"
#include "arrow_up_down.xvh"
#include "arrows_diagonal_out.xvh"
#include "bag_lock.xvh"
#include "bag_work.xvh"
#include "bolt.xvh"
#include "bookmark.xvh"
#include "calendar.xvh"
#include "clipboard_alert.xvh"
#include "clipboard_copy.xvh"
#include "clock.xvh"
#include "cloud.xvh"
#include "code.xvh"
#include "command_line.xvh"
#include "computer.xvh"
#include "content.xvh"
#include "dialog.xvh"
#include "disk.xvh"
#include "document_edit.xvh"
#include "download.xvh"
#include "eye.xvh"
#include "file.xvh"
#include "file_archive.xvh"
#include "file_certificate.xvh"
#include "file_copy.xvh"
#include "file_key.xvh"
#include "file_lock.xvh"
#include "file_program.xvh"
#include "file_search.xvh"
#include "file_signed.xvh"
#include "file_text.xvh"
#include "filter_asc.xvh"
#include "filter_desc.xvh"
#include "flag.xvh"
#include "folder.xvh"
#include "forbidden.xvh"
#include "globe.xvh"
#include "heart.xvh"
#include "home.xvh"
#include "inbox.xvh"
#include "key.xvh"
#include "link.xvh"
#include "location_pin.xvh"
#include "lock.xvh"
#include "lock_open.xvh"
#include "login.xvh"
#include "logout.xvh"
#include "magnifier.xvh"
#include "magnifier_zoom_minus.xvh"
#include "magnifier_zoom_plus.xvh"
#include "mail.xvh"
#include "map.xvh"
#include "menu.xvh"
#include "message_check.xvh"
#include "message_info.xvh"
#include "monitor.xvh"
#include "moon.xvh"
#include "new_tab.xvh"
#include "notification.xvh"
#include "pen.xvh"
#include "pen_writing.xvh"
#include "pin_goal.xvh"
#include "reply.xvh"
#include "send.xvh"
#include "server.xvh"
#include "settings.xvh"
#include "share.xvh"
#include "shield.xvh"
#include "shield_x.xvh"
#include "sun.xvh"
#include "tag.xvh"
#include "terminal.xvh"
#include "test_tube.xvh"
#include "translate.xvh"
#include "trash.xvh"
#include "trash_alert.xvh"
#include "upload.xvh"
#include "user.xvh"
#include "user_circle.xvh"

#define ICON(nm, id) \
    { nm, id##_pts, id##_sub, id##_closed, id##_nsub, id##_vw, id##_vh, id##_sw }

static const pgvec_icon ICONS[] = {
    ICON("achievement",           achievement),
    ICON("align-center",          align_center),
    ICON("align-left",            align_left),
    ICON("align-right",           align_right),
    ICON("apps",                  apps),
    ICON("archive",               archive),
    ICON("arrow-down",            arrow_down),
    ICON("arrow-down-left",       arrow_down_left),
    ICON("arrow-down-right",      arrow_down_right),
    ICON("arrow-left",            arrow_left),
    ICON("arrow-left-right",      arrow_left_right),
    ICON("arrow-right",           arrow_right),
    ICON("arrow-up",              arrow_up),
    ICON("arrow-up-down",         arrow_up_down),
    ICON("arrows-diagonal-out",   arrows_diagonal_out),
    ICON("bag-lock",              bag_lock),
    ICON("bag-work",              bag_work),
    ICON("bolt",                  bolt),
    ICON("bookmark",              bookmark),
    ICON("calendar",              calendar),
    ICON("clipboard-alert",       clipboard_alert),
    ICON("clipboard-copy",        clipboard_copy),
    ICON("clock",                 clock),
    ICON("cloud",                 cloud),
    ICON("code",                  code),
    ICON("command-line",          command_line),
    ICON("computer",              computer),
    ICON("content",               content),
    ICON("dialog",                dialog),
    ICON("disk",                  disk),
    ICON("document-edit",         document_edit),
    ICON("download",              download),
    ICON("eye",                   eye),
    ICON("file",                  file),
    ICON("file-archive",          file_archive),
    ICON("file-certificate",      file_certificate),
    ICON("file-copy",             file_copy),
    ICON("file-key",              file_key),
    ICON("file-lock",             file_lock),
    ICON("file-program",          file_program),
    ICON("file-search",           file_search),
    ICON("file-signed",           file_signed),
    ICON("file-text",             file_text),
    ICON("filter-asc",            filter_asc),
    ICON("filter-desc",           filter_desc),
    ICON("flag",                  flag),
    ICON("folder",                folder),
    ICON("forbidden",             forbidden),
    ICON("globe",                 globe),
    ICON("heart",                 heart),
    ICON("home",                  home),
    ICON("inbox",                 inbox),
    ICON("key",                   key),
    ICON("link",                  link),
    ICON("location-pin",          location_pin),
    ICON("lock",                  lock),
    ICON("lock-open",             lock_open),
    ICON("login",                 login),
    ICON("logout",                logout),
    ICON("magnifier",             magnifier),
    ICON("magnifier-zoom-minus",  magnifier_zoom_minus),
    ICON("magnifier-zoom-plus",   magnifier_zoom_plus),
    ICON("mail",                  mail),
    ICON("map",                   map),
    ICON("menu",                  menu),
    ICON("message-check",         message_check),
    ICON("message-info",          message_info),
    ICON("monitor",               monitor),
    ICON("moon",                  moon),
    ICON("new-tab",               new_tab),
    ICON("notification",          notification),
    ICON("pen",                   pen),
    ICON("pen-writing",           pen_writing),
    ICON("pin-goal",              pin_goal),
    ICON("reply",                 reply),
    ICON("send",                  send),
    ICON("server",                server),
    ICON("settings",              settings),
    ICON("share",                 share),
    ICON("shield",                shield),
    ICON("shield-x",              shield_x),
    ICON("sun",                   sun),
    ICON("tag",                   tag),
    ICON("terminal",              terminal),
    ICON("test-tube",             test_tube),
    ICON("translate",             translate),
    ICON("trash",                 trash),
    ICON("trash-alert",           trash_alert),
    ICON("upload",                upload),
    ICON("user",                  user),
    ICON("user-circle",           user_circle),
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
