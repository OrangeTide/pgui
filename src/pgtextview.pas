{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgtextview;

{** Multi-line text: the wrapping text area, the non-wrapping code editor, and
  the find bar bound to an editor. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgtextedit, pgwidget, pgcontrols, pgscroll, pgtextentry;

type
  {** One visual line of a wrapped text area: a byte range of the text, and
    whether it ends at a hard newline rather than a soft wrap. }
  TVisLine = record
    Start, Stop: LongInt;
    Hard:        Boolean;
  end;

  {** A multi-line text area over the text-edit engine, with soft word wrap.

    It is a scroll area that draws the text itself: it wraps each hard line to the
    viewport width, scrolls vertically through the inherited bar, and maps a click
    or an arrow to a caret offset through the wrap. It handles typing, Return for
    a newline, the navigation keys (Up and Down move by visual line, Home and End
    reach the line ends, Shift extends, Ctrl steps by word), Backspace and Delete,
    and the Ctrl editing shortcuts. }
  TTextArea = class(TScrollArea)
  private
    FEdit:     TTextEdit;
    FLines:    array of TVisLine;
    FWrapW:    LongInt;
    FLineH:    LongInt;
    FDirty:    Boolean;
    FDragging: Boolean;
    FNoWrap:   Boolean;     { an editor breaks lines only at newlines }
    FCv:       TCanvas;     { the last canvas, for measuring outside Paint }
    procedure AddLine(a, b: LongInt; hard: Boolean);
    function WrapWidth: LongInt;
    procedure WrapSpan(cv: TCanvas; const s: String; a, b: LongInt);
    procedure Rewrap(cv: TCanvas; wrapW: LongInt);
    procedure IncrementalRewrap(cv: TCanvas; editAt, oldLen, newLen: LongInt);
    procedure EnsureWrap;
    function LineOfCaret: LongInt;
    function CaretXInLine(cv: TCanvas; lineIdx, off: LongInt): LongInt;
    function OffsetInLine(cv: TCanvas; lineIdx, xpix: LongInt): LongInt;
    procedure VerticalMove(delta: LongInt; extend: Boolean);
    procedure EnsureCaretVisibleV;
    procedure EnsureCaretVisibleH;
    procedure Changed;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    function ContentWidth(cv: TCanvas): LongInt; override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    destructor Destroy; override;
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    procedure OnTextInput(var e: TUIEvent); override;
    function Text: String;
    procedure SetText(const s: String);
    {** the number of visual (wrapped) lines, valid after a layout. }
    function VisLineCount: LongInt;
    {** the text of one visual line. }
    function VisLineText(i: LongInt): String;
    property Edit: TTextEdit read FEdit;
  end;

  {** A code editor: a non-wrapping text area with a line-based API and style runs
    for syntax colouring, on the Arc 2 text engine.

    It is a TTextArea that breaks lines only at newlines, so a long line runs off
    the right rather than wrapping. On top of the area's editing it adds a row API
    (LineCount, LineText, CaretLine, CaretCol, GotoLineCol) and ApplyStyles, which
    loads a set of style runs, the output of a highlighter (see pgsyntax), onto the
    engine so the text draws coloured. The highlighter is a separate unit, so the
    editor stays free of any one language. }
  TEditor = class(TTextArea)
  public
    constructor Create(AParent: TWidget; ATheme: TTheme);
    {** the number of text lines (hard newlines plus one). }
    function LineCount: LongInt;
    {** the text of line i (0-based), without its newline. }
    function LineText(i: LongInt): String;
    {** the caret's line and column (0-based). }
    function CaretLine: LongInt;
    function CaretCol: LongInt;
    {** move the caret to a line and column, clamped into range. }
    procedure GotoLineCol(line, col: LongInt);
    {** replace the engine's style runs with these, for syntax colouring. }
    procedure ApplyStyles(const runs: array of TStyleRun);
    {** drop all style runs, back to plain text. }
    procedure ClearStyles;
  end;
  {** A find bar bound to an editor: a query field, Previous and Next buttons, and a
    match count, laid out in a row.

    Typing in the field searches live, selecting the first match at or after the
    caret and wrapping to the top when none follow. Next and Previous step through
    the matches, and the label shows how many there are. The search is
    case-insensitive. It drives the editor through the text engine's caret and
    selection, so a found match is selected and scrolled into view. }
  TFindBar = class(TBox)
  private
    FEditor: TEditor;
    FQuery:  TTextField;
    FPrev:   TButton;
    FNext:   TButton;
    FStatus: TLabel;
    function FindFrom(const needle: String; start: LongInt; forward: Boolean): LongInt;
    procedure Select(a, b: LongInt);
    procedure UpdateStatus;
    procedure Step(forward: Boolean; fromCaret: Boolean);
  public
    constructor Create(AParent: TWidget; ATheme: TTheme; AEditor: TEditor);
    {** re-run the live search from the caret, selecting the first match. }
    procedure Live;
    procedure FindNext;
    procedure FindPrev;
    {** how many times the current query occurs in the text. }
    function MatchCount: LongInt;
    property Query: TTextField read FQuery;
  end;

implementation

uses
  SysUtils, StrUtils;

{ a UTF-8 continuation byte, for stepping over multibyte characters. }
function Utf8Cont(b: Byte): Boolean;
begin
  Utf8Cont := (b and $C0) = $80;
end;

function RichStyleEq(const a, b: TRichStyle): Boolean;
begin
  RichStyleEq := (a.Bold = b.Bold) and (a.Italic = b.Italic) and
                 (a.Underline = b.Underline) and (a.Strike = b.Strike) and
                 (a.Fg = b.Fg) and (a.Bg = b.Bg);
end;

{ ---- TTextArea ---- }

const
  TextAreaPad = 4;   { inset of the text inside the viewport }

constructor TTextArea.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FEdit := TTextEdit.Create;
  FWrapW := 0;
  FLineH := 14;
  FDirty := True;
  FDragging := False;
  FCv := nil;
  AddLine(0, 0, True);   { a sentinel line, so FLines is never empty before the
                           first layout and a Home/End lookup cannot index past it }
end;

destructor TTextArea.Destroy;
begin
  FEdit.Free;
  inherited Destroy;
end;

function TTextArea.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TTextArea.AddLine(a, b: LongInt; hard: Boolean);
var
  n: LongInt;
begin
  n := Length(FLines);
  SetLength(FLines, n + 1);
  FLines[n].Start := a;
  FLines[n].Stop := b;
  FLines[n].Hard := hard;
end;

{ The wrap width for the current bounds: a very large value for the non-wrapping
  editor (so only newlines break), else the viewport width less the gutter and
  the side padding. }
function TTextArea.WrapWidth: LongInt;
begin
  if FNoWrap then
    WrapWidth := 1000000
  else begin
    WrapWidth := RectW(FBounds) - Gutter - 2 * TextAreaPad;
    if WrapWidth < 1 then WrapWidth := 1;
  end;
end;

{ Wrap the hard lines of s that lie in the byte range [a, b], appending a visual
  line for each wrapped piece with absolute offsets. a must be a hard-line start
  and b the stop of a hard line (a newline position or Length(s)). The caller
  manages FLines around the call; FWrapW must already hold the width in force. }
procedure TTextArea.WrapSpan(cv: TCanvas; const s: String; a, b: LongInt);
var
  i, nl, lineStart, j, nb, lastBreak, w, prevStart: LongInt;

  { the pixel width the codepoint at s[j+1..nb] adds to the current visual line,
    kerning with the previous one included: TextWidth(prev + this) minus
    TextWidth(prev), or just this codepoint's width when it starts the line. This
    keeps the running width exact (the same per-codepoint sum TextWidth makes)
    while measuring one or two codepoints per step rather than the whole prefix,
    so wrapping a hard line is linear in its length rather than quadratic. }
  function StepWidth: LongInt;
  begin
    if prevStart < 0 then
      StepWidth := cv.TextWidth(System.Copy(s, j + 1, nb - j))
    else
      StepWidth := cv.TextWidth(System.Copy(s, prevStart + 1, nb - prevStart))
                 - cv.TextWidth(System.Copy(s, prevStart + 1, j - prevStart));
  end;

begin
  i := a;
  repeat
    nl := i;
    while (nl < b) and (s[nl + 1] <> #10) do Inc(nl);   { end of the hard line }
    lineStart := i;
    lastBreak := -1;
    w := 0;
    prevStart := -1;
    j := i;
    while j < nl do begin
      nb := j + 1;
      while (nb < nl) and Utf8Cont(Byte(s[nb + 1])) do Inc(nb);
      w := w + StepWidth;
      if (w > FWrapW) and (j > lineStart) then begin
        if lastBreak > lineStart then begin
          AddLine(lineStart, lastBreak, False);
          lineStart := lastBreak;
        end else begin
          AddLine(lineStart, j, False);
          lineStart := j;
        end;
        lastBreak := -1;
        w := 0;            { the width restarts at the new line's start }
        prevStart := -1;
        j := lineStart;
        continue;
      end;
      if s[j + 1] = ' ' then lastBreak := nb;
      prevStart := j;
      j := nb;
    end;
    AddLine(lineStart, nl, True);
    i := nl + 1;
  until nl >= b;
end;

procedure TTextArea.Rewrap(cv: TCanvas; wrapW: LongInt);
var
  s: String;
begin
  SetLength(FLines, 0);
  s := FEdit.Text;
  FWrapW := wrapW;
  FDirty := False;
  WrapSpan(cv, s, 0, Length(s));
  if Length(FLines) = 0 then AddLine(0, 0, True);
end;

{ Re-wrap only the hard line(s) the last edit touched, then shift the visual
  lines after them by the edit's length change, instead of wrapping the whole
  buffer. editAt is the byte offset where the edit began, oldLen the bytes it
  removed, newLen the bytes it inserted, all against the text now in FEdit. Falls
  back to a full Rewrap for anything outside the expected shape. }
procedure TTextArea.IncrementalRewrap(cv: TCanvas; editAt, oldLen, newLen: LongInt);
var
  s: String;
  ww, delta, i, f, l, gf0, gl1, tailLen, base: LongInt;
  spanStart, oldSpanStop, newSpanStop: LongInt;
  foundStart, foundStop: Boolean;
  tail: array of TVisLine;

  { the vis-line range [gfirst, glast] of the hard-line group holding byte off,
    searched in the current (pre-rewrap) FLines. }
  function FindGroup(off: LongInt; out gfirst, glast: LongInt): Boolean;
  var ff, ll: LongInt;
  begin
    FindGroup := False;
    ff := 0;
    while ff < Length(FLines) do begin
      ll := ff;
      while (ll < High(FLines)) and (not FLines[ll].Hard) do Inc(ll);
      if (off >= FLines[ff].Start) and (off <= FLines[ll].Stop) then begin
        gfirst := ff; glast := ll; exit(True);
      end;
      ff := ll + 1;
    end;
  end;

begin
  ww := WrapWidth;
  s := FEdit.Text;
  { fall back to a full wrap when there is no prior wrap, the width changed, the
    text is empty, or the edit range is not locatable in the current lines. }
  if (cv = nil) or (Length(FLines) = 0) or (ww <> FWrapW) or (s = '') then begin
    Rewrap(cv, ww);
    exit;
  end;
  delta := newLen - oldLen;
  foundStart := FindGroup(editAt, gf0, l);
  foundStop  := FindGroup(editAt + oldLen, f, gl1);
  if (not foundStart) or (not foundStop) or (gl1 < gf0) then begin
    Rewrap(cv, ww);
    exit;
  end;
  spanStart   := FLines[gf0].Start;       { unchanged: before the edit }
  oldSpanStop := FLines[gl1].Stop;        { old offset of the span end }
  newSpanStop := oldSpanStop + delta;     { its offset after the edit }
  { the span end must still be a hard-line boundary in the new text. }
  if (newSpanStop < 0) or (newSpanStop > Length(s))
     or ((newSpanStop < Length(s)) and (s[newSpanStop + 1] <> #10)) then begin
    Rewrap(cv, ww);
    exit;
  end;

  { save the tail (lines past the edited group), shifted by the length change }
  tailLen := Length(FLines) - (gl1 + 1);
  SetLength(tail, tailLen);
  for i := 0 to tailLen - 1 do begin
    tail[i] := FLines[gl1 + 1 + i];
    Inc(tail[i].Start, delta);
    Inc(tail[i].Stop, delta);
  end;

  { keep the head, re-wrap the edited span, then re-attach the tail }
  SetLength(FLines, gf0);
  WrapSpan(cv, s, spanStart, newSpanStop);
  base := Length(FLines);
  SetLength(FLines, base + tailLen);
  for i := 0 to tailLen - 1 do FLines[base + i] := tail[i];
  FDirty := False;
end;

{ Rebuild the wrap and line height from the current text and bounds if they are
  stale. Needs a canvas to measure with; FCv is the last one seen, nil before the
  first layout, in which case this is a no-op and the sentinel line stands. Both
  the layout pass (ContentExtent) and an edit (Changed) call it, so the caret-line
  lookups never read a wrap from before the edit. }
procedure TTextArea.EnsureWrap;
var
  ww: LongInt;
begin
  if FCv = nil then exit;
  ww := WrapWidth;
  if FDirty or (ww <> FWrapW) then Rewrap(FCv, ww);
  FLineH := FCv.TextHeight + 3;
  if FLineH < 8 then FLineH := 14;
end;

function TTextArea.ContentExtent(cv: TCanvas): LongInt;
begin
  FCv := cv;
  EnsureWrap;
  ContentExtent := Length(FLines) * FLineH + 2 * TextAreaPad;
end;

function TTextArea.ContentWidth(cv: TCanvas): LongInt;
var
  s: String;
  i, w, widest: LongInt;
begin
  { the widest visual line, for the horizontal bar an editor turns on. The lines
    are the current wrap (for a non-wrap editor, the hard lines). }
  s := FEdit.Text;
  widest := 0;
  for i := 0 to High(FLines) do begin
    w := cv.TextWidth(System.Copy(s, FLines[i].Start + 1,
                                  FLines[i].Stop - FLines[i].Start));
    if w > widest then widest := w;
  end;
  ContentWidth := widest + 2 * TextAreaPad;
end;

function TTextArea.LineOfCaret: LongInt;
var
  i, res: LongInt;
begin
  res := 0;
  for i := 0 to High(FLines) do
    if FLines[i].Start <= FEdit.Caret then res := i;
  LineOfCaret := res;
end;

function TTextArea.CaretXInLine(cv: TCanvas; lineIdx, off: LongInt): LongInt;
begin
  CaretXInLine := cv.TextWidth(System.Copy(FEdit.Text, FLines[lineIdx].Start + 1,
                                           off - FLines[lineIdx].Start));
end;

function TTextArea.OffsetInLine(cv: TCanvas; lineIdx, xpix: LongInt): LongInt;
var
  s: String;
  ln: TVisLine;
  k, best, bestd, d, w: LongInt;
begin
  s := FEdit.Text;
  ln := FLines[lineIdx];
  best := ln.Start;
  bestd := MaxLongint;
  k := ln.Start;
  while True do begin
    w := cv.TextWidth(System.Copy(s, ln.Start + 1, k - ln.Start));
    d := Abs(w - xpix);
    if d < bestd then begin bestd := d; best := k; end;
    if k >= ln.Stop then break;
    Inc(k);
    while (k < ln.Stop) and Utf8Cont(Byte(s[k + 1])) do Inc(k);
  end;
  OffsetInLine := best;
end;

procedure TTextArea.VerticalMove(delta: LongInt; extend: Boolean);
var
  li, x, target: LongInt;
begin
  if FCv = nil then exit;
  li := LineOfCaret;
  x := CaretXInLine(FCv, li, FEdit.Caret);
  target := li + delta;
  if target < 0 then target := 0;
  if target > High(FLines) then target := High(FLines);
  FEdit.SetCaret(OffsetInLine(FCv, target, x), extend);
end;

procedure TTextArea.EnsureCaretVisibleV;
var
  li, lineTop, vpH: LongInt;
begin
  li := LineOfCaret;
  lineTop := TextAreaPad + li * FLineH;
  vpH := RectH(AbsRect) - HeaderExtent;
  if FHScroll then vpH := vpH - Gutter;   { leave room for the horizontal bar }
  if lineTop < FScrollY then
    ScrollTo(lineTop)
  else if lineTop + FLineH > FScrollY + vpH then
    ScrollTo(lineTop + FLineH - vpH);
end;

procedure TTextArea.EnsureCaretVisibleH;
var
  li, cx, vpW, margin: LongInt;
begin
  if (not FHScroll) or (FCv = nil) then exit;
  li := LineOfCaret;
  cx := TextAreaPad + CaretXInLine(FCv, li, FEdit.Caret);
  vpW := RectW(AbsRect) - Gutter;
  margin := 8;    { keep a little room past the caret so the next glyph shows }
  if cx - margin < FScrollX then
    ScrollToX(cx - margin)
  else if cx + margin > FScrollX + vpW then
    ScrollToX(cx + margin - vpW);
end;

procedure TTextArea.Changed;
var
  at, oldLen, newLen: LongInt;
begin
  FDirty := True;
  { rebuild the wrap now, so the caret-visibility scroll below and the next
    LineOfCaret use lines from after this edit. Re-wrap only the edited hard
    line when there is a valid wrap to splice into; IncrementalRewrap falls back
    to a full Rewrap when the canvas, width, or edit range do not allow it. }
  if (FCv <> nil) and (Length(FLines) > 0) then begin
    FEdit.LastEdit(at, oldLen, newLen);
    IncrementalRewrap(FCv, at, oldLen, newLen);
    FLineH := FCv.TextHeight + 3;
    if FLineH < 8 then FLineH := 14;
  end else
    EnsureWrap;
  EnsureCaretVisibleV;
  EnsureCaretVisibleH;
  if Assigned(OnChange) then OnChange(Self);
end;

procedure TTextArea.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TTextArea.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  s: String;
  i, textLeft, lineY, th, a, b, segA, segB, xA, xB, caretLine, cx: LongInt;
  foc: Boolean;

  { draw one line's text, split into segments by style run }
  procedure DrawStyledLine(lstart, lstop, ly: LongInt);
  var
    k, nb, segStart, segX, w: LongInt;
    cur, st: TRichStyle;

    procedure Flush(upto: LongInt);
    var
      seg: String;
      fg: TColor;
      sw, baseY: LongInt;
    begin
      if upto <= segStart then exit;
      seg := System.Copy(s, segStart + 1, upto - segStart);
      sw := cv.TextWidth(seg);
      baseY := ly + 1;
      if cur.Bg <> 0 then cv.FillRect(Rect(textLeft + segX, ly, textLeft + segX + sw, ly + FLineH), cur.Bg);
      fg := cur.Fg;
      if fg = 0 then fg := theme.TextInk;
      cv.DrawText(textLeft + segX, baseY, seg, fg);
      if cur.Bold then cv.DrawText(textLeft + segX + 1, baseY, seg, fg);   { faux bold }
      if cur.Underline then cv.HLine(textLeft + segX, textLeft + segX + sw - 1, baseY + th, fg);
      if cur.Strike then cv.HLine(textLeft + segX, textLeft + segX + sw - 1, baseY + th div 2, fg);
      segX := segX + sw;
    end;

  begin
    segStart := lstart;
    segX := 0;
    cur := FEdit.StyleAt(lstart);
    k := lstart;
    while k < lstop do begin
      nb := k + 1;
      while (nb < lstop) and Utf8Cont(Byte(s[nb + 1])) do Inc(nb);
      st := FEdit.StyleAt(k);
      if not RichStyleEq(st, cur) then begin
        Flush(k);
        segStart := k;
        cur := st;
      end;
      k := nb;
    end;
    Flush(lstop);
  end;

begin
  s := FEdit.Text;
  textLeft := vp.Left + TextAreaPad - FScrollX;   { pan horizontally when enabled }
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  foc := FEnabled and IsFocused;
  caretLine := LineOfCaret;
  if FEdit.HasSelection then FEdit.SelectionRange(a, b) else begin a := 0; b := 0; end;
  for i := 0 to High(FLines) do begin
    lineY := vp.Top + TextAreaPad - FScrollY + i * FLineH;
    if lineY + FLineH < vp.Top then continue;
    if lineY > vp.Bottom then break;
    { the styled line text }
    DrawStyledLine(FLines[i].Start, FLines[i].Stop, lineY);
    { the selection inverts over the top }
    if FEdit.HasSelection then begin
      segA := a; if segA < FLines[i].Start then segA := FLines[i].Start;
      segB := b; if segB > FLines[i].Stop then segB := FLines[i].Stop;
      if segA < segB then begin
        xA := cv.TextWidth(System.Copy(s, FLines[i].Start + 1, segA - FLines[i].Start));
        xB := cv.TextWidth(System.Copy(s, FLines[i].Start + 1, segB - FLines[i].Start));
        cv.FillRect(Rect(textLeft + xA, lineY, textLeft + xB, lineY + FLineH), theme.SelectionBg);
        cv.DrawText(textLeft + xA, lineY + 1, System.Copy(s, segA + 1, segB - segA), theme.SelectedTextInk);
      end;
    end;
    { caret }
    if foc and (not FEdit.HasSelection) and (i = caretLine) then begin
      cx := textLeft + CaretXInLine(cv, i, FEdit.Caret);
      cv.VLine(cx, lineY, lineY + FLineH - 2, theme.TextInk);
    end;
  end;
end;

function TTextArea.Text: String;
begin
  Text := FEdit.Text;
end;

procedure TTextArea.SetText(const s: String);
begin
  FEdit.SetText(s);
  FDirty := True;
  ScrollTo(0);
  if Assigned(OnChange) then OnChange(Self);
end;

procedure TTextArea.OnMouseDown(var e: TUIEvent);
var
  ar: TRect;
  li, x: LongInt;
begin
  if (not FEnabled) or (FCv = nil) then exit;
  ar := AbsRect;
  li := (e.Pos.Y - ar.Top - TextAreaPad + FScrollY) div FLineH;
  if li < 0 then li := 0;
  if li > High(FLines) then li := High(FLines);
  x := e.Pos.X - (ar.Left + TextAreaPad) + FScrollX;
  FEdit.SetCaret(OffsetInLine(FCv, li, x), e.Shift);
  FDragging := True;
end;

procedure TTextArea.OnMouseMove(var e: TUIEvent);
var
  ar: TRect;
  li, x: LongInt;
begin
  if (not FDragging) or (FCv = nil) then exit;
  ar := AbsRect;
  li := (e.Pos.Y - ar.Top - TextAreaPad + FScrollY) div FLineH;
  if li < 0 then li := 0;
  if li > High(FLines) then li := High(FLines);
  x := e.Pos.X - (ar.Left + TextAreaPad) + FScrollX;
  FEdit.SetCaret(OffsetInLine(FCv, li, x), True);
end;

procedure TTextArea.OnMouseUp(var e: TUIEvent);
begin
  FDragging := False;
end;

procedure TTextArea.OnKeyDown(var e: TUIEvent);
var
  ext, ctrl: Boolean;
begin
  if not FEnabled then exit;
  ext := e.Shift;
  ctrl := e.Ctrl;
  EnsureWrap;   { Home/End and the vertical move read FLines; keep it current }
  case e.Key of
    UIKeyArrowLeft:  if ctrl then FEdit.MoveWordLeft(ext) else FEdit.MoveLeft(ext);
    UIKeyArrowRight: if ctrl then FEdit.MoveWordRight(ext) else FEdit.MoveRight(ext);
    UIKeyArrowUp:    VerticalMove(-1, ext);
    UIKeyArrowDown:  VerticalMove(1, ext);
    UIKeyHome:       FEdit.SetCaret(FLines[LineOfCaret].Start, ext);
    UIKeyEnd:        FEdit.SetCaret(FLines[LineOfCaret].Stop, ext);
    UIKeyBackspace:  begin FEdit.DeleteBack; Changed; end;
    UIKeyDelete:     begin FEdit.DeleteForward; Changed; end;
    UIKeyReturn:     begin FEdit.Insert(#10); Changed; end;
    UIKeyA: if ctrl then FEdit.SelectAll else exit;
    UIKeyC: if ctrl then FEdit.Copy else exit;
    UIKeyX: if ctrl then begin FEdit.Cut; Changed; end else exit;
    UIKeyV: if ctrl then begin FEdit.Paste; Changed; end else exit;
    UIKeyZ: if ctrl then begin FEdit.Undo; Changed; end else exit;
    UIKeyY: if ctrl then begin FEdit.Redo; Changed; end else exit;
  else
    exit;
  end;
  EnsureCaretVisibleV;    { a plain caret move: keep it in view }
  EnsureCaretVisibleH;
  e.Handled := True;
end;

procedure TTextArea.OnTextInput(var e: TUIEvent);
begin
  if not FEnabled then exit;
  if e.Text = '' then exit;
  if (Length(e.Text) = 1) and (Ord(e.Text[1]) < 32) then exit;
  FEdit.Insert(e.Text);
  Changed;
  e.Handled := True;
end;

function TTextArea.VisLineCount: LongInt;
begin
  VisLineCount := Length(FLines);
end;

function TTextArea.VisLineText(i: LongInt): String;
begin
  if (i < 0) or (i > High(FLines)) then exit('');
  VisLineText := System.Copy(FEdit.Text, FLines[i].Start + 1, FLines[i].Stop - FLines[i].Start);
end;

{ ---- TEditor ---- }

constructor TEditor.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FNoWrap := True;
  FHScroll := True;   { long lines run off the right, so offer a horizontal bar }
end;

function TEditor.LineCount: LongInt;
var
  s: String;
  i, n: LongInt;
begin
  s := FEdit.Text;
  n := 1;
  for i := 1 to Length(s) do
    if s[i] = #10 then Inc(n);
  LineCount := n;
end;

function TEditor.LineText(i: LongInt): String;
var
  s: String;
  k, start, len: LongInt;
begin
  LineText := '';
  s := FEdit.Text;
  len := Length(s);
  k := 0;
  start := 0;
  while (start < len) and (k < i) do begin
    if s[start + 1] = #10 then Inc(k);
    Inc(start);
  end;
  if k < i then exit;              { fewer lines than i }
  k := start;
  while (k < len) and (s[k + 1] <> #10) do Inc(k);
  LineText := System.Copy(s, start + 1, k - start);
end;

function TEditor.CaretLine: LongInt;
var
  s: String;
  i, n: LongInt;
begin
  s := FEdit.Text;
  n := 0;
  for i := 1 to FEdit.Caret do
    if (i <= Length(s)) and (s[i] = #10) then Inc(n);
  CaretLine := n;
end;

function TEditor.CaretCol: LongInt;
var
  s: String;
  i, lineStart: LongInt;
begin
  s := FEdit.Text;
  lineStart := 0;
  for i := 1 to FEdit.Caret do
    if (i <= Length(s)) and (s[i] = #10) then lineStart := i;
  CaretCol := FEdit.Caret - lineStart;
end;

procedure TEditor.GotoLineCol(line, col: LongInt);
var
  s: String;
  i, len, k, lineStart, lineLen: LongInt;
begin
  s := FEdit.Text;
  len := Length(s);
  k := 0;
  lineStart := 0;
  i := 0;
  while (i < len) and (k < line) do begin
    if s[i + 1] = #10 then begin Inc(k); lineStart := i + 1; end;
    Inc(i);
  end;
  { length of this line }
  lineLen := 0;
  while (lineStart + lineLen < len) and (s[lineStart + lineLen + 1] <> #10) do
    Inc(lineLen);
  if col < 0 then col := 0;
  if col > lineLen then col := lineLen;
  FEdit.SetCaret(lineStart + col, False);
  FDirty := True;
end;

procedure TEditor.ApplyStyles(const runs: array of TStyleRun);
var
  i: LongInt;
begin
  FEdit.ClearStyles;
  for i := 0 to High(runs) do
    FEdit.AddStyle(runs[i].A, runs[i].B, runs[i].Style);
end;

procedure TEditor.ClearStyles;
begin
  FEdit.ClearStyles;
end;

{ ---- TFindBar ---- }

procedure FindQueryChanged(sender: TWidget);
begin
  TFindBar(TWidget(sender).Data).Live;
end;

procedure FindNextClicked(sender: TWidget);
begin
  TFindBar(TWidget(sender).Data).FindNext;
end;

procedure FindPrevClicked(sender: TWidget);
begin
  TFindBar(TWidget(sender).Data).FindPrev;
end;

constructor TFindBar.Create(AParent: TWidget; ATheme: TTheme; AEditor: TEditor);
begin
  inherited Create(AParent, bdRow);
  FEditor := AEditor;
  Gap := 6;
  Align := baCenter;
  TLabel.Create(Self, 'Find:', 0, 0);
  FQuery := TTextField.Create(Self, ATheme, 0, 0, 140, 22);
  FQuery.SetPreferred(140, 22);
  FQuery.Grow := 1;
  FQuery.Data := Self;
  FQuery.OnChange := @FindQueryChanged;
  FPrev := TButton.Create(Self, '<', 0, 0, 28, 22);
  FPrev.SetPreferred(28, 22);
  FPrev.Data := Self;
  FPrev.OnClick := @FindPrevClicked;
  FNext := TButton.Create(Self, '>', 0, 0, 28, 22);
  FNext.SetPreferred(28, 22);
  FNext.Data := Self;
  FNext.OnClick := @FindNextClicked;
  FStatus := TLabel.Create(Self, '', 0, 0);
  FStatus.SetPreferred(78, 16);
end;

function TFindBar.FindFrom(const needle: String; start: LongInt; forward: Boolean): LongInt;
var
  hay, nee: String;
  p, last: LongInt;
begin
  FindFrom := -1;
  nee := LowerCase(needle);
  if nee = '' then exit;
  hay := LowerCase(FEditor.Edit.Text);
  if forward then begin
    { first match at or after start (0-based), wrapping to the top }
    p := PosEx(nee, hay, start + 1);
    if p = 0 then p := PosEx(nee, hay, 1);
    if p > 0 then FindFrom := p - 1;
  end else begin
    { last match that begins before start }
    last := 0;
    p := PosEx(nee, hay, 1);
    while (p > 0) and (p - 1 < start) do begin
      last := p;
      p := PosEx(nee, hay, p + 1);
    end;
    if last = 0 then begin
      { none before: wrap to the last match in the text }
      p := PosEx(nee, hay, 1);
      while p > 0 do begin last := p; p := PosEx(nee, hay, p + 1); end;
    end;
    if last > 0 then FindFrom := last - 1;
  end;
end;

procedure TFindBar.Select(a, b: LongInt);
begin
  FEditor.Edit.SetCaret(a, False);
  FEditor.Edit.SetCaret(b, True);
  FEditor.EnsureCaretVisibleV;
end;

function TFindBar.MatchCount: LongInt;
var
  hay, nee: String;
  p, n: LongInt;
begin
  MatchCount := 0;
  nee := LowerCase(FQuery.Text);
  if nee = '' then exit;
  hay := LowerCase(FEditor.Edit.Text);
  n := 0;
  p := PosEx(nee, hay, 1);
  while p > 0 do begin
    Inc(n);
    p := PosEx(nee, hay, p + 1);
  end;
  MatchCount := n;
end;

procedure TFindBar.UpdateStatus;
var
  n: LongInt;
begin
  n := MatchCount;
  if FQuery.Text = '' then FStatus.Caption := ''
  else if n = 0 then FStatus.Caption := 'none'
  else FStatus.Caption := IntToStr(n) + ' found';
end;

procedure TFindBar.Step(forward: Boolean; fromCaret: Boolean);
var
  needle: String;
  startPos, a, b: LongInt;
begin
  needle := FQuery.Text;
  if needle = '' then begin UpdateStatus; exit; end;
  if fromCaret then begin
    { a live search anchors on the current match's start, so typing more narrows
      in place rather than jumping ahead }
    if FEditor.Edit.HasSelection then begin
      FEditor.Edit.SelectionRange(a, b);
      startPos := a;
    end else
      startPos := FEditor.Edit.Caret;
  end else if forward then
    startPos := FEditor.Edit.Caret + 1
  else begin
    { search before the current match, so Previous does not re-find it }
    if FEditor.Edit.HasSelection then begin
      FEditor.Edit.SelectionRange(a, b);
      startPos := a;
    end else
      startPos := FEditor.Edit.Caret;
  end;
  a := FindFrom(needle, startPos, forward);
  if a >= 0 then begin
    b := a + Length(needle);
    Select(a, b);
  end;
  UpdateStatus;
end;

procedure TFindBar.Live;
begin
  Step(True, True);
end;

procedure TFindBar.FindNext;
begin
  Step(True, False);
end;

procedure TFindBar.FindPrev;
begin
  Step(False, False);
end;

end.
