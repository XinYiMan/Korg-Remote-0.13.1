{ ===========================================================================
  Korg.Network.Rendezvous
  ---------------------------------------------------------------------------
  TKorgRendezvousServer: the coordination point clients use to find each
  other.

  TCP (control channel, one persistent connection per client):
      HELLO        - version handshake (informational)
      REGISTER     - client asks for a ClientId, advertises its local TCP
                     listen port (for TCP-direct)
      REGISTER_ACK - server assigns "KORG-XXXXXX"
      PEER_LOOKUP  - client asks to be connected to another ClientId
      PEER_INFO    - server's reply to the lookup AND a push sent to the
                     OTHER client describing the requester - this is what
                     makes the coordination genuinely bidirectional (see
                     docs/ARCHITECTURE.md, "Peer coordination"): both sides
                     receive the same session token without either of them
                     asking the server twice.

  UDP (registration / NAT endpoint discovery):
      A client that already has a TCP-assigned ClientId sends a HELLO
      datagram carrying that id; the server records the *source* address
      of that datagram as the client's public UDP endpoint (classic STUN-
      like reflexive discovery) and echoes it back in a REGISTER_ACK
      datagram so the client also learns its own public mapping.

  The server keeps an in-memory table of registered clients, protected by
  a critical section, with TTL-based expiry so a client that vanishes
  without a clean disconnect does not linger forever.
  =========================================================================== }
unit Korg.Network.Rendezvous;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, Generics.Collections,
  IdGlobal, IdTCPServer, IdUDPServer, IdContext, IdSocketHandle,
  Korg.Network.Types, Korg.Network.Protocol, Korg.Network.Transport;

