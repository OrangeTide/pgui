# SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense

# PGUI build. FreePascal for the toolkit, SDL3 for the native backend, and a
# small C glue (compiled with CC) for the FreeType font rasterizer.
# The backend-select flag is TBD; see DESIGN.md.

FPC      ?= fpc
CC       ?= cc
SRCDIR   := src
CSRCDIR  := csrc
BUILDDIR := build

# The version. The tracked VERSION file holds the authoritative number; the git
# tag refines it. A tagged clean tree reports the bare number; any other tree
# gets a -dev suffix naming the commit; a tree with no git falls back to the bare
# number. VERSION is a plain one-line file so a consumer without make can read
# it, and it ships in the lite bundle.
PGUI_VERSION := $(shell cat VERSION)
GIT_DESC := $(shell git describe --tags --dirty --match 'v$(PGUI_VERSION)' 2>/dev/null)
ifeq ($(GIT_DESC),)
# No v$(PGUI_VERSION) tag yet (an untagged tree, or the number bumped ahead of
# the last tag). Mark the build with the short commit, plus -dirty for a
# modified tree. A tree with no git at all leaves GIT_REV empty and the suffix
# falls away, so VERSION is the bare number. Do not fall back to a plain
# describe here: it would find an older tag and report that instead.
GIT_REV   := $(shell git rev-parse --short HEAD 2>/dev/null)
GIT_DIRTY := $(shell git diff-index --quiet HEAD -- 2>/dev/null || echo -dirty)
GIT_SUFFIX := $(if $(GIT_REV),-dev-g$(GIT_REV)$(GIT_DIRTY))
else
GIT_SUFFIX := $(patsubst v$(PGUI_VERSION)%,%,$(GIT_DESC))
endif
VERSION := $(PGUI_VERSION)$(GIT_SUFFIX)

# Install location. Override for a user install: make install PREFIX=$(HOME)/.local
# DESTDIR stages the install tree for packaging. The baked-in prefix a consumer
# builds against is PREFIX, not DESTDIR.
PREFIX  ?= /usr/local
DESTDIR ?=
DATADIR  := $(PREFIX)/share/pgui
LIBDIR   := $(PREFIX)/lib/pgui
BINDIR   := $(PREFIX)/bin
MANDIR   := $(PREFIX)/share/man
INSTALL  ?= install

# Platform detection. macOS (Darwin) differs from Linux in three ways the build
# must account for: FPC does not emit -lSDL3 from `external 'SDL3'` on Darwin the
# way it does for ELF, so the linker needs the library named explicitly; the GUI
# shot tests run against the real display, since there is no Xvfb; and the C glue
# is compiled for the same macOS version FPC links against (its aarch64-darwin
# default, 11.0), so the object files do not warn about a version mismatch. The
# deployment target is deliberately left at that default and not raised to the
# running system: FPC 3.2.2 miscompiles the thread-variable table for a newer
# target, which the current ld rejects as misaligned. The remaining link notes
# (the Homebrew dylibs were built for a newer macOS) are harmless.
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
  MACOS_MIN  := 11.0
  DARWIN_FPC := -k-lSDL3
  DARWIN_CC  := -mmacosx-version-min=$(MACOS_MIN)
  # The Cocoa framework, for the macOS system-menu bridge (pgmenumac). Only the
  # targets that link it pass this; it is empty off macOS.
  COCOA_FPC  := -k-framework -kCocoa
else
  DARWIN_FPC :=
  DARWIN_CC  :=
  COCOA_FPC  :=
endif

# How the GUI shot tests are launched. On Linux they run under Xvfb on a
# 24-bit TrueColor screen. Real displays (X11, Wayland, macOS) are TrueColor, and
# SDL3 renders into a TrueColor framebuffer; 8-bit paletted (PseudoColor)
# framebuffers are long deprecated and SDL cannot open a window on one. Older
# xvfb-run still defaults to an 8-bit screen (640x480x8), so pin a TrueColor
# depth that matches the displays PGUI actually targets. Newer xvfb-run already
# defaults to 24-bit.
#
# macOS has no Xvfb; there the tests run directly against the window server, as a
# background app (SDL_MAC_BACKGROUND_APP) so a shot run neither adds a Dock icon
# nor steals focus from whatever the user is doing.
ifeq ($(UNAME_S),Darwin)
XVFB := env SDL_MAC_BACKGROUND_APP=1
else
XVFB := xvfb-run -a -s "-screen 0 1280x1024x24"
endif

# The Mesa lavapipe software Vulkan driver, if installed. The enginevk check
# forces it (as enginegl forces software GL) for a deterministic headless render.
# Empty when absent, so the check falls back to the default driver, or skips (77)
# when there is no Vulkan device at all.
LVP_ICD := $(wildcard /usr/share/vulkan/icd.d/lvp_icd.json)

# Locate SDL3 and FreeType through pkg-config, so no machine path is baked in.
SDL_LIBDIR := $(shell pkg-config --variable=libdir sdl3)
FT_CFLAGS  := $(shell pkg-config --cflags freetype2)

# -Mobjfpc modern mode, -Sh managed strings, -O2 optimise.
# -Fo adds BUILDDIR to the object search path so a {$L} directive finds the C
# glue object. -Fl and the rpath point the linker and the built binary at the
# SDL3 library directory that pkg-config reports. DARWIN_FPC adds the macOS-only
# link flags and is empty elsewhere.
# The OS-native backends (Arc 22, Arc 25) link no SDL3, which is a point of the
# ports. Their targets use NATIVE_FPCFLAGS, the same flags without -lSDL3. The
# library path and rpath stay, since FreeType (pgfontft) still needs them.
NATIVE_FPCFLAGS := -Mobjfpc -Sh -O2 -Fu$(SRCDIR) -FU$(BUILDDIR) -FE$(BUILDDIR) \
                   -Fo$(BUILDDIR) -Fl$(SDL_LIBDIR) -k-rpath -k$(SDL_LIBDIR)
FPCFLAGS := $(NATIVE_FPCFLAGS) $(DARWIN_FPC)

.PHONY: all check lite smoke config menumode macmenu cocoa cocoaapp macapp x11 x11app win32 win32app fontfind fallbackfont menukbd focus destroy layout scrollbar slider progress textedit rendertext sdlimage hostwin menubar \
        widgets winxp panels scroll textfield textarea controls list combo tabs split dialog iconcell table tree fs icons iconview finder filedlg editor hscroll wm fillpoly vecicon embed menunative fontstb memcanvas fontrole image imageload sprite gamescreen hidpi drawlist glimage vkimage input browse findbar items popup app menuapp examples run-themes gamebars-gif icons-cook shaders-cook hooks version show-version wincross-versions release-check win-build win-gui-build wine-check install uninstall clean win-clean

# Print the resolved version string (the bare number, or a -dev build).
show-version:
	@echo $(VERSION)

