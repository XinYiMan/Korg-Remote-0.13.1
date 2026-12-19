{ ===========================================================================
  Korg.Network.Protocol
  ---------------------------------------------------------------------------
  The Korg binary wire protocol.

  Every frame exchanged by any part of this library (client <-> rendezvous,
  client <-> client, client <-> relay) uses the same framing:

      +---------+---------+----------------+---------+-----------------+
      | Magic   | Version | PayloadLength  | Command | Payload         |
      | 4 bytes | 1 byte  | 4 bytes (BE)   | 1 byte  | PayloadLength B |
      +---------+---------+----------------+---------+-----------------+

  All multi-byte integers are encoded in explicit big-endian ("network")
  byte order, regardless of host CPU endianness - no reliance on htons/
  htonl or on the host's native endianness is made anywhere in this unit.

  This unit depends only on Korg.Network.Types. It knows nothing about
  sockets, threads or Indy.
  =========================================================================== }
unit Korg.Network.Protocol;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Korg.Network.Types;

const
  KORG_FRAME_MAGIC: array[0..3] of Byte = (Ord('K'), Ord('O'), Ord('R'), Ord('G'));
  KORG_PROTOCOL_VERSION = Byte(1);
  KORG_FRAME_HEADER_SIZE = 10; // 4 (magic) + 1 (version) + 4 (length) + 1 (command)

type
  { -----------------------------------------------------------------------
    Top-level wire commands. Values are explicit and stable: never renumber
    an existing command, only append new ones, so that old and new builds
    stay wire-compatible where possible. }
  TKorgCommand = (
    kcHello         = 1,
    kcRegister      = 2,
    kcRegisterAck   = 3,
    kcPeerLookup    = 4,
    kcPeerInfo      = 5,
    kcPunch         = 6,
    kcPunchAck      = 7,
    kcSessionHello  = 8,
    kcSessionAck    = 9,
    kcData          = 10,
    kcPing          = 11,
    kcPong          = 12,
    kcRelayConnect  = 13,
    kcRelayReady    = 14,
    kcClose         = 15,
    kcError         = 16,
    { v0.4 (N9): rendezvous -> client, retained per topic. Sent only to
      clients whose HELLO announced KORG_ANNOUNCE_MIN_VERSION or later. }
    kcAnnounce      = 17
  );

  { Sub-kind of a kcData frame's payload: this is where the logical
    delivery-semantics layer (unreliable / reliable / file) is expressed.
    Keeping this as a sub-byte inside kcData (rather than as more top-level
    commands) keeps the transport layer ignorant of delivery semantics,
    as required by the "channel independence" architecture. }
  TKorgDataKind = (
    kdkUnreliableFrame  = 1,
    kdkReliableMessage  = 2,
    kdkReliableAck      = 3,
    kdkFileStart        = 4,
    kdkFileStartAck     = 5,
    kdkFileChunk        = 6,
    kdkFileChunkAck     = 7,
    kdkFileEnd          = 8,
    kdkFileComplete     = 9,
    kdkFileFailed       = 10
  );

  { Decoded frame header + raw payload. }
  TKorgFrame = record
    Command: TKorgCommand;
    Payload: TBytes;
  end;

  { Result of feeding bytes to TKorgFrameParser. }
  TKorgParseResult = (
    kprNeedMoreData,
    kprFrameReady,
    kprMalformed
  );

  { -----------------------------------------------------------------------
    TKorgFrameParser: incremental frame reassembly for stream transports
    (TCP / Relay). Feed it arbitrary chunks of bytes as they arrive; it
    extracts complete, validated frames one at a time.

    For datagram transports (UDP) a single call to KorgDecodeSingleFrame
    is enough since one datagram always carries exactly one frame. }
  TKorgFrameParser = class
  private
    FBuffer: TBytes;
    FBufferLen: Integer;
    FMaxFrameSize: Integer;
    procedure EnsureCapacity(AAdditional: Integer);
    procedure Compact(AConsumed: Integer);
  public
    constructor Create(AMaxFrameSize: Integer = KORG_MAX_FRAME_SIZE);
    { Appends newly received bytes to the internal buffer. }
    procedure Feed(const AData: TBytes; ALen: Integer);
    { Tries to extract one frame from the internal buffer. Call repeatedly
      until it returns kprNeedMoreData - several frames may be pipelined
      in a single Feed(). kprMalformed means the stream is unrecoverable
      and the connection must be closed. }
    function TryExtract(out AFrame: TKorgFrame): TKorgParseResult;
    procedure Clear;
  end;

{ Encodes a full wire frame (header + payload) ready to be written to a
  socket. Raises EKorgProtocolException if APayload exceeds the maximum
  frame size. }
function KorgEncodeFrame(ACommand: TKorgCommand; const APayload: TBytes): TBytes;

{ Decodes exactly one complete, self-contained frame (used by UDP, where a
  datagram already equals one frame). Returns False if the buffer is not a
  well-formed single frame. }
function KorgDecodeSingleFrame(const ABuffer: TBytes; ALen: Integer; out AFrame: TKorgFrame): Boolean;

{ -- Big-endian integer helpers -------------------------------------------
  These never rely on host endianness: they always assemble/disassemble
  bytes explicitly via shifts and masks. }
