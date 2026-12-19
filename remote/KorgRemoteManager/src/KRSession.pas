{ KorgRemoteManager - sessions (docs/ARCHITECTURE.md §8–§11).

  TKRSession       common part: state machine, link, handshake, control
                   thread, heartbeat, statistics, ordered close.
  TKRHostSession   controlled computer: authorization, approval,
                   TKorgScreenManager + screen pump with flow control,
                   TKorgInputReceiver, permissions, RELEASE_ALL.
  TKRClientSession controlling computer: TKorgScreenReceiver,
                   TKorgInputSender, acknowledgements, reconnection.

  Threading rules
  * Network threads only call LinkData / LinkClosed, which queue.
  * Every state change happens on the session's CONTROL thread; public
    methods called by the UI or the manager (Approve, Close, SetPermissions,
    SetInputEnabled, ...) post an internal command to it.
  * Media workers (screen pump, screen decode, input) are separate threads,
    stopped and joined by the control thread when the session closes.
  * The manager (TKRSessionOwner) frees a session only after it reached
    Closed, from its own supervisor thread. }
unit KRSession;

{$mode objfpc}{$H+}
{$modeswitch arrayoperators}

interface

uses
  Classes, SysUtils, SyncObjs,
  KorgScreenTypes, KorgScreenBuffer, KorgScreenCapture, KorgScreenManager,
  KorgScreenReceiver, KorgScreenProcessor, KorgScreenEncoder, KorgScreenCodec,
  KorgScreenStatistics,
  KorgScreenCodecRaw, KorgScreenCodecZlib, KorgScreenCodecZstd, KorgScreenCodecImage,
  KorgInputTypes, KorgInputManager, KorgInputSecurity, KorgInputSender, KorgInputReceiver,
  KRTypes, KRGeometry, KRConfig, KRProtocol, KRLink, KRWorker, KRHandshake, KRAudit,
  KRRandom, KRBridge, KRCursor, KRCertificates, KRFileProtocol, KRFileTransfer,
  KRSecureAttention, KorgInputKeyboard;

const
  { internal commands on the control queue (never on the wire) }
  KR_CMD_START        = $FF01;
  KR_CMD_LINK_LOST    = $FF02;
  KR_CMD_CLOSE        = $FF03;
  KR_CMD_APPROVE      = $FF04;
  KR_CMD_REJECT       = $FF05;
  KR_CMD_PERMISSIONS  = $FF06;
  KR_CMD_LOCAL_PAUSE  = $FF07;
  KR_CMD_LOCAL_RESUME = $FF08;
  KR_CMD_INPUT_MASK   = $FF09;
  KR_CMD_SEND_CONTROL = $FF0A;
  KR_CMD_SCREEN_SCALE = $FF0B;   // host: the server changed the reduction of the image
  KR_CMD_SHORTCUTS    = $FF0C;   // host: the server changed the enabled key combinations
  { in the queue of the host's input worker }
  KR_INPUT_SHORTCUT   = $FF20;

  KR_INPUT_MASK_MOUSE    = 1;
  KR_INPUT_MASK_KEYBOARD = 2;

  { channels 0..7 have their own send lock, the others share the last one }
  SEND_LOCK_COUNT = 9;
  { a reliable record refused by a full network queue is offered again for
    at most this long (its sequence number is already used: dropping it
    would make every later record of the channel invalid for the peer) }
  SEND_RETRY_MS = 3000;

type
  TKRSession = class;
  TKRHostSession = class;
  TKRClientSession = class;

  TKRSessionStats = record
    Transport: TKRTransportKind;
    Secure: Boolean;
    RttMs: Integer;            // -1 = not measured yet
    FpsOut, FpsIn: Double;     // frames sent (host) / completed (client), last second
    KbpsIn, KbpsOut: Double;
    BytesIn, BytesOut: QWord;
    MessagesIn, MessagesOut: QWord;
    SendFailures: QWord;
    FramesSent, FramesCompleted: QWord;
    KeyFrameRequests: QWord;
    FlowStalls: QWord;         // host: windows reset after a missing acknowledgement
    ScreenBacklog: Integer;    // host: frames in flight / client: queued screen messages
    InputEventsSent, InputEventsApplied, InputEventsRejected: QWord;
    DecodeMs: Double;          // client: average decode + apply time
    CurrentFps: Integer;       // host: frame rate currently requested from the capture
    ModifiedTiles: Integer;    // host: last frame
  end;

  TKRAuthDecision = record
    Allowed: Boolean;
    Granted: TKRPermissions;
    NeedApproval: Boolean;
    Resumed: Boolean;
    Reason: TKRCloseReason;
    Detail: string;
  end;

  TKRScreenBackendFactory = function: TKSCaptureBackend of object;
  TKRInjectBackendFactory = function: TKIInjectBackend of object;

  { Implemented by the manager. Methods are called from session threads. }
  { 0.12.0: chat of a session (client side) or of every session of the
    computer (host side, in the manager). Thread-safe; the UI reads the
    lines after the last serial it showed. }
  TKRChatLine = record
    Serial: QWord;
    At: TDateTime;
    From: string;
    Text: string;
    Mine: Boolean;     // written on this computer
  end;
  TKRChatLines = array of TKRChatLine;

  TKRChatLog = class
  private
    FLock: TCriticalSection;
    FLines: TKRChatLines;
    FCount: Integer;
    FSerial: QWord;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const AFrom, AText: string; AMine: Boolean);
    { lines with Serial > ASerial, oldest first }
    function Since(ASerial: QWord): TKRChatLines;
    function LastSerial: QWord;
  end;

  TKRSessionOwner = class
  public
    function OwnerConfig: TKRConfig; virtual; abstract;
    function OwnerIdentity: TKRIdentity; virtual; abstract;
    function OwnerAudit: TKRAuditLog; virtual; abstract;
    procedure OwnerLog(ASession: TKRSession; const AMessage: string); virtual; abstract;
    procedure OwnerStateChanged(ASession: TKRSession; AOld, ANew: TKRSessionState); virtual; abstract;
    procedure OwnerSessionFinished(ASession: TKRSession); virtual; abstract;
    procedure OwnerRetireLink(ALink: TKRLink); virtual; abstract;
    { the handshake for a new link (secure, or development when allowed) }
    function OwnerCreateHandshake(ASession: TKRSession; ARole: TKRHandshakeRole): TKRHandshake;
      virtual; abstract;
    { revocation list of the company CA (nil when none) }
    function OwnerRevocation: TKRRevocationList; virtual; abstract;
    { host }
    { AAccessPassword: what the operator typed (attended sessions) }
    function OwnerAuthorize(ASession: TKRHostSession; const APeer: TKRIdentity; AMode: TKRSessionMode;
      ARequested: TKRPermissions; const AResumeToken: TBytes;
      const AAccessPassword: string): TKRAuthDecision; virtual; abstract;
    procedure OwnerApprovalRequest(ASession: TKRHostSession); virtual; abstract;
    procedure OwnerStoreResume(ASession: TKRHostSession; const AToken: TBytes); virtual; abstract;
    procedure OwnerSessionLinkLost(ASession: TKRHostSession; const AToken: TBytes); virtual; abstract;
    function OwnerTryAcquireControl(ASession: TKRHostSession): Boolean; virtual; abstract;
    procedure OwnerReleaseControl(ASession: TKRHostSession); virtual; abstract;
    function OwnerCreateScreenBackend: TKSCaptureBackend; virtual; abstract;
    function OwnerCreateInjectBackend: TKIInjectBackend; virtual; abstract;
    { nil = no shape (position from the input backend only) }
    function OwnerCreateCursorSource: TKRCursorSource; virtual; abstract;
    { client }
    procedure OwnerRequestConnect(ASession: TKRClientSession); virtual; abstract;
    procedure OwnerCancelConnect(ASession: TKRClientSession); virtual; abstract;
    procedure OwnerFrame(ASession: TKRClientSession); virtual; abstract;
    procedure OwnerMonitorsChanged(ASession: TKRClientSession); virtual; abstract;
    { 0.12.0, host: reduction of the transmitted image in % (10..100),
      decided by the company server }
    function OwnerScreenScale: Integer; virtual;
    { 0.12.0, host: a chat line arrived from the operator of ASession
      (AFrom = verified name): shown here and relayed to the others }
    procedure OwnerChat(ASession: TKRHostSession; const AFrom, AText: string); virtual;
    { 0.13.0, host: key combinations the operators may send, decided by the
      company server (default: all) }
    function OwnerShortcuts: TKRShortcuts; virtual;
  end;

  TKRSession = class
  private
    FPendingStats: TKRSessionStats;
    { 0.12.0: one lock per channel held from Seal to the hand-over to the
      network layer. The record layer numbers the records of a channel
      when it seals them and the receiver accepts them only in that exact
      order; two threads sending on the same channel (heartbeat and cursor
      updates on the host, heartbeat and screen acks on the client) could
      seal N and N+1 and hand them over swapped: the peer closed the
      session with "invalid record". }
    FSendLocks: array[0..SEND_LOCK_COUNT - 1] of TCriticalSection;
    function SendLockOf(AChannel: Word): TCriticalSection;
  protected
    FOwner: TKRSessionOwner;
    FLock: TCriticalSection;
    FState: TKRSessionState;
    FSessionId: TKRSessionId;
    FPeerNetId: string;            // network id of the other side
    FPeer: TKRIdentity;
    FPeerProduct: string;
    FMode: TKRSessionMode;
    FGranted: TKRPermissions;
    FLink: TKRLink;
    FHandshake: TKRHandshake;
    FHandshakeDone: Boolean;
    FProtection: IKRRecordProtection;
    FControl: TKRWorker;
    FCloseReason: TKRCloseReason;
    FCloseDetail: string;
    FOpenedAt, FClosedAt: TDateTime;
    FStateTick: QWord;
    FHandshakeDeadline: QWord;
    { heartbeat / rtt }
    FLastHeartbeatSent: QWord;
    FPeerHeartbeatTime: QWord;
    FRttMs: Integer;
    { statistics }
    FStats: TKRSessionStats;
    FStatsTick: QWord;
    FPrevBytesIn, FPrevBytesOut: QWord;
    FPrevFrames: QWord;
    FRemoteStats: TKRStats;
    FFinishedNotified: Boolean;
    FLastCertCheck: QWord;
    procedure CheckPeerCertificate(ANow: QWord);

    procedure Log(const AMessage: string);
    function SetState(ANew: TKRSessionState): Boolean;
    function StateNow: TKRSessionState;
    procedure Audit(AEvent: TKRAuditEvent; const AReason: string = ''; const ADetail: string = '');
    { 'peer software: KorgRemote 0.10.0' (version management in the audit) }
    function PeerProductText: string;
    function SessionIdText: string;

    { network side (network threads) }
    procedure LinkData(Sender: TObject; AChannel: Word; const AData: TBytes);
    procedure LinkClosed(Sender: TObject; const AReason: string);
    { route an incoming record to the right queue; nil = not accepted now }
    function QueueFor(AChannel: Word): TKRWorker; virtual;
    procedure LinkLostImmediate; virtual;

    { control thread }
    procedure ControlItem(const AItem: TKRWorkItem);
    procedure ControlTick;
    procedure WorkerError(const AMessage: string);
    procedure HandleCommand(const AItem: TKRWorkItem); virtual;
    procedure HandleHandshakeMessage(const ARaw: TBytes);
    procedure HandshakeCompleted; virtual; abstract;
    procedure HandshakeFailed; virtual;
    procedure HandleControlMessage(AType: Byte; const APlain: TBytes); virtual;
    procedure HandleLinkLost(const AReason: string); virtual;
    procedure SessionTick(ANow: QWord); virtual;
    procedure StartLinkOnControl; virtual;
    procedure DoClose(AReason: TKRCloseReason; const ADetail: string; ANotifyPeer: Boolean);
    procedure StopMedia; virtual;
    procedure UpdateStats(ANow: QWord); virtual;

    function SendRaw(const ARaw: TBytes): Boolean;
    function SendPlain(AChannel: Word; const APlain: TBytes): Boolean;
    { Seal + hand-over under the channel's send lock (see FSendLocks).
      AWaitMs >= 0: SendAndWait (disconnect / reject before closing). }
    function SealAndSend(L: TKRLink; const P: IKRRecordProtection; AChannel: Word;
      const APlain: TBytes; AWaitMs: Integer = -1): Boolean;
    function MaxPlainMessage: Integer;
    function SendFileMessage(const AMsg: TBytes): Boolean;
    { opens the record of a file message; nil = refused, the session ends }
    function OpenFileRecord(const AItem: TKRWorkItem): TBytes;
    procedure PostCommand(ACommand: Word; const AData: TBytes);
    procedure FailSession(AReason: TKRCloseReason; const ADetail: string);
  public
    { 0.12.0: sends a chat line to the other side (any thread). False when
      the session is not connected. }
    function SendChat(const AFrom, AText: string): Boolean;
    constructor Create(AOwner: TKRSessionOwner; const APeerNetId: string);
    destructor Destroy; override;
    { Manager: a network session for this peer exists (any thread). }
    procedure AttachLink(ALink: TKRLink);
    { Thread-safe: closes the session (Disconnect sent to the peer when
      ANotifyPeer and the link is up). }
    procedure Close(AReason: TKRCloseReason = kcrLocalClose; const ADetail: string = '';
      ANotifyPeer: Boolean = True);
    function GetStats: TKRSessionStats;
    { TEST HOOK: closes the network session WITHOUT the Disconnect message,
      as a network failure would (used by the integration tests to verify
      RELEASE_ALL and the reconnection). }
    procedure SimulateNetworkLoss;
    { raw sender given to the handshake (control channel, unprotected) }
    function HandshakeSend(const ARaw: TBytes): Boolean;
    function IsHost: Boolean; virtual; abstract;
    function IsFinished: Boolean;
    property State: TKRSessionState read StateNow;
    property SessionId: TKRSessionId read FSessionId;
    property PeerNetId: string read FPeerNetId;
    property Peer: TKRIdentity read FPeer;
    property Mode: TKRSessionMode read FMode;
    property Granted: TKRPermissions read FGranted;
    property CloseReason: TKRCloseReason read FCloseReason;
    property CloseDetail: string read FCloseDetail;
    property OpenedAt: TDateTime read FOpenedAt;
    property ClosedAt: TDateTime read FClosedAt;
    property RemoteStats: TKRStats read FRemoteStats;
  end;

  { ------------------------------------------------------------------- }

  TKRScreenPump = class(TThread)
  private
    FSession: TKRHostSession;
    FManager: TKorgScreenManager;
    FLock: TCriticalSection;
    FAckEvent: TEvent;
    FLastSentFrame, FLastAckedFrame: QWord;
    FBytesSent, FBytesAcked: QWord;
    FLastAckTick: QWord;
    FWindowBytes: QWord;
    FMaxFramesInFlight: QWord;
    { True between the first and the last part of a frame: the window is
      checked only before a new frame starts, never inside one (the client
      acknowledges whole frames, so a frame larger than the window would
      wait for an ack that cannot come until PUMP_ACK_TIMEOUT_MS). }
    FMidFrame: Boolean;
    FRunning: Boolean;
    FFramesSent: QWord;
    FStalls: QWord;
    FFps: Integer;
    FMaxFps: Integer;
    FSmoothSince: QWord;
    FCongestedSince: QWord;
    FAdaptive: Boolean;
    procedure ResetWindowLocked;
    procedure AdaptLocked(ACongested: Boolean);
  protected
    procedure Execute; override;
  public
    constructor Create(ASession: TKRHostSession; AManager: TKorgScreenManager; AMaxFps: Integer;
      AAdaptive: Boolean);
    destructor Destroy; override;
    procedure Ack(AFrameId, ABytesReceived: QWord);
    procedure KeyFrameRequested;
    procedure SetRunning(AValue: Boolean);
    procedure SetMaxFps(AValue: Integer; AAdaptive: Boolean);
    procedure GetCounters(out AFramesSent, AStalls: QWord; out AInFlight, AFps: Integer);
  end;

  TKRHostSession = class(TKRSession)
  private
    FApprovalDeadline: QWord;
    FResumeToken: TBytes;
    FResumed: Boolean;
    FApprovalAsked: Boolean;
    FScreenManager: TKorgScreenManager;
    FPump: TKRScreenPump;
    FReceiver: TKorgInputReceiver;
    FInputWorker: TKRWorker;
    FInputMask: Byte;            // requested by the client
    FHasControl: Boolean;        // control slot acquired from the owner
    FLocalPaused: Boolean;
    FRemotePaused: Boolean;
    FLastMonitorRefresh: QWord;
    FLastReceiverTick: QWord;
    FCursorX, FCursorY: Integer;
    FCursorSent: Boolean;
    FCursorSource: TKRCursorSource;  // created and used by the input thread only
    FCursorTried: Boolean;
    FCursorSerial: LongWord;
    FCursorVisible: Boolean;
    FScreenMaxFps: Integer;
    FPeerCapabilities: TKRCapabilities;
    FScreenScale: Integer;       // reduction applied (control thread)
    FChatCount: Integer;         // chat lines in the current second (flood limit)
    FChatSecond: QWord;
    { 0.13.0 }
    FFileServer: TKRFileServer;
    FFileWorker: TKRWorker;
    FFileTotals: TKRFileActivity; // after the end of the session
    procedure StartFiles;
    procedure StopFiles;
    procedure FileItem(const AItem: TKRWorkItem);
    procedure FileTick;
    procedure FileEvent(AEvent: TKRFileEvent; const APath: string; ASize: Int64;
      AStatus: TKRFileStatus);
    procedure SendShortcutList;
    procedure ApplyBlockedShortcuts(AReceiver: TKorgInputReceiver);
    procedure RunShortcut(AShortcut: TKRShortcut);
    procedure ApplyScreenScale(ASend: Boolean);
    procedure DoAccept(AGranted: TKRPermissions);
    procedure DoReject(AReason: TKRCloseReason; const ADetail: string);
    procedure StartInput;
    procedure StartScreen;
    procedure StopScreen;
    procedure ApplyInputPolicy(AReason: TKRCloseReason; ANotify: Boolean);
    procedure ReceiverPacket(Sender: TObject; const Data: TBytes);
    procedure InputItem(const AItem: TKRWorkItem);
    procedure InputTick;
    procedure ApplyQuality(const Q: TKRQualityRequest);
    procedure SetLocalPause(APaused: Boolean);
  protected
    function QueueFor(AChannel: Word): TKRWorker; override;
    procedure LinkLostImmediate; override;
    procedure HandleCommand(const AItem: TKRWorkItem); override;
    procedure HandshakeCompleted; override;
    procedure HandshakeFailed; override;
    procedure HandleControlMessage(AType: Byte; const APlain: TBytes); override;
    procedure HandleLinkLost(const AReason: string); override;
    procedure SessionTick(ANow: QWord); override;
    procedure StartLinkOnControl; override;
    procedure StopMedia; override;
    procedure UpdateStats(ANow: QWord); override;
  public
    function IsHost: Boolean; override;
    { Local user / UI decisions (thread-safe). }
    procedure Approve(APermissions: TKRPermissions);
    procedure Reject(const ADetail: string = '');
    { Restricts the permissions (revocation): AReason tells the peer why. }
    procedure SetPermissions(APermissions: TKRPermissions; AReason: TKRCloseReason = kcrUserInterrupted);
    procedure PauseControl;
    procedure ResumeControl;
    { Local user ends the session at once. }
    procedure Interrupt;
    { 0.12.0: the server changed the reduction of the image (any thread) }
    procedure RequestScreenScale;
    { 0.13.0: the server changed the enabled key combinations (any thread) }
    procedure RequestShortcuts;
    { 0.13.0: files being copied, for the assisted person (any thread) }
    function FileActivity: TKRFileActivity;
    function HasControl: Boolean;
    function LocalPaused: Boolean;
    { Test / diagnostics: the receiver of this session (nil before Accept). }
    function InputReceiver: TKorgInputReceiver;
  end;

  { ------------------------------------------------------------------- }

  TKRClientSession = class(TKRSession)
  private
    FTarget: string;
    FRequested: TKRPermissions;
    FAccessPassword: string;
    FResumeToken: TBytes;
    FResumeWindowSec: LongWord;
    FHostCapabilities: TKRCapabilities;
    FWantMouse, FWantKeyboard: Boolean;
    FScreenReceiver: TKorgScreenReceiver;
    FSender: TKorgInputSender;
    FScreenWorker: TKRWorker;
    FInputWorker: TKRWorker;
    FConnectDeadline: QWord;
    FReconnectDeadline: QWord;
    FLastConnectAttempt: QWord;
    FReconnecting: Boolean;
    FReconnectCount: Integer;
    FScreenBytes: QWord;
    FFramesCompleted: QWord;
    FKeyFrameRequests: QWord;
    FCursor: TKRCursorUpdate;
    FMonitors: TKRMonitorArray;
    FRemotePaused: Boolean;
    FUserClosed: Boolean;
    FScreenScale: Integer;       // reduction applied by the host (100 = none)
    FChat: TKRChatLog;
    { True between Accept and the end of the link: before it the host has
      no input queue and treats input data as a protocol violation }
    FMediaReady: Boolean;
    { 0.13.0 }
    FFiles: TKRFileClient;
    FFileWorker: TKRWorker;
    FShortcuts: TKRShortcutList;
    FShortcutOutcome: TKRShortcutMsg;
    FShortcutSerial: QWord;
    procedure FileItem(const AItem: TKRWorkItem);
    procedure FileTick;
    procedure StartWorkers;
    procedure StartMedia;
    procedure ScreenItem(const AItem: TKRWorkItem);
    procedure InputItem(const AItem: TKRWorkItem);
    procedure InputTick;
    procedure SenderPacket(Sender: TObject; const Data: TBytes);
    procedure ReceiverFrame(Sender: TObject; AFrameID: TKSFrameID; AKind: TKSFrameKind);
    procedure ReceiverSyncLost(Sender: TObject);
    procedure ReceiverMonitors(Sender: TObject);
    procedure SendInputMask;
    procedure UpdateSenderEnabled;
  protected
    function QueueFor(AChannel: Word): TKRWorker; override;
    procedure LinkLostImmediate; override;
    procedure HandleCommand(const AItem: TKRWorkItem); override;
    procedure HandshakeCompleted; override;
    procedure HandleControlMessage(AType: Byte; const APlain: TBytes); override;
    procedure HandleLinkLost(const AReason: string); override;
    procedure SessionTick(ANow: QWord); override;
    procedure StartLinkOnControl; override;
    procedure StopMedia; override;
    procedure UpdateStats(ANow: QWord); override;
  public
    constructor Create(AOwner: TKRSessionOwner; const ATarget: string; AMode: TKRSessionMode;
      ARequested: TKRPermissions; const AAccessPassword: string = '');
    destructor Destroy; override;
    function IsHost: Boolean; override;
    { Manager: starts the first connection attempt (Disconnected -> Connecting). }
    procedure Begin_;
    { Thread-safe UI requests. }
    procedure SetInputEnabled(AMouse, AKeyboard: Boolean);
    procedure SelectMonitors(const AIds: array of LongWord);
    procedure SetQuality(AProfile: TKRQualityProfile; AMaxFps: Integer);
    procedure RequestKeyFrame;
    procedure PauseControl;
    procedure ResumeControl;
    { Thread-safe access for the viewer (nil before the first Accept). }
    function ScreenReceiver: TKorgScreenReceiver;
    function InputSender: TKorgInputSender;
    function Cursor: TKRCursorUpdate;
    function Monitors: TKRMonitorArray;
    function InputEnabled(out AMouse, AKeyboard: Boolean): Boolean;
    { 0.12.0: reduction of the image applied by the host, in % (100 = none) }
    function ScreenScale: Integer;
    { 0.12.0: chat with the people of the remote computer }
    function SendChatText(const AText: string): Boolean;
    function ChatAvailable: Boolean;
    { 0.13.0: copies of files in both directions. The object lives as long as
      the session; FilesAvailable tells if they can be used now. }
    function FilesAvailable: Boolean;
    property Files: TKRFileClient read FFiles;
    { 0.13.0: key combinations the remote computer accepts (empty: none, or
      a version before 0.13) }
    function ShortcutsAvailable: TKRShortcutList;
    function SendShortcut(AShortcut: TKRShortcut): Boolean;
    { Last answer; the result grows with each one. }
    function ShortcutOutcome(out AOutcome: TKRShortcutMsg): QWord;
    property Chat: TKRChatLog read FChat;
    property Target: string read FTarget;
    property HostCapabilities: TKRCapabilities read FHostCapabilities;
    property ReconnectCount: Integer read FReconnectCount;
  end;