# Print the pinned Windows cross-build dependency versions, the single source
# the CI cache key is built from (the wine job), so a version bump here, and
# only a bump, invalidates the cache and triggers a fresh download and build.
wincross-versions:
	@echo ft$(FT_WIN_VER)-sdl$(SDL3_WIN_VER)

# The version constant, generated from VERSION into an include the pgversion unit
# pulls in. The cmp guard keeps the mtime stable when the value has not changed,
# so a rebuild is not forced every make run.
$(SRCDIR)/pgversion.inc: FORCE
	@printf "  PGUIVersion = '%s';\n" '$(VERSION)' > $@.tmp
	@cmp -s $@.tmp $@ 2>/dev/null || mv $@.tmp $@
	@rm -f $@.tmp

FORCE:

version: $(SRCDIR)/pgversion.inc | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/version.pas

# Guard a release: the VERSION file, the git tag, docs, and the tree must agree.
release-check:
	@v=$(PGUI_VERSION); \
	if ! git rev-parse --verify --quiet "refs/tags/v$$v" >/dev/null; then \
	    echo "release-check: no tag v$$v (VERSION says $$v)" >&2; exit 1; \
	fi; \
	if [ "$$(git rev-parse "v$$v^{commit}")" != "$$(git rev-parse HEAD)" ]; then \
	    echo "release-check: tag v$$v is not at HEAD" >&2; exit 1; \
	fi; \
	if [ -n "$$(git status --porcelain)" ]; then \
	    echo "release-check: working tree is dirty" >&2; exit 1; \
	fi; \
	if ! grep -q "$$v" docs/pgui.3; then \
	    echo "release-check: docs/pgui.3 does not mention $$v" >&2; exit 1; \
	fi; \
	if ! grep -q "$$v" README.md; then \
	    echo "release-check: README.md does not mention $$v" >&2; exit 1; \
	fi; \
	echo "release-check: v$$v ok"

# Point git at the tracked hooks so the commit-message checks run locally.
hooks:
	git config core.hooksPath hooks
	@echo "git hooks enabled from ./hooks"

all: version smoke config menumode macmenu cocoa cocoaapp x11 x11app win32 win32app fontfind fallbackfont menukbd focus destroy layout scrollbar slider progress textedit rendertext sdlimage hostwin menubar widgets winxp panels scroll textfield textarea controls list combo tabs split dialog iconcell table tree fs icons iconview finder filedlg editor hscroll wm fillpoly vecicon embed menunative fontstb memcanvas fontrole image imageload sprite gamescreen hidpi drawlist glimage vkimage input browse findbar items popup app menuapp examples

# The committed fallback font, baked into a C header and compiled into each glue
# object through -Iassets/fonts, so every font glue carries a last-resort font.
FALLBACK_TTF := assets/fonts/pgui-fallback.ttf
FALLBACK_HDR := assets/fonts/pgfont_fallback.h

# The FreeType glue object, the native backend's font rasterizer.
$(BUILDDIR)/pgfont_ft.o: $(CSRCDIR)/pgfont_ft.c $(CSRCDIR)/pgfont.h \
                         $(FALLBACK_HDR) | $(BUILDDIR)
	$(CC) -c -O2 -Wall $(DARWIN_CC) -I$(CSRCDIR) -Iassets/fonts $(FT_CFLAGS) -o $@ $<

# The embedded backend's font glue: stb_truetype, a single vendored public-domain
# header compiled in, so a game links no FreeType. No pkg-config dependency.
$(BUILDDIR)/pgfont_stb.o: $(CSRCDIR)/pgfont_stb.c $(CSRCDIR)/pgfont.h \
                          $(CSRCDIR)/stb_truetype.h $(FALLBACK_HDR) | $(BUILDDIR)
	$(CC) -c -O2 -Wall $(DARWIN_CC) -I$(CSRCDIR) -Iassets/fonts -o $@ $<

$(BUILDDIR)/pgimage_stb.o: $(CSRCDIR)/pgimage_stb.c $(CSRCDIR)/pgimage.h \
                           $(CSRCDIR)/stb_image.h | $(BUILDDIR)
	$(CC) -c -O2 -Wall $(DARWIN_CC) -I$(CSRCDIR) -o $@ $<

# svg2xvh: a host build tool that cooks an SVG into an .xvh stroke-vector header,
# using the vendored nanosvg parser. The cooked .xvh art is committed, so this is
# run only to recook when the source SVGs change (make icons-cook), not every
# build. Needs a C compiler and libm.
$(BUILDDIR)/svg2xvh: $(CSRCDIR)/svg2xvh.c $(CSRCDIR)/nanosvg.h | $(BUILDDIR)
	$(CC) -O2 -Wall -I$(CSRCDIR) -o $@ $(CSRCDIR)/svg2xvh.c -lm

# shaders-cook: compile the draw-list shaders to SPIR-V and bake them into the
# committed Pascal include the Vulkan backend pulls in, so a normal build needs
# no glslc. Run only when the shaders change; the .inc is committed. Needs glslc
# (shaderc). od and awk format the 32-bit SPIR-V words as a LongWord array.
SHADER_INC := $(SRCDIR)/pgvkshaders.inc
shaders-cook:
	@tmp=$$(mktemp -d); \
	glslc assets/shaders/pgui.vert -o $$tmp/vert.spv; \
	glslc assets/shaders/pgui.frag -o $$tmp/frag.spv; \
	glslc assets/shaders/pgui_image.frag -o $$tmp/imgfrag.spv; \
	gen() { \
	  n=$$(( $$(stat -c%s "$$2") / 4 )); \
	  printf '  %s: array[0..%d] of LongWord = (\n' "$$1" "$$((n-1))"; \
	  od -An -tu4 -v "$$2" | awk '{for(i=1;i<=NF;i++) printf "$$%08x, ", $$i}' \
	    | sed 's/, $$//' | fold -s -w 72 | sed 's/^/    /'; \
	  printf '\n  );\n'; \
	}; \
	{ echo '{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }'; \
	  echo '{ Generated from assets/shaders/pgui.vert, pgui.frag and pgui_image.frag'; \
	  echo '  by make shaders-cook. SPIR-V words in host order, for'; \
	  echo '  vkCreateShaderModule. Do not edit by hand. }'; \
	  echo 'const'; \
	  gen PgVertSpv $$tmp/vert.spv; \
	  gen PgFragSpv $$tmp/frag.spv; \
	  gen PgImageFragSpv $$tmp/imgfrag.spv; \
	} > $(SHADER_INC); \
	rm -rf $$tmp; \
	echo "wrote $(SHADER_INC)"

