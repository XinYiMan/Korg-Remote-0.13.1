{ KorgScreenLibrary - message decoder (receiver side).

  TKSFrameDecoder.DecodeMessage parses one message received from the
  transport and fully validates it BEFORE anything is applied:
    * envelope: magic, major version, exact length, CRC-32, size limit,
    * monitor configuration: counts, sizes, total surface, unique IDs,
    * frame header: FrameID, parts, update count,
    * every update block: monitor exists, rectangle inside the monitor
      (64-bit arithmetic), RawSize consistent, data inside the message,
      codec known and available,
    * decompression into per-update scratch images (bounded by the
      rectangle size), optional pixel CRC verification.
  Any failure raises EKSInvalidData (or EKSLimitExceeded) and leaves the
  caller's state untouched, so applying a message is atomic.

  Decoding of the blocks of one message runs in parallel when a worker
  pool is provided. }
unit KorgScreenDecoder;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenCodec, KorgScreenProtocol,
  KorgScreenParallel;

type
  TKSDecodedUpdate = record
    MonitorID: TKSMonitorID;
    Rect: TKSRect;          // monitor coordinates, validated
    Codec: TKSCodecID;
    EncodedSize: LongWord;
    Image: TKSImage;        // decoded pixels (owned by the message)
  end;

  { Result of DecodeMessage. Reuse the same instance for successive
    messages: images are recycled. }
  TKSDecodedMessage = class
  private
    FImages: array of TKSImage;
    function GetImage(Index: Integer): TKSImage;
  public
    Envelope: TKSEnvelope;
    MessageType: TKSMessageType;
    Config: TKSMonitorConfigMsg;      // kmtMonitorConfig
    Frame: TKSFrameHeader;            // kmtFrame
    Updates: array of TKSDecodedUpdate;
    UpdateCount: Integer;
    MessageSize: PtrInt;
    DecodedPixelBytes: Int64;
    destructor Destroy; override;
    procedure Clear;
  end;

  TKSFrameDecoder = class
  private
    FPool: TKSWorkerPool;
    FOwnsPool: Boolean;
    FCaches: array of TKSCodecCache;
    FLimits: TKSDecodeLimits;
    FVerifyPixelCRC: Boolean;
    { job state }
    FJobRefs: array of TKSUpdateRef;
    FJobMsg: TKSDecodedMessage;
    procedure DecodeJob(Index, Worker: Integer);
  public
    constructor Create(APool: TKSWorkerPool = nil);
    destructor Destroy; override;
    { Decodes and validates one message. Monitors is the configuration
      the receiver currently uses (needed to validate frame updates; it
      is ignored for configuration messages). }
    procedure DecodeMessage(Data: PByte; Size: PtrInt;
      const Monitors: TKSMonitorInfoArray; Msg: TKSDecodedMessage);
    property Limits: TKSDecodeLimits read FLimits write FLimits;
    property VerifyPixelCRC: Boolean read FVerifyPixelCRC write FVerifyPixelCRC;
  end;

implementation

uses
  KorgScreenEncoder,  // KSRectPixelCRC
  KorgScreenCodecRaw;

{ TKSDecodedMessage }

destructor TKSDecodedMessage.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FImages) do
    FImages[I].Free;
  inherited Destroy;
end;

procedure TKSDecodedMessage.Clear;
begin
  UpdateCount := 0;
  DecodedPixelBytes := 0;
  Config.Monitors := nil;
end;

function TKSDecodedMessage.GetImage(Index: Integer): TKSImage;
var
  I: Integer;
begin
  if Index >= Length(FImages) then
  begin
    I := Length(FImages);
    SetLength(FImages, Index + 1);
    for I := I to Index do
      FImages[I] := TKSImage.Create;
  end;
  Result := FImages[Index];
end;

{ TKSFrameDecoder }

constructor TKSFrameDecoder.Create(APool: TKSWorkerPool);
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
  FLimits := TKSDecodeLimits.Default;
  FVerifyPixelCRC := True;
end;

destructor TKSFrameDecoder.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FCaches) do
    FCaches[I].Free;
  if FOwnsPool then
    FPool.Free;
  inherited Destroy;
end;

procedure TKSFrameDecoder.DecodeJob(Index, Worker: Integer);
var
  Ref: TKSUpdateRef;
  Codec: TKSCodec;
  Img: TKSImage;
