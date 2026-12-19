{ KorgRemoteManager - network link of one session and record protection.

  TKRLink wraps the IKorgPeerSession produced by KorgNetworkLibrary:
    * outgoing: Send(Channel, Raw) -> SendReliable (channels 0, 3, 4, 6) or
      SendUnreliable (channel 5);
    * incoming: the network reader thread calls OnData; the link forwards
      to the session (which only queues it) and counts bytes.
  It never interprets the bytes.

  IKRRecordProtection seals / opens every application message
  (docs/ARCHITECTURE.md §7.5). Phase 4 ships only TKRInsecureProtection
  (identity transform, IsSecure = False), used solely when
  AllowInsecureDevelopment is enabled on BOTH sides; phase 6 adds the
  AES-256-CTR + HMAC-SHA256 implementation in KorgRemoteSecurity. }
unit KRLink;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs,
  Korg.Network.Types, Korg.Network.Session, KRTypes, KRBridge;

type
  IKRRecordProtection = interface
    ['{6F0B7A2E-3C1D-4E55-9A0B-2D7C9E4F1A31}']
    function Seal(AChannel: Word; const APlain: TBytes): TBytes;
    { False = forged, replayed, reordered or corrupted record. }
    function Open(AChannel: Word; const ARecord: TBytes; out APlain: TBytes): Boolean;
    { Bytes added by Seal. }
    function Overhead: Integer;
    function IsSecure: Boolean;
    function Description: string;
  end;

  { Development only: no confidentiality, no integrity, no authenticity. }
  TKRInsecureProtection = class(TInterfacedObject, IKRRecordProtection)
  public
    function Seal(AChannel: Word; const APlain: TBytes): TBytes;
    function Open(AChannel: Word; const ARecord: TBytes; out APlain: TBytes): Boolean;
    function Overhead: Integer;
    function IsSecure: Boolean;
    function Description: string;
  end;

  TKRLinkDataEvent = procedure(Sender: TObject; AChannel: Word; const AData: TBytes) of object;
  TKRLinkClosedEvent = procedure(Sender: TObject; const AReason: string) of object;

  TKRLink = class
  private
    FSession: IKorgPeerSession;
    FPeerId: string;
    FLock: TCriticalSection;
    FOnData: TKRLinkDataEvent;
    FOnClosed: TKRLinkClosedEvent;
    FClosedFired: Boolean;
    FBytesIn, FBytesOut: QWord;
    FMessagesIn, FMessagesOut: QWord;
    FSendFailures: QWord;
    FWaitId: Int64;
    FWaitEvent: TEvent;
    procedure HandleDelivered(Sender: TObject; AMessageId: Int64; AChannel: Word);
    procedure HandleData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind;
      const AData: TBytes);
    procedure HandleDisconnected(Sender: TObject; const AReason: string);
  public
    constructor Create(ASession: IKorgPeerSession; const APeerId: string);
    destructor Destroy; override;
    { Sets the handlers and starts delivering (data received before is
      not lost: the network session buffers nothing, so call it at once). }
    procedure Attach(AOnData: TKRLinkDataEvent; AOnClosed: TKRLinkClosedEvent);
    { Detaches the handlers; no event is fired afterwards. }
    procedure Detach;
    function Send(AChannel: Word; const ARaw: TBytes): Boolean;
    { Reliable send that waits (up to ATimeoutMs) for the peer's
      acknowledgement. Used for Disconnect, so that closing the network
      session right after does not lose it. One waiter at a time. }
    function SendAndWait(AChannel: Word; const ARaw: TBytes; ATimeoutMs: Cardinal): Boolean;
    function Connected: Boolean;
    { Largest raw message the transport accepts. }
    function MaxRawMessage: Integer;
    function Transport: TKRTransportKind;
    procedure Close;
    procedure GetCounters(out ABytesIn, ABytesOut, AMsgIn, AMsgOut, AFailures: QWord);
    property PeerId: string read FPeerId;
  end;

function KRIsReliableChannel(AChannel: Word): Boolean;

implementation

function KRIsReliableChannel(AChannel: Word): Boolean;
begin
  Result := AChannel <> KR_CHANNEL_TELEMETRY;
end;

{ TKRInsecureProtection }

function TKRInsecureProtection.Seal(AChannel: Word; const APlain: TBytes): TBytes;
begin
  Result := APlain;
end;

function TKRInsecureProtection.Open(AChannel: Word; const ARecord: TBytes; out APlain: TBytes): Boolean;
begin
  APlain := ARecord;
  Result := Length(ARecord) > 0;
end;

function TKRInsecureProtection.Overhead: Integer;
begin
  Result := 0;
end;

function TKRInsecureProtection.IsSecure: Boolean;
begin
  Result := False;
end;

function TKRInsecureProtection.Description: string;
begin
  Result := 'INSECURE development mode: no encryption, identities not verified';
end;

{ TKRLink }

