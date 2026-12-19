{ KorgScreenLibrary - PNG (KS_CODEC_PNG) and JPEG (KS_CODEC_JPEG) codecs.

  Both use fcl-image (pure Pascal, part of FPC): no external libraries.
  * PNG: lossless, intended for compatibility and debugging (blocks can
    be dumped and opened with any viewer). Slower than zlib/zstd.
  * JPEG: lossy, Quality 1..100 (SetCaptureQuality). Suited to
    photographic/video content. Decoded pixels are not identical to the
    source, so the sender's reference must not assume they are (the diff
    engine compares against the captured source, which is correct).

  TKSFPImageAdapter exposes a rectangle of a TKSImage as a
  TFPCustomImage, so encoding/decoding happens without an intermediate
  full-color (16 bit/channel) image copy.

  Untrusted input: before invoking the fcl-image readers, the image
  dimensions are extracted from the PNG IHDR / JPEG SOF header and must
  equal the update rectangle; the adapter also rejects any SetSize to a
  different size. }
unit KorgScreenCodecImage;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, Classes, FPImage, KorgScreenTypes, KorgScreenBuffer, KorgScreenMemory,
  KorgScreenCodec;

type
  TKSFPImageAdapter = class(TFPCustomImage)
  private
    FImg: TKSImage;
    FOffX, FOffY: Integer;
    FExpectedW, FExpectedH: Integer;
    FLocked: Boolean;
  protected
    procedure SetInternalColor(x, y: Integer; const Value: TFPColor); override;
    function GetInternalColor(x, y: Integer): TFPColor; override;
    procedure SetInternalPixel(x, y: Integer; Value: Integer); override;
    function GetInternalPixel(x, y: Integer): Integer; override;
  public
    { Read/write view of rectangle R of AImg. }
    constructor CreateView(AImg: TKSImage; const R: TKSRect);
    procedure SetSize(AWidth, AHeight: Integer); override;
  end;

  TKSPNGCodec = class(TKSCodec)
  public
    class function CodecID: TKSCodecID; override;
    class function CodecName: string; override;
    function Encode(Src: TKSImage; const R: TKSRect; Output: TKSByteBuffer;
      out Format: TKSPixelFormat): Boolean; override;
    procedure Decode(Data: PByte; DataSize: PtrInt; Format: TKSPixelFormat;
      Dst: TKSImage); override;
  end;

  TKSJPEGCodec = class(TKSCodec)
  public
    class function CodecID: TKSCodecID; override;
    class function CodecName: string; override;
    class function IsLossless: Boolean; override;
    function Encode(Src: TKSImage; const R: TKSRect; Output: TKSByteBuffer;
      out Format: TKSPixelFormat): Boolean; override;
    procedure Decode(Data: PByte; DataSize: PtrInt; Format: TKSPixelFormat;
      Dst: TKSImage); override;
  end;

{ Header probes (exposed for tests). Return False if not parseable. }
function KSProbePNGSize(Data: PByte; Size: PtrInt; out W, H: Integer): Boolean;
function KSProbeJPEGSize(Data: PByte; Size: PtrInt; out W, H: Integer): Boolean;

implementation

uses
  FPReadPNG, FPWritePNG, FPReadJPEG, FPWriteJPEG;

type
  { Read-only stream over existing memory (no copy). }
  TKSPointerStream = class(TCustomMemoryStream)
  public
    constructor Create(P: Pointer; ASize: PtrInt);
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

  { Write stream over a TKSByteBuffer, starting at its current end.
    Supports seeking within the written range (the PNG writer patches
    chunk headers). }
  TKSBufferStream = class(TStream)
  private
    FBuf: TKSByteBuffer;
    FBase: PtrInt;
    FPos: PtrInt;
  protected
    function GetSize: Int64; override;
  public
    constructor Create(ABuf: TKSByteBuffer);
    function Write(const Buffer; Count: LongInt): LongInt; override;
    function Read(var Buffer; Count: LongInt): LongInt; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
  end;

constructor TKSPointerStream.Create(P: Pointer; ASize: PtrInt);
begin
  inherited Create;
  SetPointer(P, ASize);
end;

function TKSPointerStream.Write(const Buffer; Count: LongInt): LongInt;
begin
  raise EStreamError.Create('Read-only stream');
end;

constructor TKSBufferStream.Create(ABuf: TKSByteBuffer);
begin
  inherited Create;
  FBuf := ABuf;
  FBase := ABuf.Size;
  FPos := 0;
end;

function TKSBufferStream.GetSize: Int64;
begin
  Result := FBuf.Size - FBase;
end;

function TKSBufferStream.Write(const Buffer; Count: LongInt): LongInt;
var
  EndPos: PtrInt;
begin
  if Count <= 0 then
    Exit(0);
  EndPos := FBase + FPos + Count;
  if EndPos > FBuf.Size then
    FBuf.SetSize(EndPos);
  Move(Buffer, (FBuf.Memory + FBase + FPos)^, Count);
  Inc(FPos, Count);
  Result := Count;