type
  { One registered client, as tracked by the rendezvous server. }
  TKorgRegisteredClient = class
  public
    ClientId: string;
    TcpHost: string;
    TcpPort: Word;      // the client's advertised inbound TCP-direct port (0 = none)
    UdpHost: string;
    UdpPort: Word;
    LastSeenTcp: Int64;
    LastSeenUdp: Int64;
    RetiredAt: Int64;    // tick when removed from the table (0 = live)
    ClientVersion: string; // from HELLO (v0.4)
    Context: TIdContext; // live control connection; nil once disconnected
    WriteLock: TCriticalSection; // serializes writes to Context from other clients' threads
    constructor Create;
    destructor Destroy; override;
  end;

  { v0.3: application hooks. The library stays free of cryptography: it
    only hands the opaque AuthData of a REGISTER to the application, which
    decides. Both handlers run on the registering/looking-up client's own
    Indy connection thread and must be thread-safe and quick. }
  TKorgAuthorizeRegistrationEvent = procedure(Sender: TObject;
    const ARequestedClientId: string; const AAuthData: TBytes; const APeerIP: string;
    var AAllow: Boolean; var AReason: string) of object;
  TKorgAuthorizeLookupEvent = procedure(Sender: TObject;
    const ARequesterId, ATargetId: string;
    var AAllow: Boolean; var AReason: string) of object;

  TKorgRendezvousServer = class
  private
    FLock: TCriticalSection;
    FTcpPort: Word;
    FUdpPort: Word;
    FRelayHost: string;
    FRelayPort: Word;
    FTcpServer: TIdTCPServer;
    FUdpServer: TIdUDPServer;
    FClients: specialize TObjectDictionary<string, TKorgRegisteredClient>;
    FCleanupThread: TThread;
    FActive: Boolean;
    FOnLog: TKorgLogEvent;
    FOnAuthorizeRegistration: TKorgAuthorizeRegistrationEvent;
    FOnAuthorizeLookup: TKorgAuthorizeLookupEvent;
    FAllowUnverifiedClientIds: Boolean;
    FClientTtlSeconds: Integer;
    FAnnounceLock: TCriticalSection;
    FAnnouncements: specialize TDictionary<string, TBytes>;
    { Client records replaced by a re-registration of the same id, or removed
      on disconnect/expiry. Another connection thread may still hold a
      pointer it obtained under FLock (e.g. a lookup in progress), so they
      are freed only after a grace period by the cleanup sweep. }
    FRetired: specialize TObjectList<TKorgRegisteredClient>;
    procedure RetireLocked(AClient: TKorgRegisteredClient);
    procedure FreeRetired(AForce: Boolean);
    procedure SendAnnouncement(AClient: TKorgRegisteredClient; const ATopic: string; const AData: TBytes);

    procedure Log(const AMsg: string);
    function GenerateUniqueClientId: string;

    procedure TcpConnect(AContext: TIdContext);
    procedure TcpExecute(AContext: TIdContext);
    procedure TcpDisconnect(AContext: TIdContext);
    procedure UdpRead(AThread: TIdUDPListenerThread; const AData: TIdBytes; ABinding: TIdSocketHandle);

    procedure HandleRegister(AContext: TIdContext; const APayload: TBytes);
    procedure HandlePeerLookup(AContext: TIdContext; const APayload: TBytes);
    procedure SendErrorTo(AContext: TIdContext; ACode: Word; const AMessage, AContextTag: string);
    procedure PushPeerInfo(AClient: TKorgRegisteredClient; const AAbout: TKorgRegisteredClient;
      const AToken: string);

    procedure CleanupExpiredClients;
    function GetRegisteredCount: Integer;
  public
    constructor Create(ATcpPort, AUdpPort: Word);
    destructor Destroy; override;

    procedure Start;
    procedure Stop;

    property RelayHost: string read FRelayHost write FRelayHost;
    property RelayPort: Word read FRelayPort write FRelayPort;
    property Active: Boolean read FActive;
    property RegisteredCount: Integer read GetRegisteredCount;
    property OnLog: TKorgLogEvent read FOnLog write FOnLog;
    { Called for every REGISTER. ARequestedClientId = '' means the client
      wants a server-assigned random id. Default AAllow = True when no id is
      requested; when an id is requested the handler MUST be assigned (or
      AllowUnverifiedClientIds set) or the registration is refused. }
    property OnAuthorizeRegistration: TKorgAuthorizeRegistrationEvent
      read FOnAuthorizeRegistration write FOnAuthorizeRegistration;
    { Called for every PEER_LOOKUP; AAllow defaults to True. }
    property OnAuthorizeLookup: TKorgAuthorizeLookupEvent
      read FOnAuthorizeLookup write FOnAuthorizeLookup;
    { Test/lab only: accept requested ids without OnAuthorizeRegistration.
      Anyone could then impersonate any id. Default False. }
    property AllowUnverifiedClientIds: Boolean
      read FAllowUnverifiedClientIds write FAllowUnverifiedClientIds;
    { v0.3: a client that sends nothing on its control connection for this
      long is removed (default KORG_CLIENT_TTL_SECONDS). Set before Start. }
    property ClientTtlSeconds: Integer read FClientTtlSeconds write FClientTtlSeconds;
    { v0.4 (N9): sends AData on ATopic to every registered client that
      supports announcements, and retains it: clients registering later
      receive the last value of every topic. Data is opaque to the library
      (Korg Remote sends CA-signed documents). Thread-safe. }
    procedure Announce(const ATopic: string; const AData: TBytes);
    { Version reported in HELLO by a registered client ('' = unknown / old). }
    function ClientVersionOf(const AClientId: string): string;
    { Snapshot of the registered ids. }
    function RegisteredIds: TStringArray;
  end;

{ True if S is acceptable as a requested client id: 1..64 characters from
  A-Z a-z 0-9 '-' '_' '.'. }
function KorgIsValidClientId(const S: string): Boolean;

implementation

const
  KORG_RETIRED_GRACE_MS = 30000;

function KorgIsValidClientId(const S: string): Boolean;
var
  I: Integer;
