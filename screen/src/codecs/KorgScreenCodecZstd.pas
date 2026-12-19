{ KorgScreenLibrary - Zstandard codec (KS_CODEC_ZSTD).

  Lossless, much faster than deflate at similar ratios. libzstd is
  loaded dynamically at start-up; when it is missing the codec reports
  IsAvailable = False, is skipped by encoders (fallback to the policy's
  next choice) and decoders reject KS_CODEC_ZSTD blocks with an error.
  No hard dependency is introduced.

  Library names tried: Linux/Android "libzstd.so.1", "libzstd.so";
  Windows "libzstd.dll", "zstd.dll"; macOS "libzstd.1.dylib", "libzstd.dylib".

  Level: 0 = codec default (1), 1..19 (negative values = fast modes). }
unit KorgScreenCodecZstd;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenMemory, KorgScreenCodec;

type
  TKSZstdCodec = class(TKSCodec)
  private
    FScratch: TKSByteBuffer;
    FCCtx, FDCtx: Pointer;
  public
    constructor Create; override;
    destructor Destroy; override;
    class function CodecID: TKSCodecID; override;
    class function CodecName: string; override;
    class function IsAvailable: Boolean; override;
    function Encode(Src: TKSImage; const R: TKSRect; Output: TKSByteBuffer;
      out Format: TKSPixelFormat): Boolean; override;
    procedure Decode(Data: PByte; DataSize: PtrInt; Format: TKSPixelFormat;
      Dst: TKSImage); override;
  end;

{ Name of the loaded library ('' if not available). }
function KSZstdLibraryName: string;
function KSZstdVersion: string;

implementation

uses
  dynlibs, ctypes;

type
  TZSTD_compressBound = function(srcSize: csize_t): csize_t; cdecl;
  TZSTD_isError = function(code: csize_t): cuint; cdecl;
  TZSTD_createCCtx = function: Pointer; cdecl;
  TZSTD_freeCCtx = function(cctx: Pointer): csize_t; cdecl;
  TZSTD_createDCtx = function: Pointer; cdecl;
  TZSTD_freeDCtx = function(dctx: Pointer): csize_t; cdecl;
  TZSTD_compressCCtx = function(cctx: Pointer; dst: Pointer; dstCapacity: csize_t;
    src: Pointer; srcSize: csize_t; level: cint): csize_t; cdecl;
  TZSTD_decompressDCtx = function(dctx: Pointer; dst: Pointer; dstCapacity: csize_t;
    src: Pointer; srcSize: csize_t): csize_t; cdecl;
  TZSTD_getFrameContentSize = function(src: Pointer; srcSize: csize_t): cuint64; cdecl;
  TZSTD_versionNumber = function: cuint; cdecl;

var
  LibHandle: TLibHandle = NilHandle;
  LibName: string = '';
  ZSTD_compressBound: TZSTD_compressBound;
  ZSTD_isError: TZSTD_isError;
  ZSTD_createCCtx: TZSTD_createCCtx;
  ZSTD_freeCCtx: TZSTD_freeCCtx;
  ZSTD_createDCtx: TZSTD_createDCtx;
  ZSTD_freeDCtx: TZSTD_freeDCtx;
  ZSTD_compressCCtx: TZSTD_compressCCtx;
  ZSTD_decompressDCtx: TZSTD_decompressDCtx;
  ZSTD_getFrameContentSize: TZSTD_getFrameContentSize;
  ZSTD_versionNumber: TZSTD_versionNumber;

const
{$IF DEFINED(WINDOWS)}
  LibNames: array[0..1] of string = ('libzstd.dll', 'zstd.dll');
{$ELSEIF DEFINED(DARWIN)}
  LibNames: array[0..1] of string = ('libzstd.1.dylib', 'libzstd.dylib');
{$ELSE}
  LibNames: array[0..1] of string = ('libzstd.so.1', 'libzstd.so');
{$ENDIF}
  ZSTD_CONTENTSIZE_UNKNOWN = cuint64($FFFFFFFFFFFFFFFF);
  ZSTD_CONTENTSIZE_ERROR = cuint64($FFFFFFFFFFFFFFFE);

procedure LoadZstd;
var
  I: Integer;
  H: TLibHandle;

  function Sym(const N: string): Pointer;
  begin
    Result := GetProcedureAddress(H, N);
    if Result = nil then
      raise Exception.Create(N);
  end;

