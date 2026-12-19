{ KorgRemoteCommon - Korg Remote application protocol (KRMP) messages.

  Reference: docs/ARCHITECTURE.md §6 and docs/PROTOCOL.md.

  Every message (the plaintext of a record of the security layer) is:

     u8   MsgType
     u8   Flags     (0 in version 1.0)
     u16  Reserved  (0)
     ...  body, little-endian (KRBinary conventions)

  Forward compatibility: a decoder reads the fields it knows and ignores
  trailing bytes, so a newer minor version can append fields. Unknown
  message types are reported by KRPeekMessageType and ignored by the
  receiver. Every decoder treats its input as untrusted: it never raises,
  returns False on any malformed or out-of-limit content.

  KorgScreenLibrary (KSCR) and KorgInputLibrary (KINP) messages travel
  unchanged as KR_MSG_LIBRARY_BLOB on their own channels. }
unit KRProtocol;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, KRTypes, KRBinary;

const
  KR_MSG_HEADER_SIZE = 4;

  { Message types (append only, never renumber). }
  KR_MSG_CLIENT_HELLO       = 1;
  KR_MSG_HOST_HELLO         = 2;
  KR_MSG_CLIENT_AUTH        = 3;
  KR_MSG_ACCEPT             = 4;
  KR_MSG_REJECT             = 5;
  KR_MSG_WAITING_APPROVAL   = 6;
  KR_MSG_CAPABILITIES       = 7;
  KR_MSG_PERMISSIONS_CHANGED = 8;
  KR_MSG_SESSION_CONTROL    = 9;
  KR_MSG_MONITOR_SELECT     = 10;
  KR_MSG_QUALITY_REQUEST    = 11;
  KR_MSG_KEYFRAME_REQUEST   = 12;
  KR_MSG_SCREEN_ACK         = 13;
  KR_MSG_CURSOR_UPDATE      = 14;
  KR_MSG_HEARTBEAT          = 15;
  KR_MSG_DISCONNECT         = 16;
  KR_MSG_ERROR              = 17;
  KR_MSG_STATS              = 18;
  KR_MSG_HOST_AUTH          = 19;
  { 0.12.0 (protocol 1.1, optional: older peers ignore unknown types) }
  KR_MSG_SCREEN_SCALE       = 20;   // host -> client: reduction of the image
  KR_MSG_CHAT               = 21;   // both directions: chat line
  { 0.13.0 (used only when the host declares kcapShortcuts) }
  KR_MSG_SHORTCUT           = 22;   // client -> host: press a key combination
  KR_MSG_SHORTCUT_LIST      = 23;   // host -> client: combinations enabled
  KR_MSG_SHORTCUT_RESULT    = 24;   // host -> client: what happened
  { 32..47: file transfer, unit KRFileProtocol, only on KR_CHANNEL_FILE }
  KR_MSG_LIBRARY_BLOB       = $80;

  { Largest library blob (KSCR / KINP message): the network layer never
    carries more than 4 MiB in one message. }
  KR_MAX_BLOB = 4 * 1024 * 1024;

  KR_CODEC_NONE = 255;

  { chat: longest line (characters) and sender name }
  KR_MAX_CHAT_TEXT = 2000;

