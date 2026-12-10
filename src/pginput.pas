{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pginput;

{** Feeding input to PGUI from any engine.

  A backend hands PGUI events as TPgEvent records (pghost). The native SDL
  backend fills them in itself, but a game driving the embedded host feeds its
  own input, and its keysyms are the engine's, not PGUI's. PGUI names keys by
  USB HID usage id (pghost promises a handful; this unit names more). Two
  mappers turn an engine's key into that id:

    PgKeyFromChar   an ASCII character (for an engine that reports characters)
    PgKeyFromGlfw   a GLFW / raylib key code (they share one numbering)

  and a set of constructors build the events themselves, so a caller feeds input
  without filling record fields by hand:

    PgMouseDownEv, PgMouseUpEv, PgMoveEv, PgWheelEv,
    PgKeyDownEv, PgKeyUpEv, PgTextEv, PgQuitEv

  Text and clipboard contracts. A key press that should type a character is two
  events: a peKeyDown (for shortcuts and editing keys) and a peTextInput whose
  Text holds the character(s). An engine sends the peKeyDown from its key
  callback and the peTextInput from its character callback; sending only the key
  down types nothing. The clipboard is the pgclip seam: set PgClipGetHook and
  PgClipSetHook to bridge the engine's OS clipboard, and copy and paste work. }

{$mode objfpc}{$H+}

interface

uses
  pghost;

const
  { more USB HID usage ids, past the few pghost promises. Letters and digits are
    computed by the mappers, not named here. }
  PgKeyBackspace = 42;
  PgKeySpace     = 44;
  PgKeyInsert    = 73;
  PgKeyHome      = 74;
  PgKeyPageUp    = 75;
  PgKeyDelete    = 76;   { forward delete }
  PgKeyEnd       = 77;
  PgKeyPageDown  = 78;
  PgKeyF1        = 58;
  PgKeyF2        = 59;
  PgKeyF3        = 60;
  PgKeyF4        = 61;
  PgKeyF5        = 62;
  PgKeyF6        = 63;
  PgKeyF7        = 64;
  PgKeyF8        = 65;
  PgKeyF9        = 66;
  PgKeyF11       = 68;
  PgKeyF12       = 69;

{** map an ASCII character to its HID usage id, or 0 when none fits. Letters map
  case-insensitively; the common control characters map to their keys. }
function PgKeyFromChar(c: Char): LongInt;

{** map a GLFW key code (raylib uses the same values) to its HID usage id, or 0
  when none fits. GLFW spells printable keys as their uppercase ASCII and names
  the rest from 256 up. }
function PgKeyFromGlfw(key: LongInt): LongInt;

function PgMouseDownEv(x, y, button: LongInt): TPgEvent;
function PgMouseUpEv(x, y, button: LongInt): TPgEvent;
function PgMoveEv(x, y: LongInt): TPgEvent;
function PgWheelEv(x, y, delta: LongInt): TPgEvent;
function PgKeyDownEv(hidKey: LongInt; shift, ctrl: Boolean): TPgEvent;
function PgKeyUpEv(hidKey: LongInt; shift, ctrl: Boolean): TPgEvent;
function PgTextEv(const s: String): TPgEvent;
function PgQuitEv: TPgEvent;

implementation

function PgKeyFromChar(c: Char): LongInt;
begin
  case c of
    'a'..'z': PgKeyFromChar := 4 + (Ord(c) - Ord('a'));
    'A'..'Z': PgKeyFromChar := 4 + (Ord(c) - Ord('A'));
    '1'..'9': PgKeyFromChar := 30 + (Ord(c) - Ord('1'));
    '0':  PgKeyFromChar := 39;
    ' ':  PgKeyFromChar := PgKeySpace;
    #13:  PgKeyFromChar := PgKeyReturn;
    #27:  PgKeyFromChar := PgKeyEscape;
    #8:   PgKeyFromChar := PgKeyBackspace;
    #9:   PgKeyFromChar := PgKeyTab;
    #127: PgKeyFromChar := PgKeyDelete;
  else
    PgKeyFromChar := 0;
  end;
end;

{ GLFW / raylib named key codes, enough to cover the editing and navigation
  keys the widgets use. }
const
  GLFW_SPACE     = 32;
  GLFW_0         = 48;
  GLFW_9         = 57;
  GLFW_A         = 65;
  GLFW_Z         = 90;
  GLFW_ESCAPE    = 256;
  GLFW_ENTER     = 257;
  GLFW_TAB       = 258;
  GLFW_BACKSPACE = 259;
  GLFW_INSERT    = 260;
  GLFW_DELETE    = 261;
  GLFW_RIGHT     = 262;
  GLFW_LEFT      = 263;
  GLFW_DOWN      = 264;
  GLFW_UP        = 265;
  GLFW_PAGE_UP   = 266;
  GLFW_PAGE_DOWN = 267;
  GLFW_HOME      = 268;
  GLFW_END       = 269;
  GLFW_F1        = 290;
  GLFW_F12       = 301;

function PgKeyFromGlfw(key: LongInt): LongInt;
begin
  if (key >= GLFW_A) and (key <= GLFW_Z) then
    exit(4 + (key - GLFW_A));
  if (key >= GLFW_0) and (key <= GLFW_9) then begin
    if key = GLFW_0 then exit(39);
    exit(30 + (key - (GLFW_0 + 1)));
  end;
  if (key >= GLFW_F1) and (key <= GLFW_F12) then
    exit(PgKeyF1 + (key - GLFW_F1));
  case key of
    GLFW_SPACE:     PgKeyFromGlfw := PgKeySpace;
    GLFW_ESCAPE:    PgKeyFromGlfw := PgKeyEscape;
    GLFW_ENTER:     PgKeyFromGlfw := PgKeyReturn;
    GLFW_TAB:       PgKeyFromGlfw := PgKeyTab;
    GLFW_BACKSPACE: PgKeyFromGlfw := PgKeyBackspace;
    GLFW_INSERT:    PgKeyFromGlfw := PgKeyInsert;
    GLFW_DELETE:    PgKeyFromGlfw := PgKeyDelete;
    GLFW_RIGHT:     PgKeyFromGlfw := PgKeyRight;
    GLFW_LEFT:      PgKeyFromGlfw := PgKeyLeft;
    GLFW_DOWN:      PgKeyFromGlfw := PgKeyDown;
    GLFW_UP:        PgKeyFromGlfw := PgKeyUp;
    GLFW_PAGE_UP:   PgKeyFromGlfw := PgKeyPageUp;
    GLFW_PAGE_DOWN: PgKeyFromGlfw := PgKeyPageDown;
    GLFW_HOME:      PgKeyFromGlfw := PgKeyHome;
    GLFW_END:       PgKeyFromGlfw := PgKeyEnd;
  else
    PgKeyFromGlfw := 0;
  end;
end;

function PgMouseDownEv(x, y, button: LongInt): TPgEvent;
begin
  PgMouseDownEv := Default(TPgEvent);
  PgMouseDownEv.Kind := peMouseDown;
  PgMouseDownEv.X := x;
  PgMouseDownEv.Y := y;
  PgMouseDownEv.Button := button;
end;

function PgMouseUpEv(x, y, button: LongInt): TPgEvent;
begin
  PgMouseUpEv := Default(TPgEvent);
  PgMouseUpEv.Kind := peMouseUp;
  PgMouseUpEv.X := x;
  PgMouseUpEv.Y := y;
  PgMouseUpEv.Button := button;
end;

function PgMoveEv(x, y: LongInt): TPgEvent;
begin
  PgMoveEv := Default(TPgEvent);
  PgMoveEv.Kind := peMouseMove;
  PgMoveEv.X := x;
  PgMoveEv.Y := y;
end;

function PgWheelEv(x, y, delta: LongInt): TPgEvent;
begin
  PgWheelEv := Default(TPgEvent);
  PgWheelEv.Kind := peMouseWheel;
  PgWheelEv.X := x;
  PgWheelEv.Y := y;
  PgWheelEv.Wheel := delta;
end;

function PgKeyDownEv(hidKey: LongInt; shift, ctrl: Boolean): TPgEvent;
begin
  PgKeyDownEv := Default(TPgEvent);
  PgKeyDownEv.Kind := peKeyDown;
  PgKeyDownEv.Key := hidKey;
  PgKeyDownEv.Shift := shift;
  PgKeyDownEv.Ctrl := ctrl;
end;

function PgKeyUpEv(hidKey: LongInt; shift, ctrl: Boolean): TPgEvent;
begin
  PgKeyUpEv := Default(TPgEvent);
  PgKeyUpEv.Kind := peKeyUp;
  PgKeyUpEv.Key := hidKey;
  PgKeyUpEv.Shift := shift;
  PgKeyUpEv.Ctrl := ctrl;
end;

function PgTextEv(const s: String): TPgEvent;
begin
  PgTextEv := Default(TPgEvent);
  PgTextEv.Kind := peTextInput;
  PgTextEv.Text := s;
end;

function PgQuitEv: TPgEvent;
begin
  PgQuitEv := Default(TPgEvent);
  PgQuitEv.Kind := peQuit;
end;

end.
