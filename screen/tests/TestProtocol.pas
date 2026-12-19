{ Tests: binary serialization, codecs, corrupted / malicious input. }
unit TestProtocol;

{$mode objfpc}{$H+}{$modeswitch advancedrecords}

interface

uses
  SysUtils, fpcunit, testregistry, KorgScreenTypes, KorgScreenBuffer, KorgScreenMemory,
  KorgScreenProtocol, KorgScreenCodec, KorgScreenEncoder, KorgScreenDecoder,
  KorgScreenProcessor, KorgScreenReceiver, KorgScreenReconstructor,
  KorgScreenCodecRaw, KorgScreenCodecZlib, KorgScreenCodecZstd, KorgScreenCodecImage,
  KSTestUtils;

type
  TTestSerialization = class(TTestCase)
  published
    procedure TestWriterLittleEndian;
    procedure TestReaderBounds;
    procedure TestMonitorConfigRoundTrip;
    procedure TestFrameHeaderRoundTrip;
    procedure TestUpdateRoundTrip;
    procedure TestEnvelopeValidation;
    procedure TestGoldenMessageLayout;
    procedure TestForwardCompatibleRecords;
  end;

  TTestCodecs = class(TTestCase)
  private
    procedure RoundTrip(ID: TKSCodecID; W, H: Integer; Lossless: Boolean);
  published
    procedure TestRaw;
    procedure TestZlib;
    procedure TestZstd;
    procedure TestPNG;
    procedure TestJPEG;
    procedure TestCorruptedCompressedData;
    procedure TestWrongSizeRejected;
    procedure TestRegistry;
    procedure TestClassifier;
  end;

  TTestRobustness = class(TTestCase)
  private
    function MakeStream(NoCRC: Boolean): TKSMessageCollector;
  published
    procedure TestTruncatedMessages;
    procedure TestRandomCorruption;
    procedure TestCRCDetectsCorruption;
    procedure TestLimits;
    procedure TestOutOfBoundsRectangle;
    procedure TestAtomicApply;
    procedure TestGarbageInput;
  end;

implementation

function NewBuf: TKSByteBuffer;
begin
  Result := TKSByteBuffer.Create;
end;

{ TTestSerialization }

procedure TTestSerialization.TestWriterLittleEndian;
var
  B: TKSByteBuffer;
  W: TKSWriter;
begin
  B := NewBuf;
  try
    W.Init(B);
    W.U16($1234);
    W.U32($A1B2C3D4);
    W.U64(QWord($0102030405060708));
    W.I32(-2);
    AssertEquals(18, B.Size);
    AssertEquals($34, B.Memory[0]); AssertEquals($12, B.Memory[1]);
    AssertEquals($D4, B.Memory[2]); AssertEquals($A1, B.Memory[5]);
    AssertEquals($08, B.Memory[6]); AssertEquals($01, B.Memory[13]);
    AssertEquals($FE, B.Memory[14]); AssertEquals($FF, B.Memory[17]);
  finally
    B.Free;
  end;
end;

procedure TTestSerialization.TestReaderBounds;
var
  Data: array[0..2] of Byte;
  R: TKSReader;
  Raised: Boolean;
begin
  Data[0] := 1; Data[1] := 2; Data[2] := 3;
  R.Init(@Data[0], 3);
  AssertEquals($0201, R.U16);
  Raised := False;
  try
    R.U16;
  except
    on EKSInvalidData do Raised := True;
  end;
  AssertTrue('read past end raises', Raised);
  R.Init(@Data[0], 3);
  Raised := False;
  try
    R.Ptr(-1);
  except
    on EKSInvalidData do Raised := True;
  end;
  AssertTrue('negative count raises', Raised);
end;

procedure TTestSerialization.TestMonitorConfigRoundTrip;
var
  B: TKSByteBuffer;
  W: TKSWriter;
  R: TKSReader;
  M, M2: TKSMonitorConfigMsg;
  I: Integer;
