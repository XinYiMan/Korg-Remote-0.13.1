{ ===========================================================================
  Korg.Network.Session
  ---------------------------------------------------------------------------
  The persistent peer session: IKorgPeerSession / TKorgPeerSession.

  This is the layer applications actually talk to. It owns an
  IKorgTransport (UDP, TCP or Relay - it does not know or care which) and
  implements the three logical delivery semantics on top of it:

      * SendUnreliable  - newest-wins realtime data (screen, telemetry)
      * SendReliable    - ordered, acknowledged, retried messages
      * SendFile        - chunked, windowed, checksum-verified bulk transfer

  Internally a single priority-driven send scheduler multiplexes all three
  onto the transport so that control/chat traffic (High), reliable
  application messages (Normal) and realtime frames (Low) can never be
  blocked by a large file transfer (Bulk, lowest priority of all - see
  docs/ARCHITECTURE.md, "Message priority").

  Threading: one sender thread drains the priority queues; one heartbeat
  thread emits PING and watches for PONG timeout; the transport's own
  reader (thread or Indy-driven) delivers inbound frames via callback.
  All shared state is protected by TCriticalSection; no lock is ever held
  across a blocking network call.
  =========================================================================== }
unit Korg.Network.Session;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, Generics.Collections,
  Korg.Network.Types, Korg.Network.Protocol, Korg.Network.Transport;

type
  TKorgDataEvent = procedure(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind;
    const AData: TBytes) of object;
  TKorgSessionNotifyEvent = procedure(Sender: TObject; const AReason: string) of object;
  TKorgMessageResultEvent = procedure(Sender: TObject; AMessageId: Int64; AChannel: Word) of object;
  TKorgFileEvent = procedure(Sender: TObject; const ATransferId, AFileName: string;
    ATotalBytes: Int64) of object;
  TKorgFileProgressEvent = procedure(Sender: TObject; const AProgress: TKorgFileProgress) of object;
  TKorgFileResultEvent = procedure(Sender: TObject; const ATransferId: string;
    const AReason: string) of object;

  { -----------------------------------------------------------------------
    IKorgPeerSession: the only interface an application built on top of
    this library needs to know about once a peer connection exists. }
  IKorgPeerSession = interface
    function GetConnected: Boolean;
    function GetPeerId: string;
    function GetConnectionMethod: TKorgConnectionMethod;
    function GetDownloadDirectory: string;
    procedure SetDownloadDirectory(const AValue: string);

    { Realtime / unreliable: newest value wins, loss is acceptable. }
    function SendUnreliable(AChannel: Word; const AData: TBytes): Boolean;

    { Reliable / ordered message. Returns a positive local message id used
      to correlate OnMessageDelivered / OnMessageFailed, or 0 if the
      bounded reliable queue is full (flow control, see #11). }
    function SendReliable(AChannel: Word; const AData: TBytes): Int64;

    { Reliable / bulk file transfer. Returns the transfer id used to
      correlate OnFileTransferProgress / Completed / Failed, or '' if the
      file could not be opened or a bulk-transfer slot is not available. }
    function SendFile(const AFileName: string; AChannel: Word = korgChannelFile): string;

    procedure Close;

    property Connected: Boolean read GetConnected;
    property PeerId: string read GetPeerId;
    property ConnectionMethod: TKorgConnectionMethod read GetConnectionMethod;
    property DownloadDirectory: string read GetDownloadDirectory write SetDownloadDirectory;

    procedure SetOnData(AHandler: TKorgDataEvent);
    procedure SetOnDisconnected(AHandler: TKorgSessionNotifyEvent);
    procedure SetOnMessageDelivered(AHandler: TKorgMessageResultEvent);
    procedure SetOnMessageFailed(AHandler: TKorgMessageResultEvent);
    procedure SetOnFileTransferStarted(AHandler: TKorgFileEvent);
    procedure SetOnFileTransferProgress(AHandler: TKorgFileProgressEvent);
    procedure SetOnFileTransferCompleted(AHandler: TKorgFileResultEvent);
    procedure SetOnFileTransferFailed(AHandler: TKorgFileResultEvent);
  end;

  { -----------------------------------------------------------------------
    Tuning knobs, grouped so TKorgClient/tests can override them without a
    dozen constructor parameters. Defaults come from Korg.Network.Types. }
  TKorgSessionOptions = record
    RetryIntervalMs: Integer;
    MaxRetries: Integer;
    HeartbeatIntervalMs: Integer;
    HeartbeatTimeoutMs: Integer;
    FileChunkSize: UInt32;
  end;

function KorgDefaultSessionOptions: TKorgSessionOptions;

const
  { v0.3: upper bound of the bytes the library adds around an application
    payload (frame header 10 + data header <= 19, rounded up). }
  KORG_DATA_OVERHEAD = 32;

{ v0.3: largest AData accepted by SendReliable / SendUnreliable for a session
  running over AMethod. UDP (and kcmUnknown, conservatively) is limited by
  the datagram ceiling, TCP-direct and relay by KORG_MAX_FRAME_SIZE. Larger
  payloads are refused (SendReliable returns 0, SendUnreliable False):
  applications fragment them. }
function KorgMaxDataPayload(AMethod: TKorgConnectionMethod): Integer;

{ Creates a TKorgPeerSession over ATransport, starts its sender/heartbeat
  threads and returns it as IKorgPeerSession. Centralizing this (rather than
  having every caller construct-then-hard-cast-to-call-Start) keeps the
  concrete class private to callers that only need the interface. }
function KorgCreateAndStartSession(ATransport: IKorgTransport; const APeerId: string;
  const AOptions: TKorgSessionOptions): IKorgPeerSession;

type
  TKorgPeerSession = class;

  { One outbound reliable message, tracked from first send until ack or
    final failure. Also used, with FirstSentTick = 0, to represent a
    message queued but not yet transmitted. }
  TKorgPendingReliable = class
  public
    MessageId: Int64;
    Channel: Word;
    Sequence: UInt32;
    Payload: TBytes;   // full kcData payload, ready to send as-is
    Priority: TKorgPriority;
    FirstSentTick: Int64;
    LastSentTick: Int64;
    RetryCount: Integer;
    { False for fire-and-forget items (acks): scheduled through the same
      priority queues but never added to FPendingAck and never retried -
      the sender thread frees them itself right after transmission. }
    Tracked: Boolean;
    { v0.3 (N8) lifetime of a tracked item: it can sit in the send queues
      (several times after retries) or be in the middle of a send while an
      ack (or the give-up of the watchdog) removes it from FPendingAck. It
      is then only marked Dead, and freed by whoever releases the last use.
      All three fields are protected by the session lock. }
    InQueue: Integer;
    Sending: Boolean;
    Dead: Boolean;
  end;

  TKorgReliableRecvChannel = class
    NextExpectedSeq: UInt32;
    Reorder: specialize TDictionary<UInt32, TBytes>;
    constructor Create;
    destructor Destroy; override;
  end;

  { Outgoing file transfer state machine. }
  TKorgFileSendState = class
  public
    TransferId: string;
    Channel: Word;
    FileName: string;
    DisplayName: string;
    Stream: TFileStream;
    TotalSize: Int64;
    ChunkSize: UInt32;
    TotalChunks: UInt32;
    Checksum: string;
    Acked: array of Boolean;
    { Set for a chunk index that was sent at least once but the receiver's
      most recent selective-ack still reports missing: the scheduler
      retransmits exactly these indices, never the whole file (see
      docs/ARCHITECTURE.md, "File transfer / retransmission"). }
    NeedsRetransmit: array of Boolean;
    NextChunkToSend: UInt32;
    InFlight: Integer;
    { Every chunk acknowledged by the receiver: nothing left to send, the
      bulk slot is released for the next queued file, but the transfer is
      only Completed once the receiver confirms the checksum (FILE_COMPLETE). }
    AllAcked: Boolean;
    Completed: Boolean;
    Failed: Boolean;
    LastActivityTick: Int64;
    LastProbeTick: Int64;
    BytesAcked: Int64;
    destructor Destroy; override;
  end;

  { Incoming file transfer state machine. }
  TKorgFileRecvState = class
  public
    TransferId: string;
    Channel: Word;
    FileName: string;
    Stream: TFileStream;
    TotalSize: Int64;
    ChunkSize: UInt32;
    TotalChunks: UInt32;
    ExpectedChecksum: string;
    Received: array of Boolean;
    ReceivedCount: UInt32;
    LastActivityTick: Int64;
    destructor Destroy; override;
  end;

  { ------------------------------------------------------------------------
    TKorgSenderThread: single scheduler thread draining, in strict
    priority order: High (control/acks/pings) > Normal (reliable app
    messages) > Low (coalesced realtime frames) > Bulk (file chunks). }
  { A protocol-level frame (ack, pong, file control) waiting for the sender
    thread. See TKorgPeerSession.QueueFrame. }
  TKorgQueuedFrame = class
  public
    Command: TKorgCommand;
    Payload: TBytes;
  end;

  TKorgSenderThread = class(TThread)
  private
    FOwner: TKorgPeerSession;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgPeerSession);
  end;

  TKorgHeartbeatThread = class(TThread)
  private
    FOwner: TKorgPeerSession;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgPeerSession);
  end;

  { ------------------------------------------------------------------------
    TKorgPeerSession }
  TKorgPeerSession = class(TInterfacedObject, IKorgPeerSession)
  private
    FTransport: IKorgTransport;
    FPeerId: string;
    FOptions: TKorgSessionOptions;
    FDownloadDirectory: string;
    FLock: TCriticalSection;
    FClosing: Boolean;
    FClosed: Boolean;
    FFatal: Boolean;   // v0.3: see FailFatal
    FDisconnectFired: Boolean;

    // scheduling
    FHighQueue: specialize TQueue<TKorgPendingReliable>;
    FControlOut: specialize TObjectQueue<TKorgQueuedFrame>; // reader-thread replies, drained first
    FNormalQueue: specialize TQueue<TKorgPendingReliable>;
    FLowPending: specialize TDictionary<Word, TBytes>; // channel -> latest unreliable frame (coalesced)
    FPendingAck: specialize TObjectList<TKorgPendingReliable>; // all unacked reliable msgs (High+Normal)
    FWakeEvent: TEvent;

    // reliable sequencing
    FNextMessageId: Int64;
    FSendSeqByChannel: specialize TDictionary<Word, UInt32>;
    FRecvChannels: specialize TObjectDictionary<Word, TKorgReliableRecvChannel>;

    // unreliable sequencing
    FUnreliableSendSeq: specialize TDictionary<Word, UInt32>;
    FUnreliableRecvSeq: specialize TDictionary<Word, UInt32>;

    // file transfers
    FOutgoingFiles: specialize TObjectDictionary<string, TKorgFileSendState>;
    FIncomingFiles: specialize TObjectDictionary<string, TKorgFileRecvState>;
    FActiveBulkTransferId: string; // round-robin-free v0.2: one active outgoing transfer drains at a time
    { Receiver side: outcome of recently finished incoming transfers
      (TransferId -> '' on success, failure reason otherwise), so a FILE_END
      status probe arriving after completion - because our FILE_COMPLETE
      was lost on an unreliable transport - can be answered again. }
    FFinishedIncoming: specialize TDictionary<string, string>;

    // threads
    FSenderThread: TKorgSenderThread;
    FHeartbeatThread: TKorgHeartbeatThread;
    FLastPongTick: Int64;

    // events
    FOnData: TKorgDataEvent;
    FOnDisconnected: TKorgSessionNotifyEvent;
    FOnMessageDelivered: TKorgMessageResultEvent;
    FOnMessageFailed: TKorgMessageResultEvent;
    FOnFileTransferStarted: TKorgFileEvent;
    FOnFileTransferProgress: TKorgFileProgressEvent;
    FOnFileTransferCompleted: TKorgFileResultEvent;
    FOnFileTransferFailed: TKorgFileResultEvent;
    FOnLog: TKorgLogEvent;

    procedure Log(const AMsg: string);
    { v0.3: the reliable ordering guarantee can no longer be kept (a message
      was given up after MaxRetries, or could not be transmitted at all):
      the session is torn down - "ordered or disconnected" - instead of
      leaving the receiver waiting forever for the missing sequence. }
    procedure FailFatal(const AReason: string);
    procedure HandleTransportFrame(Sender: TObject; ACommand: TKorgCommand; const APayload: TBytes);
    procedure HandleTransportDisconnected(Sender: TObject; const AReason: string);
    procedure DoDisconnected(const AReason: string);

    // send-scheduler internals (called only from the sender thread)
    function TryDequeueNext(out AWireCommand: TKorgCommand; out AWirePayload: TBytes;
      out APendingForTracking: TKorgPendingReliable): Boolean;
    function TryTakeNextBulkChunk(out AWire: TBytes): Boolean;
    procedure StartNextOutgoingFileIfAny;

    // inbound dispatch
    procedure HandleData(const APayload: TBytes);
    procedure HandleDataKind(AKind: TKorgDataKind; const APayload: TBytes);
    procedure HandleUnreliable(const APayload: TBytes);
    procedure HandleReliableMessage(const APayload: TBytes);
    procedure HandleReliableAck(const APayload: TBytes);
    procedure HandleFileStart(const APayload: TBytes);
    procedure HandleFileStartAck(const APayload: TBytes);
    procedure HandleFileChunk(const APayload: TBytes);
    procedure HandleFileChunkAck(const APayload: TBytes);
    procedure HandleFileEnd(const APayload: TBytes);
    procedure SendFileChunkAck(const ATransferId: string);
    procedure SendFileOutcome(const ATransferId, AFailReason: string);
    procedure RememberFinishedIncoming(const ATransferId, AFailReason: string);
    procedure HandleFileComplete(const APayload: TBytes);
    procedure HandleFileFailed(const APayload: TBytes);

    procedure RetryWatchdogTick;
    procedure FileTimeoutWatchdogTick;

    procedure QueueFrame(ACommand: TKorgCommand; const APayload: TBytes);
    function EnqueueReliable(APriority: TKorgPriority; AChannel: Word; ASequence: UInt32;
      const AWirePayload: TBytes; ATrackForAck: Boolean = True): Int64;
  public
    constructor Create(ATransport: IKorgTransport; const APeerId: string;
      const AOptions: TKorgSessionOptions);
    destructor Destroy; override;

    { IKorgPeerSession }
    function GetConnected: Boolean;
    function GetPeerId: string;
    function GetConnectionMethod: TKorgConnectionMethod;
    function GetDownloadDirectory: string;
    procedure SetDownloadDirectory(const AValue: string);
    function SendUnreliable(AChannel: Word; const AData: TBytes): Boolean;
    function SendReliable(AChannel: Word; const AData: TBytes): Int64;
    function SendFile(const AFileName: string; AChannel: Word = korgChannelFile): string;
    procedure Close;
    procedure SetOnData(AHandler: TKorgDataEvent);
    procedure SetOnDisconnected(AHandler: TKorgSessionNotifyEvent);
    procedure SetOnMessageDelivered(AHandler: TKorgMessageResultEvent);
    procedure SetOnMessageFailed(AHandler: TKorgMessageResultEvent);
    procedure SetOnFileTransferStarted(AHandler: TKorgFileEvent);
    procedure SetOnFileTransferProgress(AHandler: TKorgFileProgressEvent);
    procedure SetOnFileTransferCompleted(AHandler: TKorgFileResultEvent);
    procedure SetOnFileTransferFailed(AHandler: TKorgFileResultEvent);

    property OnLog: TKorgLogEvent read FOnLog write FOnLog;
    { Starts the sender + heartbeat threads. Called once negotiation has
      finished wiring up the transport. }
    procedure Start;
  end;

