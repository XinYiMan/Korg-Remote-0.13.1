{ KorgScreenLibrary - codec interface and registry.

  A codec turns a rectangle of a BGRA32 surface into bytes and back.
  Codecs are registered by class (TKSCodecClass) under a one-byte
  CodecID that travels on the wire. Encoders and decoders instantiate
  codecs lazily through TKSCodecCache, one cache per worker thread (and
  per monitor for stateful codecs), so codec instances never need locks
  and may keep scratch buffers or compression contexts.

  Contract for Decode (security-critical): Data/DataSize come from an
  untrusted peer. Implementations must
    * never read outside [Data, Data+DataSize),
    * never write outside Dst (already sized to the update rectangle),
    * raise EKSInvalidData on any inconsistency,
    * never allocate memory proportional to values read from Data
      without checking them against Dst's size first.

  Adding a video codec (H.264/H.265/AV1): return True from IsStateful;
  the encoder then sends the whole monitor as a single update and the
  decoder keeps one instance per monitor, feeding updates in order. }
unit KorgScreenCodec;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, SyncObjs, KorgScreenTypes, KorgScreenBuffer, KorgScreenMemory;

type
  TKSCodec = class
  protected
    FQuality: Integer;   // 1..100 (lossy codecs)
    FLevel: Integer;     // codec specific compression level
  public
    constructor Create; virtual;
    class function CodecID: TKSCodecID; virtual; abstract;
    class function CodecName: string; virtual; abstract;
    class function IsLossless: Boolean; virtual;
    class function IsStateful: Boolean; virtual;
    { Runtime availability (e.g. optional shared library present). }
    class function IsAvailable: Boolean; virtual;
    procedure Configure(AQuality, ALevel: Integer); virtual;
    { Appends the encoded rectangle R of Src to Output. Format receives
      the pixel format the data decodes to (sent in the block header).
      Returns False if this content cannot be encoded by the codec (the
      caller then falls back to Raw). }
    function Encode(Src: TKSImage; const R: TKSRect; Output: TKSByteBuffer;
      out Format: TKSPixelFormat): Boolean; virtual; abstract;
    { Decodes into Dst (BGRA32, already Width x Height of the update). }
    procedure Decode(Data: PByte; DataSize: PtrInt; Format: TKSPixelFormat;
      Dst: TKSImage); virtual; abstract;
    property Quality: Integer read FQuality;
    property Level: Integer read FLevel;
  end;
  TKSCodecClass = class of TKSCodec;
  TKSCodecClassArray = array of TKSCodecClass;

  { Lazily created codec instances, one per CodecID. Not thread-safe:
    use one cache per thread. }
  TKSCodecCache = class
  private
    FCodecs: array[Byte] of TKSCodec;
    FQuality, FLevel: Integer;
  public
    constructor Create(AQuality: Integer = 80; ALevel: Integer = 0);
    destructor Destroy; override;
    { Returns nil if the codec is unknown or unavailable. }
    function Get(AID: TKSCodecID): TKSCodec;
    procedure Configure(AQuality, ALevel: Integer);
    procedure Clear;
  end;

procedure KSRegisterCodec(AClass: TKSCodecClass);
function KSFindCodec(AID: TKSCodecID): TKSCodecClass;
function KSCodecAvailable(AID: TKSCodecID): Boolean;
function KSCodecName(AID: TKSCodecID): string;
function KSRegisteredCodecs: TKSCodecClassArray;

{ Helpers shared by codecs: pack a rectangle to a contiguous buffer in
  the given format / unpack contiguous data into a surface. }
procedure KSPackRect(Src: TKSImage; const R: TKSRect; Format: TKSPixelFormat; Dst: PByte);
procedure KSUnpackRect(Data: PByte; Format: TKSPixelFormat; Dst: TKSImage);
function KSPackedSize(const R: TKSRect; Format: TKSPixelFormat): PtrInt; inline;

implementation

var
  Registry: array[Byte] of TKSCodecClass;
  RegistryLock: TCriticalSection;

procedure KSRegisterCodec(AClass: TKSCodecClass);
var
  ID: TKSCodecID;
begin
  ID := AClass.CodecID;
  if ID = KS_CODEC_NONE then
    raise EKorgScreen.Create('CodecID 255 is reserved');
  RegistryLock.Acquire;
  try
    Registry[ID] := AClass;
  finally
    RegistryLock.Release;
  end;
end;