procedure KorgWriteUInt16BE(var ABytes: TBytes; AOffset: Integer; AValue: Word);
function  KorgReadUInt16BE(const ABytes: TBytes; AOffset: Integer): Word;
procedure KorgWriteUInt32BE(var ABytes: TBytes; AOffset: Integer; AValue: UInt32);
function  KorgReadUInt32BE(const ABytes: TBytes; AOffset: Integer): UInt32;
procedure KorgWriteUInt64BE(var ABytes: TBytes; AOffset: Integer; AValue: UInt64);
function  KorgReadUInt64BE(const ABytes: TBytes; AOffset: Integer): UInt64;

{ -- Small binary payload writer/reader -----------------------------------
  A minimal, dependency-free cursor-based writer/reader used to build and
  parse the sub-payloads of every command (strings are length-prefixed
  UInt16 + raw bytes; no external serialization library is used). }
type
  TKorgPayloadWriter = class
  private
    FData: TBytes;
    FLen: Integer;
    procedure Grow(AAdditional: Integer);
  public
    constructor Create;
    procedure WriteByte(AValue: Byte);
    procedure WriteUInt16(AValue: Word);
    procedure WriteUInt32(AValue: UInt32);
    procedure WriteUInt64(AValue: UInt64);
    procedure WriteString(const AValue: string);
    procedure WriteBytes(const AValue: TBytes);       // raw, length-prefixed (UInt32)
    procedure WriteRaw(const AValue: TBytes);         // raw, no length prefix
    function ToBytes: TBytes;
  end;

  TKorgPayloadReader = class
  private
    FData: TBytes;
    FPos: Integer;
    procedure CheckAvail(ACount: Integer);
  public
    constructor Create(const AData: TBytes);
    function ReadByte: Byte;
    function ReadUInt16: Word;
    function ReadUInt32: UInt32;
    function ReadUInt64: UInt64;
    function ReadString: string;
    function ReadBytes: TBytes;                        // length-prefixed (UInt32)
    function ReadRemaining: TBytes;
    function Eof: Boolean;
    function BytesLeft: Integer;
  end;

{ ---------------------------------------------------------------------------
  Sub-payloads carried inside a kcData frame. The first byte of a kcData
  frame's payload is always a TKorgDataKind; KorgPeekDataKind reads it
  without consuming/copying the rest, so the session layer can dispatch to
  the right decoder. Every Encode function returns the *complete* kcData
  payload (kind byte included); every Decode function expects that same
  complete payload as input.
  --------------------------------------------------------------------------- }
type
  TKorgUnreliablePacket = record
    Channel: Word;
    Sequence: UInt32;
    Timestamp: UInt64;
    Payload: TBytes;
  end;

  TKorgReliableMessage = record
    Channel: Word;
    Sequence: UInt32;
    Payload: TBytes;
  end;

  TKorgReliableAck = record
    Channel: Word;
    Sequence: UInt32;
  end;

  TKorgFileStart = record
    TransferId: string;
    FileName: string;
    TotalSize: UInt64;
    ChunkSize: UInt32;
    TotalChunks: UInt32;
    Checksum: string;
  end;

  TKorgFileStartAck = record
    TransferId: string;
    Accepted: Boolean;
    AlreadyHaveChunks: array of UInt32; // reserved for cross-session resume; empty in v0.2
    Reason: string;
  end;

  TKorgFileChunk = record
    TransferId: string;
    SeqNo: UInt32;
    Payload: TBytes;
  end;

  TKorgFileChunkAck = record
    TransferId: string;
    ReceivedCount: UInt32;
    TotalChunks: UInt32;
    MissingChunks: array of UInt32;
  end;

  TKorgFileEnd = record
    TransferId: string;
  end;

  TKorgFileComplete = record
    TransferId: string;
    Success: Boolean;
    Reason: string;
  end;

  TKorgFileFailed = record
    TransferId: string;
    Reason: string;
  end;

function KorgPeekDataKind(const AData: TBytes; out AKind: TKorgDataKind): Boolean;

function KorgEncodeUnreliable(const P: TKorgUnreliablePacket): TBytes;
function KorgDecodeUnreliable(const AData: TBytes; out P: TKorgUnreliablePacket): Boolean;

function KorgEncodeReliableMessage(const M: TKorgReliableMessage): TBytes;
function KorgDecodeReliableMessage(const AData: TBytes; out M: TKorgReliableMessage): Boolean;

function KorgEncodeReliableAck(const A: TKorgReliableAck): TBytes;
function KorgDecodeReliableAck(const AData: TBytes; out A: TKorgReliableAck): Boolean;

function KorgEncodeFileStart(const F: TKorgFileStart): TBytes;
function KorgDecodeFileStart(const AData: TBytes; out F: TKorgFileStart): Boolean;

function KorgEncodeFileStartAck(const A: TKorgFileStartAck): TBytes;
function KorgDecodeFileStartAck(const AData: TBytes; out A: TKorgFileStartAck): Boolean;

function KorgEncodeFileChunk(const C: TKorgFileChunk): TBytes;
function KorgDecodeFileChunk(const AData: TBytes; out C: TKorgFileChunk): Boolean;

function KorgEncodeFileChunkAck(const A: TKorgFileChunkAck): TBytes;
function KorgDecodeFileChunkAck(const AData: TBytes; out A: TKorgFileChunkAck): Boolean;