implementation

function KorgMaxDataPayload(AMethod: TKorgConnectionMethod): Integer;
begin
  case AMethod of
    kcmTcpDirect, kcmRelay:
      Result := KORG_MAX_FRAME_SIZE - KORG_DATA_OVERHEAD;
  else
    Result := KORG_MAX_UDP_DATAGRAM - KORG_DATA_OVERHEAD;
  end;
end;

function KorgDefaultSessionOptions: TKorgSessionOptions;
begin
  Result.RetryIntervalMs := KORG_DEFAULT_RETRY_INTERVAL_MS;
  Result.MaxRetries := KORG_DEFAULT_MAX_RETRIES;
  Result.HeartbeatIntervalMs := KORG_DEFAULT_HEARTBEAT_INTERVAL_MS;
  Result.HeartbeatTimeoutMs := KORG_DEFAULT_HEARTBEAT_TIMEOUT_MS;
  Result.FileChunkSize := KORG_DEFAULT_FILE_CHUNK_SIZE;
end;

function KorgCreateAndStartSession(ATransport: IKorgTransport; const APeerId: string;
  const AOptions: TKorgSessionOptions): IKorgPeerSession;
var
  Session: TKorgPeerSession;
begin
  Session := TKorgPeerSession.Create(ATransport, APeerId, AOptions);
  Session.Start;
  Result := Session;
end;

function KorgIsSeqNewer(ANew, AOld: UInt32): Boolean;
begin
  Result := Int32(ANew - AOld) > 0;
end;

{ ===========================================================================
  TKorgReliableRecvChannel
  =========================================================================== }

constructor TKorgReliableRecvChannel.Create;
begin
  inherited Create;
  NextExpectedSeq := 1;
  Reorder := specialize TDictionary<UInt32, TBytes>.Create;
end;

destructor TKorgReliableRecvChannel.Destroy;
begin
  Reorder.Free;
  inherited Destroy;
end;

{ ===========================================================================
  TKorgFileSendState / TKorgFileRecvState
  =========================================================================== }

destructor TKorgFileSendState.Destroy;
begin
  Stream.Free;
  inherited Destroy;
end;

destructor TKorgFileRecvState.Destroy;
begin
  Stream.Free;
  inherited Destroy;
end;

{ ===========================================================================
  TKorgSenderThread
  =========================================================================== }

