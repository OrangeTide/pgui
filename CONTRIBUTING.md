# Contributing to PGUI

Thanks for looking at PGUI. This page covers how to build it, the conventions the
code and commits follow, and the few rules that are enforced automatically so you
do not trip over them.

## Building and testing

PGUI needs Free Pascal (FPC 3.2.2 or newer), SDL3 with development headers, and
FreeType2 with development headers. The test suite also needs `Xvfb` and a system
font.

```
make            # build the toolkit and every test and example
make check      # build, then run the whole test suite
```

`make check` must pass before you send a change. It builds every test and example,
runs the logic tests, and renders the rest headless under `Xvfb`. A change that
touches a widget should come with a test under `tests/`, following the pattern of
the ones already there (a headless `--shot` render, or a stub-canvas logic check).

The CI workflow runs the same `make check` on every push and pull request, so a red
build there means the same thing it means locally.

## Source conventions

- **File header.** Every source file starts with the SPDX line and nothing more:

  ```
  { SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
  ```

  Do not add a copyright notice, a license block, an author line, or any other
  attribution header. The SPDX line is the whole header.

- **Pascal.** `{$mode objfpc}{$H+}`, two-space indentation, no tabs. Types take a
  `T` prefix, private fields an `F` prefix. Follow the style of the existing units.

- **C.** The FreeType glue in `csrc/` uses four-space indentation.

- **Punctuation.** Use ASCII punctuation in source, comments, and documentation.
  No Unicode em dash or en dash; use a comma, a colon, or two sentences. Unicode is
  fine only where it is program data.

- **No machine paths.** Do not put a path from your own machine (a home directory,
  a username) anywhere that ships: source, comments, documentation, a committed
  screenshot, or a commit message. A clone carries all of it.

## Commit messages

Run `make hooks` once after cloning. It points git at the tracked `hooks/`
directory, so the `commit-msg` check runs on every commit.

The commit history follows the usual git conventions, and that `commit-msg`
check enforces the first two:

1. The subject line is at most 50 characters and does not end with a period.
   Write it in the imperative: "Add the slider widget", not "Added" or "Adds".
2. If a body follows, it is separated from the subject by a blank line and wraps
   at 72 characters.
3. The body explains why, not just what. The diff already shows what changed.

Do not put a copyright notice, a license line, or an AI or tool attribution tag in
a commit message.

## Design

Before a larger change, read [DESIGN.md](DESIGN.md). PGUI is built behind seams:
the window host, the theme, and the font backend are each an interface the widgets
do not reach around. A change that respects the seams is far easier to land than
one that couples the widgets to SDL or to a particular look.

## Releasing

The version lives in one place, the `VERSION` file. The build refines it with
the git tag: a tagged clean tree reports the bare number, any other tree gets a
`-dev-g<sha>` suffix. A program reads its version through `PGUIVersion` in the
`pgversion` unit, and `make show-version` prints the resolved string.

To cut a release:

1. Bump the number in the `VERSION` file.
2. Update the version in `docs/pgui.3` (the `.TH` line) and `README.md`, and move
   the CHANGELOG entries from Unreleased under the new version with the date.
3. Commit, then tag that commit `v<version>`.
4. Run `make release-check`. It fails unless the tag is at HEAD, the tree is
   clean, and the docs mention the version, so it catches a forgotten step.

## License of contributions

PGUI is released under `0BSD OR CC0-1.0 OR Unlicense`, a choice that places it as
close to the public domain as the common licenses reach. By contributing you agree
your contribution is released under those same terms.