begin
  B := NewBuf;
  try
    M.StreamID := $DEADBEEF;
    M.ConfigID := 7;
    SetLength(M.Monitors, 3);
    M.Monitors[0] := KSMonitor(11, 0, 0, 1920, 1080, True, 'HDMI-1');
    M.Monitors[1] := KSMonitor(22, -2560, -300, 2560, 1440, False, 'DP-2 àè');
    M.Monitors[1].Orientation := koPortraitFlipped;
    M.Monitors[1].ScaleFactor := 1.5;
    M.Monitors[1].BitsPerPixel := 30;
    M.Monitors[2] := KSMonitor(33, 1920, 0, 1080, 1920);
    W.Init(B);
    KSSerializeMonitorConfig(W, M);
    R.Init(B.Memory, B.Size);
    M2 := KSDeserializeMonitorConfig(R, TKSDecodeLimits.Default);
    AssertEquals(0, R.Remaining);
    AssertEquals(M.StreamID, M2.StreamID);
    AssertEquals(M.ConfigID, M2.ConfigID);
    AssertEquals(3, Length(M2.Monitors));
    for I := 0 to 2 do
    begin
      AssertTrue('monitor ' + IntToStr(I), M.Monitors[I].SameGeometry(M2.Monitors[I]));
      AssertEquals(M.Monitors[I].Name, M2.Monitors[I].Name);
    end;
  finally
    B.Free;
  end;
end;

procedure TTestSerialization.TestFrameHeaderRoundTrip;
var
  B: TKSByteBuffer;
  W: TKSWriter;
  R: TKSReader;
  H, H2: TKSFrameHeader;
begin
  B := NewBuf;
  try
    H.StreamID := 1; H.ConfigID := 2; H.FrameID := QWord($123456789A);
    H.BaseFrameID := QWord($1234567899); H.Kind := kfkIncremental; H.Flags := 1;
    H.PartIndex := 3; H.PartCount := 4; H.TimestampMicro := QWord($FFFFFFFFFF);
    H.UpdateCount := 0;
    W.Init(B);
    KSSerializeFrameHeader(W, H);
    AssertEquals(2 + KS_FRAME_HEADER_V1, B.Size);
    R.Init(B.Memory, B.Size);
    H2 := KSDeserializeFrameHeader(R, TKSDecodeLimits.Default);
    AssertEquals(H.FrameID, H2.FrameID);
    AssertEquals(H.BaseFrameID, H2.BaseFrameID);
    AssertEquals(Ord(H.Kind), Ord(H2.Kind));
    AssertEquals(H.PartIndex, H2.PartIndex);
    AssertEquals(H.PartCount, H2.PartCount);
    AssertEquals(H.TimestampMicro, H2.TimestampMicro);
  finally
    B.Free;
  end;
end;

procedure TTestSerialization.TestUpdateRoundTrip;
var
  B: TKSByteBuffer;
  W: TKSWriter;
  R: TKSReader;
  U: TKSUpdateHeader;
  Ref: TKSUpdateRef;
  Data: array[0..11] of Byte;
  I: Integer;
begin
  for I := 0 to 11 do
    Data[I] := I;
  B := NewBuf;
  try
    U.MonitorID := 5; U.X := 10; U.Y := 20; U.Width := 2; U.Height := 2;
    U.PixelFormat := kpfBGR24; U.Codec := KS_CODEC_RAW; U.Flags := 0;
    U.RawSize := 12; U.DataSize := 12; U.PixelCRC := 0;
    W.Init(B);
    KSSerializeUpdate(W, U, @Data[0]);
    R.Init(B.Memory, B.Size);
    Ref := KSDeserializeUpdate(R, TKSDecodeLimits.Default);
    AssertEquals(10, Ref.Header.X);
    AssertEquals(12, Ref.Header.DataSize);
    AssertEquals(0, CompareByte(Ref.Data^, Data[0], 12));
    AssertEquals(0, R.Remaining);
  finally
    B.Free;
  end;
end;

