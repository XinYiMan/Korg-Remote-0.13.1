{ KorgScreenLibrary - frame encoder (source side).

  TKSFrameEncoder turns a list of regions (monitor + rectangle) into
  serialized messages:
    1. chooses a codec per region (TKSCodecPolicy + optional callback),
    2. encodes the regions in parallel (one TKSCodecCache per worker),
    3. packs the encoded blocks into one or more frame-part messages
       whose size does not exceed MaxMessageSize (a single block larger
       than the limit travels alone),
    4. hands every finished message to a sink (no transport knowledge).

  EncodeMonitorConfig produces the monitor configuration message.
  KSEncodeFrameToBytes is a convenience wrapper returning TBytes. }
unit KorgScreenEncoder;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenMemory, KorgScreenCodec,
  KorgScreenProtocol, KorgScreenParallel;

type
  TKSContentClass = (kccUnknown, kccSynthetic, kccPhotographic);

  TKSCodecPolicy = record
    DefaultCodec: TKSCodecID;
    { Used for key frames; KS_CODEC_NONE = DefaultCodec. }
    KeyFrameCodec: TKSCodecID;
    { Regions up to SmallRegionPixels use SmallRegionCodec (NONE = off). }
    SmallRegionCodec: TKSCodecID;
    SmallRegionPixels: Integer;
    { Regions classified as photographic use PhotoCodec (NONE = off). }
    PhotoCodec: TKSCodecID;
    PhotoMinPixels: Integer;          // do not classify smaller regions
    PhotoDistinctPercent: Integer;    // distinct colours in sample above this % = photo
    Quality: Integer;                 // 1..100, lossy codecs
    Level: Integer;                   // compression level, 0 = codec default
    { Use Raw when the codec output is not smaller than the raw data. }
    RawFallbackWhenLarger: Boolean;
    class function Default: TKSCodecPolicy; static;
  end;

  TKSEncodeRegion = record
    MonitorID: TKSMonitorID;
    Rect: TKSRect;          // monitor coordinates
  end;
  TKSEncodeRegionArray = array of TKSEncodeRegion;

  TKSFrameEncodeInfo = record
    StreamID: LongWord;
    ConfigID: LongWord;
    FrameID: TKSFrameID;
    BaseFrameID: TKSFrameID;
    Kind: TKSFrameKind;
    TimestampMicro: QWord;
  end;

  TKSMessageInfo = record
    MessageType: TKSMessageType;
    FrameID: TKSFrameID;
    Kind: TKSFrameKind;
    PartIndex, PartCount: Integer;
    UpdateCount: Integer;
  end;

  { Receives each finished message. Data is valid only during the call. }
  TKSMessageSink = procedure(Data: PByte; Size: PtrInt; const Info: TKSMessageInfo) of object;

  { Returns the image of a monitor (nil if unknown). }
  TKSImageLookup = function(AMonitorID: TKSMonitorID): TKSImage of object;

  TKSCodecSelectEvent = procedure(Sender: TObject; AMonitorID: TKSMonitorID;
    Image: TKSImage; const R: TKSRect; IsKeyFrame: Boolean;
    var Codec: TKSCodecID) of object;

  TKSEncodeStats = record
    Regions: Integer;
    Messages: Integer;
    RawBytes: Int64;          // BGRA32 size of the regions
    EncodedBytes: Int64;      // total size of the messages
    PerCodec: array[0..7] of Integer;  // count per codec id 0..7
    TimeMicro: QWord;
  end;

  TKSFrameEncoder = class
  private
    FPool: TKSWorkerPool;
    FOwnsPool: Boolean;
    FCaches: array of TKSCodecCache;
    FPolicy: TKSCodecPolicy;
    FMaxMessageSize: Integer;
    FIncludeCRC: Boolean;
    FIncludePixelCRC: Boolean;
    FOnSelectCodec: TKSCodecSelectEvent;
    FMsg: TKSByteBuffer;
    { job state }
    FJobBufs: array of TKSByteBuffer;
    FJobs: array of record
      MonitorID: TKSMonitorID;
      Rect: TKSRect;
      Image: TKSImage;
      Codec: TKSCodecID;
      Format: TKSPixelFormat;
      PixelCRC: LongWord;
      HasCRC: Boolean;
    end;
    FJobKey: Boolean;
    procedure EncodeJob(Index, Worker: Integer);
    procedure SetPolicy(const AValue: TKSCodecPolicy);
    function ChooseCodec(Image: TKSImage; const R: TKSRect; AMonitorID: TKSMonitorID): TKSCodecID;
  public
    constructor Create(APool: TKSWorkerPool = nil);
    destructor Destroy; override;
    procedure EncodeMonitorConfig(const Msg: TKSMonitorConfigMsg; Sink: TKSMessageSink);
    { Encodes and emits a frame. Returns statistics. A frame with no
      regions is emitted as one message with zero updates. }
    function EncodeFrame(const Info: TKSFrameEncodeInfo; const Regions: TKSEncodeRegionArray;
      Lookup: TKSImageLookup; Sink: TKSMessageSink): TKSEncodeStats;
    property Policy: TKSCodecPolicy read FPolicy write SetPolicy;
    property MaxMessageSize: Integer read FMaxMessageSize write FMaxMessageSize;
    property IncludeCRC: Boolean read FIncludeCRC write FIncludeCRC;
    { Adds a CRC-32 of the decoded pixels to lossless blocks; the
      receiver verifies the reconstruction end-to-end. }
    property IncludePixelCRC: Boolean read FIncludePixelCRC write FIncludePixelCRC;
    { Called from worker threads. }
    property OnSelectCodec: TKSCodecSelectEvent read FOnSelectCodec write FOnSelectCodec;
  end;

