{ KorgInputLibrary - binary serialization of protocol messages.

  Encoders produce complete messages (envelope + payload) as TBytes.
  The decoder treats its input as untrusted: every length is checked
  against the buffer and against TKIDecodeLimits, every enumeration byte
  is range-checked before the cast, and any violation raises
  EKIInvalidData (EKILimitExceeded for limits). }
unit KorgInputSerializer;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, KorgInputTypes, KorgInputProtocol;

type
  TKIWriter = record
  private
    FData: TBytes;
    FLen: SizeInt;
    procedure Grow(N: SizeInt);
  public
    procedure Init(Capacity: SizeInt = 256);
    procedure U8(V: Byte);
    procedure U16(V: Word);
    procedure U32(V: LongWord);
    procedure I32(V: LongInt);
    procedure U64(V: QWord);
    procedure Bytes(P: PByte; N: SizeInt);
    procedure Str16(const S: RawByteString; MaxLen: Integer);
    procedure PatchU16(At: SizeInt; V: Word);
    property Len: SizeInt read FLen;
    function Finish: TBytes;
  end;

  TKIReader = record
  private
    FData: PByte;
    FLen, FPos: SizeInt;
    procedure Need(N: SizeInt); inline;
  public
    procedure Init(P: PByte; ALen: SizeInt);
    function U8: Byte;
    function U16: Word;
    function U32: LongWord;
    function I32: LongInt;
    function U64: QWord;
    function Str16(MaxLen: Integer): RawByteString;
    procedure Skip(N: SizeInt);
    function Remaining: SizeInt; inline;
    property Pos: SizeInt read FPos;
  end;

function KIEncodeMonitorConfig(const M: TKIMonitorConfigMsg; WithCRC: Boolean = True): TBytes;
function KIEncodeEvents(const M: TKIEventsMsg; WithCRC: Boolean = True): TBytes;
function KIEncodeStateSync(const M: TKIStateSyncMsg; WithCRC: Boolean = True): TBytes;
function KIEncodeControl(const M: TKIControlMsg; WithCRC: Boolean = True): TBytes;

{ Decodes one complete message. Raises EKIInvalidData / EKILimitExceeded. }
procedure KIDecodeMessage(Data: PByte; Len: SizeInt; const Limits: TKIDecodeLimits;
  out Msg: TKIMessage); overload;
procedure KIDecodeMessage(const Data: TBytes; const Limits: TKIDecodeLimits;
  out Msg: TKIMessage); overload;
{ Same, returning False and the error text instead of raising. }
function KITryDecodeMessage(Data: PByte; Len: SizeInt; const Limits: TKIDecodeLimits;
  out Msg: TKIMessage; out Error: string): Boolean;

implementation

uses
  KorgInputCRC;

{ TKIWriter }

procedure TKIWriter.Init(Capacity: SizeInt);
begin
  SetLength(FData, Capacity);
  FLen := 0;
end;

procedure TKIWriter.Grow(N: SizeInt);
var
  C: SizeInt;
begin
  if FLen + N <= Length(FData) then
    Exit;
  C := Length(FData) * 2;
  if C < 64 then
    C := 64;
  while C < FLen + N do
    C := C * 2;
  SetLength(FData, C);
end;

procedure TKIWriter.U8(V: Byte);
begin
  Grow(1);
  FData[FLen] := V;
  Inc(FLen);
end;

procedure TKIWriter.U16(V: Word);
begin
  Grow(2);
  FData[FLen] := V and $FF;
  FData[FLen + 1] := V shr 8;
  Inc(FLen, 2);
end;

procedure TKIWriter.U32(V: LongWord);
begin
  Grow(4);
  FData[FLen] := V and $FF;
  FData[FLen + 1] := (V shr 8) and $FF;
  FData[FLen + 2] := (V shr 16) and $FF;
  FData[FLen + 3] := V shr 24;
  Inc(FLen, 4);
end;

procedure TKIWriter.I32(V: LongInt);
begin
  U32(LongWord(V));
end;

procedure TKIWriter.U64(V: QWord);
begin
  U32(LongWord(V and $FFFFFFFF));
  U32(LongWord(V shr 32));
end;

procedure TKIWriter.Bytes(P: PByte; N: SizeInt);
begin
  if N <= 0 then
    Exit;
  Grow(N);
  Move(P^, FData[FLen], N);
  Inc(FLen, N);
end;