type
  TKRControlCommand = (
    kccPause = 1,
    kccResume = 2,
    kccStartScreen = 3,
    kccStopScreen = 4,
    kccEnableInput = 5,
    kccDisableInput = 6
  );

  TKRClientHello = record
    VersionMin, VersionMax: Word;   // KRProtocolVersion(major, minor)
    Suites: TBytes;                 // cipher suite ids, preference order (1..16)
    EphemeralKey: TBytes;           // X25519 public key, 32 bytes
    Nonce: TBytes;                  // 32 random bytes
    Product: UTF8String;            // informative, e.g. 'KorgRemoteClient 0.1.0'
  end;

  TKRHostHello = record
    Version: Word;
    Suite: Byte;
    EphemeralKey: TBytes;
    Nonce: TBytes;
    Product: UTF8String;
  end;

  { Certificate (format of KorgRemoteSecurity, opaque here) + Ed25519
    signature of the handshake transcript. }
  TKRIdentityProof = record
    Certificate: TBytes;            // 1..KR_MAX_CERTIFICATE
    Signature: TBytes;              // 64 bytes
  end;

  TKRHostAuth = record
    Proof: TKRIdentityProof;
  end;

  TKRClientAuth = record
    Proof: TKRIdentityProof;
    Mode: TKRSessionMode;
    RequestedPermissions: TKRPermissions;
    ResumeToken: TBytes;            // empty or 32 bytes
    { 1.1: password shown by the assisted computer (attended sessions).
      Optional trailing field: absent in 1.0 messages. Travels only inside
      the encrypted handshake record. }
    AccessPassword: string;
  end;

  TKRAccept = record
    SessionId: TKRSessionId;
    Granted: TKRPermissions;
    HostCapabilities: TKRCapabilities;
    ResumeToken: TBytes;            // 32 bytes
    ResumeWindowSec: LongWord;
  end;

  TKRReject = record
    Reason: TKRCloseReason;
    Detail: UTF8String;
  end;

  TKRWaitingApproval = record
    TimeoutSec: LongWord;
  end;

  TKRCapabilitiesMsg = record
    Capabilities: TKRCapabilities;
    ScreenCodecs: TBytes;           // KorgScreen codec ids
    MaxFps: Byte;
  end;

  TKRPermissionsChanged = record
    Permissions: TKRPermissions;
    Reason: TKRCloseReason;         // why they changed (e.g. kcrAdminRevoked)
    Detail: UTF8String;
  end;

  TKRSessionControl = record
    Command: TKRControlCommand;
    Arg: LongWord;
  end;

  TKRMonitorSelect = record
    MonitorIds: array of LongWord;  // empty = all monitors
  end;

  TKRQualityRequest = record
    Profile: Byte;                  // Ord(TKRQualityProfile): 0 auto, 1 speed, 2 quality
    MaxFps: Byte;                   // 1..60
    PreferredCodec: Byte;           // KorgScreen codec id or KR_CODEC_NONE
  end;

  { 0.12.0: the host transmits the screen reduced to Percent % (10..100)
    of its real size; the viewer converts back to real coordinates. }
  TKRScreenScale = record
    Percent: Byte;
  end;

  { 0.12.0: chat between the people of a session. From is informative
    when sent by a client: the host replaces it with the verified name of
    the operator before showing or relaying it. }
  TKRChatMsg = record
    From: UTF8String;
    Text: UTF8String;
  end;

  TKRShortcutMsg = record
    Shortcut: TKRShortcut;
    Outcome: TKRShortcutResult;     // only in KR_MSG_SHORTCUT_RESULT
  end;

  TKRShortcutList = record
    Enabled: TKRShortcuts;
    { the security screen of Windows (Ctrl+Alt+Del, Win+L) can be neither
      seen nor controlled by the operator: the UI warns before sending }
    SecureDesktop: Boolean;
  end;

  TKRScreenAck = record
    FrameId: QWord;                 // last completed KorgScreen FrameID
    BytesReceived: QWord;           // total screen bytes received in this session
  end;

  TKRCursorUpdate = record
    X, Y: LongInt;                  // hot spot position, virtual desktop
    Visible: Boolean;
    ShapeId: LongWord;              // changes when the shape changes
    HasShape: Boolean;              // shape pixels included (first time for ShapeId)
    HotX, HotY: Word;
    Width, Height: Word;            // 1..KR_MAX_CURSOR_SIDE when HasShape
    Pixels: TBytes;                 // BGRA32, Width*Height*4 when HasShape
  end;

  TKRHeartbeat = record
    SendTimeUs: QWord;              // sender monotonic clock
    EchoTimeUs: QWord;              // last SendTimeUs received from the peer (0 = none)
  end;

  TKRDisconnect = record
    Reason: TKRCloseReason;
    Detail: UTF8String;
  end;

  TKRErrorMsg = record
    Code: Word;
    Detail: UTF8String;
  end;

  TKRStats = record
    FpsX100: LongWord;
    RttMs: LongWord;
    KbpsIn, KbpsOut: LongWord;
    FramesCompleted: LongWord;
    Resyncs: LongWord;
    InputEvents: LongWord;
    QueueDepth: LongWord;
  end;

{ Returns False if Data is not a well-formed message header. }
function KRPeekMessageType(const Data: TBytes; out AMsgType: Byte): Boolean;

function KREncodeClientHello(const M: TKRClientHello): TBytes;
function KRDecodeClientHello(const Data: TBytes; out M: TKRClientHello): Boolean;
function KREncodeHostHello(const M: TKRHostHello): TBytes;
function KRDecodeHostHello(const Data: TBytes; out M: TKRHostHello): Boolean;
function KREncodeHostAuth(const M: TKRHostAuth): TBytes;
function KRDecodeHostAuth(const Data: TBytes; out M: TKRHostAuth): Boolean;
function KREncodeClientAuth(const M: TKRClientAuth): TBytes;
function KRDecodeClientAuth(const Data: TBytes; out M: TKRClientAuth): Boolean;
function KREncodeAccept(const M: TKRAccept): TBytes;
function KRDecodeAccept(const Data: TBytes; out M: TKRAccept): Boolean;
function KREncodeReject(const M: TKRReject): TBytes;
function KRDecodeReject(const Data: TBytes; out M: TKRReject): Boolean;
function KREncodeWaitingApproval(const M: TKRWaitingApproval): TBytes;
function KRDecodeWaitingApproval(const Data: TBytes; out M: TKRWaitingApproval): Boolean;
function KREncodeCapabilities(const M: TKRCapabilitiesMsg): TBytes;
function KRDecodeCapabilities(const Data: TBytes; out M: TKRCapabilitiesMsg): Boolean;
function KREncodePermissionsChanged(const M: TKRPermissionsChanged): TBytes;
function KRDecodePermissionsChanged(const Data: TBytes; out M: TKRPermissionsChanged): Boolean;
function KREncodeSessionControl(const M: TKRSessionControl): TBytes;
function KRDecodeSessionControl(const Data: TBytes; out M: TKRSessionControl): Boolean;
function KREncodeMonitorSelect(const M: TKRMonitorSelect): TBytes;
function KRDecodeMonitorSelect(const Data: TBytes; out M: TKRMonitorSelect): Boolean;
function KREncodeQualityRequest(const M: TKRQualityRequest): TBytes;
function KRDecodeQualityRequest(const Data: TBytes; out M: TKRQualityRequest): Boolean;
function KREncodeKeyFrameRequest: TBytes;
function KRDecodeKeyFrameRequest(const Data: TBytes): Boolean;
function KREncodeScreenScale(const M: TKRScreenScale): TBytes;
function KRDecodeScreenScale(const Data: TBytes; out M: TKRScreenScale): Boolean;
function KREncodeChat(const M: TKRChatMsg): TBytes;
function KRDecodeChat(const Data: TBytes; out M: TKRChatMsg): Boolean;
{ Chat text cleaned: control characters removed (line breaks kept as LF),
  at most KR_MAX_CHAT_TEXT characters, trimmed. }
