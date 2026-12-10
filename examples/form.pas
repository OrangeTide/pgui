{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
program form;

{** A settings form: the mid-level example.

  One window holds a group box of controls, a check box, a radio group, a theme
  combo, a volume slider, and a level spinner, laid out with nested boxes. A Save
  button reads the controls and shows a modal notice summarizing the choices;
  Cancel quits. It shows the form controls, nested box layout, and a modal dialog.

  Run it with `make run-form`. }

{$mode objfpc}{$H+}

uses
  SysUtils, pgtheme, pghostsdl, pgfontnative, pgui, pgapp;

var
  host:   TSdlHost;
  theme:  TTheme;
  app:    TApp;
  win:    TWindow;
  sound:  TCheckBox;
  size:   TRadioGroup;
  skin:   TCombo;
  volume: TSlider;
  level:  TSpinner;
  volLbl: TLabel;
  notice: TNotice;

procedure OnVolume(sender: TWidget);
begin
  volLbl.Caption := IntToStr(volume.Value) + '%';
end;

procedure OnSave(sender: TWidget);
var
  summary: String;
begin
  summary := 'Sound ';
  if sound.Checked then summary := summary + 'on' else summary := summary + 'off';
  summary := summary + ', size ' + size.ItemText(size.Selected) +
             ', theme ' + skin.ItemText(skin.Selected) +
             ', volume ' + IntToStr(volume.Value) + '%' +
             ', level ' + IntToStr(level.Value) + '.';
  { a notice is a modal dialog; it draws over the dimmed window until dismissed }
  notice := TNotice.Create(theme, 'Saved', summary, False);
  notice.ShowModal(win);
end;

procedure OnCancel(sender: TWidget);
begin
  app.Quit;
end;

{ a label plus a control on one centred row, so the fields line up }
function FieldRow(parent: TWidget; const caption: String): TBox;
begin
  FieldRow := TBox.Create(parent, bdRow);
  FieldRow.Gap := 8;
  FieldRow.Align := baCenter;
  TLabel.Create(FieldRow, caption, 0, 0);
end;

var
  col, gb, volRow, btnRow: TBox;
  b: TButton;
begin
  host := TSdlHost.Create(15);
  if not host.Ready then begin
    WriteLn('host init failed (no display, or no font found)');
    host.Free; Halt(2);
  end;
  theme := TSystem7Theme.Create;
  app := TApp.Create(host, theme);

  win := app.NewWindow('Settings', [wfClose, wfZoom, wfDrag], 320, 340);

  col := TBox.Create(win.Content, bdColumn);
  col.AlignFill := True;
  col.Pad := 14;
  col.Gap := 12;
  col.Align := baStretch;

  { a captioned group box; adding to it stacks the controls under the caption }
  gb := TGroupBox.Create(col, 'Preferences');
  gb.Gap := 10;
  gb.Align := baStart;
  gb.Grow := 1;

  sound := TCheckBox.Create(gb, theme, 'Enable sound', 0, 0);
  sound.Checked := True;

  size := TRadioGroup.Create(gb, theme, 0, 0);
  size.AddItem('Small window');
  size.AddItem('Medium window');
  size.AddItem('Large window');
  size.Selected := 1;

  skin := TCombo.Create(FieldRow(gb, 'Theme:'), theme, 0, 0, 150, 24);
  skin.SetPreferred(150, 24);
  skin.AddItem('System 7');
  skin.AddItem('Platinum');

  volRow := FieldRow(gb, 'Volume:');
  volume := TSlider.Create(volRow, soHoriz, theme);
  volume.SetPreferred(150, 20);
  volume.SetRange(0, 100);
  volume.Value := 60;
  volume.OnChange := @OnVolume;
  volLbl := TLabel.Create(volRow, '', 0, 0);
  volLbl.SetPreferred(40, 16);
  OnVolume(nil);

  level := TSpinner.Create(FieldRow(gb, 'Level:'), theme, 0, 0, 70, 24);
  level.SetPreferred(70, 24);
  level.SetRange(1, 10);
  level.Value := 3;

  { a right-aligned button row }
  btnRow := TBox.Create(col, bdRow);
  btnRow.Gap := 10;
  btnRow.Pack := bpEnd;
  b := TButton.Create(btnRow, 'Cancel', 0, 0, 80, 26);
  b.SetPreferred(80, 26);
  b.OnClick := @OnCancel;
  b := TButton.Create(btnRow, 'Save', 0, 0, 80, 26);
  b.SetPreferred(80, 26);
  b.IsDefault := True;
  b.OnClick := @OnSave;

  app.Run;

  app.Free;
  theme.Free;
  host.Free;
end.