procedure TKIWriter.Str16(const S: RawByteString; MaxLen: Integer);
begin
  if Length(S) > MaxLen then
    raise EKILimitExceeded.CreateFmt('String of %d bytes exceeds %d', [Length(S), MaxLen]);
  U16(Length(S));
  Bytes(PByte(PAnsiChar(S)), Length(S));
end;

procedure TKIWriter.PatchU16(At: SizeInt; V: Word);
begin
  FData[At] := V and $FF;
  FData[At + 1] := V shr 8;
end;

function TKIWriter.Finish: TBytes;
begin
  SetLength(FData, FLen);
  Result := FData;
  FData := nil;
  FLen := 0;
end;

{ TKIReader }

procedure TKIReader.Init(P: PByte; ALen: SizeInt);
begin
  FData := P;
  FLen := ALen;
  FPos := 0;
end;

procedure TKIReader.Need(N: SizeInt);
begin
  if (N < 0) or (FPos + N > FLen) then
    raise EKIInvalidData.CreateFmt('Truncated data at offset %d (need %d, have %d)',
      [FPos, N, FLen - FPos]);
end;

function TKIReader.U8: Byte;
begin
  Need(1);
  Result := FData[FPos];
  Inc(FPos);
end;

function TKIReader.U16: Word;
begin
  Need(2);
  Result := Word(FData[FPos]) or (Word(FData[FPos + 1]) shl 8);
  Inc(FPos, 2);
end;

function TKIReader.U32: LongWord;
begin
  Need(4);
  Result := LongWord(FData[FPos]) or (LongWord(FData[FPos + 1]) shl 8) or
    (LongWord(FData[FPos + 2]) shl 16) or (LongWord(FData[FPos + 3]) shl 24);
  Inc(FPos, 4);
end;

function TKIReader.I32: LongInt;
begin
  Result := LongInt(U32);
end;

function TKIReader.U64: QWord;
var
  Lo: LongWord;
begin
  Lo := U32;
  Result := QWord(Lo) or (QWord(U32) shl 32);
end;

function TKIReader.Str16(MaxLen: Integer): RawByteString;
var
  N: Word;
begin
  N := U16;
  if N > MaxLen then
    raise EKILimitExceeded.CreateFmt('String of %d bytes exceeds %d', [N, MaxLen]);
  Need(N);
  SetLength(Result, N);
  if N > 0 then
    Move(FData[FPos], Result[1], N);
  Inc(FPos, N);
end;

procedure TKIReader.Skip(N: SizeInt);
begin
  Need(N);
  Inc(FPos, N);
end;

function TKIReader.Remaining: SizeInt;
begin
  Result := FLen - FPos;
end;

{ envelope }

procedure BeginMessage(var W: TKIWriter; T: TKIMessageType);
var
  I: Integer;
begin
  W.Init(128);
  W.U8(KI_MAGIC0); W.U8(KI_MAGIC1); W.U8(KI_MAGIC2); W.U8(KI_MAGIC3);
  W.U8(KI_PROTOCOL_MAJOR);
  W.U8(KI_PROTOCOL_MINOR);
  W.U8(Ord(T));
  for I := 1 to 9 do
    W.U8(0);     // flags, length, crc patched by EndMessage
end;

function EndMessage(var W: TKIWriter; WithCRC: Boolean): TBytes;
var
  PL, CRC: LongWord;
begin
  Result := W.Finish;
  PL := Length(Result) - KI_ENVELOPE_SIZE;
  if WithCRC then
  begin
    Result[7] := KI_FLAG_CRC;
    CRC := KICRC32(@Result[KI_ENVELOPE_SIZE], PL);
  end
  else
    CRC := 0;
  Result[8] := PL and $FF;
  Result[9] := (PL shr 8) and $FF;
  Result[10] := (PL shr 16) and $FF;
  Result[11] := PL shr 24;
  Result[12] := CRC and $FF;
  Result[13] := (CRC shr 8) and $FF;
  Result[14] := (CRC shr 16) and $FF;
  Result[15] := CRC shr 24;
end;

{ encoders }

function KIEncodeMonitorConfig(const M: TKIMonitorConfigMsg; WithCRC: Boolean): TBytes;
var
  W: TKIWriter;
  I: Integer;
  RecStart: SizeInt;
  Mon: TKIMonitorInfo;
  Name: RawByteString;
  F: Byte;
  Scale: Int64;
