# PGUI - Pascal GUI

## Principles

- Loosely follows the structure of LCL (Lazarus Component Library), but not completely compatible or a drop-in replacement.

- Follows the minimalism of a classic Macintosh-style GUI, with some quality-of-life improvements. Such as assuming a 3-button mouse with scroll wheel. Key caveat is menu bar can be either top-line like on a Mac, or in the window frame like most other GUIs. This is a start-up time option for the meta-windowmanager.

- Configurable settings from a built-in gitconfig style parser.

- designed to either be installed on a system globally or as a user (.local PREFIX) or vendored into a project.

- Unlike the game-embedded GUIs it draws on, this is intended to be a top-level shell window. A native GUI rather than simply embedded into a game. This means multiple windows are in scope.
