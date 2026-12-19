{ ===========================================================================
  Korg.V03.Integration.Test
  ---------------------------------------------------------------------------
  Automated integration test for the v0.3 server-side changes (CHANGES.md),
  with a real rendezvous, a real relay and real clients on localhost:

    N1  requested client ids: refused without an authorization handler,
        accepted/refused by OnAuthorizeRegistration, AuthData delivered
        intact, re-registration of the same id replaces the old record and
        the old connection's disconnect does not remove the new one
    N2  OnAuthorizeLookup can deny a PEER_LOOKUP
    N6  relay bandwidth limit per pairing and relay statistics

  Exit code 0 if every check passes, 1 otherwise.
  =========================================================================== }
program Korg.V03.Integration.Test;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, SyncObjs,
  Korg.Network.Types, Korg.Network.Protocol, Korg.Network.Transport, Korg.Network.Session,
  Korg.Network.Client, Korg.Network.Rendezvous, Korg.Network.Relay;

const
  TCP_PORT = 26900;
  UDP_PORT = 26901;
  RELAY_PORT = 26902;
  THROTTLE_RATE = 256 * 1024;       // bytes/s per direction per pairing
  THROTTLE_MSG_SIZE = 32 * 1024;
  THROTTLE_MSG_COUNT = 24;          // 768 KiB

var
  PassCount: Integer = 0;
  FailCount: Integer = 0;

procedure Check(ACondition: Boolean; const AName: string);
begin
  if ACondition then
  begin
    Inc(PassCount);
    Writeln('  [PASS] ', AName);
  end
  else
  begin
    Inc(FailCount);
    Writeln('  [FAIL] ', AName);
  end;
  Flush(Output);
end;

type
  { Server-side policy used by the test. }
  TPolicy = class
  public
    Lock: TCriticalSection;
    LastAuthData: string;
    DenyLookupFrom: string;
    constructor Create;
    destructor Destroy; override;
    procedure AuthorizeRegistration(Sender: TObject; const ARequestedClientId: string;
      const AAuthData: TBytes; const APeerIP: string; var AAllow: Boolean; var AReason: string);
    procedure AuthorizeLookup(Sender: TObject; const ARequesterId, ATargetId: string;
      var AAllow: Boolean; var AReason: string);
  end;

  TPeer = class
  public
    Name: string;
    Client: TKorgClient;
    Lock: TCriticalSection;
    Session: IKorgPeerSession;
    ConnectedEvent: TEvent;
    Received: Integer;
    ReceivedBytes: Int64;
    AllReceived: TEvent;
    Expected: Integer;
    AuthToSend: string;
    LastError: string;
    constructor Create(const AName: string);
    destructor Destroy; override;
    procedure OnConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
    procedure OnData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind; const AData: TBytes);
    procedure OnError(Sender: TObject; const AMessage: string);
    procedure OnBuildAuth(Sender: TObject; const ARequestedClientId: string; var AAuthData: TBytes);
  end;

constructor TPolicy.Create;
begin
  inherited Create;
  Lock := TCriticalSection.Create;
end;

destructor TPolicy.Destroy;
begin
  Lock.Free;
  inherited Destroy;
end;

procedure TPolicy.AuthorizeRegistration(Sender: TObject; const ARequestedClientId: string;
  const AAuthData: TBytes; const APeerIP: string; var AAllow: Boolean; var AReason: string);
begin
  Lock.Enter;
  try
    LastAuthData := KorgBytesToStr(AAuthData);
  finally
    Lock.Leave;
  end;
  if ARequestedClientId = '' then
    AAllow := True // random ids are fine in this test
  else
  begin
    // stand-in for a real signature check done by the application
    AAllow := KorgBytesToStr(AAuthData) = 'proof:' + ARequestedClientId;
    if not AAllow then AReason := 'bad proof';
  end;
end;

procedure TPolicy.AuthorizeLookup(Sender: TObject; const ARequesterId, ATargetId: string;
  var AAllow: Boolean; var AReason: string);
