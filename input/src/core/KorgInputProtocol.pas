{ KorgInputLibrary - wire protocol constants, message records and envelope.

  Normative description: docs/PROTOCOL.md. Every buffer is a
  self-contained message: 16-byte envelope + payload. All integers are
  little-endian and written byte by byte (no Pascal record is ever sent
  as-is). Variable sub-records carry their own length, so later minor
  versions can append fields; a different major version is rejected. }
unit KorgInputProtocol;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, KorgInputTypes;

const
  KI_MAGIC0 = Ord('K');
  KI_MAGIC1 = Ord('I');
  KI_MAGIC2 = Ord('N');
  KI_MAGIC3 = Ord('P');
  KI_PROTOCOL_MAJOR = 1;
  KI_PROTOCOL_MINOR = 0;
  KI_ENVELOPE_SIZE = 16;
  KI_FLAG_CRC = $01;

  { Fixed body sizes of protocol v1.0 (minimum accepted). }
  KI_MOUSE_BODY_SIZE = 48;
  KI_KEY_BODY_SIZE = 44;
  KI_TEXT_BODY_MIN = 20;
  KI_MONITOR_REC_BASE = 28;      // + 2 + name, identical to KorgScreen v1.0
  KI_MONITOR_REC_EXT = 16;       // logical rectangle (KorgInput extension)

type
  TKIMessageType = (
    kmtMonitorConfig = 1,   // controlled -> controlling
    kmtEvents = 2,          // controlling -> controlled
    kmtStateSync = 3,       // controlling -> controlled
    kmtControl = 4          // both directions
  );

  TKIControlCommand = (
    kccReleaseAll = 1,           // release every key / button held by the session
    kccSessionEnd = 2,           // release all, then refuse further events
    kccKeyboardMode = 3,         // Arg = Ord(TKIKeyboardMode)
    kccKeepAlive = 4,            // resets the receiver watchdog
    kccRequestMonitorConfig = 5, // controlling asks for a MonitorConfig
    kccPause = 6,                // receiver: remote input suspended (informative)
    kccResume = 7
  );

  TKIMonitorConfigMsg = record
    SessionID: TKISessionID;
    ConfigID: LongWord;
    Monitors: TKIMonitorInfoArray;
  end;

  TKIEventsMsg = record
    SessionID: TKISessionID;
    ConfigID: LongWord;          // monitor configuration the coordinates refer to
    Events: TKIInputEventArray;
    SkippedUnknown: Integer;     // decode only: events of unknown kinds skipped
  end;

  { Full state of the controlling side, sent periodically and after a
    reconnection: the receiver releases whatever is not listed. }
  TKIStateSyncMsg = record
    SessionID: TKISessionID;
    SequenceID: TKISequenceID;
    Timestamp: TKITimestamp;
    Buttons: TKIMouseButtons;
    Modifiers: TKIModifiers;     // includes lock states (Caps/Num/Scroll)
    PressedKeys: array of LongWord;
  end;

  TKIControlMsg = record
    SessionID: TKISessionID;
    SequenceID: TKISequenceID;
    Timestamp: TKITimestamp;
    Command: TKIControlCommand;
    Arg: LongWord;
  end;

  TKIMessage = record
    MsgType: TKIMessageType;
    MonitorConfig: TKIMonitorConfigMsg;
    Events: TKIEventsMsg;
    StateSync: TKIStateSyncMsg;
    Control: TKIControlMsg;
  end;

  { Limits applied when decoding untrusted data. }
  TKIDecodeLimits = record
    MaxMessageSize: LongWord;
    MaxEventsPerMessage: Integer;
    MaxTextBytes: Integer;
    MaxPressedKeys: Integer;
    MaxMonitors: Integer;
    MaxNameLength: Integer;
    MaxMonitorSize: Integer;     // width / height
    RequireCRC: Boolean;
    class function Default: TKIDecodeLimits; static;
  end;

  TKIEnvelope = record
    VersionMajor, VersionMinor: Byte;
    MsgType: Byte;
    Flags: Byte;
    PayloadLength: LongWord;
    PayloadCRC: LongWord;
  end;

