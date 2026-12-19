{ ===========================================================================
  Korg.Tests.V03
  ---------------------------------------------------------------------------
  Regression tests for the v0.3 changes (see CHANGES.md):
    N1  REGISTER extension (requested client id + opaque auth data),
        v0.2 wire compatibility, client id validation
    N3  a reliable message given up after MaxRetries ends the session
        ("ordered or disconnected") and reports the real channel
    N4  oversize payloads are refused before consuming a sequence number;
        an exception raised by the transport never ends the sender thread
  Session tests run TKorgPeerSession over an in-memory fake transport: no
  sockets, deterministic.
  =========================================================================== }
unit Korg.Tests.V03;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, fpcunit, testregistry,
  Korg.Network.Types, Korg.Network.Protocol, Korg.Network.Transport,
  Korg.Network.Session, Korg.Network.Rendezvous;

type
  { Records every frame; never delivers anything back (so nothing is ever
    acknowledged). Optionally raises once for the next unreliable DATA frame. }
  TFakeTransport = class(TInterfacedObject, IKorgTransport)
  private
    FLock: TCriticalSection;
    FMethod: TKorgConnectionMethod;
    FConnected: Boolean;
    FFrames: TList;  // of TKorgFrame^ stored as owned records
    FRaiseOnNextUnreliable: Boolean;
    FAckMode: Integer; // 0 none, 1 ack inside SendFrame, 2 ack later from FAcker
    FPendingAcks: TList; // PFrameRec (mode 2)
    FOnFrame: TKorgRawFrameEvent;
    FOnDisconnected: TKorgRawNotifyEvent;
  public
    constructor Create(AMethod: TKorgConnectionMethod);
    destructor Destroy; override;
    function GetMethod: TKorgConnectionMethod;
    function GetConnected: Boolean;
    function GetDescription: string;
    function Connect: Boolean;
    procedure Disconnect;
    function SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
    procedure SetOnFrame(AHandler: TKorgRawFrameEvent);
    procedure SetOnDisconnected(AHandler: TKorgRawNotifyEvent);
    procedure RaiseOnNextUnreliable;
    procedure SetAckMode(AMode: Integer);
    { mode 2: delivers (and frees) the acks older than AMinAgeMs; returns how many }
    function DeliverAcks(AMaxCount: Integer): Integer;
    { Snapshot helpers }
    function CountCommand(ACommand: TKorgCommand): Integer;
    function ReliableSequences(AChannel: Word): string; // e.g. '1,2'
  end;

  TSessionProbe = class
  public
    Lock: TCriticalSection;
    DisconnectedEvent: TEvent;
    DisconnectReason: string;
    FailedChannel: Integer;
    FailedCount: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure OnDisconnected(Sender: TObject; const AReason: string);
    procedure OnFailed(Sender: TObject; AMessageId: Int64; AChannel: Word);
  end;

  TTestRegisterV03 = class(TTestCase)
  published
    procedure TestV02RegisterUnchangedOnWire;
    procedure TestV02BytesDecodeWithEmptyId;
    procedure TestRoundTripWithIdAndAuth;
    procedure TestTruncatedExtensionRejected;
    procedure TestClientIdValidation;
    procedure TestVersionCompare;
    procedure TestAnnounceCodec;
  end;

  TAckThread = class(TThread)
  public
    T: TFakeTransport;
    procedure Execute; override;
  end;

  TDeliveryProbe = class
  public
    Lock: TCriticalSection;
    Delivered, Failed: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure OnDelivered(Sender: TObject; AMessageId: Int64; AChannel: Word);
    procedure OnFailed(Sender: TObject; AMessageId: Int64; AChannel: Word);
    function Count: Integer;
  end;

  { Two transports joined by a lossy, duplicating, reordering medium. }
  TLossyMedium = class;

  TLossyEnd = class(TInterfacedObject, IKorgTransport)
  private
    FMedium: TLossyMedium;
    FSide: Integer;
    FOnFrame: TKorgRawFrameEvent;
    FOnDisconnected: TKorgRawNotifyEvent;
  public
    function GetMethod: TKorgConnectionMethod;
    function GetConnected: Boolean;
    function GetDescription: string;
    function Connect: Boolean;
    procedure Disconnect;
    function SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
    procedure SetOnFrame(AHandler: TKorgRawFrameEvent);
    procedure SetOnDisconnected(AHandler: TKorgRawNotifyEvent);
  end;

  TLossyMedium = class(TThread)
  public
    Lock: TCriticalSection;
    Ends: array[0..1] of TLossyEnd;
    Pending: TList;         // PLossyItem
    Dropped, Duplicated, Delivered: Integer;
    Closed: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure Push(AFromSide: Integer; ACommand: TKorgCommand; const APayload: TBytes);
    procedure Execute; override;
  end;

  TOrderProbe = class
  public
    Lock: TCriticalSection;
    Reliable: TStringList;
    LastUnreliable, UnreliableCount, Regressions: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure OnData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind; const AData: TBytes);
  end;

  TTestSessionV03 = class(TTestCase)
  private
    function MakeSession(AMethod: TKorgConnectionMethod; out ATransport: TFakeTransport;
      AProbe: TSessionProbe; ARetryMs, AMaxRetries: Integer): IKorgPeerSession;
  published
    procedure TestMaxDataPayload;
    procedure TestOversizeReliableRefusedWithoutSequenceGap;
    procedure TestOversizeUnreliableRefused;
    procedure TestSenderSurvivesTransportException;
    procedure TestReliableFailureIsFatal;
    procedure TestAckWhileSending;
    procedure TestAckWhileQueuedStress;
    procedure TestLossyLinkReliableOrdering;
  end;