constructor TKorgSenderThread.Create(AOwner: TKorgPeerSession);
begin
  inherited Create(True);
  FOwner := AOwner;
  FreeOnTerminate := False;
end;

procedure TKorgSenderThread.Execute;
var
  Cmd: TKorgCommand;
  Payload: TBytes;
  Item: TKorgPendingReliable;
  HadWork: Boolean;
  Sent: Boolean;
  LastHousekeepingTick: Int64;
begin
  LastHousekeepingTick := 0;
  while not Terminated do
  begin
    HadWork := FOwner.TryDequeueNext(Cmd, Payload, Item);
    if HadWork then
    begin
      if Assigned(Item) then
      begin
        try
          Sent := FOwner.FTransport.SendFrame(Cmd, Payload);
        except
          on E: Exception do
          begin
            // v0.3: never let an exception end this thread. A tracked
            // reliable message that cannot be transmitted breaks ordering.
            Sent := False;
            FOwner.Log('sender: ' + E.Message);
            if Item.Tracked then
              FOwner.FailFatal('reliable message could not be transmitted: ' + E.Message);
          end;
        end;
        if Item.Tracked then
        begin
          FOwner.FLock.Enter;
          try
            Item.Sending := False;
            if Item.Dead then
            begin
              // acked / given up while it was being sent (N8)
              if Item.InQueue = 0 then Item.Free;
            end
            else if Sent then
            begin
              if Item.FirstSentTick = 0 then
                Item.FirstSentTick := GetTickCount64;
              Item.LastSentTick := GetTickCount64;
            end;
            // not sent: the transport already declared the connection dead;
            // its OnDisconnected callback fires the session teardown
          finally
            FOwner.FLock.Leave;
          end;
        end
        else
          Item.Free; // fire-and-forget (ack): not owned by FPendingAck
      end
      else
        try
          FOwner.FTransport.SendFrame(Cmd, Payload); // coalesced unreliable frame or bulk chunk
        except
          on E: Exception do
            FOwner.Log('sender: dropped frame: ' + E.Message); // loss-tolerant data
        end;
    end
    else
      FOwner.FWakeEvent.WaitFor(50);

    // Housekeeping runs a few times a second, whether or not there was
    // traffic to send - this drives retransmission and transfer timeouts.
    if GetTickCount64 - LastHousekeepingTick >= 100 then
    begin
      LastHousekeepingTick := GetTickCount64;
      FOwner.RetryWatchdogTick;
      FOwner.FileTimeoutWatchdogTick;
    end;
  end;
end;

{ ===========================================================================
  TKorgHeartbeatThread
  =========================================================================== }

constructor TKorgHeartbeatThread.Create(AOwner: TKorgPeerSession);
begin
  inherited Create(True);
  FOwner := AOwner;
  FreeOnTerminate := False;
end;

procedure TKorgHeartbeatThread.Execute;
var
  W: TKorgPayloadWriter;
  Payload: TBytes;
  LastPing: Int64;
  TimedOut: Boolean;
begin
  FOwner.FLock.Enter;
  try
    FOwner.FLastPongTick := GetTickCount64;
  finally
    FOwner.FLock.Leave;
  end;
  LastPing := 0;
  while not Terminated do
  begin
    Sleep(100);
    if Terminated then Break;
    if GetTickCount64 - LastPing >= FOwner.FOptions.HeartbeatIntervalMs then
    begin
      LastPing := GetTickCount64;
      W := TKorgPayloadWriter.Create;
      try
        W.WriteUInt64(UInt64(LastPing));
        Payload := W.ToBytes;
      finally
        W.Free;
      end;
      FOwner.FTransport.SendFrame(kcPing, Payload);
    end;

    FOwner.FLock.Enter;
    try
      TimedOut := GetTickCount64 - FOwner.FLastPongTick > FOwner.FOptions.HeartbeatTimeoutMs;
    finally
      FOwner.FLock.Leave;
    end;
    if TimedOut then
    begin
      FOwner.DoDisconnected('heartbeat timeout: peer stopped responding');
      Break;
    end;
  end;
end;

{ ===========================================================================
  TKorgPeerSession
  =========================================================================== }

constructor TKorgPeerSession.Create(ATransport: IKorgTransport; const APeerId: string;
  const AOptions: TKorgSessionOptions);
begin
  inherited Create;
  FTransport := ATransport;
  FPeerId := APeerId;
  FOptions := AOptions;
  FDownloadDirectory := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'KorgDownloads';

  FLock := TCriticalSection.Create;
  FWakeEvent := TEvent.Create(nil, False, False, '');

  FHighQueue := specialize TQueue<TKorgPendingReliable>.Create;
  FControlOut := specialize TObjectQueue<TKorgQueuedFrame>.Create(True);
  FNormalQueue := specialize TQueue<TKorgPendingReliable>.Create;
  FLowPending := specialize TDictionary<Word, TBytes>.Create;
  FPendingAck := specialize TObjectList<TKorgPendingReliable>.Create(True);

  FNextMessageId := 1;
  FSendSeqByChannel := specialize TDictionary<Word, UInt32>.Create;
  FRecvChannels := specialize TObjectDictionary<Word, TKorgReliableRecvChannel>.Create([doOwnsValues]);

  FUnreliableSendSeq := specialize TDictionary<Word, UInt32>.Create;
  FUnreliableRecvSeq := specialize TDictionary<Word, UInt32>.Create;

  FOutgoingFiles := specialize TObjectDictionary<string, TKorgFileSendState>.Create([doOwnsValues]);
  FIncomingFiles := specialize TObjectDictionary<string, TKorgFileRecvState>.Create([doOwnsValues]);
  FFinishedIncoming := specialize TDictionary<string, string>.Create;

  FTransport.SetOnFrame(@HandleTransportFrame);
  FTransport.SetOnDisconnected(@HandleTransportDisconnected);
end;

destructor TKorgPeerSession.Destroy;
var
  P: TKorgPendingReliable;
begin
  Close;
  // v0.3 (N8): untracked items (acks) still queued when the session closed
  // are owned by nobody else; tracked ones are owned by FPendingAck.
  // live tracked items are owned by FPendingAck (freed with it); dead ones
  // are freed when their last queue entry goes
  while (FHighQueue.Count > 0) or (FNormalQueue.Count > 0) do
  begin
    if FHighQueue.Count > 0 then P := FHighQueue.Dequeue else P := FNormalQueue.Dequeue;
    Dec(P.InQueue);
    if not P.Tracked or (P.Dead and (P.InQueue = 0)) then
      P.Free;
  end;
  FOutgoingFiles.Free;
  FIncomingFiles.Free;
  FFinishedIncoming.Free;
  FUnreliableRecvSeq.Free;
  FUnreliableSendSeq.Free;
  FRecvChannels.Free;
  FSendSeqByChannel.Free;
  FPendingAck.Free;
  FLowPending.Free;
  FNormalQueue.Free;
  FHighQueue.Free;
  FControlOut.Free;
  FWakeEvent.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKorgPeerSession.Start;
begin
  FTransport.Connect;
  FSenderThread := TKorgSenderThread.Create(Self);
  FHeartbeatThread := TKorgHeartbeatThread.Create(Self);
  FSenderThread.Start;
  FHeartbeatThread.Start;
end;

procedure TKorgPeerSession.Log(const AMsg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMsg);
end;

{ ---- IKorgPeerSession trivial accessors --------------------------------- }

function TKorgPeerSession.GetConnected: Boolean;
begin
  FLock.Enter;
  try
    Result := (not FClosed) and (not FFatal) and Assigned(FTransport) and FTransport.Connected;
  finally
    FLock.Leave;
  end;
end;

function TKorgPeerSession.GetPeerId: string;
begin
  Result := FPeerId;
end;

function TKorgPeerSession.GetConnectionMethod: TKorgConnectionMethod;
begin
  if Assigned(FTransport) then
    Result := FTransport.Method
  else
    Result := kcmUnknown;
end;

function TKorgPeerSession.GetDownloadDirectory: string;
begin
  FLock.Enter;
  try
    Result := FDownloadDirectory;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgPeerSession.SetDownloadDirectory(const AValue: string);
begin
  FLock.Enter;
  try
    FDownloadDirectory := AValue;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgPeerSession.SetOnData(AHandler: TKorgDataEvent); begin FOnData := AHandler; end;
procedure TKorgPeerSession.SetOnDisconnected(AHandler: TKorgSessionNotifyEvent); begin FOnDisconnected := AHandler; end;
procedure TKorgPeerSession.SetOnMessageDelivered(AHandler: TKorgMessageResultEvent); begin FOnMessageDelivered := AHandler; end;
procedure TKorgPeerSession.SetOnMessageFailed(AHandler: TKorgMessageResultEvent); begin FOnMessageFailed := AHandler; end;
procedure TKorgPeerSession.SetOnFileTransferStarted(AHandler: TKorgFileEvent); begin FOnFileTransferStarted := AHandler; end;
procedure TKorgPeerSession.SetOnFileTransferProgress(AHandler: TKorgFileProgressEvent); begin FOnFileTransferProgress := AHandler; end;
procedure TKorgPeerSession.SetOnFileTransferCompleted(AHandler: TKorgFileResultEvent); begin FOnFileTransferCompleted := AHandler; end;
procedure TKorgPeerSession.SetOnFileTransferFailed(AHandler: TKorgFileResultEvent); begin FOnFileTransferFailed := AHandler; end;