{ Heuristic content classification on a sample of at most 1024 pixels. }
function KSClassifyContent(Img: TKSImage; const R: TKSRect; DistinctPercent: Integer): TKSContentClass;

{ CRC-32 of the BGRA32 rows of R (as decoded by the receiver). }
function KSRectPixelCRC(Img: TKSImage; const R: TKSRect): LongWord;

{ Best available lossless codec: zstd if loaded, else zlib, else raw. }
function KSBestLosslessCodec: TKSCodecID;

implementation

uses
  KorgScreenCRC, KorgScreenStatistics,
  KorgScreenCodecRaw;  // Raw is the mandatory fallback, always registered

function KSBestLosslessCodec: TKSCodecID;
begin
  if KSCodecAvailable(KS_CODEC_ZSTD) then
    Result := KS_CODEC_ZSTD
  else if KSCodecAvailable(KS_CODEC_ZLIB) then
    Result := KS_CODEC_ZLIB
  else
    Result := KS_CODEC_RAW;
end;

class function TKSCodecPolicy.Default: TKSCodecPolicy;
begin
  Result.DefaultCodec := KSBestLosslessCodec;
  Result.KeyFrameCodec := KS_CODEC_NONE;
  Result.SmallRegionCodec := KS_CODEC_NONE;
  Result.SmallRegionPixels := 0;
  Result.PhotoCodec := KS_CODEC_NONE;
  Result.PhotoMinPixels := 128 * 128;
  Result.PhotoDistinctPercent := 60;
  Result.Quality := 80;
  Result.Level := 0;
  Result.RawFallbackWhenLarger := True;
end;

{$PUSH}{$Q-}{$R-}
function KSClassifyContent(Img: TKSImage; const R: TKSRect; DistinctPercent: Integer): TKSContentClass;
const
  TableSize = 2048;   // power of two, > 2 * max samples
var
  Table: array[0..TableSize - 1] of LongWord;
  Used: array[0..TableSize - 1] of Boolean;
  StepX, StepY, X, Y, Samples, Distinct: Integer;
  C: LongWord;
  H: LongWord;