implementation

type
  PFrameRec = ^TFrameRec;
  TFrameRec = record
    Command: TKorgCommand;
    Payload: TBytes;
  end;

{ TFakeTransport }

constructor TFakeTransport.Create(AMethod: TKorgConnectionMethod);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FFrames := TList.Create;
  FPendingAcks := TList.Create;
  FMethod := AMethod;
  FConnected := True;
end;

destructor TFakeTransport.Destroy;
var
  I: Integer;
begin
  for I := 0 to FFrames.Count - 1 do
    Dispose(PFrameRec(FFrames[I]));
  FFrames.Free;
  for I := 0 to FPendingAcks.Count - 1 do
    Dispose(PFrameRec(FPendingAcks[I]));
  FPendingAcks.Free;
  FLock.Free;
  inherited Destroy;
end;

function TFakeTransport.GetMethod: TKorgConnectionMethod;
begin
  Result := FMethod;
end;

function TFakeTransport.GetConnected: Boolean;
begin
  FLock.Enter;
  try
    Result := FConnected;
  finally
    FLock.Leave;
  end;
end;

function TFakeTransport.GetDescription: string;
begin
  Result := 'fake';
end;

function TFakeTransport.Connect: Boolean;
begin
  Result := GetConnected;
end;

procedure TFakeTransport.Disconnect;
begin
  FLock.Enter;
  try
    FConnected := False;
  finally
    FLock.Leave;
  end;
end;

function TFakeTransport.SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
var
  R: PFrameRec;
  DoRaise: Boolean;
  M: TKorgReliableMessage;
  A: TKorgReliableAck;
  AckWire: TBytes;
  Handler: TKorgRawFrameEvent;
  Mode: Integer;
begin
  AckWire := nil;
  FLock.Enter;
  try
    Mode := FAckMode;
    Handler := FOnFrame;
  finally
    FLock.Leave;
  end;
  if (Mode <> 0) and (ACommand = kcData) and (Length(APayload) > 0) and
     (APayload[0] = Ord(kdkReliableMessage)) and KorgDecodeReliableMessage(APayload, M) then
  begin
    A.Channel := M.Channel;
    A.Sequence := M.Sequence;
    AckWire := KorgEncodeReliableAck(A);
  end;
  FLock.Enter;
  try
    Result := FConnected;
    if not Result then Exit;
    DoRaise := FRaiseOnNextUnreliable and (ACommand = kcData) and (Length(APayload) > 0)
      and (APayload[0] = Ord(kdkUnreliableFrame));
    if DoRaise then
      FRaiseOnNextUnreliable := False
    else
    begin
      New(R);
      R^.Command := ACommand;
      R^.Payload := Copy(APayload);
      FFrames.Add(R);
    end;
  finally
    FLock.Leave;
  end;
  if DoRaise then
    raise EKorgProtocolException.Create('simulated transport failure');
  if Assigned(AckWire) then
    if Mode = 1 then
      // the ack arrives while the sender is still inside its send call
      Handler(Self, kcData, AckWire)
    else
    begin
      New(R);
      R^.Command := kcData;
      R^.Payload := AckWire;
      FLock.Enter;
      try
        FPendingAcks.Add(R);
      finally
        FLock.Leave;
      end;
    end;