end;

function TKSBufferStream.Read(var Buffer; Count: LongInt): LongInt;
var
  Avail: PtrInt;
begin
  Avail := FBuf.Size - FBase - FPos;
  if Count > Avail then
    Count := Avail;
  if Count <= 0 then
    Exit(0);
  Move((FBuf.Memory + FBase + FPos)^, Buffer, Count);
  Inc(FPos, Count);
  Result := Count;
end;

function TKSBufferStream.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
var
  NewPos: Int64;
begin
  case Origin of
    soBeginning: NewPos := Offset;
    soCurrent: NewPos := FPos + Offset;
  else
    NewPos := GetSize + Offset;
  end;
  if (NewPos < 0) or (NewPos > GetSize) then
    raise EStreamError.Create('Seek outside written data');
  FPos := NewPos;
  Result := NewPos;
end;

{ TKSFPImageAdapter }

constructor TKSFPImageAdapter.CreateView(AImg: TKSImage; const R: TKSRect);
begin
  FImg := AImg;
  FOffX := R.X;
  FOffY := R.Y;
  FExpectedW := R.Width;
  FExpectedH := R.Height;
  inherited Create(R.Width, R.Height);
  FLocked := True;
end;

procedure TKSFPImageAdapter.SetSize(AWidth, AHeight: Integer);
begin
  if FLocked and ((AWidth <> FExpectedW) or (AHeight <> FExpectedH)) then
    raise EKSInvalidData.CreateFmt('Embedded image is %dx%d, expected %dx%d',
      [AWidth, AHeight, FExpectedW, FExpectedH]);
  inherited SetSize(AWidth, AHeight);
end;

procedure TKSFPImageAdapter.SetInternalColor(x, y: Integer; const Value: TFPColor);
var
  P: PByte;
begin
  if (x < 0) or (y < 0) or (x >= FExpectedW) or (y >= FExpectedH) then
    Exit;
  P := FImg.PixelPtr(FOffX + x, FOffY + y);
  P[0] := Value.Blue shr 8;
  P[1] := Value.Green shr 8;
  P[2] := Value.Red shr 8;
  P[3] := 255;
end;

function TKSFPImageAdapter.GetInternalColor(x, y: Integer): TFPColor;
var
  P: PByte;
begin
  P := FImg.PixelPtr(FOffX + x, FOffY + y);
  Result.Blue := P[0] or (Word(P[0]) shl 8);
  Result.Green := P[1] or (Word(P[1]) shl 8);
  Result.Red := P[2] or (Word(P[2]) shl 8);
  Result.Alpha := alphaOpaque;
end;

procedure TKSFPImageAdapter.SetInternalPixel(x, y: Integer; Value: Integer);
begin
  { palette images are converted through Colors[] by the readers }
end;

function TKSFPImageAdapter.GetInternalPixel(x, y: Integer): Integer;
begin
  Result := 0;
end;

{ header probes }

function KSProbePNGSize(Data: PByte; Size: PtrInt; out W, H: Integer): Boolean;
const
  Sig: array[0..7] of Byte = (137, 80, 78, 71, 13, 10, 26, 10);

  function BE32(P: PByte): Int64;
  begin
    Result := (Int64(P[0]) shl 24) or (Int64(P[1]) shl 16) or (Int64(P[2]) shl 8) or P[3];
  end;

var
  WW, HH: Int64;
begin
  W := 0; H := 0;
  Result := False;
  if (Size < 24) or (CompareByte(Data^, Sig[0], 8) <> 0) then
    Exit;
  if (Data[12] <> Ord('I')) or (Data[13] <> Ord('H')) or (Data[14] <> Ord('D')) or
    (Data[15] <> Ord('R')) then
    Exit;
  WW := BE32(Data + 16);
  HH := BE32(Data + 20);
  if (WW <= 0) or (HH <= 0) or (WW > High(Integer)) or (HH > High(Integer)) then
    Exit;
  W := WW; H := HH;
  Result := True;
end;

function KSProbeJPEGSize(Data: PByte; Size: PtrInt; out W, H: Integer): Boolean;
var
  Pos: PtrInt;
  Marker: Byte;
  SegLen: Integer;
