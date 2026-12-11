{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program layout;

{** The box-layout test. Checks TBox arrangement along a row and a column:
  padding and gap, cross-axis align, pack of a non-growing group, grow sharing
  the leftover space, AlignFill into a parent, nested boxes, and the preferred
  size from Measure. The layout needs only text metrics, so a stub canvas with
  fixed metrics stands in and the test runs with no display. Exits non-zero on
  a failure. }

{$mode objfpc}{$H+}

uses
  pgcanvas, pgtheme, pgui;

type
  { A canvas that draws nothing and reports fixed metrics, so layout is
    deterministic without a font or a display. }
  TStubCanvas = class(TCanvas)
  protected
    procedure DoApplyClip(const r: TRect); override;
    procedure DoDisableClip; override;
  public
    procedure FillRect(const r: TRect; c: TColor); override;
    procedure FrameRect(const r: TRect; c: TColor); override;
    procedure HLine(x1, x2, y: LongInt; c: TColor); override;
    procedure VLine(x, y1, y2: LongInt; c: TColor); override;
    procedure DrawText(x, y: LongInt; const s: String; c: TColor); override;
    function  TextWidth(const s: String): LongInt; override;
    function  TextHeight: LongInt; override;
    procedure DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
                         ofs, scale: LongInt; ink: TColor); override;
  end;

procedure TStubCanvas.DoApplyClip(const r: TRect); begin end;
procedure TStubCanvas.DoDisableClip; begin end;
procedure TStubCanvas.FillRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.FrameRect(const r: TRect; c: TColor); begin end;
procedure TStubCanvas.HLine(x1, x2, y: LongInt; c: TColor); begin end;
procedure TStubCanvas.VLine(x, y1, y2: LongInt; c: TColor); begin end;
procedure TStubCanvas.DrawText(x, y: LongInt; const s: String; c: TColor); begin end;
function  TStubCanvas.TextWidth(const s: String): LongInt; begin TextWidth := Length(s) * 7; end;
function  TStubCanvas.TextHeight: LongInt; begin TextHeight := 12; end;
procedure TStubCanvas.DrawBitmap(x, y, w, h, rowBytes: LongInt; const bits: array of Byte;
  ofs, scale: LongInt; ink: TColor); begin end;

var
  cv: TStubCanvas;
  failures: LongInt = 0;

procedure Check(cond: Boolean; const label_: String);
begin
  if cond then
    WriteLn('ok   ', label_)
  else begin
    WriteLn('FAIL ', label_);
    Inc(failures);
  end;
end;

function Leaf(parent: TWidget; w, h: LongInt): TWidget;
begin
  Leaf := TWidget.Create(parent);
  Leaf.SetPreferred(w, h);
end;

{ ---- a horizontal row with pad and gap ---- }
procedure TestRow;
var
  root, box, a, b, c: TWidget;
begin
  root := TWidget.Create(nil);
  box := TBox.Create(root, bdRow);
  box.AlignFill := True;
  TBox(box).Pad := 10;
  TBox(box).Gap := 5;
  TBox(box).Align := baStart;
  a := Leaf(box, 30, 20);
  b := Leaf(box, 40, 20);
  c := Leaf(box, 50, 20);
  root.Arrange(Rect(0, 0, 200, 100), cv);

  Check((a.Bounds.Left = 10) and (a.Bounds.Right = 40), 'row: first child at pad, width 30');
  Check((b.Bounds.Left = 45) and (b.Bounds.Right = 85), 'row: second child after gap');
  Check((c.Bounds.Left = 90) and (c.Bounds.Right = 140), 'row: third child after gap');
  Check((a.Bounds.Top = 10) and (a.Bounds.Bottom = 30), 'row: baStart keeps preferred height at pad');
  root.Free;
end;

{ ---- pack a non-growing group ---- }
procedure TestPack;
var
  root, box, a: TWidget;
begin
  root := TWidget.Create(nil);
  box := TBox.Create(root, bdRow);
  box.AlignFill := True;
  TBox(box).Pack := bpEnd;
  a := Leaf(box, 50, 20);
  root.Arrange(Rect(0, 0, 100, 40), cv);
  Check((a.Bounds.Left = 50) and (a.Bounds.Right = 100), 'pack bpEnd pushes the group to the far edge');

  TBox(box).Pack := bpCenter;
  root.Arrange(Rect(0, 0, 100, 40), cv);
  Check((a.Bounds.Left = 25) and (a.Bounds.Right = 75), 'pack bpCenter centres the group');
  root.Free;