end;

procedure TFakeTransport.SetAckMode(AMode: Integer);
begin
  FLock.Enter;
  try
    FAckMode := AMode;
  finally
    FLock.Leave;
  end;
end;

function TFakeTransport.DeliverAcks(AMaxCount: Integer): Integer;
var
  R: PFrameRec;
  Handler: TKorgRawFrameEvent;
begin
  Result := 0;
  while Result < AMaxCount do
  begin
    FLock.Enter;
    try
      if FPendingAcks.Count = 0 then Break;
      R := PFrameRec(FPendingAcks[0]);
      FPendingAcks.Delete(0);
      Handler := FOnFrame;
    finally
      FLock.Leave;
    end;
    Handler(Self, R^.Command, R^.Payload);
    Dispose(R);
    Inc(Result);
  end;
end;

procedure TAckThread.Execute;
begin
  // irregular delays: acks reach the session before, during and after the
  // retransmissions the watchdog queues every 20 ms
  while not Terminated do
  begin
    Sleep(Random(30));
    T.DeliverAcks(1 + Random(5));
  end;
end;

constructor TDeliveryProbe.Create;
begin
  Lock := TCriticalSection.Create;
end;

destructor TDeliveryProbe.Destroy;
begin
  Lock.Free;
  inherited Destroy;
end;

procedure TDeliveryProbe.OnDelivered(Sender: TObject; AMessageId: Int64; AChannel: Word);
begin
  Lock.Enter;
  try
    Inc(Delivered);
  finally
    Lock.Leave;
  end;
end;

procedure TDeliveryProbe.OnFailed(Sender: TObject; AMessageId: Int64; AChannel: Word);
begin
  Lock.Enter;
  try
    Inc(Failed);
  finally
    Lock.Leave;
  end;
end;

function TDeliveryProbe.Count: Integer;
begin
  Lock.Enter;
  try
    Result := Delivered;
  finally
    Lock.Leave;
  end;
end;

procedure TFakeTransport.SetOnFrame(AHandler: TKorgRawFrameEvent);
begin
  FOnFrame := AHandler;
end;

procedure TFakeTransport.SetOnDisconnected(AHandler: TKorgRawNotifyEvent);
begin
  FOnDisconnected := AHandler;
end;

procedure TFakeTransport.RaiseOnNextUnreliable;
begin
  FLock.Enter;
  try
    FRaiseOnNextUnreliable := True;
  finally
    FLock.Leave;
  end;
end;

function TFakeTransport.CountCommand(ACommand: TKorgCommand): Integer;
var
  I: Integer;
begin
  Result := 0;
  FLock.Enter;
  try
    for I := 0 to FFrames.Count - 1 do
      if PFrameRec(FFrames[I])^.Command = ACommand then
        Inc(Result);
  finally
    FLock.Leave;
  end;
end;

function TFakeTransport.ReliableSequences(AChannel: Word): string;
var
  I: Integer;
  R: PFrameRec;
  M: TKorgReliableMessage;
  Seen: string;
begin
  Result := '';
  FLock.Enter;
  try
    for I := 0 to FFrames.Count - 1 do
    begin
      R := PFrameRec(FFrames[I]);
      if (R^.Command = kcData) and (Length(R^.Payload) > 0) and
         (R^.Payload[0] = Ord(kdkReliableMessage)) and
         KorgDecodeReliableMessage(R^.Payload, M) and (M.Channel = AChannel) then
      begin
        Seen := IntToStr(M.Sequence);
        // retransmissions repeat a sequence: list each one once
        if Pos(',' + Seen + ',', ',' + Result + ',') = 0 then
        begin
          if Result <> '' then Result := Result + ',';
          Result := Result + Seen;
        end;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

