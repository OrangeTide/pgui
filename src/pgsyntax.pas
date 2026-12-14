{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgsyntax;

{** A small syntax highlighter: a state machine that scans source text and returns
  style runs, kept apart from the editor widget.

  TSyntax recognises line and block comments, strings, numbers, and a configurable
  keyword set, and emits a TStyleRun (from pgtextedit) for each coloured span. The
  editor loads the runs with ApplyStyles. The comment and string forms are
  Pascal's: brace comments, parenthesis-star comments, a double slash to end of
  line, and single-quoted strings. PascalSyntax returns an instance preloaded with
  the Pascal keywords; a caller can build its own with AddKeyword for another
  language that shares those lexical forms.

  The highlighter holds no widget reference, so it is testable on a plain string. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, pgcanvas, pgtextedit;

type
  TStyleRunArray = array of TStyleRun;

  {** The colours a highlighter paints each token class. }
  TSyntaxPalette = record
    Keyword: TColor;
    Str:     TColor;
    Comment: TColor;
    Number:  TColor;
  end;

  TSyntax = class
  private
    FKeywords: array of String;   { stored lowercased }
    FPalette:  TSyntaxPalette;
    function IsKeyword(const w: String): Boolean;
    procedure Emit(var runs: TStyleRunArray; a, b: LongInt; fg: TColor;
                   bold, italic: Boolean);
  public
    constructor Create;
    procedure SetPalette(const p: TSyntaxPalette);
    procedure AddKeyword(const kw: String);
    procedure SetKeywords(const kws: array of String);
    {** scan the text and return the coloured spans, as half-open [A, B) runs. }
    function Highlight(const text: String): TStyleRunArray;
    property Palette: TSyntaxPalette read FPalette write FPalette;
  end;

{** the default token palette: navy keywords, green strings, grey comments, blue
  numbers. }
function DefaultSyntaxPalette: TSyntaxPalette;

{** a highlighter preloaded with the Pascal keyword set. }
function PascalSyntax: TSyntax;

implementation

function DefaultSyntaxPalette: TSyntaxPalette;
begin
  DefaultSyntaxPalette.Keyword := TColor($FF000080);
  DefaultSyntaxPalette.Str     := TColor($FF007000);
  DefaultSyntaxPalette.Comment := TColor($FF808080);
  DefaultSyntaxPalette.Number  := TColor($FF0000C0);
end;

constructor TSyntax.Create;
begin
  inherited Create;
  FPalette := DefaultSyntaxPalette;
end;

procedure TSyntax.SetPalette(const p: TSyntaxPalette);
begin
  FPalette := p;
end;

procedure TSyntax.AddKeyword(const kw: String);
begin
  SetLength(FKeywords, Length(FKeywords) + 1);
  FKeywords[High(FKeywords)] := LowerCase(kw);
end;

procedure TSyntax.SetKeywords(const kws: array of String);
var
  i: LongInt;
begin
  SetLength(FKeywords, Length(kws));
  for i := 0 to High(kws) do FKeywords[i] := LowerCase(kws[i]);
end;

function TSyntax.IsKeyword(const w: String): Boolean;
var
  i: LongInt;
  lw: String;
begin
  IsKeyword := False;
  lw := LowerCase(w);
  for i := 0 to High(FKeywords) do
    if FKeywords[i] = lw then exit(True);
end;

procedure TSyntax.Emit(var runs: TStyleRunArray; a, b: LongInt; fg: TColor;
  bold, italic: Boolean);
begin
  if b <= a then exit;
  SetLength(runs, Length(runs) + 1);
  runs[High(runs)].A := a;
  runs[High(runs)].B := b;
  runs[High(runs)].Style := DefaultRichStyle;
  runs[High(runs)].Style.Fg := fg;
  runs[High(runs)].Style.Bold := bold;
  runs[High(runs)].Style.Italic := italic;
end;

function TSyntax.Highlight(const text: String): TStyleRunArray;
var
  runs: TStyleRunArray;
  i, len, start: LongInt;
  c, c2: Char;

  function At(k: LongInt): Char;    { 1-based, #0 past the end }
  begin
    if (k >= 1) and (k <= len) then At := text[k] else At := #0;
  end;

begin
  SetLength(runs, 0);
  len := Length(text);
  i := 1;
  while i <= len do begin
    c := text[i];
    c2 := At(i + 1);
    { line comment }
    if (c = '/') and (c2 = '/') then begin
      start := i;
      while (i <= len) and (text[i] <> #10) do Inc(i);
      Emit(runs, start - 1, i - 1, FPalette.Comment, False, True);
      continue;
    end;
    { brace block comment }
    if c = '{' then begin
      start := i;
      while (i <= len) and (text[i] <> '}') do Inc(i);
      if i <= len then Inc(i);    { include the closing brace }
      Emit(runs, start - 1, i - 1, FPalette.Comment, False, True);
      continue;
    end;
    { (* *) block comment }
    if (c = '(') and (c2 = '*') then begin
      start := i;
      Inc(i, 2);
      while (i <= len) and not ((text[i] = '*') and (At(i + 1) = ')')) do Inc(i);
      if i <= len then Inc(i, 2);
      Emit(runs, start - 1, i - 1, FPalette.Comment, False, True);
      continue;
    end;
    { string. A Pascal string does not span lines, so stop at a newline as well
      as at the closing quote; otherwise one stray quote would colour the rest of
      the buffer as a string. }
    if c = '''' then begin
      start := i;
      Inc(i);
      while (i <= len) and (text[i] <> '''')
            and (text[i] <> #10) and (text[i] <> #13) do Inc(i);
      if (i <= len) and (text[i] = '''') then Inc(i);   { include the closing quote }
      Emit(runs, start - 1, i - 1, FPalette.Str, False, False);
      continue;
    end;
    { number }
    if (c >= '0') and (c <= '9') then begin
      start := i;
      while (i <= len) and (((text[i] >= '0') and (text[i] <= '9')) or
                            (text[i] = '.')) do Inc(i);
      Emit(runs, start - 1, i - 1, FPalette.Number, False, False);
      continue;
    end;
    { identifier or keyword }
    if ((c >= 'A') and (c <= 'Z')) or ((c >= 'a') and (c <= 'z')) or (c = '_') then begin
      start := i;
      while (i <= len) and (((text[i] >= 'A') and (text[i] <= 'Z')) or
                            ((text[i] >= 'a') and (text[i] <= 'z')) or
                            ((text[i] >= '0') and (text[i] <= '9')) or
                            (text[i] = '_')) do Inc(i);
      if IsKeyword(System.Copy(text, start, i - start)) then
        Emit(runs, start - 1, i - 1, FPalette.Keyword, True, False);
      continue;
    end;
    Inc(i);
  end;
  Highlight := runs;
end;

function PascalSyntax: TSyntax;
begin
  PascalSyntax := TSyntax.Create;
  PascalSyntax.SetKeywords([
    'and', 'array', 'begin', 'case', 'const', 'div', 'do', 'downto', 'else',
    'end', 'for', 'function', 'if', 'implementation', 'in', 'interface', 'mod',
    'nil', 'not', 'of', 'or', 'procedure', 'program', 'record', 'repeat', 'then',
    'to', 'type', 'unit', 'until', 'uses', 'var', 'while', 'with']);
end;

end.