begin
  Ref := FJobRefs[Index];
  Img := FJobMsg.Updates[Index].Image;
  Codec := FCaches[Worker].Get(Ref.Header.Codec);
  if Codec = nil then
    raise EKSInvalidData.CreateFmt('Codec %d not available', [Ref.Header.Codec]);
  Codec.Decode(Ref.Data, Ref.Header.DataSize, Ref.Header.PixelFormat, Img);
  if FVerifyPixelCRC and ((Ref.Header.Flags and KS_BLOCKFLAG_PIXEL_CRC) <> 0) and
    Codec.IsLossless then
    if KSRectPixelCRC(Img, Img.BoundsRect) <> Ref.Header.PixelCRC then
      raise EKSInvalidData.Create('Pixel CRC mismatch');
end;

procedure TKSFrameDecoder.DecodeMessage(Data: PByte; Size: PtrInt;
  const Monitors: TKSMonitorInfoArray; Msg: TKSDecodedMessage);
var
  R: TKSReader;
  I, J, MonIdx: Integer;
  Ref: TKSUpdateRef;
  Img: TKSImage;
  Total: Int64;
begin
  Msg.Clear;
  Msg.MessageSize := Size;
  R := KSReadEnvelope(Data, Size, FLimits, Msg.Envelope);
  Msg.MessageType := Msg.Envelope.MessageType;
  case Msg.MessageType of
    kmtMonitorConfig:
      Msg.Config := KSDeserializeMonitorConfig(R, FLimits);
    kmtFrame:
      begin
        Msg.Frame := KSDeserializeFrameHeader(R, FLimits);
        { Each block needs at least its header: reject absurd counts
          before allocating anything. }
        if Int64(Msg.Frame.UpdateCount) * (2 + KS_BLOCK_HEADER_V1) > R.Remaining then
          raise EKSInvalidData.Create('Update count inconsistent with message size');
        SetLength(FJobRefs, Msg.Frame.UpdateCount);
        if Length(Msg.Updates) < Integer(Msg.Frame.UpdateCount) then
          SetLength(Msg.Updates, Msg.Frame.UpdateCount);
        Total := 0;
        for I := 0 to Integer(Msg.Frame.UpdateCount) - 1 do
        begin
          Ref := KSDeserializeUpdate(R, FLimits);
          MonIdx := -1;
          for J := 0 to High(Monitors) do
            if Monitors[J].MonitorID = Ref.Header.MonitorID then
            begin
              MonIdx := J;
              Break;
            end;
          if MonIdx < 0 then
            raise EKSInvalidData.CreateFmt('Update for unknown monitor %u', [QWord(Ref.Header.MonitorID)]);
          { 64-bit checks: X+W and Y+H cannot overflow. }
          if (Int64(Ref.Header.X) + Ref.Header.Width > Monitors[MonIdx].Width) or
            (Int64(Ref.Header.Y) + Ref.Header.Height > Monitors[MonIdx].Height) then
            raise EKSInvalidData.CreateFmt('Update %u,%u %ux%u outside monitor %u (%dx%d)',
              [QWord(Ref.Header.X), QWord(Ref.Header.Y), QWord(Ref.Header.Width),
               QWord(Ref.Header.Height), QWord(Ref.Header.MonitorID), Monitors[MonIdx].Width, Monitors[MonIdx].Height]);
          if not KSCodecAvailable(Ref.Header.Codec) then
            raise EKSInvalidData.CreateFmt('Unsupported codec %d', [Ref.Header.Codec]);
          Inc(Total, Int64(Ref.Header.Width) * Ref.Header.Height * 4);
          { A message cannot legitimately decode to more pixels than the
            whole configuration (plus overlaps); bound scratch memory. }
          if Total > FLimits.MaxTotalPixels * 4 then
            raise EKSLimitExceeded.Create('Decoded size of message exceeds limit');
          FJobRefs[I] := Ref;
          Img := Msg.GetImage(I);
          Img.SetSize(Ref.Header.Width, Ref.Header.Height);
          Msg.Updates[I].MonitorID := Ref.Header.MonitorID;
          Msg.Updates[I].Rect := TKSRect.Make(Ref.Header.X, Ref.Header.Y,
            Ref.Header.Width, Ref.Header.Height);
          Msg.Updates[I].Codec := Ref.Header.Codec;
          Msg.Updates[I].EncodedSize := Ref.Header.DataSize;
          Msg.Updates[I].Image := Img;
        end;
        if R.Remaining <> 0 then
          raise EKSInvalidData.Create('Trailing bytes after last update');
        FJobMsg := Msg;
        try
          FPool.ParallelFor(Msg.Frame.UpdateCount, @DecodeJob);
        except
          on E: EKSInvalidData do
            raise;
          on E: Exception do
            raise EKSInvalidData.Create(E.Message);
        end;
        FJobMsg := nil;
        Msg.UpdateCount := Msg.Frame.UpdateCount;
        Msg.DecodedPixelBytes := Total;
      end;
  end;
end;

end.