begin
  if R.IsEmpty then
    Exit(kccUnknown);
  FillChar(Used, SizeOf(Used), 0);
  StepX := R.Width div 32;
  if StepX < 1 then StepX := 1;
  StepY := R.Height div 32;
  if StepY < 1 then StepY := 1;
  Samples := 0;
  Distinct := 0;
  Y := R.Y;
  while Y < R.Bottom do
  begin
    X := R.X;
    while X < R.Right do
    begin
      C := PLongWord(Img.PixelPtr(X, Y))^ and $00FFFFFF;
      H := LongWord(QWord(C) * 2654435761) shr 21;   // 11 bits
      while Used[H] and (Table[H] <> C) do
        H := (H + 1) and (TableSize - 1);
      if not Used[H] then
      begin
        Used[H] := True;
        Table[H] := C;
        Inc(Distinct);
      end;
      Inc(Samples);
      Inc(X, StepX);
    end;
    Inc(Y, StepY);
  end;
  if Samples = 0 then
    Exit(kccUnknown);
  if Distinct * 100 > Samples * DistinctPercent then
    Result := kccPhotographic
  else
    Result := kccSynthetic;
end;
{$POP}

function KSRectPixelCRC(Img: TKSImage; const R: TKSRect): LongWord;
var
  Y: Integer;
begin
  Result := 0;
  for Y := R.Y to R.Bottom - 1 do
    Result := KSCRC32(Result, Img.PixelPtr(R.X, Y), PtrUInt(R.Width) * 4);
end;

{ TKSFrameEncoder }

constructor TKSFrameEncoder.Create(APool: TKSWorkerPool);
var
  I: Integer;
begin
  inherited Create;
  FPool := APool;
  if FPool = nil then
  begin
    FPool := TKSWorkerPool.Create(0);
    FOwnsPool := True;
  end;
  SetLength(FCaches, FPool.WorkerCount);
  for I := 0 to High(FCaches) do
    FCaches[I] := TKSCodecCache.Create;
  FMsg := TKSByteBuffer.Create;
  FMaxMessageSize := 1024 * 1024;
  FIncludeCRC := True;
  SetPolicy(TKSCodecPolicy.Default);
end;

destructor TKSFrameEncoder.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FCaches) do
    FCaches[I].Free;
  for I := 0 to High(FJobBufs) do
    FJobBufs[I].Free;
  FMsg.Free;
  if FOwnsPool then
    FPool.Free;
  inherited Destroy;
end;

procedure TKSFrameEncoder.SetPolicy(const AValue: TKSCodecPolicy);
var
  I: Integer;
begin
  FPolicy := AValue;
  for I := 0 to High(FCaches) do
    FCaches[I].Configure(FPolicy.Quality, FPolicy.Level);
end;

function TKSFrameEncoder.ChooseCodec(Image: TKSImage; const R: TKSRect;
  AMonitorID: TKSMonitorID): TKSCodecID;
begin
  Result := FPolicy.DefaultCodec;
  if FJobKey and (FPolicy.KeyFrameCodec <> KS_CODEC_NONE) then
    Result := FPolicy.KeyFrameCodec
  else if (FPolicy.SmallRegionCodec <> KS_CODEC_NONE) and (R.Area <= FPolicy.SmallRegionPixels) then
    Result := FPolicy.SmallRegionCodec
  else if (FPolicy.PhotoCodec <> KS_CODEC_NONE) and (R.Area >= FPolicy.PhotoMinPixels) and
    (KSClassifyContent(Image, R, FPolicy.PhotoDistinctPercent) = kccPhotographic) then
    Result := FPolicy.PhotoCodec;
  if Assigned(FOnSelectCodec) then
    FOnSelectCodec(Self, AMonitorID, Image, R, FJobKey, Result);
end;

procedure TKSFrameEncoder.EncodeJob(Index, Worker: Integer);
var
  Buf: TKSByteBuffer;
  Codec: TKSCodec;
  ID: TKSCodecID;
  Fmt: TKSPixelFormat;
  Ok: Boolean;
  RawPacked: PtrInt;