function KSFindCodec(AID: TKSCodecID): TKSCodecClass;
begin
  RegistryLock.Acquire;
  try
    Result := Registry[AID];
  finally
    RegistryLock.Release;
  end;
end;

function KSCodecAvailable(AID: TKSCodecID): Boolean;
var
  C: TKSCodecClass;
begin
  C := KSFindCodec(AID);
  Result := (C <> nil) and C.IsAvailable;
end;

function KSCodecName(AID: TKSCodecID): string;
var
  C: TKSCodecClass;
begin
  C := KSFindCodec(AID);
  if C <> nil then
    Result := C.CodecName
  else
    Result := Format('codec#%d', [AID]);
end;

function KSRegisteredCodecs: TKSCodecClassArray;
var
  I, N: Integer;
begin
  Result := nil;
  N := 0;
  RegistryLock.Acquire;
  try
    for I := 0 to 255 do
      if Registry[I] <> nil then
      begin
        SetLength(Result, N + 1);
        Result[N] := Registry[I];
        Inc(N);
      end;
  finally
    RegistryLock.Release;
  end;
end;

{ TKSCodec }

constructor TKSCodec.Create;
begin
  inherited Create;
  FQuality := 80;
  FLevel := 0;
end;

class function TKSCodec.IsLossless: Boolean;
begin
  Result := True;
end;

class function TKSCodec.IsStateful: Boolean;
begin
  Result := False;
end;

class function TKSCodec.IsAvailable: Boolean;
begin
  Result := True;
end;

procedure TKSCodec.Configure(AQuality, ALevel: Integer);
begin
  if AQuality < 1 then AQuality := 1;
  if AQuality > 100 then AQuality := 100;
  FQuality := AQuality;
  FLevel := ALevel;
end;

{ TKSCodecCache }

constructor TKSCodecCache.Create(AQuality: Integer; ALevel: Integer);
begin
  inherited Create;
  FQuality := AQuality;
  FLevel := ALevel;
end;

destructor TKSCodecCache.Destroy;
begin
  Clear;
  inherited Destroy;
end;

procedure TKSCodecCache.Clear;
var
  I: Integer;
begin
  for I := 0 to 255 do
    FreeAndNil(FCodecs[I]);
end;

function TKSCodecCache.Get(AID: TKSCodecID): TKSCodec;
var
  C: TKSCodecClass;
begin
  Result := FCodecs[AID];
  if Result <> nil then
    Exit;
  C := KSFindCodec(AID);
  if (C = nil) or not C.IsAvailable then
    Exit(nil);
  Result := C.Create;
  Result.Configure(FQuality, FLevel);
  FCodecs[AID] := Result;
end;

procedure TKSCodecCache.Configure(AQuality, ALevel: Integer);
var
  I: Integer;
begin
  FQuality := AQuality;
  FLevel := ALevel;
  for I := 0 to 255 do
    if FCodecs[I] <> nil then
      FCodecs[I].Configure(AQuality, ALevel);
end;

{ helpers }

function KSPackedSize(const R: TKSRect; Format: TKSPixelFormat): PtrInt;
begin
  Result := PtrInt(R.Width) * R.Height * KSBytesPerPixel(Format);
end;

procedure KSPackRect(Src: TKSImage; const R: TKSRect; Format: TKSPixelFormat; Dst: PByte);
var
  Y: Integer;
  RowOut: PtrInt;
begin
  if not Src.BoundsRect.ContainsRect(R) then
    raise EKorgScreen.CreateFmt('Rect %s outside image', [R.ToString]);
  RowOut := PtrInt(R.Width) * KSBytesPerPixel(Format);
  for Y := 0 to R.Height - 1 do
  begin
    KSConvertFromBGRA(Src.PixelPtr(R.X, R.Y + Y), Dst, R.Width, Format);
    Inc(Dst, RowOut);
  end;
end;

procedure KSUnpackRect(Data: PByte; Format: TKSPixelFormat; Dst: TKSImage);
var
  Y: Integer;
  RowIn: PtrInt;
begin
  RowIn := PtrInt(Dst.Width) * KSBytesPerPixel(Format);
  for Y := 0 to Dst.Height - 1 do
  begin
    KSConvertToBGRA(Data, Dst.ScanLine(Y), Dst.Width, Format);
    Inc(Data, RowIn);
  end;
end;

initialization
  RegistryLock := TCriticalSection.Create;
  FillChar(Registry, SizeOf(Registry), 0);

finalization
  RegistryLock.Free;

end.