begin
  Result := (Length(S) >= 1) and (Length(S) <= 64);
  if not Result then Exit;
  for I := 1 to Length(S) do
    if not (S[I] in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.']) then
      Exit(False);
end;

{ ===========================================================================
  TKorgRegisteredClient
  =========================================================================== }

constructor TKorgRegisteredClient.Create;
begin
  inherited Create;
  WriteLock := TCriticalSection.Create;
end;

destructor TKorgRegisteredClient.Destroy;
begin
  WriteLock.Free;
  inherited Destroy;
end;

{ Per-connection state for the TCP control channel. }
type
  TKorgRendezvousCtx = class
  public
    FramedConn: TKorgFramedConnection;
    ClientId: string; // '' until REGISTER succeeds
    ClientVersion: string; // from HELLO; '' = a v0.2/v0.3 client
    destructor Destroy; override;
  end;

destructor TKorgRendezvousCtx.Destroy;
begin
  FramedConn.Free;
  inherited Destroy;
end;

{ Background TTL sweep: removes clients that have not been heard from (on
  their TCP control connection) for longer than KORG_CLIENT_TTL_SECONDS.
  A clean disconnect already removes the entry immediately in
  TcpDisconnect; this is only a backstop for connections that vanish
  without a graceful close. }
type
  TKorgCleanupThread = class(TThread)
  private
    FOwner: TKorgRendezvousServer;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgRendezvousServer);
  end;

constructor TKorgCleanupThread.Create(AOwner: TKorgRendezvousServer);
begin
  inherited Create(True);
  FOwner := AOwner;
  FreeOnTerminate := False;
end;

procedure TKorgCleanupThread.Execute;
var
  Interval, Waited: Integer;
begin
  // sweep at most every 5 s, at least twice per TTL; short sleeps keep
  // Stop responsive
  Interval := FOwner.FClientTtlSeconds * 500;
  if Interval > 5000 then Interval := 5000;
  if Interval < 200 then Interval := 200;
  while not Terminated do
  begin
    Waited := 0;
    while (Waited < Interval) and not Terminated do
    begin
      Sleep(100);
      Inc(Waited, 100);
    end;
    if Terminated then Break;
    FOwner.CleanupExpiredClients;
  end;
end;

{ ===========================================================================
  TKorgRendezvousServer
  =========================================================================== }

constructor TKorgRendezvousServer.Create(ATcpPort, AUdpPort: Word);
begin
  inherited Create;
  FTcpPort := ATcpPort;
  FUdpPort := AUdpPort;
  FRelayHost := '127.0.0.1';
  FRelayPort := KORG_DEFAULT_RELAY_TCP_PORT;
  FClientTtlSeconds := KORG_CLIENT_TTL_SECONDS;
  FAnnounceLock := TCriticalSection.Create;
  FAnnouncements := specialize TDictionary<string, TBytes>.Create;
  FLock := TCriticalSection.Create;
  // Values are NOT owned: removed records go through RetireLocked so that
  // a pointer still held by another connection thread stays valid.
  FClients := specialize TObjectDictionary<string, TKorgRegisteredClient>.Create([]);
  FRetired := specialize TObjectList<TKorgRegisteredClient>.Create(True);
end;

destructor TKorgRendezvousServer.Destroy;
begin
  Stop;
  FreeRetired(True);
  FClients.Free;
  FRetired.Free;
  FAnnouncements.Free;
  FAnnounceLock.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKorgRendezvousServer.Log(const AMsg: string);
begin
  if Assigned(FOnLog) then FOnLog(Self, AMsg);
end;

function TKorgRendezvousServer.GetRegisteredCount: Integer;
begin
  FLock.Enter;
  try
    Result := FClients.Count;
  finally
    FLock.Leave;
  end;
end;

function TKorgRendezvousServer.GenerateUniqueClientId: string;
var
  Candidate: string;
  Attempts: Integer;
begin
  Attempts := 0;
  repeat
    Candidate := KorgNewClientId;
    Inc(Attempts);
  until (not FClients.ContainsKey(Candidate)) or (Attempts > 20);
  Result := Candidate;