ICON_SVGS := $(wildcard assets/icons/svg/*.svg)
icons-cook: $(BUILDDIR)/svg2xvh
	@for s in $(ICON_SVGS); do \
	    n=$$(basename $$s .svg | tr '-' '_'); \
	    $(BUILDDIR)/svg2xvh $$s $$n assets/icons/$$n.xvh; \
	done

# bin2c: a host tool that bakes a binary file into a C byte-array header. Used
# to cook the fallback font; the baked header is committed, so this runs only
# to recook, not every build.
$(BUILDDIR)/bin2c: $(CSRCDIR)/bin2c.c | $(BUILDDIR)
	$(CC) -O2 -Wall -o $@ $(CSRCDIR)/bin2c.c

# Recook the embedded fallback font: subset the vendored DejaVu Sans to the UI
# glyph set (ASCII, Latin-1, a few common punctuation marks), then bake it to the
# committed header. Needs pyftsubset (fontTools); both outputs are committed, so
# a normal build never runs this. The subset keeps the font small (about 34 KB)
# while covering the text a UI shows.
FALLBACK_SRC     := assets/fonts/DejaVuSans.ttf
FALLBACK_UNICODES := U+0020-007E,U+00A0-00FF,U+2013-2014,U+2018-2019,U+201C-201D,U+2022,U+2026
font-cook: $(BUILDDIR)/bin2c
	pyftsubset $(FALLBACK_SRC) --unicodes="$(FALLBACK_UNICODES)" \
	    --layout-features='' --no-glyph-names --notdef-outline --name-IDs='' \
	    --output-file=$(FALLBACK_TTF)
	$(BUILDDIR)/bin2c $(FALLBACK_TTF) pgfont_fallback_ttf $(FALLBACK_HDR)

# ---- lite amalgamation (Arc 26) --------------------------------------------
# A reduced, drop-in source release for embedding PGUI in a game engine: one
# flat directory with only the units the three engine examples need, the C glue
# they link, the baked assets, the worked examples, and a build note. A user
# vendors it into their own build with no PGUI Makefile. None of the examples use
# the SDL 2D renderer: enginedemo.pas draws into a buffer with no SDL at all,
# enginegl.pas draws through raw OpenGL (SDL only opens the window and GL
# context), and enginevk.pas draws through Vulkan, headless, with no SDL. The
# three share the retained draw-list seam (pgdrawlist) and differ only in the
# backend. The unit list is the transitive `uses` closure of all three; the
# standalone verify build below fails if any closure ever grows a file not listed
# here, so drift is caught.
LITE_UNITS := pgapp pgbackendgl pgbackendvk pgcanvas pgcanvasmem pgclip pgconfig \
              pgcontainer pgcontrols pgdataview pgdrawlist pgembed pgfont \
              pgfontcanvas pgfontembed pgfontfind pghost pghostembed pgimage \
              pginput pgmenu pgopengl pgscroll pgsubcanvas pgtextedit \
              pgtextentry pgtextview pgtheme pgthemesprite pgui pgvec pgvulkan \
              pgwidget pgwindow pgwm sdl3 sdl3util
# The baked SPIR-V the Vulkan backend includes, copied alongside the units.
LITE_INC   := pgvkshaders.inc
# The C glue those units link ({$L} directives) and its headers. pgimage_stb.c
# backs pgimage (colour-image loading and drawing, which pgthemesprite builds a
# sprite theme on); it is not used by the three engine examples but ships so a
# user can draw images and use a sprite theme.
LITE_CGLUE := pgfont_stb.c pgfont.h stb_truetype.h pgvec_art.c pgvec.h \
              pgimage_stb.c pgimage.h stb_image.h
LITE_STAGE := $(BUILDDIR)/lite/pgui-lite
LITE_TAR   := $(BUILDDIR)/lite/pgui-lite-$(VERSION).tar.gz

lite: $(FALLBACK_HDR)
	@rm -rf $(BUILDDIR)/lite && mkdir -p $(LITE_STAGE)
	@for u in $(LITE_UNITS); do cp $(SRCDIR)/$$u.pas $(LITE_STAGE)/; done
	@for h in $(LITE_INC); do cp $(SRCDIR)/$$h $(LITE_STAGE)/; done
	@for c in $(LITE_CGLUE); do cp $(CSRCDIR)/$$c $(LITE_STAGE)/; done
	@cp $(FALLBACK_HDR) $(LITE_STAGE)/
	@cp assets/icons/*.xvh $(LITE_STAGE)/
	@cp examples/enginedemo.pas examples/enginegl.pas examples/enginevk.pas $(LITE_STAGE)/
	@cp VERSION $(LITE_STAGE)/
	@cp dist/lite/README.md dist/lite/build.sh $(LITE_STAGE)/
	@chmod +x $(LITE_STAGE)/build.sh
	@echo "verifying the lite bundle builds on its own (no src/ in reach)..."
	@rm -rf $(BUILDDIR)/lite/verify && cp -r $(LITE_STAGE) $(BUILDDIR)/lite/verify
	@cd $(BUILDDIR)/lite/verify && sh build.sh >/dev/null
	@# pgimage and pgthemesprite are in the bundle but used by none of the three
	@# examples, so compile pgthemesprite (which pulls in pgimage) here to catch a
	@# uses-closure file the bundle misses.
	@cd $(BUILDDIR)/lite/verify && $(FPC) -Mobjfpc -Sh -O2 -Fu. -Fo. -FU. pgthemesprite.pas >/dev/null
	@rm -rf $(BUILDDIR)/lite/verify
	@tar czf $(LITE_TAR) -C $(BUILDDIR)/lite pgui-lite
	@echo "lite bundle ok: $(LITE_STAGE)"
	@echo "wrote $(LITE_TAR)"

# The vector-icon glue object: the committed .xvh art compiled into one table, the
# counterpart of the font glue. It finds the .xvh headers through -Iassets/icons.
# Named pgvec_art.o so it does not clash with the Pascal unit pgvec's own object.
XVH := $(wildcard assets/icons/*.xvh)
$(BUILDDIR)/pgvec_art.o: $(CSRCDIR)/pgvec_art.c $(CSRCDIR)/pgvec.h $(XVH) | $(BUILDDIR)
	$(CC) -c -O2 -Wall $(DARWIN_CC) -I$(CSRCDIR) -Iassets/icons -o $@ $<

smoke: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/smoke.pas

config: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/config.pas

menumode: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/menumode.pas

# The macOS system-menu bridge test. It links the Cocoa framework on Darwin and
# builds to a runtime skip (exit 77) elsewhere, so it stays in the uniform list.
macmenu: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) $(COCOA_FPC) tests/macmenu.pas

# The macOS Cocoa host test (Arc 25, M25.1). It links the Cocoa framework and the
# FreeType glue on Darwin, and builds to a runtime skip (exit 77) elsewhere, so it
# stays in the uniform build and check lists.
cocoa: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(NATIVE_FPCFLAGS) $(COCOA_FPC) tests/cocoa.pas

# The app shell over the Cocoa host (Arc 25, M25.4): TApp + the pgmenumac menu
# bridge + the NSPasteboard clipboard. Links Cocoa on Darwin, skips (77) elsewhere.
# No SDL3: NATIVE_FPCFLAGS drops -lSDL3.
cocoaapp: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(NATIVE_FPCFLAGS) $(COCOA_FPC) tests/cocoaapp.pas

# Package a built binary into a double-clickable macOS .app bundle, through the
# reusable dist/macapp/make-app.sh. Parameterized so any program bundles the same
# way; build the binary first, then wrap it:
#   make cocoaapp && make macapp
#   make example-gallery && make macapp APP=Gallery APP_BIN=$(BUILDDIR)/gallery
# APP the bundle and display name, APP_BIN the executable to wrap, APP_OUT the
# bundle path, APP_ID the CFBundleIdentifier (optional), APP_ICON a .icns or a
# square .png (optional; the .png path needs iconutil and sips). macOS only; off
# Darwin the target prints a notice and does nothing, so it is safe anywhere.
APP     ?= PGUI
APP_BIN ?= $(BUILDDIR)/cocoaapp
APP_OUT ?= $(BUILDDIR)/$(APP).app
macapp:
	@if [ "$$(uname)" != "Darwin" ]; then \
	    echo "macapp: skipped (macOS only)"; exit 0; \
	fi; \
	sh dist/macapp/make-app.sh \
	    --bin "$(APP_BIN)" --name "$(APP)" --out "$(APP_OUT)" \
	    $(if $(APP_ID),--id "$(APP_ID)") \
	    $(if $(APP_ICON),--icon "$(APP_ICON)")

# The X11 native host test (Arc 22, X1-X3). Xlib auto-links X11; no SDL3. On Linux
# it builds and runs under Xvfb; off Linux it builds a stub that skips (77).
x11: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(NATIVE_FPCFLAGS) tests/x11.pas

# The app shell over the X11 host (Arc 22, X4): TApp, widgets, the clipboard. No
# SDL3. Linux only; off Linux it builds a stub that skips (77).
x11app: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(NATIVE_FPCFLAGS) tests/x11app.pas

# The Win32 native host test (Arc 22, W1-W3). It is tested under Wine (see
# WINGUITESTS); this native target builds the Windows-only stub, which skips (77)
# off Windows, so the stub keeps compiling in the ordinary build.
win32: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(NATIVE_FPCFLAGS) tests/win32.pas

# The app shell over the Win32 host (Arc 22, W4): TApp, widgets, the clipboard.
# Tested under Wine; the native target builds the Windows-only stub (skips 77).
win32app: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(NATIVE_FPCFLAGS) tests/win32app.pas

fontfind: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/fontfind.pas

fallbackfont: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/fallbackfont.pas

menukbd: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/menukbd.pas

focus: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/focus.pas

destroy: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/destroy.pas

layout: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/layout.pas

scrollbar: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/scrollbar.pas

textedit: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/textedit.pas

hscroll: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/hscroll.pas

wm: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/wm.pas

fillpoly: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/fillpoly.pas

vecicon: $(BUILDDIR)/pgvec_art.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/vecicon.pas

embed: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/embed.pas

# TApp's native menu-bar seam, driven with stub hooks over the embedded host, so
# it runs on every platform with no display and no Cocoa.
menunative: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/menunative.pas

fontstb: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/fontstb.pas

memcanvas: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/memcanvas.pas

fontrole: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/fontrole.pas

image: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/image.pas

imageload: $(BUILDDIR)/pgimage_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/imageload.pas

hidpi: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/hidpi.pas

drawlist: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/drawlistatlas.pas

input: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/input.pas

browse: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/browse.pas

slider: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/slider.pas

progress: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/progress.pas

rendertext: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/rendertext.pas

sdlimage: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/sdlimage.pas

glimage: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/glimage.pas

vkimage: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/vkimage.pas

sprite: $(BUILDDIR)/pgfont_stb.o $(BUILDDIR)/pgimage_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/sprite.pas

gamescreen: $(BUILDDIR)/pgfont_stb.o $(BUILDDIR)/pgimage_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/gamescreen.pas

hostwin: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/hostwin.pas

menubar: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/menubar.pas

widgets: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/widgets.pas

winxp: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/winxp.pas

panels: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/panels.pas

scroll: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/scroll.pas

split: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/split.pas

dialog: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/dialog.pas

iconcell: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/iconcell.pas

table: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/table.pas

tree: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/tree.pas

fs: | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/fs.pas

icons: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/icons.pas

iconview: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/iconview.pas

finder: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/finder.pas

filedlg: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/filedlg.pas

editor: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/editor.pas

findbar: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/findbar.pas

items: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/items.pas

tabs: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/tabs.pas

combo: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/combo.pas

list: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/list.pas

controls: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/controls.pas

textfield: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/textfield.pas

textarea: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/textarea.pas

popup: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/popup.pas

app: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) tests/app.pas

menuapp: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) $(COCOA_FPC) tests/menuapp.pas

# Hand-run examples. Add a name here and drop examples/<name>.pas in to get it.
# `make examples` builds them all; `make run-<name>` builds and launches one on
# the caller's DISPLAY (use your own X server, e.g. Xephyr; never screen :0).
EXAMPLES := hello counter form browser gallery gamebars fonts embedded enginedemo enginegl enginevk inventory vecicons

examples: $(EXAMPLES:%=example-%)

example-%: $(BUILDDIR)/pgfont_ft.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) examples/$*.pas

# The embedded example is the one program that links the embedded backend: the
# stb_truetype glue instead of the FreeType one, over pghostembed. An explicit
# rule overrides the native example-% pattern so it never links FreeType. The
# backend a program gets is settled by the units it names (pgfontembed and
# pghostembed here, pgfontft and pghostsdl for the native build) and the
# glue object this rule links; there is no single global define to flip.
example-embedded: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) examples/embedded.pas

# The engine demo links no SDL at all: the embedded backend's stb glue over the
# portable TMemCanvas. It renders the GUI into a buffer and writes an image.
example-enginedemo: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) examples/enginedemo.pas

# The OpenGL example: SDL opens the window and GL context (so it links SDL like
# the native examples), the stb font glue, and the icon art object; it draws the
# GUI through raw GL, loaded at runtime, not the SDL renderer.
example-enginegl: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) examples/enginegl.pas

# The Vulkan example links no SDL either: like the engine demo it is the embedded
# backend's stb glue over the draw-list canvas, but it replays the GUI through a
# Vulkan device (loaded at run time via dynlibs, so no vulkan library is linked).
# It renders headless into an offscreen image and writes a PPM. The baked SPIR-V
# in src/pgvkshaders.inc is committed, so a normal build needs no glslc.
example-enginevk: $(BUILDDIR)/pgfont_stb.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) examples/enginevk.pas

# The vector-icon demo links the native font glue and the icon art object.
example-vecicons: $(BUILDDIR)/pgfont_ft.o $(BUILDDIR)/pgvec_art.o | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(FPC) $(FPCFLAGS) examples/vecicons.pas

run-%: example-%
	$(BUILDDIR)/$*

# run-themes: render the gallery once per theme and save a PNG screenshot of each,
# so the themes can be shown side by side. It exercises the gallery example with
# the --theme override and converts each capture to PNG (committed screenshots are
# PNG, never an uncompressed BMP). Needs xvfb-run and ImageMagick's convert.
THEMES := system7 winxp
run-themes: example-gallery | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	@for t in $(THEMES); do \
	    $(XVFB) $(BUILDDIR)/gallery frame --theme $$t --out $(BUILDDIR)/gallery-$$t.bmp --shot >/dev/null; \
	    convert $(BUILDDIR)/gallery-$$t.bmp docs/images/theme-$$t.png; \
	    echo "wrote docs/images/theme-$$t.png"; \
	done

# gamebars-gif: capture the gamebars example animation to an animated GIF for the
# README. It runs the example under Xvfb, drives it with xdotool (the highlight
# sweep plays on its own; the clicks trigger the eased fill), grabs frames with
# ImageMagick's import, and assembles them with convert. Needs xvfb-run, xdotool,
# and ImageMagick. The sweep rides the wall clock, so the frames vary a little run
# to run; that is fine for a demo GIF, unlike the pixel-checked --shot PNGs. The
# button row sits near y=202 (title bar 24, column pad 16) in the 380x240 window.
gamebars-gif: example-gamebars | $(BUILDDIR) $(BUILDDIR)/pgvec_art.o
	$(XVFB) sh -ec '\
	  rm -rf $(BUILDDIR)/gbframes; mkdir -p $(BUILDDIR)/gbframes; \
	  $(BUILDDIR)/gamebars & app=$$!; \
	  wid=""; \
	  for t in $$(seq 1 50); do \
	    wid=$$(xdotool search --name "Game Bars" 2>/dev/null | head -1); \
	    [ -n "$$wid" ] && break; sleep 0.1; \
	  done; \
	  [ -n "$$wid" ] || { echo "gamebars window did not appear" >&2; kill $$app; exit 1; }; \
	  n=0; \
	  shoot() { import -window $$wid $(BUILDDIR)/gbframes/f$$(printf %02d $$n).png; n=$$((n+1)); }; \
	  click() { xdotool mousemove --window $$wid $$1 $$2 click 1; }; \
	  for i in 1 2 3 4; do shoot; sleep 0.11; done; \
	  click 55 202; click 55 202; \
	  for i in 1 2 3 4 5; do shoot; sleep 0.11; done; \
	  click 227 202; \
	  for i in 1 2 3 4; do shoot; sleep 0.11; done; \
	  click 141 202; click 141 202; \
	  for i in 1 2 3 4 5; do shoot; sleep 0.11; done; \
	  convert -delay 11 -loop 0 $(BUILDDIR)/gbframes/f*.png -layers Optimize docs/images/gamebars.gif; \
	  kill $$app 2>/dev/null || true; \
	  echo "wrote docs/images/gamebars.gif"'

# ---- Windows cross-build and Wine test ----
#
# PGUI cross-compiles to Win64 with FPC's own backend (the win64 RTL ships in the
# fp-units-win-rtl package) and runs under Wine, so the Windows port needs no
# Windows host. SDL3.dll is fetched from the SDL release and FreeType is built
# static for Win64 with mingw; neither binary is committed. See ROADMAP.md Arc 11.
WINBUILDDIR  := $(BUILDDIR)/win
SDL3_WIN_VER ?= 3.4.12
FT_WIN_VER   ?= 2.13.3
MINGW_CC     ?= x86_64-w64-mingw32-gcc
WINFTDIR     := $(WINBUILDDIR)/ft

# A build-local Wine prefix for the test run, so the suite never touches the
# developer's own ~/.wine and starts from a known state. Exported so every wine
# command in wine-check uses it.
export WINEPREFIX := $(abspath $(WINBUILDDIR)/wineprefix)

# The mingw runtime the FreeType static lib pulls in, located through the cross
# gcc. These are deferred (`=`, not `:=`) and used only by the win build, so a
# plain `make` on a host without the cross toolchain never runs the cross gcc.
# The sed takes the dirname and keeps the cross gcc's own stderr out of the log.
MINGW_LIBDIR = $(shell $(MINGW_CC) -print-file-name=libmingwex.a 2>/dev/null | sed 's,/[^/]*$$,,')
MINGW_GCCDIR = $(shell $(MINGW_CC) -print-libgcc-file-name 2>/dev/null | sed 's,/[^/]*$$,,')

WINFPCFLAGS  := -Twin64 -Px86_64 -Mobjfpc -Sh -O2 -Fu$(SRCDIR) \
                -FU$(WINBUILDDIR) -FE$(WINBUILDDIR) -Fo$(WINBUILDDIR)
# The GUI tests also link FreeType and the mingw runtime it needs. Deferred too,
# so the cross gcc runs only when a win-gui target is actually built.
WINGUIFLAGS  = $(WINFPCFLAGS) -Fl$(WINFTDIR)/lib -Fl$(MINGW_LIBDIR) -Fl$(MINGW_GCCDIR)

# Tests that need neither the FreeType glue nor a display: the logic tests (stub
# canvas), the version and font-discovery checks, and the SDL3 binding.
WINTESTS    := version config menumode fontfind menukbd focus destroy layout scrollbar \
               slider progress textedit hscroll wm fillpoly embed browse fs smoke
# Tests that render through SDL3 and FreeType; run under Xvfb + Wine with the
# software renderer, which reads back reliably where the D3D path does not.
# finder and filedlg run here too: pgfs gained Windows drive roots and separator-
# correct path joins (ROADMAP Arc 11 M11.5), and their tests are path-neutral.
# win32 is the OS-native Win32 host test (Arc 22, W1): it renders through
# StretchDIBits and FreeType, no SDL, so it belongs with the GUI tests under Wine.
WINGUITESTS := hostwin widgets winxp controls panels dialog table tree list scroll \
               iconview editor finder filedlg win32 win32app fallbackfont

$(WINBUILDDIR):
	mkdir -p $(WINBUILDDIR)

# SDL3.dll for Win64, from the SDL release, needed to run the SDL tests under Wine.
# Retries ride out a transient network blip; CI caches the result (the wine job).
$(WINBUILDDIR)/SDL3.dll: | $(WINBUILDDIR)
	curl -fsSL --retry 3 --retry-delay 2 -o $(WINBUILDDIR)/sdl3.zip \
	  "https://github.com/libsdl-org/SDL/releases/download/release-$(SDL3_WIN_VER)/SDL3-$(SDL3_WIN_VER)-win32-x64.zip"
	cd $(WINBUILDDIR) && unzip -o sdl3.zip SDL3.dll && rm -f sdl3.zip

# FreeType built static for Win64 with mingw, minimal (no zlib, png, or harfbuzz),
# so the font glue links the same {$LINKLIB freetype} as the native build.
# Savannah is upstream but flaky, so retry and then fall back to the SourceForge
# mirror; a transient outage no longer fails the build. CI caches the built lib
# (see the wine job), so this download and compile run only on a version bump.
$(WINFTDIR)/lib/libfreetype.a: | $(WINBUILDDIR)
	curl -fsSL --retry 3 --retry-delay 2 --retry-all-errors \
	  -o $(WINBUILDDIR)/ft.tar.xz \
	  "https://download.savannah.gnu.org/releases/freetype/freetype-$(FT_WIN_VER).tar.xz" \
	|| curl -fsSL --retry 3 --retry-delay 2 --retry-all-errors \
	  -o $(WINBUILDDIR)/ft.tar.xz \
	  "https://downloads.sourceforge.net/project/freetype/freetype2/$(FT_WIN_VER)/freetype-$(FT_WIN_VER).tar.xz"
	rm -rf $(WINBUILDDIR)/ft-src && mkdir -p $(WINBUILDDIR)/ft-src
	tar xf $(WINBUILDDIR)/ft.tar.xz -C $(WINBUILDDIR)/ft-src --strip-components=1
	cd $(WINBUILDDIR)/ft-src && ./configure --host=x86_64-w64-mingw32 \
	  --prefix=$(abspath $(WINFTDIR)) --enable-static --disable-shared \
	  --without-zlib --without-bzip2 --without-png --without-harfbuzz \
	  --without-brotli >/dev/null
	$(MAKE) -C $(WINBUILDDIR)/ft-src >/dev/null
	$(MAKE) -C $(WINBUILDDIR)/ft-src install >/dev/null

# The FreeType glue compiled for Win64, the Windows counterpart of pgfont_ft.o.
$(WINBUILDDIR)/pgfont_ft.o: $(CSRCDIR)/pgfont_ft.c $(CSRCDIR)/pgfont.h \
                            $(FALLBACK_HDR) \
                            $(WINFTDIR)/lib/libfreetype.a | $(WINBUILDDIR)
	$(MINGW_CC) -c -O2 -Wall -I$(CSRCDIR) -Iassets/fonts \
	    -I$(WINFTDIR)/include/freetype2 -o $@ $<

# The vector-icon glue compiled for Win64, the Windows counterpart of pgvec_art.o.
# Every GUI unit now pulls in pgvec (through pgtheme), so both the logic and the
# GUI win builds link it.
$(WINBUILDDIR)/pgvec_art.o: $(CSRCDIR)/pgvec_art.c $(CSRCDIR)/pgvec.h $(XVH) | $(WINBUILDDIR)
	$(MINGW_CC) -c -O2 -Wall -I$(CSRCDIR) -Iassets/icons -o $@ $<

win-build: $(SRCDIR)/pgversion.inc $(WINBUILDDIR)/pgvec_art.o | $(WINBUILDDIR)
	@for t in $(WINTESTS); do \
	  echo "  FPC(win64) $$t"; \
	  out=$$($(FPC) $(WINFPCFLAGS) tests/$$t.pas 2>&1) \
	    || { echo "$$out"; exit 1; }; \
	done

win-gui-build: $(WINBUILDDIR)/pgfont_ft.o $(WINBUILDDIR)/pgvec_art.o | $(WINBUILDDIR)
	@for t in $(WINGUITESTS); do \
	  echo "  FPC(win64,gui) $$t"; \
	  out=$$($(FPC) $(WINGUIFLAGS) tests/$$t.pas 2>&1) \
	    || { echo "$$out"; exit 1; }; \
	done

# Cross-build everything and run it under Wine: the logic tests and the SDL3
# binding as console programs, then the GUI tests rendering one frame each under
# Xvfb with the software renderer. Needs wine64, the win64 RTL, mingw, and Xvfb.
# Run the whole Wine phase inside one Xvfb display. wineboot initialises the
# prefix with the display already present, so Wine's desktop and window station
# bind to it and every later window creation targets the same display. Giving
# each GUI test its own short-lived display instead left some Wine builds unable
# to create a window ("Invalid window handle" under Wine 10). The logic tests
# need no display but running them here too is harmless.
wine-check: win-build win-gui-build $(WINBUILDDIR)/SDL3.dll
	$(XVFB) sh -ec '\
	  WINEDEBUG=-all wine64 wineboot --init >/dev/null 2>&1 || true; \
	  echo "== wine version =="; \
	  WINEDEBUG=-all wine64 $(WINBUILDDIR)/version.exe $(PGUI_VERSION); \
	  for t in config menumode fontfind menukbd focus destroy layout scrollbar slider progress textedit hscroll wm fillpoly embed browse fs smoke; do \
	    echo "== wine $$t =="; \
	    WINEDEBUG=-all wine64 $(WINBUILDDIR)/$$t.exe || exit 1; \
	  done; \
	  for t in $(WINGUITESTS); do \
	    echo "== wine(gui) $$t =="; \
	    env SDL_RENDER_DRIVER=software WINEDEBUG=-all \
	      wine64 $(WINBUILDDIR)/$$t.exe --shot || exit 1; \
	  done; \
	  echo "== wine(gui) win32 (scale 2) =="; \
	  env PGUI_SCALE=2 SDL_RENDER_DRIVER=software WINEDEBUG=-all \
	    wine64 $(WINBUILDDIR)/win32.exe --shot || exit 1'

# The binding smoke test needs no display. The others need one; run them under a
# virtual framebuffer so they work headless. hostwin --shot draws one frame and
# exits instead of running its event loop.
check: version smoke config menumode macmenu cocoa cocoaapp macapp x11 x11app win32 win32app fontfind fallbackfont menukbd focus destroy layout scrollbar slider progress textedit rendertext sdlimage hostwin menubar widgets winxp panels scroll textfield textarea controls list combo tabs split dialog iconcell table tree fs icons iconview finder filedlg editor hscroll wm fillpoly vecicon embed menunative fontstb memcanvas fontrole image imageload sprite gamescreen hidpi drawlist glimage vkimage input browse findbar items popup app menuapp examples
	$(BUILDDIR)/version $(PGUI_VERSION)
	$(BUILDDIR)/smoke
	$(BUILDDIR)/config
	$(BUILDDIR)/menumode
	@$(BUILDDIR)/macmenu; s=$$?; if [ $$s -eq 77 ]; then echo "macmenu: skipped (macOS only)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@env SDL_MAC_BACKGROUND_APP=1 $(BUILDDIR)/cocoa --shot; s=$$?; if [ $$s -eq 77 ]; then echo "cocoa: skipped (macOS only)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@env PGUI_SCALE=2 SDL_MAC_BACKGROUND_APP=1 $(BUILDDIR)/cocoa --shot; s=$$?; if [ $$s -eq 77 ]; then echo "cocoa (scale 2): skipped"; elif [ $$s -ne 0 ]; then echo "cocoa (scale 2) FAILED"; exit $$s; fi
	@env SDL_MAC_BACKGROUND_APP=1 $(BUILDDIR)/cocoaapp --shot; s=$$?; if [ $$s -eq 77 ]; then echo "cocoaapp: skipped (macOS only)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(XVFB) $(BUILDDIR)/x11 --shot; s=$$?; if [ $$s -eq 77 ]; then echo "x11: skipped (Linux only)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(XVFB) env PGUI_SCALE=2 $(BUILDDIR)/x11 --shot; s=$$?; if [ $$s -eq 77 ]; then echo "x11 (scale 2): skipped"; elif [ $$s -ne 0 ]; then echo "x11 (scale 2) FAILED"; exit $$s; fi
	@$(XVFB) $(BUILDDIR)/x11app --shot; s=$$?; if [ $$s -eq 77 ]; then echo "x11app: skipped (Linux only)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(BUILDDIR)/win32 --shot; s=$$?; if [ $$s -eq 77 ]; then echo "win32: skipped (run under wine-check)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(BUILDDIR)/win32app --shot; s=$$?; if [ $$s -eq 77 ]; then echo "win32app: skipped (run under wine-check)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	$(BUILDDIR)/fontfind
	$(BUILDDIR)/fallbackfont
	$(BUILDDIR)/menukbd
	$(BUILDDIR)/focus
	$(BUILDDIR)/destroy
	$(BUILDDIR)/layout
	$(BUILDDIR)/scrollbar
	$(BUILDDIR)/slider
	$(BUILDDIR)/progress
	$(BUILDDIR)/textedit
	$(BUILDDIR)/textfield
	$(BUILDDIR)/textarea
	$(BUILDDIR)/controls
	$(BUILDDIR)/list
	$(BUILDDIR)/combo
	$(BUILDDIR)/tabs
	$(BUILDDIR)/split
	$(BUILDDIR)/dialog
	$(BUILDDIR)/iconcell
	$(BUILDDIR)/table
	$(BUILDDIR)/tree
	$(BUILDDIR)/fs
	$(BUILDDIR)/icons
	$(BUILDDIR)/iconview
	$(BUILDDIR)/finder
	$(BUILDDIR)/filedlg
	$(BUILDDIR)/editor
	$(BUILDDIR)/hscroll
	$(BUILDDIR)/wm
	$(BUILDDIR)/fillpoly
	$(BUILDDIR)/vecicon
	$(BUILDDIR)/embed
	$(BUILDDIR)/menunative
	$(BUILDDIR)/browse
	@$(BUILDDIR)/fontstb; s=$$?; if [ $$s -eq 77 ]; then echo "fontstb: skipped (no font)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(BUILDDIR)/memcanvas; s=$$?; if [ $$s -eq 77 ]; then echo "memcanvas: skipped (no font)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(BUILDDIR)/fontrole; s=$$?; if [ $$s -eq 77 ]; then echo "fontrole: skipped (no font)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	$(BUILDDIR)/image
	@$(BUILDDIR)/imageload; s=$$?; if [ $$s -eq 77 ]; then echo "imageload: skipped (no fixture)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(BUILDDIR)/sprite; s=$$?; if [ $$s -eq 77 ]; then echo "sprite: skipped (no sprite set)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(BUILDDIR)/gamescreen; s=$$?; if [ $$s -eq 77 ]; then echo "gamescreen: skipped (no sprite set or font)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(BUILDDIR)/hidpi; s=$$?; if [ $$s -eq 77 ]; then echo "hidpi: skipped (no font)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	$(BUILDDIR)/drawlistatlas
	$(BUILDDIR)/input
	$(BUILDDIR)/findbar
	$(BUILDDIR)/items
	$(BUILDDIR)/popup
	$(XVFB) $(BUILDDIR)/rendertext
	@$(XVFB) $(BUILDDIR)/sdlimage; s=$$?; if [ $$s -eq 77 ]; then echo "sdlimage: skipped (no SDL)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(XVFB) env LIBGL_ALWAYS_SOFTWARE=1 $(BUILDDIR)/glimage; s=$$?; if [ $$s -eq 77 ]; then echo "glimage: skipped (no GL)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@if [ -n "$(LVP_ICD)" ]; then icd="VK_ICD_FILENAMES=$(LVP_ICD)"; else icd=""; fi; \
	    env $$icd $(BUILDDIR)/vkimage; s=$$?; if [ $$s -eq 77 ]; then echo "vkimage: skipped (no Vulkan)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	$(XVFB) $(BUILDDIR)/hostwin --shot
	$(XVFB) $(BUILDDIR)/menubar frame --shot
	$(XVFB) $(BUILDDIR)/menubar top --shot
	$(XVFB) $(BUILDDIR)/widgets --shot
	$(XVFB) $(BUILDDIR)/winxp --shot
	$(XVFB) $(BUILDDIR)/panels --shot
	$(XVFB) $(BUILDDIR)/scroll --shot
	$(XVFB) $(BUILDDIR)/textfield --shot
	$(XVFB) $(BUILDDIR)/textarea --shot
	$(XVFB) $(BUILDDIR)/controls --shot
	$(XVFB) $(BUILDDIR)/list --shot
	$(XVFB) $(BUILDDIR)/combo --shot
	$(XVFB) $(BUILDDIR)/tabs --shot
	$(XVFB) $(BUILDDIR)/split --shot
	$(XVFB) $(BUILDDIR)/dialog --shot
	$(XVFB) $(BUILDDIR)/iconcell --shot
	$(XVFB) $(BUILDDIR)/table --shot
	$(XVFB) $(BUILDDIR)/tree --shot
	$(XVFB) $(BUILDDIR)/icons --shot
	$(XVFB) $(BUILDDIR)/iconview --shot
	$(XVFB) $(BUILDDIR)/finder --shot
	$(XVFB) $(BUILDDIR)/filedlg --shot
	$(XVFB) $(BUILDDIR)/editor --shot
	$(XVFB) $(BUILDDIR)/findbar --shot
	$(XVFB) $(BUILDDIR)/items --shot
	$(XVFB) $(BUILDDIR)/popup --shot
	$(XVFB) $(BUILDDIR)/app --shot
	$(XVFB) $(BUILDDIR)/menuapp frame --shot
	$(XVFB) $(BUILDDIR)/menuapp top --shot
	$(XVFB) $(BUILDDIR)/gallery frame --shot
	$(XVFB) $(BUILDDIR)/gallery top --shot
	$(XVFB) $(BUILDDIR)/gamebars --shot
	$(XVFB) $(BUILDDIR)/fonts --shot
	$(XVFB) $(BUILDDIR)/embedded --shot
	@$(BUILDDIR)/enginedemo --shot; s=$$?; if [ $$s -eq 77 ]; then echo "enginedemo: skipped (no font)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@$(XVFB) env LIBGL_ALWAYS_SOFTWARE=1 $(BUILDDIR)/enginegl --shot; s=$$?; if [ $$s -eq 77 ]; then echo "enginegl: skipped (no GL or no font)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	@if [ -n "$(LVP_ICD)" ]; then icd="VK_ICD_FILENAMES=$(LVP_ICD)"; else icd=""; fi; \
	    env $$icd $(BUILDDIR)/enginevk; s=$$?; if [ $$s -eq 77 ]; then echo "enginevk: skipped (no Vulkan or no font)"; elif [ $$s -ne 0 ]; then exit $$s; fi
	$(XVFB) $(BUILDDIR)/inventory --shot
	$(XVFB) $(BUILDDIR)/vecicons --shot

$(BUILDDIR):
	mkdir -p $(BUILDDIR)

# ---- install ----
#
# PGUI installs as source units, since an FPC .ppu is tied to one compiler
# version. A consumer compiles the units into its own build with the flags that
# pgui-flags prints: the unit path, the prebuilt C glue object, and the SDL
# library path and rpath (resolved from pkg-config when pgui-flags runs). The
# C glue links FreeType through a {$LINKLIB} in the units, so no flag is needed
# for it. See "Consuming PGUI" in DESIGN.md.
install: $(BUILDDIR)/pgfont_ft.o $(BUILDDIR)/pgfont_stb.o $(SRCDIR)/pgversion.inc
	$(INSTALL) -d $(DESTDIR)$(DATADIR)/src $(DESTDIR)$(DATADIR)/csrc \
	    $(DESTDIR)$(DATADIR)/assets/fonts $(DESTDIR)$(LIBDIR) $(DESTDIR)$(BINDIR) \
	    $(DESTDIR)$(MANDIR)/man3
	$(INSTALL) -m 644 $(SRCDIR)/*.pas $(DESTDIR)$(DATADIR)/src/
	$(INSTALL) -m 644 $(SRCDIR)/pgversion.inc $(DESTDIR)$(DATADIR)/src/
	$(INSTALL) -m 644 $(CSRCDIR)/* $(DESTDIR)$(DATADIR)/csrc/
	$(INSTALL) -m 644 assets/fonts/* $(DESTDIR)$(DATADIR)/assets/fonts/
	$(INSTALL) -m 644 $(BUILDDIR)/pgfont_ft.o $(BUILDDIR)/pgfont_stb.o $(DESTDIR)$(LIBDIR)/
	$(INSTALL) -m 644 docs/pgui.3 $(DESTDIR)$(MANDIR)/man3/
	@printf '%s\n' \
	    '#!/bin/sh' \
	    '# Print the FPC flags to build a program against installed PGUI.' \
	    'prefix=$(PREFIX)' \
	    'libdir=$$(pkg-config --variable=libdir sdl3 2>/dev/null)' \
	    'flags="-Fu$$prefix/share/pgui/src -Fo$$prefix/lib/pgui"' \
	    'if [ -n "$$libdir" ]; then' \
	    '  flags="$$flags -Fl$$libdir -k-rpath -k$$libdir"' \
	    'fi' \
	    'printf "%s\\n" "$$flags"' \
	    > $(DESTDIR)$(BINDIR)/pgui-flags
	chmod 755 $(DESTDIR)$(BINDIR)/pgui-flags
	@echo "installed PGUI to $(DESTDIR)$(PREFIX); build with: fpc \$$(pgui-flags) app.pas"

uninstall:
	@test -n "$(DATADIR)" && test -n "$(LIBDIR)" || \
	    { echo "uninstall: DATADIR or LIBDIR is empty, refusing" >&2; exit 1; }
	rm -f $(DESTDIR)$(DATADIR)/src/*.pas $(DESTDIR)$(DATADIR)/src/pgversion.inc
	rm -f $(DESTDIR)$(DATADIR)/csrc/*
	rm -f $(DESTDIR)$(DATADIR)/assets/fonts/*
	rm -f $(DESTDIR)$(LIBDIR)/pgfont_ft.o $(DESTDIR)$(LIBDIR)/pgfont_stb.o
	rm -f $(DESTDIR)$(BINDIR)/pgui-flags
	rm -f $(DESTDIR)$(MANDIR)/man3/pgui.3
	-rmdir $(DESTDIR)$(DATADIR)/src $(DESTDIR)$(DATADIR)/csrc \
	       $(DESTDIR)$(DATADIR)/assets/fonts $(DESTDIR)$(DATADIR)/assets \
	       $(DESTDIR)$(DATADIR) $(DESTDIR)$(LIBDIR) 2>/dev/null; true

# The executables carry no extension, so list them from the sources that build
# them rather than globbing a bare directory; everything else goes by extension.
CLEAN_BINS    := $(patsubst tests/%.pas,$(BUILDDIR)/%,$(wildcard tests/*.pas)) \
                 $(EXAMPLES:%=$(BUILDDIR)/%) $(BUILDDIR)/svg2xvh
# Scratch files the config and menumode tests write at run time.
CLEAN_SCRATCH := $(BUILDDIR)/test-config $(BUILDDIR)/test-menumode

# clean removes only what the host build creates, file by file, and rmdir's the
# directories, rather than a recursive delete that an empty variable could aim at
# the wrong place. The leading guard refuses to run if BUILDDIR expanded to
# nothing. The final rmdir is best-effort: a leftover stray file (the cross tree
# under $(BUILDDIR)/win, say) keeps the directory, which surfaces it instead of
# deleting it blindly. clean leaves the cross tree alone; use win-clean for that.
clean:
	@test -n "$(BUILDDIR)" || \
	    { echo "clean: BUILDDIR is empty, refusing" >&2; exit 1; }
	rm -f $(CLEAN_BINS) $(CLEAN_SCRATCH)
	rm -f $(BUILDDIR)/*.o $(BUILDDIR)/*.ppu $(BUILDDIR)/*.res
	rm -f $(BUILDDIR)/*.bmp $(BUILDDIR)/*.ppm
	rm -f $(BUILDDIR)/gbframes/*.png
	-rmdir $(BUILDDIR)/gbframes 2>/dev/null; true
	rm -rf $(BUILDDIR)/lite
	-rmdir $(BUILDDIR) 2>/dev/null; true

# win-clean drops the Windows cross-build tree: the downloaded SDL3 and FreeType,
# the build-local wine prefix, and the compiled .exe/.o. It is separate from
# clean, since that tree is expensive to rebuild (it re-downloads SDL3 and
# FreeType). Those are deep external trees, so it deletes the files then prunes
# the emptied directories bottom-up, again without a recursive rm. It is a no-op
# when the tree was never built.
win-clean:
	@test -n "$(WINBUILDDIR)" || exit 0; \
	[ -d "$(WINBUILDDIR)" ] || exit 0; \
	find $(WINBUILDDIR) -type f -delete; \
	find $(WINBUILDDIR) -depth -type d -empty -delete