{ TSessionProbe }

constructor TSessionProbe.Create;
begin
  inherited Create;
  Lock := TCriticalSection.Create;
  DisconnectedEvent := TEvent.Create(nil, True, False, '');
  FailedChannel := -1;
end;

destructor TSessionProbe.Destroy;
begin
  DisconnectedEvent.Free;
  Lock.Free;
  inherited Destroy;
end;

procedure TSessionProbe.OnDisconnected(Sender: TObject; const AReason: string);
begin
  Lock.Enter;
  try
    DisconnectReason := AReason;
  finally
    Lock.Leave;
  end;
  DisconnectedEvent.SetEvent;
end;

procedure TSessionProbe.OnFailed(Sender: TObject; AMessageId: Int64; AChannel: Word);
begin
  Lock.Enter;
  try
    FailedChannel := AChannel;
    Inc(FailedCount);
  finally
    Lock.Leave;
  end;
end;

{ TTestRegisterV03 }

procedure TTestRegisterV03.TestV02RegisterUnchangedOnWire;
var
  R: TKorgRegisterMsg;
  B: TBytes;
begin
  R := Default(TKorgRegisterMsg);
  R.RequestedTcpPort := $1234;
  B := KorgEncodeRegister(R);
  AssertEquals('v0.2-style REGISTER is still exactly 2 bytes', 2, Length(B));
  AssertEquals($12, B[0]);
  AssertEquals($34, B[1]);
end;

procedure TTestRegisterV03.TestV02BytesDecodeWithEmptyId;
var
  B: TBytes;
  R: TKorgRegisterMsg;
begin
  B := TBytes.Create($00, $50);
  AssertTrue(KorgDecodeRegister(B, R));
  AssertEquals(80, R.RequestedTcpPort);
  AssertEquals('', R.RequestedClientId);
  AssertEquals(0, Length(R.AuthData));
end;

procedure TTestRegisterV03.TestRoundTripWithIdAndAuth;
var
  R, D: TKorgRegisterMsg;
begin
  R := Default(TKorgRegisterMsg);
  R.RequestedTcpPort := 6000;
  R.RequestedClientId := 'KR-123-456-789';
  R.AuthData := TBytes.Create(1, 2, 3, 250);
  AssertTrue(KorgDecodeRegister(KorgEncodeRegister(R), D));
  AssertEquals(6000, D.RequestedTcpPort);
  AssertEquals('KR-123-456-789', D.RequestedClientId);
  AssertEquals(4, Length(D.AuthData));
  AssertEquals(250, D.AuthData[3]);
end;

procedure TTestRegisterV03.TestTruncatedExtensionRejected;
var
  R, D: TKorgRegisterMsg;
  B, T: TBytes;
  L: Integer;
begin
  R := Default(TKorgRegisterMsg);
  R.RequestedTcpPort := 1;
  R.RequestedClientId := 'ABC';
  R.AuthData := TBytes.Create(9, 9, 9);
  B := KorgEncodeRegister(R);
  // every truncation inside the extension must be rejected without raising
  for L := 3 to Length(B) - 1 do
  begin
    T := Copy(B, 0, L);
    AssertFalse('truncated at ' + IntToStr(L), KorgDecodeRegister(T, D));
  end;
  AssertFalse('empty payload', KorgDecodeRegister(nil, D));
end;

procedure TTestRegisterV03.TestClientIdValidation;
begin
  AssertTrue(KorgIsValidClientId('KORG-ABC123'));
  AssertTrue(KorgIsValidClientId('kr_1.2-3'));
  AssertFalse('empty', KorgIsValidClientId(''));
  AssertFalse('space', KorgIsValidClientId('A B'));
  AssertFalse('slash', KorgIsValidClientId('a/b'));
  AssertFalse('65 chars', KorgIsValidClientId(StringOfChar('A', 65)));
  AssertTrue('64 chars', KorgIsValidClientId(StringOfChar('A', 64)));
end;