end;

procedure TKorgRendezvousServer.Start;
begin
  if FActive then Exit;

  FTcpServer := TIdTCPServer.Create(nil);
  FTcpServer.DefaultPort := FTcpPort;
  FTcpServer.OnConnect := @TcpConnect;
  FTcpServer.OnExecute := @TcpExecute;
  FTcpServer.OnDisconnect := @TcpDisconnect;
  FTcpServer.Active := True;

  FUdpServer := TIdUDPServer.Create(nil);
  FUdpServer.DefaultPort := FUdpPort;
  // Indy's default receive buffer is 8 KiB (ID_UDP_BUFFERSIZE): larger
  // datagrams (e.g. 32 KiB file chunks) would be silently truncated and
  // then dropped as malformed. Size it for the largest datagram we send.
  FUdpServer.BufferSize := KORG_MAX_UDP_DATAGRAM + 1024;
  FUdpServer.ThreadedEvent := True;
  FUdpServer.OnUDPRead := @UdpRead;
  FUdpServer.Active := True;

  FCleanupThread := TKorgCleanupThread.Create(Self);
  FCleanupThread.Start;

  FActive := True;
  Log(Format('rendezvous server listening: TCP %d, UDP %d', [FTcpPort, FUdpPort]));
end;

procedure TKorgRendezvousServer.RetireLocked(AClient: TKorgRegisteredClient);
begin
  // caller holds FLock and has removed AClient from FClients (or will)
  AClient.RetiredAt := GetTickCount64;
  FRetired.Add(AClient);
end;

procedure TKorgRendezvousServer.FreeRetired(AForce: Boolean);
var
  I: Integer;
  Now64: Int64;
begin
  Now64 := GetTickCount64;
  FLock.Enter;
  try
    for I := FRetired.Count - 1 downto 0 do
      if AForce or (Now64 - FRetired[I].RetiredAt >= KORG_RETIRED_GRACE_MS) then
        FRetired.Delete(I); // owned: frees the record
  finally
    FLock.Leave;
  end;
end;

procedure TKorgRendezvousServer.Stop;
var
  Client: TKorgRegisteredClient;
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
  if Assigned(FUdpServer) then
  begin
    FUdpServer.Active := False;
    FreeAndNil(FUdpServer);
  end;

  FLock.Enter;
  try
    for Client in FClients.Values do
      RetireLocked(Client);
    FClients.Clear;
  finally
    FLock.Leave;
  end;
  // every Indy connection thread is gone now (servers freed above)
  FreeRetired(True);

  Log('rendezvous server stopped');
end;

procedure TKorgRendezvousServer.TcpConnect(AContext: TIdContext);
var
  Ctx: TKorgRendezvousCtx;
begin
  Ctx := TKorgRendezvousCtx.Create;
  Ctx.FramedConn := TKorgFramedConnection.Create(AContext.Connection, False);
  AContext.Data := Ctx;
end;

procedure TKorgRendezvousServer.TcpExecute(AContext: TIdContext);
var
  Ctx: TKorgRendezvousCtx;
  Frame: TKorgFrame;
  Client: TKorgRegisteredClient;
  Hello: TKorgHelloMsg;
begin
  Ctx := TKorgRendezvousCtx(AContext.Data);
  if not Ctx.FramedConn.ReadOneFrame(Frame) then
  begin
    AContext.Connection.Disconnect;
    Exit;
  end;

  if Ctx.ClientId <> '' then
  begin
    FLock.Enter;
    try
      if FClients.TryGetValue(Ctx.ClientId, Client) and (Client.Context = AContext) then
        Client.LastSeenTcp := GetTickCount64;
    finally
      FLock.Leave;
    end;
  end;

  case Frame.Command of
    kcHello:
      if KorgDecodeHello(Frame.Payload, Hello) then
        Ctx.ClientVersion := Hello.ClientVersion; // v0.4: enables announcements
    kcRegister:
      HandleRegister(AContext, Frame.Payload);
    kcPeerLookup:
      HandlePeerLookup(AContext, Frame.Payload);
    kcPing:
      Ctx.FramedConn.WriteFrame(kcPong, Frame.Payload);
    kcClose:
      AContext.Connection.Disconnect;
  else
    // unexpected command on the control channel: ignore
  end;