function KorgEncodeFileEnd(const E: TKorgFileEnd): TBytes;
function KorgDecodeFileEnd(const AData: TBytes; out E: TKorgFileEnd): Boolean;

function KorgEncodeFileComplete(const C: TKorgFileComplete): TBytes;
function KorgDecodeFileComplete(const AData: TBytes; out C: TKorgFileComplete): Boolean;

function KorgEncodeFileFailed(const F: TKorgFileFailed): TBytes;
function KorgDecodeFileFailed(const AData: TBytes; out F: TKorgFileFailed): Boolean;

{ ---------------------------------------------------------------------------
  Payloads for the remaining top-level commands (rendezvous protocol and
  peer-to-peer handshake). Each Encode/Decode pair is self-contained; unlike
  the kcData sub-payloads these do NOT carry a leading kind byte, because
  the outer TKorgCommand already disambiguates them.
  --------------------------------------------------------------------------- }
type
  TKorgHelloMsg = record
    ClientVersion: string;
  end;

  { Sent by a client when registering with the rendezvous server. }
  TKorgRegisterMsg = record
    RequestedTcpPort: Word; // local TCP port this client listens on for
                            // TCP-direct inbound connections; 0 = none
    { v0.3 (optional, appended after RequestedTcpPort; older servers ignore
      trailing bytes, older clients simply do not send them):
      RequestedClientId - stable id the client wants ('' = let the server
                          assign a random one, the v0.2 behaviour);
      AuthData          - opaque proof checked by the application through
                          TKorgRendezvousServer.OnAuthorizeRegistration
                          (the library itself contains no cryptography). }
    RequestedClientId: string;
    AuthData: TBytes;
  end;

  TKorgRegisterAckMsg = record
    ClientId: string;
  end;

  TKorgPeerLookupMsg = record
    TargetClientId: string;
  end;

  { Describes one peer's reachable endpoints plus the session token the
    rendezvous server generated to correlate both sides' negotiation. }
  TKorgPeerInfoMsg = record
    ClientId: string;
    UdpHost: string;
    UdpPort: Word;
    TcpHost: string;
    TcpPort: Word;
    RelayHost: string;
    RelayPort: Word;
    SessionToken: string;
  end;

  { Shared shape for PUNCH / PUNCH_ACK / SESSION_HELLO / SESSION_ACK /
    RELAY_CONNECT / RELAY_READY - all a client identity plus the session
    token that must match for the handshake to be accepted. }
  TKorgHandshakeMsg = record
    SessionToken: string;
    ClientId: string;
  end;

  TKorgAnnounceMsg = record
    Topic: string;   // 1..64 characters
    Data: TBytes;
  end;

  TKorgErrorMsg = record
    Code: Word;
    Message: string;
    Context: string; // e.g. the target ClientId of a failed PEER_LOOKUP, for correlation
  end;

function KorgEncodeHello(const H: TKorgHelloMsg): TBytes;
function KorgDecodeHello(const AData: TBytes; out H: TKorgHelloMsg): Boolean;

function KorgEncodeAnnounce(const A: TKorgAnnounceMsg): TBytes;
function KorgDecodeAnnounce(const AData: TBytes; out A: TKorgAnnounceMsg): Boolean;

function KorgEncodeRegister(const R: TKorgRegisterMsg): TBytes;
function KorgDecodeRegister(const AData: TBytes; out R: TKorgRegisterMsg): Boolean;

function KorgEncodeRegisterAck(const A: TKorgRegisterAckMsg): TBytes;
function KorgDecodeRegisterAck(const AData: TBytes; out A: TKorgRegisterAckMsg): Boolean;

function KorgEncodePeerLookup(const L: TKorgPeerLookupMsg): TBytes;
function KorgDecodePeerLookup(const AData: TBytes; out L: TKorgPeerLookupMsg): Boolean;

function KorgEncodePeerInfo(const P: TKorgPeerInfoMsg): TBytes;
function KorgDecodePeerInfo(const AData: TBytes; out P: TKorgPeerInfoMsg): Boolean;

function KorgEncodeHandshake(const H: TKorgHandshakeMsg): TBytes;
function KorgDecodeHandshake(const AData: TBytes; out H: TKorgHandshakeMsg): Boolean;

function KorgEncodeError(const E: TKorgErrorMsg): TBytes;
function KorgDecodeError(const AData: TBytes; out E: TKorgErrorMsg): Boolean;

{ Simple, non-cryptographic CRC32 (IEEE 802.3 polynomial) used only as a
  transfer-integrity check for file transfers - NOT a security primitive.
  See the security disclaimer in README.md / docs/ARCHITECTURE.md. }
function KorgCRC32(const AData: TBytes): UInt32;
function KorgCRC32OfFile(const AFileName: string): UInt32;

implementation

{ ---------------------------------------------------------------------- }
{ Big-endian helpers                                                      }
{ ---------------------------------------------------------------------- }

procedure KorgWriteUInt16BE(var ABytes: TBytes; AOffset: Integer; AValue: Word);
begin
  ABytes[AOffset]     := Byte((AValue shr 8) and $FF);
  ABytes[AOffset + 1] := Byte(AValue and $FF);
end;

function KorgReadUInt16BE(const ABytes: TBytes; AOffset: Integer): Word;
begin
  Result := (Word(ABytes[AOffset]) shl 8) or Word(ABytes[AOffset + 1]);
end;

procedure KorgWriteUInt32BE(var ABytes: TBytes; AOffset: Integer; AValue: UInt32);
begin
  ABytes[AOffset]     := Byte((AValue shr 24) and $FF);
  ABytes[AOffset + 1] := Byte((AValue shr 16) and $FF);
  ABytes[AOffset + 2] := Byte((AValue shr 8) and $FF);
  ABytes[AOffset + 3] := Byte(AValue and $FF);
end;

function KorgReadUInt32BE(const ABytes: TBytes; AOffset: Integer): UInt32;
begin
  Result := (UInt32(ABytes[AOffset]) shl 24) or
            (UInt32(ABytes[AOffset + 1]) shl 16) or
            (UInt32(ABytes[AOffset + 2]) shl 8) or
            UInt32(ABytes[AOffset + 3]);
end;

procedure KorgWriteUInt64BE(var ABytes: TBytes; AOffset: Integer; AValue: UInt64);
var
  I: Integer;
begin
  for I := 0 to 7 do
    ABytes[AOffset + I] := Byte((AValue shr ((7 - I) * 8)) and $FF);
end;

function KorgReadUInt64BE(const ABytes: TBytes; AOffset: Integer): UInt64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to 7 do
    Result := (Result shl 8) or UInt64(ABytes[AOffset + I]);
end;

{ ---------------------------------------------------------------------- }
{ Frame encode / decode                                                   }
{ ---------------------------------------------------------------------- }

function KorgEncodeFrame(ACommand: TKorgCommand; const APayload: TBytes): TBytes;
var
  PayloadLen: Integer;
begin
  PayloadLen := Length(APayload);
  if PayloadLen > KORG_MAX_FRAME_SIZE then
    raise EKorgProtocolException.CreateFmt(
      'Payload of %d bytes exceeds maximum frame size of %d bytes',
      [PayloadLen, KORG_MAX_FRAME_SIZE]);

  SetLength(Result, KORG_FRAME_HEADER_SIZE + PayloadLen);
  Result[0] := KORG_FRAME_MAGIC[0];
  Result[1] := KORG_FRAME_MAGIC[1];
  Result[2] := KORG_FRAME_MAGIC[2];
  Result[3] := KORG_FRAME_MAGIC[3];
  Result[4] := KORG_PROTOCOL_VERSION;
  KorgWriteUInt32BE(Result, 5, UInt32(PayloadLen));
  Result[9] := Byte(Ord(ACommand));
  if PayloadLen > 0 then
    Move(APayload[0], Result[KORG_FRAME_HEADER_SIZE], PayloadLen);
end;

function KorgIsKnownCommand(AValue: Byte; out ACommand: TKorgCommand): Boolean;
begin
  Result := (AValue >= Ord(Low(TKorgCommand))) and (AValue <= Ord(High(TKorgCommand)));
  if Result then
    ACommand := TKorgCommand(AValue);
end;

function KorgDecodeSingleFrame(const ABuffer: TBytes; ALen: Integer; out AFrame: TKorgFrame): Boolean;
var
  PayloadLen: Integer;
  Cmd: TKorgCommand;
begin
  Result := False;
  if ALen < KORG_FRAME_HEADER_SIZE then Exit;
  if (ABuffer[0] <> KORG_FRAME_MAGIC[0]) or (ABuffer[1] <> KORG_FRAME_MAGIC[1]) or
     (ABuffer[2] <> KORG_FRAME_MAGIC[2]) or (ABuffer[3] <> KORG_FRAME_MAGIC[3]) then Exit;
  if ABuffer[4] <> KORG_PROTOCOL_VERSION then Exit;
  PayloadLen := Integer(KorgReadUInt32BE(ABuffer, 5));
  if (PayloadLen < 0) or (PayloadLen > KORG_MAX_FRAME_SIZE) then Exit;
  if not KorgIsKnownCommand(ABuffer[9], Cmd) then Exit;
  if ALen <> KORG_FRAME_HEADER_SIZE + PayloadLen then Exit;

  AFrame.Command := Cmd;
  SetLength(AFrame.Payload, PayloadLen);
  if PayloadLen > 0 then
    Move(ABuffer[KORG_FRAME_HEADER_SIZE], AFrame.Payload[0], PayloadLen);
  Result := True;
end;

{ ---------------------------------------------------------------------- }
{ TKorgFrameParser                                                        }
{ ---------------------------------------------------------------------- }

constructor TKorgFrameParser.Create(AMaxFrameSize: Integer);
begin
  inherited Create;
  FMaxFrameSize := AMaxFrameSize;
  FBufferLen := 0;
  SetLength(FBuffer, 4096);
end;

procedure TKorgFrameParser.EnsureCapacity(AAdditional: Integer);
var
  NewCap: Integer;
begin
  if FBufferLen + AAdditional <= Length(FBuffer) then Exit;
  NewCap := Length(FBuffer);
  if NewCap = 0 then NewCap := 4096;
  while NewCap < FBufferLen + AAdditional do
    NewCap := NewCap * 2;
  SetLength(FBuffer, NewCap);
end;

procedure TKorgFrameParser.Compact(AConsumed: Integer);
begin
  if AConsumed <= 0 then Exit;
  if AConsumed >= FBufferLen then
  begin
    FBufferLen := 0;
    Exit;
  end;
  Move(FBuffer[AConsumed], FBuffer[0], FBufferLen - AConsumed);
  Dec(FBufferLen, AConsumed);
end;

procedure TKorgFrameParser.Feed(const AData: TBytes; ALen: Integer);
begin
  if ALen <= 0 then Exit;
  EnsureCapacity(ALen);
  Move(AData[0], FBuffer[FBufferLen], ALen);
  Inc(FBufferLen, ALen);
end;

function TKorgFrameParser.TryExtract(out AFrame: TKorgFrame): TKorgParseResult;
var
  PayloadLen, TotalLen: Integer;
  Cmd: TKorgCommand;
begin
  Result := kprNeedMoreData;
  if FBufferLen < KORG_FRAME_HEADER_SIZE then Exit;

  if (FBuffer[0] <> KORG_FRAME_MAGIC[0]) or (FBuffer[1] <> KORG_FRAME_MAGIC[1]) or
     (FBuffer[2] <> KORG_FRAME_MAGIC[2]) or (FBuffer[3] <> KORG_FRAME_MAGIC[3]) then
  begin
    Result := kprMalformed;
    Exit;
  end;
  if FBuffer[4] <> KORG_PROTOCOL_VERSION then
  begin
    Result := kprMalformed;
    Exit;
  end;

  PayloadLen := Integer(KorgReadUInt32BE(FBuffer, 5));
  if (PayloadLen < 0) or (PayloadLen > FMaxFrameSize) then
  begin
    Result := kprMalformed;
    Exit;
  end;
  if not KorgIsKnownCommand(FBuffer[9], Cmd) then
  begin
    Result := kprMalformed;
    Exit;
  end;

  TotalLen := KORG_FRAME_HEADER_SIZE + PayloadLen;
  if FBufferLen < TotalLen then Exit; // need more bytes, header alone was valid so far

  AFrame.Command := Cmd;
  SetLength(AFrame.Payload, PayloadLen);
  if PayloadLen > 0 then
    Move(FBuffer[KORG_FRAME_HEADER_SIZE], AFrame.Payload[0], PayloadLen);

  Compact(TotalLen);
  Result := kprFrameReady;
end;

procedure TKorgFrameParser.Clear;
begin
  FBufferLen := 0;
end;

{ ---------------------------------------------------------------------- }
{ TKorgPayloadWriter                                                      }
{ ---------------------------------------------------------------------- }

constructor TKorgPayloadWriter.Create;
begin
  inherited Create;
  FLen := 0;
  SetLength(FData, 256);
end;

procedure TKorgPayloadWriter.Grow(AAdditional: Integer);
var
  NewCap: Integer;
begin
  if FLen + AAdditional <= Length(FData) then Exit;
  NewCap := Length(FData);
  if NewCap = 0 then NewCap := 256;
  while NewCap < FLen + AAdditional do
    NewCap := NewCap * 2;
  SetLength(FData, NewCap);
end;

procedure TKorgPayloadWriter.WriteByte(AValue: Byte);
begin
  Grow(1);
  FData[FLen] := AValue;
  Inc(FLen, 1);
end;

procedure TKorgPayloadWriter.WriteUInt16(AValue: Word);
begin
  Grow(2);
  KorgWriteUInt16BE(FData, FLen, AValue);
  Inc(FLen, 2);
end;

procedure TKorgPayloadWriter.WriteUInt32(AValue: UInt32);
begin
  Grow(4);
  KorgWriteUInt32BE(FData, FLen, AValue);
  Inc(FLen, 4);
end;

procedure TKorgPayloadWriter.WriteUInt64(AValue: UInt64);
begin
  Grow(8);
  KorgWriteUInt64BE(FData, FLen, AValue);
  Inc(FLen, 8);
end;

procedure TKorgPayloadWriter.WriteString(const AValue: string);
var
  B: TBytes;
begin
  B := KorgBytes(AValue);
  WriteUInt16(Word(Length(B)));
  WriteRaw(B);
end;

procedure TKorgPayloadWriter.WriteBytes(const AValue: TBytes);
begin
  WriteUInt32(UInt32(Length(AValue)));
  WriteRaw(AValue);
end;

procedure TKorgPayloadWriter.WriteRaw(const AValue: TBytes);
begin
  if Length(AValue) = 0 then Exit;
  Grow(Length(AValue));
  Move(AValue[0], FData[FLen], Length(AValue));
  Inc(FLen, Length(AValue));
end;

function TKorgPayloadWriter.ToBytes: TBytes;
begin
  SetLength(Result, FLen);
  if FLen > 0 then
    Move(FData[0], Result[0], FLen);
end;

{ ---------------------------------------------------------------------- }
{ TKorgPayloadReader                                                      }
{ ---------------------------------------------------------------------- }

constructor TKorgPayloadReader.Create(const AData: TBytes);
begin
  inherited Create;
  FData := AData;
  FPos := 0;
end;

function TKorgPayloadReader.BytesLeft: Integer;
begin
  Result := Length(FData) - FPos;
end;

procedure TKorgPayloadReader.CheckAvail(ACount: Integer);
begin
  if FPos + ACount > Length(FData) then
    raise EKorgProtocolException.Create('Truncated payload while decoding Korg frame');
end;

function TKorgPayloadReader.ReadByte: Byte;
begin
  CheckAvail(1);
  Result := FData[FPos];
  Inc(FPos, 1);
end;

function TKorgPayloadReader.ReadUInt16: Word;
begin
  CheckAvail(2);
  Result := KorgReadUInt16BE(FData, FPos);
  Inc(FPos, 2);
end;

function TKorgPayloadReader.ReadUInt32: UInt32;
begin
  CheckAvail(4);
  Result := KorgReadUInt32BE(FData, FPos);
  Inc(FPos, 4);
end;

function TKorgPayloadReader.ReadUInt64: UInt64;
begin
  CheckAvail(8);
  Result := KorgReadUInt64BE(FData, FPos);
  Inc(FPos, 8);
end;

function TKorgPayloadReader.ReadString: string;
var
  Len: Word;
  B: TBytes;
begin
  Len := ReadUInt16;
  CheckAvail(Len);
  SetLength(B, Len);
  if Len > 0 then
    Move(FData[FPos], B[0], Len);
  Inc(FPos, Len);
  Result := KorgBytesToStr(B);
end;

function TKorgPayloadReader.ReadBytes: TBytes;
var
  Len: UInt32;
begin
  Len := ReadUInt32;
  if Len > KORG_MAX_FRAME_SIZE then
    raise EKorgProtocolException.Create('Declared byte-block length exceeds maximum frame size');
  CheckAvail(Integer(Len));
  SetLength(Result, Len);
  if Len > 0 then
    Move(FData[FPos], Result[0], Len);
  Inc(FPos, Integer(Len));
end;

function TKorgPayloadReader.ReadRemaining: TBytes;
var
  Len: Integer;
begin
  Len := Length(FData) - FPos;
  if Len < 0 then Len := 0;
  SetLength(Result, Len);
  if Len > 0 then
    Move(FData[FPos], Result[0], Len);
  Inc(FPos, Len);
end;

function TKorgPayloadReader.Eof: Boolean;
begin
  Result := FPos >= Length(FData);
end;

{ ---------------------------------------------------------------------- }
{ kcData sub-payloads                                                     }
{ ---------------------------------------------------------------------- }

function KorgPeekDataKind(const AData: TBytes; out AKind: TKorgDataKind): Boolean;
begin
  Result := (Length(AData) >= 1) and (AData[0] >= Ord(Low(TKorgDataKind))) and
            (AData[0] <= Ord(High(TKorgDataKind)));
  if Result then
    AKind := TKorgDataKind(AData[0]);
end;

function KorgEncodeUnreliable(const P: TKorgUnreliablePacket): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkUnreliableFrame));
    W.WriteUInt16(P.Channel);
    W.WriteUInt32(P.Sequence);
    W.WriteUInt64(P.Timestamp);
    W.WriteBytes(P.Payload);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeUnreliable(const AData: TBytes; out P: TKorgUnreliablePacket): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkUnreliableFrame) then Exit;
    P.Channel := R.ReadUInt16;
    P.Sequence := R.ReadUInt32;
    P.Timestamp := R.ReadUInt64;
    P.Payload := R.ReadBytes;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeReliableMessage(const M: TKorgReliableMessage): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkReliableMessage));
    W.WriteUInt16(M.Channel);
    W.WriteUInt32(M.Sequence);
    W.WriteBytes(M.Payload);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeReliableMessage(const AData: TBytes; out M: TKorgReliableMessage): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkReliableMessage) then Exit;
    M.Channel := R.ReadUInt16;
    M.Sequence := R.ReadUInt32;
    M.Payload := R.ReadBytes;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeReliableAck(const A: TKorgReliableAck): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkReliableAck));
    W.WriteUInt16(A.Channel);
    W.WriteUInt32(A.Sequence);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeReliableAck(const AData: TBytes; out A: TKorgReliableAck): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkReliableAck) then Exit;
    A.Channel := R.ReadUInt16;
    A.Sequence := R.ReadUInt32;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeFileStart(const F: TKorgFileStart): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkFileStart));
    W.WriteString(F.TransferId);
    W.WriteString(F.FileName);
    W.WriteUInt64(F.TotalSize);
    W.WriteUInt32(F.ChunkSize);
    W.WriteUInt32(F.TotalChunks);
    W.WriteString(F.Checksum);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeFileStart(const AData: TBytes; out F: TKorgFileStart): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkFileStart) then Exit;
    F.TransferId := R.ReadString;
    F.FileName := R.ReadString;
    F.TotalSize := R.ReadUInt64;
    F.ChunkSize := R.ReadUInt32;
    F.TotalChunks := R.ReadUInt32;
    F.Checksum := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeFileStartAck(const A: TKorgFileStartAck): TBytes;
