{ KorgScreenLibrary - binary wire format (see docs/PROTOCOL.md).

  Every buffer handed to the transport is one self-contained MESSAGE:

    Envelope (16 bytes, little-endian)
      0  4  Magic "KSCR"
      4  1  Version major   (incompatible changes)
      5  1  Version minor   (backward-compatible additions)
      6  1  Message type    (TKSMessageType)
      7  1  Flags           (bit0 = CRC present)
      8  4  Payload length
      12 4  CRC-32 of payload (0 when flag bit0 is clear)
    Payload (type specific)

  All integers are written byte by byte (explicit little-endian), never
  by dumping Pascal records, so the format is independent of compiler
  padding, CPU endianness and word size.

  Forward compatibility: every variable record (monitor entry, frame
  header, update block header) starts with its own length. Decoders read
  the fields they know and skip the rest, so a newer minor version can
  append fields without breaking older receivers. A different MAJOR
  version is rejected. }
unit KorgScreenProtocol;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenMemory;

const
  KS_MAGIC: array[0..3] of Byte = (Ord('K'), Ord('S'), Ord('C'), Ord('R'));
  KS_PROTOCOL_MAJOR = 1;
  KS_PROTOCOL_MINOR = 0;
  KS_ENVELOPE_SIZE = 16;

  KS_MSGFLAG_CRC = $01;

  { Frame header flags }
  KS_FRAMEFLAG_LAST_PART = $01;   // informative, PartIndex = PartCount-1

  { Update block flags }
  KS_BLOCKFLAG_PIXEL_CRC = $0001; // PixelCRC = CRC-32 of decoded BGRA32 rows

  { Fixed sizes of version 1.0 records (excluding their length prefix). }
  KS_MONITOR_RECORD_V1 = 4 + 4 + 4 + 4 + 4 + 1 + 1 + 1 + 1 + 4;  // + name
  KS_FRAME_HEADER_V1 = 4 + 4 + 8 + 8 + 1 + 1 + 2 + 2 + 8 + 4;      // 42
  KS_BLOCK_HEADER_V1 = 4 + 4 + 4 + 4 + 4 + 1 + 1 + 2 + 4 + 4 + 4;  // 36

type
  { Little-endian writer appending to a TKSByteBuffer. }
  TKSWriter = record
  private
    FBuf: TKSByteBuffer;
  public
    procedure Init(ABuf: TKSByteBuffer);
    procedure U8(V: Byte); inline;
    procedure U16(V: Word);
    procedure U32(V: LongWord);
    procedure U64(V: QWord);
    procedure I32(V: LongInt); inline;
    procedure Bytes(P: PByte; Count: PtrInt);
    procedure Str16(const S: string; MaxLen: Integer);  // u16 length + UTF-8
    function Position: PtrInt; inline;
    { Overwrites an already written value. }
    procedure PatchU16(Pos: PtrInt; V: Word);
    procedure PatchU32(Pos: PtrInt; V: LongWord);
    property Buffer: TKSByteBuffer read FBuf;
  end;

  { Bounds-checked little-endian reader over untrusted memory. Every read
    raises EKSInvalidData instead of reading past the end. }
  TKSReader = record
  private
    FData: PByte;
    FSize: PtrInt;
    FPos: PtrInt;
    procedure Need(Count: PtrInt); inline;
  public
    procedure Init(AData: PByte; ASize: PtrInt);
    function U8: Byte;
    function U16: Word;
    function U32: LongWord;
    function U64: QWord;
    function I32: LongInt;
    function Str16(MaxLen: Integer): string;
    { Returns a pointer to Count bytes inside the buffer and skips them. }
    function Ptr(Count: PtrInt): PByte;
    procedure Skip(Count: PtrInt);
    { Sub-reader over the next Count bytes (advances this reader). }
    function Sub(Count: PtrInt): TKSReader;
    function Remaining: PtrInt; inline;
    property Position: PtrInt read FPos;
    property Size: PtrInt read FSize;
  end;

  TKSEnvelope = record
    VersionMajor, VersionMinor: Byte;
    MessageType: TKSMessageType;
    Flags: Byte;
    PayloadLength: LongWord;
    PayloadCRC: LongWord;
  end;

  { Monitor configuration message (in-memory form). }
  TKSMonitorConfigMsg = record
    StreamID: LongWord;     // random per source instance
    ConfigID: LongWord;     // layout generation
    Monitors: TKSMonitorInfoArray;
  end;

  { Header of one frame part. }
  TKSFrameHeader = record
    StreamID: LongWord;
    ConfigID: LongWord;
    FrameID: TKSFrameID;
    BaseFrameID: TKSFrameID;  // 0 for key frames
    Kind: TKSFrameKind;
    Flags: Byte;
    PartIndex: Word;
    PartCount: Word;
    TimestampMicro: QWord;
    UpdateCount: LongWord;
  end;

  { Header of one update block (rectangle). }
  TKSUpdateHeader = record
    MonitorID: TKSMonitorID;
    X, Y: LongWord;           // monitor coordinates (non-negative)
    Width, Height: LongWord;
    PixelFormat: TKSPixelFormat;  // format of the decoded data on the wire
    Codec: TKSCodecID;
    Flags: Word;
    RawSize: LongWord;        // Width*Height*BPP(PixelFormat)
    DataSize: LongWord;       // encoded size
    PixelCRC: LongWord;       // valid if KS_BLOCKFLAG_PIXEL_CRC
  end;

  { An update as seen by DeserializeUpdate: header + pointer into the
    message buffer (no copy). }
  TKSUpdateRef = record
    Header: TKSUpdateHeader;
    Data: PByte;
  end;