constructor TKRLink.Create(ASession: IKorgPeerSession; const APeerId: string);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FWaitEvent := TEvent.Create(nil, True, False, '');
  FSession := ASession;
  FPeerId := APeerId;
end;

destructor TKRLink.Destroy;
begin
  Detach;
  Close;
  FSession := nil;
  FWaitEvent.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKRLink.Attach(AOnData: TKRLinkDataEvent; AOnClosed: TKRLinkClosedEvent);
begin
  FLock.Enter;
  try
    FOnData := AOnData;
    FOnClosed := AOnClosed;
  finally
    FLock.Leave;
  end;
  FSession.SetOnData(@HandleData);
  FSession.SetOnDisconnected(@HandleDisconnected);
  FSession.SetOnMessageDelivered(@HandleDelivered);
end;

procedure TKRLink.Detach;
begin
  FLock.Enter;
  try
    FOnData := nil;
    FOnClosed := nil;
  finally
    FLock.Leave;
  end;
  if Assigned(FSession) then
  begin
    FSession.SetOnData(nil);
    FSession.SetOnDisconnected(nil);
    FSession.SetOnMessageDelivered(nil);
  end;
end;

procedure TKRLink.HandleDelivered(Sender: TObject; AMessageId: Int64; AChannel: Word);
begin
  FLock.Enter;
  try
    if (FWaitId <> 0) and (AMessageId = FWaitId) then
      FWaitEvent.SetEvent;
  finally
    FLock.Leave;
  end;
end;

function TKRLink.SendAndWait(AChannel: Word; const ARaw: TBytes; ATimeoutMs: Cardinal): Boolean;
var
  Id: Int64;
begin
  Result := False;
  if not Assigned(FSession) or not KRIsReliableChannel(AChannel) then Exit;
  FLock.Enter;
  try
    FWaitEvent.ResetEvent;
    FWaitId := -1; // set below; a delivery that races with the assignment is caught by the id check
  finally
    FLock.Leave;
  end;
  Id := FSession.SendReliable(AChannel, ARaw);
  if Id <= 0 then Exit;
  FLock.Enter;
  try
    FWaitId := Id;
  finally
    FLock.Leave;
  end;
  // If the acknowledgement arrived before FWaitId was assigned, the wait
  // simply times out: the message was delivered anyway, the caller only
  // loses ATimeoutMs.
  Result := FWaitEvent.WaitFor(ATimeoutMs) = wrSignaled;
  FLock.Enter;
  try
    FWaitId := 0;
  finally
    FLock.Leave;
  end;
end;

procedure TKRLink.HandleData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind;
  const AData: TBytes);
var
  H: TKRLinkDataEvent;
begin
  if AKind = kdkFile then Exit; // file transfers of the network layer are not used (§13)
  FLock.Enter;
  try
    Inc(FBytesIn, Length(AData));
    Inc(FMessagesIn);
    H := FOnData;
  finally
    FLock.Leave;
  end;
  if Assigned(H) then
    H(Self, AChannel, AData);
end;

procedure TKRLink.HandleDisconnected(Sender: TObject; const AReason: string);
var
  H: TKRLinkClosedEvent;
begin
  FLock.Enter;
  try
    if FClosedFired then Exit;
    FClosedFired := True;
    H := FOnClosed;
  finally
    FLock.Leave;
  end;
  if Assigned(H) then
    H(Self, AReason);
end;

function TKRLink.Send(AChannel: Word; const ARaw: TBytes): Boolean;
begin
  Result := False;
  if not Assigned(FSession) then Exit;
  if KRIsReliableChannel(AChannel) then
    Result := FSession.SendReliable(AChannel, ARaw) > 0
  else
    Result := FSession.SendUnreliable(AChannel, ARaw);
  FLock.Enter;
  try
    if Result then
    begin
      Inc(FBytesOut, Length(ARaw));
      Inc(FMessagesOut);
    end
    else
      Inc(FSendFailures);
  finally
    FLock.Leave;
  end;
end;

function TKRLink.Connected: Boolean;
begin
  Result := Assigned(FSession) and FSession.Connected;
end;

function TKRLink.MaxRawMessage: Integer;
begin
  if Assigned(FSession) then
    Result := KorgMaxDataPayload(FSession.ConnectionMethod)
  else
    Result := KorgMaxDataPayload(kcmUnknown);
end;

function TKRLink.Transport: TKRTransportKind;
begin
  if Assigned(FSession) then
    Result := KRTransportFromNetwork(FSession.ConnectionMethod)
  else
    Result := ktkUnknown;
end;

procedure TKRLink.Close;
begin
  if Assigned(FSession) then
    FSession.Close;
end;

procedure TKRLink.GetCounters(out ABytesIn, ABytesOut, AMsgIn, AMsgOut, AFailures: QWord);
begin
  FLock.Enter;
  try
    ABytesIn := FBytesIn;
    ABytesOut := FBytesOut;
    AMsgIn := FMessagesIn;
    AMsgOut := FMessagesOut;
    AFailures := FSendFailures;
  finally
    FLock.Leave;
  end;
end;

end.