end;

{ ---- grow shares the leftover space ---- }
procedure TestGrow;
var
  root, box, a, b: TWidget;
begin
  root := TWidget.Create(nil);
  box := TBox.Create(root, bdRow);
  box.AlignFill := True;
  a := Leaf(box, 30, 20);
  b := Leaf(box, 30, 20);
  b.Grow := 1;
  root.Arrange(Rect(0, 0, 100, 40), cv);
  Check((a.Bounds.Left = 0) and (a.Bounds.Right = 30), 'grow: fixed child keeps its width');
  Check((b.Bounds.Left = 30) and (b.Bounds.Right = 100), 'grow: growing child absorbs the leftover');
  root.Free;
end;

{ ---- a column stretches children across the minor axis ---- }
procedure TestColumnStretch;
var
  root, box, a, b: TWidget;
begin
  root := TWidget.Create(nil);
  box := TBox.Create(root, bdColumn);
  box.AlignFill := True;
  TBox(box).Pad := 4;
  TBox(box).Gap := 2;
  TBox(box).Align := baStretch;
  a := Leaf(box, 20, 10);
  b := Leaf(box, 20, 10);
  root.Arrange(Rect(0, 0, 100, 60), cv);
  Check((a.Bounds.Left = 4) and (a.Bounds.Right = 96), 'column: baStretch fills the minor axis past pad');
  Check((a.Bounds.Top = 4) and (a.Bounds.Bottom = 14), 'column: first child height at pad');
  Check((b.Bounds.Top = 16) and (b.Bounds.Bottom = 26), 'column: second child after gap');
  root.Free;
end;

{ ---- a nested box arranges its own children ---- }
procedure TestNested;
var
  root, outer, inner, a: TWidget;
begin
  root := TWidget.Create(nil);
  outer := TBox.Create(root, bdColumn);
  outer.AlignFill := True;
  inner := TBox.Create(outer, bdRow);
  TBox(inner).Pad := 5;
  a := Leaf(inner, 20, 10);
  root.Arrange(Rect(0, 0, 80, 80), cv);
  { outer column stretches inner across its width and gives it the full height }
  Check((inner.Bounds.Left = 0) and (inner.Bounds.Right = 80), 'nested: inner box stretched by outer');
  { inner row places its child at its own pad, in inner-local coordinates }
  Check((a.Bounds.Left = 5) and (a.Bounds.Top = 5), 'nested: grandchild at the inner box pad');
  Check((a.AbsRect.Left = 5) and (a.AbsRect.Top = 5), 'nested: grandchild absolute rect composes');
  root.Free;
end;

{ ---- per-side padding ---- }
procedure TestPerSidePad;
var
  root, box, a: TWidget;
begin
  root := TWidget.Create(nil);
  box := TBox.Create(root, bdColumn);
  box.AlignFill := True;
  TBox(box).PadLeft := 2;
  TBox(box).PadTop := 20;
  TBox(box).PadRight := 4;
  TBox(box).PadBottom := 6;
  a := Leaf(box, 10, 10);   { stretched across the minor axis }
  root.Arrange(Rect(0, 0, 100, 60), cv);
  Check((a.Bounds.Left = 2) and (a.Bounds.Right = 96), 'per-side pad: left and right insets differ');
  Check(a.Bounds.Top = 20, 'per-side pad: top inset reserved');
  root.Free;
end;

{ ---- a group box reserves a caption band and insets its content ---- }
procedure TestGroupBox;
var
  root: TWidget;
  gb: TGroupBox;
  a: TWidget;
begin
  { GroupInset is 10 and the caption band is 20 in pgui }
  root := TWidget.Create(nil);
  gb := TGroupBox.Create(root, 'Options');
  gb.AlignFill := True;
  a := Leaf(gb, 10, 10);
  root.Arrange(Rect(0, 0, 100, 60), cv);
  Check((a.Bounds.Left = 10) and (a.Bounds.Right = 90), 'groupbox: content inset by the frame on left and right');
  Check(a.Bounds.Top = 20, 'groupbox: content starts below the caption band');
  root.Free;
