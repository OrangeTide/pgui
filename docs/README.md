# PGUI documentation

The documentation for PGUI, a native retained-mode GUI toolkit for Free Pascal in
a classic Macintosh System 7 style.

Start here:

- [Tutorial](tutorial.md) - a walk-through from a first window to writing your own
  widgets: windows and simple widgets, the box layout, events, menus, dialogs,
  multiple windows, the composites, and custom and composite widgets.
- [API reference](reference.md) - the units, classes, methods, and events, unit by
  unit.
- [Embedding guide](embedding.md) - driving PGUI from a game engine: the canvas
  contract, buffer-upload and draw-through-GL, the input feed, and the per-frame
  flow, with no SDL on that path.
- [Man page](pgui.3) - `pgui(3)`, installed with the library. Read it with
  `man 3 pgui` after `make install`, or `man ./docs/pgui.3` from the tree.

Also in the repository:

- [README](../README.md) - the project overview, build instructions, and the
  install and consume story.
- [DESIGN.md](../DESIGN.md) - the architecture: the seams, the layout model, and
  why the pieces are shaped the way they are.
- [examples/](../examples/) - runnable programs, from `hello` to the three graded
  examples the tutorial draws its snippets from.

The screenshots the README and tutorial embed live in [images/](images/).
