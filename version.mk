# SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense

# version.mk -- the single source of truth for the PGUI version.
#
# Bump PGUI_VERSION, commit, then tag that commit v$(PGUI_VERSION). The build
# refines this with the git tag (see VERSION in the Makefile): a tagged clean
# tree reports just this number, any other tree gets a -dev suffix with the
# commit, and a tree with no git at all falls back to this number alone.
PGUI_VERSION := 0.1.0