{ Starts a message: writes a placeholder envelope, returns its position. }
function KSBeginMessage(var W: TKSWriter; AType: TKSMessageType): PtrInt;
{ Completes the envelope (length + CRC). }
procedure KSEndMessage(var W: TKSWriter; StartPos: PtrInt; WithCRC: Boolean);

{ Parses and validates the envelope of a complete message. Returns a
  reader positioned on the payload. Verifies magic, major version,
  length (exact) and CRC. }
function KSReadEnvelope(Data: PByte; Size: PtrInt; const Limits: TKSDecodeLimits;
  out Env: TKSEnvelope): TKSReader;

{ Quick check without CRC verification (e.g. for the transport to know
  the message size). Returns total message size or -1 if not a message
  header / not enough bytes. }
function KSPeekMessageSize(Data: PByte; Size: PtrInt): Int64;

procedure KSSerializeMonitorConfig(var W: TKSWriter; const Msg: TKSMonitorConfigMsg);
function KSDeserializeMonitorConfig(var R: TKSReader; const Limits: TKSDecodeLimits): TKSMonitorConfigMsg;

procedure KSSerializeFrameHeader(var W: TKSWriter; const H: TKSFrameHeader);
function KSDeserializeFrameHeader(var R: TKSReader; const Limits: TKSDecodeLimits): TKSFrameHeader;

{ Update block = u16 header length + header + data. }
procedure KSSerializeUpdate(var W: TKSWriter; const H: TKSUpdateHeader; Data: PByte);
{ Reads one update block. Validates the header fields that do not depend
  on the monitor configuration (sizes, formats, data length). }
function KSDeserializeUpdate(var R: TKSReader; const Limits: TKSDecodeLimits): TKSUpdateRef;

implementation

uses
  KorgScreenCRC;

{ TKSWriter }

procedure TKSWriter.Init(ABuf: TKSByteBuffer);
begin
  FBuf := ABuf;
end;

procedure TKSWriter.U8(V: Byte);
begin
  FBuf.Reserve(1)^ := V;
end;

procedure TKSWriter.U16(V: Word);
var
  P: PByte;
begin
  P := FBuf.Reserve(2);
  P[0] := V and $FF;
  P[1] := V shr 8;
end;

procedure TKSWriter.U32(V: LongWord);
var
  P: PByte;
begin
  P := FBuf.Reserve(4);
  P[0] := V and $FF;
  P[1] := (V shr 8) and $FF;
  P[2] := (V shr 16) and $FF;
  P[3] := V shr 24;
end;

procedure TKSWriter.U64(V: QWord);
begin
  U32(LongWord(V and $FFFFFFFF));
  U32(LongWord(V shr 32));
end;

procedure TKSWriter.I32(V: LongInt);
begin
  U32(LongWord(V));
end;

procedure TKSWriter.Bytes(P: PByte; Count: PtrInt);
begin
  if Count > 0 then
    Move(P^, FBuf.Reserve(Count)^, Count);
end;