end;

procedure TKorgRendezvousServer.TcpDisconnect(AContext: TIdContext);
var
  Ctx: TKorgRendezvousCtx;
  Client: TKorgRegisteredClient;
begin
  Ctx := TKorgRendezvousCtx(AContext.Data);
  AContext.Data := nil;
  if Assigned(Ctx) and (Ctx.ClientId <> '') then
  begin
    FLock.Enter;
    try
      // Only the connection that currently owns the id may remove it: after
      // a re-registration of the same id the old connection must not
      // delete the new owner's record.
      if FClients.TryGetValue(Ctx.ClientId, Client) and (Client.Context = AContext) then
      begin
        Client.WriteLock.Enter;
        try
          Client.Context := nil;
        finally
          Client.WriteLock.Leave;
        end;
        FClients.Remove(Ctx.ClientId);
        RetireLocked(Client);
      end;
    finally
      FLock.Leave;
    end;
    Log('client disconnected: ' + Ctx.ClientId);
  end;
  Ctx.Free;
end;

procedure TKorgRendezvousServer.HandleRegister(AContext: TIdContext; const APayload: TBytes);
var
  Reg: TKorgRegisterMsg;
  Ctx: TKorgRendezvousCtx;
  Client, Existing: TKorgRegisteredClient;
  Ack: TKorgRegisterAckMsg;
  TooManyClients, Allow, Replaced: Boolean;
  Reason, PeerIP, Topic: string;
begin
  if not KorgDecodeRegister(APayload, Reg) then Exit;
  Ctx := TKorgRendezvousCtx(AContext.Data);
  if Ctx.ClientId <> '' then Exit; // one registration per control connection
  PeerIP := AContext.Connection.Socket.Binding.PeerIP;

  // v0.3: requested ids and application authorization
  if (Reg.RequestedClientId <> '') and not KorgIsValidClientId(Reg.RequestedClientId) then
  begin
    SendErrorTo(AContext, 400, 'invalid requested client id', '');
    AContext.Connection.Disconnect(False);
    Exit;
  end;
  Allow := True;
  Reason := '';
  if Assigned(FOnAuthorizeRegistration) then
  begin
    try
      FOnAuthorizeRegistration(Self, Reg.RequestedClientId, Reg.AuthData, PeerIP, Allow, Reason);
    except
      on E: Exception do
      begin
        Allow := False;
        Reason := 'authorization error';
        Log('OnAuthorizeRegistration raised: ' + E.Message);
      end;
    end;
  end
  else if (Reg.RequestedClientId <> '') and not FAllowUnverifiedClientIds then
  begin
    Allow := False;
    Reason := 'requested client ids are not accepted by this server';
  end;
  if not Allow then
  begin
    if Reason = '' then Reason := 'registration refused';
    SendErrorTo(AContext, 403, Reason, Reg.RequestedClientId);
    AContext.Connection.Disconnect(False);
    Log(Format('registration refused (%s) from %s: %s', [Reg.RequestedClientId, PeerIP, Reason]));
    Exit;
  end;

  FLock.Enter;
  try
    TooManyClients := FClients.Count >= KORG_MAX_REGISTERED_CLIENTS;
  finally
    FLock.Leave;
  end;
  if TooManyClients then
  begin
    SendErrorTo(AContext, 503, 'rendezvous server is at capacity', '');
    AContext.Connection.Disconnect;
    Exit;
  end;

  Client := TKorgRegisteredClient.Create;
  Client.ClientVersion := Ctx.ClientVersion;
  Client.TcpHost := PeerIP;
  Client.TcpPort := Reg.RequestedTcpPort;
  Client.LastSeenTcp := GetTickCount64;
  Client.Context := AContext;

  Replaced := False;
  FLock.Enter;
  try
    if Reg.RequestedClientId <> '' then
    begin
      Client.ClientId := Reg.RequestedClientId;
      // An authorized re-registration of the same id replaces the previous
      // record (device restarted, network changed, half-open old connection).
      if FClients.TryGetValue(Client.ClientId, Existing) then
      begin
        Existing.WriteLock.Enter;
        try
          Existing.Context := nil; // the old connection no longer owns the id
        finally
          Existing.WriteLock.Leave;
        end;
        FClients.Remove(Client.ClientId);
        RetireLocked(Existing);
        Replaced := True;
      end;
    end
    else
      Client.ClientId := GenerateUniqueClientId;
    FClients.Add(Client.ClientId, Client);
  finally
    FLock.Leave;
  end;
  Ctx.ClientId := Client.ClientId;

  Ack.ClientId := Client.ClientId;
  Ctx.FramedConn.WriteFrame(kcRegisterAck, KorgEncodeRegisterAck(Ack));
  // v0.4: the last value of every announced topic
  if KorgCompareVersions(Ctx.ClientVersion, KORG_ANNOUNCE_MIN_VERSION) >= 0 then
  begin
    FAnnounceLock.Enter;
    try
      for Topic in FAnnouncements.Keys do
        SendAnnouncement(Client, Topic, FAnnouncements[Topic]);
    finally
      FAnnounceLock.Leave;
    end;
  end;
  if Replaced then
    Log(Format('re-registered %s (tcp=%s:%d), previous registration replaced',
      [Client.ClientId, Client.TcpHost, Client.TcpPort]))
  else
    Log(Format('registered %s (tcp=%s:%d)', [Client.ClientId, Client.TcpHost, Client.TcpPort]));