var
  W: TKorgPayloadWriter;
  I: Integer;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkFileStartAck));
    W.WriteString(A.TransferId);
    W.WriteByte(Ord(A.Accepted));
    W.WriteUInt32(UInt32(Length(A.AlreadyHaveChunks)));
    for I := 0 to High(A.AlreadyHaveChunks) do
      W.WriteUInt32(A.AlreadyHaveChunks[I]);
    W.WriteString(A.Reason);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeFileStartAck(const AData: TBytes; out A: TKorgFileStartAck): Boolean;
var
  R: TKorgPayloadReader;
  Count: UInt32;
  I: Int64; // signed on purpose: "0 to Count - 1" must be empty when Count = 0
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkFileStartAck) then Exit;
    A.TransferId := R.ReadString;
    A.Accepted := R.ReadByte <> 0;
    Count := R.ReadUInt32;
    // each entry is 4 bytes: reject a count the payload cannot hold
    // instead of allocating up to 16 GiB on a peer's say-so
    if Int64(Count) * 4 > R.BytesLeft then Exit;
    SetLength(A.AlreadyHaveChunks, Count);
    for I := 0 to Int64(Count) - 1 do
      A.AlreadyHaveChunks[I] := R.ReadUInt32;
    A.Reason := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeFileChunk(const C: TKorgFileChunk): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkFileChunk));
    W.WriteString(C.TransferId);
    W.WriteUInt32(C.SeqNo);
    W.WriteBytes(C.Payload);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeFileChunk(const AData: TBytes; out C: TKorgFileChunk): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkFileChunk) then Exit;
    C.TransferId := R.ReadString;
    C.SeqNo := R.ReadUInt32;
    C.Payload := R.ReadBytes;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeFileChunkAck(const A: TKorgFileChunkAck): TBytes;