procedure TKSWriter.Str16(const S: string; MaxLen: Integer);
var
  U: UTF8String;
  L: Integer;
begin
  U := UTF8String(S);
  L := Length(U);
  if L > MaxLen then
    L := MaxLen;
  if L > $FFFF then
    L := $FFFF;
  U16(L);
  if L > 0 then
    Bytes(PByte(@U[1]), L);
end;

function TKSWriter.Position: PtrInt;
begin
  Result := FBuf.Size;
end;

procedure TKSWriter.PatchU16(Pos: PtrInt; V: Word);
begin
  FBuf.Memory[Pos] := V and $FF;
  FBuf.Memory[Pos + 1] := V shr 8;
end;

procedure TKSWriter.PatchU32(Pos: PtrInt; V: LongWord);
begin
  FBuf.Memory[Pos] := V and $FF;
  FBuf.Memory[Pos + 1] := (V shr 8) and $FF;
  FBuf.Memory[Pos + 2] := (V shr 16) and $FF;
  FBuf.Memory[Pos + 3] := V shr 24;
end;

{ TKSReader }

procedure TKSReader.Init(AData: PByte; ASize: PtrInt);
begin
  if ASize < 0 then
    ASize := 0;
  FData := AData;
  FSize := ASize;
  FPos := 0;
end;

procedure TKSReader.Need(Count: PtrInt);
begin
  if (Count < 0) or (Count > FSize - FPos) then
    raise EKSInvalidData.CreateFmt('Truncated data: need %d bytes at %d of %d',
      [Count, FPos, FSize]);
end;

function TKSReader.U8: Byte;
begin
  Need(1);
  Result := FData[FPos];
  Inc(FPos);
end;

function TKSReader.U16: Word;
begin
  Need(2);
  Result := Word(FData[FPos]) or (Word(FData[FPos + 1]) shl 8);
  Inc(FPos, 2);
end;

function TKSReader.U32: LongWord;
begin
  Need(4);
  Result := LongWord(FData[FPos]) or (LongWord(FData[FPos + 1]) shl 8) or
    (LongWord(FData[FPos + 2]) shl 16) or (LongWord(FData[FPos + 3]) shl 24);
  Inc(FPos, 4);
end;

function TKSReader.U64: QWord;
var
  Lo, Hi: LongWord;
begin
  Lo := U32;
  Hi := U32;
  Result := QWord(Lo) or (QWord(Hi) shl 32);
end;

function TKSReader.I32: LongInt;
begin
  Result := LongInt(U32);
end;

function TKSReader.Str16(MaxLen: Integer): string;
var
  L: Word;
  U: UTF8String;
begin
  L := U16;
  if L > MaxLen then
    raise EKSLimitExceeded.CreateFmt('String length %d exceeds %d', [L, MaxLen]);
  Need(L);
  SetLength(U, L);
  if L > 0 then
    Move(FData[FPos], U[1], L);
  Inc(FPos, L);
  Result := string(U);
end;

function TKSReader.Ptr(Count: PtrInt): PByte;
begin
  Need(Count);
  Result := FData + FPos;
  Inc(FPos, Count);
end;

procedure TKSReader.Skip(Count: PtrInt);
begin
  Need(Count);
  Inc(FPos, Count);
end;

function TKSReader.Sub(Count: PtrInt): TKSReader;
begin
  Need(Count);
  Result.Init(FData + FPos, Count);
  Inc(FPos, Count);
end;

function TKSReader.Remaining: PtrInt;
begin
  Result := FSize - FPos;
end;

{ Envelope }

function KSBeginMessage(var W: TKSWriter; AType: TKSMessageType): PtrInt;
begin
  Result := W.Position;
  W.Bytes(@KS_MAGIC[0], 4);
  W.U8(KS_PROTOCOL_MAJOR);
  W.U8(KS_PROTOCOL_MINOR);
  W.U8(Ord(AType));
  W.U8(0);    // flags, patched
  W.U32(0);   // length, patched
  W.U32(0);   // crc, patched
end;

procedure KSEndMessage(var W: TKSWriter; StartPos: PtrInt; WithCRC: Boolean);
var
  PayloadLen: PtrInt;
  Crc: LongWord;