end;

{ ---- a panel lays out like a box ---- }
procedure TestPanel;
var
  root: TWidget;
  p: TPanel;
  a: TWidget;
begin
  root := TWidget.Create(nil);
  p := TPanel.Create(root, bdColumn);
  p.AlignFill := True;
  a := Leaf(p, 10, 10);
  root.Arrange(Rect(0, 0, 50, 50), cv);
  Check((a.Bounds.Left = 0) and (a.Bounds.Right = 50), 'panel: lays out its child like a box');
  root.Free;
end;

{ ---- Measure reports the preferred size ---- }
procedure TestMeasure;
var
  root, box: TWidget;
  sz: TPoint;
begin
  root := TWidget.Create(nil);
  box := TBox.Create(root, bdRow);
  TBox(box).Pad := 10;
  TBox(box).Gap := 5;
  Leaf(box, 30, 20);
  Leaf(box, 40, 20);
  Leaf(box, 50, 20);
  sz := box.Measure(cv);
  Check(sz.X = 150, 'measure: row preferred width is children plus gaps plus pad');
  Check(sz.Y = 40, 'measure: row preferred height is tallest child plus pad');
  root.Free;
end;

{ ---- a label measures to its text ---- }
procedure TestLabelMeasure;
var
  root: TWidget;
  lbl: TLabel;
  sz: TPoint;
begin
  root := TWidget.Create(nil);
  lbl := TLabel.Create(root, 'hello', 0, 0);
  sz := lbl.Measure(cv);
  Check(sz.X = 5 * 7, 'label: preferred width follows the text width');
  Check(sz.Y = 12, 'label: preferred height is the text height');
  root.Free;
end;

{ ---- absolute children are left where they sit ---- }
procedure TestAbsoluteUntouched;
var
  root, a: TWidget;
begin
  root := TWidget.Create(nil);
  a := TWidget.Create(root);
  a.SetBounds(12, 34, 56, 78);
  root.Arrange(Rect(0, 0, 200, 200), cv);
  Check((a.Bounds.Left = 12) and (a.Bounds.Top = 34) and
        (a.Bounds.Right = 56) and (a.Bounds.Bottom = 78),
        'absolute: a plain child keeps its own bounds through Arrange');
  root.Free;
end;

{ ---- FitContent sizes a window so its content area equals the content's
       preferred size, so the outer padding is preserved whatever the content ---- }
procedure TestFitContent;
var
  theme: TTheme;
  win: TWindow;
  root: TBox;
  pref: TPoint;
  cr: TRect;
begin
  theme := TSystem7Theme.Create;
  win := TWindow.Create(theme, 'Fit', [], 100, 100);   { a deliberately wrong size }
  root := TBox.Create(win.Content, bdColumn);
  root.AlignFill := True;
  root.Pad := PgPad;      { 16 }
  root.Gap := PgGap;      { 12 }
  Leaf(root, 40, 20);
  Leaf(root, 60, 30);
  { preferred: cross max 60, main 20+30+gap 12 = 62, plus pad 16 each side }
  pref := root.Measure(cv);
  Check((pref.X = 92) and (pref.Y = 94), 'fit: the root box measures its content plus padding');

  win.FitContent(cv);
  cr := win.ContentRect;
  Check((RectW(cr) = pref.X) and (RectH(cr) = pref.Y),
        'fit: the content area ends up equal to the content preferred size');
  { the window grew past the wrong 100x100 start to hold the content and chrome }
  Check(RectH(win.Bounds) > RectH(cr), 'fit: the window is taller than its content by the chrome');

  win.FitContent(cv, 300, 0);
  Check(RectW(win.Bounds) = 300, 'fit: minWidth floors the window width');
  win.Free;
  theme.Free;
end;

begin
  cv := TStubCanvas.Create;
  TestRow;
  TestPack;
  TestGrow;
  TestColumnStretch;
  TestNested;
  TestPerSidePad;
  TestGroupBox;
  TestPanel;
  TestMeasure;
  TestLabelMeasure;
  TestAbsoluteUntouched;
  TestFitContent;
  cv.Free;

  if failures = 0 then
    WriteLn('all layout checks passed')
  else
    WriteLn(failures, ' layout check(s) failed');
  Halt(Ord(failures <> 0));
end.