var
  W: TKorgPayloadWriter;
  I: Integer;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkFileChunkAck));
    W.WriteString(A.TransferId);
    W.WriteUInt32(A.ReceivedCount);
    W.WriteUInt32(A.TotalChunks);
    W.WriteUInt32(UInt32(Length(A.MissingChunks)));
    for I := 0 to High(A.MissingChunks) do
      W.WriteUInt32(A.MissingChunks[I]);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeFileChunkAck(const AData: TBytes; out A: TKorgFileChunkAck): Boolean;
var
  R: TKorgPayloadReader;
  Count: UInt32;
  I: Int64; // signed on purpose: "0 to Count - 1" must be empty when Count = 0
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkFileChunkAck) then Exit;
    A.TransferId := R.ReadString;
    A.ReceivedCount := R.ReadUInt32;
    A.TotalChunks := R.ReadUInt32;
    Count := R.ReadUInt32;
    if Int64(Count) * 4 > R.BytesLeft then Exit;
    SetLength(A.MissingChunks, Count);
    for I := 0 to Int64(Count) - 1 do
      A.MissingChunks[I] := R.ReadUInt32;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeFileEnd(const E: TKorgFileEnd): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkFileEnd));
    W.WriteString(E.TransferId);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeFileEnd(const AData: TBytes; out E: TKorgFileEnd): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkFileEnd) then Exit;
    E.TransferId := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeFileComplete(const C: TKorgFileComplete): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkFileComplete));
    W.WriteString(C.TransferId);
    W.WriteByte(Ord(C.Success));
    W.WriteString(C.Reason);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeFileComplete(const AData: TBytes; out C: TKorgFileComplete): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkFileComplete) then Exit;
    C.TransferId := R.ReadString;
    C.Success := R.ReadByte <> 0;
    C.Reason := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeFileFailed(const F: TKorgFileFailed): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteByte(Ord(kdkFileFailed));
    W.WriteString(F.TransferId);
    W.WriteString(F.Reason);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeFileFailed(const AData: TBytes; out F: TKorgFileFailed): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    if R.ReadByte <> Ord(kdkFileFailed) then Exit;
    F.TransferId := R.ReadString;
    F.Reason := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