begin
  PayloadLen := W.Position - StartPos - KS_ENVELOPE_SIZE;
  if PayloadLen > High(LongWord) then
    raise EKorgScreen.Create('Message too large');
  W.PatchU32(StartPos + 8, LongWord(PayloadLen));
  if WithCRC then
  begin
    Crc := KSCRC32Of(W.Buffer.Memory + StartPos + KS_ENVELOPE_SIZE, PayloadLen);
    W.Buffer.Memory[StartPos + 7] := KS_MSGFLAG_CRC;
    W.PatchU32(StartPos + 12, Crc);
  end;
end;

function KSPeekMessageSize(Data: PByte; Size: PtrInt): Int64;
begin
  if (Data = nil) or (Size < KS_ENVELOPE_SIZE) or
    (CompareByte(Data^, KS_MAGIC[0], 4) <> 0) then
    Exit(-1);
  Result := KS_ENVELOPE_SIZE + (Int64(Data[8]) or (Int64(Data[9]) shl 8) or
    (Int64(Data[10]) shl 16) or (Int64(Data[11]) shl 24));
end;

function KSReadEnvelope(Data: PByte; Size: PtrInt; const Limits: TKSDecodeLimits;
  out Env: TKSEnvelope): TKSReader;
var
  R: TKSReader;
  T: Byte;
  Magic: PByte;
begin
  if Data = nil then
    raise EKSInvalidData.Create('Nil message');
  if Size > Int64(Limits.MaxMessageSize) then
    raise EKSLimitExceeded.CreateFmt('Message size %d exceeds limit %u',
      [Size, QWord(Limits.MaxMessageSize)]);
  R.Init(Data, Size);
  Magic := R.Ptr(4);
  if CompareByte(Magic^, KS_MAGIC[0], 4) <> 0 then
    raise EKSInvalidData.Create('Bad magic');
  Env.VersionMajor := R.U8;
  Env.VersionMinor := R.U8;
  if Env.VersionMajor <> KS_PROTOCOL_MAJOR then
    raise EKSInvalidData.CreateFmt('Unsupported protocol version %d.%d',
      [Env.VersionMajor, Env.VersionMinor]);
  T := R.U8;
  if (T < Ord(Low(TKSMessageType))) or (T > Ord(High(TKSMessageType))) then
    raise EKSInvalidData.CreateFmt('Unknown message type %d', [T]);
  Env.MessageType := TKSMessageType(T);
  Env.Flags := R.U8;
  Env.PayloadLength := R.U32;
  Env.PayloadCRC := R.U32;
  if Int64(Env.PayloadLength) <> R.Remaining then
    raise EKSInvalidData.CreateFmt('Payload length %u does not match buffer (%d)',
      [QWord(Env.PayloadLength), R.Remaining]);
  if (Env.Flags and KS_MSGFLAG_CRC) <> 0 then
    if KSCRC32Of(Data + KS_ENVELOPE_SIZE, Env.PayloadLength) <> Env.PayloadCRC then
      raise EKSInvalidData.Create('Payload CRC mismatch');
  Result := R.Sub(Env.PayloadLength);
end;

{ Monitor configuration
    u32 StreamID, u32 ConfigID, u16 Count,
    Count x ( u16 RecLen, RecLen bytes:
      u32 MonitorID, i32 X, i32 Y, u32 W, u32 H, u8 BPP, u8 Flags(bit0 primary),
      u8 Orientation, u8 reserved, u32 Scale*1000, u16 NameLen, Name ) }

procedure KSSerializeMonitorConfig(var W: TKSWriter; const Msg: TKSMonitorConfigMsg);
var
  I: Integer;
  LenPos: PtrInt;
  M: TKSMonitorInfo;
  F: Byte;
begin
  W.U32(Msg.StreamID);
  W.U32(Msg.ConfigID);
  if Length(Msg.Monitors) > $FFFF then
    raise EKorgScreen.Create('Too many monitors');
  W.U16(Length(Msg.Monitors));
  for I := 0 to High(Msg.Monitors) do
  begin
    M := Msg.Monitors[I];
    LenPos := W.Position;
    W.U16(0);
    W.U32(M.MonitorID);
    W.I32(M.PositionX);
    W.I32(M.PositionY);
    W.U32(LongWord(M.Width));
    W.U32(LongWord(M.Height));
    W.U8(Byte(M.BitsPerPixel));
    F := 0;
    if M.Primary then
      F := F or 1;
    W.U8(F);
    W.U8(Ord(M.Orientation));
    W.U8(0);
    W.U32(LongWord(Round(M.ScaleFactor * 1000)));
    W.Str16(M.Name, 255);
    W.PatchU16(LenPos, Word(W.Position - LenPos - 2));
  end;