begin
  if Length(M.Monitors) > High(Word) then
    raise EKILimitExceeded.Create('Too many monitors');
  BeginMessage(W, kmtMonitorConfig);
  W.U64(M.SessionID);
  W.U32(M.ConfigID);
  W.U16(Length(M.Monitors));
  for I := 0 to High(M.Monitors) do
  begin
    Mon := M.Monitors[I];
    Name := RawByteString(UTF8String(Mon.Name));   // same conversion as KorgScreen
    if Length(Name) > 255 then
      SetLength(Name, 255);
    RecStart := W.Len;
    W.U16(0);   // RecLen patched below
    W.U32(Mon.MonitorID);
    W.I32(Mon.PositionX);
    W.I32(Mon.PositionY);
    W.U32(LongWord(Mon.Width));
    W.U32(LongWord(Mon.Height));
    if (Mon.BitsPerPixel >= 0) and (Mon.BitsPerPixel <= 255) then
      W.U8(Mon.BitsPerPixel)
    else
      W.U8(0);
    F := 0;
    if Mon.Primary then
      F := F or 1;
    W.U8(F);
    W.U8(Ord(Mon.Orientation));
    W.U8(0);
    Scale := Round(Mon.ScaleFactor * 1000);
    if (Scale < 0) or (Scale > High(LongWord)) then
      Scale := 0;
    W.U32(LongWord(Scale));
    W.Str16(Name, 255);
    { KorgInput extension: logical rectangle (0 = unknown). }
    W.I32(Mon.LogicalX);
    W.I32(Mon.LogicalY);
    W.U32(LongWord(Mon.LogicalWidth));
    W.U32(LongWord(Mon.LogicalHeight));
    W.PatchU16(RecStart, W.Len - RecStart - 2);
  end;
  Result := EndMessage(W, WithCRC);
end;

procedure WriteMouse(var W: TKIWriter; const E: TKIMouseEvent);
begin
  W.U8(Ord(E.EventType));
  W.U8(Ord(E.Button));
  W.U8(Ord(E.CoordSpace));
  W.U8(KIButtonsToByte(E.Buttons));
  W.U16(KIModifiersToWord(E.Modifiers));
  W.U16(0);
  W.U64(E.SequenceID);
  W.U64(E.Timestamp);
  W.I32(E.X);
  W.I32(E.Y);
  W.I32(E.DeltaX);
  W.I32(E.DeltaY);
  W.I32(E.WheelDelta);
  W.U32(E.MonitorID);
end;

procedure WriteKey(var W: TKIWriter; const E: TKIKeyboardEvent);
var
  F: Byte;
begin
  W.U8(Ord(E.EventType));
  F := 0;
  if E.IsExtended then F := F or 1;
  if E.IsRepeat then F := F or 2;
  W.U8(F);
  W.U16(KIModifiersToWord(E.Modifiers));
  W.U8(Ord(E.SourcePlatform));
  W.U8(0); W.U8(0); W.U8(0);
  W.U64(E.SequenceID);
  W.U64(E.Timestamp);
  W.U32(E.KeyCode);
  W.U32(E.ScanCode);
  W.U32(E.VirtualKeyCode);
  W.U32(E.UnicodeCodePoint);
  W.U32(E.NativeCode);
end;

procedure WriteText(var W: TKIWriter; const E: TKITextEvent);
begin
  W.U8(0);
  W.U8(0);
  W.U64(E.SequenceID);
  W.U64(E.Timestamp);
  W.Str16(RawByteString(E.Text), High(Word));
end;

function KIEncodeEvents(const M: TKIEventsMsg; WithCRC: Boolean): TBytes;
var
  W: TKIWriter;
  I: Integer;
  LenAt: SizeInt;
begin
  if Length(M.Events) > High(Word) then
    raise EKILimitExceeded.Create('Too many events in one message');
  BeginMessage(W, kmtEvents);
  W.U64(M.SessionID);
  W.U32(M.ConfigID);
  W.U16(Length(M.Events));
  for I := 0 to High(M.Events) do
  begin
    W.U8(Ord(M.Events[I].Kind));
    LenAt := W.Len;
    W.U16(0);
    case M.Events[I].Kind of
      kekMouse: WriteMouse(W, M.Events[I].Mouse);
      kekKeyboard: WriteKey(W, M.Events[I].Keyboard);
      kekText: WriteText(W, M.Events[I].Text);
    end;
    if W.Len - LenAt - 2 > High(Word) then
      raise EKILimitExceeded.Create('Event body too large');
    W.PatchU16(LenAt, W.Len - LenAt - 2);
  end;
  Result := EndMessage(W, WithCRC);