{ ---- Sending: unreliable -------------------------------------------------- }

function TKorgPeerSession.SendUnreliable(AChannel: Word; const AData: TBytes): Boolean;
var
  Seq: UInt32;
  Pkt: TKorgUnreliablePacket;
  Wire: TBytes;
begin
  Result := False;
  if not GetConnected then Exit;
  if Length(AData) > KorgMaxDataPayload(GetConnectionMethod) then
  begin
    Log(Format('SendUnreliable: %d bytes exceed the %d-byte limit of this transport',
      [Length(AData), KorgMaxDataPayload(GetConnectionMethod)]));
    Exit;
  end;
  FLock.Enter;
  try
    if not FUnreliableSendSeq.TryGetValue(AChannel, Seq) then Seq := 0;
    Inc(Seq);
    FUnreliableSendSeq.AddOrSetValue(AChannel, Seq);

    Pkt.Channel := AChannel;
    Pkt.Sequence := Seq;
    // Monotonic milliseconds; sufficient for staleness/telemetry purposes
    // and avoids any wall-clock/timezone dependency on the wire.
    Pkt.Timestamp := UInt64(GetTickCount64);
    Pkt.Payload := AData;
    Wire := KorgEncodeUnreliable(Pkt);

    // Realtime coalescing (#6): only the newest pending frame per channel
    // is kept if the sender has not drained the previous one yet.
    FLowPending.AddOrSetValue(AChannel, Wire);
  finally
    FLock.Leave;
  end;
  FWakeEvent.SetEvent;
  Result := True;
end;

{ ---- Sending: reliable ----------------------------------------------------- }

{ Replies generated while handling an incoming frame (PONG, file acks,
  FILE_START_ACK, FILE_COMPLETE/FAILED) must NOT be written by the reader
  thread itself: a blocking socket write there can deadlock both peers
  when the two TCP directions are full at once (each reader waits for the
  other to read, so nobody reads - seen as a hang while closing during a
  large transfer). They are queued here and written by the sender thread,
  ahead of everything else, so the reader always keeps draining. }
procedure TKorgPeerSession.QueueFrame(ACommand: TKorgCommand; const APayload: TBytes);
const
  MaxQueuedControlFrames = 4096; // a flooding peer cannot grow this forever
var
  F: TKorgQueuedFrame;
begin
  FLock.Enter;
  try
    if FControlOut.Count >= MaxQueuedControlFrames then Exit; // dropped: acks/pongs are recoverable
    F := TKorgQueuedFrame.Create;
    F.Command := ACommand;
    F.Payload := APayload;
    FControlOut.Enqueue(F);
  finally
    FLock.Leave;
  end;
  FWakeEvent.SetEvent;
end;

function TKorgPeerSession.EnqueueReliable(APriority: TKorgPriority; AChannel: Word;
  ASequence: UInt32; const AWirePayload: TBytes; ATrackForAck: Boolean): Int64;
var
  Pending: TKorgPendingReliable;
begin
  FLock.Enter;
  try
    if ATrackForAck and (FPendingAck.Count >= KORG_MAX_RELIABLE_QUEUE) then
    begin
      Result := 0; // bounded queue exceeded: flow control (#11)
      Exit;
    end;
    Pending := TKorgPendingReliable.Create;
    if ATrackForAck then
    begin
      Pending.MessageId := FNextMessageId;
      Inc(FNextMessageId);
    end
    else
      Pending.MessageId := 0;
    Pending.Channel := AChannel;
    Pending.Sequence := ASequence;
    Pending.Payload := AWirePayload;
    Pending.Priority := APriority;
    Pending.FirstSentTick := 0;
    Pending.LastSentTick := 0;
    Pending.RetryCount := 0;
    Pending.Tracked := ATrackForAck;

    if ATrackForAck then
      FPendingAck.Add(Pending);
    Pending.InQueue := 1;
    if APriority = kprHigh then
      FHighQueue.Enqueue(Pending)
    else
      FNormalQueue.Enqueue(Pending);
    Result := Pending.MessageId;
  finally
    FLock.Leave;
  end;
  FWakeEvent.SetEvent;
end;

function TKorgPeerSession.SendReliable(AChannel: Word; const AData: TBytes): Int64;
var
  Seq: UInt32;
  Msg: TKorgReliableMessage;
  Wire: TBytes;
  Priority: TKorgPriority;
begin
  Result := 0;
  if not GetConnected then Exit;
  // Refused BEFORE a sequence number is consumed: a message that can never
  // be transmitted must not open a gap the receiver would wait on forever.
  if Length(AData) > KorgMaxDataPayload(GetConnectionMethod) then
  begin
    Log(Format('SendReliable: %d bytes exceed the %d-byte limit of this transport',
      [Length(AData), KorgMaxDataPayload(GetConnectionMethod)]));
    Exit;
  end;

  // Control-ish channels get scheduled ahead of generic application traffic.
  if AChannel in [korgChannelControl, korgChannelInput, korgChannelChat, korgChannelClipboard] then
    Priority := kprHigh
  else
    Priority := kprNormal;

  // v0.4.2 (N11): numbering and queueing are one step under FLock (a
  // recursive critical section, also taken by EnqueueReliable). Before, a
  // message refused by the full queue (flow control, Result = 0) had
  // already consumed its sequence number: the receiver then waited forever
  // for the missing number and held every later message of the channel.
  FLock.Enter;
  try
    if FPendingAck.Count >= KORG_MAX_RELIABLE_QUEUE then
      Exit; // Result = 0, no number consumed
    if not FSendSeqByChannel.TryGetValue(AChannel, Seq) then Seq := 0;
    Inc(Seq);
    Msg.Channel := AChannel;
    Msg.Sequence := Seq;
    Msg.Payload := AData;
    Wire := KorgEncodeReliableMessage(Msg);
    Result := EnqueueReliable(Priority, AChannel, Seq, Wire, True);
    if Result > 0 then
      FSendSeqByChannel.AddOrSetValue(AChannel, Seq);
  finally
    FLock.Leave;
  end;
end;

{ ---- Sender-thread scheduling ---------------------------------------------- }

function TKorgPeerSession.TryDequeueNext(out AWireCommand: TKorgCommand; out AWirePayload: TBytes;
  out APendingForTracking: TKorgPendingReliable): Boolean;
var
  Pending: TKorgPendingReliable;
  AnyChannel: Word;
  Wire: TBytes;
  Found: Boolean;
  BulkWire: TBytes;
  QF: TKorgQueuedFrame;
begin
  Result := False;
  APendingForTracking := nil;
  FLock.Enter;
  try
    if FControlOut.Count > 0 then
    begin
      QF := FControlOut.Extract;
      try
        AWireCommand := QF.Command;
        AWirePayload := QF.Payload;
      finally
        QF.Free;
      end;
      Result := True;
      Exit;
    end;
    // N8: skip (and free, if unused) items acked or given up while queued
    while (FHighQueue.Count > 0) or (FNormalQueue.Count > 0) do
    begin
      if FHighQueue.Count > 0 then
        Pending := FHighQueue.Dequeue
      else
        Pending := FNormalQueue.Dequeue;
      Dec(Pending.InQueue);
      if Pending.Dead then
      begin
        if (Pending.InQueue = 0) and not Pending.Sending then
          Pending.Free;
        Continue;
      end;
      Pending.Sending := True;
      AWireCommand := kcData;
      AWirePayload := Pending.Payload;
      APendingForTracking := Pending;
      Result := True;
      Exit;
    end;
    if FLowPending.Count > 0 then
    begin
      Found := False;
      for AnyChannel in FLowPending.Keys do
      begin
        Wire := FLowPending[AnyChannel];
        Found := True;
        Break;
      end;
      if Found then
      begin
        FLowPending.Remove(AnyChannel);
        AWireCommand := kcData;
        AWirePayload := Wire;
        APendingForTracking := nil;
        Result := True;
        Exit;
      end;
    end;
  finally
    FLock.Leave;
  end;

  // Nothing at High/Normal/Low priority: try to make progress on the
  // active bulk (file) transfer, lowest priority of all.
  if TryTakeNextBulkChunk(BulkWire) then
  begin
    AWireCommand := kcData;
    AWirePayload := BulkWire;
    APendingForTracking := nil;
    Result := True;
  end;
end;

procedure TKorgPeerSession.StartNextOutgoingFileIfAny;
var
  Pair: specialize TPair<string, TKorgFileSendState>;
begin
  if FActiveBulkTransferId <> '' then Exit;
  for Pair in FOutgoingFiles do
    if (not Pair.Value.Completed) and (not Pair.Value.Failed) and (not Pair.Value.AllAcked) then
    begin
      FActiveBulkTransferId := Pair.Key;
      Exit;
    end;
end;