end;

function KSDeserializeMonitorConfig(var R: TKSReader; const Limits: TKSDecodeLimits): TKSMonitorConfigMsg;
var
  N, I, J: Integer;
  RecLen: Word;
  Rec: TKSReader;
  M: TKSMonitorInfo;
  W, H, Scale: LongWord;
  B: Byte;
  Total: Int64;
begin
  Result.StreamID := R.U32;
  Result.ConfigID := R.U32;
  N := R.U16;
  if N > Limits.MaxMonitors then
    raise EKSLimitExceeded.CreateFmt('Monitor count %d exceeds limit %d', [N, Limits.MaxMonitors]);
  SetLength(Result.Monitors, N);
  Total := 0;
  for I := 0 to N - 1 do
  begin
    RecLen := R.U16;
    if RecLen < KS_MONITOR_RECORD_V1 + 2 then
      raise EKSInvalidData.Create('Monitor record too short');
    Rec := R.Sub(RecLen);
    M := Default(TKSMonitorInfo);
    M.MonitorID := Rec.U32;
    if M.MonitorID = 0 then
      raise EKSInvalidData.Create('MonitorID 0 is reserved');
    M.PositionX := Rec.I32;
    M.PositionY := Rec.I32;
    W := Rec.U32;
    H := Rec.U32;
    if (W = 0) or (H = 0) or (W > LongWord(Limits.MaxMonitorWidth)) or
      (H > LongWord(Limits.MaxMonitorHeight)) then
      raise EKSLimitExceeded.CreateFmt('Monitor size %ux%u not allowed', [QWord(W), QWord(H)]);
    M.Width := W;
    M.Height := H;
    { Virtual desktop coordinates must not overflow 32-bit integers. }
    if (Int64(M.PositionX) + W > High(LongInt)) or (Int64(M.PositionY) + H > High(LongInt)) then
      raise EKSInvalidData.Create('Monitor position overflow');
    Inc(Total, Int64(W) * H);
    if Total > Limits.MaxTotalPixels then
      raise EKSLimitExceeded.Create('Total monitor surface exceeds limit');
    M.BitsPerPixel := Rec.U8;
    B := Rec.U8;
    M.Primary := (B and 1) <> 0;
    if not KSOrientationFromByte(Rec.U8, M.Orientation) then
      raise EKSInvalidData.Create('Invalid orientation');
    Rec.U8; // reserved
    Scale := Rec.U32;
    if (Scale = 0) or (Scale > 100000) then
      M.ScaleFactor := 1.0
    else
      M.ScaleFactor := Scale / 1000;
    M.Name := Rec.Str16(Limits.MaxNameLength);
    { remaining bytes of Rec: fields from newer minor versions, ignored }
    for J := 0 to I - 1 do
      if Result.Monitors[J].MonitorID = M.MonitorID then
        raise EKSInvalidData.CreateFmt('Duplicate MonitorID %u', [QWord(M.MonitorID)]);
    Result.Monitors[I] := M;
  end;
end;

{ Frame header: u16 HdrLen + fields (KS_FRAME_HEADER_V1 bytes in v1.0) }

procedure KSSerializeFrameHeader(var W: TKSWriter; const H: TKSFrameHeader);
begin
  W.U16(KS_FRAME_HEADER_V1);
  W.U32(H.StreamID);
  W.U32(H.ConfigID);
  W.U64(H.FrameID);
  W.U64(H.BaseFrameID);
  W.U8(Ord(H.Kind));
  W.U8(H.Flags);
  W.U16(H.PartIndex);
  W.U16(H.PartCount);
  W.U64(H.TimestampMicro);
  W.U32(H.UpdateCount);
end;

function KSDeserializeFrameHeader(var R: TKSReader; const Limits: TKSDecodeLimits): TKSFrameHeader;
var
  Len: Word;
  Hr: TKSReader;