begin
  Lock.Enter;
  try
    AAllow := ARequesterId <> DenyLookupFrom;
  finally
    Lock.Leave;
  end;
  if not AAllow then AReason := 'lookup not authorized';
end;

constructor TPeer.Create(const AName: string);
begin
  inherited Create;
  Name := AName;
  Lock := TCriticalSection.Create;
  ConnectedEvent := TEvent.Create(nil, True, False, '');
  AllReceived := TEvent.Create(nil, True, False, '');
  Client := TKorgClient.Create;
  Client.Configure('127.0.0.1', TCP_PORT, UDP_PORT);
  Client.OnConnected := @OnConnected;
  Client.OnError := @OnError;
  Client.OnBuildRegistrationAuth := @OnBuildAuth;
end;

destructor TPeer.Destroy;
begin
  if Assigned(Session) then
  begin
    Session.Close;
    Session := nil;
  end;
  Client.Stop;
  Client.Free;
  AllReceived.Free;
  ConnectedEvent.Free;
  Lock.Free;
  inherited Destroy;
end;

procedure TPeer.OnConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
begin
  Lock.Enter;
  try
    Session := ASession;
  finally
    Lock.Leave;
  end;
  ASession.SetOnData(@OnData);
  ConnectedEvent.SetEvent;
end;

procedure TPeer.OnData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind; const AData: TBytes);
var
  Done: Boolean;
begin
  Lock.Enter;
  try
    Inc(Received);
    Inc(ReceivedBytes, Length(AData));
    Done := (Expected > 0) and (Received >= Expected);
  finally
    Lock.Leave;
  end;
  if Done then AllReceived.SetEvent;
end;

procedure TPeer.OnError(Sender: TObject; const AMessage: string);
begin
  Lock.Enter;
  try
    LastError := AMessage;
  finally
    Lock.Leave;
  end;
end;

procedure TPeer.OnBuildAuth(Sender: TObject; const ARequestedClientId: string; var AAuthData: TBytes);
begin
  if AuthToSend <> '' then
    AAuthData := KorgBytes(AuthToSend);
end;

type
  TAnnSink = class
    Lock: TCriticalSection;
    Last: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure OnAnnouncement(Sender: TObject; const ATopic: string; const AData: TBytes);
    function WaitFor(const ATopic, AValue: string; ATimeoutMs: Integer): Boolean;
  end;

constructor TAnnSink.Create;
begin
  Lock := TCriticalSection.Create;
  Last := TStringList.Create;
end;

destructor TAnnSink.Destroy;
begin
  Last.Free;
  Lock.Free;
  inherited Destroy;
end;

procedure TAnnSink.OnAnnouncement(Sender: TObject; const ATopic: string; const AData: TBytes);
begin
  Lock.Enter;
  try
    Last.Values[ATopic] := KorgBytesToStr(AData);
  finally
    Lock.Leave;
  end;
end;

function TAnnSink.WaitFor(const ATopic, AValue: string; ATimeoutMs: Integer): Boolean;
var
  T0: QWord;
begin
  T0 := GetTickCount64;
  repeat
    Lock.Enter;
    try
      Result := Last.Values[ATopic] = AValue;
    finally
      Lock.Leave;
    end;
    if Result then Exit;
    Sleep(20);
  until GetTickCount64 - T0 > QWord(ATimeoutMs);
end;

function TryConnect(APeer: TPeer; const ATarget: string; out AError: string): Boolean;
var
  S: IKorgPeerSession;
begin
  AError := '';
  try
    S := APeer.Client.ConnectToPeer(ATarget, 10000);
    Result := Assigned(S);
  except
    on E: Exception do
    begin
      AError := E.Message;
      Result := False;
    end;
  end;
end;