function KRCleanChatText(const S: string): string;
function KREncodeShortcut(AShortcut: TKRShortcut): TBytes;
function KRDecodeShortcut(const Data: TBytes; out AShortcut: TKRShortcut): Boolean;
function KREncodeShortcutResult(const M: TKRShortcutMsg): TBytes;
function KRDecodeShortcutResult(const Data: TBytes; out M: TKRShortcutMsg): Boolean;
function KREncodeShortcutList(const M: TKRShortcutList): TBytes;
function KRDecodeShortcutList(const Data: TBytes; out M: TKRShortcutList): Boolean;
function KREncodeScreenAck(const M: TKRScreenAck): TBytes;
function KRDecodeScreenAck(const Data: TBytes; out M: TKRScreenAck): Boolean;
function KREncodeCursorUpdate(const M: TKRCursorUpdate): TBytes;
function KRDecodeCursorUpdate(const Data: TBytes; out M: TKRCursorUpdate): Boolean;
function KREncodeHeartbeat(const M: TKRHeartbeat): TBytes;
function KRDecodeHeartbeat(const Data: TBytes; out M: TKRHeartbeat): Boolean;
function KREncodeDisconnect(const M: TKRDisconnect): TBytes;
function KRDecodeDisconnect(const Data: TBytes; out M: TKRDisconnect): Boolean;
function KREncodeError(const M: TKRErrorMsg): TBytes;
function KRDecodeError(const Data: TBytes; out M: TKRErrorMsg): Boolean;
function KREncodeStats(const M: TKRStats): TBytes;
function KRDecodeStats(const Data: TBytes; out M: TKRStats): Boolean;

{ KorgScreen / KorgInput message, carried unchanged. }
function KREncodeLibraryBlob(const ALibraryMessage: TBytes): TBytes; overload;
function KREncodeLibraryBlob(P: PByte; ASize: Integer): TBytes; overload;
function KRDecodeLibraryBlob(const Data: TBytes; out ALibraryMessage: TBytes): Boolean;

{ Highest version in both [AMin1..AMax1] and [AMin2..AMax2]; False if the
  ranges do not overlap (or are inverted). }
function KRNegotiateVersion(AMin1, AMax1, AMin2, AMax2: Word; out AVersion: Word): Boolean;
function KRIsValidControlCommand(B: Byte): Boolean;

implementation

{ --- helpers --- }

function NewMessage(AType: Byte): TKRWriter;
begin
  Result := TKRWriter.Create;
  Result.WriteU8(AType);
  Result.WriteU8(0);   // flags
  Result.WriteU16(0);  // reserved
end;

function Finish(W: TKRWriter): TBytes;
begin
  try
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

{ Opens a reader positioned on the body, or nil if the header is invalid,
  the type differs or the message exceeds AMaxSize. }
function OpenBody(const Data: TBytes; AType: Byte; AMaxSize: Integer = KR_MAX_CONTROL_MESSAGE): TKRReader;
begin
  Result := nil;
  if (Length(Data) < KR_MSG_HEADER_SIZE) or (Length(Data) > AMaxSize) then Exit;
  if Data[0] <> AType then Exit;
  Result := TKRReader.Create(Data, KR_MSG_HEADER_SIZE, Length(Data) - KR_MSG_HEADER_SIZE);
end;

procedure WriteProof(W: TKRWriter; const P: TKRIdentityProof);
begin
  W.WriteBytes(P.Certificate);
  W.WriteBytes(P.Signature);
end;