procedure TTestSerialization.TestEnvelopeValidation;
var
  B: TKSByteBuffer;
  W: TKSWriter;
  P: PtrInt;
  Env: TKSEnvelope;

  procedure Expect(const What: string);
  var
    Raised: Boolean;
  begin
    Raised := False;
    try
      KSReadEnvelope(B.Memory, B.Size, TKSDecodeLimits.Default, Env);
    except
      on EKSInvalidData do Raised := True;
    end;
    AssertTrue(What, Raised);
  end;

begin
  B := NewBuf;
  try
    W.Init(B);
    P := KSBeginMessage(W, kmtFrame);
    W.U32(12345);
    KSEndMessage(W, P, True);
    KSReadEnvelope(B.Memory, B.Size, TKSDecodeLimits.Default, Env);
    AssertEquals(4, Env.PayloadLength);
    AssertEquals(B.Size, KSPeekMessageSize(B.Memory, B.Size));
    B.Memory[0] := Ord('X');
    Expect('bad magic');
    B.Memory[0] := Ord('K');
    B.Memory[4] := 2;
    Expect('major version');
    B.Memory[4] := 1;
    B.Memory[6] := 99;
    Expect('message type');
    B.Memory[6] := 2;
    B.Memory[KS_ENVELOPE_SIZE] := B.Memory[KS_ENVELOPE_SIZE] xor $FF;
    Expect('crc');
    B.Memory[KS_ENVELOPE_SIZE] := B.Memory[KS_ENVELOPE_SIZE] xor $FF;
    B.SetSize(B.Size - 1);
    Expect('length mismatch');
  finally
    B.Free;
  end;
end;

{ A fixed, hand-checked byte sequence: guards against accidental format
  changes (protocol stability). }
procedure TTestSerialization.TestGoldenMessageLayout;
const
  Expected: array[0..15] of Byte = (
    $4B, $53, $43, $52,   // "KSCR"
    1, 0,                 // version 1.0
    1,                    // monitor config
    0,                    // flags (no CRC)
    $00, $00, $00, $00,   // payload length (patched below)
    0, 0, 0, 0);
var
  B: TKSByteBuffer;
  W: TKSWriter;
  P: PtrInt;
  M: TKSMonitorConfigMsg;
  I: Integer;
  Len: LongWord;
begin
  B := NewBuf;
  try
    W.Init(B);
    P := KSBeginMessage(W, kmtMonitorConfig);
    M.StreamID := $01020304;
    M.ConfigID := 1;
    SetLength(M.Monitors, 1);
    M.Monitors[0] := KSMonitor($AABBCCDD, -1, 2, 640, 480, True, 'A');
    KSSerializeMonitorConfig(W, M);
    KSEndMessage(W, P, False);
    for I := 0 to 7 do
      AssertEquals('envelope byte ' + IntToStr(I), Expected[I], B.Memory[I]);
    Len := B.Size - KS_ENVELOPE_SIZE;
    AssertEquals(4 + 4 + 2 + 2 + KS_MONITOR_RECORD_V1 + 2 + 1, Len);
    AssertEquals(Len and $FF, B.Memory[8]);
    { payload: StreamID LE }
    AssertEquals($04, B.Memory[16]); AssertEquals($01, B.Memory[19]);
    { monitor record: length, ID, X = -1 }
    AssertEquals(KS_MONITOR_RECORD_V1 + 3, B.Memory[26]);
    AssertEquals($DD, B.Memory[28]); AssertEquals($AA, B.Memory[31]);
    AssertEquals($FF, B.Memory[32]); AssertEquals($FF, B.Memory[35]);
    AssertEquals(2, B.Memory[36]);
  finally
    B.Free;
  end;
end;

{ A record longer than known (newer minor version) must be accepted
  and the unknown tail skipped. }
procedure TTestSerialization.TestForwardCompatibleRecords;
var
  B: TKSByteBuffer;
  W: TKSWriter;
  R: TKSReader;
  H, H2: TKSFrameHeader;