procedure TTestRegisterV03.TestVersionCompare;
begin
  AssertTrue(KorgCompareVersions('0.4.0', KORG_ANNOUNCE_MIN_VERSION) >= 0);
  AssertTrue(KorgCompareVersions('0.10.0', '0.4.0') > 0);
  AssertTrue(KorgCompareVersions('0.3.9', '0.4.0') < 0);
  AssertTrue('old clients send no or garbage versions', KorgCompareVersions('', '0.4.0') < 0);
  AssertTrue(KorgCompareVersions('x.y', '0.4.0') < 0);
  AssertEquals(0, KorgCompareVersions('1', '1.0.0'));
end;

procedure TTestRegisterV03.TestAnnounceCodec;
var
  A, D: TKorgAnnounceMsg;
  B: TBytes;
  L: Integer;
begin
  A.Topic := 'kr.crl';
  A.Data := TBytes.Create(1, 2, 3);
  B := KorgEncodeAnnounce(A);
  AssertTrue(KorgDecodeAnnounce(B, D));
  AssertEquals('kr.crl', D.Topic);
  AssertEquals(3, Length(D.Data));
  for L := 0 to Length(B) - 1 do
    AssertFalse('truncated ' + IntToStr(L), KorgDecodeAnnounce(Copy(B, 0, L), D));
  A.Topic := '';
  AssertFalse('empty topic', KorgDecodeAnnounce(KorgEncodeAnnounce(A), D));
end;

{ TTestSessionV03 }

function TTestSessionV03.MakeSession(AMethod: TKorgConnectionMethod;
  out ATransport: TFakeTransport; AProbe: TSessionProbe; ARetryMs,
  AMaxRetries: Integer): IKorgPeerSession;
var
  Opt: TKorgSessionOptions;
begin
  Opt := KorgDefaultSessionOptions;
  Opt.RetryIntervalMs := ARetryMs;
  Opt.MaxRetries := AMaxRetries;
  Opt.HeartbeatTimeoutMs := 600000; // the fake never answers PING
  ATransport := TFakeTransport.Create(AMethod);
  Result := KorgCreateAndStartSession(ATransport, 'PEER', Opt);
  Result.SetOnDisconnected(@AProbe.OnDisconnected);
  Result.SetOnMessageFailed(@AProbe.OnFailed);
end;

procedure TTestSessionV03.TestMaxDataPayload;
begin
  AssertEquals(KORG_MAX_UDP_DATAGRAM - KORG_DATA_OVERHEAD, KorgMaxDataPayload(kcmUdpDirect));
  AssertEquals(KORG_MAX_UDP_DATAGRAM - KORG_DATA_OVERHEAD, KorgMaxDataPayload(kcmUnknown));
  AssertEquals(KORG_MAX_FRAME_SIZE - KORG_DATA_OVERHEAD, KorgMaxDataPayload(kcmTcpDirect));
  AssertEquals(KORG_MAX_FRAME_SIZE - KORG_DATA_OVERHEAD, KorgMaxDataPayload(kcmRelay));
  // the limit really fits a UDP datagram once encoded
  AssertTrue(KORG_FRAME_HEADER_SIZE + 19 + KorgMaxDataPayload(kcmUdpDirect) <= KORG_MAX_UDP_DATAGRAM);
end;

procedure TTestSessionV03.TestOversizeReliableRefusedWithoutSequenceGap;
var
  S: IKorgPeerSession;
  T: TFakeTransport;
  P: TSessionProbe;
  Big, Small: TBytes;
  Id: Int64;
  I: Integer;
begin
  P := TSessionProbe.Create;
  try
    S := MakeSession(kcmUdpDirect, T, P, 5000, 8);
    SetLength(Big, KorgMaxDataPayload(kcmUdpDirect) + 1);
    AssertEquals('oversize refused', 0, S.SendReliable(10, Big));
    SetLength(Small, 16);
    Id := S.SendReliable(10, Small);
    AssertTrue('small accepted', Id > 0);
    SetLength(Big, KorgMaxDataPayload(kcmUdpDirect));
    AssertTrue('exactly at the limit accepted', S.SendReliable(10, Big) > 0);
    for I := 1 to 50 do
    begin
      if T.ReliableSequences(10) = '1,2' then Break;
      Sleep(20);
    end;
    AssertEquals('no sequence consumed by the refused message', '1,2', T.ReliableSequences(10));
    AssertTrue('session still connected', S.Connected);
    S.Close;
    S := nil;
  finally
    P.Free;
  end;