procedure ReadProof(R: TKRReader; out P: TKRIdentityProof);
begin
  P.Certificate := R.ReadBytes(KR_MAX_CERTIFICATE);
  if Length(P.Certificate) = 0 then
    raise EKRProtocolError.Create('empty certificate');
  P.Signature := R.ReadBytes(KR_ED25519_SIGNATURE_SIZE);
  if Length(P.Signature) <> KR_ED25519_SIGNATURE_SIZE then
    raise EKRProtocolError.Create('invalid signature size');
end;

function ReadFixed(R: TKRReader; ASize: Integer; const AWhat: string): TBytes;
begin
  Result := R.ReadBytes(ASize);
  if Length(Result) <> ASize then
    raise EKRProtocolError.Create('invalid ' + AWhat + ' size');
end;

function ReadReason(R: TKRReader): TKRCloseReason;
begin
  if not KRTryCloseReasonFromByte(R.ReadU8, Result) then
    Result := kcrProtocolError; // reason of a newer version: still a valid refusal
end;

function KRPeekMessageType(const Data: TBytes; out AMsgType: Byte): Boolean;
begin
  Result := Length(Data) >= KR_MSG_HEADER_SIZE;
  if Result then AMsgType := Data[0] else AMsgType := 0;
end;

function KRIsValidControlCommand(B: Byte): Boolean;
begin
  Result := (B >= Ord(Low(TKRControlCommand))) and (B <= Ord(High(TKRControlCommand)));
end;

function KRNegotiateVersion(AMin1, AMax1, AMin2, AMax2: Word; out AVersion: Word): Boolean;
var
  Lo, Hi: Word;
begin
  AVersion := 0;
  if (AMin1 > AMax1) or (AMin2 > AMax2) then Exit(False);
  if AMin1 > AMin2 then Lo := AMin1 else Lo := AMin2;
  if AMax1 < AMax2 then Hi := AMax1 else Hi := AMax2;
  if Lo > Hi then Exit(False);
  // Hi lies in both ranges, so both sides implement it (each side only
  // advertises versions it fully supports, across majors too).
  AVersion := Hi;
  Result := True;
end;

{ --- hello --- }

function KREncodeClientHello(const M: TKRClientHello): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_CLIENT_HELLO);
  W.WriteU16(M.VersionMin);
  W.WriteU16(M.VersionMax);
  W.WriteBytes(M.Suites);
  W.WriteBytes(M.EphemeralKey);
  W.WriteBytes(M.Nonce);
  W.WriteString(M.Product);
  Result := Finish(W);
end;

function KRDecodeClientHello(const Data: TBytes; out M: TKRClientHello): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRClientHello);
  R := OpenBody(Data, KR_MSG_CLIENT_HELLO);
  if R = nil then Exit;
  try
    try
      M.VersionMin := R.ReadU16;
      M.VersionMax := R.ReadU16;
      if M.VersionMin > M.VersionMax then Exit;
      M.Suites := R.ReadBytes(16);
      if Length(M.Suites) = 0 then Exit;
      M.EphemeralKey := ReadFixed(R, KR_X25519_KEY_SIZE, 'ephemeral key');
      M.Nonce := ReadFixed(R, KR_NONCE_SIZE, 'nonce');
      M.Product := R.ReadString(KR_MAX_NAME_LENGTH);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeHostHello(const M: TKRHostHello): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_HOST_HELLO);
  W.WriteU16(M.Version);
  W.WriteU8(M.Suite);
  W.WriteBytes(M.EphemeralKey);
  W.WriteBytes(M.Nonce);
  W.WriteString(M.Product);
  Result := Finish(W);
end;

function KRDecodeHostHello(const Data: TBytes; out M: TKRHostHello): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRHostHello);
  R := OpenBody(Data, KR_MSG_HOST_HELLO);
  if R = nil then Exit;
  try
    try
      M.Version := R.ReadU16;
      M.Suite := R.ReadU8;
      M.EphemeralKey := ReadFixed(R, KR_X25519_KEY_SIZE, 'ephemeral key');
      M.Nonce := ReadFixed(R, KR_NONCE_SIZE, 'nonce');
      M.Product := R.ReadString(KR_MAX_NAME_LENGTH);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

{ --- authentication --- }

function KREncodeHostAuth(const M: TKRHostAuth): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_HOST_AUTH);
  WriteProof(W, M.Proof);
  Result := Finish(W);
end;

function KRDecodeHostAuth(const Data: TBytes; out M: TKRHostAuth): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRHostAuth);
  R := OpenBody(Data, KR_MSG_HOST_AUTH);
  if R = nil then Exit;
  try
    try
      ReadProof(R, M.Proof);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeClientAuth(const M: TKRClientAuth): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_CLIENT_AUTH);
  WriteProof(W, M.Proof);
  W.WriteU8(Ord(M.Mode));
  W.WriteU32(KRPermissionsToBits(M.RequestedPermissions));
  W.WriteBytes(M.ResumeToken);
  W.WriteString(M.AccessPassword);
  Result := Finish(W);
end;