begin
  B := NewBuf;
  try
    H := Default(TKSFrameHeader);
    H.FrameID := 9; H.Kind := kfkFull; H.PartCount := 1;
    W.Init(B);
    W.U16(KS_FRAME_HEADER_V1 + 5);      // longer header
    W.U32(H.StreamID); W.U32(H.ConfigID); W.U64(H.FrameID); W.U64(0);
    W.U8(Ord(H.Kind)); W.U8(0); W.U16(0); W.U16(1); W.U64(0); W.U32(0);
    W.U8(1); W.U32(2);                  // unknown future fields
    W.U32($11223344);                   // data after the header
    R.Init(B.Memory, B.Size);
    H2 := KSDeserializeFrameHeader(R, TKSDecodeLimits.Default);
    AssertEquals(9, H2.FrameID);
    AssertEquals($11223344, R.U32);
  finally
    B.Free;
  end;
end;

{ TTestCodecs }

procedure TTestCodecs.RoundTrip(ID: TKSCodecID; W, H: Integer; Lossless: Boolean);
var
  Src, Dst: TKSImage;
  C: TKSCodec;
  Buf: TKSByteBuffer;
  Fmt: TKSPixelFormat;
  R: TKSRect;
  X, Y, Diff, MaxDiff: Integer;
  Msg: string;
  Sub: TKSImage;
begin
  if not KSCodecAvailable(ID) then
  begin
    Ignore(KSCodecName(ID) + ' not available on this system');
    Exit;
  end;
  Src := TKSImage.Create(W + 20, H + 10);
  Dst := TKSImage.Create;
  Sub := TKSImage.Create;
  Buf := NewBuf;
  C := KSFindCodec(ID).Create;
  try
    KSFillPattern(Src, W * 31 + H);
    R := TKSRect.Make(7, 3, W, H);   // sub-rectangle, unaligned
    AssertTrue(C.Encode(Src, R, Buf, Fmt));
    AssertTrue('produced data', Buf.Size > 0);
    Dst.SetSize(W, H);
    C.Decode(Buf.Memory, Buf.Size, Fmt, Dst);
    Sub.SetSize(W, H);
    Sub.CopyRectFrom(Src, R, 0, 0);
    if Lossless then
      AssertTrue(KSCodecName(ID) + ': ' + Msg, KSImagesEqual(Sub, Dst, Msg))
    else
    begin
      MaxDiff := 0;
      for Y := 0 to H - 1 do
        for X := 0 to W - 1 do
        begin
          Diff := Abs(Integer(Sub.PixelPtr(X, Y)[1]) - Integer(Dst.PixelPtr(X, Y)[1]));
          if Diff > MaxDiff then
            MaxDiff := Diff;
        end;
      AssertTrue('lossy error bounded: ' + IntToStr(MaxDiff), MaxDiff < 160);
    end;
  finally
    C.Free;
    Buf.Free;
    Sub.Free;
    Dst.Free;
    Src.Free;
  end;
end;

procedure TTestCodecs.TestRaw;
begin
  RoundTrip(KS_CODEC_RAW, 64, 64, True);
  RoundTrip(KS_CODEC_RAW, 1, 1, True);
  RoundTrip(KS_CODEC_RAW, 333, 17, True);
end;

procedure TTestCodecs.TestZlib;
begin
  RoundTrip(KS_CODEC_ZLIB, 64, 64, True);
  RoundTrip(KS_CODEC_ZLIB, 1, 1, True);
  RoundTrip(KS_CODEC_ZLIB, 500, 333, True);
end;

procedure TTestCodecs.TestZstd;
begin
  RoundTrip(KS_CODEC_ZSTD, 64, 64, True);
  RoundTrip(KS_CODEC_ZSTD, 3, 1, True);
  RoundTrip(KS_CODEC_ZSTD, 500, 333, True);
end;

procedure TTestCodecs.TestPNG;
begin
  RoundTrip(KS_CODEC_PNG, 64, 64, True);
  RoundTrip(KS_CODEC_PNG, 1, 1, True);
  RoundTrip(KS_CODEC_PNG, 123, 45, True);
end;

procedure TTestCodecs.TestJPEG;
begin
  RoundTrip(KS_CODEC_JPEG, 64, 64, False);
  RoundTrip(KS_CODEC_JPEG, 129, 67, False);
end;