begin
  Buf := FJobBufs[Index];
  Buf.Reset;
  ID := ChooseCodec(FJobs[Index].Image, FJobs[Index].Rect, FJobs[Index].MonitorID);
  Codec := FCaches[Worker].Get(ID);
  Ok := False;
  Fmt := kpfBGR24;
  if (Codec <> nil) and (ID <> KS_CODEC_RAW) then
  begin
    Ok := Codec.Encode(FJobs[Index].Image, FJobs[Index].Rect, Buf, Fmt);
    if Ok and FPolicy.RawFallbackWhenLarger and Codec.IsLossless then
    begin
      RawPacked := KSPackedSize(FJobs[Index].Rect, kpfBGR24);
      if Buf.Size >= RawPacked then
        Ok := False;
    end;
    if not Ok then
      Buf.Reset;
  end;
  if not Ok then
  begin
    ID := KS_CODEC_RAW;
    Codec := FCaches[Worker].Get(KS_CODEC_RAW);
    Codec.Encode(FJobs[Index].Image, FJobs[Index].Rect, Buf, Fmt);
  end;
  FJobs[Index].Codec := ID;
  FJobs[Index].Format := Fmt;
  FJobs[Index].HasCRC := FIncludePixelCRC and Codec.IsLossless;
  if FJobs[Index].HasCRC then
    FJobs[Index].PixelCRC := KSRectPixelCRC(FJobs[Index].Image, FJobs[Index].Rect)
  else
    FJobs[Index].PixelCRC := 0;
end;

procedure TKSFrameEncoder.EncodeMonitorConfig(const Msg: TKSMonitorConfigMsg;
  Sink: TKSMessageSink);
var
  W: TKSWriter;
  Start: PtrInt;
  Info: TKSMessageInfo;
begin
  FMsg.Reset;
  W.Init(FMsg);
  Start := KSBeginMessage(W, kmtMonitorConfig);
  KSSerializeMonitorConfig(W, Msg);
  KSEndMessage(W, Start, FIncludeCRC);
  Info := Default(TKSMessageInfo);
  Info.MessageType := kmtMonitorConfig;
  Info.PartCount := 1;
  Sink(FMsg.Memory, FMsg.Size, Info);
end;

function TKSFrameEncoder.EncodeFrame(const Info: TKSFrameEncodeInfo;
  const Regions: TKSEncodeRegionArray; Lookup: TKSImageLookup;
  Sink: TKSMessageSink): TKSEncodeStats;
const
  BlockOverhead = 2 + KS_BLOCK_HEADER_V1;
  FrameOverhead = KS_ENVELOPE_SIZE + 2 + KS_FRAME_HEADER_V1;
var
  N, I, J, PartStart, PartCount, PartIdx: Integer;
  Parts: array of record First, Count: Integer; end;
  Size: Int64;
  Img: TKSImage;
  W: TKSWriter;
  Start: PtrInt;
  H: TKSFrameHeader;
  U: TKSUpdateHeader;
  MI: TKSMessageInfo;
  T0: QWord;
