{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgtextentry;

{** Single-line text entry: the text field and the command-line input, both
  over the text-edit engine. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgtextedit, pgwidget;

type
  {** A single-line text field over the text-edit engine.

    It draws a white well with the text, a caret when focused, and an inverted
    selection, and scrolls horizontally to keep the caret in view. It takes
    typed characters, the navigation keys (with Shift to extend a selection and
    Ctrl for word steps and the Home and End jumps), Backspace and Delete, and
    the Ctrl editing shortcuts A, C, X, V, Z, and Y. A click sets the caret and a
    drag selects. Return fires OnAccept. OnChange fires whenever the text
    changes. The engine is reachable through Edit for a caller that needs it. }
  TTextField = class(TWidget)
  private
    FTheme:     TTheme;
    FEdit:      TTextEdit;
    FScrollX:   LongInt;
    FInputLine: Boolean;
    FDragging:  Boolean;
    FGlyphOff:  array of LongInt;   { byte offset of each character boundary }
    FGlyphX:    array of LongInt;   { pixel x of each boundary from the text start }
    function InnerRect: TRect;
    procedure Relayout(cv: TCanvas);
    function PixelAt(off: LongInt): LongInt;
    function CaretPixel: LongInt;
    function OffsetAtPixel(xrel: LongInt): LongInt;
    procedure EnsureCaretVisible;
    procedure Changed;
    function GetMaxLen: LongInt;
    procedure SetMaxLen(v: LongInt);
  public
    OnChange: TNotifyProc;
    OnAccept: TNotifyProc;
    { draw as focused (caret and all) even when it is not the window's focus, for
      an owner that drives the field itself, like an inline rename editor. }
    ForceFocus: Boolean;
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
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
    property Edit: TTextEdit read FEdit;
    { byte cap on the text, 0 for no limit. }
    property MaxLen: LongInt read GetMaxLen write SetMaxLen;
    { Return clears the field (a command line) rather than keeping the text. }
    property IsInputLine: Boolean read FInputLine write FInputLine;
  end;

  {** A command line: a text field whose Return fires OnAccept and then clears. }
  TInputLine = class(TTextField)
  public
    constructor Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
  end;

implementation

uses
  SysUtils;

{ a UTF-8 continuation byte, for stepping over multibyte characters. }
function Utf8Cont(b: Byte): Boolean;
begin
  Utf8Cont := (b and $C0) = $80;
end;

{ ---- TTextField ---- }

constructor TTextField.Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
begin
  inherited Create(AParent);
  FTheme := ATheme;
  FEdit := TTextEdit.Create;
  FScrollX := 0;
  FInputLine := False;
  FDragging := False;
  SetBounds(l, t, l + w, t + h);
  FMinH := h;   { keep the height in a box; the width may stretch }
end;

destructor TTextField.Destroy;
begin
  FEdit.Free;
  inherited Destroy;
end;

function TTextField.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

function TTextField.InnerRect: TRect;
var
  r: TRect;
begin
  r := AbsRect;
  InnerRect := Rect(r.Left + 5, r.Top + 2, r.Right - 5, r.Bottom - 2);
end;

procedure TTextField.Relayout(cv: TCanvas);
var
  s: String;
  len, off, n: LongInt;

  procedure AddStop(o: LongInt);
  begin
    n := Length(FGlyphOff);
    SetLength(FGlyphOff, n + 1);
    SetLength(FGlyphX, n + 1);
    FGlyphOff[n] := o;
    FGlyphX[n] := cv.TextWidth(System.Copy(s, 1, o));
  end;

begin
  s := FEdit.Text;
  len := Length(s);
  SetLength(FGlyphOff, 0);
  SetLength(FGlyphX, 0);
  AddStop(0);
  off := 0;
  while off < len do begin
    Inc(off);
    while (off < len) and Utf8Cont(Byte(s[off + 1])) do Inc(off);
    AddStop(off);
  end;
end;

function TTextField.PixelAt(off: LongInt): LongInt;
var
  i: LongInt;
begin
  for i := 0 to High(FGlyphOff) do
    if FGlyphOff[i] = off then exit(FGlyphX[i]);
  if Length(FGlyphX) > 0 then PixelAt := FGlyphX[High(FGlyphX)]
  else PixelAt := 0;
end;

function TTextField.CaretPixel: LongInt;
begin
  CaretPixel := PixelAt(FEdit.Caret);
end;

function TTextField.OffsetAtPixel(xrel: LongInt): LongInt;
var
  i, best, bestd, d: LongInt;
begin
  if Length(FGlyphOff) = 0 then exit(0);
  best := 0;
  bestd := MaxLongint;
  for i := 0 to High(FGlyphX) do begin
    d := Abs(FGlyphX[i] - xrel);
    if d < bestd then begin bestd := d; best := FGlyphOff[i]; end;
  end;
  OffsetAtPixel := best;
end;

procedure TTextField.EnsureCaretVisible;
var
  cx, iw: LongInt;
begin
  cx := CaretPixel;
  iw := RectW(InnerRect);
  if cx - FScrollX < 0 then FScrollX := cx;
  if cx - FScrollX > iw then FScrollX := cx - iw;
  if FScrollX < 0 then FScrollX := 0;
end;

procedure TTextField.Changed;
begin
  if Assigned(OnChange) then OnChange(Self);
end;

function TTextField.GetMaxLen: LongInt;
begin
  GetMaxLen := FEdit.MaxLen;
end;

procedure TTextField.SetMaxLen(v: LongInt);
begin
  FEdit.MaxLen := v;
end;

function TTextField.Text: String;
begin
  Text := FEdit.Text;
end;

procedure TTextField.SetText(const s: String);
begin
  FEdit.SetText(s);
  FScrollX := 0;
  Changed;
end;

procedure TTextField.Draw(cv: TCanvas; theme: TTheme);
var
  ir: TRect;
  s: String;
  a, b, xa, xb, tx, ty, th: LongInt;
  foc: Boolean;
begin
  Relayout(cv);
  EnsureCaretVisible;
  foc := FEnabled and (IsFocused or ForceFocus);
  theme.DrawField(cv, AbsRect, foc);
  ir := InnerRect;
  s := FEdit.Text;
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  ty := ir.Top + (RectH(ir) - th) div 2;
  tx := ir.Left - FScrollX;
  cv.SetClip(ir);
  if FEdit.HasSelection then begin
    FEdit.SelectionRange(a, b);
    xa := PixelAt(a);
    xb := PixelAt(b);
    cv.FillRect(Rect(tx + xa, ir.Top, tx + xb, ir.Bottom), clBlack);
    cv.DrawText(tx, ty, s, clBlack);
    cv.DrawText(tx + xa, ty, System.Copy(s, a + 1, b - a), clWhite);
  end else begin
    cv.DrawText(tx, ty, s, clBlack);
    if foc then
      cv.VLine(tx + CaretPixel, ir.Top + 1, ir.Bottom - 2, clBlack);
  end;
  cv.ClearClip;
end;

procedure TTextField.OnMouseDown(var e: TUIEvent);
var
  xrel: LongInt;
begin
  if not FEnabled then exit;
  xrel := e.Pos.X - InnerRect.Left + FScrollX;
  FEdit.SetCaret(OffsetAtPixel(xrel), e.Shift);
  FDragging := True;
end;

procedure TTextField.OnMouseMove(var e: TUIEvent);
var
  xrel: LongInt;
begin
  if not FDragging then exit;
  xrel := e.Pos.X - InnerRect.Left + FScrollX;
  FEdit.SetCaret(OffsetAtPixel(xrel), True);
end;

procedure TTextField.OnMouseUp(var e: TUIEvent);
begin
  FDragging := False;
end;

procedure TTextField.OnKeyDown(var e: TUIEvent);
var
  ext, ctrl: Boolean;
begin
  if not FEnabled then exit;
  ext := e.Shift;
  ctrl := e.Ctrl;
  case e.Key of
    UIKeyArrowLeft:
      if ctrl then FEdit.MoveWordLeft(ext) else FEdit.MoveLeft(ext);
    UIKeyArrowRight:
      if ctrl then FEdit.MoveWordRight(ext) else FEdit.MoveRight(ext);
    UIKeyHome:      FEdit.MoveHome(ext);
    UIKeyEnd:       FEdit.MoveEnd(ext);
    UIKeyBackspace: begin FEdit.DeleteBack; Changed; end;
    UIKeyDelete:    begin FEdit.DeleteForward; Changed; end;
    UIKeyReturn:
      begin
        if Assigned(OnAccept) then OnAccept(Self);
        if FInputLine then begin FEdit.SetText(''); Changed; end;
      end;
    UIKeyA: if ctrl then FEdit.SelectAll else exit;
    UIKeyC: if ctrl then FEdit.Copy else exit;
    UIKeyX: if ctrl then begin FEdit.Cut; Changed; end else exit;
    UIKeyV: if ctrl then begin FEdit.Paste; Changed; end else exit;
    UIKeyZ: if ctrl then begin FEdit.Undo; Changed; end else exit;
    UIKeyY: if ctrl then begin FEdit.Redo; Changed; end else exit;
  else
    exit;   { not a key we handle; leave it for others }
  end;
  e.Handled := True;
end;

procedure TTextField.OnTextInput(var e: TUIEvent);
begin
  if not FEnabled then exit;
  if e.Text = '' then exit;
  if (Length(e.Text) = 1) and (Ord(e.Text[1]) < 32) then exit;   { skip controls }
  FEdit.Insert(e.Text);
  Changed;
  e.Handled := True;
end;

{ ---- TInputLine ---- }

constructor TInputLine.Create(AParent: TWidget; ATheme: TTheme; l, t, w, h: LongInt);
begin
  inherited Create(AParent, ATheme, l, t, w, h);
  FInputLine := True;
end;

end.
