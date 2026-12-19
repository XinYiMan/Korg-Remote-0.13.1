{ ===========================================================================
  Korg.Network.Client
  ---------------------------------------------------------------------------
  TKorgClient: registers with a rendezvous server and negotiates a
  persistent IKorgPeerSession with another registered client, trying, in
  order:

      1. UDP direct (NAT hole punching)
      2. TCP direct (dial the peer's advertised listen port)
      3. Relay (both sides dial a relay server, paired by session token)

  Both the side that calls ConnectToPeerAsync and the side that merely
  receives an unsolicited PEER_INFO push (because someone else looked it
  up) run the exact same symmetric negotiation: both punch, both dial out
  for TCP-direct, both dial the relay. Whichever mechanism completes first
  wins; the loser tears down its own half-open attempt quietly. This makes
  the negotiation logic identical regardless of who "started" it and lets
  either side work around asymmetric NATs/firewalls.

  This is the only unit application code needs to use directly, together
  with Korg.Network.Session's IKorgPeerSession.
  =========================================================================== }
unit Korg.Network.Client;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, Generics.Collections,
  IdGlobal, IdTCPClient, IdTCPServer, IdUDPServer, IdContext, IdSocketHandle,
  IdException, IdStackConsts,
  Korg.Network.Types, Korg.Network.Protocol, Korg.Network.Transport,
  Korg.Network.Session;

type
  TKorgClientStateEvent = procedure(Sender: TObject; AOldState, ANewState: TKorgClientState) of object;
  TKorgClientSessionEvent = procedure(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string) of object;
  TKorgClientErrorEvent = procedure(Sender: TObject; const AMessage: string) of object;
  { v0.3: called on the registering thread just before REGISTER is sent;
    the application fills AAuthData (opaque to the library) for the
    rendezvous server's OnAuthorizeRegistration. }
  { v0.4 (N9): announcement from the rendezvous (control reader thread). }
  TKorgAnnouncementEvent = procedure(Sender: TObject; const ATopic: string;
    const AData: TBytes) of object;
  TKorgBuildRegistrationAuthEvent = procedure(Sender: TObject;
    const ARequestedClientId: string; var AAuthData: TBytes) of object;

  { ------------------------------------------------------------------------
    Marker interface: gives TKorgPendingNegotiation reference-counted
    lifetime. Any code path that has looked a negotiation up by token (the
    table, the negotiation's own worker thread, an inbound peer-listener
    context that just validated a SESSION_HELLO) holds one of these for as
    long as it needs the object; it is only destroyed once every holder has
    let go, which sidesteps manual "who frees it and when" bookkeeping
    entirely. }
  IKorgNegotiationRef = interface
  end;

  TKorgClient = class;
  TKorgPendingNegotiation = class;

  { v0.3: refreshes the registration while registered (see
    KORG_DEFAULT_KEEPALIVE_INTERVAL_MS). }
  TKorgKeepaliveThread = class(TThread)
  private
    FOwner: TKorgClient;
    FWake: TEvent;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgClient);
    destructor Destroy; override;
    procedure Stop;
  end;

  TKorgNegotiationThread = class(TThread)
  private
    FNegRef: IKorgNegotiationRef;   // keeps the negotiation alive for our lifetime
    FNeg: TKorgPendingNegotiation;  // same object, for direct member access
  protected
    procedure Execute; override;
    procedure RunUdpPhase;
    procedure RunTcpDirectPhase;
    procedure RunRelayPhase;
  public
    constructor Create(const ANegRef: IKorgNegotiationRef);
  end;

  { One in-flight attempt to establish a session with a given peer,
    identified by the session token the rendezvous server generated. }
  TKorgPendingNegotiation = class(TInterfacedObject, IKorgNegotiationRef)
  public
    Owner: TKorgClient;
    PeerId: string;
    SessionToken: string;
    PeerInfo: TKorgPeerInfoMsg;
    Lock: TCriticalSection;
    Done: Boolean;
    ResultEvent: TEvent;
    ResultSession: IKorgPeerSession;
    ResultError: string;

    // UDP punch state, updated from the client's central UDP dispatcher
    // (a different thread than the negotiation's own worker thread).
    UdpConfirmedHost: string;
    UdpConfirmedPort: Word;
    UdpGotAnyValidFrame: Boolean;
    UdpSentHello: Boolean;
    UdpPeerConfirmed: Boolean;

    constructor Create(AOwner: TKorgClient; const APeerId, AToken: string);
    destructor Destroy; override;

    { Called by whichever mechanism (UDP/TCP/Relay, either negotiation-
      thread-local or an inbound accept on a different thread) gets there
      first. Returns True if this call actually won; False means someone
      else already completed/failed this negotiation and the caller must
      dispose of its own transport/session. }
    function Complete(ASession: IKorgPeerSession): Boolean;
    function Fail(const AReason: string): Boolean;
    function IsDone: Boolean;

    { Invoked by the client's UDP dispatcher for PUNCH/PUNCH_ACK/
      SESSION_HELLO/SESSION_ACK frames whose token matches this negotiation. }
    procedure HandleUdpFrame(ACommand: TKorgCommand; const AHandshake: TKorgHandshakeMsg;
      const ASourceIP: string; ASourcePort: Word);
  end;

  { Pairs a live TKorgUdpTransport with an interface keeper so it survives
    independently of whatever session currently owns it, for as long as the
    client's demux table (FActiveUdpRoutes) references it. }
  TKorgUdpRoute = class
  public
    Keeper: IKorgTransport;
    Concrete: TKorgUdpTransport;
  end;

  { Small helper letting a synchronous ConnectToPeer() call block until the
    matching asynchronous negotiation resolves, without coupling the
    negotiation object's lifetime to the caller's stack frame. }
  TKorgSyncWaiter = class
  public
    PeerId: string;
    Event: TEvent;
    ResultSession: IKorgPeerSession;
    ResultError: string;
    constructor Create(const APeerId: string);
    destructor Destroy; override;
  end;

  TKorgPeerListenerStage = (plsHandshaking, plsPromoted);

  { Per-connection state for the inbound TCP-direct listener, stashed in
    TIdContext.Data. }
  TKorgPeerListenerCtx = class
  public
    Stage: TKorgPeerListenerStage;
    FramedConn: TKorgFramedConnection; // owned here until promotion
    Transport: TKorgTcpFramedTransport; // owned by the session after promotion; not freed here
    destructor Destroy; override;
  end;

  { ------------------------------------------------------------------------
    TKorgClient }
  TKorgClient = class
  private
    FLock: TCriticalSection;
    FState: TKorgClientState;
    FHadAnySuccessfulSession: Boolean;

    FRendezvousHost: string;
    FRendezvousTcpPort: Word;
    FRendezvousUdpPort: Word;
    FLocalTcpListenPort: Word;
    FSessionOptions: TKorgSessionOptions;
    FDisableUdp: Boolean;
    FDisableTcpDirect: Boolean;
    FRequestedClientId: string;
    FOnBuildRegistrationAuth: TKorgBuildRegistrationAuthEvent;
    FOnAnnouncement: TKorgAnnouncementEvent;

    FClientId: string;
    FControlConn: TKorgFramedConnection;
    FControlReaderThread: TThread;
    FKeepaliveThread: TKorgKeepaliveThread;
    FKeepaliveIntervalMs: Integer;
    FRegisterEvent: TEvent;

    FUdpSocket: TIdUDPServer;
    FPeerListener: TIdTCPServer;

    FPendingByToken: specialize TDictionary<string, IKorgNegotiationRef>;
    FSyncWaiters: specialize TObjectList<TKorgSyncWaiter>;
    FActiveUdpRoutes: specialize TObjectList<TKorgUdpRoute>;
    FNegotiationThreadCount: Integer;
    FNoActiveNegotiationsEvent: TEvent;

    FOnConnectionStateChanged: TKorgClientStateEvent;
    FOnConnected: TKorgClientSessionEvent;
    FOnError: TKorgClientErrorEvent;
    FOnLog: TKorgLogEvent;

    procedure Log(const AMsg: string);
    procedure SetState(ANewState: TKorgClientState);

    // control channel (rendezvous)
    procedure HandleControlFrame(ACommand: TKorgCommand; const APayload: TBytes);
    procedure HandleControlDisconnected(const AReason: string);
    procedure SendControl(ACommand: TKorgCommand; const APayload: TBytes);

    // UDP: rendezvous registration/discovery + peer punching, all
    // demultiplexed over the single shared FUdpSocket.
    procedure HandleUdpSocketRead(AThread: TIdUDPListenerThread; const AData: TIdBytes;
      ABinding: TIdSocketHandle);
    procedure SendUdpRegistration;

    // inbound TCP-direct
    procedure PeerListenerConnect(AContext: TIdContext);
    procedure PeerListenerExecute(AContext: TIdContext);
    procedure PeerListenerDisconnect(AContext: TIdContext);

    procedure StartOrFindNegotiation(const P: TKorgPeerInfoMsg);
    procedure RemoveNegotiationFromTable(const AToken: string);
    function FindPendingNegotiationByToken(const AToken: string; out ARef: IKorgNegotiationRef): TKorgPendingNegotiation;

    procedure RegisterUdpRoute(ARoute: TKorgUdpRoute);

    procedure DoConnected(ASession: IKorgPeerSession; const APeerId: string);
    procedure DoError(const AMessage: string);
    procedure NegotiationStarted;
    procedure NegotiationFinished;
    { v0.3: closes the control connection, the peer listener and the UDP
      socket (nil-safe). Shared by Stop and by a failed Register, which
      used to leave them open and break the next registration attempt. }
    procedure ReleaseResources;
  public
    constructor Create;
    destructor Destroy; override;

    { Must be called before RegisterAsync/Register. ALocalTcpListenPort = 0
      lets the OS pick an ephemeral port for inbound TCP-direct connections. }
    procedure Configure(const ARendezvousHost: string; ARendezvousTcpPort, ARendezvousUdpPort: Word;
      ALocalTcpListenPort: Word = 0);

    procedure RegisterAsync;
    function Register(ATimeoutMs: Integer = KORG_DEFAULT_NEGOTIATION_TIMEOUT_MS): Boolean;

    procedure ConnectToPeerAsync(const APeerId: string);
    function ConnectToPeer(const APeerId: string;
      ATimeoutMs: Integer = KORG_DEFAULT_NEGOTIATION_TIMEOUT_MS): IKorgPeerSession;

    { Stops registration, aborts pending negotiations and releases all
      sockets. Does not close sessions already handed to the application -
      those are owned and closed independently via IKorgPeerSession.Close. }
    procedure Stop;

    function ClientId: string;
    function State: TKorgClientState;

    property SessionOptions: TKorgSessionOptions read FSessionOptions write FSessionOptions;

    { Test-only fallback-forcing switches (see docs/ARCHITECTURE.md,
      "Forcing fallback for testing" and tests/Korg.LocalLoopback.Test.lpr).
      Must be set before RegisterAsync/Register. Disabling UDP forces every
      negotiation this client takes part in down to TCP-direct/relay;
      additionally disabling TCP-direct forces relay only. }
    property DisableUdp: Boolean read FDisableUdp write FDisableUdp;
    { v0.3: stable id to request at registration ('' = random id assigned by
      the server, v0.2 behaviour). Set before RegisterAsync/Register. The
      server refuses it unless its application authorizes the request. }
    property RequestedClientId: string read FRequestedClientId write FRequestedClientId;
    { v0.3: registration refresh period (0 = disabled, test only: the
      rendezvous then drops the client after its TTL). Set before Register. }
    property KeepaliveIntervalMs: Integer read FKeepaliveIntervalMs write FKeepaliveIntervalMs;
    property OnBuildRegistrationAuth: TKorgBuildRegistrationAuthEvent
      read FOnBuildRegistrationAuth write FOnBuildRegistrationAuth;
    property OnAnnouncement: TKorgAnnouncementEvent read FOnAnnouncement write FOnAnnouncement;
    property DisableTcpDirect: Boolean read FDisableTcpDirect write FDisableTcpDirect;
    property OnConnectionStateChanged: TKorgClientStateEvent read FOnConnectionStateChanged write FOnConnectionStateChanged;
    property OnConnected: TKorgClientSessionEvent read FOnConnected write FOnConnected;
    property OnError: TKorgClientErrorEvent read FOnError write FOnError;
    property OnLog: TKorgLogEvent read FOnLog write FOnLog;
  end;

implementation

{ v0.4.1: asks the kernel for KORG_UDP_SOCKET_BUFFER bytes of send and
  receive buffer on every binding of the peer UDP socket. Best effort: a
  refusal (or a capped value) leaves the socket working as before. }
procedure KorgEnlargeUdpBuffers(AServer: TIdUDPServer);
var
  I: Integer;
begin
  for I := 0 to AServer.Bindings.Count - 1 do
  begin
    try
      AServer.Bindings[I].SetSockOpt(Id_SOL_SOCKET, Id_SO_RCVBUF, KORG_UDP_SOCKET_BUFFER);
    except
      // not fatal: the default buffer still works, only with more losses
    end;
    try
      AServer.Bindings[I].SetSockOpt(Id_SOL_SOCKET, Id_SO_SNDBUF, KORG_UDP_SOCKET_BUFFER);
    except
    end;
  end;
end;

{ A tiny outbound-only reader thread for the client's control connection to
  the rendezvous server (the one stream connection in this unit that Indy
  does not drive with its own per-connection thread). }
type
  TKorgControlReaderThread = class(TThread)
  private
    FOwner: TKorgClient;
    FConn: TKorgFramedConnection;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgClient; AConn: TKorgFramedConnection);
  end;

constructor TKorgControlReaderThread.Create(AOwner: TKorgClient; AConn: TKorgFramedConnection);
begin
  inherited Create(True);
  FOwner := AOwner;
  FConn := AConn;
  FreeOnTerminate := False;
end;

procedure TKorgControlReaderThread.Execute;
var
  Frame: TKorgFrame;
begin
  while not Terminated do
  begin
    if not FConn.ReadOneFrame(Frame) then
    begin
      if not Terminated then
        FOwner.HandleControlDisconnected('control connection to rendezvous closed');
      Break;
    end;
    FOwner.HandleControlFrame(Frame.Command, Frame.Payload);
  end;
end;

{ ===========================================================================
  TKorgKeepaliveThread (v0.3)
  =========================================================================== }

constructor TKorgKeepaliveThread.Create(AOwner: TKorgClient);
begin
  FOwner := AOwner;
  FWake := TEvent.Create(nil, True, False, '');
  inherited Create(False);
end;

destructor TKorgKeepaliveThread.Destroy;
begin
  FWake.Free;
  inherited Destroy;
end;

procedure TKorgKeepaliveThread.Stop;
begin
  Terminate;
  FWake.SetEvent;
  WaitFor;
end;

procedure TKorgKeepaliveThread.Execute;
var
  W: TKorgPayloadWriter;
begin
  while not Terminated do
  begin
    if FWake.WaitFor(FOwner.FKeepaliveIntervalMs) = wrSignaled then Break;
    if Terminated then Break;
    if not (FOwner.State in [kcsRegistered, kcsNegotiating, kcsConnected]) then Continue;
    try
      W := TKorgPayloadWriter.Create;
      try
        W.WriteUInt64(UInt64(GetTickCount64));
        FOwner.SendControl(kcPing, W.ToBytes); // the rendezvous answers PONG and refreshes LastSeen
      finally
        W.Free;
      end;
      FOwner.SendUdpRegistration; // refreshes the public UDP endpoint / NAT mapping
    except
      on E: Exception do
        FOwner.Log('keepalive: ' + E.Message);
    end;
  end;
end;

{ ===========================================================================
  TKorgSyncWaiter
  =========================================================================== }

constructor TKorgSyncWaiter.Create(const APeerId: string);
begin
  inherited Create;
  PeerId := APeerId;
  Event := TEvent.Create(nil, True, False, '');
end;

destructor TKorgSyncWaiter.Destroy;
begin
  Event.Free;
  inherited Destroy;
end;

{ ===========================================================================
  TKorgPeerListenerCtx
  =========================================================================== }

destructor TKorgPeerListenerCtx.Destroy;
begin
  FramedConn.Free; // nil after promotion (ownership moved into Transport)
  inherited Destroy;
end;

{ ===========================================================================
  TKorgPendingNegotiation
  =========================================================================== }

constructor TKorgPendingNegotiation.Create(AOwner: TKorgClient; const APeerId, AToken: string);
begin
  inherited Create;
  Owner := AOwner;
  PeerId := APeerId;
  SessionToken := AToken;
  Lock := TCriticalSection.Create;
  ResultEvent := TEvent.Create(nil, True, False, '');
end;

destructor TKorgPendingNegotiation.Destroy;
begin
  ResultEvent.Free;
  Lock.Free;
  inherited Destroy;
end;

function TKorgPendingNegotiation.IsDone: Boolean;
begin
  Lock.Enter;
  try
    Result := Done;
  finally
    Lock.Leave;
  end;
end;

function TKorgPendingNegotiation.Complete(ASession: IKorgPeerSession): Boolean;
begin
  Lock.Enter;
  try
    Result := not Done;
    if Result then
    begin
      Done := True;
      ResultSession := ASession;
    end;
  finally
    Lock.Leave;
  end;
  if Result then
  begin
    Owner.RemoveNegotiationFromTable(SessionToken);
    Owner.DoConnected(ASession, PeerId);
    ResultEvent.SetEvent;
  end;
end;

function TKorgPendingNegotiation.Fail(const AReason: string): Boolean;
begin
  Lock.Enter;
  try
    Result := not Done;
    if Result then
    begin
      Done := True;
      ResultError := AReason;
    end;
  finally
    Lock.Leave;
  end;
  if Result then
  begin
    Owner.RemoveNegotiationFromTable(SessionToken);
    Owner.DoError(Format('connection to %s failed: %s', [PeerId, AReason]));
    ResultEvent.SetEvent;
  end;
end;

procedure TKorgPendingNegotiation.HandleUdpFrame(ACommand: TKorgCommand;
  const AHandshake: TKorgHandshakeMsg; const ASourceIP: string; ASourcePort: Word);
var
  NeedSendHello, NeedSendAck: Boolean;
  Reply: TKorgHandshakeMsg;
begin
  if AHandshake.SessionToken <> SessionToken then Exit; // spoofed/stale token: ignore

  NeedSendHello := False;
  NeedSendAck := False;
  Lock.Enter;
  try
    UdpConfirmedHost := ASourceIP;
    UdpConfirmedPort := ASourcePort;
    if not UdpGotAnyValidFrame then
    begin
      UdpGotAnyValidFrame := True;
      if not UdpSentHello then
      begin
        UdpSentHello := True;
        NeedSendHello := True;
      end;
    end;
    if ACommand in [kcSessionHello, kcSessionAck] then
      UdpPeerConfirmed := True;
    if ACommand = kcSessionHello then
      NeedSendAck := True;
  finally
    Lock.Leave;
  end;

  Reply.SessionToken := SessionToken;
  Reply.ClientId := Owner.ClientId;
  if NeedSendHello then
    Owner.FUdpSocket.SendBuffer(ASourceIP, ASourcePort, KorgEncodeFrame(kcSessionHello, KorgEncodeHandshake(Reply)));
  if NeedSendAck then
    Owner.FUdpSocket.SendBuffer(ASourceIP, ASourcePort, KorgEncodeFrame(kcSessionAck, KorgEncodeHandshake(Reply)));
end;

{ ===========================================================================
  TKorgNegotiationThread
  =========================================================================== }

constructor TKorgNegotiationThread.Create(const ANegRef: IKorgNegotiationRef);
begin
  inherited Create(True);
  FNegRef := ANegRef;
  FNeg := ANegRef as TKorgPendingNegotiation;
  FreeOnTerminate := True;
end;

procedure TKorgNegotiationThread.RunUdpPhase;
var
  Deadline: Int64;
  Hs: TKorgHandshakeMsg;
  Wire: TBytes;
  TargetHost: string;
  TargetPort: Word;
  Ready: Boolean;
  Transport: TKorgUdpTransport;
  Route: TKorgUdpRoute;
  Session: IKorgPeerSession;
begin
  if FNeg.IsDone then Exit;
  if not Assigned(FNeg.Owner.FUdpSocket) then Exit; // UDP disabled locally (DisableUdp, or setup failed)
  if (FNeg.PeerInfo.UdpHost = '') or (FNeg.PeerInfo.UdpPort = 0) then Exit; // peer advertised no UDP endpoint

  Hs.SessionToken := FNeg.SessionToken;
  Hs.ClientId := FNeg.Owner.ClientId;
  Wire := KorgEncodeHandshake(Hs);

  Deadline := GetTickCount64 + KORG_DEFAULT_PUNCH_TIMEOUT_MS;
  while (not Terminated) and (not FNeg.IsDone) and (GetTickCount64 < Deadline) do
  begin
    FNeg.Lock.Enter;
    try
      if FNeg.UdpConfirmedHost <> '' then
      begin
        TargetHost := FNeg.UdpConfirmedHost;
        TargetPort := FNeg.UdpConfirmedPort;
      end
      else
      begin
        TargetHost := FNeg.PeerInfo.UdpHost;
        TargetPort := FNeg.PeerInfo.UdpPort;
      end;
      Ready := FNeg.UdpPeerConfirmed;
    finally
      FNeg.Lock.Leave;
    end;
    if Ready then Break;

    try
      FNeg.Owner.FUdpSocket.SendBuffer(TargetHost, TargetPort, KorgEncodeFrame(kcPunch, Wire));
    except
      // best-effort: a transient send failure just means this punch is lost
    end;
    Sleep(KORG_DEFAULT_PUNCH_INTERVAL_MS);
  end;

  FNeg.Lock.Enter;
  try
    Ready := FNeg.UdpPeerConfirmed;
    TargetHost := FNeg.UdpConfirmedHost;
    TargetPort := FNeg.UdpConfirmedPort;
  finally
    FNeg.Lock.Leave;
  end;
  if not Ready or FNeg.IsDone then Exit;

  Transport := TKorgUdpTransport.Create(FNeg.Owner.FUdpSocket, False, TargetHost, TargetPort, False);
  Route := TKorgUdpRoute.Create;
  Route.Keeper := Transport;
  Route.Concrete := Transport;
  Session := KorgCreateAndStartSession(Transport, FNeg.PeerId, FNeg.Owner.FSessionOptions);
  if FNeg.Complete(Session) then
    FNeg.Owner.RegisterUdpRoute(Route)
  else
  begin
    Session.Close;
    Route.Free;
  end;
end;

procedure TKorgNegotiationThread.RunTcpDirectPhase;
var
  Client: TIdTCPClient;
  Conn: TKorgFramedConnection;
  Hs, PeerHs: TKorgHandshakeMsg;
  Frame: TKorgFrame;
  Transport: TKorgTcpFramedTransport;
  Session: IKorgPeerSession;
  Deadline: Int64;
begin
  if FNeg.IsDone then Exit;
  if FNeg.Owner.FDisableTcpDirect then Exit; // TCP-direct disabled locally (test-only)
  if (FNeg.PeerInfo.TcpHost = '') or (FNeg.PeerInfo.TcpPort = 0) then Exit;

  // Deterministic tie-break: both sides know both ClientIds, so only the
  // side whose id sorts first actually dials out; the other side only
  // ever accepts. Without this, both sides dialing each other independently
  // can each "win" a DIFFERENT physical TCP connection for the SAME token
  // (one via its own outbound dial, the other via its inbound accept) -
  // and since a connection that is a "loser" from one side's perspective
  // gets disconnected, it can rip away a connection the OTHER side had
  // already committed to as its winner. Only ever making one side dial
  // removes the ambiguity entirely (the accepting side's listener is
  // always running regardless of this check).
  if FNeg.Owner.ClientId >= FNeg.PeerId then
  begin
    // We are the accepting side: give our own peer listener a fair chance
    // to complete the pairing (via the peer's inbound dial) before this
    // thread falls through to the relay phase - otherwise a slow dial can
    // lose to a needless relay attempt purely on timing.
    Deadline := GetTickCount64 + KORG_DEFAULT_TCP_CONNECT_TIMEOUT_MS;
    while (not FNeg.IsDone) and (GetTickCount64 < Deadline) do
      Sleep(100);
    Exit;
  end;

  Client := nil;
  Conn := nil;
  try
    try
      Client := KorgDialTcp(FNeg.PeerInfo.TcpHost, FNeg.PeerInfo.TcpPort, KORG_DEFAULT_TCP_CONNECT_TIMEOUT_MS);
    except
      Exit; // could not reach the peer directly: fall through to relay
    end;
    Client.IOHandler.ReadTimeout := KORG_DEFAULT_TCP_CONNECT_TIMEOUT_MS;
    Conn := TKorgFramedConnection.Create(Client, True);

    Hs.SessionToken := FNeg.SessionToken;
    Hs.ClientId := FNeg.Owner.ClientId;
    if not Conn.WriteFrame(kcSessionHello, KorgEncodeHandshake(Hs)) then Exit;
    if not Conn.ReadOneFrame(Frame) then Exit;
    if Frame.Command <> kcSessionAck then Exit;
    if not KorgDecodeHandshake(Frame.Payload, PeerHs) then Exit;
    if PeerHs.SessionToken <> FNeg.SessionToken then Exit;

    Client.IOHandler.ReadTimeout := -1;
    Transport := TKorgTcpFramedTransport.Create(Conn, kcmTcpDirect, True);
    Conn := nil; // ownership moved into Transport
    Session := KorgCreateAndStartSession(Transport, FNeg.PeerId, FNeg.Owner.FSessionOptions);
    if not FNeg.Complete(Session) then
      Session.Close;
  finally
    Conn.Free; // nil if ownership was already transferred
  end;
end;

procedure TKorgNegotiationThread.RunRelayPhase;
var
  Client: TIdTCPClient;
  Conn: TKorgFramedConnection;
  Hs: TKorgHandshakeMsg;
  Frame: TKorgFrame;
  Transport: TKorgTcpFramedTransport;
  Session: IKorgPeerSession;
begin
  if FNeg.IsDone then Exit;
  if (FNeg.PeerInfo.RelayHost = '') or (FNeg.PeerInfo.RelayPort = 0) then Exit;

  Client := nil;
  Conn := nil;
  try
    try
      Client := KorgDialTcp(FNeg.PeerInfo.RelayHost, FNeg.PeerInfo.RelayPort, KORG_DEFAULT_TCP_CONNECT_TIMEOUT_MS);
    except
      Exit;
    end;
    Client.IOHandler.ReadTimeout := KORG_DEFAULT_NEGOTIATION_TIMEOUT_MS;
    Conn := TKorgFramedConnection.Create(Client, True);

    Hs.SessionToken := FNeg.SessionToken;
    Hs.ClientId := FNeg.Owner.ClientId;
    if not Conn.WriteFrame(kcRelayConnect, KorgEncodeHandshake(Hs)) then Exit;
    if not Conn.ReadOneFrame(Frame) then Exit;
    if Frame.Command <> kcRelayReady then Exit;

    Client.IOHandler.ReadTimeout := -1;
    Transport := TKorgTcpFramedTransport.Create(Conn, kcmRelay, True);
    Conn := nil;
    Session := KorgCreateAndStartSession(Transport, FNeg.PeerId, FNeg.Owner.FSessionOptions);
    if not FNeg.Complete(Session) then
      Session.Close;
  finally
    Conn.Free;
  end;
end;

procedure TKorgNegotiationThread.Execute;
begin
  try
    RunUdpPhase;
    if not FNeg.IsDone then RunTcpDirectPhase;
    if not FNeg.IsDone then RunRelayPhase;
    if not FNeg.IsDone then
      FNeg.Fail('all connection methods (UDP direct, TCP direct, relay) failed or timed out');
  except
    on E: Exception do
      if not FNeg.IsDone then
        FNeg.Fail('negotiation error: ' + E.Message);
  end;
  FNeg.Owner.NegotiationFinished;
  // FNegRef is released when this thread object is destroyed
  // (FreeOnTerminate = True): the negotiation object itself stays alive
  // only as long as something still references it.
end;

{ ===========================================================================
  TKorgClient
  =========================================================================== }

constructor TKorgClient.Create;
begin
  FKeepaliveIntervalMs := KORG_DEFAULT_KEEPALIVE_INTERVAL_MS;
  inherited Create;
  FLock := TCriticalSection.Create;
  FState := kcsDisconnected;
  FSessionOptions := KorgDefaultSessionOptions;
  FRegisterEvent := TEvent.Create(nil, True, False, '');
  FNoActiveNegotiationsEvent := TEvent.Create(nil, True, True, '');
  FPendingByToken := specialize TDictionary<string, IKorgNegotiationRef>.Create;
  FSyncWaiters := specialize TObjectList<TKorgSyncWaiter>.Create(True);
  FActiveUdpRoutes := specialize TObjectList<TKorgUdpRoute>.Create(True);
end;

destructor TKorgClient.Destroy;
begin
  Stop;
  FActiveUdpRoutes.Free;
  FSyncWaiters.Free;
  FPendingByToken.Free;
  FNoActiveNegotiationsEvent.Free;
  FRegisterEvent.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKorgClient.Log(const AMsg: string);
begin
  if Assigned(FOnLog) then FOnLog(Self, AMsg);
end;

function TKorgClient.ClientId: string;
begin
  FLock.Enter;
  try
    Result := FClientId;
  finally
    FLock.Leave;
  end;
end;

function TKorgClient.State: TKorgClientState;
begin
  FLock.Enter;
  try
    Result := FState;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgClient.SetState(ANewState: TKorgClientState);
var
  OldState: TKorgClientState;
  Valid: Boolean;
begin
  FLock.Enter;
  try
    OldState := FState;
    Valid := (OldState = ANewState) or KorgIsValidStateTransition(OldState, ANewState);
    if Valid then FState := ANewState;
  finally
    FLock.Leave;
  end;
  if not Valid then
  begin
    Log(Format('ignored invalid client state transition %d -> %d', [Ord(OldState), Ord(ANewState)]));
    Exit;
  end;
  if OldState <> ANewState then
  begin
    Log(Format('client state: %d -> %d', [Ord(OldState), Ord(ANewState)]));
    if Assigned(FOnConnectionStateChanged) then
      FOnConnectionStateChanged(Self, OldState, ANewState);
  end;
end;

procedure TKorgClient.Configure(const ARendezvousHost: string; ARendezvousTcpPort,
  ARendezvousUdpPort: Word; ALocalTcpListenPort: Word);
begin
  if State <> kcsDisconnected then
    raise EKorgNetworkException.Create('Configure must be called before RegisterAsync');
  FRendezvousHost := ARendezvousHost;
  FRendezvousTcpPort := ARendezvousTcpPort;
  FRendezvousUdpPort := ARendezvousUdpPort;
  FLocalTcpListenPort := ALocalTcpListenPort;
end;

procedure TKorgClient.RegisterAsync;
var
  Hello: TKorgHelloMsg;
  Reg: TKorgRegisterMsg;
  ListenPort: Word;
begin
  if State <> kcsDisconnected then
    raise EKorgNetworkException.Create('RegisterAsync called while already registering/registered');
  SetState(kcsConnecting);
  FRegisterEvent.ResetEvent;

  ListenPort := 0;
  try
    if not FDisableUdp then
    begin
      FUdpSocket := TIdUDPServer.Create(nil);
      FUdpSocket.DefaultPort := 0;
      // Indy's default receive buffer is 8 KiB (ID_UDP_BUFFERSIZE): larger
      // datagrams (e.g. 32 KiB file chunks) would be silently truncated and
      // then dropped as malformed. Size it for the largest datagram we send.
      FUdpSocket.BufferSize := KORG_MAX_UDP_DATAGRAM + 1024;
      FUdpSocket.ThreadedEvent := True;
      FUdpSocket.OnUDPRead := @HandleUdpSocketRead;
      FUdpSocket.Active := True;
      KorgEnlargeUdpBuffers(FUdpSocket);
    end;

    if not FDisableTcpDirect then
    begin
      FPeerListener := TIdTCPServer.Create(nil);
      FPeerListener.DefaultPort := FLocalTcpListenPort;
      FPeerListener.OnConnect := @PeerListenerConnect;
      FPeerListener.OnExecute := @PeerListenerExecute;
      FPeerListener.OnDisconnect := @PeerListenerDisconnect;
      FPeerListener.Active := True;
      if FPeerListener.Bindings.Count > 0 then
        ListenPort := FPeerListener.Bindings[0].Port;
    end;

    FControlConn := TKorgFramedConnection.Create(
      KorgDialTcp(FRendezvousHost, FRendezvousTcpPort, KORG_DEFAULT_TCP_CONNECT_TIMEOUT_MS), True);
    FControlReaderThread := TKorgControlReaderThread.Create(Self, FControlConn);
    FControlReaderThread.Start;

    Hello.ClientVersion := KORG_LIBRARY_VERSION;
    SendControl(kcHello, KorgEncodeHello(Hello));

    Reg.RequestedTcpPort := ListenPort;
    Reg.RequestedClientId := FRequestedClientId;
    Reg.AuthData := nil;
    if Assigned(FOnBuildRegistrationAuth) then
      FOnBuildRegistrationAuth(Self, Reg.RequestedClientId, Reg.AuthData);
    SendControl(kcRegister, KorgEncodeRegister(Reg));
  except
    on E: Exception do
    begin
      SetState(kcsDisconnected);
      FRegisterEvent.SetEvent;
      DoError('registration failed: ' + E.Message);
    end;
  end;
end;

function TKorgClient.Register(ATimeoutMs: Integer): Boolean;
begin
  RegisterAsync;
  if State = kcsConnecting then
    FRegisterEvent.WaitFor(ATimeoutMs);
  Result := State = kcsRegistered;
  if not Result then
  begin
    if State = kcsConnecting then
    begin
      SetState(kcsDisconnected);
      DoError('registration timed out or refused');
    end;
    // v0.3: release what the failed attempt opened, so Register can be
    // called again on the same client (e.g. after the server refused it).
    if State = kcsDisconnected then
      ReleaseResources;
  end;
end;

procedure TKorgClient.SendControl(ACommand: TKorgCommand; const APayload: TBytes);
begin
  if Assigned(FControlConn) then
    FControlConn.WriteFrame(ACommand, APayload);
end;

procedure TKorgClient.HandleControlDisconnected(const AReason: string);
begin
  if State in [kcsRegistered, kcsNegotiating, kcsConnected] then
  begin
    SetState(kcsDisconnected);
    DoError('lost connection to rendezvous: ' + AReason);
  end;
  FRegisterEvent.SetEvent;
end;

procedure TKorgClient.HandleControlFrame(ACommand: TKorgCommand; const APayload: TBytes);
var
  Ack: TKorgRegisterAckMsg;
  PeerInfo: TKorgPeerInfoMsg;
  Err: TKorgErrorMsg;
  I: Integer;
  Waiter: TKorgSyncWaiter;
  Announce: TKorgAnnounceMsg;
begin
  case ACommand of
    kcRegisterAck:
      begin
        if not KorgDecodeRegisterAck(APayload, Ack) then Exit;
        FLock.Enter;
        try
          FClientId := Ack.ClientId;
        finally
          FLock.Leave;
        end;
        SetState(kcsRegistered);
        FRegisterEvent.SetEvent;
        SendUdpRegistration;
        // v0.3: keep the registration (and the NAT mapping) alive
        if (FKeepaliveIntervalMs > 0) and not Assigned(FKeepaliveThread) then
          FKeepaliveThread := TKorgKeepaliveThread.Create(Self);
      end;
    kcPeerInfo:
      begin
        if not KorgDecodePeerInfo(APayload, PeerInfo) then Exit;
        StartOrFindNegotiation(PeerInfo);
      end;
    kcError:
      begin
        if not KorgDecodeError(APayload, Err) then Exit;
        Waiter := nil;
        FLock.Enter;
        try
          for I := 0 to FSyncWaiters.Count - 1 do
            if FSyncWaiters[I].PeerId = Err.Context then
            begin
              Waiter := FSyncWaiters[I];
              Break;
            end;
        finally
          FLock.Leave;
        end;
        if Assigned(Waiter) then
        begin
          Waiter.ResultError := Err.Message;
          Waiter.Event.SetEvent;
        end;
        DoError(Err.Message);
        if State = kcsConnecting then
          FRegisterEvent.SetEvent;
      end;
    kcPing:
      SendControl(kcPong, APayload);
    kcAnnounce:
      if KorgDecodeAnnounce(APayload, Announce) and Assigned(FOnAnnouncement) then
        try
          FOnAnnouncement(Self, Announce.Topic, Announce.Data);
        except
          on E: Exception do
            Log('announcement handler: ' + E.Message); // never ends the control reader
        end;
    kcClose:
      HandleControlDisconnected('rendezvous server closed the control channel');
  else
    // ignore anything else on the control channel
  end;
end;

procedure TKorgClient.SendUdpRegistration;
var
  W: TKorgPayloadWriter;
  Wire: TBytes;
  I: Integer;
  Id: string;
begin
  Id := ClientId;
  if (Id = '') or not Assigned(FUdpSocket) then Exit;
  W := TKorgPayloadWriter.Create;
  try
    W.WriteString(Id);
    Wire := KorgEncodeFrame(kcHello, W.ToBytes);
  finally
    W.Free;
  end;
  // UDP is unreliable: a few short-spaced sends make reflexive-endpoint
  // registration with the rendezvous server robust against one lost packet.
  for I := 1 to 3 do
  begin
    try
      FUdpSocket.SendBuffer(FRendezvousHost, FRendezvousUdpPort, Wire);
    except
      // best-effort: registration will simply be retried by the caller if needed
    end;
    if I < 3 then Sleep(150);
  end;
end;

procedure TKorgClient.HandleUdpSocketRead(AThread: TIdUDPListenerThread; const AData: TIdBytes;
  ABinding: TIdSocketHandle);
var
  SourceIP: string;
  SourcePort: Word;
  RawBytes: TBytes;
  MatchedRoute: TKorgUdpRoute;
  I: Integer;
  Frame: TKorgFrame;
  Hs: TKorgHandshakeMsg;
  NegRef: IKorgNegotiationRef;
  Neg: TKorgPendingNegotiation;
  R: TKorgPayloadReader;
begin
  SourceIP := ABinding.PeerIP;
  SourcePort := ABinding.PeerPort;
  RawBytes := TBytes(AData);

  // Pass 1: does this belong to an already-established UDP session?
  MatchedRoute := nil;
  FLock.Enter;
  try
    for I := FActiveUdpRoutes.Count - 1 downto 0 do
    begin
      if not FActiveUdpRoutes[I].Concrete.GetConnected then
      begin
        FActiveUdpRoutes.Delete(I); // lazy prune of closed sessions
        Continue;
      end;
      if FActiveUdpRoutes[I].Concrete.MatchesSource(SourceIP, SourcePort) then
      begin
        MatchedRoute := FActiveUdpRoutes[I];
        Break;
      end;
    end;
  finally
    FLock.Leave;
  end;
  if Assigned(MatchedRoute) then
  begin
    MatchedRoute.Concrete.InjectDatagram(RawBytes, SourceIP, SourcePort);
    Exit;
  end;

  // Pass 2: rendezvous registration/discovery traffic or a punch-phase
  // handshake frame for a pending negotiation.
  if not KorgDecodeSingleFrame(RawBytes, Length(RawBytes), Frame) then Exit;

  case Frame.Command of
    kcRegisterAck:
      begin
        // Server echoing back our observed public UDP endpoint - purely
        // informational for v0.2 (logged; a future version could expose it).
        R := TKorgPayloadReader.Create(Frame.Payload);
        try
          Log(Format('rendezvous reports our public UDP endpoint as %s:%d',
            [R.ReadString, R.ReadUInt16]));
        finally
          R.Free;
        end;
      end;
    kcPunch, kcPunchAck, kcSessionHello, kcSessionAck:
      begin
        if not KorgDecodeHandshake(Frame.Payload, Hs) then Exit;
        Neg := FindPendingNegotiationByToken(Hs.SessionToken, NegRef);
        if Assigned(Neg) then
          Neg.HandleUdpFrame(Frame.Command, Hs, SourceIP, SourcePort);
      end;
  else
    // unexpected command on the UDP control channel: ignore
  end;
end;

procedure TKorgClient.StartOrFindNegotiation(const P: TKorgPeerInfoMsg);
var
  Neg: TKorgPendingNegotiation;
  NegRef: IKorgNegotiationRef;
  Thread: TKorgNegotiationThread;
  AlreadyExists: Boolean;
begin
  Neg := nil;
  FLock.Enter;
  try
    AlreadyExists := FPendingByToken.ContainsKey(P.SessionToken);
    if not AlreadyExists then
    begin
      Neg := TKorgPendingNegotiation.Create(Self, P.ClientId, P.SessionToken);
      Neg.PeerInfo := P;
      NegRef := Neg;
      FPendingByToken.Add(P.SessionToken, NegRef);
    end;
  finally
    FLock.Leave;
  end;
  if AlreadyExists then Exit;

  if State in [kcsRegistered, kcsConnected] then
    SetState(kcsNegotiating);

  NegotiationStarted;
  Thread := TKorgNegotiationThread.Create(NegRef);
  Thread.Start;
end;

procedure TKorgClient.RemoveNegotiationFromTable(const AToken: string);
var
  IsEmpty: Boolean;
begin
  FLock.Enter;
  try
    FPendingByToken.Remove(AToken);
    IsEmpty := FPendingByToken.Count = 0;
  finally
    FLock.Leave;
  end;
  if IsEmpty and (State = kcsNegotiating) then
  begin
    if FHadAnySuccessfulSession then
      SetState(kcsConnected)
    else
      SetState(kcsRegistered);
  end;
end;

function TKorgClient.FindPendingNegotiationByToken(const AToken: string;
  out ARef: IKorgNegotiationRef): TKorgPendingNegotiation;
begin
  FLock.Enter;
  try
    if FPendingByToken.TryGetValue(AToken, ARef) then
      Result := ARef as TKorgPendingNegotiation
    else
      Result := nil;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgClient.RegisterUdpRoute(ARoute: TKorgUdpRoute);
begin
  FLock.Enter;
  try
    FActiveUdpRoutes.Add(ARoute);
  finally
    FLock.Leave;
  end;
end;

procedure TKorgClient.NegotiationStarted;
begin
  FLock.Enter;
  try
    Inc(FNegotiationThreadCount);
    FNoActiveNegotiationsEvent.ResetEvent;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgClient.NegotiationFinished;
var
  NowIdle: Boolean;
begin
  FLock.Enter;
  try
    Dec(FNegotiationThreadCount);
    NowIdle := FNegotiationThreadCount <= 0;
  finally
    FLock.Leave;
  end;
  if NowIdle then
    FNoActiveNegotiationsEvent.SetEvent;
end;

procedure TKorgClient.DoConnected(ASession: IKorgPeerSession; const APeerId: string);
var
  I: Integer;
  Waiter: TKorgSyncWaiter;
begin
  FLock.Enter;
  try
    FHadAnySuccessfulSession := True;
    Waiter := nil;
    for I := 0 to FSyncWaiters.Count - 1 do
      if FSyncWaiters[I].PeerId = APeerId then
      begin
        Waiter := FSyncWaiters[I];
        Break;
      end;
  finally
    FLock.Leave;
  end;
  if Assigned(Waiter) then
  begin
    Waiter.ResultSession := ASession;
    Waiter.Event.SetEvent;
  end;
  Log('connected to peer ' + APeerId);
  if Assigned(FOnConnected) then
    FOnConnected(Self, ASession, APeerId);
end;

procedure TKorgClient.DoError(const AMessage: string);
begin
  Log('error: ' + AMessage);
  if Assigned(FOnError) then
    FOnError(Self, AMessage);
end;

procedure TKorgClient.ConnectToPeerAsync(const APeerId: string);
var
  Lookup: TKorgPeerLookupMsg;
begin
  if not (State in [kcsRegistered, kcsNegotiating, kcsConnected]) then
    raise EKorgConnectionException.Create('ConnectToPeerAsync requires the client to be registered first');
  Lookup.TargetClientId := APeerId;
  SendControl(kcPeerLookup, KorgEncodePeerLookup(Lookup));
end;

function TKorgClient.ConnectToPeer(const APeerId: string; ATimeoutMs: Integer): IKorgPeerSession;
var
  Waiter: TKorgSyncWaiter;
begin
  Waiter := TKorgSyncWaiter.Create(APeerId);
  FLock.Enter;
  try
    FSyncWaiters.Add(Waiter);
  finally
    FLock.Leave;
  end;
  try
    ConnectToPeerAsync(APeerId);
    Waiter.Event.WaitFor(ATimeoutMs);
    if Assigned(Waiter.ResultSession) then
      Result := Waiter.ResultSession
    else if Waiter.ResultError <> '' then
      raise EKorgConnectionException.CreateFmt('Failed to connect to %s: %s', [APeerId, Waiter.ResultError])
    else
      raise EKorgConnectionException.CreateFmt('Timed out connecting to %s', [APeerId]);
  finally
    FLock.Enter;
    try
      FSyncWaiters.Remove(Waiter);
    finally
      FLock.Leave;
    end;
  end;
end;

{ ---- Inbound TCP-direct peer listener -------------------------------------- }

procedure TKorgClient.PeerListenerConnect(AContext: TIdContext);
var
  Ctx: TKorgPeerListenerCtx;
begin
  Ctx := TKorgPeerListenerCtx.Create;
  Ctx.Stage := plsHandshaking;
  Ctx.FramedConn := TKorgFramedConnection.Create(AContext.Connection, False);
  AContext.Data := Ctx;
end;

procedure TKorgClient.PeerListenerExecute(AContext: TIdContext);
var
  Ctx: TKorgPeerListenerCtx;
  Frame: TKorgFrame;
  Hs, Reply: TKorgHandshakeMsg;
  NegRef: IKorgNegotiationRef;
  Neg: TKorgPendingNegotiation;
  Transport: TKorgTcpFramedTransport;
  Session: IKorgPeerSession;
begin
  Ctx := TKorgPeerListenerCtx(AContext.Data);
  case Ctx.Stage of
    plsHandshaking:
      begin
        if not Ctx.FramedConn.ReadOneFrame(Frame) then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;
        if Frame.Command <> kcSessionHello then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;
        if not KorgDecodeHandshake(Frame.Payload, Hs) then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;
        Neg := FindPendingNegotiationByToken(Hs.SessionToken, NegRef);
        if not Assigned(Neg) then
        begin
          AContext.Connection.Disconnect; // unknown/expired token
          Exit;
        end;

        Reply.SessionToken := Hs.SessionToken;
        Reply.ClientId := ClientId;
        if not Ctx.FramedConn.WriteFrame(kcSessionAck, KorgEncodeHandshake(Reply)) then
        begin
          AContext.Connection.Disconnect;
          Exit;
        end;

        Transport := TKorgTcpFramedTransport.Create(Ctx.FramedConn, kcmTcpDirect, False);
        Ctx.FramedConn := nil; // ownership moved into Transport
        Ctx.Transport := Transport;
        Session := KorgCreateAndStartSession(Transport, Neg.PeerId, FSessionOptions);
        if Neg.Complete(Session) then
          Ctx.Stage := plsPromoted
        else
        begin
          Session.Close;
          AContext.Connection.Disconnect;
        end;
      end;
    plsPromoted:
      if not Ctx.Transport.PumpOnce then
        AContext.Connection.Disconnect;
  end;
end;

procedure TKorgClient.PeerListenerDisconnect(AContext: TIdContext);
var
  Ctx: TKorgPeerListenerCtx;
begin
  Ctx := TKorgPeerListenerCtx(AContext.Data);
  AContext.Data := nil;
  Ctx.Free;
end;

procedure TKorgClient.ReleaseResources;
begin
  // 1. the control reader (it is the thread that starts the keepalive)
  if Assigned(FControlReaderThread) then
  begin
    FControlReaderThread.Terminate;
    if Assigned(FControlConn) then
      FControlConn.Disconnect;
    FControlReaderThread.WaitFor;
    FreeAndNil(FControlReaderThread);
  end;
  // 2. the keepalive (it writes on the control connection)
  if Assigned(FKeepaliveThread) then
  begin
    FKeepaliveThread.Stop;
    FreeAndNil(FKeepaliveThread);
  end;
  // 3. the connection itself
  FreeAndNil(FControlConn);

  if Assigned(FPeerListener) then
  begin
    try
      FPeerListener.Active := False;
    except
      // best-effort
    end;
    FreeAndNil(FPeerListener);
  end;

  if Assigned(FUdpSocket) then
  begin
    try
      FUdpSocket.Active := False;
    except
      // best-effort
    end;
    FreeAndNil(FUdpSocket);
  end;

  FLock.Enter;
  try
    FActiveUdpRoutes.Clear;
    FPendingByToken.Clear;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgClient.Stop;
begin
  if State = kcsDisconnected then
  begin
    // v0.3: a failed or lost registration may still hold sockets/threads
    ReleaseResources;
    Exit;
  end;
  SetState(kcsStopping);

  FNoActiveNegotiationsEvent.WaitFor(KORG_DEFAULT_NEGOTIATION_TIMEOUT_MS + 2000);

  ReleaseResources;

  SetState(kcsDisconnected);
end;

end.
