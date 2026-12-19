{ KorgScreenLibrary - pixel surfaces.

  TKSImage is the single image type used by the whole library: 32 bit per
  pixel, byte order B,G,R,A in memory (alpha is always 255 for desktop
  content), rows Stride bytes apart. It either owns an aligned memory
  block or wraps external memory (zero-copy access to a capture buffer).

  The type is independent of the LCL; src/lcl/KorgScreenLCL.pas converts
  it to TBitmap for Lazarus applications. }
unit KorgScreenBuffer;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes;

const
  { Opaque black, as LongWord $AARRGGBB (memory order B,G,R,A on
    little-endian hosts; GetPixel/SetPixel are endian-independent). }
  KS_COLOR_BLACK = LongWord($FF000000);
  KS_COLOR_WHITE = LongWord($FFFFFFFF);

type
  TKSImage = class
  private
    FWidth, FHeight: Integer;
    FStride: PtrInt;
    FData: PByte;
    FOwnsData: Boolean;
    FCapacity: PtrUInt;
    procedure FreeData;
  public
    constructor Create; overload;
    constructor Create(AWidth, AHeight: Integer); overload;
    destructor Destroy; override;
    { Resizes the surface. Content is undefined afterwards unless
      AClearColor is given. Memory is reused when large enough. }
    procedure SetSize(AWidth, AHeight: Integer);
    procedure SetSizeAndClear(AWidth, AHeight: Integer; AColor: LongWord = KS_COLOR_BLACK);
    { Uses external memory without copying (not freed by the image). }
    procedure WrapExternal(AData: PByte; AWidth, AHeight: Integer; AStride: PtrInt);
    procedure Assign(Src: TKSImage);
    function Clone: TKSImage;
    procedure Clear(AColor: LongWord = KS_COLOR_BLACK);
    procedure FillRect(const R: TKSRect; AColor: LongWord);
    function ScanLine(Y: Integer): PByte; inline;
    function PixelPtr(X, Y: Integer): PByte; inline;
    { Endian-independent pixel access as $AARRGGBB. }
    function GetPixel(X, Y: Integer): LongWord;
    procedure SetPixel(X, Y: Integer; AColor: LongWord);
    { Copies SrcRect from Src to (DstX, DstY). Clipped to both images. }
    procedure CopyRectFrom(Src: TKSImage; const SrcRect: TKSRect; DstX, DstY: Integer);
    { Byte-exact comparison of a rectangle at the same position in both
      images (rectangle must be inside both). }
    function RectEquals(Other: TKSImage; const R: TKSRect): Boolean;
    function SameContent(Other: TKSImage): Boolean;
    { Index of the first differing pixel or -1 (for test diagnostics). }
    function FirstDifference(Other: TKSImage; out DX, DY: Integer): Boolean;
    function BoundsRect: TKSRect; inline;
    function IsEmpty: Boolean; inline;
    property Width: Integer read FWidth;
    property Height: Integer read FHeight;
    property Stride: PtrInt read FStride;
    property Data: PByte read FData;
    property OwnsData: Boolean read FOwnsData;
  end;

  { Conversion between pixel formats; Count pixels. }
procedure KSConvertFromBGRA(Src: PByte; Dst: PByte; Count: PtrInt; DstFormat: TKSPixelFormat);
procedure KSConvertToBGRA(Src: PByte; Dst: PByte; Count: PtrInt; SrcFormat: TKSPixelFormat);

function KSRGB(R, G, B: Byte): LongWord; inline;

implementation

uses
  KorgScreenMemory;

function KSRGB(R, G, B: Byte): LongWord;
begin
  Result := $FF000000 or (LongWord(R) shl 16) or (LongWord(G) shl 8) or B;
end;

{ TKSImage }

constructor TKSImage.Create;
begin
  inherited Create;
end;

constructor TKSImage.Create(AWidth, AHeight: Integer);
begin
  Create;
  SetSizeAndClear(AWidth, AHeight);
end;

destructor TKSImage.Destroy;
begin
  FreeData;
  inherited Destroy;
end;

procedure TKSImage.FreeData;
begin
  if FOwnsData then
    KSFreeAligned(FData);
  FData := nil;
  FOwnsData := False;
  FCapacity := 0;
end;

procedure TKSImage.SetSize(AWidth, AHeight: Integer);
var
  Need: PtrUInt;
  NewStride: PtrInt;