function KRNowUs: QWord;

implementation

const
  CONTROL_TICK_MS = 50;
  HEARTBEAT_INTERVAL_MS = 1000;
  STATS_INTERVAL_MS = 1000;
  CLIENT_CONNECT_TIMEOUT_MS = 30000;
  RECONNECT_ATTEMPT_MS = 3000;
  DISCONNECT_WAIT_MS = 1500;
  PUMP_ACK_TIMEOUT_MS = 3000;
  PUMP_INITIAL_WINDOW = 2 * 1024 * 1024;
  QUEUE_MAX_ITEMS = 4096;
  CONTROL_QUEUE_BYTES = 16 * 1024 * 1024;
  SCREEN_QUEUE_BYTES = 64 * 1024 * 1024;
  INPUT_QUEUE_BYTES = 4 * 1024 * 1024;
  FILE_QUEUE_BYTES = 16 * 1024 * 1024;  // four times the largest window of a copy
  CHAT_MAX_LINES = 500;
  CHAT_MAX_PER_SECOND = 5;      // host: lines accepted from one operator

{ TKRChatLog }

constructor TKRChatLog.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TKRChatLog.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

procedure TKRChatLog.Add(const AFrom, AText: string; AMine: Boolean);
var
  L: TKRChatLine;
begin
  L.At := Now;
  L.From := AFrom;
  L.Text := AText;
  L.Mine := AMine;
  FLock.Enter;
  try
    Inc(FSerial);
    L.Serial := FSerial;
    if FCount = CHAT_MAX_LINES then
    begin
      FLines := Copy(FLines, 1, FCount - 1);   // the oldest line goes
      Dec(FCount);
    end;
    if Length(FLines) <= FCount then SetLength(FLines, FCount + 16);
    FLines[FCount] := L;
    Inc(FCount);
  finally
    FLock.Leave;
  end;
end;

function TKRChatLog.Since(ASerial: QWord): TKRChatLines;
var
  I, N: Integer;
begin
  Result := nil;
  FLock.Enter;
  try
    N := 0;
    for I := 0 to FCount - 1 do
      if FLines[I].Serial > ASerial then
      begin
        SetLength(Result, N + 1);
        Result[N] := FLines[I];
        Inc(N);
      end;
  finally
    FLock.Leave;
  end;
end;

function TKRChatLog.LastSerial: QWord;
begin
  FLock.Enter;
  try
    Result := FSerial;
  finally
    FLock.Leave;
  end;
end;

{ TKRSessionOwner }

function TKRSessionOwner.OwnerScreenScale: Integer;
begin
  Result := 100;
end;

function TKRSessionOwner.OwnerShortcuts: TKRShortcuts;
begin
  Result := KR_ALL_SHORTCUTS;
end;

procedure TKRSessionOwner.OwnerChat(ASession: TKRHostSession; const AFrom, AText: string);
begin
end;

function KRNowUs: QWord;
begin
  Result := GetTickCount64 * 1000;
end;

function PermsToKI(P: TKRPermissions): TKIPermissions;
begin
  Result := [];
  if krpControlMouse in P then
    Result := Result + [kpMouseMove, kpMouseButtons, kpMouseWheel];
  if krpControlKeyboard in P then
    Result := Result + [kpKeyboard, kpText, kpSystemKeys];
end;

function MaskToPerms(AMask: Byte): TKRPermissions;
begin
  Result := [];
  if (AMask and KR_INPUT_MASK_MOUSE) <> 0 then Include(Result, krpControlMouse);
  if (AMask and KR_INPUT_MASK_KEYBOARD) <> 0 then Include(Result, krpControlKeyboard);
end;

function U32Bytes(V: LongWord): TBytes;
begin
  Result := nil;
  SetLength(Result, 4);
  Move(V, Result[0], 4);
end;

function BytesU32(const B: TBytes): LongWord;
begin
  Result := 0;
  if Length(B) >= 4 then Move(B[0], Result, 4);
end;

function TextBytes(const S: string): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then Move(S[1], Result[0], Length(S));
end;

function BytesText(const B: TBytes; AOffset: Integer): string;
begin
  Result := '';
  if Length(B) > AOffset then
  begin
    SetLength(Result, Length(B) - AOffset);
    Move(B[AOffset], Result[1], Length(B) - AOffset);
  end;
end;

{ ===================================================================== }
{ TKRSession                                                            }
{ ===================================================================== }

constructor TKRSession.Create(AOwner: TKRSessionOwner; const APeerNetId: string);
var
  I: Integer;
begin
  inherited Create;
  FOwner := AOwner;
  FPeerNetId := APeerNetId;
  FLock := TCriticalSection.Create;
  for I := 0 to High(FSendLocks) do
    FSendLocks[I] := TCriticalSection.Create;
  FState := kssDisconnected;
  FStateTick := GetTickCount64;
  FRttMs := -1;
  FCloseReason := kcrNone;
  FControl := TKRWorker.Create('control', @ControlItem, @ControlTick, CONTROL_TICK_MS,
    QUEUE_MAX_ITEMS, CONTROL_QUEUE_BYTES, @WorkerError);
end;

destructor TKRSession.Destroy;
var
  I: Integer;
begin
  // the manager frees sessions only after Closed, never from the control thread
  if Assigned(FControl) then
  begin
    FControl.StopAndWait;
    FreeAndNil(FControl);
  end;
  StopMedia; // no-op when already stopped
  FreeAndNil(FHandshake);
  if Assigned(FLink) then
  begin
    FLink.Detach;
    FOwner.OwnerRetireLink(FLink);
    FLink := nil;
  end;
  for I := 0 to High(FSendLocks) do
    FreeAndNil(FSendLocks[I]);
  FLock.Free;
  inherited Destroy;
end;

procedure TKRSession.Log(const AMessage: string);
begin
  FOwner.OwnerLog(Self, AMessage);
