{ KorgRemoteManager - authenticated handshake, suite 1
  (X25519 / Ed25519 / HKDF-SHA256 / AES-256-CTR / HMAC-SHA256), SIGMA-I
  design as in TLS 1.3 / IKEv2 (docs/ARCHITECTURE.md §7.4, docs/SECURITY.md).

    C -> H  ClientHello  {versions, suites=[1], eC, nC}                    (clear)
    H -> C  HostHello    {version, suite 1, eH, nH}                        (clear)
            T1 = SHA-256(ClientHello || HostHello)   (bytes as on the wire)
            hs = HKDF(X25519(e, e'), salt=T1, "KR-HS-V1", 128)
    H -> C  [hs H->C] HostAuth  {CertDevice, Ed25519(dev, "KR-SIGMA-HOST-V1" || T1)}
            T2 = SHA-256(T1 || HostAuth)
    C -> H  [hs C->H] ClientAuth {CertOperator, Ed25519(op, "KR-SIGMA-CLIENT-V1" || T2),
                                  mode, permissions, resume token}
            T3 = SHA-256(T2 || ClientAuth)
            app = HKDF(X25519(e, e'), salt=T3, "KR-APP-V1", 128)

  Checks: certificates signed by the company CA, valid now, not revoked,
  of the right kind; the device certificate must be for EXACTLY the id the
  operator typed (a compromised rendezvous cannot redirect the session);
  signatures over the transcript (no key substitution, no replay: fresh
  ephemeral keys and nonces at every connection). Ephemeral keys and the
  shared secret are wiped when the handshake ends.

  TKRHostHandshakeSelector lets a host accept suite 1, and suite 0 (insecure
  development) only when explicitly allowed. }
unit KRSecureHandshake;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, KRTypes, KRProtocol, KRLink, KRHandshake, KRRecordLayer,
  KRCrypto, KRCertificates, KRKeyStore;

type
  TKRSecureHandshake = class(TKRHandshake)
  private
    FCred: TKRCredentials;
    FRevocation: TKRRevocationList;
    FStep: Integer;
    FEphPriv, FEphPub, FShared: TBytes;
    FHelloRaw: TBytes;        // ClientHello as sent / received
    FHelloSentAt: QWord;
    FHelloRetries: Integer;
    FT1, FT2: TBytes;
    FHsC2H, FHsH2C: TKRDirectionKeys;
    FHsProt: IKRRecordProtection;
    procedure Wipe;
    procedure DeriveHandshakeKeys(const AHostHelloRaw: TBytes);
    procedure DeriveApplicationKeys(const AClientAuthPlain: TBytes);
    function VerifyPeer(const AProof: TKRIdentityProof; AKind: TKRCertKind; const ALabel: string;
      const ATranscript: TBytes): TKRHandshakeStatus;
  public
    constructor Create(ARole: TKRHandshakeRole; const ALocal: TKRIdentity;
      ASend: TKRRawSender; const ACredentials: TKRCredentials; ARevocation: TKRRevocationList);
    destructor Destroy; override;
    procedure Start; override;
    function Feed(const ARaw: TBytes): TKRHandshakeStatus; override;
    procedure Tick(ANowMs: QWord); override;
    function IsSecure: Boolean; override;
  end;

  { Host side: picks the handshake from the suites offered in ClientHello. }
  TKRHostHandshakeSelector = class(TKRHandshake)
  private
    FCred: TKRCredentials;
    FRevocation: TKRRevocationList;
    FAllowInsecure: Boolean;
    FInner: TKRHandshake;
    procedure CopyResults;
  public
    constructor Create(const ALocal: TKRIdentity; ASend: TKRRawSender;
      const ACredentials: TKRCredentials; ARevocation: TKRRevocationList; AAllowInsecure: Boolean);
    destructor Destroy; override;
    procedure Start; override;
    function Feed(const ARaw: TBytes): TKRHandshakeStatus; override;
    procedure Tick(ANowMs: QWord); override;
    function IsSecure: Boolean; override;
  end;

implementation

const
  HOST_LABEL = 'KR-SIGMA-HOST-V1';
  CLIENT_LABEL = 'KR-SIGMA-CLIENT-V1';

{ TKRSecureHandshake }

constructor TKRSecureHandshake.Create(ARole: TKRHandshakeRole; const ALocal: TKRIdentity;
  ASend: TKRRawSender; const ACredentials: TKRCredentials; ARevocation: TKRRevocationList);
begin
  inherited Create(ARole, ALocal, ASend);
  FCred := ACredentials;
  FRevocation := ARevocation;
end;

destructor TKRSecureHandshake.Destroy;
begin
  Wipe;
  inherited Destroy;
end;

procedure TKRSecureHandshake.Wipe;
begin
  KRWipe(FEphPriv);
  KRWipe(FShared);
  KRWipe(FHsC2H.Enc);
  KRWipe(FHsC2H.Mac);
  KRWipe(FHsH2C.Enc);
  KRWipe(FHsH2C.Mac);
  FHsProt := nil;
end;

function TKRSecureHandshake.IsSecure: Boolean;
begin
  Result := True;
end;

procedure TKRSecureHandshake.DeriveHandshakeKeys(const AHostHelloRaw: TBytes);
begin
  FT1 := KRSha256(KRConcat([FHelloRaw, AHostHelloRaw]));
  KRSplitKeys(KRHkdfSha256(FShared, FT1, KRBytesOf('KR-HS-V1'), 128), FHsC2H, FHsH2C);
  if FRole = khrHost then
    FHsProt := TKRSecureProtection.Create(FHsH2C, FHsC2H, 'handshake')
  else
    FHsProt := TKRSecureProtection.Create(FHsC2H, FHsH2C, 'handshake');
end;

procedure TKRSecureHandshake.DeriveApplicationKeys(const AClientAuthPlain: TBytes);
var
  T3: TBytes;
  C2H, H2C: TKRDirectionKeys;
begin
  T3 := KRSha256(KRConcat([FT2, AClientAuthPlain]));
  KRSplitKeys(KRHkdfSha256(FShared, T3, KRBytesOf('KR-APP-V1'), 128), C2H, H2C);
  if FRole = khrHost then
    FProtection := TKRSecureProtection.Create(H2C, C2H,
      'X25519 / Ed25519 / AES-256-CTR / HMAC-SHA256')
  else
    FProtection := TKRSecureProtection.Create(C2H, H2C,
      'X25519 / Ed25519 / AES-256-CTR / HMAC-SHA256');
  KRWipe(C2H.Enc);
  KRWipe(C2H.Mac);
  KRWipe(H2C.Enc);
  KRWipe(H2C.Mac);
end;

function TKRSecureHandshake.VerifyPeer(const AProof: TKRIdentityProof; AKind: TKRCertKind;
  const ALabel: string; const ATranscript: TBytes): TKRHandshakeStatus;
var
  C: TKRCertificate;
  Reason: TKRCloseReason;
  Detail: string;
begin
  if not KRVerifyCertificate(AProof.Certificate, FCred.CaPublicKey, AKind, KRNowUnix, FRevocation,
     C, Reason, Detail) then
    Exit(Fail(Reason, Detail));
  if not KREd25519Verify(C.PublicKey, KRConcat([KRBytesOf(ALabel), ATranscript]), AProof.Signature) then
    Exit(Fail(kcrAuthenticationFailed, 'invalid handshake signature'));
  FPeer := Default(TKRIdentity);
  FPeer.Id := C.SubjectId;
  FPeer.DisplayName := C.DisplayName;
  FPeer.IsDevice := C.Kind = kckDevice;
  FPeer.Role := C.Role;
  if FPeer.IsDevice then
    FPeer.MaxPermissions := []
  else
    FPeer.MaxPermissions := C.Permissions * KRRolePermissions(C.Role);
  FPeer.Verified := True;
  FPeer.CertSerial := C.Serial;
  FPeer.CertNotAfter := C.NotAfter;
  Result := khsContinue;
end;

procedure TKRSecureHandshake.Start;
var
  H: TKRClientHello;
begin
  if FRole <> khrClient then Exit;
  KRX25519NewKeyPair(FEphPriv, FEphPub);
  H := Default(TKRClientHello);
  H.VersionMin := KRProtocolVersion(KR_PROTOCOL_MAJOR, 0);
  H.VersionMax := KRProtocolVersion(KR_PROTOCOL_MAJOR, KR_PROTOCOL_MINOR);
  H.Suites := TBytes.Create(KR_SUITE_X25519_ED25519_AES256CTR_HMACSHA256);
  H.EphemeralKey := FEphPub;
  H.Nonce := KRSecureRandom(KR_NONCE_SIZE);
  H.Product := KR_PRODUCT_NAME + ' ' + KR_PRODUCT_VERSION;
  FHelloRaw := KREncodeClientHello(H);
  FSend(FHelloRaw);
  FHelloSentAt := GetTickCount64;
  FStep := 1;
end;

procedure TKRSecureHandshake.Tick(ANowMs: QWord);
begin
  // the first message may be lost (see TKRHandshake.Tick): resend it as is
  if (FRole = khrClient) and (FStep = 1) and (FHelloRetries < 5) and
     (ANowMs - FHelloSentAt >= 1000) then
  begin
    Inc(FHelloRetries);
    FHelloSentAt := ANowMs;
    FSend(FHelloRaw);
  end;
end;

function TKRSecureHandshake.Feed(const ARaw: TBytes): TKRHandshakeStatus;
var
  T: Byte;
  CH: TKRClientHello;
  HH: TKRHostHello;
  HA: TKRHostAuth;
  CA: TKRClientAuth;
  RJ: TKRReject;
  V: Word;
  I: Integer;
  Ok: Boolean;
  HostHelloRaw, Plain, Rec: TBytes;
begin
  Result := khsContinue;
  try
    if FRole = khrHost then
    begin
      case FStep of
        0: // ClientHello
          begin
            if not KRDecodeClientHello(ARaw, CH) then Exit(Fail(kcrProtocolError, 'invalid ClientHello'));
            FPeerProduct := CH.Product;
            Ok := False;
            for I := 0 to High(CH.Suites) do
              if CH.Suites[I] = KR_SUITE_X25519_ED25519_AES256CTR_HMACSHA256 then Ok := True;
            if not Ok then Exit(Fail(kcrSecurityError, 'the client does not offer suite 1'));
            if not KRNegotiateVersion(CH.VersionMin, CH.VersionMax,
               KRProtocolVersion(KR_PROTOCOL_MAJOR, 0),
               KRProtocolVersion(KR_PROTOCOL_MAJOR, KR_PROTOCOL_MINOR), V) then
              Exit(Fail(kcrIncompatibleVersion, 'no common protocol version'));
            FVersion := V;
            FHelloRaw := Copy(ARaw);
            KRX25519NewKeyPair(FEphPriv, FEphPub);
            FShared := KRX25519Shared(FEphPriv, CH.EphemeralKey);
            HH := Default(TKRHostHello);
            HH.Version := V;
            HH.Suite := KR_SUITE_X25519_ED25519_AES256CTR_HMACSHA256;
            HH.EphemeralKey := FEphPub;
            HH.Nonce := KRSecureRandom(KR_NONCE_SIZE);
            HH.Product := KR_PRODUCT_NAME + ' ' + KR_PRODUCT_VERSION;
            HostHelloRaw := KREncodeHostHello(HH);
            DeriveHandshakeKeys(HostHelloRaw);
            HA := Default(TKRHostAuth);
            HA.Proof.Certificate := FCred.Certificate;
            HA.Proof.Signature := KREd25519Sign(FCred.PrivateKey,
              KRConcat([KRBytesOf(HOST_LABEL), FT1]));
            Plain := KREncodeHostAuth(HA);
            FT2 := KRSha256(KRConcat([FT1, Plain]));
            FSend(HostHelloRaw);
            FSend(FHsProt.Seal(KR_CHANNEL_CONTROL, Plain));
            FStep := 1;
          end;
        1: // ClientAuth (a retransmitted ClientHello is ignored)
          begin
            if (Length(ARaw) = Length(FHelloRaw)) and
               (CompareByte(ARaw[0], FHelloRaw[0], Length(ARaw)) = 0) then
              Exit(khsContinue);
            if not FHsProt.Open(KR_CHANNEL_CONTROL, ARaw, Plain) then
              Exit(Fail(kcrSecurityError, 'invalid handshake record'));
            if not KRDecodeClientAuth(Plain, CA) then Exit(Fail(kcrProtocolError, 'invalid ClientAuth'));
            // the application keys are derived even if the operator is then
            // refused: the client has switched to them, and the Reject must
            // reach it encrypted and authenticated (true reason, unforgeable)
            DeriveApplicationKeys(Plain);
            Result := VerifyPeer(CA.Proof, kckOperator, CLIENT_LABEL, FT2);
            if Result = khsFailed then
            begin
              Wipe;
              Exit;
            end;
            FMode := CA.Mode;
            FRequested := CA.RequestedPermissions;
            FResumeToken := CA.ResumeToken;
            FAccessPassword := CA.AccessPassword;
            Wipe;
            FStep := 2;
            Result := khsDone;
          end;
      else
        Result := Fail(kcrProtocolError, 'unexpected handshake message');
      end;
    end
    else // client
    begin
      case FStep of
        1: // HostHello, or a clear Reject
          begin
            if not KRPeekMessageType(ARaw, T) then Exit(Fail(kcrProtocolError, 'malformed message'));
            if T = KR_MSG_REJECT then
            begin
              if KRDecodeReject(ARaw, RJ) then Exit(Fail(RJ.Reason, RJ.Detail));
              Exit(Fail(kcrProtocolError, 'invalid Reject'));
            end;
            if not KRDecodeHostHello(ARaw, HH) then Exit(Fail(kcrProtocolError, 'invalid HostHello'));
            FPeerProduct := HH.Product;
            if HH.Suite <> KR_SUITE_X25519_ED25519_AES256CTR_HMACSHA256 then
              Exit(Fail(kcrSecurityError, 'the host chose another cipher suite'));
            if (KRVersionMajor(HH.Version) <> KR_PROTOCOL_MAJOR) or
               (HH.Version > KRProtocolVersion(KR_PROTOCOL_MAJOR, KR_PROTOCOL_MINOR)) then
              Exit(Fail(kcrIncompatibleVersion, 'the host chose an unsupported version'));
            FVersion := HH.Version;
            FShared := KRX25519Shared(FEphPriv, HH.EphemeralKey);
            DeriveHandshakeKeys(ARaw);
            FStep := 2;
          end;
        2: // HostAuth
          begin
            if not FHsProt.Open(KR_CHANNEL_CONTROL, ARaw, Plain) then
              Exit(Fail(kcrSecurityError, 'invalid handshake record'));
            if not KRDecodeHostAuth(Plain, HA) then Exit(Fail(kcrProtocolError, 'invalid HostAuth'));
            Result := VerifyPeer(HA.Proof, kckDevice, HOST_LABEL, FT1);
            if Result = khsFailed then Exit;
            if FPeer.Id <> FExpectedPeerId then
              Exit(Fail(kcrAuthenticationFailed, Format(
                'the computer reached is %s, not %s', [FPeer.Id, FExpectedPeerId])));
            FT2 := KRSha256(KRConcat([FT1, Plain]));
            CA := Default(TKRClientAuth);
            CA.Proof.Certificate := FCred.Certificate;
            CA.Proof.Signature := KREd25519Sign(FCred.PrivateKey,
              KRConcat([KRBytesOf(CLIENT_LABEL), FT2]));
            CA.Mode := FMode;
            CA.RequestedPermissions := FRequested;
            CA.ResumeToken := FResumeToken;
            CA.AccessPassword := FAccessPassword;
            Plain := KREncodeClientAuth(CA);
            Rec := FHsProt.Seal(KR_CHANNEL_CONTROL, Plain);
            DeriveApplicationKeys(Plain);
            FSend(Rec);
            Wipe;
            FStep := 3;
            Result := khsDone;
          end;
      else
        Result := Fail(kcrProtocolError, 'unexpected handshake message');
      end;
    end;
  except
    on E: EKRCrypto do
      Result := Fail(kcrSecurityError, E.Message);
  end;
end;

{ TKRHostHandshakeSelector }

constructor TKRHostHandshakeSelector.Create(const ALocal: TKRIdentity; ASend: TKRRawSender;
  const ACredentials: TKRCredentials; ARevocation: TKRRevocationList; AAllowInsecure: Boolean);
begin
  inherited Create(khrHost, ALocal, ASend);
  FCred := ACredentials;
  FRevocation := ARevocation;
  FAllowInsecure := AAllowInsecure;
end;

destructor TKRHostHandshakeSelector.Destroy;
begin
  FInner.Free;
  inherited Destroy;
end;

procedure TKRHostHandshakeSelector.Start;
begin
end;

procedure TKRHostHandshakeSelector.CopyResults;
begin
  FPeer := FInner.Peer;
  FProtection := FInner.Protection;
  FVersion := FInner.Version;
  FPeerProduct := FInner.PeerProduct;
  FMode := FInner.Mode;
  FRequested := FInner.RequestedPermissions;
  FResumeToken := FInner.ResumeToken;
  FAccessPassword := FInner.AccessPassword;
  FFailReason := FInner.FailReason;
  FFailDetail := FInner.FailDetail;
end;

function TKRHostHandshakeSelector.Feed(const ARaw: TBytes): TKRHandshakeStatus;
var
  CH: TKRClientHello;
  I: Integer;
  Secure, Dev: Boolean;
begin
  if not Assigned(FInner) then
  begin
    if not KRDecodeClientHello(ARaw, CH) then Exit(Fail(kcrProtocolError, 'invalid ClientHello'));
    Secure := False;
    Dev := False;
    for I := 0 to High(CH.Suites) do
      case CH.Suites[I] of
        KR_SUITE_X25519_ED25519_AES256CTR_HMACSHA256: Secure := True;
        KR_SUITE_INSECURE_DEVELOPMENT: Dev := True;
      end;
    if Secure and KRCredentialsValid(FCred) then
      FInner := TKRSecureHandshake.Create(khrHost, FLocal, FSend, FCred, FRevocation)
    else if Dev and FAllowInsecure then
      FInner := TKRInsecureHandshake.Create(khrHost, FLocal, FSend, True)
    else if Secure then
      Exit(Fail(kcrSecurityError, 'this computer has no certificate: secure sessions unavailable'))
    else if Dev then
      Exit(Fail(kcrSecurityError, 'insecure development mode is disabled on this computer'))
    else
      Exit(Fail(kcrSecurityError, 'no common cipher suite'));
  end;
  Result := FInner.Feed(ARaw);
  CopyResults;
end;

procedure TKRHostHandshakeSelector.Tick(ANowMs: QWord);
begin
  if Assigned(FInner) then FInner.Tick(ANowMs);
end;

function TKRHostHandshakeSelector.IsSecure: Boolean;
begin
  Result := Assigned(FInner) and FInner.IsSecure;
end;

end.