begin
  for I := Low(LibNames) to High(LibNames) do
  begin
    H := LoadLibrary(LibNames[I]);
    if H = NilHandle then
      Continue;
    try
      Pointer(ZSTD_compressBound) := Sym('ZSTD_compressBound');
      Pointer(ZSTD_isError) := Sym('ZSTD_isError');
      Pointer(ZSTD_createCCtx) := Sym('ZSTD_createCCtx');
      Pointer(ZSTD_freeCCtx) := Sym('ZSTD_freeCCtx');
      Pointer(ZSTD_createDCtx) := Sym('ZSTD_createDCtx');
      Pointer(ZSTD_freeDCtx) := Sym('ZSTD_freeDCtx');
      Pointer(ZSTD_compressCCtx) := Sym('ZSTD_compressCCtx');
      Pointer(ZSTD_decompressDCtx) := Sym('ZSTD_decompressDCtx');
      Pointer(ZSTD_getFrameContentSize) := Sym('ZSTD_getFrameContentSize');
      Pointer(ZSTD_versionNumber) := Sym('ZSTD_versionNumber');
      LibHandle := H;
      LibName := LibNames[I];
      Exit;
    except
      UnloadLibrary(H);
    end;
  end;
end;

function KSZstdLibraryName: string;
begin
  Result := LibName;
end;

function KSZstdVersion: string;
var
  V: cuint;
begin
  if LibHandle = NilHandle then
    Exit('');
  V := ZSTD_versionNumber();
  Result := Format('%d.%d.%d', [V div 10000, (V div 100) mod 100, V mod 100]);
end;

{ TKSZstdCodec }

constructor TKSZstdCodec.Create;
begin
  inherited Create;
  FScratch := TKSByteBuffer.Create;
end;

destructor TKSZstdCodec.Destroy;
begin
  if FCCtx <> nil then
    ZSTD_freeCCtx(FCCtx);
  if FDCtx <> nil then
    ZSTD_freeDCtx(FDCtx);
  FScratch.Free;
  inherited Destroy;
end;

class function TKSZstdCodec.CodecID: TKSCodecID;
begin
  Result := KS_CODEC_ZSTD;
end;

class function TKSZstdCodec.CodecName: string;
begin
  Result := 'zstd';
end;

class function TKSZstdCodec.IsAvailable: Boolean;
begin
  Result := LibHandle <> NilHandle;
end;

function TKSZstdCodec.Encode(Src: TKSImage; const R: TKSRect;
  Output: TKSByteBuffer; out Format: TKSPixelFormat): Boolean;
var
  RawSize, Start: PtrInt;
  Bound, Res: csize_t;
  Lvl: cint;
begin
  Format := kpfBGR24;
  if LibHandle = NilHandle then
    Exit(False);
  if FCCtx = nil then
  begin
    FCCtx := ZSTD_createCCtx();
    if FCCtx = nil then
      Exit(False);
  end;
  RawSize := KSPackedSize(R, Format);
  FScratch.SetSize(RawSize);
  KSPackRect(Src, R, Format, FScratch.Memory);
  Bound := ZSTD_compressBound(RawSize);
  Start := Output.Size;
  Output.Reserve(Bound);
  Lvl := FLevel;
  if Lvl = 0 then
    Lvl := 1;
  Res := ZSTD_compressCCtx(FCCtx, Output.Memory + Start, Bound, FScratch.Memory,
    RawSize, Lvl);
  if ZSTD_isError(Res) <> 0 then
  begin
    Output.SetSize(Start);
    Exit(False);
  end;
  Output.SetSize(Start + PtrInt(Res));
  Result := True;
end;

procedure TKSZstdCodec.Decode(Data: PByte; DataSize: PtrInt;
  Format: TKSPixelFormat; Dst: TKSImage);
var
  Expected: PtrInt;
  Content: cuint64;
  Res: csize_t;
begin
  if LibHandle = NilHandle then
    raise EKSInvalidData.Create('zstd: library not available');
  Expected := PtrInt(Dst.Width) * Dst.Height * KSBytesPerPixel(Format);
  if DataSize <= 0 then
    raise EKSInvalidData.Create('zstd: empty data');
  Content := ZSTD_getFrameContentSize(Data, DataSize);
  if (Content = ZSTD_CONTENTSIZE_ERROR) or
    ((Content <> ZSTD_CONTENTSIZE_UNKNOWN) and (Content <> cuint64(Expected))) then
    raise EKSInvalidData.Create('zstd: unexpected content size');
  if FDCtx = nil then
  begin
    FDCtx := ZSTD_createDCtx();
    if FDCtx = nil then
      raise EKSInvalidData.Create('zstd: cannot create context');
  end;
  FScratch.SetSize(Expected);
  Res := ZSTD_decompressDCtx(FDCtx, FScratch.Memory, Expected, Data, DataSize);
  if (ZSTD_isError(Res) <> 0) or (PtrInt(Res) <> Expected) then
    raise EKSInvalidData.Create('zstd: decompression failed');
  KSUnpackRect(FScratch.Memory, Format, Dst);
end;

initialization
  LoadZstd;
  KSRegisterCodec(TKSZstdCodec);

finalization
  if LibHandle <> NilHandle then
    UnloadLibrary(LibHandle);

end.