begin
  Len := R.U16;
  if Len < KS_FRAME_HEADER_V1 then
    raise EKSInvalidData.Create('Frame header too short');
  Hr := R.Sub(Len);
  Result.StreamID := Hr.U32;
  Result.ConfigID := Hr.U32;
  Result.FrameID := Hr.U64;
  Result.BaseFrameID := Hr.U64;
  if not KSFrameKindFromByte(Hr.U8, Result.Kind) then
    raise EKSInvalidData.Create('Invalid frame kind');
  Result.Flags := Hr.U8;
  Result.PartIndex := Hr.U16;
  Result.PartCount := Hr.U16;
  Result.TimestampMicro := Hr.U64;
  Result.UpdateCount := Hr.U32;
  if Result.FrameID = 0 then
    raise EKSInvalidData.Create('FrameID 0 is reserved');
  if (Result.PartCount = 0) or (Result.PartIndex >= Result.PartCount) or
    (Result.PartCount > Limits.MaxFrameParts) then
    raise EKSInvalidData.CreateFmt('Invalid frame part %d/%d',
      [Result.PartIndex, Result.PartCount]);
  if (Result.Kind = kfkIncremental) and (Result.BaseFrameID >= Result.FrameID) then
    raise EKSInvalidData.Create('BaseFrameID must precede FrameID');
  if Result.UpdateCount > LongWord(Limits.MaxUpdatesPerMessage) then
    raise EKSLimitExceeded.CreateFmt('Update count %u exceeds limit', [QWord(Result.UpdateCount)]);
end;

{ Update block:
    u16 HdrLen (KS_BLOCK_HEADER_V1 in v1.0)
    u32 MonitorID, u32 X, u32 Y, u32 W, u32 H, u8 PixelFormat, u8 Codec,
    u16 Flags, u32 RawSize, u32 DataSize, u32 PixelCRC
    DataSize bytes }

procedure KSSerializeUpdate(var W: TKSWriter; const H: TKSUpdateHeader; Data: PByte);
begin
  W.U16(KS_BLOCK_HEADER_V1);
  W.U32(H.MonitorID);
  W.U32(H.X);
  W.U32(H.Y);
  W.U32(H.Width);
  W.U32(H.Height);
  W.U8(Ord(H.PixelFormat));
  W.U8(H.Codec);
  W.U16(H.Flags);
  W.U32(H.RawSize);
  W.U32(H.DataSize);
  W.U32(H.PixelCRC);
  W.Bytes(Data, H.DataSize);
end;

function KSDeserializeUpdate(var R: TKSReader; const Limits: TKSDecodeLimits): TKSUpdateRef;
var
  Len: Word;
  Hr: TKSReader;
  H: TKSUpdateHeader;
  Expected: Int64;
begin
  Len := R.U16;
  if Len < KS_BLOCK_HEADER_V1 then
    raise EKSInvalidData.Create('Update header too short');
  Hr := R.Sub(Len);
  H.MonitorID := Hr.U32;
  H.X := Hr.U32;
  H.Y := Hr.U32;
  H.Width := Hr.U32;
  H.Height := Hr.U32;
  if not KSPixelFormatFromByte(Hr.U8, H.PixelFormat) then
    raise EKSInvalidData.Create('Invalid pixel format');
  H.Codec := Hr.U8;
  H.Flags := Hr.U16;
  H.RawSize := Hr.U32;
  H.DataSize := Hr.U32;
  H.PixelCRC := Hr.U32;
  if (H.Width = 0) or (H.Height = 0) or
    (H.Width > LongWord(Limits.MaxMonitorWidth)) or
    (H.Height > LongWord(Limits.MaxMonitorHeight)) or
    (H.X >= LongWord(Limits.MaxMonitorWidth)) or
    (H.Y >= LongWord(Limits.MaxMonitorHeight)) then
    raise EKSInvalidData.CreateFmt('Invalid update rectangle %u,%u %ux%u',
      [QWord(H.X), QWord(H.Y), QWord(H.Width), QWord(H.Height)]);
  Expected := KSCheckedArea(H.Width, H.Height, KSBytesPerPixel(H.PixelFormat),
    Limits.MaxMessageSize * Int64(64));
  if Expected <> H.RawSize then
    raise EKSInvalidData.CreateFmt('RawSize %u does not match %ux%u', [QWord(H.RawSize), QWord(H.Width), QWord(H.Height)]);
  if Int64(H.DataSize) > R.Remaining then
    raise EKSInvalidData.Create('Update data exceeds message');
  Result.Header := H;
  Result.Data := R.Ptr(H.DataSize);
end;

end.
