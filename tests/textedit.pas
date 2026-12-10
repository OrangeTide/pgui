{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program textedit;

{** The text-edit engine test. Checks insert and delete, selection, caret
  movement by character over a multibyte sequence and by word, Home and End,
  cut and copy and paste through a stub clipboard, undo and redo with typing
  coalesced into one step, and the byte cap. No display needed. Exits non-zero
  on a failure. }

{$mode objfpc}{$H+}

uses
  pgclip, pgtextedit;

var
  te:       TTextEdit;
  clip:     String = '';
  failures: LongInt = 0;
  bold:     TRichStyle;

function TClipGet: String; begin TClipGet := clip; end;
procedure TClipSet(const s: String); begin clip := s; end;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then WriteLn('ok   ', label_)
  else begin WriteLn('FAIL ', label_); Inc(failures); end;
end;

procedure TypeStr(const s: String);
var i: LongInt;
begin
  for i := 1 to Length(s) do te.Insert(s[i]);   { one char at a time, like typing }
end;

begin
  PgClipGetHook := @TClipGet;
  PgClipSetHook := @TClipSet;
  te := TTextEdit.Create;

  { ---- insert and caret ---- }
  te.Insert('hello');
  Check(te.Text = 'hello', 'insert: text set');
  Check(te.Caret = 5, 'insert: caret at end');

  { ---- selection insert replaces ---- }
  te.SetCaret(0, False);
  te.SetCaret(5, True);              { select "hello" }
  Check(te.HasSelection, 'selection: anchor differs from caret');
  Check(te.SelectedText = 'hello', 'selection: selected text');
  te.Insert('hi');
  Check(te.Text = 'hi', 'selection: insert replaces the selection');

  { ---- backspace and delete ---- }
  te.SetText('abcd');
  te.SetCaret(4, False);
  te.DeleteBack;
  Check(te.Text = 'abc', 'backspace deletes the char before the caret');
  te.SetCaret(0, False);
  te.DeleteForward;
  Check(te.Text = 'bc', 'delete removes the char after the caret');

  { ---- caret over a multibyte character ---- }
  te.SetText('a' + #$C3#$A9 + 'b');  { a, e-acute (2 bytes), b }
  te.MoveEnd(False);
  Check(te.Caret = 4, 'multibyte: caret at end counts bytes');
  te.MoveLeft(False);
  Check(te.Caret = 3, 'multibyte: left skips the ascii b');
  te.MoveLeft(False);
  Check(te.Caret = 1, 'multibyte: left skips both bytes of the char');
  te.MoveRight(False);
  Check(te.Caret = 3, 'multibyte: right skips the whole char');

  { ---- word movement ---- }
  te.SetText('one two three');
  te.MoveHome(False);
  te.MoveWordRight(False);
  Check(te.Caret = 3, 'word right stops after the first word');
  te.MoveWordRight(False);
  Check(te.Caret = 7, 'word right crosses the space to after the second word');
  te.MoveWordLeft(False);
  Check(te.Caret = 4, 'word left lands at the start of the second word');

  { ---- clipboard ---- }
  te.SetText('copy me');
  te.MoveHome(False);
  te.SetCaret(4, True);              { select "copy" }
  te.Copy;
  Check(clip = 'copy', 'copy puts the selection on the clipboard');
  te.MoveEnd(False);
  te.Paste;
  Check(te.Text = 'copy mecopy', 'paste inserts the clipboard text');
  te.SetText('cut me');
  te.MoveHome(False);
  te.SetCaret(3, True);              { select "cut" }
  te.Cut;
  Check((te.Text = ' me') and (clip = 'cut'), 'cut removes the selection and copies it');

  { ---- undo coalesces a typing run ---- }
  te.SetText('');
  TypeStr('abc');
  Check(te.Text = 'abc', 'typing builds the text');
  te.Undo;
  Check(te.Text = '', 'undo removes the whole typed run at once');
  te.Redo;
  Check(te.Text = 'abc', 'redo restores the typed run');

  { ---- undo across distinct edits ---- }
  te.SetText('base');
  te.MoveEnd(False);
  te.Insert('X');                    { single edit }
  te.DeleteBack;                     { distinct edit }
  Check(te.Text = 'base', 'edit then delete nets the base text');
  te.Undo;                           { undo the delete }
  Check(te.Text = 'baseX', 'undo brings back the deleted char');

  { ---- byte cap ---- }
  te.SetText('');
  te.MaxLen := 3;
  te.Insert('abcdef');
  Check(te.Text = 'abc', 'maxlen caps the inserted text');
  te.MaxLen := 0;

  { ---- style runs track edits ---- }
  te.SetText('hello world');
  bold := DefaultRichStyle;
  bold.Bold := True;
  te.AddStyle(0, 5, bold);
  Check(te.StyleAt(0).Bold, 'style covers the start of its run');
  Check(not te.StyleAt(5).Bold, 'style ends before the run end offset');
  te.MoveHome(False);
  te.Insert('X');                 { insert before the run shifts it }
  Check((not te.StyleAt(0).Bold) and te.StyleAt(1).Bold, 'insert before a run shifts it');
  te.SetCaret(1, False);
  te.DeleteBack;                  { remove the inserted X }
  Check(te.StyleAt(0).Bold, 'delete shifts the run back');
  te.SelectAll;
  te.DeleteBack;                  { delete everything }
  Check(te.StyleAt(0).Bold = False, 'deleting the text clears its run');
  te.Undo;                        { bring the text and its style back }
  Check((te.Text = 'hello world') and te.StyleAt(0).Bold, 'undo restores the text and its style');

  te.Free;

  if failures = 0 then WriteLn('all textedit checks passed')
  else WriteLn(failures, ' textedit check(s) failed');
  Halt(Ord(failures <> 0));
end.