function KRDecodeClientAuth(const Data: TBytes; out M: TKRClientAuth): Boolean;
var
  R: TKRReader;
  B: Byte;
begin
  Result := False;
  M := Default(TKRClientAuth);
  R := OpenBody(Data, KR_MSG_CLIENT_AUTH);
  if R = nil then Exit;
  try
    try
      ReadProof(R, M.Proof);
      B := R.ReadU8;
      if B > Ord(High(TKRSessionMode)) then Exit;
      M.Mode := TKRSessionMode(B);
      M.RequestedPermissions := KRPermissionsFromBits(R.ReadU32);
      M.ResumeToken := R.ReadBytes(KR_RESUME_TOKEN_SIZE);
      if not (Length(M.ResumeToken) in [0, KR_RESUME_TOKEN_SIZE]) then Exit;
      if not R.Eof then M.AccessPassword := R.ReadString(KR_MAX_PASSWORD_LENGTH);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeAccept(const M: TKRAccept): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_ACCEPT);
  W.WriteRaw(@M.SessionId[0], KR_SESSION_ID_SIZE);
  W.WriteU32(KRPermissionsToBits(M.Granted));
  W.WriteU32(KRCapabilitiesToBits(M.HostCapabilities));
  W.WriteBytes(M.ResumeToken);
  W.WriteU32(M.ResumeWindowSec);
  Result := Finish(W);
end;

function KRDecodeAccept(const Data: TBytes; out M: TKRAccept): Boolean;
var
  R: TKRReader;
  B: TBytes;
begin
  Result := False;
  M := Default(TKRAccept);
  R := OpenBody(Data, KR_MSG_ACCEPT);
  if R = nil then Exit;
  try
    try
      B := R.ReadRaw(KR_SESSION_ID_SIZE);
      KRSessionIdFromBytes(B, M.SessionId);
      if KRIsNullSessionId(M.SessionId) then Exit;
      M.Granted := KRPermissionsFromBits(R.ReadU32);
      M.HostCapabilities := KRCapabilitiesFromBits(R.ReadU32);
      M.ResumeToken := ReadFixed(R, KR_RESUME_TOKEN_SIZE, 'resume token');
      M.ResumeWindowSec := R.ReadU32;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeReject(const M: TKRReject): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_REJECT);
  W.WriteU8(Ord(M.Reason));
  W.WriteString(M.Detail);
  Result := Finish(W);
end;

function KRDecodeReject(const Data: TBytes; out M: TKRReject): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRReject);
  R := OpenBody(Data, KR_MSG_REJECT);
  if R = nil then Exit;
  try
    try
      M.Reason := ReadReason(R);
      M.Detail := R.ReadString(KR_MAX_DETAIL_LENGTH);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeWaitingApproval(const M: TKRWaitingApproval): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_WAITING_APPROVAL);
  W.WriteU32(M.TimeoutSec);
  Result := Finish(W);
end;

function KRDecodeWaitingApproval(const Data: TBytes; out M: TKRWaitingApproval): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRWaitingApproval);
  R := OpenBody(Data, KR_MSG_WAITING_APPROVAL);
  if R = nil then Exit;
  try
    try
      M.TimeoutSec := R.ReadU32;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

{ --- session management --- }

function KREncodeCapabilities(const M: TKRCapabilitiesMsg): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_CAPABILITIES);
  W.WriteU32(KRCapabilitiesToBits(M.Capabilities));
  W.WriteBytes(M.ScreenCodecs);
  W.WriteU8(M.MaxFps);
  Result := Finish(W);
end;

function KRDecodeCapabilities(const Data: TBytes; out M: TKRCapabilitiesMsg): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRCapabilitiesMsg);
  R := OpenBody(Data, KR_MSG_CAPABILITIES);
  if R = nil then Exit;
  try
    try
      M.Capabilities := KRCapabilitiesFromBits(R.ReadU32);
      M.ScreenCodecs := R.ReadBytes(KR_MAX_LIST_ITEMS);
      M.MaxFps := R.ReadU8;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodePermissionsChanged(const M: TKRPermissionsChanged): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_PERMISSIONS_CHANGED);
  W.WriteU32(KRPermissionsToBits(M.Permissions));
  W.WriteU8(Ord(M.Reason));
  W.WriteString(M.Detail);
  Result := Finish(W);
end;

function KRDecodePermissionsChanged(const Data: TBytes; out M: TKRPermissionsChanged): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRPermissionsChanged);
  R := OpenBody(Data, KR_MSG_PERMISSIONS_CHANGED);
  if R = nil then Exit;
  try
    try
      M.Permissions := KRPermissionsFromBits(R.ReadU32);
      M.Reason := ReadReason(R);
      M.Detail := R.ReadString(KR_MAX_DETAIL_LENGTH);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeSessionControl(const M: TKRSessionControl): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_SESSION_CONTROL);
  W.WriteU8(Ord(M.Command));
  W.WriteU32(M.Arg);
  Result := Finish(W);
end;