end;

function TKRSession.StateNow: TKRSessionState;
begin
  FLock.Enter;
  try
    Result := FState;
  finally
    FLock.Leave;
  end;
end;

function TKRSession.SetState(ANew: TKRSessionState): Boolean;
var
  Old: TKRSessionState;
begin
  FLock.Enter;
  try
    Old := FState;
    Result := KRIsValidTransition(Old, ANew);
    if Result then
    begin
      FState := ANew;
      FStateTick := GetTickCount64;
    end;
  finally
    FLock.Leave;
  end;
  if Result then
    FOwner.OwnerStateChanged(Self, Old, ANew)
  else
    Log(Format('invalid state transition %s -> %s ignored',
      [KRSessionStateName(Old), KRSessionStateName(ANew)]));
end;

function TKRSession.SessionIdText: string;
begin
  if KRIsNullSessionId(FSessionId) then
    Result := ''
  else
    Result := KRSessionIdToString(FSessionId);
end;

procedure TKRSession.Audit(AEvent: TKRAuditEvent; const AReason: string; const ADetail: string);
begin
  FOwner.OwnerAudit.Add(AEvent, SessionIdText, FPeer.Id, FPeer.DisplayName, FGranted, AReason, ADetail);
end;

function TKRSession.PeerProductText: string;
begin
  if FPeerProduct = '' then Result := 'peer software: unknown'
  else Result := 'peer software: ' + FPeerProduct;
end;

function TKRSession.IsFinished: Boolean;
begin
  FLock.Enter;
  try
    Result := FFinishedNotified;
  finally
    FLock.Leave;
  end;
end;

procedure TKRSession.WorkerError(const AMessage: string);
begin
  Log('error: ' + AMessage);
end;

{ --- network side --- }

procedure TKRSession.AttachLink(ALink: TKRLink);
var
  Old: TKRLink;
begin
  FLock.Enter;
  try
    Old := FLink;
    FLink := ALink;
  finally
    FLock.Leave;
  end;
  if Assigned(Old) then
  begin
    Old.Detach;
    Old.Close;
    FOwner.OwnerRetireLink(Old);
  end;
  ALink.Attach(@LinkData, @LinkClosed);
  FControl.PushForce(KR_CMD_START, nil);
end;

function TKRSession.QueueFor(AChannel: Word): TKRWorker;
begin
  if (AChannel = KR_CHANNEL_CONTROL) or (AChannel = KR_CHANNEL_TELEMETRY) then
    Result := FControl
  else
    Result := nil;
end;

procedure TKRSession.LinkData(Sender: TObject; AChannel: Word; const AData: TBytes);
var
  Q: TKRWorker;
  Current, Ok: Boolean;
begin
  FLock.Enter;
  try
    Current := Sender = FLink;
    if not Current then Exit; // a previous link of a reconnected session
    if not FHandshakeDone and (AChannel <> KR_CHANNEL_CONTROL) then
      Q := nil
    else
      Q := QueueFor(AChannel);
    Ok := Assigned(Q) and Q.Push(AChannel, AData);
  finally
    FLock.Leave;
  end;
  if not Ok and KRIsReliableChannel(AChannel) then
  begin
    if Assigned(Q) then
      FailSession(kcrProtocolError, Format('receive queue full on channel %d', [AChannel]))
    else
      FailSession(kcrProtocolError, Format('unexpected data on channel %d', [AChannel]));
  end;
end;

procedure TKRSession.LinkClosed(Sender: TObject; const AReason: string);
var
  Current: Boolean;
begin
  FLock.Enter;
  try
    Current := Sender = FLink;
  finally
    FLock.Leave;
  end;
  if not Current then Exit;
  LinkLostImmediate; // step 1-2 of §11: stop input at once, on this very thread
  FControl.PushForce(KR_CMD_LINK_LOST, TextBytes(AReason));
end;

procedure TKRSession.LinkLostImmediate;
begin
end;

procedure TKRSession.PostCommand(ACommand: Word; const AData: TBytes);
begin
  if Assigned(FControl) then
    FControl.PushForce(ACommand, AData);
end;

procedure TKRSession.FailSession(AReason: TKRCloseReason; const ADetail: string);
var
  B: TBytes;
begin
  B := nil;
  SetLength(B, 2);
  B[0] := Ord(AReason);
  B[1] := 0; // no Disconnect: the peer is misbehaving or unreachable
  PostCommand(KR_CMD_CLOSE, B + TextBytes(ADetail));
end;

procedure TKRSession.Close(AReason: TKRCloseReason; const ADetail: string; ANotifyPeer: Boolean);
var
  B: TBytes;
begin
  B := nil;
  SetLength(B, 2);
  B[0] := Ord(AReason);
  if ANotifyPeer then B[1] := 1 else B[1] := 0;
  PostCommand(KR_CMD_CLOSE, B + TextBytes(ADetail));
end;

{ --- sending --- }

function TKRSession.SendRaw(const ARaw: TBytes): Boolean;
var
  L: TKRLink;
begin
  FLock.Enter;
  try
    L := FLink;
  finally
    FLock.Leave;
  end;
  Result := Assigned(L) and L.Send(KR_CHANNEL_CONTROL, ARaw);
end;

function TKRSession.SendLockOf(AChannel: Word): TCriticalSection;
begin
  if AChannel < High(FSendLocks) then
    Result := FSendLocks[AChannel]
  else
    Result := FSendLocks[High(FSendLocks)];
end;

function TKRSession.SealAndSend(L: TKRLink; const P: IKRRecordProtection; AChannel: Word;
  const APlain: TBytes; AWaitMs: Integer): Boolean;
var
  SL: TCriticalSection;
  Rec: TBytes;
  Deadline: QWord;
  Lost: Boolean;
begin
  Result := False;
  if not Assigned(L) or not Assigned(P) then Exit;
  Lost := False;
  SL := SendLockOf(AChannel);
  SL.Enter;
  try
    Rec := P.Seal(AChannel, APlain);
    if AWaitMs >= 0 then
      Exit(L.SendAndWait(AChannel, Rec, AWaitMs));
    Result := L.Send(AChannel, Rec);
    if Result or not KRIsReliableChannel(AChannel) then Exit;
    // reliable record refused (network queue full): its number is taken,
    // so it must go out, or the session cannot continue
    Deadline := GetTickCount64 + SEND_RETRY_MS;
    while not Result and L.Connected and (GetTickCount64 < Deadline) do
    begin
      Sleep(5);
      Result := L.Send(AChannel, Rec);
    end;
    Lost := not Result and L.Connected;
  finally
    SL.Leave;
  end;
  if Lost then
    FailSession(kcrNetworkLost, Format('send queue full on channel %d', [AChannel]));
end;

function TKRSession.SendPlain(AChannel: Word; const APlain: TBytes): Boolean;
var
  L: TKRLink;
  P: IKRRecordProtection;
begin
  FLock.Enter;
  try
    L := FLink;
    P := FProtection;
  finally
    FLock.Leave;
  end;
  Result := SealAndSend(L, P, AChannel, APlain);
end;

function TKRSession.SendChat(const AFrom, AText: string): Boolean;
var
  M: TKRChatMsg;
begin
  Result := (StateNow in [kssConnected, kssActive, kssPaused]) and (KRCleanChatText(AText) <> '');
  if not Result then Exit;
  M.From := AFrom;
  M.Text := AText;
  PostCommand(KR_CMD_SEND_CONTROL, KREncodeChat(M));
end;

function TKRSession.MaxPlainMessage: Integer;
var
  L: TKRLink;
  P: IKRRecordProtection;
begin
  FLock.Enter;
  try
    L := FLink;
    P := FProtection;
  finally
    FLock.Leave;
  end;
  if Assigned(L) then Result := L.MaxRawMessage else Result := 60 * 1024;
  if Assigned(P) then Dec(Result, P.Overhead);
end;

function TKRSession.SendFileMessage(const AMsg: TBytes): Boolean;
begin
  Result := SendPlain(KR_CHANNEL_FILE, AMsg);
end;

function TKRSession.OpenFileRecord(const AItem: TKRWorkItem): TBytes;
var
  P: IKRRecordProtection;
begin
  Result := nil;
  FLock.Enter;
  try
    P := FProtection;
  finally
    FLock.Leave;
  end;
  if not Assigned(P) then Exit;
  if not P.Open(AItem.Channel, AItem.Data, Result) then
  begin
    Result := nil;
    FailSession(kcrSecurityError, 'invalid file record');
  end;
end;

{ --- control thread --- }

procedure TKRSession.ControlItem(const AItem: TKRWorkItem);
var
  Plain: TBytes;
  T: Byte;
  P: IKRRecordProtection;
begin
  if AItem.Channel >= $FF00 then
  begin
    HandleCommand(AItem);
    Exit;
  end;
  if StateNow in [kssClosing, kssClosed] then Exit;
  if not FHandshakeDone then
  begin
    HandleHandshakeMessage(AItem.Data);
    Exit;
  end;
  FLock.Enter;
  try
    P := FProtection;
  finally
    FLock.Leave;
  end;
  if not P.Open(AItem.Channel, AItem.Data, Plain) then
  begin
    if KRIsReliableChannel(AItem.Channel) then
    begin
      Audit(kaeSecurityError, 'record rejected', Format('channel %d', [AItem.Channel]));
      DoClose(kcrSecurityError, 'invalid record', False);
    end;
    Exit;
  end;
  if not KRPeekMessageType(Plain, T) then
  begin
    DoClose(kcrProtocolError, 'malformed message', False);
    Exit;
  end;
  if AItem.Channel = KR_CHANNEL_TELEMETRY then
  begin
    if T = KR_MSG_STATS then
      KRDecodeStats(Plain, FRemoteStats);
    Exit;
  end;
  HandleControlMessage(T, Plain);
end;

procedure TKRSession.HandleHandshakeMessage(const ARaw: TBytes);
var
  St: TKRHandshakeStatus;
begin
  if not Assigned(FHandshake) then Exit;
  St := FHandshake.Feed(ARaw);
  case St of
    khsDone:
      begin
        FLock.Enter;
        try
          FPeer := FHandshake.Peer;
          FPeerProduct := FHandshake.PeerProduct;
          FProtection := FHandshake.Protection;
          FHandshakeDone := True;
        finally
          FLock.Leave;
        end;
        if not FProtection.IsSecure then
          Audit(kaeInsecureMode, '', FProtection.Description);
        HandshakeCompleted;
      end;
    khsFailed:
      HandshakeFailed;
  end;
end;

procedure TKRSession.HandshakeFailed;
begin
  Audit(kaeAuthenticationFailed, KRCloseReasonText(FHandshake.FailReason), FHandshake.FailDetail);
  DoClose(FHandshake.FailReason, FHandshake.FailDetail, False);
end;

procedure TKRSession.HandleCommand(const AItem: TKRWorkItem);
begin
  case AItem.Channel of
    KR_CMD_START:
      if not (StateNow in [kssClosing, kssClosed]) then
        StartLinkOnControl;
    KR_CMD_LINK_LOST:
      if not (StateNow in [kssClosing, kssClosed]) then
        HandleLinkLost(BytesText(AItem.Data, 0));
    KR_CMD_CLOSE:
      if Length(AItem.Data) >= 2 then
        DoClose(TKRCloseReason(AItem.Data[0]), BytesText(AItem.Data, 2), AItem.Data[1] = 1);
    KR_CMD_SEND_CONTROL:
      SendPlain(KR_CHANNEL_CONTROL, AItem.Data);
  end;
end;

procedure TKRSession.StartLinkOnControl;
begin
end;

procedure TKRSession.HandleControlMessage(AType: Byte; const APlain: TBytes);
var
  HB: TKRHeartbeat;
  DC: TKRDisconnect;
  Now: QWord;
begin
  case AType of
    KR_MSG_HEARTBEAT:
      if KRDecodeHeartbeat(APlain, HB) then
      begin
        Now := KRNowUs;
        if HB.EchoTimeUs = 0 then
        begin
          // a request: answer at once, echoing its time (RTT on the other side)
          FPeerHeartbeatTime := HB.SendTimeUs;
          HB.EchoTimeUs := HB.SendTimeUs;
          HB.SendTimeUs := Now;
          SendPlain(KR_CHANNEL_CONTROL, KREncodeHeartbeat(HB));
        end
        else if HB.EchoTimeUs <= Now then
        begin
          // the answer to one of our requests
          FLock.Enter;
          try
            FRttMs := (Now - HB.EchoTimeUs) div 1000;
          finally
            FLock.Leave;
          end;
        end;
      end;
    KR_MSG_DISCONNECT:
      if KRDecodeDisconnect(APlain, DC) then
      begin
        if DC.Reason in [kcrNone, kcrLocalClose] then DC.Reason := kcrRemoteClose;
        DoClose(DC.Reason, DC.Detail, False);
      end;
    KR_MSG_ERROR: ; // informative
  end;
end;

procedure TKRSession.HandleLinkLost(const AReason: string);
begin
  Audit(kaeNetworkError, KRCloseReasonText(kcrNetworkLost), AReason);
  DoClose(kcrNetworkLost, AReason, False);
end;

procedure TKRSession.SessionTick(ANow: QWord);
begin
end;

procedure TKRSession.ControlTick;
var
  Now: QWord;
  HB: TKRHeartbeat;
  S: TKRSessionState;
  St: TKRStats;
begin
  Now := GetTickCount64;
  S := StateNow;
  if S in [kssClosed] then Exit;
  if not FHandshakeDone and (FHandshakeDeadline <> 0) and (Now > FHandshakeDeadline) and
     (S = kssAuthenticating) then
  begin
    Audit(kaeAuthenticationFailed, KRCloseReasonText(kcrTimeout), 'handshake timeout');
    DoClose(kcrTimeout, 'handshake timeout', False);
    Exit;
  end;
  if not FHandshakeDone and Assigned(FHandshake) and (S = kssAuthenticating) then
    FHandshake.Tick(Now);
  if FHandshakeDone and KRStateHasLink(S) then
  begin
    if Now - FLastHeartbeatSent >= HEARTBEAT_INTERVAL_MS then
    begin
      FLastHeartbeatSent := Now;
      HB.SendTimeUs := KRNowUs;
      HB.EchoTimeUs := 0; // request
      SendPlain(KR_CHANNEL_CONTROL, KREncodeHeartbeat(HB));
    end;
    if Now - FStatsTick >= STATS_INTERVAL_MS then
    begin
      UpdateStats(Now);
      FStatsTick := Now;
      St := Default(TKRStats);
      St.FpsX100 := Round(FPendingStats.FpsIn * 100 + FPendingStats.FpsOut * 100);
      if FPendingStats.RttMs > 0 then St.RttMs := FPendingStats.RttMs;
      St.KbpsIn := Round(FPendingStats.KbpsIn);
      St.KbpsOut := Round(FPendingStats.KbpsOut);
      St.FramesCompleted := LongWord(FPendingStats.FramesCompleted);
      St.Resyncs := LongWord(FPendingStats.KeyFrameRequests);
      St.InputEvents := LongWord(FPendingStats.InputEventsSent + FPendingStats.InputEventsApplied);
      St.QueueDepth := FPendingStats.ScreenBacklog;
      SendPlain(KR_CHANNEL_TELEMETRY, KREncodeStats(St));
    end;
  end;
  CheckPeerCertificate(Now);
  SessionTick(Now);