begin
  if (AWidth < 0) or (AHeight < 0) then
    raise EKorgScreen.CreateFmt('Invalid image size %dx%d', [AWidth, AHeight]);
  { Stride padded to 64 bytes: rows start cache-line aligned. }
  NewStride := ((PtrInt(AWidth) * 4) + 63) and not PtrInt(63);
  Need := PtrUInt(NewStride) * PtrUInt(AHeight);
  if (not FOwnsData) or (Need > FCapacity) then
  begin
    FreeData;
    FData := KSAllocAligned(Need);
    FOwnsData := True;
    FCapacity := Need;
  end;
  FWidth := AWidth;
  FHeight := AHeight;
  FStride := NewStride;
end;

procedure TKSImage.SetSizeAndClear(AWidth, AHeight: Integer; AColor: LongWord);
begin
  SetSize(AWidth, AHeight);
  Clear(AColor);
end;

procedure TKSImage.WrapExternal(AData: PByte; AWidth, AHeight: Integer; AStride: PtrInt);
begin
  FreeData;
  FData := AData;
  FWidth := AWidth;
  FHeight := AHeight;
  FStride := AStride;
  FOwnsData := False;
end;

procedure TKSImage.Assign(Src: TKSImage);
begin
  if Src = Self then
    Exit;
  SetSize(Src.Width, Src.Height);
  CopyRectFrom(Src, Src.BoundsRect, 0, 0);
end;

function TKSImage.Clone: TKSImage;
begin
  Result := TKSImage.Create;
  Result.Assign(Self);
end;

procedure TKSImage.Clear(AColor: LongWord);
begin
  FillRect(BoundsRect, AColor);
end;

procedure TKSImage.FillRect(const R: TKSRect; AColor: LongWord);
var
  C: TKSRect;
  Y, X: Integer;
  P: PByte;
  Px: array[0..3] of Byte;
  V: LongWord;
begin
  C := R.Intersect(BoundsRect);
  if C.IsEmpty then
    Exit;
  Px[0] := AColor and $FF;
  Px[1] := (AColor shr 8) and $FF;
  Px[2] := (AColor shr 16) and $FF;
  Px[3] := (AColor shr 24) and $FF;
  V := PLongWord(@Px[0])^;  // native word holding bytes B,G,R,A
  for Y := C.Y to C.Bottom - 1 do
  begin
    P := PixelPtr(C.X, Y);
    for X := 0 to C.Width - 1 do
      PLongWord(P)[X] := V;
  end;
end;

function TKSImage.ScanLine(Y: Integer): PByte;
begin
  Result := FData + PtrInt(Y) * FStride;
end;

function TKSImage.PixelPtr(X, Y: Integer): PByte;
begin
  Result := FData + PtrInt(Y) * FStride + PtrInt(X) * 4;
end;

function TKSImage.GetPixel(X, Y: Integer): LongWord;
var
  P: PByte;
begin
  if (X < 0) or (Y < 0) or (X >= FWidth) or (Y >= FHeight) then
    Exit(0);
  P := PixelPtr(X, Y);
  Result := LongWord(P[0]) or (LongWord(P[1]) shl 8) or
    (LongWord(P[2]) shl 16) or (LongWord(P[3]) shl 24);
end;

procedure TKSImage.SetPixel(X, Y: Integer; AColor: LongWord);
var
  P: PByte;
begin
  if (X < 0) or (Y < 0) or (X >= FWidth) or (Y >= FHeight) then
    Exit;
  P := PixelPtr(X, Y);
  P[0] := AColor and $FF;
  P[1] := (AColor shr 8) and $FF;
  P[2] := (AColor shr 16) and $FF;
  P[3] := (AColor shr 24) and $FF;
end;

procedure TKSImage.CopyRectFrom(Src: TKSImage; const SrcRect: TKSRect;
  DstX, DstY: Integer);
var
  S, D: TKSRect;
  Y: Integer;
  RowBytes: PtrInt;
begin
  { Clip source rect to source image, then the destination rect to self,
    keeping both in sync. }
  S := SrcRect.Intersect(Src.BoundsRect);
  if S.IsEmpty then
    Exit;
  Inc(DstX, S.X - SrcRect.X);
  Inc(DstY, S.Y - SrcRect.Y);
  D := TKSRect.Make(DstX, DstY, S.Width, S.Height).Intersect(BoundsRect);
  if D.IsEmpty then
    Exit;
  S := TKSRect.Make(S.X + (D.X - DstX), S.Y + (D.Y - DstY), D.Width, D.Height);
  RowBytes := PtrInt(D.Width) * 4;
  if (Src = Self) and (D.Y > S.Y) then
  begin
    for Y := D.Height - 1 downto 0 do
      Move(Src.PixelPtr(S.X, S.Y + Y)^, PixelPtr(D.X, D.Y + Y)^, RowBytes);
  end
  else
    for Y := 0 to D.Height - 1 do
      Move(Src.PixelPtr(S.X, S.Y + Y)^, PixelPtr(D.X, D.Y + Y)^, RowBytes);