function KRDecodeSessionControl(const Data: TBytes; out M: TKRSessionControl): Boolean;
var
  R: TKRReader;
  B: Byte;
begin
  Result := False;
  M := Default(TKRSessionControl);
  R := OpenBody(Data, KR_MSG_SESSION_CONTROL);
  if R = nil then Exit;
  try
    try
      B := R.ReadU8;
      if not KRIsValidControlCommand(B) then Exit;
      M.Command := TKRControlCommand(B);
      M.Arg := R.ReadU32;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeMonitorSelect(const M: TKRMonitorSelect): TBytes;
var
  W: TKRWriter;
  I: Integer;
begin
  if Length(M.MonitorIds) > KR_MAX_MONITORS then
    raise EKRProtocolError.Create('too many monitors');
  W := NewMessage(KR_MSG_MONITOR_SELECT);
  W.WriteU16(Length(M.MonitorIds));
  for I := 0 to High(M.MonitorIds) do
    W.WriteU32(M.MonitorIds[I]);
  Result := Finish(W);
end;

function KRDecodeMonitorSelect(const Data: TBytes; out M: TKRMonitorSelect): Boolean;
var
  R: TKRReader;
  N, I: Integer;
begin
  Result := False;
  M := Default(TKRMonitorSelect);
  R := OpenBody(Data, KR_MSG_MONITOR_SELECT);
  if R = nil then Exit;
  try
    try
      N := R.ReadU16;
      if N > KR_MAX_MONITORS then Exit;
      SetLength(M.MonitorIds, N);
      for I := 0 to N - 1 do
      begin
        M.MonitorIds[I] := R.ReadU32;
        if M.MonitorIds[I] = 0 then Exit;
      end;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeQualityRequest(const M: TKRQualityRequest): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_QUALITY_REQUEST);
  W.WriteU8(M.Profile);
  W.WriteU8(M.MaxFps);
  W.WriteU8(M.PreferredCodec);
  Result := Finish(W);
end;

function KRDecodeQualityRequest(const Data: TBytes; out M: TKRQualityRequest): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRQualityRequest);
  R := OpenBody(Data, KR_MSG_QUALITY_REQUEST);
  if R = nil then Exit;
  try
    try
      M.Profile := R.ReadU8;
      M.MaxFps := R.ReadU8;
      M.PreferredCodec := R.ReadU8;
      Result := (M.Profile <= 2) and (M.MaxFps >= 1) and (M.MaxFps <= 60);
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeKeyFrameRequest: TBytes;
begin
  Result := Finish(NewMessage(KR_MSG_KEYFRAME_REQUEST));
end;

function KREncodeScreenScale(const M: TKRScreenScale): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_SCREEN_SCALE);
  W.WriteU8(M.Percent);
  Result := Finish(W);
end;

function KRDecodeScreenScale(const Data: TBytes; out M: TKRScreenScale): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRScreenScale);
  R := OpenBody(Data, KR_MSG_SCREEN_SCALE);
  if R = nil then Exit;
  try
    try
      M.Percent := R.ReadU8;
      Result := (M.Percent >= 10) and (M.Percent <= 100);
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KRCleanChatText(const S: string): string;
var
  I, N: Integer;
  C: Char;
begin
  Result := '';
  SetLength(Result, Length(S));
  N := 0;
  I := 1;
  while I <= Length(S) do
  begin
    C := S[I];
    if (C = #13) then
    begin
      C := #10;
      if (I < Length(S)) and (S[I + 1] = #10) then Inc(I);
    end;
    if (C >= ' ') or (C = #10) or (C = #9) then
    begin
      if C = #9 then C := ' ';
      Inc(N);
      Result[N] := C;
    end;
    Inc(I);
  end;
  SetLength(Result, N);
  Result := Trim(Result);
  // at most KR_MAX_CHAT_TEXT characters, never cutting a UTF-8 sequence
  if Length(Result) > KR_MAX_CHAT_TEXT * 4 then SetLength(Result, KR_MAX_CHAT_TEXT * 4);
  N := 0;
  for I := 1 to Length(Result) do
    if (Byte(Result[I]) and $C0) <> $80 then
    begin
      Inc(N);
      if N > KR_MAX_CHAT_TEXT then
      begin
        SetLength(Result, I - 1);
        Break;
      end;
    end;
end;

{ at most AMax bytes, without cutting a UTF-8 sequence }
function Utf8Prefix(const S: string; AMax: Integer): string;
var
  L: Integer;
begin
  if Length(S) <= AMax then Exit(S);
  L := AMax;
  while (L > 0) and ((Byte(S[L + 1]) and $C0) = $80) do Dec(L);
  Result := Copy(S, 1, L);
end;

function KREncodeChat(const M: TKRChatMsg): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_CHAT);
  W.WriteString(Utf8Prefix(KRCleanChatText(M.From), KR_MAX_NAME_LENGTH));
  W.WriteString(KRCleanChatText(M.Text));
  Result := Finish(W);
end;

function KRDecodeChat(const Data: TBytes; out M: TKRChatMsg): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRChatMsg);
  R := OpenBody(Data, KR_MSG_CHAT);
  if R = nil then Exit;
  try
    try
      M.From := KRCleanChatText(R.ReadString(KR_MAX_NAME_LENGTH));
      M.Text := KRCleanChatText(R.ReadString(KR_MAX_CHAT_TEXT * 4));
      Result := M.Text <> '';
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeShortcut(AShortcut: TKRShortcut): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_SHORTCUT);
  W.WriteU8(Ord(AShortcut));
  Result := Finish(W);