procedure TTestCodecs.TestCorruptedCompressedData;
const
  IDs: array[0..3] of TKSCodecID = (KS_CODEC_ZLIB, KS_CODEC_ZSTD, KS_CODEC_PNG, KS_CODEC_JPEG);
var
  K, I, Trial: Integer;
  Src, Dst: TKSImage;
  C: TKSCodec;
  Buf: TKSByteBuffer;
  Fmt: TKSPixelFormat;
  Rng: TKSRng;
  Data: TBytes;
  Raised, Applied: Integer;
begin
  Rng.Seed(1234);
  for K := 0 to High(IDs) do
  begin
    if not KSCodecAvailable(IDs[K]) then
      Continue;
    Src := TKSImage.Create(96, 80);
    Dst := TKSImage.Create(96, 80);
    Buf := NewBuf;
    C := KSFindCodec(IDs[K]).Create;
    Raised := 0; Applied := 0;
    try
      KSFillPattern(Src, 99);
      C.Encode(Src, Src.BoundsRect, Buf, Fmt);
      for Trial := 1 to 60 do
      begin
        Data := Buf.ToBytes;
        if Trial mod 3 = 0 then
          SetLength(Data, Rng.Range(Length(Data)))   // truncation
        else
          for I := 1 to 1 + Rng.Range(8) do
            Data[Rng.Range(Length(Data))] := Rng.Range(256);
        try
          if Length(Data) = 0 then
            C.Decode(nil, 0, Fmt, Dst)
          else
            C.Decode(@Data[0], Length(Data), Fmt, Dst);
          Inc(Applied);   // corruption may produce a valid (different) image
        except
          on EKSInvalidData do Inc(Raised);
        end;
      end;
      AssertTrue(KSCodecName(IDs[K]) + ' detects some corruption', Raised > 0);
    finally
      C.Free;
      Buf.Free;
      Dst.Free;
      Src.Free;
    end;
  end;
end;

procedure TTestCodecs.TestWrongSizeRejected;
const
  IDs: array[0..4] of TKSCodecID = (KS_CODEC_RAW, KS_CODEC_ZLIB, KS_CODEC_ZSTD, KS_CODEC_PNG, KS_CODEC_JPEG);
var
  K: Integer;
  Src, Dst: TKSImage;
  C: TKSCodec;
  Buf: TKSByteBuffer;
  Fmt: TKSPixelFormat;
  Raised: Boolean;
begin
  for K := 0 to High(IDs) do
  begin
    if not KSCodecAvailable(IDs[K]) then
      Continue;
    Src := TKSImage.Create(64, 64);
    Dst := TKSImage.Create(64, 63);   // decoder told a different size
    Buf := NewBuf;
    C := KSFindCodec(IDs[K]).Create;
    try
      KSFillPattern(Src, 1);
      C.Encode(Src, Src.BoundsRect, Buf, Fmt);
      Raised := False;
      try
        C.Decode(Buf.Memory, Buf.Size, Fmt, Dst);
      except
        on EKSInvalidData do Raised := True;
      end;
      AssertTrue(KSCodecName(IDs[K]) + ' rejects size mismatch', Raised);
    finally
      C.Free;
      Buf.Free;
      Dst.Free;
      Src.Free;
    end;
  end;
end;

procedure TTestCodecs.TestRegistry;
begin
  AssertNotNull(KSFindCodec(KS_CODEC_RAW));
  AssertNotNull(KSFindCodec(KS_CODEC_ZLIB));
  AssertNotNull(KSFindCodec(KS_CODEC_PNG));
  AssertNotNull(KSFindCodec(KS_CODEC_JPEG));
  AssertNull('H.264 reserved, not implemented', KSFindCodec(KS_CODEC_H264));
  AssertFalse(KSCodecAvailable(KS_CODEC_WEBP));
  AssertTrue(KSFindCodec(KS_CODEC_ZLIB).IsLossless);
  AssertFalse(KSFindCodec(KS_CODEC_JPEG).IsLossless);
end;

procedure TTestCodecs.TestClassifier;
var
  Img: TKSImage;
  X, Y: Integer;
  Rng: TKSRng;
