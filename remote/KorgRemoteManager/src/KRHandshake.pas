{ KorgRemoteManager - session handshake (docs/ARCHITECTURE.md §7.4).

  TKRHandshake is the abstract step machine the session runs on its
  control thread: it consumes the raw control-channel messages received
  before Accept and produces, when done, the authenticated identity of the
  peer and the IKRRecordProtection for everything that follows.

  Phase 4 ships only TKRInsecureHandshake (suite 0,
  KR_SUITE_INSECURE_DEVELOPMENT): the same messages and sequence as the
  real handshake (ClientHello, HostHello, HostAuth, ClientAuth), but no key
  exchange, no signatures and identities that are only CLAIMED
  (Verified = False). Both sides refuse it unless AllowInsecure is set.
  Phase 6 adds the SIGMA-I handshake (X25519 / Ed25519 / HKDF) in
  KorgRemoteSecurity with the same interface. }
unit KRHandshake;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, KRTypes, KRProtocol, KRLink, KRRandom;

type
  TKRIdentity = record
    Id: string;              // device id or operator id
    DisplayName: string;
    IsDevice: Boolean;
    Role: TKRRole;           // operators
    MaxPermissions: TKRPermissions; // upper bound from the credential
    Verified: Boolean;       // proven cryptographically (never in development mode)
    CertSerial: QWord;       // verified identities: certificate serial ...
    CertNotAfter: Int64;     // ... and end of validity (Unix seconds, UTC)
  end;

  TKRHandshakeStatus = (khsContinue, khsDone, khsFailed);
  TKRHandshakeRole = (khrClient, khrHost);

  { Sends one raw message on the control channel. }
  TKRRawSender = function(const ARaw: TBytes): Boolean of object;

  TKRHandshake = class
  protected
    FRole: TKRHandshakeRole;
    FLocal: TKRIdentity;
    FSend: TKRRawSender;
    FPeer: TKRIdentity;
    FFailReason: TKRCloseReason;
    FFailDetail: string;
    FProtection: IKRRecordProtection;
    FVersion: Word;
    FPeerProduct: string;       // informative: product and version of the peer
    { client inputs / host outputs }
    FMode: TKRSessionMode;
    FRequested: TKRPermissions;
    FResumeToken: TBytes;
    FAccessPassword: string;
    FExpectedPeerId: string;
    function Fail(AReason: TKRCloseReason; const ADetail: string): TKRHandshakeStatus;
  public
    constructor Create(ARole: TKRHandshakeRole; const ALocal: TKRIdentity; ASend: TKRRawSender);
    { Client: sends the first message. Host: nothing. }
    procedure Start; virtual; abstract;
    function Feed(const ARaw: TBytes): TKRHandshakeStatus; virtual; abstract;
    { Called periodically until done (ms clock): retransmissions. The first
      message can be lost because the network library starts a session
      before the application attaches its handlers on the other side. }
    procedure Tick(ANowMs: QWord); virtual;
    function IsSecure: Boolean; virtual; abstract;
    property Role: TKRHandshakeRole read FRole;
    property Peer: TKRIdentity read FPeer;
    property FailReason: TKRCloseReason read FFailReason;
    property FailDetail: string read FFailDetail;
    { Valid after khsDone. After khsFailed it may be assigned too: then the
      peer already uses these keys and the Reject must be sealed with them. }
    property Protection: IKRRecordProtection read FProtection;
    property Version: Word read FVersion;
    property PeerProduct: string read FPeerProduct;
    { Client: set before Start. Host: available after khsDone. }
    property Mode: TKRSessionMode read FMode write FMode;
    property RequestedPermissions: TKRPermissions read FRequested write FRequested;
    property ResumeToken: TBytes read FResumeToken write FResumeToken;
    { Attended sessions: the password shown by the assisted computer. }
    property AccessPassword: string read FAccessPassword write FAccessPassword;
    { Client: id the operator typed; the host identity must match it. }
    property ExpectedPeerId: string read FExpectedPeerId write FExpectedPeerId;
  end;

  TKRInsecureHandshake = class(TKRHandshake)
  private
    FAllowInsecure: Boolean;
    FStep: Integer;
    FHostHelloSeen: Boolean;
    FHello: TBytes;          // client: ClientHello as sent (retransmitted identically)
    FHelloSentAt: QWord;
    FHelloRetries: Integer;
    FHelloFromClient: TBytes; // host: the ClientHello accepted (duplicates ignored)
  public
    constructor Create(ARole: TKRHandshakeRole; const ALocal: TKRIdentity; ASend: TKRRawSender;
      AAllowInsecure: Boolean);
    procedure Start; override;
    function Feed(const ARaw: TBytes): TKRHandshakeStatus; override;
    procedure Tick(ANowMs: QWord); override;
    function IsSecure: Boolean; override;
  end;

