{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgembed;

{** The embedding facade: one engine frame in a few clear calls.

  Driving PGUI inside a game means wiring the embedded host (pghostembed), the
  shell (pgapp.TApp), and the window-manager decorations together by hand each
  frame. TEmbeddedUI bundles that so a caller does not reach into TApp or the
  host internals. It owns the host and the app over a caller-supplied canvas and
  theme (it frees neither the canvas nor the theme):

    ui := TEmbeddedUI.Create(canvas, theme, surfW, surfH);
    ...build windows through ui.App.NewWindow...
    per frame:
      while engine_has_event do ui.Feed(event);   // TPgEvent, surface pixels
      ui.Pump;                                     // events into the widgets
      ui.Paint(clDesktop);                         // clear, paint, decorations
      then upload ui's canvas or present the surface

  Paint clears the surface to a backdrop first; PaintOver leaves the surface
  alone, for a game that has already drawn a scene the GUI floats over. Build the
  events with pginput, or fill TPgEvent directly. Alive is False once the last
  window closes, a convenient loop condition. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pghost, pghostembed, pgtheme, pgapp;

type
  TEmbeddedUI = class
  private
    FSurface: TCanvas;
    FTheme:   TTheme;
    FHost:    TEmbeddedHost;
    FApp:     TApp;
    FSurfW, FSurfH: LongInt;
    procedure PaintBody;
  public
    {** build the host and app over surface, a canvas on the game's surface of
      the given size. The facade frees the host and app it makes, but not the
      canvas or the theme the caller owns. }
    constructor Create(surface: TCanvas; theme: TTheme; surfW, surfH: LongInt);
    destructor Destroy; override;

    {** feed one surface event (coordinates in surface pixels). }
    procedure Feed(const ev: TPgEvent);
    {** drain the fed events into the widget tree. }
    procedure Pump;
    {** clear the surface to backdrop, paint the windows in z-order, then the
      window-manager decorations (focus ring, icon strip, snap preview). }
    procedure Paint(backdrop: TColor);
    {** paint the windows and decorations over whatever the caller already drew,
      without clearing the surface first. }
    procedure PaintOver;
    {** False once the last window has closed. }
    function  Alive: Boolean;

    {** the shell, for building windows and reading state. }
    property App: TApp read FApp;
    {** the embedded host, for window placement and the window manager. }
    property Host: TEmbeddedHost read FHost;
  end;

implementation

constructor TEmbeddedUI.Create(surface: TCanvas; theme: TTheme; surfW, surfH: LongInt);
begin
  inherited Create;
  FSurface := surface;
  FTheme := theme;
  FSurfW := surfW;
  FSurfH := surfH;
  FHost := TEmbeddedHost.Create(surface, surfW, surfH);
  FApp := TApp.Create(FHost, theme);
end;

destructor TEmbeddedUI.Destroy;
begin
  FApp.Free;
  FHost.Free;
  inherited Destroy;
end;

procedure TEmbeddedUI.Feed(const ev: TPgEvent);
begin
  FHost.PushEvent(ev);
end;

procedure TEmbeddedUI.Pump;
begin
  FApp.Pump;
end;

procedure TEmbeddedUI.PaintBody;
begin
  FApp.PaintAll;
  FHost.DrawDecorations(FTheme);
end;

procedure TEmbeddedUI.Paint(backdrop: TColor);
begin
  { the frame hooks bracket every surface draw, the backdrop clear included, so
    a GPU driver has its projection and blend set before the first FillRect. }
  FSurface.BeginFrame(FSurfW, FSurfH);
  FSurface.FillRect(Rect(0, 0, FSurfW, FSurfH), backdrop);
  PaintBody;
  FSurface.EndFrame;
end;

procedure TEmbeddedUI.PaintOver;
begin
  FSurface.BeginFrame(FSurfW, FSurfH);
  PaintBody;
  FSurface.EndFrame;
end;

function TEmbeddedUI.Alive: Boolean;
begin
  Alive := FApp.WindowCount > 0;
end;

end.
