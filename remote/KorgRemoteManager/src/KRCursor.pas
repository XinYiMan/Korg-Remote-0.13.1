{ KorgRemoteManager - pointer position and shape of the controlled computer.

  Neither KorgScreenLibrary (the X11 capture excludes the cursor) nor
  KorgInputLibrary provides the cursor SHAPE. This unit adds it:

  * Linux / X11: XFixesGetCursorImage (libXfixes, loaded at runtime like
    the libraries load libX11; programs still start without X11). A
    dedicated Display connection, used only by the thread that calls
    Read (the host session's input thread), as the libraries do.
  * other systems: not implemented yet (TKRCursorSource returns False and
    the session falls back to the position reported by the input backend).

  Pixels are returned as BGRA32 (XFixes gives premultiplied ARGB in
  unsigned longs; the low 32 bits in little-endian memory order are B,G,R,A). }
unit KRCursor;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, KRTypes;

type
  TKRCursorShot = record
    X, Y: Integer;           // hot spot, virtual desktop (physical pixels)
    Serial: LongWord;        // changes when the shape changes
    HotX, HotY: Word;
    Width, Height: Word;
    Pixels: TBytes;          // BGRA32, empty if the shape is too large
  end;

  TKRCursorSource = class
  public
    { False when the platform source is unavailable. AWithPixels = False
      skips the copy of the shape (position-only update). }
    function Read(out AShot: TKRCursorShot; AWithPixels: Boolean): Boolean; virtual; abstract;
  end;

{ Native source of this system, or nil when none is available. }
function KRCreateNativeCursorSource: TKRCursorSource;

implementation

{$IFDEF LINUX}
uses
  dynlibs, ctypes;

type
  PDisplay = Pointer;
  TXFixesCursorImage = record
    x, y: cshort;
    width, height: cushort;
    xhot, yhot: cushort;
    cursor_serial: culong;
    pixels: pculong;
    atom: culong;
    name: PChar;
  end;
  PXFixesCursorImage = ^TXFixesCursorImage;

  TXOpenDisplay = function(name: PChar): PDisplay; cdecl;
  TXCloseDisplay = function(dpy: PDisplay): cint; cdecl;
  TXFree = function(p: Pointer): cint; cdecl;
  TXFixesQueryExtension = function(dpy: PDisplay; event_base, error_base: pcint): cint; cdecl;
  TXFixesGetCursorImage = function(dpy: PDisplay): PXFixesCursorImage; cdecl;

  TKRX11CursorSource = class(TKRCursorSource)
  private
    FX11, FXFixes: TLibHandle;
    FDisplay: PDisplay;
    XOpenDisplay: TXOpenDisplay;
    XCloseDisplay: TXCloseDisplay;
    XFree: TXFree;
    XFixesQueryExtension: TXFixesQueryExtension;
    XFixesGetCursorImage: TXFixesGetCursorImage;
  public
    function Open: Boolean;
    destructor Destroy; override;
    function Read(out AShot: TKRCursorShot; AWithPixels: Boolean): Boolean; override;
  end;

function TryLoad(const Names: array of string): TLibHandle;
var
  I: Integer;
begin
  for I := 0 to High(Names) do
  begin
    Result := LoadLibrary(Names[I]);
    if Result <> NilHandle then Exit;
  end;
  Result := NilHandle;
end;

function TKRX11CursorSource.Open: Boolean;
var
  EB, ErrB: cint;
begin
  Result := False;
  if GetEnvironmentVariable('DISPLAY') = '' then Exit;
  FX11 := TryLoad(['libX11.so.6', 'libX11.so']);
  FXFixes := TryLoad(['libXfixes.so.3', 'libXfixes.so']);
  if (FX11 = NilHandle) or (FXFixes = NilHandle) then Exit;
  Pointer(XOpenDisplay) := GetProcAddress(FX11, 'XOpenDisplay');
  Pointer(XCloseDisplay) := GetProcAddress(FX11, 'XCloseDisplay');
  Pointer(XFree) := GetProcAddress(FX11, 'XFree');
  Pointer(XFixesQueryExtension) := GetProcAddress(FXFixes, 'XFixesQueryExtension');
  Pointer(XFixesGetCursorImage) := GetProcAddress(FXFixes, 'XFixesGetCursorImage');
  if not Assigned(XOpenDisplay) or not Assigned(XCloseDisplay) or not Assigned(XFree) or
     not Assigned(XFixesQueryExtension) or not Assigned(XFixesGetCursorImage) then Exit;
  FDisplay := XOpenDisplay(nil);
  if FDisplay = nil then Exit;
  Result := XFixesQueryExtension(FDisplay, @EB, @ErrB) <> 0;
end;

destructor TKRX11CursorSource.Destroy;
begin
  if (FDisplay <> nil) and Assigned(XCloseDisplay) then
    XCloseDisplay(FDisplay);
  if FXFixes <> NilHandle then UnloadLibrary(FXFixes);
  if FX11 <> NilHandle then UnloadLibrary(FX11);
  inherited Destroy;
end;

function TKRX11CursorSource.Read(out AShot: TKRCursorShot; AWithPixels: Boolean): Boolean;
var
  Img: PXFixesCursorImage;
  I, N: Integer;
  V: LongWord;
begin
  AShot := Default(TKRCursorShot);
  Result := False;
  if FDisplay = nil then Exit;
  Img := XFixesGetCursorImage(FDisplay);
  if Img = nil then Exit;
  try
    AShot.X := Img^.x;
    AShot.Y := Img^.y;
    AShot.Serial := LongWord(Img^.cursor_serial);
    AShot.Width := Img^.width;
    AShot.Height := Img^.height;
    AShot.HotX := Img^.xhot;
    AShot.HotY := Img^.yhot;
    if (AShot.HotX >= AShot.Width) and (AShot.Width > 0) then AShot.HotX := AShot.Width - 1;
    if (AShot.HotY >= AShot.Height) and (AShot.Height > 0) then AShot.HotY := AShot.Height - 1;
    if AWithPixels and (AShot.Width > 0) and (AShot.Height > 0) and
       (AShot.Width <= KR_MAX_CURSOR_SIDE) and (AShot.Height <= KR_MAX_CURSOR_SIDE) and
       (Img^.pixels <> nil) then
    begin
      N := Integer(AShot.Width) * AShot.Height;
      SetLength(AShot.Pixels, N * 4);
      for I := 0 to N - 1 do
      begin
        V := LongWord(Img^.pixels[I]);   // ARGB in the low 32 bits
        AShot.Pixels[I * 4] := Byte(V);
        AShot.Pixels[I * 4 + 1] := Byte(V shr 8);
        AShot.Pixels[I * 4 + 2] := Byte(V shr 16);
        AShot.Pixels[I * 4 + 3] := Byte(V shr 24);
      end;
    end;
    Result := True;
  finally
    XFree(Img);
  end;
end;

function KRCreateNativeCursorSource: TKRCursorSource;
var
  S: TKRX11CursorSource;
begin
  S := TKRX11CursorSource.Create;
  if S.Open then
    Result := S
  else
  begin
    S.Free;
    Result := nil;
  end;
end;
{$ELSE}
function KRCreateNativeCursorSource: TKRCursorSource;
begin
  Result := nil; // not implemented on this system yet (see docs/STATUS.md)
end;
{$ENDIF}

end.