function TKorgPeerSession.TryTakeNextBulkChunk(out AWire: TBytes): Boolean;
var
  State: TKorgFileSendState;
  Chunk: TKorgFileChunk;
  ToRead: Integer;
  Buf: TBytes;
  SeqToSend: UInt32;
  IsRetransmit: Boolean;
  I: Integer;
begin
  Result := False;
  FLock.Enter;
  try
    StartNextOutgoingFileIfAny;
    if FActiveBulkTransferId = '' then Exit;
    if not FOutgoingFiles.TryGetValue(FActiveBulkTransferId, State) then
    begin
      FActiveBulkTransferId := '';
      Exit;
    end;
    if State.Completed or State.Failed or State.AllAcked then
    begin
      FActiveBulkTransferId := '';
      Exit;
    end;
    if State.InFlight >= KORG_MAX_FILE_INFLIGHT_CHUNKS then Exit; // window full

    // Explicit gaps reported by the receiver's selective ack always win
    // over new data: exactly the missing indices are resent, never the
    // whole file (spec: "retransmit missing chunk only").
    IsRetransmit := False;
    SeqToSend := 0;
    for I := 0 to High(State.NeedsRetransmit) do
      if State.NeedsRetransmit[I] then
      begin
        SeqToSend := UInt32(I);
        IsRetransmit := True;
        State.NeedsRetransmit[I] := False;
        Break;
      end;

    if not IsRetransmit then
    begin
      if State.NextChunkToSend >= State.TotalChunks then Exit; // nothing new left to send
      SeqToSend := State.NextChunkToSend;
      Inc(State.NextChunkToSend);
    end;

    ToRead := State.ChunkSize;
    if Int64(SeqToSend) * State.ChunkSize + ToRead > State.TotalSize then
      ToRead := State.TotalSize - Int64(SeqToSend) * State.ChunkSize;
    SetLength(Buf, ToRead);
    State.Stream.Position := Int64(SeqToSend) * State.ChunkSize;
    if ToRead > 0 then
      State.Stream.ReadBuffer(Buf[0], ToRead);

    Chunk.TransferId := State.TransferId;
    Chunk.SeqNo := SeqToSend;
    Chunk.Payload := Buf;
    AWire := KorgEncodeFileChunk(Chunk);

    Inc(State.InFlight);
    State.LastActivityTick := GetTickCount64;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

{ ---- Sending: file --------------------------------------------------------- }

function TKorgPeerSession.SendFile(const AFileName: string; AChannel: Word): string;
var
  State: TKorgFileSendState;
  StartMsg: TKorgFileStart;
  Wire: TBytes;
begin
  Result := '';
  if not GetConnected then Exit;
  if not FileExists(AFileName) then
    raise EKorgNetworkException.CreateFmt('File not found: %s', [AFileName]);

  State := TKorgFileSendState.Create;
  try
    State.TransferId := KorgNewToken;
    State.Channel := AChannel;
    State.FileName := AFileName;
    State.DisplayName := ExtractFileName(AFileName);
    State.Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
    State.TotalSize := State.Stream.Size;
    State.ChunkSize := FOptions.FileChunkSize;
    if State.TotalSize = 0 then
      State.TotalChunks := 0
    else
      State.TotalChunks := (State.TotalSize + State.ChunkSize - 1) div State.ChunkSize;
    State.Checksum := IntToHex(KorgCRC32OfFile(AFileName), 8);
    SetLength(State.Acked, State.TotalChunks);
    SetLength(State.NeedsRetransmit, State.TotalChunks);
    State.NextChunkToSend := 0;
    State.InFlight := 0;
    State.LastActivityTick := GetTickCount64;
  except
    State.Free;
    raise;
  end;

  FLock.Enter;
  try
    FOutgoingFiles.Add(State.TransferId, State);
  finally
    FLock.Leave;
  end;

  StartMsg.TransferId := State.TransferId;
  StartMsg.FileName := State.DisplayName;
  StartMsg.TotalSize := UInt64(State.TotalSize);
  StartMsg.ChunkSize := State.ChunkSize;
  StartMsg.TotalChunks := State.TotalChunks;
  StartMsg.Checksum := State.Checksum;
  Wire := KorgEncodeFileStart(StartMsg);

  // FILE_START is scheduled at High priority, fire-and-forget (no ack
  // tracking of its own). Routing it through the single sender thread -
  // the same thread that later pumps this transfer's chunks at Bulk
  // priority - guarantees it is transmitted before any chunk, since High
  // is always drained before Bulk on every scheduler iteration.
  EnqueueReliable(kprHigh, AChannel, 0, Wire, False);

  if Assigned(FOnFileTransferStarted) then
    FOnFileTransferStarted(Self, State.TransferId, State.DisplayName, State.TotalSize);

  FWakeEvent.SetEvent;
  Result := State.TransferId;
end;

{ ---- Retransmission / timeout watchdogs ------------------------------------ }

procedure TKorgPeerSession.RetryWatchdogTick;
var
  I: Integer;
  Now64: Int64;
  ToFail: specialize TList<Int64>;
  FailChan: specialize TList<Word>;
  P: TKorgPendingReliable;
  K: Integer;
begin
  FailChan := specialize TList<Word>.Create;
  ToFail := specialize TList<Int64>.Create;
  try
    Now64 := GetTickCount64;
    FLock.Enter;
    try
      for I := FPendingAck.Count - 1 downto 0 do
      begin
        P := FPendingAck[I];
        if P.FirstSentTick = 0 then Continue; // not sent yet, nothing to retry
        // N8: a copy is already waiting in the send queue: another one would
        // only duplicate it and burn a retry without anything being resent
        if (P.InQueue > 0) or P.Sending then Continue;
        if Now64 - P.LastSentTick < FOptions.RetryIntervalMs then Continue;
        if P.RetryCount >= FOptions.MaxRetries then
        begin
          ToFail.Add(P.MessageId);
          FailChan.Add(P.Channel);
          FPendingAck.Extract(P); // ownership released from the list
          // N8: still queued or being sent: the last user frees it
          if (P.InQueue > 0) or P.Sending then
            P.Dead := True
          else
            P.Free;
        end
        else
        begin
          Inc(P.RetryCount);
          Inc(P.InQueue);
          if P.Priority = kprHigh then
            FHighQueue.Enqueue(P)
          else
            FNormalQueue.Enqueue(P);
        end;
      end;
    finally
      FLock.Leave;
    end;

    for K := 0 to ToFail.Count - 1 do
      if Assigned(FOnMessageFailed) then
        FOnMessageFailed(Self, ToFail[K], FailChan[K]); // v0.3: real channel (was 0)
    if ToFail.Count > 0 then
      FailFatal(Format('reliable delivery failed on channel %d after %d retries',
        [FailChan[0], FOptions.MaxRetries]));
  finally
    ToFail.Free;
    FailChan.Free;
  end;
end;

procedure TKorgPeerSession.FileTimeoutWatchdogTick;
const
  FileInactivityTimeoutMs = 30000;
  { A transfer that cannot make progress on its own - every chunk sent (or
    the in-flight window full) and no ack for this long - probes the
    receiver with FILE_END; see HandleFileEnd. }
  FileProbeAfterMs = 1000;
var
  Pair: specialize TPair<string, TKorgFileSendState>;
  Now64: Int64;
  Stale, Probe: specialize TList<string>;
  Id: string;
  St: TKorgFileSendState;
  EndMsg: TKorgFileEnd;
begin
  Stale := specialize TList<string>.Create;
  Probe := specialize TList<string>.Create;
  try
    Now64 := GetTickCount64;
    FLock.Enter;
    try
      for Pair in FOutgoingFiles do
      begin
        St := Pair.Value;
        if St.Completed or St.Failed then Continue;
        if Now64 - St.LastActivityTick > FileInactivityTimeoutMs then
          Stale.Add(Pair.Key)
        else if (St.AllAcked or (St.NextChunkToSend >= St.TotalChunks) or
                 (St.InFlight >= KORG_MAX_FILE_INFLIGHT_CHUNKS)) and
                (St.NextChunkToSend > 0) and
                (Now64 - St.LastActivityTick >= FileProbeAfterMs) and
                (Now64 - St.LastProbeTick >= FileProbeAfterMs) then
        begin
          St.LastProbeTick := Now64;
          Probe.Add(Pair.Key);
        end;
      end;
      for Id in Stale do
        FOutgoingFiles[Id].Failed := True;
    finally
      FLock.Leave;
    end;
    for Id in Probe do
    begin
      EndMsg.TransferId := Id;
      FTransport.SendFrame(kcData, KorgEncodeFileEnd(EndMsg));
    end;
    for Id in Stale do
    begin
      if FActiveBulkTransferId = Id then FActiveBulkTransferId := '';
      if Assigned(FOnFileTransferFailed) then
        FOnFileTransferFailed(Self, Id, 'timed out waiting for chunk acknowledgement');
    end;
  finally
    Stale.Free;
    Probe.Free;
  end;
end;

{ ---- Inbound frame dispatch ------------------------------------------------- }

procedure TKorgPeerSession.HandleTransportFrame(Sender: TObject; ACommand: TKorgCommand;
  const APayload: TBytes);