end;

procedure TKorgRendezvousServer.HandlePeerLookup(AContext: TIdContext; const APayload: TBytes);
var
  Lookup: TKorgPeerLookupMsg;
  Ctx: TKorgRendezvousCtx;
  Requester, Target: TKorgRegisteredClient;
  Token: string;
  PeerInfo: TKorgPeerInfoMsg;
  Allow: Boolean;
  Reason: string;
begin
  if not KorgDecodePeerLookup(APayload, Lookup) then Exit;
  Ctx := TKorgRendezvousCtx(AContext.Data);
  if Ctx.ClientId = '' then Exit; // must register before looking peers up

  FLock.Enter;
  try
    FClients.TryGetValue(Ctx.ClientId, Requester);
    FClients.TryGetValue(Lookup.TargetClientId, Target);
  finally
    FLock.Leave;
  end;
  if not Assigned(Requester) or (Requester.Context <> AContext) then Exit;

  if Assigned(FOnAuthorizeLookup) then
  begin
    Allow := True;
    Reason := '';
    try
      FOnAuthorizeLookup(Self, Requester.ClientId, Lookup.TargetClientId, Allow, Reason);
    except
      on E: Exception do
      begin
        Allow := False;
        Log('OnAuthorizeLookup raised: ' + E.Message);
      end;
    end;
    if not Allow then
    begin
      // Same answer as an unknown id would reveal presence: use 403 with a
      // neutral text; the application decides what the reason says.
      if Reason = '' then Reason := 'lookup not authorized';
      SendErrorTo(AContext, 403, Reason, Lookup.TargetClientId);
      Exit;
    end;
  end;

  if not Assigned(Target) then
  begin
    SendErrorTo(AContext, 404, 'peer not found: ' + Lookup.TargetClientId, Lookup.TargetClientId);
    Exit;
  end;
  if Target = Requester then
  begin
    SendErrorTo(AContext, 400, 'cannot connect to yourself', Lookup.TargetClientId);
    Exit;
  end;

  Token := KorgNewToken;

  PeerInfo.ClientId := Target.ClientId;
  PeerInfo.UdpHost := Target.UdpHost;
  PeerInfo.UdpPort := Target.UdpPort;
  PeerInfo.TcpHost := Target.TcpHost;
  PeerInfo.TcpPort := Target.TcpPort;
  PeerInfo.RelayHost := FRelayHost;
  PeerInfo.RelayPort := FRelayPort;
  PeerInfo.SessionToken := Token;
  Requester.WriteLock.Enter;
  try
    if Assigned(Requester.Context) then
      Ctx.FramedConn.WriteFrame(kcPeerInfo, KorgEncodePeerInfo(PeerInfo));
  finally
    Requester.WriteLock.Leave;
  end;

  // Bidirectional coordination (see unit header): the target must learn
  // about the requester too, with the SAME token, without asking.
  PushPeerInfo(Target, Requester, Token);

  Log(Format('paired %s <-> %s (token %s)', [Requester.ClientId, Target.ClientId, Token]));