{ Development "certificate": text that only CLAIMS an identity. }
function KRDevCredential(const AIdentity: TKRIdentity): TBytes;
function KRParseDevCredential(const ACredential: TBytes; out AIdentity: TKRIdentity): Boolean;

const
  KR_PRODUCT_NAME = 'KorgRemote';

implementation

const
  DEV_PREFIX = 'KRDEV1';

function CleanField(const S: string): string;
var
  I: Integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if (Result[I] = '|') or (Result[I] < ' ') then
      Result[I] := ' ';
end;

function KRDevCredential(const AIdentity: TKRIdentity): TBytes;
var
  S: string;
begin
  if AIdentity.IsDevice then
    S := DEV_PREFIX + '|device|' + CleanField(AIdentity.Id) + '|' + CleanField(AIdentity.DisplayName)
  else
    S := DEV_PREFIX + '|operator|' + CleanField(AIdentity.Id) + '|' +
      CleanField(AIdentity.DisplayName) + '|' + IntToStr(Ord(AIdentity.Role));
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function KRParseDevCredential(const ACredential: TBytes; out AIdentity: TKRIdentity): Boolean;
var
  S: string;
  Parts: TStringArray;
  R: Integer;
begin
  Result := False;
  AIdentity := Default(TKRIdentity);
  if (Length(ACredential) = 0) or (Length(ACredential) > KR_MAX_CERTIFICATE) then Exit;
  SetLength(S, Length(ACredential));
  Move(ACredential[0], S[1], Length(ACredential));
  Parts := S.Split('|');
  if (Length(Parts) < 4) or (Parts[0] <> DEV_PREFIX) or (Parts[2] = '') or
     (Length(Parts[2]) > 64) or (Length(Parts[3]) > KR_MAX_NAME_LENGTH) then Exit;
  AIdentity.Id := Parts[2];
  AIdentity.DisplayName := Parts[3];
  AIdentity.Verified := False;
  if Parts[1] = 'device' then
  begin
    AIdentity.IsDevice := True;
    AIdentity.MaxPermissions := [];
    Result := Length(Parts) = 4;
  end
  else if Parts[1] = 'operator' then
  begin
    if (Length(Parts) <> 5) or not TryStrToInt(Parts[4], R) or (R < 0) or (R > Ord(High(TKRRole))) then
      Exit;
    AIdentity.Role := TKRRole(R);
    AIdentity.MaxPermissions := KRRolePermissions(AIdentity.Role);
    Result := True;
  end;
end;

{ TKRHandshake }

constructor TKRHandshake.Create(ARole: TKRHandshakeRole; const ALocal: TKRIdentity; ASend: TKRRawSender);
begin
  inherited Create;
  FRole := ARole;
  FLocal := ALocal;
  FSend := ASend;
  FFailReason := kcrNone;
  FMode := ksmAttended;
end;

procedure TKRHandshake.Tick(ANowMs: QWord);
begin
end;

function TKRHandshake.Fail(AReason: TKRCloseReason; const ADetail: string): TKRHandshakeStatus;
begin
  FFailReason := AReason;
  FFailDetail := ADetail;
  Result := khsFailed;
end;

{ TKRInsecureHandshake }

constructor TKRInsecureHandshake.Create(ARole: TKRHandshakeRole; const ALocal: TKRIdentity;
  ASend: TKRRawSender; AAllowInsecure: Boolean);
begin
  inherited Create(ARole, ALocal, ASend);
  FAllowInsecure := AAllowInsecure;