begin
  Img := TKSImage.Create(256, 256);
  try
    Img.Clear(KSRGB(240, 240, 240));
    Img.FillRect(TKSRect.Make(10, 10, 100, 20), KSRGB(0, 0, 128));
    AssertTrue('UI content', KSClassifyContent(Img, Img.BoundsRect, 60) = kccSynthetic);
    Rng.Seed(3);
    for Y := 0 to 255 do
      for X := 0 to 255 do
        Img.SetPixel(X, Y, KSRGB(Rng.Range(256), Rng.Range(256), Rng.Range(256)));
    AssertTrue('photo-like content', KSClassifyContent(Img, Img.BoundsRect, 60) = kccPhotographic);
  finally
    Img.Free;
  end;
end;

{ TTestRobustness }

function TTestRobustness.MakeStream(NoCRC: Boolean): TKSMessageCollector;
var
  P: TKSFrameProcessor;
  O: TKSProcessorOptions;
  F: TKSCapturedFrame;
  M: TKSMonitorInfoArray;
  Rng: TKSRng;
begin
  Result := TKSMessageCollector.Create;
  O := TKSProcessorOptions.Default;
  O.IncludeCRC := not NoCRC;
  O.MaxMessageSize := 16 * 1024;
  O.Policy.DefaultCodec := KS_CODEC_ZLIB;
  P := TKSFrameProcessor.Create(O);
  F := TKSCapturedFrame.Create;
  try
    SetLength(M, 2);
    M[0] := KSMonitor(1, 0, 0, 160, 120, True);
    M[1] := KSMonitor(2, -100, 0, 100, 80);
    P.SetLayout(M, @Result.Sink);
    F.SetMonitorIDs([1, 2]);
    F.ImageOf(1).SetSize(160, 120);
    F.ImageOf(2).SetSize(100, 80);
    KSFillPattern(F.ImageOf(1), 1);
    KSFillPattern(F.ImageOf(2), 2);
    P.ProcessFrame(F, @Result.Sink);
    Rng.Seed(5);
    KSRandomModify(F.ImageOf(1), Rng, 5, 40);
    P.ProcessFrame(F, @Result.Sink);
  finally
    F.Free;
    P.Free;
  end;
end;

procedure TTestRobustness.TestTruncatedMessages;
var
  C: TKSMessageCollector;
  R: TKorgScreenReceiver;
  I, L: Integer;
  Res: TKSApplyResult;
begin
  C := MakeStream(True);
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    R.ApplyUpdate(C.Messages[0]);   // valid config
    for I := 1 to High(C.Messages) do
      for L := 0 to Length(C.Messages[I]) - 1 do
      begin
        if L = 0 then
          Res := R.ApplyUpdate(nil, 0)
        else
          Res := R.ApplyUpdate(@C.Messages[I][0], L);
        AssertTrue('truncated message rejected', Res = karInvalid);
      end;
  finally
    R.Free;
    C.Free;
  end;
end;

procedure TTestRobustness.TestRandomCorruption;
var
  C, C2: TKSMessageCollector;
  R: TKorgScreenReceiver;
  Rng: TKSRng;
  Trial, I, K: Integer;
  Data: TBytes;
begin
  C2 := nil;
  { Without CRC the corrupted bytes reach the deep parsers and codecs:
    nothing may crash or read out of bounds; every message is either
    applied or rejected with EKSInvalidData (=karInvalid). }
  C := MakeStream(True);
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(2);
    Rng.Seed(777);
    for Trial := 1 to 3000 do
    begin
      I := Rng.Range(C.Count);
      Data := Copy(C.Messages[I]);
      for K := 1 to 1 + Rng.Range(4) do
        Data[Rng.Range(Length(Data))] := Rng.Range(256);
      R.ApplyUpdate(Data);
      if Trial mod 50 = 0 then
        KSDeliver(C, R, False);   // resynchronize with valid data
    end;
    { Still functional afterwards: a new source stream synchronizes. }
    C2 := MakeStream(False);
    KSDeliver(C2, R, False);
    AssertTrue('receiver works after fuzzing', R.State = kssSynchronized);
  finally
    C2.Free;
    R.Free;
    C.Free;
  end;