end;

procedure TKorgRendezvousServer.PushPeerInfo(AClient: TKorgRegisteredClient;
  const AAbout: TKorgRegisteredClient; const AToken: string);
var
  Info: TKorgPeerInfoMsg;
  TargetCtx: TKorgRendezvousCtx;
begin
  Info.ClientId := AAbout.ClientId;
  Info.UdpHost := AAbout.UdpHost;
  Info.UdpPort := AAbout.UdpPort;
  Info.TcpHost := AAbout.TcpHost;
  Info.TcpPort := AAbout.TcpPort;
  Info.RelayHost := FRelayHost;
  Info.RelayPort := FRelayPort;
  Info.SessionToken := AToken;

  AClient.WriteLock.Enter;
  try
    if Assigned(AClient.Context) then
    begin
      TargetCtx := TKorgRendezvousCtx(AClient.Context.Data);
      if Assigned(TargetCtx) then
        TargetCtx.FramedConn.WriteFrame(kcPeerInfo, KorgEncodePeerInfo(Info));
    end;
  finally
    AClient.WriteLock.Leave;
  end;
end;

procedure TKorgRendezvousServer.SendAnnouncement(AClient: TKorgRegisteredClient;
  const ATopic: string; const AData: TBytes);
var
  A: TKorgAnnounceMsg;
  Ctx: TKorgRendezvousCtx;
begin
  A.Topic := ATopic;
  A.Data := AData;
  AClient.WriteLock.Enter;
  try
    if Assigned(AClient.Context) then
    begin
      Ctx := TKorgRendezvousCtx(AClient.Context.Data);
      if Assigned(Ctx) then
        Ctx.FramedConn.WriteFrame(kcAnnounce, KorgEncodeAnnounce(A));
    end;
  finally
    AClient.WriteLock.Leave;
  end;
end;

procedure TKorgRendezvousServer.Announce(const ATopic: string; const AData: TBytes);
var
  Targets: specialize TList<TKorgRegisteredClient>;
  C: TKorgRegisteredClient;
begin
  if (ATopic = '') or (Length(ATopic) > 64) then
    raise EKorgProtocolException.Create('invalid announcement topic');
  if Length(AData) > KORG_MAX_FRAME_SIZE - 1024 then
    raise EKorgProtocolException.Create('announcement too large');
  FAnnounceLock.Enter;
  try
    if not FAnnouncements.ContainsKey(ATopic) and (FAnnouncements.Count >= KORG_MAX_ANNOUNCE_TOPICS) then
      raise EKorgProtocolException.Create('too many announcement topics');
    FAnnouncements.AddOrSetValue(ATopic, Copy(AData));
    Targets := specialize TList<TKorgRegisteredClient>.Create;
    try
      FLock.Enter;
      try
        for C in FClients.Values do
          if KorgCompareVersions(C.ClientVersion, KORG_ANNOUNCE_MIN_VERSION) >= 0 then
            Targets.Add(C);
      finally
        FLock.Leave;
      end;
      // records removed meanwhile are retired, not freed (see FRetired)
      for C in Targets do
        SendAnnouncement(C, ATopic, AData);
    finally
      Targets.Free;
    end;
  finally
    FAnnounceLock.Leave;
  end;
  Log(Format('announced %s (%d bytes)', [ATopic, Length(AData)]));