end;

procedure TTestSessionV03.TestOversizeUnreliableRefused;
var
  S: IKorgPeerSession;
  T: TFakeTransport;
  P: TSessionProbe;
  Big: TBytes;
begin
  P := TSessionProbe.Create;
  try
    S := MakeSession(kcmUdpDirect, T, P, 5000, 8);
    SetLength(Big, KorgMaxDataPayload(kcmUdpDirect) + 1);
    AssertFalse(S.SendUnreliable(4, Big));
    SetLength(Big, 100);
    AssertTrue(S.SendUnreliable(4, Big));
    S.Close;
    S := nil;
  finally
    P.Free;
  end;
end;

procedure TTestSessionV03.TestSenderSurvivesTransportException;
var
  S: IKorgPeerSession;
  T: TFakeTransport;
  P: TSessionProbe;
  D: TBytes;
  I: Integer;
begin
  P := TSessionProbe.Create;
  try
    S := MakeSession(kcmUdpDirect, T, P, 5000, 8);
    T.RaiseOnNextUnreliable;
    SetLength(D, 10);
    AssertTrue(S.SendUnreliable(4, D)); // this frame makes the transport raise
    Sleep(100);
    AssertTrue(S.SendReliable(10, D) > 0);
    for I := 1 to 50 do
    begin
      if T.ReliableSequences(10) = '1' then Break;
      Sleep(20);
    end;
    AssertEquals('sender thread still alive after the exception', '1', T.ReliableSequences(10));
    AssertTrue('loss-tolerant failure does not end the session', S.Connected);
    S.Close;
    S := nil;
  finally
    P.Free;
  end;
end;

procedure TTestSessionV03.TestReliableFailureIsFatal;
var
  S: IKorgPeerSession;
  T: TFakeTransport;
  P: TSessionProbe;
  D: TBytes;
  T0: QWord;
begin
  P := TSessionProbe.Create;
  try
    S := MakeSession(kcmUdpDirect, T, P, 50, 3);
    SetLength(D, 8);
    AssertTrue(S.SendReliable(7, D) > 0);
    AssertTrue('session ends when a reliable message is given up',
      P.DisconnectedEvent.WaitFor(5000) = wrSignaled);
    AssertEquals('OnMessageFailed reports the real channel', 7, P.FailedChannel);
    AssertTrue('reason: ' + P.DisconnectReason, Pos('reliable delivery failed', P.DisconnectReason) > 0);
    AssertFalse('no longer connected', S.Connected);
    AssertEquals('further reliable sends refused', 0, S.SendReliable(7, D));
    AssertTrue('peer told with CLOSE', T.CountCommand(kcClose) >= 1);
    T0 := GetTickCount64;
    S.Close; // must not hang
    S := nil;
    AssertTrue('Close returned promptly', GetTickCount64 - T0 < 3000);
  finally
    P.Free;
  end;
end;

procedure TTestSessionV03.TestAckWhileSending;
var
  S: IKorgPeerSession;
  T: TFakeTransport;
  P: TSessionProbe;
  D: TDeliveryProbe;
  Msg: TBytes;
  I: Integer;
begin
  P := TSessionProbe.Create;
  D := TDeliveryProbe.Create;
  try
    S := MakeSession(kcmUdpDirect, T, P, 5000, 8);
    S.SetOnMessageDelivered(@D.OnDelivered);
    T.SetAckMode(1);
    SetLength(Msg, 32);
    for I := 1 to 300 do
      AssertTrue(S.SendReliable(9, Msg) > 0);
    for I := 1 to 200 do
    begin
      if D.Count = 300 then Break;
      Sleep(10);
    end;
    AssertEquals('every message delivered once', 300, D.Count);
    AssertTrue(S.Connected);
    S.Close;
    S := nil;
  finally
    D.Free;
    P.Free;
  end;
end;

procedure TTestSessionV03.TestAckWhileQueuedStress;
var
  S: IKorgPeerSession;
  T: TFakeTransport;
  P: TSessionProbe;
  D: TDeliveryProbe;
  A: TAckThread;
  Msg: TBytes;
  I: Integer;