{ Reads the envelope without validating the payload. Returns False if
  fewer than 16 bytes or the magic is wrong. }
function KIPeekEnvelope(Data: PByte; Len: SizeInt; out Env: TKIEnvelope): Boolean;
{ Total message size (16 + PayloadLength) from the envelope, or -1.
  Useful for transports that deliver a byte stream. }
function KIPeekMessageSize(Data: PByte; Len: SizeInt): Int64;
function KIMessageTypeFromByte(B: Byte; out T: TKIMessageType): Boolean;
function KIControlCommandFromByte(B: Byte; out C: TKIControlCommand): Boolean;
function KIMessageTypeToStr(T: TKIMessageType): string;
function KIControlCommandToStr(C: TKIControlCommand): string;

implementation

class function TKIDecodeLimits.Default: TKIDecodeLimits;
begin
  Result.MaxMessageSize := 256 * 1024;
  Result.MaxEventsPerMessage := 1024;
  Result.MaxTextBytes := 4096;
  Result.MaxPressedKeys := 256;
  Result.MaxMonitors := 16;
  Result.MaxNameLength := 255;
  Result.MaxMonitorSize := 65536;
  Result.RequireCRC := False;
end;

function KIPeekEnvelope(Data: PByte; Len: SizeInt; out Env: TKIEnvelope): Boolean;
begin
  Env := Default(TKIEnvelope);
  if (Data = nil) or (Len < KI_ENVELOPE_SIZE) then
    Exit(False);
  if (Data[0] <> KI_MAGIC0) or (Data[1] <> KI_MAGIC1) or (Data[2] <> KI_MAGIC2) or
    (Data[3] <> KI_MAGIC3) then
    Exit(False);
  Env.VersionMajor := Data[4];
  Env.VersionMinor := Data[5];
  Env.MsgType := Data[6];
  Env.Flags := Data[7];
  Env.PayloadLength := LongWord(Data[8]) or (LongWord(Data[9]) shl 8) or
    (LongWord(Data[10]) shl 16) or (LongWord(Data[11]) shl 24);
  Env.PayloadCRC := LongWord(Data[12]) or (LongWord(Data[13]) shl 8) or
    (LongWord(Data[14]) shl 16) or (LongWord(Data[15]) shl 24);
  Result := True;
end;

function KIPeekMessageSize(Data: PByte; Len: SizeInt): Int64;
var
  Env: TKIEnvelope;
begin
  if KIPeekEnvelope(Data, Len, Env) then
    Result := Int64(KI_ENVELOPE_SIZE) + Env.PayloadLength
  else
    Result := -1;
end;

function KIMessageTypeFromByte(B: Byte; out T: TKIMessageType): Boolean;
begin
  Result := (B >= Ord(Low(TKIMessageType))) and (B <= Ord(High(TKIMessageType)));
  if Result then
    T := TKIMessageType(B)
  else
    T := kmtEvents;
end;

function KIControlCommandFromByte(B: Byte; out C: TKIControlCommand): Boolean;
begin
  Result := (B >= Ord(Low(TKIControlCommand))) and (B <= Ord(High(TKIControlCommand)));
  if Result then
    C := TKIControlCommand(B)
  else
    C := kccKeepAlive;
end;

function KIMessageTypeToStr(T: TKIMessageType): string;
begin
  case T of
    kmtMonitorConfig: Result := 'MonitorConfig';
    kmtEvents: Result := 'Events';
    kmtStateSync: Result := 'StateSync';
    kmtControl: Result := 'Control';
  else
    Result := '?';
  end;
end;

function KIControlCommandToStr(C: TKIControlCommand): string;
begin
  case C of
    kccReleaseAll: Result := 'ReleaseAll';
    kccSessionEnd: Result := 'SessionEnd';
    kccKeyboardMode: Result := 'KeyboardMode';
    kccKeepAlive: Result := 'KeepAlive';
    kccRequestMonitorConfig: Result := 'RequestMonitorConfig';
    kccPause: Result := 'Pause';
    kccResume: Result := 'Resume';
  else
    Result := '?';
  end;
end;

end.
