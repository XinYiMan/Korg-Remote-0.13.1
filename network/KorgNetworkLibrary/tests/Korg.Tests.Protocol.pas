{ ===========================================================================
  Korg.Tests.Protocol
  ---------------------------------------------------------------------------
  FPCUnit tests for the wire protocol and a few pure-function pieces of
  Korg.Network.Types (section 22 of the requirements):

      - protocol frame encoding / decoding
      - endian conversion
      - malformed frame rejection
      - maximum frame size enforcement
      - token generation
      - endpoint parsing
      - session state transitions

  Run via tests/Korg.UnitTests.lpr (uses FPC's bundled fcl-fpcunit /
  consoletestrunner - no Lazarus IDE package installation required).
  =========================================================================== }
unit Korg.Tests.Protocol;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  Korg.Network.Types, Korg.Network.Protocol;

type
  TKorgProtocolTests = class(TTestCase)
  published
    procedure FrameRoundTrip_SimplePayload;
    procedure FrameRoundTrip_EmptyPayload;
    procedure FrameRoundTrip_AllCommands;
    procedure BigEndian_UInt16;
    procedure BigEndian_UInt32;
    procedure BigEndian_UInt64;
    procedure Frame_RejectsBadMagic;
    procedure Frame_RejectsBadVersion;
    procedure Frame_RejectsTruncated;
    procedure Frame_RejectsOversizedLength;
    procedure Frame_RejectsUnknownCommand;
    procedure Frame_RejectsLengthMismatch;
    procedure Encode_RejectsOversizedPayload;
    procedure StreamParser_SingleFrame;
    procedure StreamParser_MultipleFramesInOneChunk;
    procedure StreamParser_FrameSplitAcrossFeeds;
    procedure StreamParser_MalformedStreamDetected;
    procedure PayloadWriterReader_RoundTrip;
    procedure Unreliable_EncodeDecodeRoundTrip;
    procedure ReliableMessage_EncodeDecodeRoundTrip;
    procedure FileStart_EncodeDecodeRoundTrip;
    procedure FileChunkAck_EmptyMissingList;
    procedure FileChunkAck_WithMissingList;
    procedure FileStartAck_EmptyAlreadyHaveList;
    procedure FileChunkAck_RejectsHostileCount;
    procedure Crc32_KnownValue;
    procedure Crc32_DifferentDataDifferentHash;
  end;

  TKorgTypesTests = class(TTestCase)
  published
    procedure TokenGeneration_IsNonEmptyAndReasonablyUnique;
    procedure ClientIdGeneration_HasExpectedShape;
    procedure Bytes_StringRoundTrip;
    procedure Endpoint_ParsesValidHostPort;
    procedure Endpoint_RejectsMissingPort;
    procedure Endpoint_RejectsGarbage;
    procedure Endpoint_RejectsOutOfRangePort;
    procedure StateTransitions_ValidPaths;
    procedure StateTransitions_InvalidPaths;
  end;

implementation

{ ===========================================================================
  TKorgProtocolTests
  =========================================================================== }

procedure TKorgProtocolTests.FrameRoundTrip_SimplePayload;
var
  Payload, Wire: TBytes;
  Frame: TKorgFrame;
begin
  Payload := KorgBytes('hello, korg');
  Wire := KorgEncodeFrame(kcData, Payload);

  AssertTrue('encoded frame must be at least the header size',
    Length(Wire) >= KORG_FRAME_HEADER_SIZE);
  AssertTrue('decode must succeed for a well-formed frame',
    KorgDecodeSingleFrame(Wire, Length(Wire), Frame));
  AssertTrue('decoded command must match', Frame.Command = kcData);
  AssertEquals('decoded payload length must match', Length(Payload), Length(Frame.Payload));
  AssertTrue('decoded payload bytes must match',
    CompareMem(@Payload[0], @Frame.Payload[0], Length(Payload)));
end;

procedure TKorgProtocolTests.FrameRoundTrip_EmptyPayload;
var
  Wire: TBytes;
  Frame: TKorgFrame;