end;

function TKSImage.RectEquals(Other: TKSImage; const R: TKSRect): Boolean;
var
  Y: Integer;
  RowBytes: PtrInt;
begin
  if (not BoundsRect.ContainsRect(R)) or (not Other.BoundsRect.ContainsRect(R)) then
    Exit(False);
  RowBytes := PtrInt(R.Width) * 4;
  for Y := R.Y to R.Bottom - 1 do
    if not KSMemEqual(PixelPtr(R.X, Y), Other.PixelPtr(R.X, Y), RowBytes) then
      Exit(False);
  Result := True;
end;

function TKSImage.SameContent(Other: TKSImage): Boolean;
begin
  Result := (Other <> nil) and (Other.Width = Width) and (Other.Height = Height) and
    RectEquals(Other, BoundsRect);
end;

function TKSImage.FirstDifference(Other: TKSImage; out DX, DY: Integer): Boolean;
var
  X, Y: Integer;
begin
  DX := -1;
  DY := -1;
  if (Other.Width <> Width) or (Other.Height <> Height) then
  begin
    DX := 0; DY := 0;
    Exit(True);
  end;
  for Y := 0 to Height - 1 do
    if not KSMemEqual(ScanLine(Y), Other.ScanLine(Y), PtrInt(Width) * 4) then
      for X := 0 to Width - 1 do
        if PLongWord(PixelPtr(X, Y))^ <> PLongWord(Other.PixelPtr(X, Y))^ then
        begin
          DX := X;
          DY := Y;
          Exit(True);
        end;
  Result := False;
end;

function TKSImage.BoundsRect: TKSRect;
begin
  Result := TKSRect.Make(0, 0, FWidth, FHeight);
end;

function TKSImage.IsEmpty: Boolean;
begin
  Result := (FWidth = 0) or (FHeight = 0);
end;

procedure KSConvertFromBGRA(Src: PByte; Dst: PByte; Count: PtrInt;
  DstFormat: TKSPixelFormat);
var
  I: PtrInt;
begin
  case DstFormat of
    kpfBGRA32:
      Move(Src^, Dst^, Count * 4);
    kpfRGBA32:
      for I := 0 to Count - 1 do
      begin
        Dst[0] := Src[2]; Dst[1] := Src[1]; Dst[2] := Src[0]; Dst[3] := Src[3];
        Inc(Src, 4); Inc(Dst, 4);
      end;
    kpfBGR24:
      for I := 0 to Count - 1 do
      begin
        Dst[0] := Src[0]; Dst[1] := Src[1]; Dst[2] := Src[2];
        Inc(Src, 4); Inc(Dst, 3);
      end;
    kpfRGB24:
      for I := 0 to Count - 1 do
      begin
        Dst[0] := Src[2]; Dst[1] := Src[1]; Dst[2] := Src[0];
        Inc(Src, 4); Inc(Dst, 3);
      end;
  end;
end;

procedure KSConvertToBGRA(Src: PByte; Dst: PByte; Count: PtrInt;
  SrcFormat: TKSPixelFormat);
var
  I: PtrInt;
begin
  case SrcFormat of
    kpfBGRA32:
      Move(Src^, Dst^, Count * 4);
    kpfRGBA32:
      for I := 0 to Count - 1 do
      begin
        Dst[0] := Src[2]; Dst[1] := Src[1]; Dst[2] := Src[0]; Dst[3] := Src[3];
        Inc(Src, 4); Inc(Dst, 4);
      end;
    kpfBGR24:
      for I := 0 to Count - 1 do
      begin
        Dst[0] := Src[0]; Dst[1] := Src[1]; Dst[2] := Src[2]; Dst[3] := 255;
        Inc(Src, 3); Inc(Dst, 4);
      end;
    kpfRGB24:
      for I := 0 to Count - 1 do
      begin
        Dst[0] := Src[2]; Dst[1] := Src[1]; Dst[2] := Src[0]; Dst[3] := 255;
        Inc(Src, 3); Inc(Dst, 4);
      end;
  end;
end;

end.