end;

function KRDecodeShortcut(const Data: TBytes; out AShortcut: TKRShortcut): Boolean;
begin
  AShortcut := Low(TKRShortcut);
  Result := (Length(Data) > KR_MSG_HEADER_SIZE) and (Data[0] = KR_MSG_SHORTCUT) and
    (Data[KR_MSG_HEADER_SIZE] <= Ord(High(TKRShortcut)));
  if Result then AShortcut := TKRShortcut(Data[KR_MSG_HEADER_SIZE]);
end;

function KREncodeShortcutResult(const M: TKRShortcutMsg): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_SHORTCUT_RESULT);
  W.WriteU8(Ord(M.Shortcut));
  W.WriteU8(Ord(M.Outcome));
  Result := Finish(W);
end;

function KRDecodeShortcutResult(const Data: TBytes; out M: TKRShortcutMsg): Boolean;
begin
  M := Default(TKRShortcutMsg);
  Result := (Length(Data) >= KR_MSG_HEADER_SIZE + 2) and (Data[0] = KR_MSG_SHORTCUT_RESULT) and
    (Data[KR_MSG_HEADER_SIZE] <= Ord(High(TKRShortcut)));
  if not Result then Exit;
  M.Shortcut := TKRShortcut(Data[KR_MSG_HEADER_SIZE]);
  if Data[KR_MSG_HEADER_SIZE + 1] <= Ord(High(TKRShortcutResult)) then
    M.Outcome := TKRShortcutResult(Data[KR_MSG_HEADER_SIZE + 1])
  else
    M.Outcome := ksrFailed;   // outcome of a newer version
end;

function KREncodeShortcutList(const M: TKRShortcutList): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_SHORTCUT_LIST);
  W.WriteU32(KRShortcutsToBits(M.Enabled));
  W.WriteBool(M.SecureDesktop);
  Result := Finish(W);
end;

function KRDecodeShortcutList(const Data: TBytes; out M: TKRShortcutList): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRShortcutList);
  R := OpenBody(Data, KR_MSG_SHORTCUT_LIST);
  if R = nil then Exit;
  try
    try
      M.Enabled := KRShortcutsFromBits(R.ReadU32);
      M.SecureDesktop := R.ReadBool;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KRDecodeKeyFrameRequest(const Data: TBytes): Boolean;
var
  R: TKRReader;
begin
  R := OpenBody(Data, KR_MSG_KEYFRAME_REQUEST);
  Result := R <> nil;
  R.Free;
end;

function KREncodeScreenAck(const M: TKRScreenAck): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_SCREEN_ACK);
  W.WriteU64(M.FrameId);
  W.WriteU64(M.BytesReceived);
  Result := Finish(W);
end;

function KRDecodeScreenAck(const Data: TBytes; out M: TKRScreenAck): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRScreenAck);
  R := OpenBody(Data, KR_MSG_SCREEN_ACK);
  if R = nil then Exit;
  try
    try
      M.FrameId := R.ReadU64;
      M.BytesReceived := R.ReadU64;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeCursorUpdate(const M: TKRCursorUpdate): TBytes;
var
  W: TKRWriter;
begin
  if M.HasShape and ((M.Width = 0) or (M.Height = 0) or (M.Width > KR_MAX_CURSOR_SIDE) or
     (M.Height > KR_MAX_CURSOR_SIDE) or (Length(M.Pixels) <> Integer(M.Width) * M.Height * 4)) then
    raise EKRProtocolError.Create('invalid cursor shape');
  W := NewMessage(KR_MSG_CURSOR_UPDATE);
  W.WriteI32(M.X);
  W.WriteI32(M.Y);
  W.WriteBool(M.Visible);
  W.WriteU32(M.ShapeId);
  W.WriteBool(M.HasShape);
  if M.HasShape then
  begin
    W.WriteU16(M.HotX);
    W.WriteU16(M.HotY);
    W.WriteU16(M.Width);
    W.WriteU16(M.Height);
    W.WriteBytes(M.Pixels);
  end;
  Result := Finish(W);
end;

