{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program scrollbar;

{** The scrollbar logic test. Checks the range and clamp model, that an arrow
  click steps by a line, a track click pages, a thumb drag tracks the pointer,
  the wheel steps, a code-set Position does not fire the callback, and a bar
  whose content fits does not scroll. The geometry needs the theme's scrollbar
  size but no canvas, so this runs with no display. Exits non-zero on a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pgui;

var
  theme:    TTheme;
  sb:       TScrollBar;
  fires:    LongInt = 0;
  failures: LongInt = 0;

procedure OnScroll(sender: TWidget);
begin
  Inc(fires);
end;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then
    WriteLn('ok   ', label_)
  else begin
    WriteLn('FAIL ', label_);
    Inc(failures);
  end;
end;

function MouseEv(kind: TUIEventKind; x, y, button, wheel: LongInt): TUIEvent;
var
  e: TUIEvent;
begin
  e.Kind := kind;
  e.Pos := Pt(x, y);
  e.Button := button;
  e.Key := 0;
  e.Wheel := wheel;
  e.Text := '';
  e.Shift := False;
  e.Ctrl := False;
  e.Handled := False;
  MouseEv := e;
end;

procedure Press(x, y: LongInt);
var e: TUIEvent;
begin e := MouseEv(uiMouseDown, x, y, 0, 0); sb.OnMouseDown(e); end;

procedure MoveTo(x, y: LongInt);
var e: TUIEvent;
begin e := MouseEv(uiMouseMove, x, y, 0, 0); sb.OnMouseMove(e); end;

procedure Release(x, y: LongInt);
var e: TUIEvent;
begin e := MouseEv(uiMouseUp, x, y, 0, 0); sb.OnMouseUp(e); end;

procedure Wheel(n: LongInt);
var e: TUIEvent;
begin e := MouseEv(uiMouseWheel, 8, 100, 0, n); sb.OnMouseWheel(e); end;

procedure Fresh(orient: TScrollOrient; total, page: LongInt);
begin
  if sb <> nil then sb.Free;
  sb := TScrollBar.Create(nil, orient, theme);
  sb.OnScroll := @OnScroll;
  if orient = soVert then sb.SetBounds(0, 0, 16, 216)
                     else sb.SetBounds(0, 0, 216, 16);
  sb.SetRange(total, page);
  fires := 0;
end;

begin
  theme := TSystem7Theme.Create;
  sb := nil;

  { ---- range and clamp ---- }
  Fresh(soVert, 1000, 200);
  Check(sb.MaxPos = 800, 'range: MaxPos is total minus page');
  sb.Position := 900;
  Check(sb.Position = 800, 'clamp: Position pinned to MaxPos');
  sb.Position := -5;
  Check(sb.Position = 0, 'clamp: Position floored at zero');
  Check(fires = 0, 'code-set Position does not fire OnScroll');

  { ---- arrow steps ---- }
  Fresh(soVert, 1000, 200);
  sb.Position := 100;         { programmatic, no fire }
  Press(8, 8);                { top arrow box, y in [0,16) }
  Check(sb.Position = 84, 'top arrow steps back one line (16)');
  Press(8, 208);              { bottom arrow box, y in [200,216) }
  Check(sb.Position = 100, 'bottom arrow steps forward one line');
  Check(fires = 2, 'each arrow step fires OnScroll once');

  { ---- track paging ---- }
  Fresh(soVert, 1000, 200);
  Press(8, 180);              { in the track, well below the thumb }
  Check(sb.Position = 200, 'track click pages forward by one page');

  { ---- thumb drag ---- }
  Fresh(soVert, 1000, 200);
  Press(8, 30);               { thumb at y 16..52, grab inside it }
  MoveTo(8, 100);
  Check(sb.Position = 378, 'drag maps the pointer to a Position');
  Release(8, 100);
  Check(fires >= 1, 'a drag fires OnScroll');

  { ---- wheel ---- }
  Fresh(soVert, 1000, 200);
  Wheel(-1);                  { wheel down steps forward }
  Check(sb.Position = 16, 'wheel down steps forward one line');
  Check(fires = 1, 'wheel fires OnScroll');

  { ---- nothing to scroll ---- }
  Fresh(soVert, 100, 200);
  Check(sb.MaxPos = 0, 'content fits: MaxPos is zero');
  Press(8, 208);
  Wheel(-1);
  Check(sb.Position = 0, 'content fits: input does not move Position');
  Check(fires = 0, 'content fits: no OnScroll');

  { ---- horizontal ---- }
  Fresh(soHoriz, 1000, 200);
  Press(208, 8);              { right arrow box, x in [200,216) }
  Check(sb.Position = 16, 'horizontal: right arrow steps forward');

  sb.Free;
  theme.Free;

  if failures = 0 then
    WriteLn('all scrollbar checks passed')
  else
    WriteLn(failures, ' scrollbar check(s) failed');
  Halt(Ord(failures <> 0));
end.