end;

procedure TKRSession.CheckPeerCertificate(ANow: QWord);
var
  R: TKRRevocationList;
begin
  // a certificate revoked or expired during the session ends it (§7.7)
  if not FHandshakeDone or not FPeer.Verified or (ANow - FLastCertCheck < 2000) then Exit;
  FLastCertCheck := ANow;
  if not (StateNow in [kssWaitingForApproval, kssConnected, kssActive, kssPaused]) then Exit;
  R := FOwner.OwnerRevocation;
  if Assigned(R) and R.IsRevoked(FPeer.CertSerial) then
  begin
    Audit(kaeSecurityError, KRCloseReasonText(kcrCertificateRevoked),
      Format('certificate %d revoked during the session', [FPeer.CertSerial]));
    DoClose(kcrCertificateRevoked, 'certificate revoked', True);
  end
  else if KRNowUnix > FPeer.CertNotAfter + KR_CERT_CLOCK_SKEW_SEC then
  begin
    Audit(kaeSecurityError, KRCloseReasonText(kcrCertificateExpired), 'certificate expired during the session');
    DoClose(kcrCertificateExpired, 'certificate expired', True);
  end;
end;

procedure TKRSession.UpdateStats(ANow: QWord);
var
  BIn, BOut, MIn, MOut, Fail: QWord;
  L: TKRLink;
  Dt: Double;
  S: TKRSessionStats;
begin
  FLock.Enter;
  try
    L := FLink;
    S := FStats;
  finally
    FLock.Leave;
  end;
  if Assigned(L) then
  begin
    L.GetCounters(BIn, BOut, MIn, MOut, Fail);
    S.Transport := L.Transport;
  end
  else
  begin
    BIn := FPrevBytesIn;
    BOut := FPrevBytesOut;
    MIn := S.MessagesIn;
    MOut := S.MessagesOut;
    Fail := S.SendFailures;
  end;
  if FStatsTick = 0 then Dt := 1 else Dt := (ANow - FStatsTick) / 1000;
  if Dt <= 0 then Dt := 1;
  if BIn >= FPrevBytesIn then S.KbpsIn := (BIn - FPrevBytesIn) * 8 / 1000 / Dt;
  if BOut >= FPrevBytesOut then S.KbpsOut := (BOut - FPrevBytesOut) * 8 / 1000 / Dt;
  FPrevBytesIn := BIn;
  FPrevBytesOut := BOut;
  S.BytesIn := BIn;
  S.BytesOut := BOut;
  S.MessagesIn := MIn;
  S.MessagesOut := MOut;
  S.SendFailures := Fail;
  S.Secure := Assigned(FProtection) and FProtection.IsSecure;
  FLock.Enter;
  try
    S.RttMs := FRttMs;
    FStats := S;
    FPendingStats := S;
  finally
    FLock.Leave;
  end;
end;

function TKRSession.GetStats: TKRSessionStats;
begin
  FLock.Enter;
  try
    Result := FStats;
    Result.RttMs := FRttMs;
  finally
    FLock.Leave;
  end;
end;

procedure TKRSession.StopMedia;
begin
end;

function TKRSession.HandshakeSend(const ARaw: TBytes): Boolean;
begin
  Result := SendRaw(ARaw);
end;

procedure TKRSession.SimulateNetworkLoss;
var
  L: TKRLink;
begin
  FLock.Enter;
  try
    L := FLink;
  finally
    FLock.Leave;
  end;
  if Assigned(L) then
    L.Close;
end;

procedure TKRSession.DoClose(AReason: TKRCloseReason; const ADetail: string; ANotifyPeer: Boolean);
var
  S: TKRSessionState;
  L: TKRLink;
  DC: TKRDisconnect;
  P: IKRRecordProtection;
begin
  S := StateNow;
  if S in [kssClosing, kssClosed] then Exit;
  FLock.Enter;
  try
    FCloseReason := AReason;
    FCloseDetail := ADetail;
  finally
    FLock.Leave;
  end;
  if AReason in [kcrSecurityError, kcrProtocolError] then
    SetState(kssError);
  if not SetState(kssClosing) then
  begin
    // Disconnected / Error paths: go straight on
    FLock.Enter;
    try
      FState := kssClosing;
    finally
      FLock.Leave;
    end;
  end;
  Log(Format('closing: %s %s', [KRCloseReasonText(AReason), ADetail]));

  // inputs first: nothing may stay pressed (§11), then the flows
  StopMedia;

  FLock.Enter;
  try
    L := FLink;
    FLink := nil;
    P := FProtection;
  finally
    FLock.Leave;
  end;
  if Assigned(L) then
  begin
    if ANotifyPeer and FHandshakeDone and Assigned(P) and L.Connected then
    begin
      DC.Reason := AReason;
      DC.Detail := ADetail;
      SealAndSend(L, P, KR_CHANNEL_CONTROL, KREncodeDisconnect(DC), DISCONNECT_WAIT_MS);
    end;
    L.Detach;
    L.Close;
    FOwner.OwnerRetireLink(L);
  end;

  FLock.Enter;
  try
    FClosedAt := Now;
    FState := kssClosed; // Closing -> Closed
  finally
    FLock.Leave;
  end;
  FOwner.OwnerStateChanged(Self, kssClosing, kssClosed);
  FOwner.OwnerAudit.Add(kaeSessionClosed, SessionIdText, FPeer.Id, FPeer.DisplayName, [],
    KRCloseReasonText(AReason), ADetail);
  FLock.Enter;
  try
    FFinishedNotified := True;
  finally
    FLock.Leave;
  end;
  FOwner.OwnerSessionFinished(Self);
end;

{ ===================================================================== }
{ TKRScreenPump                                                         }
{ ===================================================================== }

constructor TKRScreenPump.Create(ASession: TKRHostSession; AManager: TKorgScreenManager;
  AMaxFps: Integer; AAdaptive: Boolean);
begin
  FSession := ASession;
  FManager := AManager;
  FLock := TCriticalSection.Create;
  FAckEvent := TEvent.Create(nil, False, False, '');
  FWindowBytes := PUMP_INITIAL_WINDOW;
  FMaxFramesInFlight := 2;
  FRunning := True;
  FLastAckTick := GetTickCount64;
  if AMaxFps < 1 then AMaxFps := 1;
  FMaxFps := AMaxFps;
  FFps := AMaxFps;
  FAdaptive := AAdaptive;
  inherited Create(False);
end;

destructor TKRScreenPump.Destroy;
begin
  if not Finished then
  begin
    Terminate;
    FAckEvent.SetEvent;
    WaitFor;
  end;
  FAckEvent.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKRScreenPump.ResetWindowLocked;
begin
  FLastAckedFrame := FLastSentFrame;
  FBytesAcked := FBytesSent;
  FLastAckTick := GetTickCount64;
end;

procedure TKRScreenPump.AdaptLocked(ACongested: Boolean);
var
  Now: QWord;
  NewFps: Integer;
begin
  if not FAdaptive then Exit;
  Now := GetTickCount64;
  NewFps := FFps;
  if ACongested then
  begin
    FSmoothSince := 0;
    if FCongestedSince = 0 then FCongestedSince := Now;
    // congested for half a second: halve the frame rate (min 5)
    if Now - FCongestedSince >= 500 then
    begin
      NewFps := FFps div 2;
      if NewFps < 5 then NewFps := 5;
      FCongestedSince := Now;
    end;
  end
  else
  begin
    FCongestedSince := 0;
    if FSmoothSince = 0 then FSmoothSince := Now;
    // smooth for 3 s: +25 % (up to the maximum)
    if (Now - FSmoothSince >= 3000) and (FFps < FMaxFps) then
    begin
      NewFps := FFps + (FFps div 4) + 1;
      if NewFps > FMaxFps then NewFps := FMaxFps;
      FSmoothSince := Now;
    end;
  end;
  if NewFps <> FFps then
  begin
    FFps := NewFps;
    FManager.SetFrameRate(FFps);
  end;
end;

procedure TKRScreenPump.Ack(AFrameId, ABytesReceived: QWord);
begin
  FLock.Enter;
  try
    if AFrameId > FLastAckedFrame then FLastAckedFrame := AFrameId;
    if ABytesReceived > FBytesAcked then FBytesAcked := ABytesReceived;
    FLastAckTick := GetTickCount64;
  finally
    FLock.Leave;
  end;
  FAckEvent.SetEvent;
end;

procedure TKRScreenPump.KeyFrameRequested;
begin
  FLock.Enter;
  try
    ResetWindowLocked; // the receiver dropped what was in flight
  finally
    FLock.Leave;
  end;
  FManager.ForceFullFrame;
  FAckEvent.SetEvent;
end;

procedure TKRScreenPump.SetRunning(AValue: Boolean);
begin
  FLock.Enter;
  try
    FRunning := AValue;
    if AValue then ResetWindowLocked;
  finally
    FLock.Leave;
  end;
  if AValue then FManager.ForceFullFrame;
  FAckEvent.SetEvent;
end;

procedure TKRScreenPump.SetMaxFps(AValue: Integer; AAdaptive: Boolean);
begin
  if AValue < 1 then AValue := 1;
  FLock.Enter;
  try
    FMaxFps := AValue;
    FAdaptive := AAdaptive;
    if FFps > FMaxFps then FFps := FMaxFps;
    if not FAdaptive then FFps := FMaxFps;
    FManager.SetFrameRate(FFps);
  finally
    FLock.Leave;
  end;
end;

procedure TKRScreenPump.GetCounters(out AFramesSent, AStalls: QWord; out AInFlight, AFps: Integer);
begin
  FLock.Enter;
  try
    AFramesSent := FFramesSent;
    AStalls := FStalls;
    AInFlight := Integer(FLastSentFrame - FLastAckedFrame);
    AFps := FFps;
  finally
    FLock.Leave;
  end;
end;

procedure TKRScreenPump.Execute;
var
  P: TKSPacket;
  Blob: TBytes;
  CanSend, Running: Boolean;
  Waited: QWord;
  Sent: Boolean;
begin
  while not Terminated do
  begin
    FLock.Enter;
    try
      Running := FRunning;
      CanSend := Running and (FMidFrame or
        ((FLastSentFrame - FLastAckedFrame < FMaxFramesInFlight) and
         (FBytesSent - FBytesAcked < FWindowBytes)));
      if Running and not CanSend then
      begin
        Waited := GetTickCount64 - FLastAckTick;
        if Waited > PUMP_ACK_TIMEOUT_MS then
        begin
          // the acknowledgements stopped (lost sync on the other side, or a
          // stalled path): restart the window with a key frame
          Inc(FStalls);
          ResetWindowLocked;
          FManager.ForceFullFrame;
          CanSend := True;
        end;
      end;
      if Running then AdaptLocked(not CanSend);
    finally
      FLock.Leave;
    end;
    if not CanSend then
    begin
      FAckEvent.WaitFor(20);
      Continue;
    end;
    if not FManager.GetNextUpdate(P, 30) then Continue;
    try
      Blob := KREncodeLibraryBlob(P.Memory, P.Size);
      // one call only: SealAndSend offers the SAME record again while the
      // network queue is full. Calling SendPlain again would seal a new
      // record with the next number and leave a hole the client refuses
      // ("invalid record").
      Sent := FSession.SendPlain(KR_CHANNEL_SCREEN, Blob);
      if not Sent then
      begin
        if not Terminated then
          FSession.FailSession(kcrNetworkLost, 'screen data could not be sent');
        Break;
      end;
      FLock.Enter;
      try
        Inc(FBytesSent, P.Size);
        if P.Info.MessageType = kmtFrame then
          FMidFrame := P.Info.PartIndex + 1 < P.Info.PartCount;
        if (P.Info.MessageType = kmtFrame) and (P.Info.PartIndex = P.Info.PartCount - 1) then
        begin
          FLastSentFrame := P.Info.FrameID;
          Inc(FFramesSent);
        end;
      finally
        FLock.Leave;
      end;
    finally
      FManager.ReleasePacket(P);
    end;
  end;
end;

{ ===================================================================== }
{ TKRHostSession                                                        }
{ ===================================================================== }

function TKRHostSession.IsHost: Boolean;
begin
  Result := True;
end;

function TKRHostSession.HasControl: Boolean;
begin
  FLock.Enter;
  try
    Result := FHasControl;
  finally
    FLock.Leave;
  end;
end;

function TKRHostSession.LocalPaused: Boolean;
begin
  FLock.Enter;
  try
    Result := FLocalPaused;
  finally
    FLock.Leave;
  end;
end;

function TKRHostSession.InputReceiver: TKorgInputReceiver;
begin
  FLock.Enter;
  try
    Result := FReceiver;
  finally
    FLock.Leave;
  end;
end;

procedure TKRHostSession.Approve(APermissions: TKRPermissions);
begin
  PostCommand(KR_CMD_APPROVE, U32Bytes(KRPermissionsToBits(APermissions)));
end;

procedure TKRHostSession.Reject(const ADetail: string);
begin
  PostCommand(KR_CMD_REJECT, TextBytes(ADetail));
end;

procedure TKRHostSession.SetPermissions(APermissions: TKRPermissions; AReason: TKRCloseReason);
var
  B: TBytes;
begin
  B := U32Bytes(KRPermissionsToBits(APermissions));
  SetLength(B, 5);
  B[4] := Ord(AReason);
  PostCommand(KR_CMD_PERMISSIONS, B);
end;

procedure TKRHostSession.PauseControl;
begin
  PostCommand(KR_CMD_LOCAL_PAUSE, nil);
end;

procedure TKRHostSession.ResumeControl;
begin
  PostCommand(KR_CMD_LOCAL_RESUME, nil);
end;

procedure TKRHostSession.Interrupt;
begin
  FOwner.OwnerAudit.Add(kaeInterrupted, SessionIdText, FPeer.Id, FPeer.DisplayName, [], '',
    'interrupted by the local user');
  Close(kcrUserInterrupted, 'interrupted by the local user', True);
end;

procedure TKRHostSession.StartLinkOnControl;
var
  Cfg: TKRConfig;
begin
  Cfg := FOwner.OwnerConfig;
  FreeAndNil(FHandshake);
  FHandshake := FOwner.OwnerCreateHandshake(Self, khrHost);
  FHandshakeDeadline := GetTickCount64 + Cfg.HandshakeTimeoutMs;
  FOpenedAt := Now;
  if StateNow = kssDisconnected then SetState(kssConnecting);
  SetState(kssAuthenticating);
end;

procedure TKRHostSession.HandshakeFailed;
var
  RJ: TKRReject;
  L: TKRLink;
begin
  // tell the client why (in clear: no keys were agreed), then close
  RJ.Reason := FHandshake.FailReason;
  RJ.Detail := FHandshake.FailDetail;
  FLock.Enter;
  try
    L := FLink;
  finally
    FLock.Leave;
  end;
  if Assigned(L) then
  begin
    if Assigned(FHandshake.Protection) then
      // the client already switched to the session keys (refused after its
      // credential was read): encrypted, authenticated reason
      SealAndSend(L, FHandshake.Protection, KR_CHANNEL_CONTROL, KREncodeReject(RJ),
        DISCONNECT_WAIT_MS)
    else
      L.SendAndWait(KR_CHANNEL_CONTROL, KREncodeReject(RJ), DISCONNECT_WAIT_MS);
  end;
  inherited HandshakeFailed;