end;

function TKorgRendezvousServer.ClientVersionOf(const AClientId: string): string;
var
  C: TKorgRegisteredClient;
begin
  Result := '';
  FLock.Enter;
  try
    if FClients.TryGetValue(AClientId, C) then Result := C.ClientVersion;
  finally
    FLock.Leave;
  end;
end;

function TKorgRendezvousServer.RegisteredIds: TStringArray;
var
  K: string;
  I: Integer;
begin
  FLock.Enter;
  try
    Result := nil;
    SetLength(Result, FClients.Count);
    I := 0;
    for K in FClients.Keys do
    begin
      Result[I] := K;
      Inc(I);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgRendezvousServer.SendErrorTo(AContext: TIdContext; ACode: Word;
  const AMessage, AContextTag: string);
var
  Err: TKorgErrorMsg;
  Ctx: TKorgRendezvousCtx;
begin
  Err.Code := ACode;
  Err.Message := AMessage;
  Err.Context := AContextTag;
  Ctx := TKorgRendezvousCtx(AContext.Data);
  Ctx.FramedConn.WriteFrame(kcError, KorgEncodeError(Err));
end;

procedure TKorgRendezvousServer.UdpRead(AThread: TIdUDPListenerThread; const AData: TIdBytes;
  ABinding: TIdSocketHandle);
var
  Frame: TKorgFrame;
  R: TKorgPayloadReader;
  ClientId: string;
  Client: TKorgRegisteredClient;
  W: TKorgPayloadWriter;
begin
  if not KorgDecodeSingleFrame(TBytes(AData), Length(AData), Frame) then Exit;
  if Frame.Command <> kcHello then Exit; // only the UDP "here's my endpoint" hello is expected

  R := TKorgPayloadReader.Create(Frame.Payload);
  try
    ClientId := R.ReadString;
  finally
    R.Free;
  end;

  FLock.Enter;
  try
    if not FClients.TryGetValue(ClientId, Client) then Exit;
    Client.UdpHost := ABinding.PeerIP;
    Client.UdpPort := ABinding.PeerPort;
    Client.LastSeenUdp := GetTickCount64;
  finally
    FLock.Leave;
  end;

  W := TKorgPayloadWriter.Create;
  try
    W.WriteString(ABinding.PeerIP);
    W.WriteUInt16(ABinding.PeerPort);
    FUdpServer.SendBuffer(ABinding.PeerIP, ABinding.PeerPort,
      KorgEncodeFrame(kcRegisterAck, W.ToBytes));
  finally
    W.Free;
  end;
end;

procedure TKorgRendezvousServer.CleanupExpiredClients;
var
  Expired: specialize TList<string>;
  Pair: specialize TPair<string, TKorgRegisteredClient>;
  Id: string;
  Now64: Int64;
  Client: TKorgRegisteredClient;
begin
  Expired := specialize TList<string>.Create;
  try
    Now64 := GetTickCount64;
    FLock.Enter;
    try
      for Pair in FClients do
        if Now64 - Pair.Value.LastSeenTcp > Int64(FClientTtlSeconds) * 1000 then
          Expired.Add(Pair.Key);
      for Id in Expired do
        if FClients.TryGetValue(Id, Client) then
        begin
          if Assigned(Client.Context) then
            try
              Client.Context.Connection.Disconnect(False);
            except
              // best-effort
            end;
          FClients.Remove(Id);
          RetireLocked(Client);
        end;
    finally
      FLock.Leave;
    end;
    for Id in Expired do
      Log('expired stale client: ' + Id);
    FreeRetired(False);
  finally
    Expired.Free;
  end;
end;

end.