begin
  Wire := KorgEncodeFrame(kcPing, nil);
  AssertEquals('an empty-payload frame is exactly the header size',
    KORG_FRAME_HEADER_SIZE, Length(Wire));
  AssertTrue(KorgDecodeSingleFrame(Wire, Length(Wire), Frame));
  AssertTrue(Frame.Command = kcPing);
  AssertEquals(0, Length(Frame.Payload));
end;

procedure TKorgProtocolTests.FrameRoundTrip_AllCommands;
var
  Cmd: TKorgCommand;
  Wire: TBytes;
  Frame: TKorgFrame;
begin
  for Cmd := Low(TKorgCommand) to High(TKorgCommand) do
  begin
    Wire := KorgEncodeFrame(Cmd, KorgBytes('x'));
    AssertTrue('round trip failed for command ' + IntToStr(Ord(Cmd)),
      KorgDecodeSingleFrame(Wire, Length(Wire), Frame));
    AssertTrue(Frame.Command = Cmd);
  end;
end;

procedure TKorgProtocolTests.BigEndian_UInt16;
var
  Buf: TBytes;
begin
  SetLength(Buf, 2);
  KorgWriteUInt16BE(Buf, 0, $ABCD);
  AssertEquals($AB, Buf[0]);
  AssertEquals($CD, Buf[1]);
  AssertEquals($ABCD, KorgReadUInt16BE(Buf, 0));
end;

procedure TKorgProtocolTests.BigEndian_UInt32;
var
  Buf: TBytes;
begin
  SetLength(Buf, 4);
  KorgWriteUInt32BE(Buf, 0, $01020304);
  AssertEquals($01, Buf[0]);
  AssertEquals($02, Buf[1]);
  AssertEquals($03, Buf[2]);
  AssertEquals($04, Buf[3]);
  AssertEquals(UInt32($01020304), KorgReadUInt32BE(Buf, 0));
end;

procedure TKorgProtocolTests.BigEndian_UInt64;
var
  Buf: TBytes;
  Value: UInt64;
begin
  SetLength(Buf, 8);
  Value := UInt64($0102030405060708);
  KorgWriteUInt64BE(Buf, 0, Value);
  AssertEquals($01, Buf[0]);
  AssertEquals($08, Buf[7]);
  AssertEquals(Int64(Value), Int64(KorgReadUInt64BE(Buf, 0)));
end;

procedure TKorgProtocolTests.Frame_RejectsBadMagic;
var
  Wire: TBytes;
  Frame: TKorgFrame;
begin
  Wire := KorgEncodeFrame(kcData, KorgBytes('x'));
  Wire[0] := Wire[0] xor $FF; // corrupt the magic
  AssertFalse('a frame with corrupted magic must be rejected',
    KorgDecodeSingleFrame(Wire, Length(Wire), Frame));
end;

procedure TKorgProtocolTests.Frame_RejectsBadVersion;
var
  Wire: TBytes;
  Frame: TKorgFrame;
begin
  Wire := KorgEncodeFrame(kcData, KorgBytes('x'));
  Wire[4] := KORG_PROTOCOL_VERSION + 1;
  AssertFalse('a frame with an unsupported version must be rejected',
    KorgDecodeSingleFrame(Wire, Length(Wire), Frame));
end;

procedure TKorgProtocolTests.Frame_RejectsTruncated;
var
  Wire, Truncated: TBytes;
  Frame: TKorgFrame;
begin
  Wire := KorgEncodeFrame(kcData, KorgBytes('hello'));
  SetLength(Truncated, Length(Wire) - 2);
  Move(Wire[0], Truncated[0], Length(Truncated));
  AssertFalse('a truncated frame must be rejected',
    KorgDecodeSingleFrame(Truncated, Length(Truncated), Frame));
end;

procedure TKorgProtocolTests.Frame_RejectsOversizedLength;
var
  Wire: TBytes;
  Frame: TKorgFrame;
begin
  Wire := KorgEncodeFrame(kcData, KorgBytes('x'));
  // Claim an attacker-controlled, huge payload length without actually
  // supplying that many bytes: must be rejected, not allocate 4GB.
  KorgWriteUInt32BE(Wire, 5, $7FFFFFFF);
  AssertFalse('a frame claiming an oversized payload length must be rejected',
    KorgDecodeSingleFrame(Wire, Length(Wire), Frame));