end;

procedure TKRHostSession.HandshakeCompleted;
var
  D: TKRAuthDecision;
  WA: TKRWaitingApproval;
  Verified: string;
begin
  FMode := FHandshake.Mode;
  if FPeer.Verified then Verified := 'verified' else Verified := 'NOT verified (development mode)';
  Audit(kaeAuthenticationSucceeded, '', 'operator identity ' + Verified);
  D := FOwner.OwnerAuthorize(Self, FPeer, FMode, FHandshake.RequestedPermissions,
    FHandshake.ResumeToken, FHandshake.AccessPassword);
  FHandshake.AccessPassword := '';
  if not D.Allowed then
  begin
    DoReject(D.Reason, D.Detail);
    Exit;
  end;
  FResumed := D.Resumed;
  if D.NeedApproval then
  begin
    FLock.Enter;
    try
      FGranted := D.Granted; // proposal; the local user may reduce it
    finally
      FLock.Leave;
    end;
    SetState(kssWaitingForApproval);
    FApprovalAsked := True;
    FApprovalDeadline := GetTickCount64 + QWord(FOwner.OwnerConfig.ApprovalTimeoutSec) * 1000;
    WA.TimeoutSec := FOwner.OwnerConfig.ApprovalTimeoutSec;
    SendPlain(KR_CHANNEL_CONTROL, KREncodeWaitingApproval(WA));
    Audit(kaeApprovalRequested);
    FOwner.OwnerApprovalRequest(Self);
  end
  else
    DoAccept(D.Granted);
end;

procedure TKRHostSession.DoReject(AReason: TKRCloseReason; const ADetail: string);
var
  RJ: TKRReject;
  L: TKRLink;
begin
  RJ.Reason := AReason;
  RJ.Detail := ADetail;
  FLock.Enter;
  try
    L := FLink;
  finally
    FLock.Leave;
  end;
  if Assigned(L) and Assigned(FProtection) then
    SealAndSend(L, FProtection, KR_CHANNEL_CONTROL, KREncodeReject(RJ), DISCONNECT_WAIT_MS);
  Audit(kaeRejected, KRCloseReasonText(AReason), ADetail);
  DoClose(AReason, ADetail, False);
end;

procedure TKRHostSession.DoAccept(AGranted: TKRPermissions);
var
  A: TKRAccept;
  C: TKRCapabilitiesMsg;
  Caps: TKRCapabilities;
begin
  if not (StateNow in [kssAuthenticating, kssWaitingForApproval]) then Exit;
  FLock.Enter;
  try
    FGranted := AGranted - [krpUnattended, krpManageConfig]; // not session rights
    FSessionId := KRNewSessionId;
  finally
    FLock.Leave;
  end;
  // the client starts sending input as soon as it reads Accept: the input
  // queue must exist before Accept leaves
  StartInput;
  StartFiles;
  FResumeToken := KRRandomBytes(KR_RESUME_TOKEN_SIZE);
  FOwner.OwnerStoreResume(Self, FResumeToken);
  Caps := [kcapScreen, kcapInput, kcapMultiMonitor, kcapCursor, kcapScreenScale, kcapChat,
    kcapFileTransfer, kcapShortcuts];
  A.SessionId := FSessionId;
  A.Granted := FGranted;
  A.HostCapabilities := Caps;
  A.ResumeToken := FResumeToken;
  A.ResumeWindowSec := FOwner.OwnerConfig.ReconnectWindowSec;
  SendPlain(KR_CHANNEL_CONTROL, KREncodeAccept(A));
  C := Default(TKRCapabilitiesMsg);
  C.Capabilities := Caps;
  if KSCodecAvailable(KS_CODEC_ZSTD) then
    C.ScreenCodecs := TBytes.Create(KS_CODEC_RAW, KS_CODEC_ZLIB, KS_CODEC_ZSTD, KS_CODEC_JPEG)
  else
    C.ScreenCodecs := TBytes.Create(KS_CODEC_RAW, KS_CODEC_ZLIB, KS_CODEC_JPEG);
  C.MaxFps := FOwner.OwnerConfig.MaxFps;
  SendPlain(KR_CHANNEL_CONTROL, KREncodeCapabilities(C));
  SetState(kssConnected);
  if FResumed then
    Audit(kaeReconnected)
  else if FApprovalAsked then
    Audit(kaeApproved)
  else
    Audit(kaeAuthorizedUnattended, '', 'no approval required by the policy');
  Audit(kaeSessionConnected, '', PeerProductText);
  if Assigned(FReceiver) then
    SendPlain(KR_CHANNEL_INPUT, KREncodeLibraryBlob(FReceiver.BuildMonitorConfigMessage));
  FScreenMaxFps := FOwner.OwnerConfig.MaxFps;
  if krpViewScreen in FGranted then
    StartScreen;
  SetState(kssActive);
end;

procedure TKRHostSession.StartInput;
var
  IB: TKIInjectBackend;
  R: TKorgInputReceiver;
  W: TKRWorker;
begin
  // input: a receiver per session, with its own backend instance
  IB := nil;
  R := nil;
  try
    IB := FOwner.OwnerCreateInjectBackend;
    R := TKorgInputReceiver.Create(IB, True);
    IB := nil;
    R.Initialize;
    R.Policy.Permissions := [];   // nothing until the client enables input
    ApplyBlockedShortcuts(R);
    R.OnPacket := @ReceiverPacket;
    // the channel is authenticated (handshake done): the KorgInput session
    // id of the first valid message is adopted, and replaced by the new one
    // after a reconnection (the sender starts a NewSession)
    R.AutoOpenSession := True;
  except
    on E: Exception do
    begin
      Log('input unavailable: ' + E.Message);
      IB.Free;
      FreeAndNil(R);
    end;
  end;
  if not Assigned(R) then Exit;
  W := TKRWorker.Create('input', @InputItem, @InputTick, 25, QUEUE_MAX_ITEMS,
    INPUT_QUEUE_BYTES, @WorkerError);
  FLock.Enter;
  try
    FReceiver := R;
    FInputWorker := W;
  finally
    FLock.Leave;
  end;
end;

procedure TKRHostSession.StartScreen;
var
  B: TKSCaptureBackend;
  O: TKSProcessorOptions;
  Max: Integer;
begin
  if Assigned(FScreenManager) then
  begin
    FPump.SetRunning(True);
    Exit;
  end;
  B := FOwner.OwnerCreateScreenBackend;
  FScreenManager := TKorgScreenManager.Create;
  try
    FScreenManager.Backpressure := kbpCoalesce;
    if Assigned(B) then
    begin
      if not FScreenManager.Initialize(B, True) then
        raise Exception.Create(FScreenManager.LastError);
    end
    else if not FScreenManager.Initialize('') then
      raise Exception.Create(FScreenManager.LastError);
    O := FScreenManager.GetOptions;
    Max := MaxPlainMessage - KR_MSG_HEADER_SIZE;
    if Max > 1024 * 1024 then Max := 1024 * 1024;
    if Max < 4096 then Max := 4096;
    O.MaxMessageSize := Max;
    if KSCodecAvailable(KS_CODEC_ZSTD) then
      O.Policy.DefaultCodec := KS_CODEC_ZSTD
    else
      O.Policy.DefaultCodec := KS_CODEC_ZLIB;
    FScreenManager.SetOptions(O);
    FScreenManager.SetFrameRate(FScreenMaxFps);
    if FScreenScale > 0 then
      FScreenManager.SetScalePercent(FScreenScale);
    FScreenManager.StartCapture;
  except
    on E: Exception do
    begin
      Log('screen capture unavailable: ' + E.Message);
      FreeAndNil(FScreenManager);
      Exit;
    end;
  end;
  FPump := TKRScreenPump.Create(Self, FScreenManager, FScreenMaxFps, True);
end;

procedure TKRHostSession.StopScreen;
begin
  if Assigned(FPump) then
  begin
    FPump.Terminate;
    FPump.WaitFor;
    FreeAndNil(FPump);
  end;
  if Assigned(FScreenManager) then
  begin
    FScreenManager.StopCapture;
    FreeAndNil(FScreenManager);
  end;
end;

{ --- files (0.13.0) --- }

procedure TKRHostSession.StartFiles;
var
  F: TKRFileServer;
  W: TKRWorker;
begin
  F := TKRFileServer.Create(@SendFileMessage, @MaxPlainMessage, @FileEvent);
  F.SetAllowed(krpFileTransfer in FGranted);
  FLock.Enter;
  try
    FFileServer := F;
  finally
    FLock.Leave;
  end;
  W := TKRWorker.Create('file', @FileItem, @FileTick, 100, QUEUE_MAX_ITEMS,
    FILE_QUEUE_BYTES, @WorkerError);
  FLock.Enter;
  try
    FFileWorker := W;
  finally
    FLock.Leave;
  end;
end;

procedure TKRHostSession.StopFiles;
var
  F: TKRFileServer;
  W: TKRWorker;
  Keep: Integer;
begin
  FLock.Enter;
  try
    W := FFileWorker;
    FFileWorker := nil;
  finally
    FLock.Leave;
  end;
  if Assigned(W) then
  begin
    W.StopAndWait;
    W.Free;
  end;
  // after a network loss the operator comes back and continues the copy
  Keep := 0;
  if FCloseReason = kcrNetworkLost then Keep := FOwner.OwnerConfig.ReconnectWindowSec + 10;
  FLock.Enter;
  try
    F := FFileServer;
    FFileServer := nil;
    if Assigned(F) then
    begin
      FFileTotals := F.Activity;
      FFileTotals.Active := False;
    end;
  finally
    FLock.Leave;
  end;
  if Assigned(F) then
  begin
    F.Stop(Keep);
    F.Free;
  end;
end;

procedure TKRHostSession.FileItem(const AItem: TKRWorkItem);
var
  Plain: TBytes;
begin
  Plain := OpenFileRecord(AItem);
  if Plain = nil then Exit;
  if not FFileServer.HandleMessage(Plain) then
    FailSession(kcrProtocolError, 'invalid file message');
end;

procedure TKRHostSession.FileTick;
begin
  if Assigned(FFileServer) then FFileServer.Tick;
end;

procedure TKRHostSession.FileEvent(AEvent: TKRFileEvent; const APath: string; ASize: Int64;
  AStatus: TKRFileStatus);
begin
  case AEvent of
    kfeReceived: Audit(kaeFileReceived, '', Format('%s (%d bytes)', [APath, ASize]));
    kfeSent:     Audit(kaeFileSent, '', Format('%s (%d bytes)', [APath, ASize]));
    kfeRefused:  Audit(kaeFileRefused, KRFileStatusName(AStatus), APath);
  end;
end;

function TKRHostSession.FileActivity: TKRFileActivity;
begin
  FLock.Enter;
  try
    if Assigned(FFileServer) then Result := FFileServer.Activity
    else Result := FFileTotals;
  finally
    FLock.Leave;
  end;
end;

{ --- key combinations (0.13.0) --- }

type
  TKRShortcutKeys = record
    Mods: array of LongWord;
    ModSet: TKIShortcutMods;
    Key: LongWord;
  end;

function ShortcutKeys(S: TKRShortcut): TKRShortcutKeys;

  function K(const AMods: array of LongWord; ASet: TKIShortcutMods; AKey: LongWord): TKRShortcutKeys;
  var
    I: Integer;
  begin
    Result := Default(TKRShortcutKeys);
    SetLength(Result.Mods, Length(AMods));
    for I := 0 to High(AMods) do Result.Mods[I] := AMods[I];
    Result.ModSet := ASet;
    Result.Key := AKey;
  end;

begin
  case S of
    kscCtrlAltDel:     Result := K([KIK_CONTROLLEFT, KIK_ALTLEFT], [ksmCtrl, ksmAlt], KIK_DELETE);
    kscCtrlShiftEsc:   Result := K([KIK_CONTROLLEFT, KIK_SHIFTLEFT], [ksmCtrl, ksmShift], KIK_ESCAPE);
    kscCtrlEsc:        Result := K([KIK_CONTROLLEFT], [ksmCtrl], KIK_ESCAPE);
    kscAltTab:         Result := K([KIK_ALTLEFT], [ksmAlt], KIK_TAB);
    kscAltF4:          Result := K([KIK_ALTLEFT], [ksmAlt], KIK_F4);
    kscAltF2:          Result := K([KIK_ALTLEFT], [ksmAlt], KIK_F2);
    kscWin:            Result := K([], [], KIK_METALEFT);
    kscWinD:           Result := K([KIK_METALEFT], [ksmMeta], KIK_D);
    kscWinE:           Result := K([KIK_METALEFT], [ksmMeta], KIK_E);
    kscWinR:           Result := K([KIK_METALEFT], [ksmMeta], KIK_R);
    kscWinL:           Result := K([KIK_METALEFT], [ksmMeta], KIK_L);
    kscWinTab:         Result := K([KIK_METALEFT], [ksmMeta], KIK_TAB);
    kscPrintScreen:    Result := K([], [], KIK_PRINTSCREEN);
    kscAltPrintScreen: Result := K([KIK_ALTLEFT], [ksmAlt], KIK_PRINTSCREEN);
  end;
end;

{ A combination the server disabled must not pass typed on the keyboard
  either. The Win key alone cannot be blocked: it is a modifier. }
procedure TKRHostSession.ApplyBlockedShortcuts(AReceiver: TKorgInputReceiver);
var
  S: TKRShortcut;
  K: TKRShortcutKeys;
  Enabled: TKRShortcuts;
begin
  Enabled := FOwner.OwnerShortcuts;
  AReceiver.Policy.ClearBlockedShortcuts;
  AReceiver.Policy.AddDefaultBlockedShortcuts;
  for S := Low(TKRShortcut) to High(TKRShortcut) do
    if not (S in Enabled) and (S <> kscWin) then
    begin
      K := ShortcutKeys(S);
      AReceiver.Policy.BlockShortcut(K.ModSet, K.Key);
    end;
end;

procedure TKRHostSession.SendShortcutList;
var
  M: TKRShortcutList;
begin
  if not (kcapShortcuts in FPeerCapabilities) then Exit;
  M.Enabled := FOwner.OwnerShortcuts;
  M.SecureDesktop := KRNeedsSecureAttention;
  SendPlain(KR_CHANNEL_CONTROL, KREncodeShortcutList(M));
end;

procedure TKRHostSession.RequestShortcuts;
begin
  PostCommand(KR_CMD_SHORTCUTS, nil);
end;

{ input worker: in order with what the operator types }
procedure TKRHostSession.RunShortcut(AShortcut: TKRShortcut);
var
  M: TKRShortcutMsg;
  K: TKRShortcutKeys;
  R: TKorgInputReceiver;