var
  W: TKorgPayloadWriter;
  Pong: TBytes;
begin
  case ACommand of
    kcData: HandleData(APayload);
    kcPing:
      begin
        W := TKorgPayloadWriter.Create;
        try
          W.WriteRaw(APayload);
          Pong := W.ToBytes;
        finally
          W.Free;
        end;
        QueueFrame(kcPong, Pong);
      end;
    kcPong:
      begin
        FLock.Enter;
        try
          FLastPongTick := GetTickCount64;
        finally
          FLock.Leave;
        end;
      end;
    kcClose:
      begin
        // Mark the transport itself disconnected right away, not just the
        // session: leaving the transport's own "connected" flag stale
        // until its next socket-level read failure opens a window where
        // an accept-side (Indy-owned) connection could already be torn
        // down underneath us while we still believe it is live.
        FTransport.Disconnect;
        DoDisconnected('peer closed the session');
      end;
  else
    // Unknown/unused top-level command on an established session: ignore.
  end;
end;

procedure TKorgPeerSession.HandleData(const APayload: TBytes);
var
  Kind: TKorgDataKind;
begin
  if not KorgPeekDataKind(APayload, Kind) then Exit;
  { This runs on the transport's reader thread (for accept-side TCP: inside
    Indy's OnExecute). An exception escaping from here would silently end
    that thread - or make Indy drop the socket - leaving a half-dead
    session. Decoders raise EKorgProtocolException on truncated input, and
    application event handlers may raise anything: contain both here and
    drop just the offending frame. }
  try
    HandleDataKind(Kind, APayload);
  except
    on E: Exception do
      Log(Format('dropped malformed/failed data frame (kind %d): %s: %s',
        [Ord(Kind), E.ClassName, E.Message]));
  end;
end;

procedure TKorgPeerSession.HandleDataKind(AKind: TKorgDataKind; const APayload: TBytes);
begin
  case AKind of
    kdkUnreliableFrame: HandleUnreliable(APayload);
    kdkReliableMessage: HandleReliableMessage(APayload);
    kdkReliableAck:     HandleReliableAck(APayload);
    kdkFileStart:       HandleFileStart(APayload);
    kdkFileStartAck:    HandleFileStartAck(APayload);
    kdkFileChunk:       HandleFileChunk(APayload);
    kdkFileChunkAck:    HandleFileChunkAck(APayload);
    kdkFileEnd:         HandleFileEnd(APayload);
    kdkFileComplete:    HandleFileComplete(APayload);
    kdkFileFailed:      HandleFileFailed(APayload);
  end;
end;

procedure TKorgPeerSession.HandleUnreliable(const APayload: TBytes);
var
  Pkt: TKorgUnreliablePacket;
  LastSeq: UInt32;
  IsNew: Boolean;
begin
  if not KorgDecodeUnreliable(APayload, Pkt) then Exit;
  FLock.Enter;
  try
    if not FUnreliableRecvSeq.TryGetValue(Pkt.Channel, LastSeq) then LastSeq := 0;
    IsNew := (LastSeq = 0) or KorgIsSeqNewer(Pkt.Sequence, LastSeq);
    if IsNew then
      FUnreliableRecvSeq.AddOrSetValue(Pkt.Channel, Pkt.Sequence);
  finally
    FLock.Leave;
  end;
  if IsNew and Assigned(FOnData) then
    FOnData(Self, Pkt.Channel, kdkUnreliable, Pkt.Payload);
end;

procedure TKorgPeerSession.HandleReliableMessage(const APayload: TBytes);
var
  Msg: TKorgReliableMessage;
  Chan: TKorgReliableRecvChannel;
  Ack: TKorgReliableAck;
  AckWire: TBytes;
  ToDeliver: specialize TList<TBytes>;
  Buffered: TBytes;
begin
  if not KorgDecodeReliableMessage(APayload, Msg) then Exit;

  ToDeliver := specialize TList<TBytes>.Create;
  try
    FLock.Enter;
    try
      if not FRecvChannels.TryGetValue(Msg.Channel, Chan) then
      begin
        Chan := TKorgReliableRecvChannel.Create;
        FRecvChannels.Add(Msg.Channel, Chan);
      end;

      if KorgIsSeqNewer(Msg.Sequence, Chan.NextExpectedSeq) and (Msg.Sequence <> Chan.NextExpectedSeq) then
      begin
        // out of order / ahead of what we expect: buffer for later, bounded
        // so a misbehaving peer cannot force unbounded memory growth (#11).
        if (not Chan.Reorder.ContainsKey(Msg.Sequence)) and
           (Chan.Reorder.Count < KORG_MAX_RELIABLE_QUEUE) then
          Chan.Reorder.Add(Msg.Sequence, Msg.Payload);
      end
      else if Msg.Sequence = Chan.NextExpectedSeq then
      begin
        ToDeliver.Add(Msg.Payload);
        Inc(Chan.NextExpectedSeq);
        while Chan.Reorder.TryGetValue(Chan.NextExpectedSeq, Buffered) do
        begin
          ToDeliver.Add(Buffered);
          Chan.Reorder.Remove(Chan.NextExpectedSeq);
          Inc(Chan.NextExpectedSeq);
        end;
      end;
      // else: duplicate/old message, drop payload but still ack below so
      // the sender's retransmit timer stops.
    finally
      FLock.Leave;
    end;

    for Buffered in ToDeliver do
      if Assigned(FOnData) then
        FOnData(Self, Msg.Channel, kdkReliable, Buffered);
  finally
    ToDeliver.Free;
  end;

  Ack.Channel := Msg.Channel;
  Ack.Sequence := Msg.Sequence;
  AckWire := KorgEncodeReliableAck(Ack);
  // Acks are scheduled at High priority but are fire-and-forget: nobody
  // acknowledges an ack, so it is never added to FPendingAck / retried.
  EnqueueReliable(kprHigh, Msg.Channel, Msg.Sequence, AckWire, False);
end;

procedure TKorgPeerSession.HandleReliableAck(const APayload: TBytes);
var
  Ack: TKorgReliableAck;
  I: Integer;
  Found: TKorgPendingReliable;
  MsgId: Int64;
begin
  if not KorgDecodeReliableAck(APayload, Ack) then Exit;
  Found := nil;
  FLock.Enter;
  try
    for I := 0 to FPendingAck.Count - 1 do
      if (FPendingAck[I].Channel = Ack.Channel) and (FPendingAck[I].Sequence = Ack.Sequence) then
      begin
        Found := FPendingAck[I];
        Break;
      end;
    if Assigned(Found) then
    begin
      MsgId := Found.MessageId;
      FPendingAck.Extract(Found);
      // N8: a retransmission may still be queued, or the sender may be
      // writing it right now: then it frees the item itself
      if (Found.InQueue > 0) or Found.Sending then
        Found.Dead := True
      else
        Found.Free;
    end
    else
      MsgId := 0;
  finally
    FLock.Leave;
  end;
  if Assigned(Found) then
  begin
    if Assigned(FOnMessageDelivered) then
      FOnMessageDelivered(Self, MsgId, Ack.Channel);
  end;
end;

procedure TKorgPeerSession.HandleFileStart(const APayload: TBytes);
var
  F: TKorgFileStart;
  State: TKorgFileRecvState;
  Ack: TKorgFileStartAck;
  Wire: TBytes;
  TargetPath: string;
  TooManyTransfers: Boolean;
begin
  if not KorgDecodeFileStart(APayload, F) then Exit;

  Ack.TransferId := F.TransferId;
  FLock.Enter;
  try
    TooManyTransfers := FIncomingFiles.Count >= KORG_MAX_CONCURRENT_FILE_TRANSFERS;
  finally
    FLock.Leave;
  end;
  if TooManyTransfers then
  begin
    Ack.Accepted := False;
    Ack.Reason := 'too many concurrent incoming transfers';
    SetLength(Ack.AlreadyHaveChunks, 0);
    QueueFrame(kcData, KorgEncodeFileStartAck(Ack));
    Exit;
  end;

  State := TKorgFileRecvState.Create;
  try
    FLock.Enter;
    try
      TargetPath := IncludeTrailingPathDelimiter(FDownloadDirectory);
    finally
      FLock.Leave;
    end;
    ForceDirectories(TargetPath);
    TargetPath := TargetPath + ExtractFileName(F.FileName);

    State.TransferId := F.TransferId;
    State.FileName := TargetPath;
    State.TotalSize := Int64(F.TotalSize);
    State.ChunkSize := F.ChunkSize;
    State.TotalChunks := F.TotalChunks;
    State.ExpectedChecksum := F.Checksum;
    SetLength(State.Received, State.TotalChunks);
    State.ReceivedCount := 0;
    State.LastActivityTick := GetTickCount64;
    State.Stream := TFileStream.Create(TargetPath, fmCreate);
    if State.TotalSize > 0 then
      State.Stream.Size := State.TotalSize;

    FLock.Enter;
    try
      FIncomingFiles.Add(F.TransferId, State);
    finally
      FLock.Leave;
    end;

    Ack.Accepted := True;
    Ack.Reason := '';
    SetLength(Ack.AlreadyHaveChunks, 0); // v0.2: no cross-session resume yet

    if Assigned(FOnFileTransferStarted) then
      FOnFileTransferStarted(Self, F.TransferId, ExtractFileName(F.FileName), State.TotalSize);
  except
    on E: Exception do
    begin
      State.Free;
      Ack.Accepted := False;
      Ack.Reason := E.Message;
      SetLength(Ack.AlreadyHaveChunks, 0);
      if Assigned(FOnFileTransferFailed) then
        FOnFileTransferFailed(Self, F.TransferId, E.Message);
    end;
  end;

  Wire := KorgEncodeFileStartAck(Ack);
  QueueFrame(kcData, Wire);

  // An empty file has no chunks, so HandleFileChunk would never finish it:
  // it is complete as soon as it has been created.
  if Ack.Accepted and (F.TotalChunks = 0) then
  begin
    FLock.Enter;
    try
      FIncomingFiles.Remove(F.TransferId); // frees State, closing the (empty) file
    finally
      FLock.Leave;
    end;
    RememberFinishedIncoming(F.TransferId, '');
    SendFileOutcome(F.TransferId, '');
    if Assigned(FOnFileTransferCompleted) then
      FOnFileTransferCompleted(Self, F.TransferId, TargetPath);
  end;