{ ---------------------------------------------------------------------- }
{ Rendezvous / handshake payloads                                         }
{ ---------------------------------------------------------------------- }

function KorgEncodeHello(const H: TKorgHelloMsg): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteString(H.ClientVersion);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeHello(const AData: TBytes; out H: TKorgHelloMsg): Boolean;
var
  R: TKorgPayloadReader;
begin
  H.ClientVersion := '';
  R := TKorgPayloadReader.Create(AData);
  try
    try
      H.ClientVersion := R.ReadString;
      Result := True;
    except
      on EKorgProtocolException do Result := False; // v0.4: never raise on bad input
    end;
  finally
    R.Free;
  end;
end;

function KorgEncodeAnnounce(const A: TKorgAnnounceMsg): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteString(A.Topic);
    W.WriteBytes(A.Data);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeAnnounce(const AData: TBytes; out A: TKorgAnnounceMsg): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  A.Topic := '';
  A.Data := nil;
  R := TKorgPayloadReader.Create(AData);
  try
    try
      A.Topic := R.ReadString;
      A.Data := R.ReadBytes;
      Result := (A.Topic <> '') and (Length(A.Topic) <= 64) and R.Eof;
    except
      on EKorgProtocolException do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KorgEncodeRegister(const R: TKorgRegisterMsg): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteUInt16(R.RequestedTcpPort);
    // v0.3 extension: only written when used, so a v0.2-style registration
    // stays byte-for-byte identical on the wire.
    if (R.RequestedClientId <> '') or (Length(R.AuthData) > 0) then
    begin
      W.WriteString(R.RequestedClientId);
      W.WriteBytes(R.AuthData);
    end;
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeRegister(const AData: TBytes; out R: TKorgRegisterMsg): Boolean;
var
  Rd: TKorgPayloadReader;
