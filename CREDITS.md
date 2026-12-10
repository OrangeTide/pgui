# Credits

PGUI's own code is machine-written and in the public domain (see the license in
the README). The icon art is not machine-generated: it is drawn from freely
licensed icon sets, cooked into the project's `.xvh` stroke-vector format. This
file credits the original authors as a courtesy. Each set below is used under a
license that permits it (public domain, CC0, or the SVG Repo license).

## Icons

The cooked `.xvh` icons in `assets/icons/` come from these sources. The source SVGs
are kept in `assets/icons/svg/`.

- CC0 line icons from cc0-icons.jonh.eu, by Jon Howell, collected in the
  "orangetide" desktop web project (`REF/orangetide.neocities.org/icons/`). Public
  domain (CC0). The full 28-icon set is cooked in: apps, archive, bookmark,
  calendar, clock, cloud, command-line, computer, disk, document-edit, download,
  file-archive, file-program, file-text, file, folder, globe, home, key, link,
  lock, mail, menu, settings, terminal, trash, upload, user.

Game-specific icons (keyboard, mouse, gamepad, trophy, map, inventory, and the
like) are not yet in the set. The intended gap-fillers are the SVG Repo
collections (operating-system monocolor, monochrome-common, commonly-used-line,
file-folder-and-email) and the PandaSuite free navigation icons, each under a
license this project accepts (PD, CC0, or the SVG Repo license). New entries are
added here with the author and source when their art lands.

## Vendored code

- `csrc/nanosvg.h` - NanoSVG, by Mikko Mononen, zlib license. Used by the host tool
  `svg2xvh` to parse SVG when cooking icons. Its own license header is kept intact.
- `csrc/stb_truetype.h` - stb_truetype, by Sean Barrett, public domain. The
  embedded backend's font rasterizer.