end;

procedure TKorgPeerSession.HandleFileStartAck(const APayload: TBytes);
var
  A: TKorgFileStartAck;
  State: TKorgFileSendState;
begin
  if not KorgDecodeFileStartAck(APayload, A) then Exit;
  FLock.Enter;
  try
    if not FOutgoingFiles.TryGetValue(A.TransferId, State) then Exit;
    if not A.Accepted then
    begin
      State.Failed := True;
      if FActiveBulkTransferId = A.TransferId then FActiveBulkTransferId := '';
    end;
    // AlreadyHaveChunks would seed State.Acked here once cross-session
    // resume is implemented; the field already exists on the wire for it.
  finally
    FLock.Leave;
  end;
  if not A.Accepted and Assigned(FOnFileTransferFailed) then
    FOnFileTransferFailed(Self, A.TransferId, 'receiver rejected transfer: ' + A.Reason);
  FWakeEvent.SetEvent;
end;

procedure TKorgPeerSession.SendFileChunkAck(const ATransferId: string);
var
  State: TKorgFileRecvState;
  Ack: TKorgFileChunkAck;
  Missing: specialize TList<UInt32>;
  // Signed 64-bit loop counters on purpose: with an unsigned counter,
  // "0 to Count - 1" turns into "0 to $FFFFFFFF" when Count = 0 (which is
  // exactly the final ack, when nothing is missing any more), writing past
  // an empty array and killing the transport's reader thread.
  I: Int64;
begin
  Missing := specialize TList<UInt32>.Create;
  try
    FLock.Enter;
    try
      if not FIncomingFiles.TryGetValue(ATransferId, State) then Exit;
      for I := 0 to Int64(State.TotalChunks) - 1 do
        if not State.Received[I] then
          Missing.Add(UInt32(I));
      Ack.TransferId := ATransferId;
      Ack.ReceivedCount := State.ReceivedCount;
      Ack.TotalChunks := State.TotalChunks;
    finally
      FLock.Leave;
    end;
    SetLength(Ack.MissingChunks, Missing.Count);
    for I := 0 to Int64(Missing.Count) - 1 do
      Ack.MissingChunks[I] := Missing[I];
  finally
    Missing.Free;
  end;
  QueueFrame(kcData, KorgEncodeFileChunkAck(Ack));
end;

{ Receiver -> sender: final outcome of a transfer. Empty AFailReason means
  success (FILE_COMPLETE), anything else is a FILE_FAILED. }
procedure TKorgPeerSession.SendFileOutcome(const ATransferId, AFailReason: string);
var
  Comp: TKorgFileComplete;
  Fail: TKorgFileFailed;
begin
  if AFailReason = '' then
  begin
    Comp.TransferId := ATransferId;
    Comp.Success := True;
    Comp.Reason := '';
    QueueFrame(kcData, KorgEncodeFileComplete(Comp));
  end
  else
  begin
    Fail.TransferId := ATransferId;
    Fail.Reason := AFailReason;
    QueueFrame(kcData, KorgEncodeFileFailed(Fail));
  end;
end;

procedure TKorgPeerSession.RememberFinishedIncoming(const ATransferId, AFailReason: string);
begin
  FLock.Enter;
  try
    if FFinishedIncoming.Count >= 256 then
      FFinishedIncoming.Clear; // bounded: only needed for the last few transfers
    FFinishedIncoming.AddOrSetValue(ATransferId, AFailReason);
  finally
    FLock.Leave;
  end;
end;

procedure TKorgPeerSession.HandleFileChunk(const APayload: TBytes);
var
  C: TKorgFileChunk;
  State: TKorgFileRecvState;
  Progress: TKorgFileProgress;
  NewlyReceived, NowComplete: Boolean;
  ActualCrc, ExpectedCrc: UInt32;
  TargetFile, FailReason: string;
begin
  if not KorgDecodeFileChunk(APayload, C) then Exit;

  NewlyReceived := False;
  NowComplete := False;
  FLock.Enter;
  try
    if not FIncomingFiles.TryGetValue(C.TransferId, State) then Exit;
    if (C.SeqNo < State.TotalChunks) and (not State.Received[C.SeqNo]) and
       (UInt32(Length(C.Payload)) <= State.ChunkSize) and
       (Int64(C.SeqNo) * State.ChunkSize + Length(C.Payload) <= State.TotalSize) then
    begin
      State.Stream.Position := Int64(C.SeqNo) * State.ChunkSize;
      if Length(C.Payload) > 0 then
        State.Stream.WriteBuffer(C.Payload[0], Length(C.Payload));
      State.Received[C.SeqNo] := True;
      Inc(State.ReceivedCount);
      NewlyReceived := True;
    end;
    State.LastActivityTick := GetTickCount64;
    // Only the chunk that actually completes the set finishes the transfer:
    // a late duplicate of an already-received chunk must not finish it twice.
    NowComplete := NewlyReceived and (State.ReceivedCount = State.TotalChunks);

    Progress.TransferId := C.TransferId;
    Progress.FileName := ExtractFileName(State.FileName);
    Progress.BytesTransferred := Int64(State.ReceivedCount) * State.ChunkSize;
    if Progress.BytesTransferred > State.TotalSize then
      Progress.BytesTransferred := State.TotalSize;
    Progress.TotalBytes := State.TotalSize;
    if State.TotalSize > 0 then
      Progress.Percentage := (Progress.BytesTransferred / State.TotalSize) * 100.0
    else
      Progress.Percentage := 100.0;
  finally
    FLock.Leave;
  end;

  if NewlyReceived and Assigned(FOnFileTransferProgress) then
    FOnFileTransferProgress(Self, Progress);

  // Periodic / final selective-ack: report every chunk still missing so the
  // sender retransmits only the gaps (#3 "retransmit missing chunk only").
  // A duplicate also gets an ack: it means the sender is retransmitting
  // because our previous ack was lost.
  if (C.SeqNo mod 8 = 0) or NowComplete or not NewlyReceived then
    SendFileChunkAck(C.TransferId);

  if not NowComplete then Exit;

  FLock.Enter;
  try
    if not FIncomingFiles.TryGetValue(C.TransferId, State) then Exit;
    FreeAndNil(State.Stream); // flush + release the file before checksumming it
    TargetFile := State.FileName;
    ExpectedCrc := $0;
    ActualCrc := $0;
    try
      ExpectedCrc := UInt32(StrToInt64('$' + State.ExpectedChecksum));
      ActualCrc := KorgCRC32OfFile(TargetFile);
    except
      // if the checksum string is malformed we still accept the transfer
      // (checksum is a best-effort integrity aid, not a security check)
      ExpectedCrc := ActualCrc;
    end;
    FIncomingFiles.Remove(C.TransferId); // owns and frees State
  finally
    FLock.Leave;
  end;

  if ExpectedCrc = ActualCrc then
    FailReason := ''
  else
    FailReason := 'checksum mismatch after transfer';
  RememberFinishedIncoming(C.TransferId, FailReason);
  SendFileOutcome(C.TransferId, FailReason);

  if FailReason = '' then
  begin
    if Assigned(FOnFileTransferCompleted) then
      FOnFileTransferCompleted(Self, C.TransferId, TargetFile);
  end
  else if Assigned(FOnFileTransferFailed) then
    FOnFileTransferFailed(Self, C.TransferId, FailReason);
end;

procedure TKorgPeerSession.HandleFileChunkAck(const APayload: TBytes);
var
  A: TKorgFileChunkAck;
  State: TKorgFileSendState;
  I: Integer;
  AllAcked: Boolean;
  Progress: TKorgFileProgress;