begin
  R.RequestedTcpPort := 0;
  R.RequestedClientId := '';
  R.AuthData := nil;
  Result := False;
  Rd := TKorgPayloadReader.Create(AData);
  try
    try
      R.RequestedTcpPort := Rd.ReadUInt16;
      if not Rd.Eof then
      begin
        R.RequestedClientId := Rd.ReadString;
        R.AuthData := Rd.ReadBytes;
      end;
      Result := True;
    except
      on EKorgProtocolException do
        Result := False; // truncated / malformed: reject, never raise to the caller
    end;
  finally
    Rd.Free;
  end;
end;

function KorgEncodeRegisterAck(const A: TKorgRegisterAckMsg): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteString(A.ClientId);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeRegisterAck(const AData: TBytes; out A: TKorgRegisterAckMsg): Boolean;
var
  R: TKorgPayloadReader;
begin
  R := TKorgPayloadReader.Create(AData);
  try
    A.ClientId := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodePeerLookup(const L: TKorgPeerLookupMsg): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteString(L.TargetClientId);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodePeerLookup(const AData: TBytes; out L: TKorgPeerLookupMsg): Boolean;
var
  R: TKorgPayloadReader;
begin
  R := TKorgPayloadReader.Create(AData);
  try
    L.TargetClientId := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodePeerInfo(const P: TKorgPeerInfoMsg): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteString(P.ClientId);
    W.WriteString(P.UdpHost);
    W.WriteUInt16(P.UdpPort);
    W.WriteString(P.TcpHost);
    W.WriteUInt16(P.TcpPort);
    W.WriteString(P.RelayHost);
    W.WriteUInt16(P.RelayPort);
    W.WriteString(P.SessionToken);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodePeerInfo(const AData: TBytes; out P: TKorgPeerInfoMsg): Boolean;
