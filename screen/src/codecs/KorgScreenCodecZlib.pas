{ KorgScreenLibrary - Deflate codec (KS_CODEC_ZLIB).

  Lossless. Pixels are packed as BGR24 and compressed with zlib format
  (RFC 1950) using paszlib, the pure Pascal zlib shipped with FPC: no
  external library is needed on any platform.

  Level: 0 = codec default (1, fastest), 1..9 zlib levels.

  Decoding: the decompressed size is known in advance from the block
  header (Width*Height*3); inflation is bounded by that size and any
  other outcome is rejected, so a "zip bomb" cannot allocate memory. }
unit KorgScreenCodecZlib;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenMemory, KorgScreenCodec;

type
  TKSZlibCodec = class(TKSCodec)
  private
    FScratch: TKSByteBuffer;
  public
    constructor Create; override;
    destructor Destroy; override;
    class function CodecID: TKSCodecID; override;
    class function CodecName: string; override;
    function Encode(Src: TKSImage; const R: TKSRect; Output: TKSByteBuffer;
      out Format: TKSPixelFormat): Boolean; override;
    procedure Decode(Data: PByte; DataSize: PtrInt; Format: TKSPixelFormat;
      Dst: TKSImage); override;
  end;

implementation

uses
  paszlib, zbase;

constructor TKSZlibCodec.Create;
begin
  inherited Create;
  FScratch := TKSByteBuffer.Create;
end;

destructor TKSZlibCodec.Destroy;
begin
  FScratch.Free;
  inherited Destroy;
end;

class function TKSZlibCodec.CodecID: TKSCodecID;
begin
  Result := KS_CODEC_ZLIB;
end;

class function TKSZlibCodec.CodecName: string;
begin
  Result := 'zlib';
end;

function TKSZlibCodec.Encode(Src: TKSImage; const R: TKSRect;
  Output: TKSByteBuffer; out Format: TKSPixelFormat): Boolean;
var
  RawSize: PtrInt;
  Bound: PtrInt;
  DestLen: Cardinal;
  Start: PtrInt;
  Lvl, Res: LongInt;
begin
  Format := kpfBGR24;
  RawSize := KSPackedSize(R, Format);
  FScratch.SetSize(RawSize);
  KSPackRect(Src, R, Format, FScratch.Memory);
  Bound := RawSize + (RawSize shr 8) + 64;
  Start := Output.Size;
  Output.Reserve(Bound);
  DestLen := Bound;
  Lvl := FLevel;
  if (Lvl <= 0) or (Lvl > 9) then
    Lvl := 1;
  Res := compress2(PChar(Output.Memory + Start), DestLen, PChar(FScratch.Memory),
    RawSize, Lvl);
  if Res <> Z_OK then
  begin
    Output.SetSize(Start);
    Exit(False);
  end;
  Output.SetSize(Start + PtrInt(DestLen));
  Result := True;
end;

procedure TKSZlibCodec.Decode(Data: PByte; DataSize: PtrInt;
  Format: TKSPixelFormat; Dst: TKSImage);
var
  Expected: PtrInt;
  DestLen: Cardinal;
  Res: LongInt;
begin
  Expected := PtrInt(Dst.Width) * Dst.Height * KSBytesPerPixel(Format);
  if (DataSize <= 0) or (Expected <= 0) then
    raise EKSInvalidData.Create('zlib: empty data');
  FScratch.SetSize(Expected);
  DestLen := Expected;
  try
    Res := uncompress(PChar(FScratch.Memory), DestLen, PChar(Data), DataSize);
  except
    on E: Exception do
      raise EKSInvalidData.Create('zlib: ' + E.Message);
  end;
  if (Res <> Z_OK) or (PtrInt(DestLen) <> Expected) then
    raise EKSInvalidData.CreateFmt('zlib: decompression failed (%d, %u/%d bytes)',
      [Res, QWord(DestLen), Expected]);
  KSUnpackRect(FScratch.Memory, Format, Dst);
end;

initialization
  KSRegisterCodec(TKSZlibCodec);

end.