begin
  RandSeed := 1234;
  P := TSessionProbe.Create;
  D := TDeliveryProbe.Create;
  try
    S := MakeSession(kcmUdpDirect, T, P, 20, 200); // retransmissions every 20 ms
    S.SetOnMessageDelivered(@D.OnDelivered);
    S.SetOnMessageFailed(@D.OnFailed);
    T.SetAckMode(2);
    A := TAckThread.Create(True);
    A.T := T;
    A.Start;
    try
      SetLength(Msg, 64);
      for I := 1 to 400 do
      begin
        AssertTrue(S.SendReliable(9, Msg) > 0);
        if I mod 20 = 0 then Sleep(5);
      end;
      for I := 1 to 800 do
      begin
        if D.Count = 400 then Break;
        Sleep(10);
      end;
    finally
      A.Terminate;
      A.WaitFor;
      A.Free;
    end;
    AssertEquals('every message delivered exactly once', 400, D.Count);
    AssertEquals('no message given up', 0, D.Failed);
    S.Close;
    S := nil;
  finally
    D.Free;
    P.Free;
  end;
end;

type
  PLossyItem = ^TLossyItem;
  TLossyItem = record
    ToSide: Integer;
    Command: TKorgCommand;
    Payload: TBytes;
    DueTick: QWord;
  end;

function TLossyEnd.GetMethod: TKorgConnectionMethod;
begin
  Result := kcmUdpDirect; // behaves like an unreliable datagram path
end;

function TLossyEnd.GetConnected: Boolean;
begin
  Result := not FMedium.Closed;
end;

function TLossyEnd.GetDescription: string;
begin
  Result := 'lossy';
end;

function TLossyEnd.Connect: Boolean;
begin
  Result := True;
end;

procedure TLossyEnd.Disconnect;
begin
end;

function TLossyEnd.SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
begin
  FMedium.Push(FSide, ACommand, APayload);
  Result := True;
end;

procedure TLossyEnd.SetOnFrame(AHandler: TKorgRawFrameEvent);
begin
  FMedium.Lock.Enter;
  try
    FOnFrame := AHandler;
  finally
    FMedium.Lock.Leave;
  end;
end;

procedure TLossyEnd.SetOnDisconnected(AHandler: TKorgRawNotifyEvent);
begin
  FOnDisconnected := AHandler;
end;

constructor TLossyMedium.Create;
begin
  Lock := TCriticalSection.Create;
  Pending := TList.Create;
  inherited Create(False);
end;

destructor TLossyMedium.Destroy;
var
  I: Integer;
begin
  Terminate;
  WaitFor;
  for I := 0 to Pending.Count - 1 do Dispose(PLossyItem(Pending[I]));
  Pending.Free;
  Lock.Free;
  inherited Destroy;
end;

procedure TLossyMedium.Push(AFromSide: Integer; ACommand: TKorgCommand; const APayload: TBytes);
var
  It: PLossyItem;
  Copies, K: Integer;
begin
  Lock.Enter;
  try
    if Closed then Exit;
    if Random(100) < 10 then
    begin
      Inc(Dropped);             // 10 % lost
      Exit;
    end;
    Copies := 1;
    if Random(100) < 5 then
    begin
      Copies := 2;              // 5 % duplicated
      Inc(Duplicated);
    end;
    for K := 1 to Copies do
    begin
      New(It);
      It^.ToSide := 1 - AFromSide;
      It^.Command := ACommand;
      It^.Payload := Copy(APayload);
      It^.DueTick := GetTickCount64 + QWord(Random(25)); // random delay: reordering
      Pending.Add(It);
    end;
  finally
    Lock.Leave;
  end;
end;

procedure TLossyMedium.Execute;
var
  I: Integer;
  It: PLossyItem;
  H: TKorgRawFrameEvent;
  E: TLossyEnd;
begin
  while not Terminated do
  begin
    It := nil;
    H := nil;
    Lock.Enter;
    try
      for I := 0 to Pending.Count - 1 do
        if PLossyItem(Pending[I])^.DueTick <= GetTickCount64 then
        begin
          It := PLossyItem(Pending[I]);
          Pending.Delete(I);
          Break;
        end;
      if Assigned(It) then
      begin
        E := Ends[It^.ToSide];
        if Assigned(E) then H := E.FOnFrame;
        Inc(Delivered);
      end;
    finally
      Lock.Leave;
    end;
    if Assigned(It) then
    begin
      if Assigned(H) then H(E, It^.Command, It^.Payload);
      Dispose(It);
    end
    else
      Sleep(1);
  end;