var
  R: TKorgPayloadReader;
begin
  R := TKorgPayloadReader.Create(AData);
  try
    P.ClientId := R.ReadString;
    P.UdpHost := R.ReadString;
    P.UdpPort := R.ReadUInt16;
    P.TcpHost := R.ReadString;
    P.TcpPort := R.ReadUInt16;
    P.RelayHost := R.ReadString;
    P.RelayPort := R.ReadUInt16;
    P.SessionToken := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeHandshake(const H: TKorgHandshakeMsg): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteString(H.SessionToken);
    W.WriteString(H.ClientId);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeHandshake(const AData: TBytes; out H: TKorgHandshakeMsg): Boolean;
var
  R: TKorgPayloadReader;
begin
  Result := False;
  R := TKorgPayloadReader.Create(AData);
  try
    H.SessionToken := R.ReadString;
    H.ClientId := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

function KorgEncodeError(const E: TKorgErrorMsg): TBytes;
var
  W: TKorgPayloadWriter;
begin
  W := TKorgPayloadWriter.Create;
  try
    W.WriteUInt16(E.Code);
    W.WriteString(E.Message);
    W.WriteString(E.Context);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KorgDecodeError(const AData: TBytes; out E: TKorgErrorMsg): Boolean;
var
  R: TKorgPayloadReader;
begin
  R := TKorgPayloadReader.Create(AData);
  try
    E.Code := R.ReadUInt16;
    E.Message := R.ReadString;
    E.Context := R.ReadString;
    Result := True;
  finally
    R.Free;
  end;
end;

{ ---------------------------------------------------------------------- }
{ CRC32 (non-cryptographic integrity check only)                          }
{ ---------------------------------------------------------------------- }

var
  GCrc32Table: array[Byte] of UInt32;
  GCrc32TableReady: Boolean = False;

procedure KorgEnsureCrc32Table;
var
  I, J: Integer;
  C: UInt32;
begin
  if GCrc32TableReady then Exit;
  for I := 0 to 255 do
  begin
    C := UInt32(I);
    for J := 0 to 7 do
    begin
      if (C and 1) <> 0 then
        C := UInt32($EDB88320) xor (C shr 1)
      else
        C := C shr 1;
    end;
    GCrc32Table[I] := C;
  end;
  GCrc32TableReady := True;
end;

function KorgCRC32(const AData: TBytes): UInt32;
var
  I: Integer;
  Crc: UInt32;
begin
  KorgEnsureCrc32Table;
  Crc := UInt32($FFFFFFFF);
  for I := 0 to High(AData) do
    Crc := GCrc32Table[Byte(Crc xor UInt32(AData[I]))] xor (Crc shr 8);
  Result := Crc xor UInt32($FFFFFFFF);
end;

function KorgCRC32OfFile(const AFileName: string): UInt32;
var
  FS: TFileStream;
  Buf: TBytes;
  Read: Integer;
  Crc: UInt32;
  I: Integer;
const
  BufSize = 64 * 1024;
begin
  KorgEnsureCrc32Table;
  Crc := UInt32($FFFFFFFF);
  SetLength(Buf, BufSize);
  FS := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    repeat
      Read := FS.Read(Buf[0], BufSize);
      for I := 0 to Read - 1 do
        Crc := GCrc32Table[Byte(Crc xor UInt32(Buf[I]))] xor (Crc shr 8);
    until Read < BufSize;
  finally
    FS.Free;
  end;
  Result := Crc xor UInt32($FFFFFFFF);
end;

end.