begin
  if not KorgDecodeFileChunkAck(APayload, A) then Exit;

  FLock.Enter;
  try
    if not FOutgoingFiles.TryGetValue(A.TransferId, State) then Exit;

    // The receiver's selective ack is a full, authoritative snapshot of
    // what it currently has, so we can safely recompute Acked from
    // scratch each round. Only chunks that were already sent at least
    // once but are still reported missing are queued for retransmission -
    // chunks beyond NextChunkToSend simply have not been sent yet and are
    // not a loss.
    for I := 0 to High(State.Acked) do
      State.Acked[I] := True;
    for I := 0 to High(A.MissingChunks) do
      if A.MissingChunks[I] < UInt32(Length(State.Acked)) then
      begin
        State.Acked[A.MissingChunks[I]] := False;
        if A.MissingChunks[I] < State.NextChunkToSend then
          State.NeedsRetransmit[A.MissingChunks[I]] := True;
      end;

    AllAcked := True;
    for I := 0 to High(State.Acked) do
      if not State.Acked[I] then
        AllAcked := False;
    State.InFlight := 0; // a chunk-ack round completed the in-flight window
    State.LastActivityTick := GetTickCount64;

    Progress.TransferId := A.TransferId;
    Progress.FileName := State.DisplayName;
    Progress.BytesTransferred := Int64(A.ReceivedCount) * State.ChunkSize;
    if Progress.BytesTransferred > State.TotalSize then
      Progress.BytesTransferred := State.TotalSize;
    Progress.TotalBytes := State.TotalSize;
    if State.TotalSize > 0 then
      Progress.Percentage := (Progress.BytesTransferred / State.TotalSize) * 100.0
    else
      Progress.Percentage := 100.0;

    if AllAcked and not State.AllAcked then
    begin
      State.AllAcked := True;
      if FActiveBulkTransferId = A.TransferId then FActiveBulkTransferId := '';
    end;
  finally
    FLock.Leave;
  end;

  if Assigned(FOnFileTransferProgress) then
    FOnFileTransferProgress(Self, Progress);
  FWakeEvent.SetEvent;
end;

{ FILE_END is used by the sender as a status probe when a transfer has
  gone quiet (see FileTimeoutWatchdogTick): either its last chunks / our
  last ack were lost, or our FILE_COMPLETE was. Both are possible on an
  unreliable (UDP) transport, where these control messages are sent raw.
  Answer with the current selective ack, or repeat the final outcome. }
procedure TKorgPeerSession.HandleFileEnd(const APayload: TBytes);
var
  E: TKorgFileEnd;
  Active, Finished: Boolean;
  FailReason: string;
begin
  if not KorgDecodeFileEnd(APayload, E) then Exit;
  FLock.Enter;
  try
    Active := FIncomingFiles.ContainsKey(E.TransferId);
    Finished := (not Active) and FFinishedIncoming.TryGetValue(E.TransferId, FailReason);
  finally
    FLock.Leave;
  end;
  if Active then
    SendFileChunkAck(E.TransferId)
  else if Finished then
    SendFileOutcome(E.TransferId, FailReason);
end;

{ Sender side: the receiver has every chunk and verified the checksum.
  This - not "all chunks acked" - is what completes an outgoing transfer. }
procedure TKorgPeerSession.HandleFileComplete(const APayload: TBytes);
var
  C: TKorgFileComplete;
  State: TKorgFileSendState;
  Known: Boolean;
  DisplayName: string;
begin
  if not KorgDecodeFileComplete(APayload, C) then Exit;
  FLock.Enter;
  try
    Known := FOutgoingFiles.TryGetValue(C.TransferId, State) and
      not (State.Completed or State.Failed);
    if Known then
    begin
      DisplayName := State.DisplayName;
      if FActiveBulkTransferId = C.TransferId then FActiveBulkTransferId := '';
      FOutgoingFiles.Remove(C.TransferId); // owns State: frees it and closes the source file
    end;
  finally
    FLock.Leave;
  end;
  if not Known then Exit; // duplicate confirmation of an already-finished transfer
  if C.Success then
  begin
    if Assigned(FOnFileTransferCompleted) then
      FOnFileTransferCompleted(Self, C.TransferId, DisplayName);
  end
  else if Assigned(FOnFileTransferFailed) then
    FOnFileTransferFailed(Self, C.TransferId, C.Reason);
  FWakeEvent.SetEvent; // the next queued file may start now
end;

procedure TKorgPeerSession.HandleFileFailed(const APayload: TBytes);
var
  F: TKorgFileFailed;
  Known: Boolean;
begin
  if not KorgDecodeFileFailed(APayload, F) then Exit;
  FLock.Enter;
  try
    Known := FOutgoingFiles.ContainsKey(F.TransferId);
    if Known then
      FOutgoingFiles.Remove(F.TransferId); // frees state, closes the source file
    if FActiveBulkTransferId = F.TransferId then FActiveBulkTransferId := '';
  finally
    FLock.Leave;
  end;
  if Known and Assigned(FOnFileTransferFailed) then
    FOnFileTransferFailed(Self, F.TransferId, F.Reason);
  FWakeEvent.SetEvent;
end;

{ ---- Disconnect handling ---------------------------------------------------- }

procedure TKorgPeerSession.FailFatal(const AReason: string);
var
  Already: Boolean;
begin
  FLock.Enter;
  try
    Already := FFatal;
  finally
    FLock.Leave;
  end;
  if Already then Exit; // first fatal reason wins, CLOSE sent once
  Log('fatal: ' + AReason);
  // Every later Send* is refused (GetConnected = False) and the peer is
  // told with a best-effort CLOSE. The transport is NOT disconnected here:
  // this runs on the sender thread, and TKorgTcpFramedTransport.Disconnect
  // joins the reader thread, which may itself be inside an application
  // callback calling Close (which joins the sender thread) - a deadlock.
  // As for a heartbeat timeout, the application calls Close to release
  // the threads and the socket.
  FLock.Enter;
  try
    FFatal := True;
  finally
    FLock.Leave;
  end;
  if Assigned(FTransport) then
    try
      FTransport.SendFrame(kcClose, nil);
    except
      // connection may already be gone: nothing more to report
    end;
  DoDisconnected(AReason);
end;

procedure TKorgPeerSession.HandleTransportDisconnected(Sender: TObject; const AReason: string);
begin
  DoDisconnected(AReason);
end;

procedure TKorgPeerSession.DoDisconnected(const AReason: string);
var
  ShouldFire: Boolean;
  Aborted: specialize TList<string>;
  OutPair: specialize TPair<string, TKorgFileSendState>;
  InPair: specialize TPair<string, TKorgFileRecvState>;
  Id: string;
begin
  Aborted := specialize TList<string>.Create;
  try
    FLock.Enter;
    try
      ShouldFire := not FDisconnectFired;
      FDisconnectFired := True;
      if ShouldFire then
      begin
        { Every transfer still in flight can no longer finish (v0.2 has no
          cross-session resume): report it as failed rather than leaving the
          application waiting forever. Streams are closed so the files are
          released; an incoming file stays on disk with its pre-allocated
          final size but incomplete content - the failure event is what
          tells the application not to trust it. }
        for OutPair in FOutgoingFiles do
          if not (OutPair.Value.Completed or OutPair.Value.Failed) then
          begin
            OutPair.Value.Failed := True;
            FreeAndNil(OutPair.Value.Stream);
            Aborted.Add(OutPair.Key);
          end;
        for InPair in FIncomingFiles do
        begin
          FreeAndNil(InPair.Value.Stream);
          Aborted.Add(InPair.Key);
        end;
        FIncomingFiles.Clear;
        FActiveBulkTransferId := '';
      end;
    finally
      FLock.Leave;
    end;
    if not ShouldFire then Exit;
    if Assigned(FOnFileTransferFailed) then
      for Id in Aborted do
        FOnFileTransferFailed(Self, Id, 'session closed before the transfer completed: ' + AReason);
  finally
    Aborted.Free;
  end;
  if Assigned(FOnDisconnected) then
    FOnDisconnected(Self, AReason);
end;

procedure TKorgPeerSession.Close;
begin
  FLock.Enter;
  try
    if FClosing then Exit;
    FClosing := True;
  finally
    FLock.Leave;
  end;

  if Assigned(FTransport) then
  begin
    FTransport.SendFrame(kcClose, nil); // best-effort, ignore result
    FTransport.Disconnect;
  end;

  if Assigned(FSenderThread) then
  begin
    FSenderThread.Terminate;
    FWakeEvent.SetEvent;
    if GetCurrentThreadId <> FSenderThread.ThreadID then
    begin
      FSenderThread.WaitFor;
      FreeAndNil(FSenderThread);
    end
    else
      FSenderThread.FreeOnTerminate := True;
  end;

  if Assigned(FHeartbeatThread) then
  begin
    FHeartbeatThread.Terminate;
    if GetCurrentThreadId <> FHeartbeatThread.ThreadID then
    begin
      FHeartbeatThread.WaitFor;
      FreeAndNil(FHeartbeatThread);
    end
    else
      FHeartbeatThread.FreeOnTerminate := True;
  end;

  FLock.Enter;
  try
    FClosed := True;
  finally
    FLock.Leave;
  end;

  DoDisconnected('local close');
end;

end.