begin
  W := 0; H := 0;
  Result := False;
  if (Size < 4) or (Data[0] <> $FF) or (Data[1] <> $D8) then
    Exit;
  Pos := 2;
  while Pos + 4 <= Size do
  begin
    if Data[Pos] <> $FF then
      Exit;
    Marker := Data[Pos + 1];
    if Marker = $FF then
    begin
      Inc(Pos);       // fill byte
      Continue;
    end;
    if (Marker = $D8) or ((Marker >= $D0) and (Marker <= $D7)) or (Marker = $01) then
    begin
      Inc(Pos, 2);    // markers without length
      Continue;
    end;
    if (Marker = $D9) or (Marker = $DA) then
      Exit;           // EOI / SOS before any SOF
    SegLen := (Integer(Data[Pos + 2]) shl 8) or Data[Pos + 3];
    if SegLen < 2 then
      Exit;
    if (Marker >= $C0) and (Marker <= $CF) and (Marker <> $C4) and (Marker <> $C8) and
      (Marker <> $CC) then
    begin
      if Pos + 9 > Size then
        Exit;
      H := (Integer(Data[Pos + 5]) shl 8) or Data[Pos + 6];
      W := (Integer(Data[Pos + 7]) shl 8) or Data[Pos + 8];
      Exit((W > 0) and (H > 0));
    end;
    Inc(Pos, 2 + SegLen);
  end;
end;

{ shared helpers }

procedure DecodeWith(Reader: TFPCustomImageReader; Data: PByte; DataSize: PtrInt;
  Dst: TKSImage);
var
  S: TKSPointerStream;
  A: TKSFPImageAdapter;
begin
  S := TKSPointerStream.Create(Data, DataSize);
  A := TKSFPImageAdapter.CreateView(Dst, Dst.BoundsRect);
  try
    try
      A.LoadFromStream(S, Reader);
    except
      on E: EKSInvalidData do
        raise;
      on E: Exception do
        raise EKSInvalidData.Create('Image decode failed: ' + E.Message);
    end;
  finally
    A.Free;
    S.Free;
  end;
end;

{ TKSPNGCodec }

class function TKSPNGCodec.CodecID: TKSCodecID;
begin
  Result := KS_CODEC_PNG;
end;

class function TKSPNGCodec.CodecName: string;
begin
  Result := 'png';
end;

function TKSPNGCodec.Encode(Src: TKSImage; const R: TKSRect;
  Output: TKSByteBuffer; out Format: TKSPixelFormat): Boolean;
var
  A: TKSFPImageAdapter;
  Wr: TFPWriterPNG;
  S: TKSBufferStream;
begin
  Format := kpfBGR24;
  A := TKSFPImageAdapter.CreateView(Src, R);
  Wr := TFPWriterPNG.Create;
  S := TKSBufferStream.Create(Output);
  try
    Wr.UseAlpha := False;
    Wr.WordSized := False;
    Wr.Indexed := False;
    Wr.GrayScale := False;
    A.SaveToStream(S, Wr);
    Result := True;
  finally
    S.Free;
    Wr.Free;
    A.Free;
  end;
end;

procedure TKSPNGCodec.Decode(Data: PByte; DataSize: PtrInt;
  Format: TKSPixelFormat; Dst: TKSImage);
var
  W, H: Integer;
  Rd: TFPReaderPNG;
begin
  if not KSProbePNGSize(Data, DataSize, W, H) then
    raise EKSInvalidData.Create('png: invalid header');
  if (W <> Dst.Width) or (H <> Dst.Height) then
    raise EKSInvalidData.Create('png: size mismatch');
  Rd := TFPReaderPNG.Create;
  try
    DecodeWith(Rd, Data, DataSize, Dst);
  finally
    Rd.Free;
  end;
end;

{ TKSJPEGCodec }

class function TKSJPEGCodec.CodecID: TKSCodecID;
begin
  Result := KS_CODEC_JPEG;
end;

class function TKSJPEGCodec.CodecName: string;
begin
  Result := 'jpeg';
end;

class function TKSJPEGCodec.IsLossless: Boolean;
begin
  Result := False;
end;

function TKSJPEGCodec.Encode(Src: TKSImage; const R: TKSRect;
  Output: TKSByteBuffer; out Format: TKSPixelFormat): Boolean;
var
  A: TKSFPImageAdapter;
  Wr: TFPWriterJPEG;
  S: TKSBufferStream;
begin
  Format := kpfBGR24;
  A := TKSFPImageAdapter.CreateView(Src, R);
  Wr := TFPWriterJPEG.Create;
  S := TKSBufferStream.Create(Output);
  try
    Wr.CompressionQuality := FQuality;
    A.SaveToStream(S, Wr);
    Result := True;
  finally
    S.Free;
    Wr.Free;
    A.Free;
  end;
end;

procedure TKSJPEGCodec.Decode(Data: PByte; DataSize: PtrInt;
  Format: TKSPixelFormat; Dst: TKSImage);
var
  W, H: Integer;
  Rd: TFPReaderJPEG;
begin
  if not KSProbeJPEGSize(Data, DataSize, W, H) then
    raise EKSInvalidData.Create('jpeg: invalid header');
  if (W <> Dst.Width) or (H <> Dst.Height) then
    raise EKSInvalidData.Create('jpeg: size mismatch');
  Rd := TFPReaderJPEG.Create;
  try
    DecodeWith(Rd, Data, DataSize, Dst);
  finally
    Rd.Free;
  end;
end;

initialization
  KSRegisterCodec(TKSPNGCodec);
  KSRegisterCodec(TKSJPEGCodec);

end.
