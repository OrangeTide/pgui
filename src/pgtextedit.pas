{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgtextedit;

{** The text-editing engine.

  TTextEdit is the model a text field or text area drives: a UTF-8 string, a
  caret as a byte offset, and a selection. It inserts and deletes, moves the
  caret by character or by word, cuts, copies, and pastes through the clipboard
  seam, and keeps an undo history. It knows nothing about pixels; the widget maps
  a click to a caret offset and draws. It knows nothing about a backend; the
  clipboard goes through pgclip.

  Caret and anchor are byte offsets from 0 to the text length. Movement steps
  over whole UTF-8 sequences, so a multibyte character is never split. When the
  anchor differs from the caret there is a selection between them. }

{$mode objfpc}{$H+}

interface

uses
  pgclip, pgcanvas;

type
  {** A character style for a run of rich text. Fg and Bg of 0 mean the default
    ink and no background. Bold, underline, and strike are drawn by the widget;
    italic is recorded for a backend that can shear. }
  TRichStyle = record
    Bold, Italic, Underline, Strike: Boolean;
    Fg, Bg: TColor;
  end;

  {** A styled run: the half-open byte range [A, B) carries Style. Runs are kept
    sorted and non-overlapping; editing shifts and clips them so a style stays on
    its text. }
  TStyleRun = record
    A, B:  LongInt;
    Style: TRichStyle;
  end;

  TTextEditState = record
    Text:  String;
    Caret: LongInt;
    Runs:  array of TStyleRun;
  end;

  TTextEdit = class
  private
    FText:    String;
    FCaret:   LongInt;
    FAnchor:  LongInt;
    FMaxLen:  LongInt;         { byte cap, 0 means no limit }
    FUndo:    array of TTextEditState;
    FRedo:    array of TTextEditState;
    FRuns:    array of TStyleRun;
    FTyping:  Boolean;         { the last change was single-char typing }
    function NextCharStart(off: LongInt): LongInt;
    function PrevCharStart(off: LongInt): LongInt;
    function ClampBoundary(off: LongInt): LongInt;
    procedure PushUndo;
    procedure DeleteSelRaw;
    procedure ShiftRunsForInsert(at, len: LongInt);
    procedure AdjustRunsForDelete(a, b: LongInt);
  public
    constructor Create;
    procedure SetText(const s: String);
    function HasSelection: Boolean;
    procedure SelectionRange(out a, b: LongInt);
    function SelectedText: String;

    procedure Insert(const s: String);   { replaces any selection }
    procedure DeleteBack;                 { Backspace }
    procedure DeleteForward;              { Delete }

    procedure MoveLeft(extend: Boolean);
    procedure MoveRight(extend: Boolean);
    procedure MoveWordLeft(extend: Boolean);
    procedure MoveWordRight(extend: Boolean);
    procedure MoveHome(extend: Boolean);
    procedure MoveEnd(extend: Boolean);
    procedure SetCaret(pos: LongInt; extend: Boolean);
    procedure SelectAll;

    procedure Cut;
    procedure Copy;
    procedure Paste;

    procedure Undo;
    procedure Redo;
    function CanUndo: Boolean;
    function CanRedo: Boolean;

    {** drop all styling. }
    procedure ClearStyles;
    {** style the byte range [a, b); later runs win where they overlap. }
    procedure AddStyle(a, b: LongInt; const st: TRichStyle);
    {** the style in force at a byte offset, the default where none is set. }
    function StyleAt(off: LongInt): TRichStyle;

    property Text:   String  read FText;
    property Caret:  LongInt read FCaret;
    property Anchor: LongInt read FAnchor;
    property MaxLen: LongInt read FMaxLen write FMaxLen;
  end;

{** the plain style: default ink, no background, no attributes. }
function DefaultRichStyle: TRichStyle;

implementation

function DefaultRichStyle: TRichStyle;
begin
  FillChar(DefaultRichStyle, SizeOf(DefaultRichStyle), 0);
end;

function MinL(a, b: LongInt): LongInt; begin if a < b then MinL := a else MinL := b; end;
function MaxL(a, b: LongInt): LongInt; begin if a > b then MaxL := a else MaxL := b; end;

function IsCont(b: Byte): Boolean;    { a UTF-8 continuation byte }
begin
  IsCont := (b and $C0) = $80;
end;

function IsWord(b: Byte): Boolean;    { part of a word for word-wise movement }
begin
  IsWord := ((b >= Ord('0')) and (b <= Ord('9'))) or
            ((b >= Ord('A')) and (b <= Ord('Z'))) or
            ((b >= Ord('a')) and (b <= Ord('z'))) or
            (b = Ord('_')) or (b >= 128);
end;

constructor TTextEdit.Create;
begin
  inherited Create;
  FText := '';
  FCaret := 0;
  FAnchor := 0;
  FMaxLen := 0;
  FTyping := False;
end;

function TTextEdit.NextCharStart(off: LongInt): LongInt;
var
  k, len: LongInt;
begin
  len := Length(FText);
  if off >= len then exit(len);
  k := off + 1;
  while (k < len) and IsCont(Byte(FText[k + 1])) do Inc(k);
  NextCharStart := k;
end;

function TTextEdit.PrevCharStart(off: LongInt): LongInt;
var
  k: LongInt;
begin
  if off <= 0 then exit(0);
  k := off - 1;
  while (k > 0) and IsCont(Byte(FText[k + 1])) do Dec(k);
  PrevCharStart := k;
end;

function TTextEdit.ClampBoundary(off: LongInt): LongInt;
begin
  if off < 0 then off := 0;
  if off > Length(FText) then off := Length(FText);
  { if the offset lands inside a multibyte sequence, back up to its start }
  while (off > 0) and (off < Length(FText)) and IsCont(Byte(FText[off + 1])) do Dec(off);
  ClampBoundary := off;
end;

procedure TTextEdit.PushUndo;
var
  n: LongInt;
begin
  n := Length(FUndo);
  SetLength(FUndo, n + 1);
  FUndo[n].Text := FText;
  FUndo[n].Caret := FCaret;
  FUndo[n].Runs := System.Copy(FRuns);
  SetLength(FRedo, 0);
end;

procedure TTextEdit.ShiftRunsForInsert(at, len: LongInt);
var
  i: LongInt;
begin
  for i := 0 to High(FRuns) do begin
    if FRuns[i].A >= at then Inc(FRuns[i].A, len);
    { text added inside or at the end of a run joins it }
    if FRuns[i].B > at then Inc(FRuns[i].B, len)
    else if (FRuns[i].B = at) and (FRuns[i].A < at) then Inc(FRuns[i].B, len);
  end;
end;

procedure TTextEdit.AdjustRunsForDelete(a, b: LongInt);
var
  i, d, w: LongInt;
begin
  d := b - a;
  w := 0;
  for i := 0 to High(FRuns) do begin
    if FRuns[i].A > b then Dec(FRuns[i].A, d)
    else if FRuns[i].A > a then FRuns[i].A := a;
    if FRuns[i].B > b then Dec(FRuns[i].B, d)
    else if FRuns[i].B > a then FRuns[i].B := a;
    if FRuns[i].B > FRuns[i].A then begin
      FRuns[w] := FRuns[i];   { keep non-empty runs, compacting in place }
      Inc(w);
    end;
  end;
  SetLength(FRuns, w);
end;

procedure TTextEdit.SetText(const s: String);
begin
  PushUndo;
  FTyping := False;
  FText := s;
  SetLength(FRuns, 0);   { new text drops the old styling }
  FCaret := Length(FText);
  FAnchor := FCaret;
end;

function TTextEdit.HasSelection: Boolean;
begin
  HasSelection := FAnchor <> FCaret;
end;

procedure TTextEdit.SelectionRange(out a, b: LongInt);
begin
  a := MinL(FAnchor, FCaret);
  b := MaxL(FAnchor, FCaret);
end;

function TTextEdit.SelectedText: String;
var
  a, b: LongInt;
begin
  SelectionRange(a, b);
  SelectedText := System.Copy(FText, a + 1, b - a);
end;

procedure TTextEdit.DeleteSelRaw;
var
  a, b: LongInt;
begin
  SelectionRange(a, b);
  System.Delete(FText, a + 1, b - a);
  AdjustRunsForDelete(a, b);
  FCaret := a;
  FAnchor := a;
end;

{ The longest prefix of s that fits in maxBytes bytes without splitting a UTF-8
  sequence: if the cut would land on a continuation byte (10xxxxxx), back up to
  the codepoint boundary, so a byte-sized MaxLen never stores a half character. }
function ClampUtf8(const s: String; maxBytes: LongInt): String;
var
  n: LongInt;
begin
  if maxBytes >= Length(s) then begin ClampUtf8 := s; exit; end;
  n := maxBytes;
  while (n > 0) and ((Ord(s[n + 1]) and $C0) = $80) do Dec(n);
  ClampUtf8 := System.Copy(s, 1, n);
end;

procedure TTextEdit.Insert(const s: String);
var
  single: Boolean;
  ins: String;
  room: LongInt;
begin
  { decide up front whether this call changes anything, so a no-op (the field is
    full, or an empty string with no selection) pushes no undo step and does not
    clear the redo stack. }
  ins := s;
  if (FMaxLen > 0) and not HasSelection then begin
    room := FMaxLen - Length(FText);
    if room <= 0 then exit;
    if Length(ins) > room then ins := ClampUtf8(ins, room);
  end;
  if (ins = '') and not HasSelection then exit;

  single := (Length(s) = 1) and not HasSelection;
  if not (single and FTyping) then PushUndo;
  FTyping := single;
  if HasSelection then begin
    DeleteSelRaw;
    { re-clamp against the room the selection freed; the delete alone is still a
      real edit, so the undo step just pushed stands. }
    if FMaxLen > 0 then begin
      room := FMaxLen - Length(FText);
      if room <= 0 then exit;
      if Length(ins) > room then ins := ClampUtf8(ins, room);
    end;
  end;
  if ins <> '' then begin
    ShiftRunsForInsert(FCaret, Length(ins));
    System.Insert(ins, FText, FCaret + 1);
    FCaret := FCaret + Length(ins);
    FAnchor := FCaret;
  end;
end;

procedure TTextEdit.DeleteBack;
var
  prev: LongInt;
begin
  if not (HasSelection or (FCaret > 0)) then exit;   { nothing to delete }
  PushUndo;
  FTyping := False;
  if HasSelection then DeleteSelRaw
  else begin
    prev := PrevCharStart(FCaret);
    System.Delete(FText, prev + 1, FCaret - prev);
    AdjustRunsForDelete(prev, FCaret);
    FCaret := prev;
    FAnchor := prev;
  end;
end;

procedure TTextEdit.DeleteForward;
var
  nxt: LongInt;
begin
  if not (HasSelection or (FCaret < Length(FText))) then exit;
  PushUndo;
  FTyping := False;
  if HasSelection then DeleteSelRaw
  else begin
    nxt := NextCharStart(FCaret);
    System.Delete(FText, FCaret + 1, nxt - FCaret);
    AdjustRunsForDelete(FCaret, nxt);
  end;
end;

procedure TTextEdit.MoveLeft(extend: Boolean);
var
  a, b: LongInt;
begin
  FTyping := False;
  if (not extend) and HasSelection then begin
    SelectionRange(a, b);
    FCaret := a;
  end else if FCaret > 0 then
    FCaret := PrevCharStart(FCaret);
  if not extend then FAnchor := FCaret;
end;

procedure TTextEdit.MoveRight(extend: Boolean);
var
  a, b: LongInt;
begin
  FTyping := False;
  if (not extend) and HasSelection then begin
    SelectionRange(a, b);
    FCaret := b;
  end else if FCaret < Length(FText) then
    FCaret := NextCharStart(FCaret);
  if not extend then FAnchor := FCaret;
end;

procedure TTextEdit.MoveWordLeft(extend: Boolean);
begin
  FTyping := False;
  while (FCaret > 0) and not IsWord(Byte(FText[FCaret])) do Dec(FCaret);
  while (FCaret > 0) and IsWord(Byte(FText[FCaret])) do Dec(FCaret);
  if not extend then FAnchor := FCaret;
end;

procedure TTextEdit.MoveWordRight(extend: Boolean);
var
  len: LongInt;
begin
  FTyping := False;
  len := Length(FText);
  while (FCaret < len) and not IsWord(Byte(FText[FCaret + 1])) do Inc(FCaret);
  while (FCaret < len) and IsWord(Byte(FText[FCaret + 1])) do Inc(FCaret);
  if not extend then FAnchor := FCaret;
end;

procedure TTextEdit.MoveHome(extend: Boolean);
begin
  FTyping := False;
  FCaret := 0;
  if not extend then FAnchor := FCaret;
end;

procedure TTextEdit.MoveEnd(extend: Boolean);
begin
  FTyping := False;
  FCaret := Length(FText);
  if not extend then FAnchor := FCaret;
end;

procedure TTextEdit.SetCaret(pos: LongInt; extend: Boolean);
begin
  FTyping := False;
  FCaret := ClampBoundary(pos);
  if not extend then FAnchor := FCaret;
end;

procedure TTextEdit.SelectAll;
begin
  FTyping := False;
  FAnchor := 0;
  FCaret := Length(FText);
end;

procedure TTextEdit.Copy;
begin
  if HasSelection then ClipSet(SelectedText);
end;

procedure TTextEdit.Cut;
begin
  if not HasSelection then exit;
  ClipSet(SelectedText);
  PushUndo;
  FTyping := False;
  DeleteSelRaw;
end;

procedure TTextEdit.Paste;
var
  s: String;
begin
  s := ClipGet;
  if s = '' then exit;
  Insert(s);   { Insert pushes its own undo, since a paste is not single-char typing }
end;

procedure TTextEdit.Undo;
var
  n: LongInt;
begin
  n := Length(FUndo);
  if n = 0 then exit;
  SetLength(FRedo, Length(FRedo) + 1);
  FRedo[High(FRedo)].Text := FText;
  FRedo[High(FRedo)].Caret := FCaret;
  FRedo[High(FRedo)].Runs := System.Copy(FRuns);
  FText := FUndo[n - 1].Text;
  FCaret := FUndo[n - 1].Caret;
  FRuns := System.Copy(FUndo[n - 1].Runs);
  FAnchor := FCaret;
  SetLength(FUndo, n - 1);
  FTyping := False;
end;

procedure TTextEdit.Redo;
var
  n: LongInt;
begin
  n := Length(FRedo);
  if n = 0 then exit;
  SetLength(FUndo, Length(FUndo) + 1);
  FUndo[High(FUndo)].Text := FText;
  FUndo[High(FUndo)].Caret := FCaret;
  FUndo[High(FUndo)].Runs := System.Copy(FRuns);
  FText := FRedo[n - 1].Text;
  FCaret := FRedo[n - 1].Caret;
  FRuns := System.Copy(FRedo[n - 1].Runs);
  FAnchor := FCaret;
  SetLength(FRedo, n - 1);
  FTyping := False;
end;

procedure TTextEdit.ClearStyles;
begin
  SetLength(FRuns, 0);
end;

procedure TTextEdit.AddStyle(a, b: LongInt; const st: TRichStyle);
var
  n: LongInt;
begin
  if a < 0 then a := 0;
  if b > Length(FText) then b := Length(FText);
  if b <= a then exit;
  n := Length(FRuns);
  SetLength(FRuns, n + 1);
  FRuns[n].A := a;
  FRuns[n].B := b;
  FRuns[n].Style := st;
end;

function TTextEdit.StyleAt(off: LongInt): TRichStyle;
var
  i: LongInt;
begin
  StyleAt := DefaultRichStyle;
  { later runs win, so scan forward and take the last that covers off }
  for i := 0 to High(FRuns) do
    if (off >= FRuns[i].A) and (off < FRuns[i].B) then
      StyleAt := FRuns[i].Style;
end;

function TTextEdit.CanUndo: Boolean;
begin
  CanUndo := Length(FUndo) > 0;
end;

function TTextEdit.CanRedo: Boolean;
begin
  CanRedo := Length(FRedo) > 0;
end;

end.