function KRDecodeCursorUpdate(const Data: TBytes; out M: TKRCursorUpdate): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRCursorUpdate);
  R := OpenBody(Data, KR_MSG_CURSOR_UPDATE);
  if R = nil then Exit;
  try
    try
      M.X := R.ReadI32;
      M.Y := R.ReadI32;
      M.Visible := R.ReadBool;
      M.ShapeId := R.ReadU32;
      M.HasShape := R.ReadBool;
      if M.HasShape then
      begin
        M.HotX := R.ReadU16;
        M.HotY := R.ReadU16;
        M.Width := R.ReadU16;
        M.Height := R.ReadU16;
        if (M.Width = 0) or (M.Height = 0) or (M.Width > KR_MAX_CURSOR_SIDE) or
           (M.Height > KR_MAX_CURSOR_SIDE) or (M.HotX >= M.Width) or (M.HotY >= M.Height) then Exit;
        M.Pixels := R.ReadBytes(KR_MAX_CURSOR_SIDE * KR_MAX_CURSOR_SIDE * 4);
        if Length(M.Pixels) <> Integer(M.Width) * M.Height * 4 then Exit;
      end;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeHeartbeat(const M: TKRHeartbeat): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_HEARTBEAT);
  W.WriteU64(M.SendTimeUs);
  W.WriteU64(M.EchoTimeUs);
  Result := Finish(W);
end;

function KRDecodeHeartbeat(const Data: TBytes; out M: TKRHeartbeat): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRHeartbeat);
  R := OpenBody(Data, KR_MSG_HEARTBEAT);
  if R = nil then Exit;
  try
    try
      M.SendTimeUs := R.ReadU64;
      M.EchoTimeUs := R.ReadU64;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeDisconnect(const M: TKRDisconnect): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_DISCONNECT);
  W.WriteU8(Ord(M.Reason));
  W.WriteString(M.Detail);
  Result := Finish(W);
end;

function KRDecodeDisconnect(const Data: TBytes; out M: TKRDisconnect): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRDisconnect);
  R := OpenBody(Data, KR_MSG_DISCONNECT);
  if R = nil then Exit;
  try
    try
      M.Reason := ReadReason(R);
      M.Detail := R.ReadString(KR_MAX_DETAIL_LENGTH);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeError(const M: TKRErrorMsg): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_ERROR);
  W.WriteU16(M.Code);
  W.WriteString(M.Detail);
  Result := Finish(W);
end;

function KRDecodeError(const Data: TBytes; out M: TKRErrorMsg): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRErrorMsg);
  R := OpenBody(Data, KR_MSG_ERROR);
  if R = nil then Exit;
  try
    try
      M.Code := R.ReadU16;
      M.Detail := R.ReadString(KR_MAX_DETAIL_LENGTH);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeStats(const M: TKRStats): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_STATS);
  W.WriteU32(M.FpsX100);
  W.WriteU32(M.RttMs);
  W.WriteU32(M.KbpsIn);
  W.WriteU32(M.KbpsOut);
  W.WriteU32(M.FramesCompleted);
  W.WriteU32(M.Resyncs);
  W.WriteU32(M.InputEvents);
  W.WriteU32(M.QueueDepth);
  Result := Finish(W);
end;

function KRDecodeStats(const Data: TBytes; out M: TKRStats): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRStats);
  R := OpenBody(Data, KR_MSG_STATS);
  if R = nil then Exit;
  try
    try
      M.FpsX100 := R.ReadU32;
      M.RttMs := R.ReadU32;
      M.KbpsIn := R.ReadU32;
      M.KbpsOut := R.ReadU32;
      M.FramesCompleted := R.ReadU32;
      M.Resyncs := R.ReadU32;
      M.InputEvents := R.ReadU32;
      M.QueueDepth := R.ReadU32;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

{ --- library blobs --- }

function KREncodeLibraryBlob(const ALibraryMessage: TBytes): TBytes;
begin
  if Length(ALibraryMessage) = 0 then
    Result := KREncodeLibraryBlob(nil, 0)
  else
    Result := KREncodeLibraryBlob(@ALibraryMessage[0], Length(ALibraryMessage));
end;

function KREncodeLibraryBlob(P: PByte; ASize: Integer): TBytes;
begin
  if (ASize <= 0) or (ASize > KR_MAX_BLOB) then
    raise EKRProtocolError.Create('library message size out of range');
  Result := nil;
  SetLength(Result, KR_MSG_HEADER_SIZE + ASize);
  Result[0] := KR_MSG_LIBRARY_BLOB;
  Result[1] := 0;
  Result[2] := 0;
  Result[3] := 0;
  Move(P^, Result[KR_MSG_HEADER_SIZE], ASize);
end;

function KRDecodeLibraryBlob(const Data: TBytes; out ALibraryMessage: TBytes): Boolean;
begin
  ALibraryMessage := nil;
  Result := (Length(Data) > KR_MSG_HEADER_SIZE) and
    (Length(Data) <= KR_MSG_HEADER_SIZE + KR_MAX_BLOB) and (Data[0] = KR_MSG_LIBRARY_BLOB);
  if Result then
    ALibraryMessage := Copy(Data, KR_MSG_HEADER_SIZE, Length(Data) - KR_MSG_HEADER_SIZE);
end;

end.
