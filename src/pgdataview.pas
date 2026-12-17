{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgdataview;

{** The model-driven data views: the selectable list, the sortable table, the
  tree outline, and the icon view. Each is built on the scroll area. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgtheme, pgwidget, pgscroll, pgtextentry;

type
  {** A scrolling list of selectable text rows. A click selects a row and fires
    OnSelect; a click on the already-selected row, or Return, fires OnActivate;
    the arrow keys move the selection and keep it in view. }
  TList = class(TScrollArea)
  private
    FItems:    array of String;
    FSelected: LongInt;
    FRowH:     LongInt;
    procedure Activate;
    procedure EnsureSelectedVisible;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    procedure AddItem(const s: String);
    procedure Clear;
    function Count: LongInt;
    function ItemText(i: LongInt): String;
    procedure SetSelected(v: LongInt);
    {** clear the selection so no row is highlighted; the next click on any row is
      a change and fires OnSelect. }
    procedure Deselect;
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    property Selected: LongInt read FSelected write SetSelected;
  end;

  {** One table column: a title, a base width, a grow share of the leftover width,
    an alignment, and whether it sorts as a number rather than as text. }
  TTableColumn = record
    Title:   String;
    Width:   LongInt;
    Grow:    LongInt;
    Align:   TColAlign;
    Numeric: Boolean;
  end;

  {** One table row: its cells, a stable identity that a sort preserves, and a
    caller tag. }
  TTableRow = record
    Cells: array of String;
    Id:    LongInt;
    Tag:   LongInt;
  end;

  {** A model-driven table: titled columns over a scrolling body of rows.

    Add columns with AddColumn (a fixed width, a grow share, an alignment, and a
    numeric-sort flag) and rows with AddRow. A click on a header sorts by that
    column and clicking it again reverses the order; the sort is numeric when the
    column is numeric, otherwise by text. Selection is tracked by a row's stable
    identity, so it follows the row across a sort rather than staying on an index.
    A click selects a row and fires OnSelect; a click on the selected row, or
    Return, fires OnActivate; the arrow keys move the selection. It is built on the
    scroll area, with the header in the fixed band the area reserves. }
  TTable = class(TScrollArea)
  private
    FCols:    array of TTableColumn;
    FRows:    array of TTableRow;    { in display order }
    FColX:    array of LongInt;      { cached left edges, one past the last }
    FRowH:    LongInt;
    FHeaderH: LongInt;
    FSelId:   LongInt;               { selected row's Id, or -1 }
    FNextId:  LongInt;
    FSortCol: LongInt;               { -1 for unsorted }
    FSortAsc: Boolean;
    FLastW:   LongInt;
    procedure ComputeCols(w: LongInt);
    function SelIndex: LongInt;
    procedure Activate;
    procedure EnsureSelectedVisible;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure LayoutContent(const vp: TRect; cv: TCanvas); override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
    function HeaderExtent: LongInt; override;
    procedure PaintHeader(cv: TCanvas; theme: TTheme; const hr: TRect); override;
  public
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    {** add a column; returns its index. }
    function AddColumn(const aTitle: String; aWidth: LongInt; aGrow: LongInt = 0;
                       aAlign: TColAlign = caLeft; aNumeric: Boolean = False): LongInt;
    {** add a row of cell strings; returns the row's stable Id. }
    function AddRow(const cells: array of String): LongInt;
    procedure Clear;
    function RowCount: LongInt;
    function ColumnCount: LongInt;
    {** the cell text at a display row and column. }
    function CellAt(row, col: LongInt): String;
    {** the stable Id of a display row, or -1 out of range. }
    function RowId(row: LongInt): LongInt;
    {** a row's caller tag, set and read by its stable Id. }
    procedure SetRowTag(id, tag: LongInt);
    function RowTag(id: LongInt): LongInt;
    {** sort by a column, reversing the order if already sorted on it. }
    procedure SortBy(col: LongInt);
    {** select the row with this Id (or -1 for none), firing OnSelect. }
    procedure SelectId(id: LongInt);
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    {** the selected row's stable Id, or -1. }
    property Selected: LongInt read FSelId write SelectId;
    { the sorted column, or -1; read-only. }
    property SortColumn: LongInt read FSortCol;
    property SortAscending: Boolean read FSortAsc;
  end;
  {** One node of a tree outline: a caption, a caller tag, an expanded flag, and
    child nodes. AddChild appends a child and returns it. The tree owns the whole
    node graph and frees it. }
  TTreeNode = class
  private
    FChildren: array of TTreeNode;
    FParent:   TTreeNode;
  public
    Caption:  String;
    Tag:      LongInt;
    Expanded: Boolean;
    destructor Destroy; override;
    function AddChild(const ACaption: String): TTreeNode;
    function ChildCount: LongInt;
    function Child(i: LongInt): TTreeNode;
    function HasChildren: Boolean;
    property Parent: TTreeNode read FParent;
  end;

  {** A tree outline: an indented list of nodes with disclosure twisties.

    Build it by adding nodes under Root (a hidden node whose children are the top
    level). A click on a node's twisty expands or collapses it; a click on the row
    selects it and fires OnSelect, a click on the selected row or Return fires
    OnActivate. The arrow keys move the selection; Right expands a collapsed node
    or steps into its first child, and Left collapses an expanded node or steps out
    to its parent. It is built on the scroll area, flattening the expanded nodes
    into the scrolling body, and tracks selection by node identity so it survives
    an expand or collapse. }
  TTree = class(TScrollArea)
  private
    FRoot:    TTreeNode;
    FFlatNodes: array of TTreeNode;
    FDepth:   array of LongInt;
    FRowH:    LongInt;
    FIndent:  LongInt;
    FTwistW:  LongInt;
    FSelNode: TTreeNode;
    procedure Flatten;
    procedure AddSubtree(n: TTreeNode; depth: LongInt);
    function SelIndex: LongInt;
    procedure Activate;
    procedure EnsureSelectedVisible;
    procedure Toggle(n: TTreeNode);
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    destructor Destroy; override;
    procedure Clear;
    {** rebuild the flattened visible list after changing the tree directly. }
    procedure Refresh;
    {** the number of currently visible (expanded-into) rows. }
    function VisibleCount: LongInt;
    {** select a node (or nil for none), firing OnSelect. }
    procedure SelectNode(n: TTreeNode);
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    {** the hidden root; add top-level nodes as its children. }
    property Root: TTreeNode read FRoot;
    {** the selected node, or nil. }
    property Selected: TTreeNode read FSelNode write SelectNode;
  end;
  {** One item in an icon view: a caption, an icon glyph, a caller tag, and whether
    it is selected. }
  TIconItem = record
    Name:     String;
    Glyph:    TIconGlyph;
    Tag:      LongInt;
    Selected: Boolean;
  end;

  {** An icon view: a grid of labelled icon tiles over a scrolling body.

    Add items with AddItem. A click selects one tile and clears the rest; Shift or
    Ctrl with the click toggles a tile into the selection; a drag on the empty
    background rubber-bands a rectangle and selects the tiles it covers. A double
    click on a tile, or Return, fires OnActivate (open). The arrow keys move a
    single selection around the grid. BeginRename opens an inline editor over a
    tile's label, over the text engine; Return commits and fires OnRename, Escape
    cancels, and a click elsewhere commits. It is built on the scroll area and lays
    the tiles out in as many columns as the width allows. }
  TIconView = class(TScrollArea)
  private
    FItems:    array of TIconItem;
    FTileW:    LongInt;
    FTileH:    LongInt;
    FScale:    LongInt;
    FCols:     LongInt;
    FAnchor:   LongInt;           { last clicked index, for arrow moves }
    FBanding:  Boolean;
    FBandA:    TPoint;            { rubber band corners, in content coords }
    FBandB:    TPoint;
    FLastIdx:  LongInt;           { last clicked tile, for double-click }
    FLastTime: TDateTime;
    FEdit:     TTextField;
    FRenaming: Boolean;
    FRenameIx: LongInt;
    function ColsFor(w: LongInt): LongInt;
    function TileRect(i: LongInt): TRect;      { content-local }
    function IndexAt(cx, cy: LongInt): LongInt; { content-local point }
    procedure SelectOnly(i: LongInt);
    procedure BandSelect;
    procedure CommitRename;
    procedure CancelRename;
    procedure Activate;
  protected
    function ContentExtent(cv: TCanvas): LongInt; override;
    procedure LayoutContent(const vp: TRect; cv: TCanvas); override;
    procedure PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect); override;
  public
    OnSelect:   TNotifyProc;
    OnActivate: TNotifyProc;
    OnRename:   TNotifyProc;
    constructor Create(AParent: TWidget; ATheme: TTheme);
    destructor Destroy; override;
    function AddItem(const name: String; const g: TIconGlyph; tag: LongInt = 0): LongInt;
    procedure Clear;
    function Count: LongInt;
    function ItemName(i: LongInt): String;
    function ItemTag(i: LongInt): LongInt;
    function IsSelected(i: LongInt): Boolean;
    {** the first selected tile, or -1. }
    function SelectedIndex: LongInt;
    procedure SelectIndex(i: LongInt);
    {** open an inline editor over tile i's label. }
    procedure BeginRename(i: LongInt);
    function Renaming: Boolean;
    function AcceptsFocus: Boolean; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    procedure OnMouseMove(var e: TUIEvent); override;
    procedure OnMouseUp(var e: TUIEvent); override;
    procedure OnKeyDown(var e: TUIEvent); override;
    procedure OnTextInput(var e: TUIEvent); override;
  end;

implementation

uses
  SysUtils;

{ ---- TList ---- }

const
  ListPad = 2;   { inset of the rows inside the viewport }

constructor TList.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FSelected := -1;
  FRowH := 16;
end;

procedure TList.AddItem(const s: String);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := s;
  if FSelected < 0 then FSelected := 0;
end;

procedure TList.Clear;
begin
  SetLength(FItems, 0);
  FSelected := -1;
end;

function TList.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TList.ItemText(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemText := FItems[i] else ItemText := '';
end;

function TList.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

function TList.ContentExtent(cv: TCanvas): LongInt;
begin
  FRowH := cv.TextHeight + 4;
  if FRowH < 8 then FRowH := 16;
  ContentExtent := Length(FItems) * FRowH + 2 * ListPad;
end;

procedure TList.EnsureSelectedVisible;
var
  rowTop, vpH: LongInt;
begin
  if FSelected < 0 then exit;
  rowTop := ListPad + FSelected * FRowH;
  vpH := RectH(AbsRect);
  if rowTop < FScrollY then ScrollTo(rowTop)
  else if rowTop + FRowH > FScrollY + vpH then ScrollTo(rowTop + FRowH - vpH);
end;

procedure TList.SetSelected(v: LongInt);
begin
  if v < 0 then v := 0;
  if v > High(FItems) then v := High(FItems);
  if v <> FSelected then begin
    FSelected := v;
    EnsureSelectedVisible;
    if Assigned(OnSelect) then OnSelect(Self);
  end;
end;

procedure TList.Deselect;
begin
  FSelected := -1;
end;

procedure TList.Activate;
begin
  if (FSelected >= 0) and Assigned(OnActivate) then OnActivate(Self);
end;

procedure TList.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TList.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  i, rowY, th, textLeft: LongInt;
begin
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  textLeft := vp.Left + ListPad + 2;
  for i := 0 to High(FItems) do begin
    rowY := vp.Top + ListPad - FScrollY + i * FRowH;
    if rowY + FRowH < vp.Top then continue;
    if rowY > vp.Bottom then break;
    if i = FSelected then begin
      cv.FillRect(Rect(vp.Left, rowY, vp.Right, rowY + FRowH), theme.SelectionBg);
      cv.DrawText(textLeft, rowY + (FRowH - th) div 2, FItems[i], theme.SelectedTextInk);
    end else
      cv.DrawText(textLeft, rowY + (FRowH - th) div 2, FItems[i], theme.TextInk);
  end;
end;

procedure TList.OnMouseDown(var e: TUIEvent);
var
  row: LongInt;
begin
  if not FEnabled then exit;
  row := (e.Pos.Y - AbsRect.Top - ListPad + FScrollY) div FRowH;
  if (row < 0) or (row > High(FItems)) then exit;
  if row = FSelected then Activate
  else SetSelected(row);
end;

procedure TList.OnKeyDown(var e: TUIEvent);
begin
  if not FEnabled then exit;
  case e.Key of
    UIKeyArrowUp:   begin SetSelected(FSelected - 1); e.Handled := True; end;
    UIKeyArrowDown: begin SetSelected(FSelected + 1); e.Handled := True; end;
    UIKeyReturn:    begin Activate; e.Handled := True; end;
  end;
end;

{ ---- TTable ---- }

const
  TablePad = 4;   { cell text inset }

constructor TTable.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FRowH := 16;
  FHeaderH := 20;
  FSelId := -1;
  FNextId := 1;
  FSortCol := -1;
  FSortAsc := True;
  FLastW := -1;
end;

function TTable.AddColumn(const aTitle: String; aWidth: LongInt; aGrow: LongInt;
  aAlign: TColAlign; aNumeric: Boolean): LongInt;
begin
  SetLength(FCols, Length(FCols) + 1);
  with FCols[High(FCols)] do begin
    Title := aTitle; Width := aWidth; Grow := aGrow;
    Align := aAlign; Numeric := aNumeric;
  end;
  FLastW := -1;    { force a recompute of the edges }
  AddColumn := High(FCols);
end;

function TTable.AddRow(const cells: array of String): LongInt;
var
  i, n: LongInt;
begin
  n := Length(FRows);
  SetLength(FRows, n + 1);
  SetLength(FRows[n].Cells, Length(cells));
  for i := 0 to High(cells) do FRows[n].Cells[i] := cells[i];
  FRows[n].Id := FNextId;
  FRows[n].Tag := FNextId;
  Inc(FNextId);
  if FSelId < 0 then FSelId := FRows[n].Id;
  AddRow := FRows[n].Id;
end;

procedure TTable.Clear;
begin
  SetLength(FRows, 0);
  FSelId := -1;
end;

function TTable.RowCount: LongInt;
begin
  RowCount := Length(FRows);
end;

function TTable.ColumnCount: LongInt;
begin
  ColumnCount := Length(FCols);
end;

function TTable.CellAt(row, col: LongInt): String;
begin
  CellAt := '';
  if (row < 0) or (row > High(FRows)) then exit;
  if (col < 0) or (col > High(FRows[row].Cells)) then exit;
  CellAt := FRows[row].Cells[col];
end;

function TTable.RowId(row: LongInt): LongInt;
begin
  if (row >= 0) and (row <= High(FRows)) then RowId := FRows[row].Id
  else RowId := -1;
end;

procedure TTable.SetRowTag(id, tag: LongInt);
var
  i: LongInt;
begin
  for i := 0 to High(FRows) do
    if FRows[i].Id = id then begin FRows[i].Tag := tag; exit; end;
end;

function TTable.RowTag(id: LongInt): LongInt;
var
  i: LongInt;
begin
  RowTag := 0;
  for i := 0 to High(FRows) do
    if FRows[i].Id = id then exit(FRows[i].Tag);
end;

function TTable.SelIndex: LongInt;
var
  i: LongInt;
begin
  SelIndex := -1;
  if FSelId < 0 then exit;
  for i := 0 to High(FRows) do
    if FRows[i].Id = FSelId then exit(i);
end;

procedure TTable.ComputeCols(w: LongInt);
var
  c, totFixed, totGrow, extra, give, x: LongInt;
begin
  SetLength(FColX, Length(FCols) + 1);
  totFixed := 0; totGrow := 0;
  for c := 0 to High(FCols) do begin
    Inc(totFixed, FCols[c].Width);
    Inc(totGrow, FCols[c].Grow);
  end;
  extra := w - totFixed;
  if extra < 0 then extra := 0;
  x := 0;
  FColX[0] := 0;
  for c := 0 to High(FCols) do begin
    give := 0;
    if (totGrow > 0) and (FCols[c].Grow > 0) then
      give := (extra * FCols[c].Grow) div totGrow;
    Inc(x, FCols[c].Width + give);
    FColX[c + 1] := x;
  end;
  { let the last column take any rounding slack so the edges reach w }
  if (Length(FCols) > 0) and (totGrow > 0) and (FColX[High(FColX)] < w) then
    FColX[High(FColX)] := w;
  FLastW := w;
end;

function TTable.ContentExtent(cv: TCanvas): LongInt;
begin
  FRowH := cv.TextHeight + 4;
  if FRowH < 8 then FRowH := 16;
  ContentExtent := Length(FRows) * FRowH;
end;

procedure TTable.LayoutContent(const vp: TRect; cv: TCanvas);
begin
  ComputeCols(RectW(vp));
end;

function TTable.HeaderExtent: LongInt;
begin
  HeaderExtent := FHeaderH;
end;

function TTable.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TTable.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TTable.PaintHeader(cv: TCanvas; theme: TTheme; const hr: TRect);
var
  c: LongInt;
  cell: TRect;
begin
  if Length(FColX) <> Length(FCols) + 1 then ComputeCols(RectW(hr));
  for c := 0 to High(FCols) do begin
    cell := Rect(hr.Left + FColX[c], hr.Top, hr.Left + FColX[c + 1], hr.Bottom);
    theme.DrawHeaderCell(cv, cell, FCols[c].Title, c = FSortCol, FSortAsc);
  end;
end;

procedure TTable.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  i, c, rowY, th, cellL, cellR, tx, tw: LongInt;
  sel: LongInt;
  txt: String;
  ink: TColor;
begin
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  sel := SelIndex;
  for i := 0 to High(FRows) do begin
    rowY := vp.Top - FScrollY + i * FRowH;
    if rowY + FRowH < vp.Top then continue;
    if rowY > vp.Bottom then break;
    if i = sel then begin
      cv.FillRect(Rect(vp.Left, rowY, vp.Right, rowY + FRowH), theme.SelectionBg);
      ink := theme.SelectedTextInk;
    end else
      ink := theme.TextInk;
    for c := 0 to High(FCols) do begin
      if c > High(FRows[i].Cells) then break;
      txt := FRows[i].Cells[c];
      cellL := vp.Left + FColX[c];
      cellR := vp.Left + FColX[c + 1];
      tw := cv.TextWidth(txt);
      case FCols[c].Align of
        caRight:  tx := cellR - TablePad - tw;
        caCenter: tx := cellL + (cellR - cellL - tw) div 2;
      else
        tx := cellL + TablePad;
      end;
      cv.DrawText(tx, rowY + (FRowH - th) div 2, txt, ink);
    end;
  end;
end;

procedure TTable.EnsureSelectedVisible;
var
  idx, rowTop, bodyH: LongInt;
begin
  idx := SelIndex;
  if idx < 0 then exit;
  rowTop := idx * FRowH;
  bodyH := RectH(AbsRect) - FHeaderH;
  if rowTop < FScrollY then ScrollTo(rowTop)
  else if rowTop + FRowH > FScrollY + bodyH then ScrollTo(rowTop + FRowH - bodyH);
end;

procedure TTable.SelectId(id: LongInt);
begin
  if id <> FSelId then begin
    FSelId := id;
    EnsureSelectedVisible;
    if Assigned(OnSelect) then OnSelect(Self);
  end;
end;

procedure TTable.Activate;
begin
  if (FSelId >= 0) and Assigned(OnActivate) then OnActivate(Self);
end;

procedure TTable.SortBy(col: LongInt);
var
  n, i, k, lo, mid, hi, a, b, width: LongInt;
  numeric: Boolean;
  nkey:   array of Double;
  skey:   array of String;
  idx, tmp: array of LongInt;
  sorted: array of TTableRow;
  cell:   String;

  { Compare two rows by their precomputed keys, in the current direction. A
    return of zero means equal, and the merge below then keeps the earlier row
    first, so the sort is stable. }
  function RawCmp(ra, rb: LongInt): LongInt;
  var
    r: LongInt;
  begin
    if numeric then begin
      if nkey[ra] < nkey[rb] then r := -1
      else if nkey[ra] > nkey[rb] then r := 1
      else r := 0;
    end else
      r := CompareText(skey[ra], skey[rb]);
    if FSortAsc then RawCmp := r else RawCmp := -r;
  end;

begin
  if (col < 0) or (col > High(FCols)) then exit;
  if col = FSortCol then FSortAsc := not FSortAsc
  else begin FSortCol := col; FSortAsc := True; end;

  n := Length(FRows);
  if n < 2 then exit;

  { extract the sort key of each row once, so a comparison is a plain compare and
    a numeric cell is parsed a single time rather than on every comparison. }
  numeric := FCols[col].Numeric;
  if numeric then SetLength(nkey, n) else SetLength(skey, n);
  for i := 0 to n - 1 do begin
    cell := '';
    if col <= High(FRows[i].Cells) then cell := FRows[i].Cells[col];
    if numeric then nkey[i] := StrToFloatDef(cell, 0)
    else skey[i] := cell;
  end;

  { stable bottom-up merge sort of an index array: O(n log n) comparisons, and
    equal keys keep their prior order in either direction. }
  SetLength(idx, n);
  SetLength(tmp, n);
  for i := 0 to n - 1 do idx[i] := i;
  width := 1;
  while width < n do begin
    i := 0;
    while i < n do begin
      lo := i;
      mid := i + width;       if mid > n then mid := n;
      hi := i + 2 * width;    if hi > n then hi := n;
      a := lo; b := mid; k := lo;
      while (a < mid) and (b < hi) do begin
        if RawCmp(idx[a], idx[b]) <= 0 then begin tmp[k] := idx[a]; Inc(a); end
        else begin tmp[k] := idx[b]; Inc(b); end;
        Inc(k);
      end;
      while a < mid do begin tmp[k] := idx[a]; Inc(a); Inc(k); end;
      while b < hi  do begin tmp[k] := idx[b]; Inc(b); Inc(k); end;
      i := i + 2 * width;
    end;
    for k := 0 to n - 1 do idx[k] := tmp[k];
    width := width * 2;
  end;

  { rebuild the display order from the sorted indices. }
  SetLength(sorted, n);
  for i := 0 to n - 1 do sorted[i] := FRows[idx[i]];
  FRows := sorted;
end;

procedure TTable.OnMouseDown(var e: TUIEvent);
var
  ar: TRect;
  localX, c, row: LongInt;
begin
  if not FEnabled then exit;
  ar := AbsRect;
  if e.Pos.Y < ar.Top + FHeaderH then begin
    { a header click sorts by the column under the pointer }
    localX := e.Pos.X - ar.Left;
    for c := 0 to High(FCols) do
      if (localX >= FColX[c]) and (localX < FColX[c + 1]) then begin
        SortBy(c);
        EnsureSelectedVisible;
        exit;
      end;
    exit;
  end;
  row := (e.Pos.Y - (ar.Top + FHeaderH) + FScrollY) div FRowH;
  if (row < 0) or (row > High(FRows)) then exit;
  if row = SelIndex then Activate
  else SelectId(FRows[row].Id);
end;

procedure TTable.OnKeyDown(var e: TUIEvent);
var
  idx: LongInt;
begin
  if not FEnabled then exit;
  idx := SelIndex;
  case e.Key of
    UIKeyArrowUp:
      begin
        if idx > 0 then SelectId(FRows[idx - 1].Id);
        e.Handled := True;
      end;
    UIKeyArrowDown:
      begin
        if (idx >= 0) and (idx < High(FRows)) then SelectId(FRows[idx + 1].Id);
        e.Handled := True;
      end;
    UIKeyReturn:
      begin Activate; e.Handled := True; end;
  end;
end;

{ ---- TTreeNode ---- }

destructor TTreeNode.Destroy;
var
  i: LongInt;
begin
  for i := 0 to High(FChildren) do FChildren[i].Free;
  inherited Destroy;
end;

function TTreeNode.AddChild(const ACaption: String): TTreeNode;
var
  n: TTreeNode;
begin
  n := TTreeNode.Create;
  n.Caption := ACaption;
  n.FParent := Self;
  SetLength(FChildren, Length(FChildren) + 1);
  FChildren[High(FChildren)] := n;
  AddChild := n;
end;

function TTreeNode.ChildCount: LongInt;
begin
  ChildCount := Length(FChildren);
end;

function TTreeNode.Child(i: LongInt): TTreeNode;
begin
  Child := FChildren[i];
end;

function TTreeNode.HasChildren: Boolean;
begin
  HasChildren := Length(FChildren) > 0;
end;

{ ---- TTree ---- }

const
  TreePad = 2;   { inset of the rows inside the viewport }

constructor TTree.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FRoot := TTreeNode.Create;
  FRoot.Expanded := True;
  FRowH := 16;
  FIndent := 16;
  FTwistW := 14;
  FSelNode := nil;
end;

destructor TTree.Destroy;
begin
  FRoot.Free;
  inherited Destroy;
end;

procedure TTree.Clear;
begin
  FRoot.Free;
  FRoot := TTreeNode.Create;
  FRoot.Expanded := True;
  FSelNode := nil;
  SetLength(FFlatNodes, 0);
  SetLength(FDepth, 0);
end;

procedure TTree.AddSubtree(n: TTreeNode; depth: LongInt);
var
  i: LongInt;
begin
  SetLength(FFlatNodes, Length(FFlatNodes) + 1);
  SetLength(FDepth, Length(FDepth) + 1);
  FFlatNodes[High(FFlatNodes)] := n;
  FDepth[High(FDepth)] := depth;
  if n.Expanded then
    for i := 0 to n.ChildCount - 1 do AddSubtree(n.Child(i), depth + 1);
end;

procedure TTree.Flatten;
var
  i: LongInt;
begin
  SetLength(FFlatNodes, 0);
  SetLength(FDepth, 0);
  for i := 0 to FRoot.ChildCount - 1 do AddSubtree(FRoot.Child(i), 0);
  if (FSelNode = nil) and (Length(FFlatNodes) > 0) then FSelNode := FFlatNodes[0];
end;

procedure TTree.Refresh;
begin
  Flatten;
end;

function TTree.VisibleCount: LongInt;
begin
  VisibleCount := Length(FFlatNodes);
end;

function TTree.SelIndex: LongInt;
var
  i: LongInt;
begin
  SelIndex := -1;
  if FSelNode = nil then exit;
  for i := 0 to High(FFlatNodes) do
    if FFlatNodes[i] = FSelNode then exit(i);
end;

function TTree.ContentExtent(cv: TCanvas): LongInt;
begin
  Flatten;
  FRowH := cv.TextHeight + 4;
  if FRowH < 8 then FRowH := 16;
  ContentExtent := Length(FFlatNodes) * FRowH + 2 * TreePad;
end;

function TTree.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TTree.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TTree.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  i, rowY, th, x, textLeft: LongInt;
  sel: LongInt;
  n: TTreeNode;
  ink: TColor;
begin
  th := cv.TextHeight;
  if th <= 0 then th := 12;
  sel := SelIndex;
  for i := 0 to High(FFlatNodes) do begin
    rowY := vp.Top + TreePad - FScrollY + i * FRowH;
    if rowY + FRowH < vp.Top then continue;
    if rowY > vp.Bottom then break;
    n := FFlatNodes[i];
    x := vp.Left + TreePad + FDepth[i] * FIndent;
    textLeft := x + FTwistW + 2;
    if i = sel then begin
      cv.FillRect(Rect(vp.Left, rowY, vp.Right, rowY + FRowH), theme.SelectionBg);
      ink := theme.SelectedTextInk;
    end else
      ink := theme.TextInk;
    if n.HasChildren then
      theme.DrawTwisty(cv, Rect(x, rowY, x + FTwistW, rowY + FRowH), n.Expanded, ink);
    cv.DrawText(textLeft, rowY + (FRowH - th) div 2, n.Caption, ink);
  end;
end;

procedure TTree.EnsureSelectedVisible;
var
  idx, rowTop, vpH: LongInt;
begin
  idx := SelIndex;
  if idx < 0 then exit;
  rowTop := TreePad + idx * FRowH;
  vpH := RectH(AbsRect);
  if rowTop < FScrollY then ScrollTo(rowTop)
  else if rowTop + FRowH > FScrollY + vpH then ScrollTo(rowTop + FRowH - vpH);
end;

procedure TTree.SelectNode(n: TTreeNode);
begin
  if n <> FSelNode then begin
    FSelNode := n;
    EnsureSelectedVisible;
    if Assigned(OnSelect) then OnSelect(Self);
  end;
end;

procedure TTree.Activate;
begin
  if (FSelNode <> nil) and Assigned(OnActivate) then OnActivate(Self);
end;

procedure TTree.Toggle(n: TTreeNode);
begin
  if not n.HasChildren then exit;
  n.Expanded := not n.Expanded;
  Flatten;
end;

procedure TTree.OnMouseDown(var e: TUIEvent);
var
  row, x, localX: LongInt;
  n: TTreeNode;
begin
  if not FEnabled then exit;
  row := (e.Pos.Y - AbsRect.Top - TreePad + FScrollY) div FRowH;
  if (row < 0) or (row > High(FFlatNodes)) then exit;
  n := FFlatNodes[row];
  x := TreePad + FDepth[row] * FIndent;
  localX := e.Pos.X - AbsRect.Left;
  if n.HasChildren and (localX >= x) and (localX < x + FTwistW) then begin
    Toggle(n);
    exit;
  end;
  if n = FSelNode then Activate
  else SelectNode(n);
end;

procedure TTree.OnKeyDown(var e: TUIEvent);
var
  idx: LongInt;
  n: TTreeNode;
begin
  if not FEnabled then exit;
  idx := SelIndex;
  if idx < 0 then exit;
  n := FFlatNodes[idx];
  case e.Key of
    UIKeyArrowUp:
      begin
        if idx > 0 then SelectNode(FFlatNodes[idx - 1]);
        e.Handled := True;
      end;
    UIKeyArrowDown:
      begin
        if idx < High(FFlatNodes) then SelectNode(FFlatNodes[idx + 1]);
        e.Handled := True;
      end;
    UIKeyArrowRight:
      begin
        if n.HasChildren and (not n.Expanded) then Toggle(n)
        else if n.HasChildren and (idx < High(FFlatNodes)) then
          SelectNode(FFlatNodes[idx + 1]);
        e.Handled := True;
      end;
    UIKeyArrowLeft:
      begin
        if n.HasChildren and n.Expanded then Toggle(n)
        else if (n.Parent <> nil) and (n.Parent <> FRoot) then
          SelectNode(n.Parent);
        e.Handled := True;
      end;
    UIKeyReturn:
      begin Activate; e.Handled := True; end;
  end;
end;

{ ---- TIconView ---- }

constructor TIconView.Create(AParent: TWidget; ATheme: TTheme);
begin
  inherited Create(AParent, ATheme);
  FScale := 2;
  FTileW := 78;
  FTileH := 58;
  FCols := 1;
  FAnchor := -1;
  FLastIdx := -1;
  FRenaming := False;
  FEdit := TTextField.Create(nil, ATheme, 0, 0, FTileW, 20);
end;

destructor TIconView.Destroy;
begin
  FEdit.Free;
  inherited Destroy;
end;

function TIconView.AddItem(const name: String; const g: TIconGlyph; tag: LongInt): LongInt;
var
  n: LongInt;
begin
  n := Length(FItems);
  SetLength(FItems, n + 1);
  FItems[n].Name := name;
  FItems[n].Glyph := g;
  FItems[n].Tag := tag;
  FItems[n].Selected := False;
  AddItem := n;
end;

procedure TIconView.Clear;
begin
  SetLength(FItems, 0);
  FAnchor := -1;
  FLastIdx := -1;
  CancelRename;
end;

function TIconView.Count: LongInt;
begin
  Count := Length(FItems);
end;

function TIconView.ItemName(i: LongInt): String;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemName := FItems[i].Name else ItemName := '';
end;

function TIconView.ItemTag(i: LongInt): LongInt;
begin
  if (i >= 0) and (i <= High(FItems)) then ItemTag := FItems[i].Tag else ItemTag := 0;
end;

function TIconView.IsSelected(i: LongInt): Boolean;
begin
  IsSelected := (i >= 0) and (i <= High(FItems)) and FItems[i].Selected;
end;

function TIconView.SelectedIndex: LongInt;
var
  i: LongInt;
begin
  SelectedIndex := -1;
  for i := 0 to High(FItems) do
    if FItems[i].Selected then exit(i);
end;

function TIconView.ColsFor(w: LongInt): LongInt;
begin
  ColsFor := w div FTileW;
  if ColsFor < 1 then ColsFor := 1;
end;

function TIconView.TileRect(i: LongInt): TRect;
var
  col, row: LongInt;
begin
  col := i mod FCols;
  row := i div FCols;
  TileRect := Rect(col * FTileW, row * FTileH,
                   col * FTileW + FTileW, row * FTileH + FTileH);
end;

function TIconView.IndexAt(cx, cy: LongInt): LongInt;
var
  col, row, i: LongInt;
begin
  IndexAt := -1;
  if (cx < 0) or (cy < 0) then exit;
  col := cx div FTileW;
  if col >= FCols then exit;
  row := cy div FTileH;
  i := row * FCols + col;
  if (i >= 0) and (i <= High(FItems)) then IndexAt := i;
end;

procedure TIconView.SelectOnly(i: LongInt);
var
  k: LongInt;
begin
  for k := 0 to High(FItems) do FItems[k].Selected := k = i;
  FAnchor := i;
  if Assigned(OnSelect) then OnSelect(Self);
end;

procedure TIconView.SelectIndex(i: LongInt);
begin
  SelectOnly(i);
end;

procedure TIconView.BandSelect;
var
  i: LongInt;
  band, ov: TRect;
begin
  band := Rect(FBandA.X, FBandA.Y, FBandB.X, FBandB.Y);
  if band.Right < band.Left then begin i := band.Left; band.Left := band.Right; band.Right := i; end;
  if band.Bottom < band.Top then begin i := band.Top; band.Top := band.Bottom; band.Bottom := i; end;
  for i := 0 to High(FItems) do begin
    ov := IntersectRect(TileRect(i), band);
    FItems[i].Selected := (RectW(ov) > 0) and (RectH(ov) > 0);
  end;
  if Assigned(OnSelect) then OnSelect(Self);
end;

procedure TIconView.Activate;
begin
  if (SelectedIndex >= 0) and Assigned(OnActivate) then OnActivate(Self);
end;

function TIconView.ContentExtent(cv: TCanvas): LongInt;
var
  rows: LongInt;
begin
  FCols := ColsFor(RectW(FBounds) - Gutter);
  if Length(FItems) = 0 then exit(0);
  rows := (Length(FItems) + FCols - 1) div FCols;
  ContentExtent := rows * FTileH;
end;

procedure TIconView.LayoutContent(const vp: TRect; cv: TCanvas);
begin
  FCols := ColsFor(RectW(vp));
end;

function TIconView.AcceptsFocus: Boolean;
begin
  AcceptsFocus := True;
end;

procedure TIconView.Draw(cv: TCanvas; theme: TTheme);
begin
  theme.DrawField(cv, AbsRect, FEnabled and IsFocused);
end;

procedure TIconView.PaintContent(cv: TCanvas; theme: TTheme; const vp: TRect);
var
  i, sx, sy, th, labelY: LongInt;
  tr, band: TRect;
begin
  for i := 0 to High(FItems) do begin
    tr := TileRect(i);
    sy := vp.Top + tr.Top - FScrollY;
    if sy + FTileH < vp.Top then continue;
    if sy > vp.Bottom then break;
    sx := vp.Left + tr.Left;
    if FRenaming and (i = FRenameIx) then
      { draw the icon but leave the label to the editor below }
      theme.DrawIcon(cv, sx + (FTileW - FItems[i].Glyph.W * FScale) div 2, sy + 4,
                     FItems[i].Glyph, FScale, FItems[i].Selected)
    else
      theme.DrawTile(cv, Rect(sx, sy, sx + FTileW, sy + FTileH),
                     FItems[i].Name, FItems[i].Glyph, FScale, FItems[i].Selected);
  end;
  if FBanding then begin
    band := Rect(vp.Left + FBandA.X, vp.Top + FBandA.Y - FScrollY,
                 vp.Left + FBandB.X, vp.Top + FBandB.Y - FScrollY);
    cv.FrameRect(band, clBlack);
  end;
  if FRenaming then begin
    tr := TileRect(FRenameIx);
    th := cv.TextHeight;
    if th <= 0 then th := 12;
    sx := vp.Left + tr.Left;
    labelY := vp.Top + tr.Top - FScrollY + 4 + FScale * FItems[FRenameIx].Glyph.H + 1;
    FEdit.SetBounds(sx + 4, labelY - 3, sx + FTileW - 4, labelY - 3 + th + 6);
    FEdit.ForceFocus := True;
    FEdit.Paint(cv, theme);
  end;
end;

procedure TIconView.BeginRename(i: LongInt);
begin
  if (i < 0) or (i > High(FItems)) then exit;
  FRenaming := True;
  FRenameIx := i;
  FEdit.SetText(FItems[i].Name);
  FEdit.Edit.SelectAll;
end;

function TIconView.Renaming: Boolean;
begin
  Renaming := FRenaming;
end;

procedure TIconView.CommitRename;
begin
  if not FRenaming then exit;
  FItems[FRenameIx].Name := FEdit.Text;
  FRenaming := False;
  FEdit.ForceFocus := False;
  if Assigned(OnRename) then OnRename(Self);
end;

procedure TIconView.CancelRename;
begin
  FRenaming := False;
  FEdit.ForceFocus := False;
end;

procedure TIconView.OnMouseDown(var e: TUIEvent);
var
  cx, cy, idx: LongInt;
  now_: TDateTime;
begin
  if not FEnabled then exit;
  if FRenaming then begin
    if PtInRect(FEdit.AbsRect, e.Pos) then begin
      FEdit.OnMouseDown(e);
      exit;
    end;
    CommitRename;
  end;
  cx := e.Pos.X - AbsRect.Left;
  cy := e.Pos.Y - AbsRect.Top + FScrollY;
  idx := IndexAt(cx, cy);
  if idx >= 0 then begin
    now_ := Now;
    if (idx = FLastIdx) and ((now_ - FLastTime) * 86400 < 0.4) then begin
      Activate;
      FLastIdx := -1;
      exit;
    end;
    if e.Shift or e.Ctrl then begin
      FItems[idx].Selected := not FItems[idx].Selected;
      FAnchor := idx;
      if Assigned(OnSelect) then OnSelect(Self);
    end else
      SelectOnly(idx);
    FLastIdx := idx;
    FLastTime := now_;
  end else begin
    { a press on the background starts a rubber band }
    FBanding := True;
    FBandA := Pt(cx, cy);
    FBandB := FBandA;
    if not (e.Shift or e.Ctrl) then SelectOnly(-1);
  end;
end;

procedure TIconView.OnMouseMove(var e: TUIEvent);
begin
  if FRenaming then begin FEdit.OnMouseMove(e); exit; end;
  if FBanding then begin
    FBandB := Pt(e.Pos.X - AbsRect.Left, e.Pos.Y - AbsRect.Top + FScrollY);
    BandSelect;
  end;
end;

procedure TIconView.OnMouseUp(var e: TUIEvent);
begin
  if FRenaming then begin FEdit.OnMouseUp(e); exit; end;
  FBanding := False;
end;

procedure TIconView.OnKeyDown(var e: TUIEvent);
var
  idx, n: LongInt;
begin
  if not FEnabled then exit;
  if FRenaming then begin
    case e.Key of
      UIKeyEscape: begin CancelRename; e.Handled := True; end;
      UIKeyReturn: begin CommitRename; e.Handled := True; end;
    else
      FEdit.OnKeyDown(e);
    end;
    exit;
  end;
  idx := SelectedIndex;
  n := Length(FItems);
  case e.Key of
    UIKeyArrowLeft:  if idx > 0 then SelectOnly(idx - 1);
    UIKeyArrowRight: if (idx >= 0) and (idx < n - 1) then SelectOnly(idx + 1);
    UIKeyArrowUp:    if idx - FCols >= 0 then SelectOnly(idx - FCols);
    UIKeyArrowDown:  if (idx >= 0) and (idx + FCols < n) then SelectOnly(idx + FCols);
    UIKeyReturn:     Activate;
  else
    exit;
  end;
  e.Handled := True;
end;

procedure TIconView.OnTextInput(var e: TUIEvent);
begin
  if FRenaming then FEdit.OnTextInput(e);
end;

end.