var
  Rendezvous: TKorgRendezvousServer;
  Relay: TKorgRelayServer;
  Policy: TPolicy;
  P1, P2, A, A2, B, C, X, Y: TPeer;
  Err: string;
  Opt: TKorgSessionOptions;
  Msg: TBytes;
  I: Integer;
  T0, Elapsed: QWord;
  Stats: TKorgRelayStatistics;
  Ok: Boolean;
  Rdv2: TKorgRendezvousServer;
  K1, K2: TKorgClient;
  K1Id: string;
  AnnA, AnnB: TAnnSink;
  OldConn: TKorgFramedConnection;
  OldHello: TKorgHelloMsg;
  OldReg: TKorgRegisterMsg;
  F: TKorgFrame;
begin
  Writeln('== Korg.V03.Integration.Test');
  Policy := TPolicy.Create;
  Rendezvous := TKorgRendezvousServer.Create(TCP_PORT, UDP_PORT);
  Relay := TKorgRelayServer.Create(RELAY_PORT);
  try
    Rendezvous.RelayHost := '127.0.0.1';
    Rendezvous.RelayPort := RELAY_PORT;
    Rendezvous.Start;
    Relay.Start;

    Writeln('-- N1: requested id without an authorization handler');
    P1 := TPeer.Create('P1');
    try
      P1.Client.RequestedClientId := 'DEV-NOAUTH';
      Check(not P1.Client.Register(5000), 'requested id refused when the server has no handler');
    finally
      P1.Free;
    end;
    P2 := TPeer.Create('P2');
    try
      Check(P2.Client.Register(5000) and (Pos('KORG-', P2.Client.ClientId) = 1),
        'v0.2-style registration (random id) still works without a handler');
    finally
      P2.Free;
    end;

    Rendezvous.OnAuthorizeRegistration := @Policy.AuthorizeRegistration;
    Rendezvous.OnAuthorizeLookup := @Policy.AuthorizeLookup;

    A := TPeer.Create('A');
    B := TPeer.Create('B');
    C := TPeer.Create('C');
    A2 := nil;
    try
      Writeln('-- N1: authorized requested id');
      A.Client.RequestedClientId := 'DEV-A';
      A.AuthToSend := 'wrong';
      Check(not A.Client.Register(5000), 'requested id refused with a bad proof');
      Check(not A.Client.Register(5000), 'same client can retry Register after a refusal (still refused)');
      A.Client.Stop; // nothing left open after a refused registration (v0.3 fix)
      A.AuthToSend := 'proof:DEV-A';
      Check(A.Client.Register(5000), 'requested id accepted with a valid proof');
      Check(A.Client.ClientId = 'DEV-A', 'the server assigned exactly the requested id');
      Policy.Lock.Enter;
      try
        Check(Policy.LastAuthData = 'proof:DEV-A', 'AuthData delivered intact to the handler');
      finally
        Policy.Lock.Leave;
      end;
      Check(B.Client.Register(5000), 'client B registers (random id)');
      Check(C.Client.Register(5000), 'client C registers (random id)');

      Writeln('-- N2: lookup authorization');
      Policy.Lock.Enter;
      Policy.DenyLookupFrom := B.Client.ClientId;
      Policy.Lock.Leave;
      // NB: FPC does not guarantee left-to-right evaluation of arguments:
      // compute the outcome first, then build the message.
      Ok := not TryConnect(B, 'DEV-A', Err) and (Pos('lookup not authorized', Err) > 0);
      Check(Ok, 'lookup denied by OnAuthorizeLookup (' + Err + ')');
      Ok := TryConnect(C, 'DEV-A', Err);
      Check(Ok, 'authorized client C connects to DEV-A ' + Err);
      Check(A.ConnectedEvent.WaitFor(5000) = wrSignaled, 'DEV-A sees the incoming session');

      Writeln('-- N1: re-registration of the same id');
      A2 := TPeer.Create('A2');
      A2.Client.RequestedClientId := 'DEV-A';
      A2.AuthToSend := 'proof:DEV-A';
      Check(A2.Client.Register(5000), 'second registration of DEV-A accepted (replaces the first)');
      // the old owner goes away: its disconnect must not remove the new owner
      if Assigned(A.Session) then
      begin
        A.Session.Close;
        A.Session := nil;
      end;
      A.Client.Stop;
      Sleep(500);
      Policy.Lock.Enter;
      Policy.DenyLookupFrom := '';
      Policy.Lock.Leave;
      Ok := TryConnect(B, 'DEV-A', Err);
      Check(Ok, 'DEV-A still reachable after the old connection closed ' + Err);
      Check(A2.ConnectedEvent.WaitFor(5000) = wrSignaled, 'the session reached the NEW owner of DEV-A');
      Check(Rendezvous.RegisteredCount = 3, Format('registered count = 3 (A2, B, C), got %d',
        [Rendezvous.RegisteredCount]));
    finally
      A2.Free;
      C.Free;
      B.Free;
      A.Free;
    end;

    Writeln('-- N6: relay bandwidth limit');
    Relay.MaxBytesPerSecondPerPairing := THROTTLE_RATE;
    X := TPeer.Create('X');
    Y := TPeer.Create('Y');
    try
      Opt := KorgDefaultSessionOptions;
      // retransmissions over a throttled TCP path only add load: give acks time
      Opt.RetryIntervalMs := 2000;
      Opt.MaxRetries := 30;
      X.Client.SessionOptions := Opt;
      Y.Client.SessionOptions := Opt;
      X.Client.DisableUdp := True;
      X.Client.DisableTcpDirect := True;
      Y.Client.DisableUdp := True;
      Y.Client.DisableTcpDirect := True;
      Check(X.Client.Register(5000) and Y.Client.Register(5000), 'relay clients register');
      Ok := TryConnect(X, Y.Client.ClientId, Err);
      Check(Ok, 'relay session established ' + Err);
      Check(Y.ConnectedEvent.WaitFor(5000) = wrSignaled, 'peer Y sees the session');
      Check(Assigned(X.Session) and (X.Session.ConnectionMethod = kcmRelay), 'session runs over the relay');
      if Assigned(X.Session) and Assigned(Y.Session) then
      begin
        Y.Lock.Enter;
        Y.Expected := THROTTLE_MSG_COUNT;
        Y.Lock.Leave;
        SetLength(Msg, THROTTLE_MSG_SIZE);
        for I := 0 to High(Msg) do Msg[I] := Byte(I);
        T0 := GetTickCount64;
        for I := 1 to THROTTLE_MSG_COUNT do
          X.Session.SendReliable(20, Msg);
        Check(Y.AllReceived.WaitFor(30000) = wrSignaled, 'all throttled messages delivered');
        Elapsed := GetTickCount64 - T0;
        // 768 KiB at 256 KiB/s with a 1 s burst: at least ~2 s
        Check(Elapsed >= 1800, Format('throughput limited (%d ms for %d KiB)',
          [Elapsed, THROTTLE_MSG_SIZE * THROTTLE_MSG_COUNT div 1024]));
        Stats := Relay.GetStatistics;
        Check(Stats.ThrottledMs > 0, Format('relay reports throttling (%d ms)', [Stats.ThrottledMs]));
        Check(Stats.BytesForwarded >= THROTTLE_MSG_SIZE * THROTTLE_MSG_COUNT,
          Format('relay counted forwarded bytes (%d)', [Stats.BytesForwarded]));
        Check(Stats.TotalPairings >= 1, 'relay counted the pairing');
      end;
    finally
      Y.Free;
      X.Free;
    end;
  finally
    Relay.Stop;
    Rendezvous.Stop;
    Relay.Free;
    Rendezvous.Free;
    Policy.Free;
  end;

  Writeln('-- N9: announcements');
  Rdv2 := TKorgRendezvousServer.Create(TCP_PORT + 30, UDP_PORT + 30);
  AnnA := TAnnSink.Create;
  AnnB := TAnnSink.Create;
  K1 := TKorgClient.Create;
  K2 := TKorgClient.Create;
  OldConn := nil;
  try
    Rdv2.Start;
    K1.Configure('127.0.0.1', TCP_PORT + 30, UDP_PORT + 30);
    K1.OnAnnouncement := @AnnA.OnAnnouncement;
    Check(K1.Register(5000), 'client A (0.4) registered');
    // a v0.3 client: HELLO with an old version, then REGISTER, raw frames
    OldConn := TKorgFramedConnection.Create(KorgDialTcp('127.0.0.1', TCP_PORT + 30, 3000), True);
    OldHello.ClientVersion := '0.3.0';
    OldConn.WriteFrame(kcHello, KorgEncodeHello(OldHello));
    OldReg := Default(TKorgRegisterMsg);
    OldConn.WriteFrame(kcRegister, KorgEncodeRegister(OldReg));
    Ok := OldConn.ReadOneFrame(F) and (F.Command = kcRegisterAck);
    Check(Ok, 'old client registered');
    Rdv2.Announce('kr.test', KorgBytes('first'));
    Check(AnnA.WaitFor('kr.test', 'first', 3000), 'client A received the announcement');
    K2.Configure('127.0.0.1', TCP_PORT + 30, UDP_PORT + 30);
    K2.OnAnnouncement := @AnnB.OnAnnouncement;
    Check(K2.Register(5000), 'client B registered later');
    Check(AnnB.WaitFor('kr.test', 'first', 3000), 'client B received the retained value at registration');
    Rdv2.Announce('kr.test', KorgBytes('second'));
    Check(AnnA.WaitFor('kr.test', 'second', 3000) and AnnB.WaitFor('kr.test', 'second', 3000),
      'a new value replaces the previous one for everyone');
    // the old client got nothing it cannot parse: its next frame is the PONG
    OldConn.WriteFrame(kcPing, nil);
    Ok := OldConn.ReadOneFrame(F) and (F.Command = kcPong);
    Check(Ok, 'old client received no announcement and is still connected');
    Check(Rdv2.ClientVersionOf(K1.ClientId) = KORG_LIBRARY_VERSION, 'server knows the client version');
  finally
    OldConn.Free;
    K2.Stop;
    K1.Stop;
    K2.Free;
    K1.Free;
    AnnB.Free;
    AnnA.Free;
    Rdv2.Stop;
    Rdv2.Free;
  end;

  Writeln('-- N7: registration keepalive');
  Rdv2 := TKorgRendezvousServer.Create(TCP_PORT + 10, UDP_PORT + 10);
  K1 := TKorgClient.Create;
  K2 := TKorgClient.Create;
  try
    Rdv2.ClientTtlSeconds := 3;
    Rdv2.Start;
    K1.Configure('127.0.0.1', TCP_PORT + 10, UDP_PORT + 10);
    K2.Configure('127.0.0.1', TCP_PORT + 10, UDP_PORT + 10);
    K1.KeepaliveIntervalMs := 1000;
    K2.KeepaliveIntervalMs := 0; // like a v0.2 client
    Ok := K1.Register(5000) and K2.Register(5000);
    Check(Ok, 'both clients registered');
    K1Id := K1.ClientId;
    Sleep(8000);
    Check(K1.State = kcsRegistered, 'client with keepalive still registered after 8 s (TTL 3 s)');
    Check(K1.ClientId = K1Id, 'same id kept: ' + K1.ClientId);
    Check(K2.State = kcsDisconnected, 'client without keepalive dropped by the server');
    Check(Rdv2.RegisteredCount = 1, Format('server keeps exactly one registration (%d)',
      [Rdv2.RegisteredCount]));
  finally
    K2.Stop;
    K1.Stop;
    K2.Free;
    K1.Free;
    Rdv2.Stop;
    Rdv2.Free;
  end;

  Writeln('===================================================================');
  Writeln(Format('passed %d, failed %d', [PassCount, FailCount]));
  if FailCount = 0 then
  begin
    Writeln('ALL CHECKS PASSED');
    Halt(0);
  end
  else
  begin
    Writeln('SOME CHECKS FAILED');
    Halt(1);
  end;
end.