end;

function TKRInsecureHandshake.IsSecure: Boolean;
begin
  Result := False;
end;

function ZeroBytes(N: Integer): TBytes;
begin
  Result := nil;
  SetLength(Result, N);
  if N > 0 then FillChar(Result[0], N, 0);
end;

procedure TKRInsecureHandshake.Start;
var
  H: TKRClientHello;
begin
  if FRole <> khrClient then Exit;
  H := Default(TKRClientHello);
  H.VersionMin := KRProtocolVersion(KR_PROTOCOL_MAJOR, 0);
  H.VersionMax := KRProtocolVersion(KR_PROTOCOL_MAJOR, KR_PROTOCOL_MINOR);
  H.Suites := TBytes.Create(KR_SUITE_INSECURE_DEVELOPMENT);
  H.EphemeralKey := ZeroBytes(KR_X25519_KEY_SIZE); // no key exchange in development mode
  H.Nonce := KRRandomBytes(KR_NONCE_SIZE);
  H.Product := KR_PRODUCT_NAME + ' ' + KR_PRODUCT_VERSION;
  FHello := KREncodeClientHello(H);
  FSend(FHello);
  FHelloSentAt := GetTickCount64;
  FStep := 1;
end;

procedure TKRInsecureHandshake.Tick(ANowMs: QWord);
begin
  if (FRole = khrClient) and (FStep = 1) and not FHostHelloSeen and (FHelloRetries < 5) and
     (ANowMs - FHelloSentAt >= 1000) then
  begin
    Inc(FHelloRetries);
    FHelloSentAt := ANowMs;
    FSend(FHello);
  end;
end;

function TKRInsecureHandshake.Feed(const ARaw: TBytes): TKRHandshakeStatus;
var
  T: Byte;
  CH: TKRClientHello;
  HH: TKRHostHello;
  HA: TKRHostAuth;
  CA: TKRClientAuth;
  RJ: TKRReject;
  V: Word;
  I: Integer;
  HasSuite: Boolean;