end;

procedure TKorgProtocolTests.Frame_RejectsUnknownCommand;
var
  Wire: TBytes;
  Frame: TKorgFrame;
begin
  Wire := KorgEncodeFrame(kcData, KorgBytes('x'));
  Wire[9] := 250; // not a defined TKorgCommand value
  AssertFalse('a frame with an unknown command byte must be rejected',
    KorgDecodeSingleFrame(Wire, Length(Wire), Frame));
end;

procedure TKorgProtocolTests.Frame_RejectsLengthMismatch;
var
  Wire, Extended: TBytes;
  Frame: TKorgFrame;
begin
  Wire := KorgEncodeFrame(kcData, KorgBytes('hello'));
  // Append trailing garbage: declared length no longer matches buffer size.
  SetLength(Extended, Length(Wire) + 3);
  Move(Wire[0], Extended[0], Length(Wire));
  AssertFalse('a single-frame decode must reject extra trailing bytes',
    KorgDecodeSingleFrame(Extended, Length(Extended), Frame));
end;

procedure TKorgProtocolTests.Encode_RejectsOversizedPayload;
var
  Huge: TBytes;
  Raised: Boolean;
begin
  SetLength(Huge, KORG_MAX_FRAME_SIZE + 1);
  Raised := False;
  try
    KorgEncodeFrame(kcData, Huge);
  except
    on E: EKorgProtocolException do
      Raised := True;
  end;
  AssertTrue('encoding a payload above the maximum frame size must raise', Raised);
end;

procedure TKorgProtocolTests.StreamParser_SingleFrame;
var
  Parser: TKorgFrameParser;
  Wire: TBytes;
  Frame: TKorgFrame;
begin
  Parser := TKorgFrameParser.Create;
  try
    Wire := KorgEncodeFrame(kcPing, KorgBytes('one'));
    Parser.Feed(Wire, Length(Wire));

    AssertTrue(Parser.TryExtract(Frame) = kprFrameReady);
    AssertTrue(Frame.Command = kcPing);
    AssertEquals('one', KorgBytesToStr(Frame.Payload));

    AssertTrue('buffer must be empty after the single frame was consumed',
      Parser.TryExtract(Frame) = kprNeedMoreData);
  finally
    Parser.Free;
  end;
end;

procedure TKorgProtocolTests.StreamParser_MultipleFramesInOneChunk;
var
  Parser: TKorgFrameParser;
  Wire1, Wire2, Combined: TBytes;
  Frame: TKorgFrame;
begin
  Parser := TKorgFrameParser.Create;
  try
    Wire1 := KorgEncodeFrame(kcPing, KorgBytes('first'));
    Wire2 := KorgEncodeFrame(kcPong, KorgBytes('second'));
    SetLength(Combined, Length(Wire1) + Length(Wire2));
    Move(Wire1[0], Combined[0], Length(Wire1));
    Move(Wire2[0], Combined[Length(Wire1)], Length(Wire2));

    Parser.Feed(Combined, Length(Combined));

    AssertTrue(Parser.TryExtract(Frame) = kprFrameReady);
    AssertTrue(Frame.Command = kcPing);
    AssertEquals('first', KorgBytesToStr(Frame.Payload));

    AssertTrue('a second, fully-buffered frame must be extractable immediately',
      Parser.TryExtract(Frame) = kprFrameReady);
    AssertTrue(Frame.Command = kcPong);
    AssertEquals('second', KorgBytesToStr(Frame.Payload));

    AssertTrue(Parser.TryExtract(Frame) = kprNeedMoreData);
  finally
    Parser.Free;
  end;
end;

procedure TKorgProtocolTests.StreamParser_FrameSplitAcrossFeeds;
var
  Parser: TKorgFrameParser;
  Wire, Part1, Part2: TBytes;
  SplitAt: Integer;
  Frame: TKorgFrame;
