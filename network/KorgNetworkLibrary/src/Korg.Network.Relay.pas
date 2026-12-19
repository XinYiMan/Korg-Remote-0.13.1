{ ===========================================================================
  Korg.Network.Relay
  ---------------------------------------------------------------------------
  TKorgRelayServer: last-resort fallback transport for when neither UDP
  direct nor TCP direct can connect two peers (both sides behind
  restrictive/symmetric NATs, or blocked inbound firewalls).

  Both peers dial the relay independently, each sending:

      RELAY_CONNECT (SessionToken, ClientId)

  The relay pairs the two connections that present the same token. Once
  both sides are present it replies RELAY_READY to both, and from then on
  forwards every frame it reads from one side verbatim to the other,
  unmodified, in both directions concurrently.

  Concurrency: TIdTCPServer gives every accepted connection its own
  dedicated thread (Indy's per-context threading model). Connection A's
  thread only ever reads from A and writes to B; connection B's thread only
  ever reads from B and writes to A. Neither direction can block the other
  - there is no shared read/write loop that could stall one side while
  serving the other, satisfying the "two independent forwarding workers"
  requirement without any extra thread management of our own.
  =========================================================================== }
unit Korg.Network.Relay;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, Generics.Collections,
  IdTCPServer, IdContext,
  Korg.Network.Types, Korg.Network.Protocol, Korg.Network.Transport;

type
  { v0.3: relay counters (snapshot). }
  TKorgRelayStatistics = record
    ActivePairings: Integer;
    TotalPairings: Int64;      // pairings completed since Start
    BytesForwarded: Int64;     // payload+header bytes written to peers
    FramesForwarded: Int64;
    ThrottledMs: Int64;        // total time forwarding threads waited on the bandwidth limit
  end;

  { A pairing in progress or established, keyed by session token. }
  TKorgRelayPairing = class
  public
    Token: string;
    ContextA: TIdContext;
    ContextB: TIdContext;
    Lock: TCriticalSection;
    CreatedTick: Int64;
    { Signaled once the second side arrives and both contexts are promoted
      to rlsForwarding. The side that arrives FIRST must wait on this
      instead of letting Indy re-invoke OnExecute into another blocking
      read while still flagged as "expecting a handshake frame" - see
      TKorgRelayServer.TcpExecute for why that would otherwise misread the
      peer's first real data frame as a bad handshake. }
    ReadyEvent: TEvent;
    constructor Create(const AToken: string);
    destructor Destroy; override;
  end;

  TKorgRelayServer = class
  private
    FLock: TCriticalSection;
    FTcpPort: Word;
    FTcpServer: TIdTCPServer;
    FPairings: specialize TObjectDictionary<string, TKorgRelayPairing>;
    FCleanupThread: TThread;
    FActive: Boolean;
    FMaxPairings: Integer;
    FOnLog: TKorgLogEvent;
    { v0.3 }
    FMaxBytesPerSecondPerPairing: Int64;
    FStatsLock: TCriticalSection;
    FStats: TKorgRelayStatistics;
    procedure Throttle(ACtx: TObject; ABytes: Integer);

    procedure Log(const AMsg: string);
    procedure TcpConnect(AContext: TIdContext);
    procedure TcpExecute(AContext: TIdContext);
    procedure TcpDisconnect(AContext: TIdContext);

    procedure CleanupStalePairings;
    function GetPairingCount: Integer;
  public
    constructor Create(ATcpPort: Word);
    destructor Destroy; override;

    procedure Start;
    procedure Stop;

    property Active: Boolean read FActive;
    property PairingCount: Integer read GetPairingCount;
    property MaxPairings: Integer read FMaxPairings write FMaxPairings;
    { v0.3: bandwidth limit applied to EACH direction of EACH pairing, in
      bytes per second (0 = unlimited, the default). Enforced by pausing the
      reading side, so TCP flow control pushes back on the sender. }
    property MaxBytesPerSecondPerPairing: Int64
      read FMaxBytesPerSecondPerPairing write FMaxBytesPerSecondPerPairing;
    function GetStatistics: TKorgRelayStatistics;
    property OnLog: TKorgLogEvent read FOnLog write FOnLog;
  end;

implementation

const
  { A connection that never completes its RELAY_CONNECT handshake, or a
    pairing whose other side never shows up, is dropped after this long. }
  KORG_RELAY_PAIRING_TIMEOUT_MS = 20000;

type
  TKorgRelayStage = (rlsHandshaking, rlsForwarding);

  TKorgRelayCtx = class
  public
    Stage: TKorgRelayStage;
    FramedConn: TKorgFramedConnection;
    Token: string;
    IsSideA: Boolean;
    { v0.3 token bucket for this side's direction (side -> peer) }
    BucketTokens: Double;
    BucketTick: Int64;
    destructor Destroy; override;
  end;

destructor TKorgRelayCtx.Destroy;
begin
  FramedConn.Free;
  inherited Destroy;
end;

{ ===========================================================================
  TKorgRelayPairing
  =========================================================================== }

constructor TKorgRelayPairing.Create(const AToken: string);
begin
  inherited Create;
  Token := AToken;
  Lock := TCriticalSection.Create;
  ReadyEvent := TEvent.Create(nil, True, False, '');
  CreatedTick := GetTickCount64;
end;

destructor TKorgRelayPairing.Destroy;
begin
  ReadyEvent.Free;
  Lock.Free;
  inherited Destroy;
end;

{ ===========================================================================
  Cleanup thread
  =========================================================================== }

type
  TKorgRelayCleanupThread = class(TThread)
  private
    FOwner: TKorgRelayServer;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgRelayServer);
  end;

constructor TKorgRelayCleanupThread.Create(AOwner: TKorgRelayServer);
begin
  inherited Create(True);
  FOwner := AOwner;
  FreeOnTerminate := False;
end;

procedure TKorgRelayCleanupThread.Execute;
begin
  while not Terminated do
  begin
    Sleep(5000);
    if Terminated then Break;
    FOwner.CleanupStalePairings;
  end;
end;

{ ===========================================================================
  TKorgRelayServer
  =========================================================================== }

constructor TKorgRelayServer.Create(ATcpPort: Word);
begin
  inherited Create;
  FTcpPort := ATcpPort;
  FMaxPairings := 4096;
  FLock := TCriticalSection.Create;
  FStatsLock := TCriticalSection.Create;
  FStats := Default(TKorgRelayStatistics);
  FMaxBytesPerSecondPerPairing := 0;
  FPairings := specialize TObjectDictionary<string, TKorgRelayPairing>.Create([doOwnsValues]);
end;

destructor TKorgRelayServer.Destroy;
begin
  Stop;
  FPairings.Free;
  FStatsLock.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKorgRelayServer.Log(const AMsg: string);
begin
  if Assigned(FOnLog) then FOnLog(Self, AMsg);
end;

function TKorgRelayServer.GetPairingCount: Integer;
begin
  FLock.Enter;
  try
    Result := FPairings.Count;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgRelayServer.Start;
begin
  if FActive then Exit;
  FTcpServer := TIdTCPServer.Create(nil);
  FTcpServer.DefaultPort := FTcpPort;
  FTcpServer.OnConnect := @TcpConnect;
  FTcpServer.OnExecute := @TcpExecute;
  FTcpServer.OnDisconnect := @TcpDisconnect;
  FTcpServer.Active := True;

  FCleanupThread := TKorgRelayCleanupThread.Create(Self);
  FCleanupThread.Start;

  FActive := True;
  Log(Format('relay server listening: TCP %d', [FTcpPort]));
end;

procedure TKorgRelayServer.Stop;
begin
  if not FActive then Exit;
  FActive := False;

  if Assigned(FCleanupThread) then
  begin
    FCleanupThread.Terminate;
    FCleanupThread.WaitFor;
    FreeAndNil(FCleanupThread);
  end;

  if Assigned(FTcpServer) then
  begin
    FTcpServer.Active := False;
    FreeAndNil(FTcpServer);
  end;

  FLock.Enter;
  try
    FPairings.Clear;
  finally
    FLock.Leave;
  end;

  Log('relay server stopped');
end;

procedure TKorgRelayServer.TcpConnect(AContext: TIdContext);
var
  Ctx: TKorgRelayCtx;
begin
  Ctx := TKorgRelayCtx.Create;
  Ctx.Stage := rlsHandshaking;
  Ctx.FramedConn := TKorgFramedConnection.Create(AContext.Connection, False);
  AContext.Data := Ctx;
end;

procedure TKorgRelayServer.Throttle(ACtx: TObject; ABytes: Integer);
var
  C: TKorgRelayCtx;
  Rate: Int64;
  Now64, Waited: Int64;
  WaitMs: Integer;
begin
  Rate := FMaxBytesPerSecondPerPairing;
  if Rate <= 0 then Exit;
  C := TKorgRelayCtx(ACtx);
  Waited := 0;
  // Only this connection's own Indy thread touches its bucket: no lock.
  Now64 := GetTickCount64;
  if C.BucketTick = 0 then
  begin
    C.BucketTick := Now64;
    C.BucketTokens := Rate; // burst = one second of traffic
  end;
  repeat
    Now64 := GetTickCount64;
    C.BucketTokens := C.BucketTokens + (Now64 - C.BucketTick) * Rate / 1000.0;
    if C.BucketTokens > Rate then C.BucketTokens := Rate;
    C.BucketTick := Now64;
    if C.BucketTokens >= ABytes then Break;
    // a frame larger than the burst is allowed once the bucket is full
    if (ABytes > Rate) and (C.BucketTokens >= Rate) then Break;
    WaitMs := Trunc((ABytes - C.BucketTokens) * 1000.0 / Rate) + 1;
    if WaitMs > 100 then WaitMs := 100; // stay responsive to Stop
    Sleep(WaitMs);
    Inc(Waited, WaitMs);
  until not FActive;
  C.BucketTokens := C.BucketTokens - ABytes;
  if Waited > 0 then
  begin
    FStatsLock.Enter;
    try
      Inc(FStats.ThrottledMs, Waited);
    finally
      FStatsLock.Leave;
    end;
  end;
end;

function TKorgRelayServer.GetStatistics: TKorgRelayStatistics;
begin
  FStatsLock.Enter;
  try
    Result := FStats;
  finally
    FStatsLock.Leave;
  end;
  Result.ActivePairings := GetPairingCount;
end;

procedure TKorgRelayServer.TcpExecute(AContext: TIdContext);
var
  Ctx: TKorgRelayCtx;
  Frame: TKorgFrame;
  Hs: TKorgHandshakeMsg;
  Pairing: TKorgRelayPairing;
  TooManyPairings: Boolean;
  PeerFramedConn: TKorgFramedConnection;
  ReadyPayload: TBytes;
  BothPresent: Boolean;
  OtherCtx: TKorgRelayCtx;
  Err: TKorgErrorMsg;
  Deadline: Int64;
  Ready: Boolean;
begin
  Ctx := TKorgRelayCtx(AContext.Data);

  case Ctx.Stage of
    rlsHandshaking:
      begin
        if not Ctx.FramedConn.ReadOneFrame(Frame) then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;
        if Frame.Command <> kcRelayConnect then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;
        if not KorgDecodeHandshake(Frame.Payload, Hs) then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;

        Pairing := nil;
        BothPresent := False;
        FLock.Enter;
        try
          if not FPairings.TryGetValue(Hs.SessionToken, Pairing) then
          begin
            TooManyPairings := FPairings.Count >= FMaxPairings;
            if TooManyPairings then
            begin
              FLock.Leave;
              try
                Err.Code := 503;
                Err.Message := 'relay server is at capacity';
                Err.Context := Hs.SessionToken;
                Ctx.FramedConn.WriteFrame(kcError, KorgEncodeError(Err));
              finally
                FLock.Enter;
              end;
              AContext.Connection.Disconnect;
              Exit;
            end;
            Pairing := TKorgRelayPairing.Create(Hs.SessionToken);
            FPairings.Add(Hs.SessionToken, Pairing);
          end;
        finally
          FLock.Leave;
        end;

        Ctx.Token := Hs.SessionToken;
        Pairing.Lock.Enter;
        try
          if not Assigned(Pairing.ContextA) then
          begin
            Pairing.ContextA := AContext;
            Ctx.IsSideA := True;
          end
          else if not Assigned(Pairing.ContextB) then
          begin
            Pairing.ContextB := AContext;
            Ctx.IsSideA := False;
          end
          else
          begin
            // token already fully paired: reject this third connection
            Pairing.Lock.Leave;
            try
              AContext.Connection.Disconnect;
            finally
              Pairing.Lock.Enter;
            end;
            Exit;
          end;
          BothPresent := Assigned(Pairing.ContextA) and Assigned(Pairing.ContextB);
        finally
          Pairing.Lock.Leave;
        end;

        if BothPresent then
        begin
          ReadyPayload := KorgEncodeHandshake(Hs);
          Pairing.Lock.Enter;
          try
            TKorgRelayCtx(Pairing.ContextA.Data).FramedConn.WriteFrame(kcRelayReady, ReadyPayload);
            TKorgRelayCtx(Pairing.ContextB.Data).FramedConn.WriteFrame(kcRelayReady, ReadyPayload);
            TKorgRelayCtx(Pairing.ContextA.Data).Stage := rlsForwarding;
            TKorgRelayCtx(Pairing.ContextB.Data).Stage := rlsForwarding;
          finally
            Pairing.Lock.Leave;
          end;
          Pairing.ReadyEvent.SetEvent; // wakes up the side that arrived first (see below)
          FStatsLock.Enter;
          try
            Inc(FStats.TotalPairings);
          finally
            FStatsLock.Leave;
          end;
          Log('relay pairing complete: token ' + Hs.SessionToken);
        end
        else
        begin
          // We are the first side of this pairing: do NOT let Indy call
          // OnExecute again and start another blocking ReadOneFrame while
          // still (from this call's point of view) expecting a handshake
          // frame - the peer's first real DATA frame would then be
          // misread as a bad handshake and the connection dropped. Block
          // this dedicated per-connection thread on the pairing's event
          // instead; the promoting side (above) sets our Stage to
          // rlsForwarding before signalling it.
          //
          // Waiting is done in short polling slices rather than one long
          // WaitFor: a plain WaitFor is deaf to the socket - if this side
          // disconnects first (its own client-side timeout, or the server
          // shutting down and force-disconnecting everyone), nothing would
          // ever signal the event, and this thread would sit here for the
          // full timeout regardless, blocking graceful shutdown. Polling
          // also checks Connected so it wakes promptly either way.
          Deadline := GetTickCount64 + KORG_RELAY_PAIRING_TIMEOUT_MS;
          Ready := False;
          while (GetTickCount64 < Deadline) and AContext.Connection.Connected do
          begin
            if Pairing.ReadyEvent.WaitFor(200) = wrSignaled then
            begin
              Ready := True;
              Break;
            end;
          end;
          if (not Ready) or (Ctx.Stage <> rlsForwarding) then
          begin
            AContext.Connection.Disconnect; // peer never showed up, or we gave up/disconnected
            Exit;
          end;
          // Promoted: return now. The NEXT OnExecute call will correctly
          // enter the rlsForwarding branch below to read real data.
        end;
      end;

    rlsForwarding:
      begin
        if not Ctx.FramedConn.ReadOneFrame(Frame) then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;

        FLock.Enter;
        try
          FPairings.TryGetValue(Ctx.Token, Pairing);
        finally
          FLock.Leave;
        end;
        if not Assigned(Pairing) then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;

        PeerFramedConn := nil;
        Pairing.Lock.Enter;
        try
          if Ctx.IsSideA and Assigned(Pairing.ContextB) then
            OtherCtx := TKorgRelayCtx(Pairing.ContextB.Data)
          else if (not Ctx.IsSideA) and Assigned(Pairing.ContextA) then
            OtherCtx := TKorgRelayCtx(Pairing.ContextA.Data)
          else
            OtherCtx := nil;
          if Assigned(OtherCtx) then
            PeerFramedConn := OtherCtx.FramedConn;
        finally
          Pairing.Lock.Leave;
        end;

        if Assigned(PeerFramedConn) then
        begin
          Throttle(Ctx, KORG_FRAME_HEADER_SIZE + Length(Frame.Payload));
          if PeerFramedConn.WriteFrame(Frame.Command, Frame.Payload) then
          begin
            FStatsLock.Enter;
            try
              Inc(FStats.BytesForwarded, KORG_FRAME_HEADER_SIZE + Length(Frame.Payload));
              Inc(FStats.FramesForwarded);
            finally
              FStatsLock.Leave;
            end;
          end;
        end;
        // if the peer already left, silently drop - the sender's own
        // heartbeat/reliability layer will detect the dead session.
      end;
  end;
end;

procedure TKorgRelayServer.TcpDisconnect(AContext: TIdContext);
var
  Ctx: TKorgRelayCtx;
  Pairing: TKorgRelayPairing;
  OtherCtx: TIdContext;
begin
  Ctx := TKorgRelayCtx(AContext.Data);
  AContext.Data := nil;
  if Assigned(Ctx) and (Ctx.Token <> '') then
  begin
    FLock.Enter;
    try
      if FPairings.TryGetValue(Ctx.Token, Pairing) then
      begin
        Pairing.Lock.Enter;
        try
          if Ctx.IsSideA then
          begin
            OtherCtx := Pairing.ContextB;
            Pairing.ContextA := nil;
          end
          else
          begin
            OtherCtx := Pairing.ContextA;
            Pairing.ContextB := nil;
          end;
        finally
          Pairing.Lock.Leave;
        end;
        if Assigned(OtherCtx) then
          try
            OtherCtx.Connection.Disconnect(False); // other context's socket: must not read from it
          except
            // best-effort
          end;
        FPairings.Remove(Ctx.Token);
      end;
    finally
      FLock.Leave;
    end;
    Log('relay connection closed: token ' + Ctx.Token);
  end;
  Ctx.Free;
end;

procedure TKorgRelayServer.CleanupStalePairings;
var
  Stale: specialize TList<string>;
  Pair: specialize TPair<string, TKorgRelayPairing>;
  Id: string;
  Now64: Int64;
  Pairing: TKorgRelayPairing;
begin
  Stale := specialize TList<string>.Create;
  try
    Now64 := GetTickCount64;
    FLock.Enter;
    try
      for Pair in FPairings do
        if (not (Assigned(Pair.Value.ContextA) and Assigned(Pair.Value.ContextB))) and
           (Now64 - Pair.Value.CreatedTick > KORG_RELAY_PAIRING_TIMEOUT_MS) then
          Stale.Add(Pair.Key);
      for Id in Stale do
        if FPairings.TryGetValue(Id, Pairing) then
        begin
          if Assigned(Pairing.ContextA) then
            try Pairing.ContextA.Connection.Disconnect(False); except end;
          if Assigned(Pairing.ContextB) then
            try Pairing.ContextB.Connection.Disconnect(False); except end;
          FPairings.Remove(Id);
        end;
    finally
      FLock.Leave;
    end;
    for Id in Stale do
      Log('expired incomplete relay pairing: token ' + Id);
  finally
    Stale.Free;
  end;
end;

end.