begin
  FLock.Enter;
  try
    R := FReceiver;
  finally
    FLock.Leave;
  end;
  M.Shortcut := AShortcut;
  if not (AShortcut in FOwner.OwnerShortcuts) then
    M.Outcome := ksrDisabled
  else if not Assigned(R) or not R.Policy.Has(kpKeyboard) then
    M.Outcome := ksrNotAllowed
  else if (AShortcut = kscCtrlAltDel) and KRNeedsSecureAttention then
  begin
    R.ReleaseAll;
    M.Outcome := KRPressSecureAttention;
  end
  else
  begin
    K := ShortcutKeys(AShortcut);
    if R.InjectShortcut(K.Mods, K.Key) then M.Outcome := ksrSent else M.Outcome := ksrFailed;
  end;
  if M.Outcome = ksrSent then
    Audit(kaeShortcut, '', KRShortcutName(AShortcut))
  else
    Audit(kaeShortcut, 'refused', KRShortcutName(AShortcut));
  SendPlain(KR_CHANNEL_CONTROL, KREncodeShortcutResult(M));
end;

procedure TKRHostSession.StopMedia;
var
  W: TKRWorker;
  R: TKorgInputReceiver;
begin
  FLock.Enter;
  try
    W := FInputWorker;
    FInputWorker := nil;
  finally
    FLock.Leave;
  end;
  // RELEASE_ALL_INPUTS before anything else
  FLock.Enter;
  try
    R := FReceiver;
    if Assigned(R) then
    begin
      R.ReleaseAll;
      R.CloseSession;
    end;
  finally
    FLock.Leave;
  end;
  if Assigned(W) then
  begin
    W.StopAndWait;
    W.Free;
  end;
  FreeAndNil(FCursorSource); // its thread (the input worker) has stopped
  StopScreen;
  StopFiles;
  FLock.Enter;
  try
    R := FReceiver;
    FReceiver := nil;
  finally
    FLock.Leave;
  end;
  R.Free; // destroying the receiver releases everything once more
  if FHasControl then
  begin
    FHasControl := False;
    FOwner.OwnerReleaseControl(Self);
  end;
end;

procedure TKRHostSession.LinkLostImmediate;
begin
  // network thread: release every key / button now, before anything else
  FLock.Enter;
  try
    if Assigned(FReceiver) then
    begin
      FReceiver.Policy.Permissions := [];
      FReceiver.ReleaseAll;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TKRHostSession.HandleLinkLost(const AReason: string);
begin
  Audit(kaeNetworkError, KRCloseReasonText(kcrNetworkLost), AReason);
  if (StateNow in [kssConnected, kssActive, kssPaused]) and (Length(FResumeToken) > 0) then
    FOwner.OwnerSessionLinkLost(Self, FResumeToken); // the token becomes usable for the window
  DoClose(kcrNetworkLost, AReason, False);
end;

function TKRHostSession.QueueFor(AChannel: Word): TKRWorker;
begin
  case AChannel of
    KR_CHANNEL_INPUT: Result := FInputWorker;
    KR_CHANNEL_FILE:  Result := FFileWorker;
  else
    Result := inherited QueueFor(AChannel);
  end;
end;

procedure TKRHostSession.ReceiverPacket(Sender: TObject; const Data: TBytes);
begin
  // MonitorConfig / Control (Pause, Resume) for the controlling side
  SendPlain(KR_CHANNEL_INPUT, KREncodeLibraryBlob(Data));
end;

procedure TKRHostSession.InputItem(const AItem: TKRWorkItem);
var
  Plain, Msg: TBytes;
  P: IKRRecordProtection;
  R: TKorgInputReceiver;
begin
  if AItem.Channel = KR_INPUT_SHORTCUT then
  begin
    if (Length(AItem.Data) = 1) and (AItem.Data[0] <= Ord(High(TKRShortcut))) then
      RunShortcut(TKRShortcut(AItem.Data[0]));
    Exit;
  end;
  FLock.Enter;
  try
    P := FProtection;
    R := FReceiver;
  finally
    FLock.Leave;
  end;
  if not Assigned(R) or not Assigned(P) then Exit;
  if not P.Open(AItem.Channel, AItem.Data, Plain) then
  begin
    FailSession(kcrSecurityError, 'invalid input record');
    Exit;
  end;
  if not KRDecodeLibraryBlob(Plain, Msg) then
  begin
    FailSession(kcrProtocolError, 'invalid input message');
    Exit;
  end;
  R.ProcessMessage(Msg); // never raises; rejections are counted by the receiver
end;

procedure TKRHostSession.InputTick;
var
  Now: QWord;
  R: TKorgInputReceiver;
  X, Y: Integer;
  C: TKRCursorUpdate;
  Shot: TKRCursorShot;
begin
  FLock.Enter;
  try
    R := FReceiver;
  finally
    FLock.Leave;
  end;
  if not Assigned(R) then Exit;
  Now := GetTickCount64;
  if Now - FLastReceiverTick >= 100 then
  begin
    FLastReceiverTick := Now;
    R.Tick; // stuck-key watchdog
  end;
  if Now - FLastMonitorRefresh >= 2000 then
  begin
    FLastMonitorRefresh := Now;
    R.RefreshMonitors; // emits a MonitorConfig through OnPacket when changed
  end;
  // cursor: shape from the native source (X11 XFixes), else position only
  if not FCursorTried then
  begin
    FCursorTried := True;
    try
      FCursorSource := FOwner.OwnerCreateCursorSource;
    except
      FCursorSource := nil;
    end;
  end;
  if Assigned(FCursorSource) and FCursorSource.Read(Shot, True) then
  begin
    if not FCursorSent or (Shot.X <> FCursorX) or (Shot.Y <> FCursorY) or
       (Shot.Serial <> FCursorSerial) then
    begin
      C := Default(TKRCursorUpdate);
      C.X := Shot.X;
      C.Y := Shot.Y;
      C.Visible := True;
      C.ShapeId := Shot.Serial;
      if ((Shot.Serial <> FCursorSerial) or not FCursorSent) and (Length(Shot.Pixels) > 0) then
      begin
        C.HasShape := True;
        C.HotX := Shot.HotX;
        C.HotY := Shot.HotY;
        C.Width := Shot.Width;
        C.Height := Shot.Height;
        C.Pixels := Shot.Pixels;
      end;
      FCursorX := Shot.X;
      FCursorY := Shot.Y;
      FCursorSerial := Shot.Serial;
      FCursorSent := True;
      SendPlain(KR_CHANNEL_CONTROL, KREncodeCursorUpdate(C));
    end;
  end
  else if Assigned(R.Backend) and R.Backend.GetCursorPos(X, Y) then
    if not FCursorSent or (X <> FCursorX) or (Y <> FCursorY) then
    begin
      FCursorX := X;
      FCursorY := Y;
      FCursorSent := True;
      C := Default(TKRCursorUpdate);
      C.X := X;
      C.Y := Y;
      C.Visible := True;
      SendPlain(KR_CHANNEL_CONTROL, KREncodeCursorUpdate(C));
    end;
end;

procedure TKRHostSession.ApplyInputPolicy(AReason: TKRCloseReason; ANotify: Boolean);
var
  Effective: TKRPermissions;
  WantControl, Had: Boolean;
  R: TKorgInputReceiver;
  PC: TKRPermissionsChanged;
begin
  Effective := FGranted * MaskToPerms(FInputMask);
  if FLocalPaused or FRemotePaused then
    Effective := Effective - [krpControlMouse, krpControlKeyboard];
  WantControl := Effective * [krpControlMouse, krpControlKeyboard] <> [];
  Had := FHasControl;
  if WantControl and not FHasControl then
  begin
    if FOwner.OwnerTryAcquireControl(Self) then
      FHasControl := True
    else
    begin
      Effective := Effective - [krpControlMouse, krpControlKeyboard];
      PC.Permissions := FGranted - [krpControlMouse, krpControlKeyboard];
      PC.Reason := kcrBusy;
      PC.Detail := 'another session is controlling this computer';
      SendPlain(KR_CHANNEL_CONTROL, KREncodePermissionsChanged(PC));
    end;
  end
  else if not WantControl and FHasControl and not (FLocalPaused or FRemotePaused) then
  begin
    FHasControl := False;
    FOwner.OwnerReleaseControl(Self);
  end;
  FLock.Enter;
  try
    R := FReceiver;
    if Assigned(R) then
    begin
      R.Policy.Permissions := PermsToKI(Effective);
      if not WantControl or (Effective * [krpControlMouse, krpControlKeyboard] = []) then
        R.ReleaseAll;
    end;
  finally
    FLock.Leave;
  end;
  if Assigned(R) and (WantControl and FHasControl) <> Had then
  begin
    if FHasControl then
      Audit(kaeControlEnabled, '', KRPermissionsToText(Effective))
    else
      Audit(kaeControlDisabled);
  end;
  if ANotify then
  begin
    PC.Permissions := FGranted;
    PC.Reason := AReason;
    PC.Detail := '';
    SendPlain(KR_CHANNEL_CONTROL, KREncodePermissionsChanged(PC));
  end;
end;

procedure TKRHostSession.SetLocalPause(APaused: Boolean);
var
  SC: TKRSessionControl;
begin
  if not (StateNow in [kssActive, kssPaused]) then Exit;
  FLock.Enter;
  try
    FLocalPaused := APaused;
    if Assigned(FReceiver) then
      if APaused then FReceiver.Pause else FReceiver.Resume;
  finally
    FLock.Leave;
  end;
  ApplyInputPolicy(kcrNone, False);
  if APaused then
  begin
    SetState(kssPaused);
    SC.Command := kccPause;
    Audit(kaePaused, '', 'paused by the local user');
  end
  else
  begin
    if not FRemotePaused then SetState(kssActive);
    SC.Command := kccResume;
    Audit(kaeResumed, '', 'resumed by the local user');
  end;
  SC.Arg := 0;
  SendPlain(KR_CHANNEL_CONTROL, KREncodeSessionControl(SC));
end;

procedure TKRHostSession.ApplyScreenScale(ASend: Boolean);
var
  P: Integer;
  M: TKRScreenScale;
begin
  if kcapScreenScale in FPeerCapabilities then
    P := FOwner.OwnerScreenScale
  else
    P := 100;  // older client: it would click in the wrong place
  if P < 10 then P := 10;
  if P > 100 then P := 100;
  if (P = FScreenScale) or ((FScreenScale = 0) and (P = 100) and not ASend) then Exit;
  FScreenScale := P;
  // the client learns the new scale before the first reduced frame
  M.Percent := P;
  if kcapScreenScale in FPeerCapabilities then
    SendPlain(KR_CHANNEL_CONTROL, KREncodeScreenScale(M));
  if Assigned(FScreenManager) then
    FScreenManager.SetScalePercent(P);
  Log(Format('screen transmitted at %d %%', [P]));
end;

procedure TKRHostSession.RequestScreenScale;
begin
  PostCommand(KR_CMD_SCREEN_SCALE, nil);
end;

procedure TKRHostSession.HandleCommand(const AItem: TKRWorkItem);
var
  P: TKRPermissions;
begin
  case AItem.Channel of
    KR_CMD_SCREEN_SCALE:
      if StateNow in [kssConnected, kssActive, kssPaused] then
        ApplyScreenScale(True);
    KR_CMD_SHORTCUTS:
      if StateNow in [kssConnected, kssActive, kssPaused] then
      begin
        if Assigned(FReceiver) then ApplyBlockedShortcuts(FReceiver);
        SendShortcutList;
      end;
    KR_CMD_APPROVE:
      if StateNow = kssWaitingForApproval then
      begin
        P := KRPermissionsFromBits(BytesU32(AItem.Data)) * FGranted;
        if P = [] then
          DoReject(kcrUserRejected, 'no permission granted')
        else
          DoAccept(P);
      end;
    KR_CMD_REJECT:
      if StateNow = kssWaitingForApproval then
        DoReject(kcrUserRejected, BytesText(AItem.Data, 0));
    KR_CMD_PERMISSIONS:
      if StateNow in [kssConnected, kssActive, kssPaused] then
      begin
        P := KRPermissionsFromBits(BytesU32(AItem.Data));
        FLock.Enter;
        try
          FGranted := FGranted * P;
        finally
          FLock.Leave;
        end;
        if Length(AItem.Data) >= 5 then
          ApplyInputPolicy(TKRCloseReason(AItem.Data[4]), True)
        else
          ApplyInputPolicy(kcrUserInterrupted, True);
        if not (krpViewScreen in FGranted) then StopScreen;
        if Assigned(FFileServer) then FFileServer.SetAllowed(krpFileTransfer in FGranted);
        Audit(kaePermissionsChanged);
      end;
    KR_CMD_LOCAL_PAUSE:
      SetLocalPause(True);
    KR_CMD_LOCAL_RESUME:
      SetLocalPause(False);
  else
    inherited HandleCommand(AItem);
  end;
end;

procedure TKRHostSession.ApplyQuality(const Q: TKRQualityRequest);
var
  O: TKSProcessorOptions;
  Fps: Integer;
begin
  if not Assigned(FScreenManager) then Exit;
  Fps := Q.MaxFps;
  if Fps > Integer(FOwner.OwnerConfig.MaxFps) then Fps := FOwner.OwnerConfig.MaxFps;
  O := FScreenManager.GetOptions;
  case TKRQualityProfile(Q.Profile) of
    kqpSpeed:
      begin
        O.Policy.PhotoCodec := KS_CODEC_JPEG; // lossy for photographic regions
        O.Policy.Quality := 60;
      end;
    kqpQuality:
      O.Policy.PhotoCodec := KS_CODEC_NONE;   // lossless everywhere
  else
    O.Policy.PhotoCodec := KS_CODEC_NONE;
  end;
  if (Q.PreferredCodec <> KR_CODEC_NONE) and KSCodecAvailable(Q.PreferredCodec) then
    O.Policy.DefaultCodec := Q.PreferredCodec;
  FScreenManager.SetOptions(O);
  FScreenMaxFps := Fps;
  if Assigned(FPump) then
    FPump.SetMaxFps(Fps, TKRQualityProfile(Q.Profile) <> kqpQuality);
end;

procedure TKRHostSession.HandleControlMessage(AType: Byte; const APlain: TBytes);
var
  SA: TKRScreenAck;
  MS: TKRMonitorSelect;
  QR: TKRQualityRequest;
  SC: TKRSessionControl;
  CP: TKRCapabilitiesMsg;
  Ids: array of TKSMonitorID;
  I: Integer;
  CH: TKRChatMsg;
  Now64: QWord;
  From: string;
  SK: TKRShortcut;