end;

function KIEncodeStateSync(const M: TKIStateSyncMsg; WithCRC: Boolean): TBytes;
var
  W: TKIWriter;
  I: Integer;
begin
  if Length(M.PressedKeys) > High(Word) then
    raise EKILimitExceeded.Create('Too many pressed keys');
  BeginMessage(W, kmtStateSync);
  W.U64(M.SessionID);
  W.U64(M.SequenceID);
  W.U64(M.Timestamp);
  W.U8(KIButtonsToByte(M.Buttons));
  W.U8(0);
  W.U16(KIModifiersToWord(M.Modifiers));
  W.U16(Length(M.PressedKeys));
  for I := 0 to High(M.PressedKeys) do
    W.U32(M.PressedKeys[I]);
  Result := EndMessage(W, WithCRC);
end;

function KIEncodeControl(const M: TKIControlMsg; WithCRC: Boolean): TBytes;
var
  W: TKIWriter;
begin
  BeginMessage(W, kmtControl);
  W.U64(M.SessionID);
  W.U64(M.SequenceID);
  W.U64(M.Timestamp);
  W.U8(Ord(M.Command));
  W.U8(0); W.U8(0); W.U8(0);
  W.U32(M.Arg);
  Result := EndMessage(W, WithCRC);
end;

{ decoder }

procedure Bad(const S: string);
begin
  raise EKIInvalidData.Create(S);
end;

procedure DecodeMonitorConfig(var R: TKIReader; const L: TKIDecodeLimits;
  var M: TKIMonitorConfigMsg);
var
  N, I, J: Integer;
  RecLen: Word;
  RecEnd: SizeInt;
  Mon: TKIMonitorInfo;
  F, O: Byte;
  W, H, Sc, LW, LH: LongWord;
  Name: RawByteString;
begin
  M.SessionID := R.U64;
  M.ConfigID := R.U32;
  N := R.U16;
  if N > L.MaxMonitors then
    raise EKILimitExceeded.CreateFmt('%d monitors exceed the limit %d', [N, L.MaxMonitors]);
  SetLength(M.Monitors, N);
  for I := 0 to N - 1 do
  begin
    RecLen := R.U16;
    if RecLen < KI_MONITOR_REC_BASE + 2 then
      Bad('Monitor record too short');
    if RecLen > R.Remaining then
      Bad('Monitor record exceeds the message');
    RecEnd := R.Pos + RecLen;
    Mon := Default(TKIMonitorInfo);
    Mon.MonitorID := R.U32;
    if Mon.MonitorID = 0 then
      Bad('MonitorID 0 is reserved');
    Mon.PositionX := R.I32;
    Mon.PositionY := R.I32;
    W := R.U32;
    H := R.U32;
    if (W = 0) or (H = 0) or (W > LongWord(L.MaxMonitorSize)) or (H > LongWord(L.MaxMonitorSize)) then
      raise EKILimitExceeded.CreateFmt('Invalid monitor size %ux%u', [W, H]);
    Mon.Width := W;
    Mon.Height := H;
    { Position + size must not overflow Integer. }
    if (Int64(Mon.PositionX) + W > High(LongInt)) or (Int64(Mon.PositionY) + H > High(LongInt)) then
      Bad('Monitor rectangle overflows');
    Mon.BitsPerPixel := R.U8;
    F := R.U8;
    Mon.Primary := (F and 1) <> 0;
    O := R.U8;
    if O > Ord(High(TKIOrientation)) then
      Bad('Invalid orientation');
    Mon.Orientation := TKIOrientation(O);
    R.U8;
    Sc := R.U32;
    if Sc = 0 then
      Mon.ScaleFactor := 1.0
    else if Sc > 64000 then
      Bad('Invalid scale factor')
    else
      Mon.ScaleFactor := Sc / 1000;
    Name := R.Str16(L.MaxNameLength);
    if R.Pos > RecEnd then
      Bad('Monitor record length mismatch');
    SetCodePage(Name, CP_UTF8, False);
    Mon.Name := string(UTF8String(Name));
    if RecEnd - R.Pos >= KI_MONITOR_REC_EXT then
    begin
      Mon.LogicalX := R.I32;
      Mon.LogicalY := R.I32;
      LW := R.U32;
      LH := R.U32;
      if (LW > LongWord(L.MaxMonitorSize)) or (LH > LongWord(L.MaxMonitorSize)) or
        ((LW = 0) <> (LH = 0)) then
        Bad('Invalid logical monitor size');
      Mon.LogicalWidth := LW;
      Mon.LogicalHeight := LH;
    end;
    { Unknown trailing fields of future minor versions are skipped. }
    R.Skip(RecEnd - R.Pos);
    M.Monitors[I] := Mon;
  end;
  { Duplicate IDs. }
  for I := 1 to N - 1 do
    for J := 0 to I - 1 do
      if M.Monitors[J].MonitorID = M.Monitors[I].MonitorID then
        Bad('Duplicate MonitorID');