begin
  Result := khsContinue;
  if not KRPeekMessageType(ARaw, T) then
    Exit(Fail(kcrProtocolError, 'malformed handshake message'));

  if FRole = khrHost then
  begin
    case T of
      KR_MSG_CLIENT_HELLO:
        begin
          // a retransmission of the hello already answered: ignore it
          if (FStep = 1) and (Length(ARaw) = Length(FHelloFromClient)) and
             (CompareByte(ARaw[0], FHelloFromClient[0], Length(ARaw)) = 0) then
            Exit(khsContinue);
          if FStep <> 0 then Exit(Fail(kcrProtocolError, 'unexpected ClientHello'));
          if not KRDecodeClientHello(ARaw, CH) then Exit(Fail(kcrProtocolError, 'invalid ClientHello'));
          FPeerProduct := CH.Product;
          if not KRNegotiateVersion(CH.VersionMin, CH.VersionMax,
             KRProtocolVersion(KR_PROTOCOL_MAJOR, 0),
             KRProtocolVersion(KR_PROTOCOL_MAJOR, KR_PROTOCOL_MINOR), V) then
            Exit(Fail(kcrIncompatibleVersion, 'no common protocol version'));
          HasSuite := False;
          for I := 0 to High(CH.Suites) do
            if CH.Suites[I] = KR_SUITE_INSECURE_DEVELOPMENT then HasSuite := True;
          if not HasSuite then
            Exit(Fail(kcrSecurityError, 'no common cipher suite (this build supports only the ' +
              'insecure development suite)'));
          if not FAllowInsecure then
            Exit(Fail(kcrSecurityError, 'insecure development mode is disabled on this computer'));
          FVersion := V;
          HH := Default(TKRHostHello);
          HH.Version := V;
          HH.Suite := KR_SUITE_INSECURE_DEVELOPMENT;
          HH.EphemeralKey := ZeroBytes(KR_X25519_KEY_SIZE);
          HH.Nonce := KRRandomBytes(KR_NONCE_SIZE);
          HH.Product := KR_PRODUCT_NAME + ' ' + KR_PRODUCT_VERSION;
          FSend(KREncodeHostHello(HH));
          HA := Default(TKRHostAuth);
          HA.Proof.Certificate := KRDevCredential(FLocal);
          HA.Proof.Signature := ZeroBytes(KR_ED25519_SIGNATURE_SIZE); // NOT a signature
          FSend(KREncodeHostAuth(HA));
          FHelloFromClient := Copy(ARaw);
          FStep := 1;
        end;
      KR_MSG_CLIENT_AUTH:
        begin
          if FStep <> 1 then Exit(Fail(kcrProtocolError, 'unexpected ClientAuth'));
          if not KRDecodeClientAuth(ARaw, CA) then Exit(Fail(kcrProtocolError, 'invalid ClientAuth'));
          if not KRParseDevCredential(CA.Proof.Certificate, FPeer) or FPeer.IsDevice then
            Exit(Fail(kcrAuthenticationFailed, 'invalid operator credential'));
          FMode := CA.Mode;
          FRequested := CA.RequestedPermissions;
          FResumeToken := CA.ResumeToken;
          FAccessPassword := CA.AccessPassword;
          FProtection := TKRInsecureProtection.Create;
          FStep := 2;
          Result := khsDone;
        end;
    else
      Result := Fail(kcrProtocolError, Format('unexpected message %d during the handshake', [T]));
    end;
  end
  else // client
  begin
    case T of
      KR_MSG_HOST_HELLO:
        begin
          if (FStep <> 1) or FHostHelloSeen then Exit(Fail(kcrProtocolError, 'unexpected HostHello'));
          if not KRDecodeHostHello(ARaw, HH) then Exit(Fail(kcrProtocolError, 'invalid HostHello'));
          FPeerProduct := HH.Product;
          if HH.Suite <> KR_SUITE_INSECURE_DEVELOPMENT then
            Exit(Fail(kcrSecurityError, 'host chose a suite this build does not support'));
          if not FAllowInsecure then
            Exit(Fail(kcrSecurityError, 'insecure development mode is disabled on this computer'));
          if (KRVersionMajor(HH.Version) <> KR_PROTOCOL_MAJOR) or
             (HH.Version > KRProtocolVersion(KR_PROTOCOL_MAJOR, KR_PROTOCOL_MINOR)) then
            Exit(Fail(kcrIncompatibleVersion, 'host chose an unsupported version'));
          FVersion := HH.Version;
          FHostHelloSeen := True;
        end;
      KR_MSG_HOST_AUTH:
        begin
          if not FHostHelloSeen or (FStep <> 1) then Exit(Fail(kcrProtocolError, 'unexpected HostAuth'));
          if not KRDecodeHostAuth(ARaw, HA) then Exit(Fail(kcrProtocolError, 'invalid HostAuth'));
          if not KRParseDevCredential(HA.Proof.Certificate, FPeer) or not FPeer.IsDevice then
            Exit(Fail(kcrAuthenticationFailed, 'invalid device credential'));
          if (FExpectedPeerId <> '') and (FPeer.Id <> FExpectedPeerId) then
            Exit(Fail(kcrAuthenticationFailed, Format('connected computer claims id %s, expected %s',
              [FPeer.Id, FExpectedPeerId])));
          CA := Default(TKRClientAuth);
          CA.Proof.Certificate := KRDevCredential(FLocal);
          CA.Proof.Signature := ZeroBytes(KR_ED25519_SIGNATURE_SIZE);
          CA.Mode := FMode;
          CA.RequestedPermissions := FRequested;
          CA.ResumeToken := FResumeToken;
          CA.AccessPassword := FAccessPassword;
          FSend(KREncodeClientAuth(CA));
          FProtection := TKRInsecureProtection.Create;
          FStep := 2;
          Result := khsDone;
        end;
      KR_MSG_REJECT:
        begin
          // the host refused before the handshake completed (version, suite...)
          if KRDecodeReject(ARaw, RJ) then
            Result := Fail(RJ.Reason, RJ.Detail)
          else
            Result := Fail(kcrProtocolError, 'invalid Reject');
        end;
    else
      Result := Fail(kcrProtocolError, Format('unexpected message %d during the handshake', [T]));
    end;
  end;
end;

end.