begin
  case AType of
    KR_MSG_SCREEN_ACK:
      if KRDecodeScreenAck(APlain, SA) and Assigned(FPump) then
        FPump.Ack(SA.FrameId, SA.BytesReceived);
    KR_MSG_KEYFRAME_REQUEST:
      if KRDecodeKeyFrameRequest(APlain) and Assigned(FPump) then
        FPump.KeyFrameRequested;
    KR_MSG_MONITOR_SELECT:
      if KRDecodeMonitorSelect(APlain, MS) and Assigned(FScreenManager) then
      begin
        Ids := nil;
        SetLength(Ids, Length(MS.MonitorIds));
        for I := 0 to High(Ids) do Ids[I] := MS.MonitorIds[I];
        FScreenManager.SetMonitors(Ids);
      end;
    KR_MSG_QUALITY_REQUEST:
      if KRDecodeQualityRequest(APlain, QR) then
        ApplyQuality(QR);
    KR_MSG_CAPABILITIES:
      if KRDecodeCapabilities(APlain, CP) then
      begin
        FPeerCapabilities := CP.Capabilities;
        // a client that converts the coordinates may receive a reduced image
        ApplyScreenScale(True);
        SendShortcutList;
      end;
    KR_MSG_SHORTCUT:
      if KRDecodeShortcut(APlain, SK) and Assigned(FInputWorker) then
        FInputWorker.Push(KR_INPUT_SHORTCUT, TBytes.Create(Ord(SK)));
    KR_MSG_CHAT:
      if KRDecodeChat(APlain, CH) then
      begin
        Now64 := GetTickCount64 div 1000;
        if Now64 <> FChatSecond then
        begin
          FChatSecond := Now64;
          FChatCount := 0;
        end;
        Inc(FChatCount);
        if FChatCount <= CHAT_MAX_PER_SECOND then
        begin
          // the name shown is the verified one of the certificate, not
          // the one the client wrote
          if FPeer.DisplayName <> '' then From := FPeer.DisplayName
          else if FPeer.Id <> '' then From := FPeer.Id
          else From := CH.From;
          FOwner.OwnerChat(Self, From, CH.Text);
        end;
      end;
    KR_MSG_SESSION_CONTROL:
      if KRDecodeSessionControl(APlain, SC) then
        case SC.Command of
          kccEnableInput, kccDisableInput:
            begin
              if SC.Command = kccEnableInput then
                FInputMask := SC.Arg and (KR_INPUT_MASK_MOUSE or KR_INPUT_MASK_KEYBOARD)
              else
                FInputMask := 0;
              ApplyInputPolicy(kcrNone, False);
            end;
          kccPause, kccResume:
            begin
              // the operator suspends / resumes his own control
              FRemotePaused := SC.Command = kccPause;
              ApplyInputPolicy(kcrNone, False);
              if FRemotePaused then SetState(kssPaused)
              else if not FLocalPaused then SetState(kssActive);
            end;
          kccStartScreen:
            if krpViewScreen in FGranted then StartScreen;
          kccStopScreen:
            if Assigned(FPump) then FPump.SetRunning(False);
        end;
  else
    inherited HandleControlMessage(AType, APlain);
  end;
end;

procedure TKRHostSession.SessionTick(ANow: QWord);
begin
  if (StateNow = kssWaitingForApproval) and (FApprovalDeadline <> 0) and (ANow > FApprovalDeadline) then
    DoReject(kcrApprovalTimeout, 'nobody answered the request');
end;

procedure TKRHostSession.UpdateStats(ANow: QWord);
var
  Frames, Stalls: QWord;
  InFlight, Fps: Integer;
  S: TKRSessionStats;
  St: TKSSourceStatistics;
  R: TKorgInputReceiver;
begin
  inherited UpdateStats(ANow);
  FLock.Enter;
  try
    S := FStats;
    R := FReceiver;
  finally
    FLock.Leave;
  end;
  if Assigned(FPump) then
  begin
    FPump.GetCounters(Frames, Stalls, InFlight, Fps);
    if Frames >= FPrevFrames then S.FpsOut := (Frames - FPrevFrames) * 1000.0 / STATS_INTERVAL_MS;
    FPrevFrames := Frames;
    S.FramesSent := Frames;
    S.FlowStalls := Stalls;
    S.ScreenBacklog := InFlight;
    S.CurrentFps := Fps;
    St := FScreenManager.GetStatistics;
    S.ModifiedTiles := St.ModifiedTiles;
  end;
  if Assigned(R) then
  begin
    S.InputEventsApplied := R.Statistics.Snapshot.EventsInjected;
    S.InputEventsRejected := R.Statistics.Snapshot.EventsRejected;
  end;
  FLock.Enter;
  try
    FStats := S;
    FPendingStats := S;
  finally
    FLock.Leave;
  end;
end;

{ ===================================================================== }
{ TKRClientSession                                                      }
{ ===================================================================== }

constructor TKRClientSession.Create(AOwner: TKRSessionOwner; const ATarget: string;
  AMode: TKRSessionMode; ARequested: TKRPermissions; const AAccessPassword: string);
begin
  inherited Create(AOwner, ATarget);
  FTarget := ATarget;
  FAccessPassword := AAccessPassword;
  FMode := AMode;
  FRequested := ARequested;
  FWantMouse := krpControlMouse in ARequested;
  FWantKeyboard := krpControlKeyboard in ARequested;
  FScreenReceiver := TKorgScreenReceiver.Create;
  FScreenReceiver.Initialize;
  FScreenReceiver.OnFrameCompleted := @ReceiverFrame;
  FScreenReceiver.OnSyncLost := @ReceiverSyncLost;
  FScreenReceiver.OnMonitorConfigChanged := @ReceiverMonitors;
  FSender := TKorgInputSender.Create;
  FSender.Enabled := False;
  FSender.OnPacket := @SenderPacket;
  FScreenScale := 100;
  FChat := TKRChatLog.Create;
  FFiles := TKRFileClient.Create(@SendFileMessage, @MaxPlainMessage);
end;

destructor TKRClientSession.Destroy;
begin
  inherited Destroy;
  FreeAndNil(FScreenReceiver);
  FreeAndNil(FSender);
  FreeAndNil(FChat);
  FreeAndNil(FFiles);
end;

{ --- files and key combinations (0.13.0) --- }

function TKRClientSession.FilesAvailable: Boolean;
begin
  Result := (kcapFileTransfer in FHostCapabilities) and (krpFileTransfer in FGranted) and
    (StateNow in [kssConnected, kssActive, kssPaused]);
end;

procedure TKRClientSession.FileItem(const AItem: TKRWorkItem);
var
  Plain: TBytes;
begin
  Plain := OpenFileRecord(AItem);
  if Plain = nil then Exit;
  if not FFiles.HandleMessage(Plain) then
    FailSession(kcrProtocolError, 'invalid file message');
end;

procedure TKRClientSession.FileTick;
begin
  // nothing before Accept, and never towards a version without files
  if not FMediaReady or not (kcapFileTransfer in FHostCapabilities) then Exit;
  FFiles.SetAllowed(krpFileTransfer in FGranted);
  FFiles.Tick;
end;

function TKRClientSession.ShortcutsAvailable: TKRShortcutList;
begin
  Result := Default(TKRShortcutList);
  if not (StateNow in [kssConnected, kssActive]) then Exit;
  FLock.Enter;
  try
    if krpControlKeyboard in FGranted then Result := FShortcuts;
  finally
    FLock.Leave;
  end;
end;

function TKRClientSession.SendShortcut(AShortcut: TKRShortcut): Boolean;
begin
  Result := AShortcut in ShortcutsAvailable.Enabled;
  if Result then PostCommand(KR_CMD_SEND_CONTROL, KREncodeShortcut(AShortcut));
end;

function TKRClientSession.ShortcutOutcome(out AOutcome: TKRShortcutMsg): QWord;
begin
  FLock.Enter;
  try
    AOutcome := FShortcutOutcome;
    Result := FShortcutSerial;
  finally
    FLock.Leave;
  end;
end;

function TKRClientSession.ScreenScale: Integer;
begin
  FLock.Enter;
  try
    Result := FScreenScale;
  finally
    FLock.Leave;
  end;
end;

function TKRClientSession.ChatAvailable: Boolean;
begin
  Result := (kcapChat in FHostCapabilities) and (StateNow in [kssConnected, kssActive, kssPaused]);
end;

function TKRClientSession.SendChatText(const AText: string): Boolean;
var
  Me: TKRIdentity;
  Name: string;
begin
  Me := FOwner.OwnerIdentity;
  if Me.DisplayName <> '' then Name := Me.DisplayName else Name := Me.Id;
  Result := SendChat(Name, AText);
  if Result then
    FChat.Add(Name, KRCleanChatText(AText), True);
end;

function TKRClientSession.IsHost: Boolean;
begin
  Result := False;
end;

procedure TKRClientSession.Begin_;
begin
  FOpenedAt := Now;
  FConnectDeadline := GetTickCount64 + CLIENT_CONNECT_TIMEOUT_MS;
  FLastConnectAttempt := GetTickCount64;
  SetState(kssConnecting);
  FOwner.OwnerAudit.Add(kaeConnectRequested, '', FTarget, '', FRequested, '', '');
  FOwner.OwnerRequestConnect(Self);
end;

function TKRClientSession.ScreenReceiver: TKorgScreenReceiver;
begin
  FLock.Enter;
  try
    Result := FScreenReceiver;
  finally
    FLock.Leave;
  end;
end;

function TKRClientSession.InputSender: TKorgInputSender;
begin
  FLock.Enter;
  try
    Result := FSender;
  finally
    FLock.Leave;
  end;
end;

function TKRClientSession.Cursor: TKRCursorUpdate;
begin
  FLock.Enter;
  try
    Result := FCursor;
  finally
    FLock.Leave;
  end;
end;

function TKRClientSession.Monitors: TKRMonitorArray;
begin
  FLock.Enter;
  try
    Result := Copy(FMonitors);
  finally
    FLock.Leave;
  end;
end;

function TKRClientSession.InputEnabled(out AMouse, AKeyboard: Boolean): Boolean;
begin
  FLock.Enter;
  try
    AMouse := FWantMouse and (krpControlMouse in FGranted);
    AKeyboard := FWantKeyboard and (krpControlKeyboard in FGranted);
    Result := (AMouse or AKeyboard) and not FRemotePaused;
  finally
    FLock.Leave;
  end;
end;

procedure TKRClientSession.SetInputEnabled(AMouse, AKeyboard: Boolean);
var
  B: TBytes;
begin
  B := nil;
  SetLength(B, 1);
  B[0] := 0;
  if AMouse then B[0] := B[0] or KR_INPUT_MASK_MOUSE;
  if AKeyboard then B[0] := B[0] or KR_INPUT_MASK_KEYBOARD;
  PostCommand(KR_CMD_INPUT_MASK, B);
end;

procedure TKRClientSession.SelectMonitors(const AIds: array of LongWord);
var
  M: TKRMonitorSelect;
  I: Integer;
begin
  M := Default(TKRMonitorSelect);
  SetLength(M.MonitorIds, Length(AIds));
  for I := 0 to High(AIds) do M.MonitorIds[I] := AIds[I];
  PostCommand(KR_CMD_SEND_CONTROL, KREncodeMonitorSelect(M));
end;

procedure TKRClientSession.SetQuality(AProfile: TKRQualityProfile; AMaxFps: Integer);
var
  Q: TKRQualityRequest;
begin
  if AMaxFps < 1 then AMaxFps := 1;
  if AMaxFps > 60 then AMaxFps := 60;
  Q.Profile := Ord(AProfile);
  Q.MaxFps := AMaxFps;
  Q.PreferredCodec := KR_CODEC_NONE;
  PostCommand(KR_CMD_SEND_CONTROL, KREncodeQualityRequest(Q));
end;

procedure TKRClientSession.RequestKeyFrame;
begin
  PostCommand(KR_CMD_SEND_CONTROL, KREncodeKeyFrameRequest);
end;

procedure TKRClientSession.PauseControl;
var
  SC: TKRSessionControl;
begin
  SC.Command := kccPause;
  SC.Arg := 0;
  PostCommand(KR_CMD_SEND_CONTROL, KREncodeSessionControl(SC));
  PostCommand(KR_CMD_LOCAL_PAUSE, nil);
end;

procedure TKRClientSession.ResumeControl;
var
  SC: TKRSessionControl;
begin
  SC.Command := kccResume;
  SC.Arg := 0;
  PostCommand(KR_CMD_SEND_CONTROL, KREncodeSessionControl(SC));
  PostCommand(KR_CMD_LOCAL_RESUME, nil);
end;

procedure TKRClientSession.StartLinkOnControl;
var
  Cfg: TKRConfig;
begin
  Cfg := FOwner.OwnerConfig;
  FLock.Enter;
  try
    FHandshakeDone := False;
    FProtection := nil;
    FMediaReady := False;
  finally
    FLock.Leave;
  end;
  FreeAndNil(FHandshake);
  FHandshake := FOwner.OwnerCreateHandshake(Self, khrClient);
  FHandshake.ExpectedPeerId := FTarget;
  FHandshake.Mode := FMode;
  FHandshake.RequestedPermissions := FRequested;
  FHandshake.ResumeToken := FResumeToken;
  FHandshake.AccessPassword := FAccessPassword;
  if StateNow = kssReconnecting then SetState(kssConnecting);
  StartWorkers;
  FScreenBytes := 0;
  SetState(kssAuthenticating);
  FHandshakeDeadline := GetTickCount64 + Cfg.HandshakeTimeoutMs;
  FHandshake.Start;
end;

procedure TKRClientSession.HandshakeCompleted;
begin
  // wait for Accept / WaitingApproval / Reject; the approval may take time
  FHandshakeDeadline := 0;
  FConnectDeadline := GetTickCount64 + QWord(FOwner.OwnerConfig.HandshakeTimeoutMs);
end;

procedure TKRClientSession.StartWorkers;
begin
  // created before the handshake: the host may send screen / input data
  // right after Accept, before this side has processed it
  FLock.Enter;
  try
    if not Assigned(FScreenWorker) then
      FScreenWorker := TKRWorker.Create('screen', @ScreenItem, nil, 100, QUEUE_MAX_ITEMS,
        SCREEN_QUEUE_BYTES, @WorkerError);
    if not Assigned(FInputWorker) then
      FInputWorker := TKRWorker.Create('input', @InputItem, @InputTick, 8, QUEUE_MAX_ITEMS,
        INPUT_QUEUE_BYTES, @WorkerError);
    if not Assigned(FFileWorker) then
      FFileWorker := TKRWorker.Create('file', @FileItem, @FileTick, 50, QUEUE_MAX_ITEMS,
        FILE_QUEUE_BYTES, @WorkerError);
  finally
    FLock.Leave;
  end;
end;

procedure TKRClientSession.StartMedia;
begin
  // before the file worker may tick: it does nothing until FMediaReady
  FFiles.LinkUp;
  FMediaReady := True;
  if FReconnectCount > 0 then
    FScreenReceiver.Reset; // reconnection: wait for the key frame of the new stream
  FSender.NewSession;      // new KorgInput session id: nothing from before stays active
  UpdateSenderEnabled;
  SendInputMask;
end;

procedure TKRClientSession.StopMedia;
var
  SW, IW, FW: TKRWorker;
begin
  FLock.Enter;
  try
    SW := FScreenWorker;
    IW := FInputWorker;
    FW := FFileWorker;
    FScreenWorker := nil;
    FInputWorker := nil;
    FFileWorker := nil;
    FShortcuts := Default(TKRShortcutList);
  finally
    FLock.Leave;
  end;
  if Assigned(FSender) then
  begin
    FSender.Enabled := False;
    if StateNow = kssClosing then
      FSender.EndSession; // releases on the remote side if the link is still up
  end;
  if Assigned(IW) then
  begin
    IW.StopAndWait;
    IW.Free;
  end;
  if Assigned(SW) then
  begin
    SW.StopAndWait;
    SW.Free;
  end;
  if Assigned(FW) then
  begin
    FW.StopAndWait;
    FW.Free;
    FFiles.LinkDown;
  end;
  if StateNow in [kssClosing, kssClosed] then FFiles.Abort;
  // FScreenReceiver / FSender stay alive for the UI until the session is freed
end;