end;

procedure ReadMouse(var R: TKIReader; var E: TKIMouseEvent);
var
  B: Byte;
begin
  B := R.U8;
  if (B < Ord(Low(TKIMouseEventType))) or (B > Ord(High(TKIMouseEventType))) then
    Bad('Invalid mouse event type');
  E.EventType := TKIMouseEventType(B);
  B := R.U8;
  if B > Ord(High(TKIMouseButton)) then
    Bad('Invalid mouse button');
  E.Button := TKIMouseButton(B);
  B := R.U8;
  if B > Ord(High(TKICoordSpace)) then
    Bad('Invalid coordinate space');
  E.CoordSpace := TKICoordSpace(B);
  E.Buttons := KIButtonsFromByte(R.U8);
  E.Modifiers := KIModifiersFromWord(R.U16);
  R.U16;
  E.SequenceID := R.U64;
  E.Timestamp := R.U64;
  E.X := R.I32;
  E.Y := R.I32;
  E.DeltaX := R.I32;
  E.DeltaY := R.I32;
  E.WheelDelta := R.I32;
  E.MonitorID := R.U32;
end;

procedure ReadKey(var R: TKIReader; var E: TKIKeyboardEvent);
var
  B: Byte;
begin
  B := R.U8;
  if (B < Ord(Low(TKIKeyEventType))) or (B > Ord(High(TKIKeyEventType))) then
    Bad('Invalid key event type');
  E.EventType := TKIKeyEventType(B);
  B := R.U8;
  E.IsExtended := (B and 1) <> 0;
  E.IsRepeat := (B and 2) <> 0;
  E.Modifiers := KIModifiersFromWord(R.U16);
  B := R.U8;
  if B > Ord(High(TKIPlatform)) then
    E.SourcePlatform := kipUnknown
  else
    E.SourcePlatform := TKIPlatform(B);
  R.Skip(3);
  E.SequenceID := R.U64;
  E.Timestamp := R.U64;
  E.KeyCode := R.U32;
  E.ScanCode := R.U32;
  E.VirtualKeyCode := R.U32;
  E.UnicodeCodePoint := R.U32;
  E.NativeCode := R.U32;
end;

procedure DecodeEvents(var R: TKIReader; const L: TKIDecodeLimits; var M: TKIEventsMsg);
var
  N, I, Cnt: Integer;
  Kind: Byte;
  BodyLen: Word;
  BodyEnd: SizeInt;
  E: TKIInputEvent;
  T: RawByteString;
begin
  M.SessionID := R.U64;
  M.ConfigID := R.U32;
  N := R.U16;
  if N > L.MaxEventsPerMessage then
    raise EKILimitExceeded.CreateFmt('%d events exceed the limit %d', [N, L.MaxEventsPerMessage]);
  SetLength(M.Events, N);
  Cnt := 0;
  M.SkippedUnknown := 0;
  for I := 0 to N - 1 do
  begin
    Kind := R.U8;
    BodyLen := R.U16;
    if BodyLen > R.Remaining then
      Bad('Event body exceeds the message');
    BodyEnd := R.Pos + BodyLen;
    E := Default(TKIInputEvent);
    case Kind of
      Ord(kekMouse):
        begin
          if BodyLen < KI_MOUSE_BODY_SIZE then
            Bad('Mouse event too short');
          E.Kind := kekMouse;
          ReadMouse(R, E.Mouse);
        end;
      Ord(kekKeyboard):
        begin
          if BodyLen < KI_KEY_BODY_SIZE then
            Bad('Keyboard event too short');
          E.Kind := kekKeyboard;
          ReadKey(R, E.Keyboard);
        end;
      Ord(kekText):
        begin
          if BodyLen < KI_TEXT_BODY_MIN then
            Bad('Text event too short');
          E.Kind := kekText;
          R.U8;
          R.U8;
          E.Text.SequenceID := R.U64;
          E.Text.Timestamp := R.U64;
          T := R.Str16(L.MaxTextBytes);
          if R.Pos > BodyEnd then
            Bad('Text event length mismatch');
          SetCodePage(T, CP_UTF8, False);
          E.Text.Text := UTF8String(T);
        end;
    else
      { Unknown kind of a later minor version: skipped. }
      R.Skip(BodyLen);
      Inc(M.SkippedUnknown);
      Continue;
    end;
    R.Skip(BodyEnd - R.Pos);
    M.Events[Cnt] := E;
    Inc(Cnt);
  end;
  SetLength(M.Events, Cnt);