begin
  Parser := TKorgFrameParser.Create;
  try
    Wire := KorgEncodeFrame(kcData, KorgBytes('split-me-across-two-tcp-reads'));
    SplitAt := KORG_FRAME_HEADER_SIZE + 3; // split partway through the payload
    SetLength(Part1, SplitAt);
    Move(Wire[0], Part1[0], SplitAt);
    SetLength(Part2, Length(Wire) - SplitAt);
    Move(Wire[SplitAt], Part2[0], Length(Part2));

    Parser.Feed(Part1, Length(Part1));
    AssertTrue('a partially-received frame must not be reported ready',
      Parser.TryExtract(Frame) = kprNeedMoreData);

    Parser.Feed(Part2, Length(Part2));
    AssertTrue('the frame must become ready once the rest arrives',
      Parser.TryExtract(Frame) = kprFrameReady);
    AssertTrue(Frame.Command = kcData);
    AssertEquals('split-me-across-two-tcp-reads', KorgBytesToStr(Frame.Payload));
  finally
    Parser.Free;
  end;
end;

procedure TKorgProtocolTests.StreamParser_MalformedStreamDetected;
var
  Parser: TKorgFrameParser;
  Wire: TBytes;
  Frame: TKorgFrame;
begin
  Parser := TKorgFrameParser.Create;
  try
    Wire := KorgEncodeFrame(kcData, KorgBytes('x'));
    Wire[0] := Wire[0] xor $FF; // corrupt the magic
    Parser.Feed(Wire, Length(Wire));
    AssertTrue('a corrupted stream must be reported as malformed, not silently stuck',
      Parser.TryExtract(Frame) = kprMalformed);
  finally
    Parser.Free;
  end;
end;

procedure TKorgProtocolTests.PayloadWriterReader_RoundTrip;
var
  W: TKorgPayloadWriter;
  R: TKorgPayloadReader;
  Data: TBytes;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(42);
    W.WriteUInt16(1000);
    W.WriteUInt32(70000);
    W.WriteUInt64(UInt64(5000000000));
    W.WriteString('korg');
    W.WriteBytes(KorgBytes('payload-bytes'));
    Data := W.ToBytes;
  finally
    W.Free;
  end;

  R := TKorgPayloadReader.Create(Data);
  try
    AssertEquals(42, R.ReadByte);
    AssertEquals(1000, R.ReadUInt16);
    AssertEquals(70000, R.ReadUInt32);
    AssertEquals(Int64(5000000000), Int64(R.ReadUInt64));
    AssertEquals('korg', R.ReadString);
    AssertEquals('payload-bytes', KorgBytesToStr(R.ReadBytes));
    AssertTrue('reader should be at EOF after consuming everything written', R.Eof);
  finally
    R.Free;
  end;
end;

procedure TKorgProtocolTests.Unreliable_EncodeDecodeRoundTrip;
var
  Pkt, Decoded: TKorgUnreliablePacket;
  Wire: TBytes;
begin
  Pkt.Channel := korgChannelScreen;
  Pkt.Sequence := 12345;
  Pkt.Timestamp := 999999;
  Pkt.Payload := KorgBytes('frame-bytes');
  Wire := KorgEncodeUnreliable(Pkt);
  AssertTrue(KorgDecodeUnreliable(Wire, Decoded));
  AssertEquals(Pkt.Channel, Decoded.Channel);
  AssertEquals(Int64(Pkt.Sequence), Int64(Decoded.Sequence));
  AssertEquals(Int64(Pkt.Timestamp), Int64(Decoded.Timestamp));
  AssertEquals('frame-bytes', KorgBytesToStr(Decoded.Payload));
end;

procedure TKorgProtocolTests.ReliableMessage_EncodeDecodeRoundTrip;
var
  Msg, Decoded: TKorgReliableMessage;
  Wire: TBytes;
begin
  Msg.Channel := korgChannelChat;
  Msg.Sequence := 7;
  Msg.Payload := KorgBytes('hello');
  Wire := KorgEncodeReliableMessage(Msg);
  AssertTrue(KorgDecodeReliableMessage(Wire, Decoded));
  AssertEquals(Msg.Channel, Decoded.Channel);
  AssertEquals(Int64(Msg.Sequence), Int64(Decoded.Sequence));
  AssertEquals('hello', KorgBytesToStr(Decoded.Payload));
end;

procedure TKorgProtocolTests.FileStart_EncodeDecodeRoundTrip;
var
  F, Decoded: TKorgFileStart;
  Wire: TBytes;