end;

procedure TTestRobustness.TestCRCDetectsCorruption;
var
  C: TKSMessageCollector;
  R: TKorgScreenReceiver;
  Rng: TKSRng;
  Trial, I, K: Integer;
  Data: TBytes;
begin
  C := MakeStream(False);
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    Rng.Seed(42);
    for Trial := 1 to 300 do
    begin
      I := Rng.Range(C.Count);
      Data := Copy(C.Messages[I]);
      { flip one payload bit }
      K := KS_ENVELOPE_SIZE + Rng.Range(Length(Data) - KS_ENVELOPE_SIZE);
      Data[K] := Data[K] xor (1 shl Rng.Range(8));
      AssertTrue('corruption detected', R.ApplyUpdate(Data) = karInvalid);
    end;
  finally
    R.Free;
    C.Free;
  end;
end;

procedure TTestRobustness.TestLimits;
var
  E: TKSFrameEncoder;
  Col: TKSMessageCollector;
  M: TKSMonitorConfigMsg;
  R: TKorgScreenReceiver;
  L: TKSDecodeLimits;
  I: Integer;
begin
  E := TKSFrameEncoder.Create;
  Col := TKSMessageCollector.Create;
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    { monitor larger than allowed }
    M.StreamID := 1; M.ConfigID := 1;
    SetLength(M.Monitors, 1);
    M.Monitors[0] := KSMonitor(1, 0, 0, 100000, 100);
    E.EncodeMonitorConfig(M, @Col.Sink);
    AssertTrue('huge monitor rejected', R.ApplyUpdate(Col.Messages[0]) = karInvalid);
    Col.Clear;
    { too many monitors }
    SetLength(M.Monitors, 40);
    for I := 0 to 39 do
      M.Monitors[I] := KSMonitor(I + 1, I * 10, 0, 10, 10);
    E.EncodeMonitorConfig(M, @Col.Sink);
    AssertTrue('too many monitors', R.ApplyUpdate(Col.Messages[0]) = karInvalid);
    Col.Clear;
    { configurable total surface limit }
    L := TKSDecodeLimits.Default;
    L.MaxTotalPixels := 1000 * 1000;
    R.Limits := L;
    SetLength(M.Monitors, 2);
    M.Monitors[0] := KSMonitor(1, 0, 0, 800, 800);
    M.Monitors[1] := KSMonitor(2, 800, 0, 800, 800);
    E.EncodeMonitorConfig(M, @Col.Sink);
    AssertTrue('total pixels limit', R.ApplyUpdate(Col.Messages[0]) = karInvalid);
    { message size limit }
    L.MaxMessageSize := 10;
    R.Limits := L;
    AssertTrue('message size limit', R.ApplyUpdate(Col.Messages[0]) = karInvalid);
    AssertTrue(R.State = kssNoConfig);
  finally
    R.Free;
    Col.Free;
    E.Free;
  end;
end;

procedure TTestRobustness.TestOutOfBoundsRectangle;
var
  B: TKSByteBuffer;
  W: TKSWriter;
  P: PtrInt;
  H: TKSFrameHeader;
  U: TKSUpdateHeader;
  Data: TBytes;
  R: TKorgScreenReceiver;
  M: TKSMonitorInfoArray;

  {$PUSH}{$Q-}{$R-}  // deliberately builds overflowing rectangles
  function Build(X, Y, AW, AH: LongWord): TBytes;
  begin
    B.Reset;
    W.Init(B);
    P := KSBeginMessage(W, kmtFrame);
    H := Default(TKSFrameHeader);
    H.FrameID := 1; H.Kind := kfkFull; H.PartCount := 1; H.UpdateCount := 1;
    KSSerializeFrameHeader(W, H);
    U := Default(TKSUpdateHeader);
    U.MonitorID := 1; U.X := X; U.Y := Y; U.Width := AW; U.Height := AH;
    U.PixelFormat := kpfBGR24; U.Codec := KS_CODEC_RAW;
    U.RawSize := AW * AH * 3; U.DataSize := U.RawSize;
    SetLength(Data, U.DataSize);
    if U.DataSize > 0 then
      FillChar(Data[0], U.DataSize, 0);
    if U.DataSize > 0 then
      KSSerializeUpdate(W, U, @Data[0])
    else
      KSSerializeUpdate(W, U, nil);
    KSEndMessage(W, P, True);
    Result := B.ToBytes;
  end;
  {$POP}

