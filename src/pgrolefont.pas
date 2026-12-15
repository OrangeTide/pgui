{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgrolefont;

{** A set of per-role fonts a native host binds to its canvases.

  A host that owns its font faces (the SDL, X11, Win32 and Cocoa hosts) keeps
  one TRoleFontSet. The application names a font file and logical size for a
  role through SetRole; the host calls Apply on each canvas it creates, and the
  set opens the face at that canvas's device size and binds it to the role. The
  set owns the faces and reopens them if the device scale changes, so a window
  resize that rebuilds a canvas keeps its fonts. A role left unset binds
  nothing, so the canvas falls back to its body font.

  This lives apart from pghost so the abstract host seam, and the embedded host
  that borrows the game's own canvas, need not link the font backend. }

{$mode objfpc}{$H+}

interface

uses
  pgcanvas, pgfontcanvas, pgfont;

type
  TRoleFontSet = class
  private
    FPath:  array[TFontRole] of String;
    FSize:  array[TFontRole] of LongInt;
    FFace:  array[TFontRole] of TFontFace;
    FScale: LongInt;
    procedure DropFaces;
  public
    destructor Destroy; override;
    {** name the font file and logical point size for a role. An empty path
      clears the role. Any face already open for it is dropped and reopened by
      the next Apply. }
    procedure SetRole(role: TFontRole; const path: String; size: LongInt);
    {** open (lazily) and bind every named role font to cv, at cv's own scale. }
    procedure Apply(cv: TFontCanvas);
  end;

implementation

procedure TRoleFontSet.DropFaces;
var
  r: TFontRole;
begin
  for r := Low(TFontRole) to High(TFontRole) do begin
    FFace[r].Free;   { TObject.Free is a no-op on nil }
    FFace[r] := nil;
  end;
end;

destructor TRoleFontSet.Destroy;
begin
  DropFaces;
  inherited Destroy;
end;

procedure TRoleFontSet.SetRole(role: TFontRole; const path: String; size: LongInt);
begin
  FPath[role] := path;
  FSize[role] := size;
  FFace[role].Free;
  FFace[role] := nil;
end;

procedure TRoleFontSet.Apply(cv: TFontCanvas);
var
  r: TFontRole;
  scale: LongInt;
begin
  if cv = nil then exit;
  scale := cv.Scale;
  if scale <> FScale then begin
    { the faces were opened at a different device scale; reopen them all }
    DropFaces;
    FScale := scale;
  end;
  for r := Low(TFontRole) to High(TFontRole) do
    if FPath[r] <> '' then begin
      if FFace[r] = nil then
        FFace[r] := PgOpenFace(FPath[r], FSize[r] * scale);
      if (FFace[r] <> nil) and FFace[r].IsValid then
        cv.SetRoleFont(r, FFace[r]);
    end else if r <> frBody then
      { a role this set does not name falls back to the body font. frBody is
        left alone: the canvas's own body face comes from its constructor, not
        from here, so clearing it here would leave the canvas with no text. }
      cv.SetRoleFont(r, nil);
end;

end.
