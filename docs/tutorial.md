# PGUI tutorial

This guide walks from a first window to writing your own widgets. It assumes you
can build the library (`make` from the repository root) and run a program on an X
display. The runnable programs in [`examples/`](../examples/) match the code here.

Contents:

1. [Quick start](#quick-start)
2. [Windows and simple widgets](#windows-and-simple-widgets)
3. [Layout: alignment and packing](#layout-alignment-and-packing)
4. [Events and callbacks](#events-and-callbacks)
5. [Menus](#menus)
6. [Dialogs and alerts](#dialogs-and-alerts)
7. [Multiple windows](#multiple-windows)
8. [Using the composites](#using-the-composites)
9. [Writing a custom widget](#writing-a-custom-widget)
10. [Writing a composite widget](#writing-a-composite-widget)

## Quick start

Every program follows the same shape: make a host, a theme, and an app; open a
window; add widgets to its content; run the event loop.

```pascal
program first;
{$mode objfpc}{$H+}
uses SysUtils, pgtheme, pghostsdl, pgfontnative, pgui, pgapp;

var
  host:  TSdlHost;
  theme: TTheme;
  app:   TApp;
  win:   TWindow;
begin
  host  := TSdlHost.Create(15);     { 15px text; the host finds a system font }
  if not host.Ready then begin
    WriteLn('no display, or no font found');
    host.Free; Halt(2);
  end;
  theme := TSystem7Theme.Create;
  app   := TApp.Create(host, theme);

  win := app.NewWindow('First', [wfClose, wfZoom, wfDrag], 320, 160);
  TLabel.Create(win.Content, 'Hello.', 16, 16);

  app.Run;                          { returns when the last window closes }

  app.Free; theme.Free; host.Free;
end.
```

The three objects are seams. `TSdlHost` is the native window host; it opens OS
windows and pumps their events. `TSystem7Theme` draws the chrome and controls.
`TApp` is the shell that ties a PGUI window to a host window and runs one event
loop across all of them. `host.Ready` is false when SDL or the font could not
start, so check it before going on.

The font size is the only argument to the host. There is no font path: the host
finds a system font through fontconfig, a vendored asset, or a common path. To
force one, set `PGUI_FONT` to a `.ttf` file before running.

## Windows and simple widgets

`app.NewWindow(title, flags, w, h)` opens a window and returns a `TWindow`. The
flags pick the chrome: `wfClose` a close box, `wfZoom` a zoom box, `wfGrow` a resize
grip, `wfDrag` a draggable title bar.

Add widgets to `win.Content`. The simplest take a parent, a caption, and a position:

```pascal
TLabel.Create(win.Content, 'A line of text.', 16, 16);

with TButton.Create(win.Content, 'OK', 16, 48, 80, 28) do
  OnClick := @OnOk;

chk := TCheckBox.Create(win.Content, theme, 'Enable', 16, 88);
chk.Checked := True;
```

The controls that draw through the theme take it as an argument. Here is the set:

| Widget | What it is |
|---|---|
| `TLabel` | a line of static text |
| `TButton` | a push button; `OnClick` fires on release inside it |
| `TCheckBox` | a labelled toggle; `Checked`, `OnChange` |
| `TRadioGroup` | a column of exclusive options; `AddItem`, `Selected` |
| `TSpinner` | a number box with steppers; `SetRange`, `Value` |
| `TSlider` | a value on a track; `SetRange`, `Value`, `OnChange` |
| `TTextField` | a single line of editable text; `Text`, `OnAccept` |
| `TTextArea` | a wrapping multi-line text box |
| `TList` | a scrolling list of selectable rows; `AddItem`, `OnSelect` |
| `TCombo` | a drop-down list in a closed box; `AddItem`, `Selected` |
| `TGroupBox` | a captioned, etched frame around a column of children |
| `TPanel` | a plain framed (or transparent) box |
| `TScrollView` | a scroll area whose content is a widget tree |
| `TTabView` | a tab strip over a set of panes |
| `TSplit` | two panes with a draggable sash |

If you position widgets by hand (giving `x, y, w, h`), they stay where you put
them. The next section replaces hand placement with a layout.

## Layout: alignment and packing

A widget reports a preferred size through `Measure`, and a parent places it with
`Arrange`. You rarely call these: `TWindow` runs the layout each frame, so a
container settles on its own. The container is `TBox`.

A box lays its children along one axis, a row (`bdRow`) or a column (`bdColumn`):

```pascal
col := TBox.Create(win.Content, bdColumn);
col.AlignFill := True;      { fill the window content on both axes }
col.Pad := 12;              { inset from the box edge }
col.Gap := 8;               { space between children }

TLabel.Create(col, 'Name', 0, 0);
TTextField.Create(col, theme, 0, 0, 200, 24);
```

The box has four knobs:

- **Pad** insets the children from the box edge. `PadLeft`, `PadTop`, `PadRight`,
  and `PadBottom` set one edge each; `Pad` sets all four.
- **Gap** is the space between adjacent children.
- **Pack** places the whole group along the main axis when it does not fill the box
  and nothing grows: `bpStart` (the default), `bpCenter`, or `bpEnd`.
- **Align** sizes and places each child across the minor axis: `baStart`,
  `baCenter`, `baEnd`, or `baStretch` (fill the minor axis).

Two per-child knobs control how a child takes extra space:

- **Grow** is a weight. Children with `Grow > 0` share the leftover main-axis space
  in proportion. A single `Grow := 1` child takes all the slack.
- **AlignFill** makes a child fill its box on both axes: it stretches across the
  minor axis whatever the box's `Align`, and takes a share of the leftover main-axis
  space as if it grew. A scroll view or a composite you want to fill a pane usually
  sets `AlignFill := True`.

A row of buttons pinned to the right, with a growing gap on the left, is a common
shape:

```pascal
row := TBox.Create(col, bdRow);
row.Gap := 10;
row.Pack := bpEnd;          { push the group to the right }
MakeButton(row, 'Cancel', @OnCancel);
MakeButton(row, 'OK', @OnOk);
```

Boxes nest: put a row inside a column, a column inside a pane. The `counter` and
`form` examples are built this way.

### Consistent spacing, and fitting the window to its content

Two rules keep the padding even across windows with different content. First, use
the standard spacing constants instead of picking numbers per window: `PgPad` (16)
is the inset from the window frame to its content, `PgGap` (12) is the space
between stacked groups, `PgGapSmall` (8) is a tighter gap between closely related
rows, and `PgButtonGap` (10) is the gap between buttons in a row. The dialogs use
these, so a hand-built window with the same constants matches them.

Second, size the window to its content rather than guessing. If the window is too
short, a column overflows and the bottom row (often the buttons) spills past the
edge and loses its padding. `TWindow.FitContent(cv)` measures the content and
resizes the window so its content area equals the content's preferred size, with
the outer padding intact. The usual shape:

```pascal
root := TBox.Create(win.Content, bdColumn);
root.AlignFill := True;
root.Pad := PgPad;
root.Gap := PgGap;
{ ...add the content... }
win.FitContent(cv);           { the window now fits, padding and all }
```

Pass `minWidth` or `minHeight` to keep the window at least that big, for a title
bar that needs room for its text and boxes. Dialogs and modals already size to
their content this way; `FitContent` gives a plain window the same behaviour.

A caution on sizing: a box reads each child's `Measure`. A control with text
(a label, a button) measures itself, but a plain container or a control you built
with fixed bounds may report a zero preferred size. Call `SetPreferred(w, h)` on
such a child so the box gives it room:

```pascal
btn := TButton.Create(row, 'OK', 0, 0, 80, 28);
btn.SetPreferred(80, 28);   { the box now reserves 80x28 for it }
```

## Events and callbacks

A callback is a plain procedure that takes the sender:

```pascal
procedure OnOk(sender: TWidget);
begin
  WriteLn('clicked');
end;
```

Wire it to the widget: `btn.OnClick := @OnOk;`. The common events are `OnClick`
(button), `OnChange` (a control's value changed), `OnSelect` and `OnActivate`
(list, tree, icon view), and `OnAccept` (Return in a text field).

To reach the widget that fired from inside a shared callback, stash a back pointer
in its `Data` field and cast it back:

```pascal
btn.Data := Self;
btn.OnClick := @OnButton;
...
procedure OnButton(sender: TWidget);
var owner: TMyThing;
begin
  owner := TMyThing(TWidget(sender).Data);
  ...
end;
```

The toolkit uses this pattern throughout, since the callbacks are plain procedures
rather than methods.

Keyboard focus moves with `Tab` and `Shift-Tab` between the focusable widgets in a
window, drawing a focus ring on the focused one; `Space` or `Return` presses a
focused button. A click focuses the widget under it.

## Menus

A window can carry a menu bar. Build the model, then hand it to the app:

```pascal
uses pgmenu;
...
procedure OnCommand(sender: TWidget; command: LongInt);
begin
  case command of
    cmdNew:  NewDocument;
    cmdQuit: app.Quit;
  end;
end;
...
bar := TMenuBar.Create;
m := bar.AddMenu('File');
m.AddItem('New', cmdNew);
m.AddSeparator;
m.AddItem('Quit', cmdQuit);
app.SetMenu(win, bar);
win.OnCommand := @OnCommand;
```

Each item carries an integer command. When the user picks it, the window's
`OnCommand` fires with that number. Define the command constants yourself.

The bar runs in one of two modes, set once at startup through `app.MenuMode`:
`mmFrame` draws it below each window's title bar (the default), and `mmTop` draws
one shared strip at the top that follows the active window. The user can also choose
the mode through the `menubar` key in the config file.

The bar takes the keyboard: `F10` focuses it, the arrow keys move through titles and
items, `Enter` chooses, and `Escape` backs out.

## Dialogs and alerts

An alert is a modal notice. It draws over the dimmed window until dismissed:

```pascal
notice := TNotice.Create(theme, 'Saved', 'Your changes were saved.', False);
notice.ShowModal(win);
```

The last argument adds a Cancel button. `OnOK` and `OnCancel` fire on the choice.
For a custom dialog, build a `TDialog`, add controls to its `Content` box, and add
buttons with `AddButton(caption, isDefault, isCancel)`:

```pascal
dlg := TDialog.Create(theme, 'Rename');
field := TTextField.Create(dlg.Content, theme, 0, 0, 200, 24);
field.SetPreferred(200, 24);
dlg.AddButton('Cancel', False, True);
ok := dlg.AddButton('OK', True, False);
ok.Data := dlg;
ok.OnClick := @OnRenameOk;    { read field.Text, then dlg.CloseModal }
dlg.ShowModal(win);
```

`ShowModal` returns at once: the dialog is pushed on the window's modal stack and
events route to it until it closes. Do the work in the button callbacks. Return
fires the default button, Escape the cancel button. Modals stack, so a dialog can
raise its own alert.

## Multiple windows

`app.NewWindow` can be called any time, so a program can open several windows; the
one event loop drives them all. A button or menu item that opens another window is
just a callback:

```pascal
procedure OnNewWindow(sender: TWidget);
begin
  app.NewWindow('Another', [wfClose, wfDrag], 240, 150);
end;
```

Close a window from code with `app.CloseWindow(win)`, or let the user click its
close box. The loop ends when the last window closes, or when a handler calls
`app.Quit`. The `gallery` example opens child windows from both a button and a menu.

## Using the composites

The larger components are widgets you drop into a window like any other. Two read a
filesystem model (`pgfs.TFsModel`), which walks the real disk by default but takes a
synthetic provider for a test.

A Finder-style file window:

```pascal
uses pgfs, pgfinder;
...
model := TFsModel.Create;        { the real filesystem }
model.AddDefaultPlaces;
finder := TFinderWindow.Create(win.Content, theme, model);
finder.AlignFill := True;
finder.OnOpenFile := @OnOpenFile;   { read finder.SelectedName }
finder.Navigate(GetCurrentDir);
```

An open or save dialog, composed from the table, a list, a filter combo, and the
model:

```pascal
uses pgfs, pgfiledlg;
...
dlg := TFileDialog.Create(theme, model, fmOpen);
dlg.AddFilter('All Files', []);
dlg.AddFilter('Text', ['txt', 'md']);
dlg.OnAccept := @OnFilePicked;   { read dlg.ResultPath }
dlg.Navigate(GetCurrentDir);
dlg.ShowModal(win);
```

A code editor with syntax highlighting and a find bar:

```pascal
uses pgsyntax;
...
ed := TEditor.Create(win.Content, theme);
ed.AlignFill := True;
ed.SetText(source);
syn := PascalSyntax;
ed.ApplyStyles(syn.Highlight(ed.Text));   { colour the text }

bar := TFindBar.Create(win.Content, theme, ed);   { live search, bound to ed }
```

The `browser` example wires the Finder window to a menu and a status line.

## Writing a custom widget

A widget is a class descended from `TWidget`. To make your own, override the few
methods that matter and leave the rest. The ones you will touch:

- `Measure(cv): TPoint` - your preferred size. The default returns the set
  preferred size or the current bounds.
- `Draw(cv, theme)` - paint yourself inside `AbsRect`. The default draws nothing.
- `AcceptsFocus: Boolean` - return True to join the Tab order.
- `OnMouseDown`, `OnMouseUp`, `OnMouseMove`, `OnMouseWheel`, `OnKeyDown`,
  `OnTextInput` - handle input. Set `e.Handled := True` when you consume a key.

Here is a clickable badge that draws a filled pill with a number and bumps it on a
click:

```pascal
type
  TBadge = class(TWidget)
  private
    FValue: LongInt;
  public
    OnChange: TNotifyProc;
    constructor Create(AParent: TWidget);
    function Measure(cv: TCanvas): TPoint; override;
    procedure Draw(cv: TCanvas; theme: TTheme); override;
    procedure OnMouseDown(var e: TUIEvent); override;
    property Value: LongInt read FValue write FValue;
  end;

constructor TBadge.Create(AParent: TWidget);
begin
  inherited Create(AParent);       { registers with the parent }
  FValue := 0;
end;

function TBadge.Measure(cv: TCanvas): TPoint;
begin
  Measure := Pt(36, cv.TextHeight + 8);
end;

procedure TBadge.Draw(cv: TCanvas; theme: TTheme);
var
  r: TRect;
  s: String;
  tw, th: LongInt;
begin
  r := AbsRect;                    { your rect in window pixels }
  cv.FillRect(r, clBlack);
  s := IntToStr(FValue);
  tw := cv.TextWidth(s);
  th := cv.TextHeight;
  cv.DrawText(r.Left + (RectW(r) - tw) div 2,
              r.Top + (RectH(r) - th) div 2, s, clWhite);
end;

procedure TBadge.OnMouseDown(var e: TUIEvent);
begin
  Inc(FValue);
  if Assigned(OnChange) then OnChange(Self);
end;
```

Notes:

- Draw in window pixels using `AbsRect`, not local coordinates. The drawing calls
  (`FillRect`, `FrameRect`, `HLine`, `VLine`, `DrawText`, `TextWidth`, `TextHeight`)
  are on the canvas; the colours (`clBlack`, `clWhite`, `clLtGray`, ...) are in
  `pgcanvas`.
- Lean on the theme where you can. `theme.DrawButton`, `theme.DrawField`,
  `theme.DrawPanel`, `theme.DrawFocusRing`, and the rest keep your widget's look in
  step with the toolkit. Call them from `Draw` instead of hand-rolling borders.
- A widget that takes focus draws its own ring: `if IsFocused then
  theme.DrawFocusRing(cv, AbsRect);`.
- Hit testing and painting of children are automatic. Override `Measure` only if
  your size is not the preferred size; override `Arrange` only if you place children
  yourself (a container).

## Writing a composite widget

A composite is a widget built from other widgets rather than drawn from scratch.
The simplest base is `TBox`: subclass it, build the child tree in the constructor,
and expose what the caller needs. A labelled text field is a good first one:

```pascal
type
  TLabeledField = class(TBox)
  private
    FField: TTextField;
  public
    constructor Create(AParent: TWidget; ATheme: TTheme; const caption: String);
    function Text: String;
    procedure SetText(const s: String);
    property Field: TTextField read FField;
  end;

constructor TLabeledField.Create(AParent: TWidget; ATheme: TTheme;
  const caption: String);
begin
  inherited Create(AParent, bdRow);      { a row box }
  Gap := 8;
  Align := baCenter;
  TLabel.Create(Self, caption, 0, 0);    { children of the box }
  FField := TTextField.Create(Self, ATheme, 0, 0, 160, 24);
  FField.SetPreferred(160, 24);
  FField.Grow := 1;                      { the field takes the slack }
end;

function TLabeledField.Text: String;
begin
  Text := FField.Text;
end;

procedure TLabeledField.SetText(const s: String);
begin
  FField.SetText(s);
end;
```

Use it like a single widget: `TLabeledField.Create(col, theme, 'Name:')`. The box
lays out the label and field, and `Grow` makes the field fill the remaining width.

For a composite that reacts (a field plus a button that clears it, say), wire the
inner widgets' callbacks in the constructor and route them back to the composite
through `Data`, the same pattern the callbacks section showed. The `pgfinder` and
`pgfiledlg` units are full composites built this way: read them for a larger model.

A note on ownership: a widget added to a parent is freed with the parent, so a
composite's children are cleaned up when the composite is. A standalone widget
(parent `nil`), like a modal or an inline editor a widget drives itself, is yours to
free.

---

That is the whole surface: windows, widgets, a box layout, callbacks, menus,
dialogs, the composites, and your own widgets on the same footing as the built-in
ones. The [API reference](reference.md) lists every class and method, and
[DESIGN.md](../DESIGN.md) explains why the pieces are shaped the way they are.