begin
  B := NewBuf;
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    SetLength(M, 1);
    M[0] := KSMonitor(1, 0, 0, 100, 50);
    R.SetMonitorConfiguration(M);
    AssertTrue('valid', R.ApplyUpdate(Build(90, 40, 10, 10)) = karFrameCompleted);
    AssertTrue('x overflow', R.ApplyUpdate(Build(91, 0, 10, 10)) = karInvalid);
    AssertTrue('y overflow', R.ApplyUpdate(Build(0, 41, 10, 10)) = karInvalid);
    AssertTrue('wrap-around', R.ApplyUpdate(Build($FFFFFFF0, 0, 32, 1)) = karInvalid);
    AssertTrue('zero size', R.ApplyUpdate(Build(0, 0, 0, 10)) = karInvalid);
  finally
    R.Free;
    B.Free;
  end;
end;

procedure TTestRobustness.TestAtomicApply;
var
  B: TKSByteBuffer;
  W: TKSWriter;
  P: PtrInt;
  H: TKSFrameHeader;
  U: TKSUpdateHeader;
  Data: array[0..299] of Byte;
  R: TKorgScreenReceiver;
  M: TKSMonitorInfoArray;
  Img: TKSImage;
begin
  { First block valid, second block points outside the monitor: the
    whole message must be rejected and the first block NOT applied. }
  B := NewBuf;
  R := TKorgScreenReceiver.Create;
  Img := TKSImage.Create;
  try
    R.Initialize(0);
    SetLength(M, 1);
    M[0] := KSMonitor(1, 0, 0, 100, 50);
    R.SetMonitorConfiguration(M);
    FillChar(Data, SizeOf(Data), $AA);
    W.Init(B);
    P := KSBeginMessage(W, kmtFrame);
    H := Default(TKSFrameHeader);
    H.FrameID := 1; H.Kind := kfkFull; H.PartCount := 1; H.UpdateCount := 2;
    KSSerializeFrameHeader(W, H);
    U := Default(TKSUpdateHeader);
    U.MonitorID := 1; U.Width := 10; U.Height := 10; U.PixelFormat := kpfBGR24;
    U.Codec := KS_CODEC_RAW; U.RawSize := 300; U.DataSize := 300;
    KSSerializeUpdate(W, U, @Data[0]);
    U.X := 95;
    KSSerializeUpdate(W, U, @Data[0]);
    KSEndMessage(W, P, True);
    AssertTrue(R.ApplyUpdate(B.Memory, B.Size) = karInvalid);
    R.GetMonitorImage(1, Img);
    AssertEquals('first block not applied', KS_COLOR_BLACK, Img.GetPixel(0, 0));
  finally
    Img.Free;
    R.Free;
    B.Free;
  end;
end;

procedure TTestRobustness.TestGarbageInput;
var
  R: TKorgScreenReceiver;
  Rng: TKSRng;
  Data: TBytes;
  I, J: Integer;
begin
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    Rng.Seed(9);
    for I := 1 to 500 do
    begin
      SetLength(Data, Rng.Range(200));
      for J := 0 to High(Data) do
        Data[J] := Rng.Range(256);
      if (Length(Data) >= 4) and (I mod 2 = 0) then
      begin
        Data[0] := Ord('K'); Data[1] := Ord('S'); Data[2] := Ord('C'); Data[3] := Ord('R');
      end;
      AssertTrue(R.ApplyUpdate(Data) = karInvalid);
    end;
  finally
    R.Free;
  end;
end;

initialization
  RegisterTest(TTestSerialization);
  RegisterTest(TTestCodecs);
  RegisterTest(TTestRobustness);

end.