end;

procedure DecodeStateSync(var R: TKIReader; const L: TKIDecodeLimits; var M: TKIStateSyncMsg);
var
  N, I: Integer;
begin
  M.SessionID := R.U64;
  M.SequenceID := R.U64;
  M.Timestamp := R.U64;
  M.Buttons := KIButtonsFromByte(R.U8);
  R.U8;
  M.Modifiers := KIModifiersFromWord(R.U16);
  N := R.U16;
  if N > L.MaxPressedKeys then
    raise EKILimitExceeded.CreateFmt('%d pressed keys exceed the limit %d', [N, L.MaxPressedKeys]);
  SetLength(M.PressedKeys, N);
  for I := 0 to N - 1 do
    M.PressedKeys[I] := R.U32;
end;

procedure DecodeControl(var R: TKIReader; var M: TKIControlMsg);
var
  B: Byte;
begin
  M.SessionID := R.U64;
  M.SequenceID := R.U64;
  M.Timestamp := R.U64;
  B := R.U8;
  if not KIControlCommandFromByte(B, M.Command) then
    Bad('Unknown control command');
  R.Skip(3);
  M.Arg := R.U32;
end;

procedure KIDecodeMessage(Data: PByte; Len: SizeInt; const Limits: TKIDecodeLimits;
  out Msg: TKIMessage);
var
  Env: TKIEnvelope;
  R: TKIReader;
begin
  Msg := Default(TKIMessage);
  if Len > Limits.MaxMessageSize then
    raise EKILimitExceeded.CreateFmt('Message of %d bytes exceeds %u', [Len, Limits.MaxMessageSize]);
  if not KIPeekEnvelope(Data, Len, Env) then
    Bad('Not a KorgInput message');
  if Env.VersionMajor <> KI_PROTOCOL_MAJOR then
    Bad(Format('Unsupported protocol version %d.%d', [Env.VersionMajor, Env.VersionMinor]));
  if Int64(Env.PayloadLength) <> Int64(Len) - KI_ENVELOPE_SIZE then
    Bad('Payload length mismatch');
  if not KIMessageTypeFromByte(Env.MsgType, Msg.MsgType) then
    Bad(Format('Unknown message type %d', [Env.MsgType]));
  if (Env.Flags and KI_FLAG_CRC) <> 0 then
  begin
    if KICRC32(Data + KI_ENVELOPE_SIZE, Env.PayloadLength) <> Env.PayloadCRC then
      Bad('CRC mismatch');
  end
  else if Limits.RequireCRC then
    Bad('CRC required');
  R.Init(Data + KI_ENVELOPE_SIZE, Env.PayloadLength);
  case Msg.MsgType of
    kmtMonitorConfig: DecodeMonitorConfig(R, Limits, Msg.MonitorConfig);
    kmtEvents: DecodeEvents(R, Limits, Msg.Events);
    kmtStateSync: DecodeStateSync(R, Limits, Msg.StateSync);
    kmtControl: DecodeControl(R, Msg.Control);
  end;
  { Trailing payload bytes are allowed (future minor versions). }
end;

procedure KIDecodeMessage(const Data: TBytes; const Limits: TKIDecodeLimits;
  out Msg: TKIMessage);
begin
  if Length(Data) = 0 then
    Bad('Empty message');
  KIDecodeMessage(@Data[0], Length(Data), Limits, Msg);
end;

function KITryDecodeMessage(Data: PByte; Len: SizeInt; const Limits: TKIDecodeLimits;
  out Msg: TKIMessage; out Error: string): Boolean;
begin
  Error := '';
  try
    KIDecodeMessage(Data, Len, Limits, Msg);
    Result := True;
  except
    on Ex: EKorgInput do
    begin
      Msg := Default(TKIMessage);
      Error := Ex.Message;
      Result := False;
    end;
  end;
end;

end.