procedure TKRClientSession.LinkLostImmediate;
begin
  // nothing typed from now on may be queued for later (§11 step 1)
  FLock.Enter;
  try
    FMediaReady := False;
    if Assigned(FSender) then FSender.Enabled := False;
  finally
    FLock.Leave;
  end;
end;

procedure TKRClientSession.HandleLinkLost(const AReason: string);
var
  W: LongWord;
begin
  W := FResumeWindowSec;
  if W > FOwner.OwnerConfig.ReconnectWindowSec then W := FOwner.OwnerConfig.ReconnectWindowSec;
  if (StateNow in [kssConnected, kssActive, kssPaused]) and (W > 0) and not FUserClosed and
     (Length(FResumeToken) > 0) then
  begin
    Audit(kaeReconnecting, KRCloseReasonText(kcrNetworkLost), AReason);
    StopMedia;
    if Assigned(FSender) then FSender.ReleaseAll; // local state only: the link is gone
    FLock.Enter;
    try
      if Assigned(FLink) then
      begin
        FLink.Detach;
        FOwner.OwnerRetireLink(FLink);
        FLink := nil;
      end;
      FHandshakeDone := False;
      FProtection := nil;
    finally
      FLock.Leave;
    end;
    SetState(kssReconnecting);
    FReconnecting := True;
    FReconnectDeadline := GetTickCount64 + QWord(W) * 1000;
    FLastConnectAttempt := 0; // try at once
  end
  else
    inherited HandleLinkLost(AReason);
end;

function TKRClientSession.QueueFor(AChannel: Word): TKRWorker;
begin
  case AChannel of
    KR_CHANNEL_SCREEN: Result := FScreenWorker;
    KR_CHANNEL_INPUT:  Result := FInputWorker;
    KR_CHANNEL_FILE:   Result := FFileWorker;
  else
    Result := inherited QueueFor(AChannel);
  end;
end;

procedure TKRClientSession.SenderPacket(Sender: TObject; const Data: TBytes);
begin
  // called with the sender lock held, from the UI / tick thread: only send.
  // Nothing before Accept (periodic StateSync included): the host has no
  // input queue yet.
  if FMediaReady then
    SendPlain(KR_CHANNEL_INPUT, KREncodeLibraryBlob(Data));
end;

procedure TKRClientSession.ScreenItem(const AItem: TKRWorkItem);
var
  Plain, Msg: TBytes;
  P: IKRRecordProtection;
begin
  FLock.Enter;
  try
    P := FProtection;
  finally
    FLock.Leave;
  end;
  if not Assigned(P) then Exit;
  if not P.Open(AItem.Channel, AItem.Data, Plain) then
  begin
    FailSession(kcrSecurityError, 'invalid screen record');
    Exit;
  end;
  if not KRDecodeLibraryBlob(Plain, Msg) then
  begin
    FailSession(kcrProtocolError, 'invalid screen message');
    Exit;
  end;
  Inc(FScreenBytes, Length(Msg));
  FScreenReceiver.ApplyUpdate(Msg); // events below fire on this thread
end;

procedure TKRClientSession.ReceiverFrame(Sender: TObject; AFrameID: TKSFrameID; AKind: TKSFrameKind);
var
  A: TKRScreenAck;
begin
  Inc(FFramesCompleted);
  A.FrameId := AFrameID;
  A.BytesReceived := FScreenBytes;
  SendPlain(KR_CHANNEL_CONTROL, KREncodeScreenAck(A));
  FOwner.OwnerFrame(Self);
end;

procedure TKRClientSession.ReceiverSyncLost(Sender: TObject);
begin
  Inc(FKeyFrameRequests);
  SendPlain(KR_CHANNEL_CONTROL, KREncodeKeyFrameRequest);
end;

procedure TKRClientSession.ReceiverMonitors(Sender: TObject);
var
  M: TKRMonitorArray;
begin
  M := KRFromKSMonitors(FScreenReceiver.GetMonitors);
  FLock.Enter;
  try
    FMonitors := M;
  finally
    FLock.Leave;
  end;
  FOwner.OwnerMonitorsChanged(Self);
end;

procedure TKRClientSession.InputItem(const AItem: TKRWorkItem);
var
  Plain, Msg: TBytes;
  P: IKRRecordProtection;
begin
  FLock.Enter;
  try
    P := FProtection;
  finally
    FLock.Leave;
  end;
  if not Assigned(P) then Exit;
  if not P.Open(AItem.Channel, AItem.Data, Plain) then
  begin
    FailSession(kcrSecurityError, 'invalid input record');
    Exit;
  end;
  if KRDecodeLibraryBlob(Plain, Msg) then
    FSender.ProcessMessage(Msg); // MonitorConfig, Pause / Resume of the remote receiver
end;

procedure TKRClientSession.InputTick;
begin
  if Assigned(FSender) and FMediaReady then
    FSender.Tick; // flushes coalesced moves, periodic StateSync
end;

procedure TKRClientSession.UpdateSenderEnabled;
var
  M, K: Boolean;
begin
  if Assigned(FSender) then
    FSender.Enabled := InputEnabled(M, K) and (StateNow in [kssConnected, kssActive]);
end;

procedure TKRClientSession.SendInputMask;
var
  SC: TKRSessionControl;
  M, K: Boolean;
begin
  InputEnabled(M, K);
  SC.Arg := 0;
  if M then SC.Arg := SC.Arg or KR_INPUT_MASK_MOUSE;
  if K then SC.Arg := SC.Arg or KR_INPUT_MASK_KEYBOARD;
  if SC.Arg <> 0 then SC.Command := kccEnableInput else SC.Command := kccDisableInput;
  SendPlain(KR_CHANNEL_CONTROL, KREncodeSessionControl(SC));
end;

procedure TKRClientSession.HandleCommand(const AItem: TKRWorkItem);
begin
  case AItem.Channel of
    KR_CMD_INPUT_MASK:
      if Length(AItem.Data) >= 1 then
      begin
        FLock.Enter;
        try
          FWantMouse := (AItem.Data[0] and KR_INPUT_MASK_MOUSE) <> 0;
          FWantKeyboard := (AItem.Data[0] and KR_INPUT_MASK_KEYBOARD) <> 0;
        finally
          FLock.Leave;
        end;
        if not FWantMouse and not FWantKeyboard and Assigned(FSender) then
          FSender.ReleaseAll;
        UpdateSenderEnabled;
        if StateNow in [kssConnected, kssActive, kssPaused] then SendInputMask;
      end;
    KR_CMD_LOCAL_PAUSE:
      begin
        if Assigned(FSender) then FSender.ReleaseAll;
        FRemotePaused := True;
        UpdateSenderEnabled;
        if StateNow = kssActive then SetState(kssPaused);
      end;
    KR_CMD_LOCAL_RESUME:
      begin
        FRemotePaused := False;
        if StateNow = kssPaused then SetState(kssActive);
        UpdateSenderEnabled;
      end;
    KR_CMD_CLOSE:
      begin
        FUserClosed := True;
        if StateNow in [kssConnecting, kssReconnecting] then FOwner.OwnerCancelConnect(Self);
        inherited HandleCommand(AItem);
      end;
  else
    inherited HandleCommand(AItem);
  end;
end;

procedure TKRClientSession.HandleControlMessage(AType: Byte; const APlain: TBytes);
var
  A: TKRAccept;
  RJ: TKRReject;
  WA: TKRWaitingApproval;
  PC: TKRPermissionsChanged;
  SC: TKRSessionControl;
  CP: TKRCapabilitiesMsg;
  CU: TKRCursorUpdate;
  C: TKRCapabilitiesMsg;
  SS: TKRScreenScale;
  CH: TKRChatMsg;
  SL: TKRShortcutList;
  SO: TKRShortcutMsg;
begin
  case AType of
    KR_MSG_WAITING_APPROVAL:
      if KRDecodeWaitingApproval(APlain, WA) and (StateNow = kssAuthenticating) then
      begin
        SetState(kssWaitingForApproval);
        FConnectDeadline := GetTickCount64 + QWord(WA.TimeoutSec) * 1000 + 10000;
      end;
    KR_MSG_ACCEPT:
      if KRDecodeAccept(APlain, A) and (StateNow in [kssAuthenticating, kssWaitingForApproval]) then
      begin
        FLock.Enter;
        try
          FSessionId := A.SessionId;
          FGranted := A.Granted;
          FResumeToken := A.ResumeToken;
          FResumeWindowSec := A.ResumeWindowSec;
          FHostCapabilities := A.HostCapabilities;
        finally
          FLock.Leave;
        end;
        FConnectDeadline := 0;
        SetState(kssConnected);
        if FReconnecting then
        begin
          Inc(FReconnectCount);
          Audit(kaeReconnected);
        end
        else
          Audit(kaeSessionConnected, '', PeerProductText);
        FReconnecting := False;
        StartMedia;
        C := Default(TKRCapabilitiesMsg);
        C.Capabilities := [kcapScreen, kcapInput, kcapMultiMonitor, kcapCursor, kcapScreenScale,
          kcapChat, kcapFileTransfer, kcapShortcuts];
        C.ScreenCodecs := TBytes.Create(KS_CODEC_RAW, KS_CODEC_ZLIB, KS_CODEC_ZSTD, KS_CODEC_PNG,
          KS_CODEC_JPEG);
        C.MaxFps := 60;
        SendPlain(KR_CHANNEL_CONTROL, KREncodeCapabilities(C));
        SetState(kssActive);
        UpdateSenderEnabled;
      end;
    KR_MSG_REJECT:
      if KRDecodeReject(APlain, RJ) then
      begin
        Audit(kaeRejected, KRCloseReasonText(RJ.Reason), RJ.Detail);
        DoClose(RJ.Reason, RJ.Detail, False);
      end;
    KR_MSG_PERMISSIONS_CHANGED:
      if KRDecodePermissionsChanged(APlain, PC) then
      begin
        FLock.Enter;
        try
          FGranted := PC.Permissions;
        finally
          FLock.Leave;
        end;
        if not (krpControlMouse in PC.Permissions) and not (krpControlKeyboard in PC.Permissions) and
           Assigned(FSender) then
          FSender.ReleaseAll;
        UpdateSenderEnabled;
        Audit(kaePermissionsChanged, KRCloseReasonText(PC.Reason), PC.Detail);
      end;
    KR_MSG_SESSION_CONTROL:
      if KRDecodeSessionControl(APlain, SC) then
        case SC.Command of
          kccPause:
            begin
              // the local user of the controlled computer paused the control
              FRemotePaused := True;
              if Assigned(FSender) then FSender.ReleaseAll;
              if StateNow = kssActive then SetState(kssPaused);
              UpdateSenderEnabled;
            end;
          kccResume:
            begin
              FRemotePaused := False;
              if StateNow = kssPaused then SetState(kssActive);
              UpdateSenderEnabled;
            end;
        end;
    KR_MSG_CAPABILITIES:
      if KRDecodeCapabilities(APlain, CP) then
        FHostCapabilities := CP.Capabilities;
    KR_MSG_SCREEN_SCALE:
      if KRDecodeScreenScale(APlain, SS) then
      begin
        FLock.Enter;
        try
          FScreenScale := SS.Percent;
        finally
          FLock.Leave;
        end;
        Log(Format('the remote computer transmits its screen at %d %%', [SS.Percent]));
      end;
    KR_MSG_CHAT:
      if KRDecodeChat(APlain, CH) then
        FChat.Add(CH.From, CH.Text, False);
    KR_MSG_SHORTCUT_LIST:
      if KRDecodeShortcutList(APlain, SL) then
      begin
        FLock.Enter;
        try
          FShortcuts := SL;
        finally
          FLock.Leave;
        end;
      end;
    KR_MSG_SHORTCUT_RESULT:
      if KRDecodeShortcutResult(APlain, SO) then
      begin
        FLock.Enter;
        try
          FShortcutOutcome := SO;
          Inc(FShortcutSerial);
        finally
          FLock.Leave;
        end;
      end;
    KR_MSG_CURSOR_UPDATE:
      if KRDecodeCursorUpdate(APlain, CU) then
      begin
        FLock.Enter;
        try
          if not CU.HasShape then
          begin
            // keep the last known shape
            CU.HasShape := FCursor.HasShape;
            CU.HotX := FCursor.HotX;
            CU.HotY := FCursor.HotY;
            CU.Width := FCursor.Width;
            CU.Height := FCursor.Height;
            CU.Pixels := FCursor.Pixels;
          end;
          FCursor := CU;
        finally
          FLock.Leave;
        end;
      end;
  else
    inherited HandleControlMessage(AType, APlain);
  end;
end;

procedure TKRClientSession.SessionTick(ANow: QWord);
var
  S: TKRSessionState;
begin
  S := StateNow;
  case S of
    kssConnecting, kssAuthenticating, kssWaitingForApproval:
      if (FConnectDeadline <> 0) and (ANow > FConnectDeadline) then
      begin
        FConnectDeadline := 0;
        if FReconnecting and (ANow < FReconnectDeadline) then
        begin
          // this attempt failed, the window is still open
          FOwner.OwnerCancelConnect(Self);
          FLock.Enter;
          try
            if Assigned(FLink) then
            begin
              FLink.Detach;
              FLink.Close;
              FOwner.OwnerRetireLink(FLink);
              FLink := nil;
            end;
            FHandshakeDone := False;
          finally
            FLock.Leave;
          end;
          SetState(kssReconnecting);
        end
        else
        begin
          FOwner.OwnerCancelConnect(Self);
          DoClose(kcrTimeout, 'the remote computer did not answer', False);
        end;
      end;
    kssReconnecting:
      if ANow > FReconnectDeadline then
      begin
        FOwner.OwnerCancelConnect(Self);
        DoClose(kcrReconnectExpired, '', False);
      end
      else if ANow - FLastConnectAttempt >= RECONNECT_ATTEMPT_MS then
      begin
        FLastConnectAttempt := ANow;
        FConnectDeadline := ANow + CLIENT_CONNECT_TIMEOUT_MS;
        FOwner.OwnerRequestConnect(Self);
      end;
  end;
end;

procedure TKRClientSession.UpdateStats(ANow: QWord);
var
  S: TKRSessionStats;
  RS: TKSReceiverStatistics;
  W: TKRWorker;
begin
  inherited UpdateStats(ANow);
  FLock.Enter;
  try
    S := FStats;
    W := FScreenWorker;
  finally
    FLock.Leave;
  end;
  if FFramesCompleted >= FPrevFrames then
    S.FpsIn := (FFramesCompleted - FPrevFrames) * 1000.0 / STATS_INTERVAL_MS;
  FPrevFrames := FFramesCompleted;
  S.FramesCompleted := FFramesCompleted;
  S.KeyFrameRequests := FKeyFrameRequests;
  if Assigned(W) then S.ScreenBacklog := W.QueuedItems;
  if Assigned(FScreenReceiver) then
  begin
    RS := FScreenReceiver.GetStatistics;
    S.DecodeMs := RS.DecodeTimeMs.Value + RS.ApplyTimeMs.Value;
  end;
  if Assigned(FSender) then
    S.InputEventsSent := FSender.Statistics.Snapshot.EventsSent;
  FLock.Enter;
  try
    FStats := S;
    FPendingStats := S;
  finally
    FLock.Leave;
  end;
end;

end.