begin
  F.TransferId := 'abc-123';
  F.FileName := 'report.pdf';
  F.TotalSize := 123456789;
  F.ChunkSize := 32768;
  F.TotalChunks := 5;
  F.Checksum := 'DEADBEEF';
  Wire := KorgEncodeFileStart(F);
  AssertTrue(KorgDecodeFileStart(Wire, Decoded));
  AssertEquals(F.TransferId, Decoded.TransferId);
  AssertEquals(F.FileName, Decoded.FileName);
  AssertEquals(Int64(F.TotalSize), Int64(Decoded.TotalSize));
  AssertEquals(Int64(F.ChunkSize), Int64(Decoded.ChunkSize));
  AssertEquals(Int64(F.TotalChunks), Int64(Decoded.TotalChunks));
  AssertEquals(F.Checksum, Decoded.Checksum);
end;

procedure TKorgProtocolTests.Crc32_KnownValue;
begin
  // CRC-32 (IEEE 802.3) of the ASCII string "123456789" is the well-known
  // check value 0xCBF43926, used to validate CRC32 implementations.
  AssertEquals(UInt32($CBF43926), KorgCRC32(KorgBytes('123456789')));
end;

procedure TKorgProtocolTests.Crc32_DifferentDataDifferentHash;
begin
  AssertTrue(KorgCRC32(KorgBytes('hello')) <> KorgCRC32(KorgBytes('hellp')));
end;

{ ===========================================================================
  TKorgTypesTests
  =========================================================================== }

procedure TKorgTypesTests.TokenGeneration_IsNonEmptyAndReasonablyUnique;
var
  T1, T2: string;
begin
  T1 := KorgNewToken;
  T2 := KorgNewToken;
  AssertTrue(Length(T1) > 0);
  AssertTrue('two freshly generated tokens should not collide', T1 <> T2);
end;

procedure TKorgTypesTests.ClientIdGeneration_HasExpectedShape;
var
  Id: string;
begin
  Id := KorgNewClientId;
  AssertEquals('KORG-', Copy(Id, 1, 5));
  AssertEquals(11, Length(Id)); // "KORG-" + 6 hex chars
end;

procedure TKorgTypesTests.Bytes_StringRoundTrip;
begin
  AssertEquals('round trip through KorgBytes/KorgBytesToStr must be exact',
    'The quick brown fox', KorgBytesToStr(KorgBytes('The quick brown fox')));
end;

procedure TKorgTypesTests.Endpoint_ParsesValidHostPort;
var
  EP: TKorgEndpoint;
begin
  AssertTrue(KorgTryParseEndpoint('192.168.1.10:5900', 'tcp', EP));
  AssertEquals('192.168.1.10', EP.Host);
  AssertEquals(5900, EP.Port);
  AssertEquals('tcp', EP.Protocol);
end;

procedure TKorgTypesTests.Endpoint_RejectsMissingPort;
var
  EP: TKorgEndpoint;
begin
  AssertFalse(KorgTryParseEndpoint('192.168.1.10', 'tcp', EP));
end;

procedure TKorgTypesTests.Endpoint_RejectsGarbage;
var
  EP: TKorgEndpoint;
begin
  AssertFalse(KorgTryParseEndpoint('not an endpoint at all', 'tcp', EP));
  AssertFalse(KorgTryParseEndpoint('', 'tcp', EP));
  AssertFalse(KorgTryParseEndpoint(':', 'tcp', EP));
end;

procedure TKorgTypesTests.Endpoint_RejectsOutOfRangePort;
var
  EP: TKorgEndpoint;
begin
  AssertFalse(KorgTryParseEndpoint('host:99999', 'tcp', EP));
  AssertFalse(KorgTryParseEndpoint('host:-1', 'tcp', EP));
end;