end;

constructor TOrderProbe.Create;
begin
  Lock := TCriticalSection.Create;
  Reliable := TStringList.Create;
  LastUnreliable := -1;
end;

destructor TOrderProbe.Destroy;
begin
  Reliable.Free;
  Lock.Free;
  inherited Destroy;
end;

procedure TOrderProbe.OnData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind; const AData: TBytes);
var
  V: Integer;
begin
  Lock.Enter;
  try
    if AKind = kdkReliable then
      Reliable.Add(KorgBytesToStr(AData))
    else
    begin
      V := StrToIntDef(KorgBytesToStr(AData), -1);
      if V <= LastUnreliable then Inc(Regressions);
      LastUnreliable := V;
      Inc(UnreliableCount);
    end;
  finally
    Lock.Leave;
  end;
end;

procedure TTestSessionV03.TestLossyLinkReliableOrdering;
const
  N = 400;
var
  M: TLossyMedium;
  A, B: IKorgPeerSession;
  EA, EB: TLossyEnd;
  PA, PB: TOrderProbe;
  Opt: TKorgSessionOptions;
  I, Waited: Integer;
  Ok: Boolean;
begin
  RandSeed := 4321;
  M := TLossyMedium.Create;
  PA := TOrderProbe.Create;
  PB := TOrderProbe.Create;
  try
    EA := TLossyEnd.Create;
    EA.FMedium := M;
    EA.FSide := 0;
    EB := TLossyEnd.Create;
    EB.FMedium := M;
    EB.FSide := 1;
    M.Ends[0] := EA;
    M.Ends[1] := EB;
    Opt := KorgDefaultSessionOptions;
    Opt.RetryIntervalMs := 60;
    Opt.MaxRetries := 100;
    Opt.HeartbeatTimeoutMs := 600000;
    A := KorgCreateAndStartSession(EA, 'B', Opt);
    B := KorgCreateAndStartSession(EB, 'A', Opt);
    A.SetOnData(@PA.OnData);
    B.SetOnData(@PB.OnData);
    for I := 1 to N do
    begin
      AssertTrue(A.SendReliable(10, KorgBytes(IntToStr(I))) > 0);
      AssertTrue(B.SendReliable(10, KorgBytes(IntToStr(I))) > 0);
      A.SendUnreliable(11, KorgBytes(IntToStr(I)));
      if I mod 10 = 0 then Sleep(2);
    end;
    Waited := 0;
    repeat
      Sleep(100);
      Inc(Waited, 100);
      PA.Lock.Enter;
      PB.Lock.Enter;
      Ok := (PA.Reliable.Count >= N) and (PB.Reliable.Count >= N);
      PB.Lock.Leave;
      PA.Lock.Leave;
    until Ok or (Waited > 30000);
    AssertTrue(Format('the medium lost %d and duplicated %d frames', [M.Dropped, M.Duplicated]),
      (M.Dropped > 50) and (M.Duplicated > 10));
    AssertEquals('A -> B: every reliable message delivered', N, PB.Reliable.Count);
    AssertEquals('B -> A: every reliable message delivered', N, PA.Reliable.Count);
    for I := 1 to N do
    begin
      AssertEquals('in order, once (A->B)', IntToStr(I), PB.Reliable[I - 1]);
      AssertEquals('in order, once (B->A)', IntToStr(I), PA.Reliable[I - 1]);
    end;
    AssertEquals('unreliable: never an older frame after a newer one', 0, PB.Regressions);
    AssertTrue('unreliable: losses tolerated, newest wins', PB.UnreliableCount < N);
    AssertTrue(A.Connected and B.Connected);
    A.Close;
    B.Close;
    M.Lock.Enter;
    M.Closed := True;
    M.Lock.Leave;
    A := nil;
    B := nil;
  finally
    M.Free;
    PB.Free;
    PA.Free;
  end;
end;

initialization
  RegisterTest(TTestRegisterV03);
  RegisterTest(TTestSessionV03);
end.
