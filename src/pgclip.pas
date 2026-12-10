{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgclip;

{** The clipboard seam.

  A text widget copies and pastes through here, so the widget tree names no
  window system for the clipboard any more than it does for drawing. The host
  wires the two hooks at start-up (the native backend points them at the SDL
  clipboard); until then ClipGet returns an empty string and ClipSet does
  nothing, so a headless test needs no backend. }

{$mode objfpc}{$H+}

interface

type
  TPgClipGet = function: String;
  TPgClipSet = procedure(const s: String);

var
  { the host sets these; leave them nil for no clipboard. }
  PgClipGetHook: TPgClipGet = nil;
  PgClipSetHook: TPgClipSet = nil;

{** the clipboard text, or an empty string when no hook is set. }
function ClipGet: String;
{** put text on the clipboard, or do nothing when no hook is set. }
procedure ClipSet(const s: String);

implementation

function ClipGet: String;
begin
  if Assigned(PgClipGetHook) then ClipGet := PgClipGetHook()
  else ClipGet := '';
end;

procedure ClipSet(const s: String);
begin
  if Assigned(PgClipSetHook) then PgClipSetHook(s);
end;

end.