procedure TKorgTypesTests.StateTransitions_ValidPaths;
begin
  AssertTrue(KorgIsValidStateTransition(kcsDisconnected, kcsConnecting));
  AssertTrue(KorgIsValidStateTransition(kcsConnecting, kcsRegistered));
  AssertTrue(KorgIsValidStateTransition(kcsRegistered, kcsNegotiating));
  AssertTrue(KorgIsValidStateTransition(kcsNegotiating, kcsConnected));
  AssertTrue(KorgIsValidStateTransition(kcsConnected, kcsNegotiating));
  AssertTrue(KorgIsValidStateTransition(kcsConnected, kcsStopping));
  AssertTrue(KorgIsValidStateTransition(kcsStopping, kcsDisconnected));
end;

procedure TKorgTypesTests.StateTransitions_InvalidPaths;
begin
  AssertFalse('cannot negotiate before registering',
    KorgIsValidStateTransition(kcsDisconnected, kcsNegotiating));
  AssertFalse('cannot connect before negotiating',
    KorgIsValidStateTransition(kcsRegistered, kcsConnected));
  AssertFalse('cannot go from Stopping straight to Connected',
    KorgIsValidStateTransition(kcsStopping, kcsConnected));
  AssertFalse('cannot jump from Disconnected to Connected',
    KorgIsValidStateTransition(kcsDisconnected, kcsConnected));
end;

{ Regression: the decoders used an unsigned loop counter, so a list with
  zero entries ("0 to Count - 1") iterated 2^32 times and raised - which is
  exactly the final ack of every file transfer and every FILE_START_ACK. }
procedure TKorgProtocolTests.FileChunkAck_EmptyMissingList;
var
  A, B: TKorgFileChunkAck;
begin
  A.TransferId := 'T-1';
  A.ReceivedCount := 32;
  A.TotalChunks := 32;
  SetLength(A.MissingChunks, 0);
  AssertTrue('an ack with no missing chunks must decode',
    KorgDecodeFileChunkAck(KorgEncodeFileChunkAck(A), B));
  AssertEquals('T-1', B.TransferId);
  AssertEquals(32, Integer(B.ReceivedCount));
  AssertEquals(0, Length(B.MissingChunks));
end;

procedure TKorgProtocolTests.FileChunkAck_WithMissingList;
var
  A, B: TKorgFileChunkAck;
begin
  A.TransferId := 'T-2';
  A.ReceivedCount := 5;
  A.TotalChunks := 8;
  SetLength(A.MissingChunks, 3);
  A.MissingChunks[0] := 1;
  A.MissingChunks[1] := 4;
  A.MissingChunks[2] := 7;
  AssertTrue(KorgDecodeFileChunkAck(KorgEncodeFileChunkAck(A), B));
  AssertEquals(3, Length(B.MissingChunks));
  AssertEquals(1, Integer(B.MissingChunks[0]));
  AssertEquals(7, Integer(B.MissingChunks[2]));
end;

procedure TKorgProtocolTests.FileStartAck_EmptyAlreadyHaveList;
var
  A, B: TKorgFileStartAck;
begin
  A.TransferId := 'T-3';
  A.Accepted := True;
  A.Reason := 'ok';
  SetLength(A.AlreadyHaveChunks, 0);
  AssertTrue('a start-ack with no resume list must decode',
    KorgDecodeFileStartAck(KorgEncodeFileStartAck(A), B));
  AssertTrue(B.Accepted);
  AssertEquals('ok', B.Reason);
  AssertEquals(0, Length(B.AlreadyHaveChunks));
end;

{ A peer claiming 1 billion missing chunks in a tiny payload must be
  rejected up front, not trigger a multi-GiB allocation. }
procedure TKorgProtocolTests.FileChunkAck_RejectsHostileCount;
var
  A, B: TKorgFileChunkAck;
  Wire: TBytes;
  P: Integer;
begin
  A.TransferId := 'T-4';
  A.ReceivedCount := 0;
  A.TotalChunks := 1;
  SetLength(A.MissingChunks, 0);
  Wire := KorgEncodeFileChunkAck(A);
  // the list count is the last 4 bytes of an empty-list ack
  P := Length(Wire) - 4;
  Wire[P] := $40; Wire[P + 1] := 0; Wire[P + 2] := 0; Wire[P + 3] := 0;
  AssertFalse(KorgDecodeFileChunkAck(Wire, B));
end;

initialization
  RegisterTest(TKorgProtocolTests);
  RegisterTest(TKorgTypesTests);
end.