begin
  T0 := KSNowMicro;
  Result := Default(TKSEncodeStats);
  N := Length(Regions);
  SetLength(FJobs, N);
  if Length(FJobBufs) < N then
  begin
    I := Length(FJobBufs);
    SetLength(FJobBufs, N);
    for J := I to N - 1 do
      FJobBufs[J] := TKSByteBuffer.Create;
  end;
  for I := 0 to N - 1 do
  begin
    Img := Lookup(Regions[I].MonitorID);
    if Img = nil then
      raise EKorgScreen.CreateFmt('No image for monitor %u', [QWord(Regions[I].MonitorID)]);
    if Regions[I].Rect.IsEmpty or not Img.BoundsRect.ContainsRect(Regions[I].Rect) then
      raise EKorgScreen.CreateFmt('Region %s outside monitor %u',
        [Regions[I].Rect.ToString, QWord(Regions[I].MonitorID)]);
    FJobs[I].MonitorID := Regions[I].MonitorID;
    FJobs[I].Rect := Regions[I].Rect;
    FJobs[I].Image := Img;
    Inc(Result.RawBytes, Regions[I].Rect.Area * 4);
  end;
  FJobKey := KSIsKeyFrame(Info.Kind);
  FPool.ParallelFor(N, @EncodeJob);

  { Group blocks into parts. }
  Parts := nil;
  PartStart := 0;
  Size := FrameOverhead;
  for I := 0 to N - 1 do
  begin
    if (I > PartStart) and (Size + BlockOverhead + FJobBufs[I].Size > FMaxMessageSize) then
    begin
      SetLength(Parts, Length(Parts) + 1);
      Parts[High(Parts)].First := PartStart;
      Parts[High(Parts)].Count := I - PartStart;
      PartStart := I;
      Size := FrameOverhead;
    end;
    Inc(Size, BlockOverhead + FJobBufs[I].Size);
  end;
  SetLength(Parts, Length(Parts) + 1);
  Parts[High(Parts)].First := PartStart;
  Parts[High(Parts)].Count := N - PartStart;
  PartCount := Length(Parts);
  if PartCount > $FFFF then
    raise EKorgScreen.Create('Frame needs too many parts; increase MaxMessageSize');

  for PartIdx := 0 to PartCount - 1 do
  begin
    FMsg.Reset;
    W.Init(FMsg);
    Start := KSBeginMessage(W, kmtFrame);
    H.StreamID := Info.StreamID;
    H.ConfigID := Info.ConfigID;
    H.FrameID := Info.FrameID;
    H.BaseFrameID := Info.BaseFrameID;
    H.Kind := Info.Kind;
    H.Flags := 0;
    if PartIdx = PartCount - 1 then
      H.Flags := KS_FRAMEFLAG_LAST_PART;
    H.PartIndex := PartIdx;
    H.PartCount := PartCount;
    H.TimestampMicro := Info.TimestampMicro;
    H.UpdateCount := Parts[PartIdx].Count;
    KSSerializeFrameHeader(W, H);
    for J := Parts[PartIdx].First to Parts[PartIdx].First + Parts[PartIdx].Count - 1 do
    begin
      U.MonitorID := FJobs[J].MonitorID;
      U.X := FJobs[J].Rect.X;
      U.Y := FJobs[J].Rect.Y;
      U.Width := FJobs[J].Rect.Width;
      U.Height := FJobs[J].Rect.Height;
      U.PixelFormat := FJobs[J].Format;
      U.Codec := FJobs[J].Codec;
      U.Flags := 0;
      if FJobs[J].HasCRC then
        U.Flags := U.Flags or KS_BLOCKFLAG_PIXEL_CRC;
      U.RawSize := LongWord(KSPackedSize(FJobs[J].Rect, FJobs[J].Format));
      U.DataSize := FJobBufs[J].Size;
      U.PixelCRC := FJobs[J].PixelCRC;
      KSSerializeUpdate(W, U, FJobBufs[J].Memory);
      if FJobs[J].Codec <= High(Result.PerCodec) then
        Inc(Result.PerCodec[FJobs[J].Codec]);
    end;
    KSEndMessage(W, Start, FIncludeCRC);
    MI.MessageType := kmtFrame;
    MI.FrameID := Info.FrameID;
    MI.Kind := Info.Kind;
    MI.PartIndex := PartIdx;
    MI.PartCount := PartCount;
    MI.UpdateCount := Parts[PartIdx].Count;
    Inc(Result.EncodedBytes, FMsg.Size);
    Sink(FMsg.Memory, FMsg.Size, MI);
  end;
  for I := 0 to N - 1 do
    FJobs[I].Image := nil;
  Result.Regions := N;
  Result.Messages := PartCount;
  Result.TimeMicro := KSNowMicro - T0;
end;

end.
