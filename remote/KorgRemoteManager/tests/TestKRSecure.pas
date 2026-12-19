unit TestKRSecure;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  KRTypes, KRProtocol, KRLink, KRHandshake, KRRecordLayer, KRSecureHandshake,
  KRCrypto, KRCertificates, KRKeyStore;

type
  TTestKRRecordLayer = class(TTestCase)
  private
    FA, FB: IKRRecordProtection; // A -> B and B -> A
  protected
    procedure SetUp; override;
  published
    procedure TestRoundTripBothDirections;
    procedure TestEveryTamperedByteRejected;
    procedure TestReplayAndReorderRejectedOnReliable;
    procedure TestUnreliableWindow;
    procedure TestChannelBinding;
    procedure TestWrongDirectionRejected;
  end;

  TTestKRSecureHandshake = class(TTestCase)
  private
    FCaPriv, FCaPub: TBytes;
    FToHost, FToClient: TList;
    FTamperToHost, FTamperToClient: Integer; // index of the message to corrupt (-1 = none)
    FSentToHost, FSentToClient: Integer;
    FRevocation: TKRRevocationList;
    function SendToHost(const ARaw: TBytes): Boolean;
    function SendToClient(const ARaw: TBytes): Boolean;
    function Pop(AList: TList; out ARaw: TBytes): Boolean;
    function Creds(AKind: TKRCertKind; const AId: string; ARole: TKRRole; ANotAfter: Int64;
      ASerial: QWord; const ACaPriv: TBytes): TKRCredentials;
    function DeviceCreds(ASerial: QWord): TKRCredentials;
    function OperatorCreds(ARole: TKRRole; ASerial: QWord): TKRCredentials;
    function Ident(const C: TKRCredentials): TKRIdentity;
    procedure Run(const AClientCred, AHostCred: TKRCredentials; const AExpected: string;
      AHostAllowsDev: Boolean; out ACl, AHo: TKRHandshake; out ACs, AHs: TKRHandshakeStatus;
      AClientInsecure: Boolean = False);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestSuccessAndSharedKeys;
    procedure TestOperatorPermissionsFromCertificate;
    procedure TestForeignCaRejectedByHost;
    procedure TestForeignCaRejectedByClient;
    procedure TestExpiredOperator;
    procedure TestRevokedOperator;
    procedure TestHostIsNotTheTypedId;
    procedure TestTamperedHostHello;
    procedure TestTamperedClientAuth;
    procedure TestSelectorRefusesDevWhenDisabled;
    procedure TestSelectorDevWhenAllowedAndNoCredentials;
    procedure TestHostWithoutCredentialsRefusesSecure;
  end;

implementation

type
  PBox = ^TBox;
  TBox = record
    B: TBytes;
  end;

function Keys(ASeed: Byte): TKRDirectionKeys;
begin
  Result.Enc := nil;
  Result.Mac := nil;
  SetLength(Result.Enc, 32);
  SetLength(Result.Mac, 32);
  FillChar(Result.Enc[0], 32, ASeed);
  FillChar(Result.Mac[0], 32, ASeed + 1);
end;

{ ---------------- record layer ---------------- }

procedure TTestKRRecordLayer.SetUp;
begin
  FA := TKRSecureProtection.Create(Keys(1), Keys(5), 'A');
  FB := TKRSecureProtection.Create(Keys(5), Keys(1), 'B');
end;

procedure TTestKRRecordLayer.TestRoundTripBothDirections;
var
  P, R: TBytes;
  I: Integer;
begin
  for I := 1 to 20 do
  begin
    R := FA.Seal(KR_CHANNEL_CONTROL, KRBytesOf('message ' + IntToStr(I)));
    AssertEquals(Length('message ' + IntToStr(I)) + KR_RECORD_OVERHEAD, Length(R));
    AssertTrue(FB.Open(KR_CHANNEL_CONTROL, R, P));
    AssertEquals('message ' + IntToStr(I), TEncoding.ASCII.GetString(P));
  end;
  R := FB.Seal(KR_CHANNEL_SCREEN, KRSecureRandom(5000));
  AssertTrue(FA.Open(KR_CHANNEL_SCREEN, R, P));
  AssertEquals(5000, Length(P));
  AssertTrue(FA.IsSecure);
  AssertEquals(KR_RECORD_OVERHEAD, FA.Overhead);
end;

procedure TTestKRRecordLayer.TestEveryTamperedByteRejected;
var
  R, P: TBytes;
  I, Rejected: Integer;
  Fresh: IKRRecordProtection;
begin
  R := FA.Seal(KR_CHANNEL_INPUT, KRBytesOf('press key A'));
  Rejected := 0;
  for I := 0 to High(R) do
  begin
    Fresh := TKRSecureProtection.Create(Keys(5), Keys(1), 'B'); // expects seq 0
    R[I] := R[I] xor $40;
    if not Fresh.Open(KR_CHANNEL_INPUT, R, P) then Inc(Rejected);
    R[I] := R[I] xor $40;
  end;
  AssertEquals('every modified byte rejected', Length(R), Rejected);
  AssertFalse('truncated', FB.Open(KR_CHANNEL_INPUT, Copy(R, 0, Length(R) - 1), P));
  AssertFalse('too short', FB.Open(KR_CHANNEL_INPUT, Copy(R, 0, 39), P));
  AssertTrue('the original still opens', FB.Open(KR_CHANNEL_INPUT, R, P));
end;

procedure TTestKRRecordLayer.TestReplayAndReorderRejectedOnReliable;
var
  R0, R1, R2, P: TBytes;
begin
  R0 := FA.Seal(KR_CHANNEL_INPUT, KRBytesOf('0'));
  R1 := FA.Seal(KR_CHANNEL_INPUT, KRBytesOf('1'));
  R2 := FA.Seal(KR_CHANNEL_INPUT, KRBytesOf('2'));
  AssertFalse('out of order', FB.Open(KR_CHANNEL_INPUT, R1, P));
  AssertTrue(FB.Open(KR_CHANNEL_INPUT, R0, P));
  AssertFalse('replay', FB.Open(KR_CHANNEL_INPUT, R0, P));
  AssertTrue(FB.Open(KR_CHANNEL_INPUT, R1, P));
  AssertTrue(FB.Open(KR_CHANNEL_INPUT, R2, P));
  AssertFalse('replay of an older one', FB.Open(KR_CHANNEL_INPUT, R1, P));
end;

procedure TTestKRRecordLayer.TestUnreliableWindow;
var
  R: array[0..79] of TBytes;
  P: TBytes;
  I: Integer;
begin
  for I := 0 to High(R) do
    R[I] := FA.Seal(KR_CHANNEL_TELEMETRY, KRBytesOf(IntToStr(I)));
  AssertTrue(FB.Open(KR_CHANNEL_TELEMETRY, R[5], P));
  AssertTrue('older but inside the window', FB.Open(KR_CHANNEL_TELEMETRY, R[2], P));
  AssertFalse('duplicate', FB.Open(KR_CHANNEL_TELEMETRY, R[2], P));
  AssertTrue('a loss is fine', FB.Open(KR_CHANNEL_TELEMETRY, R[79], P));
  AssertFalse('older than the window', FB.Open(KR_CHANNEL_TELEMETRY, R[10], P));
  AssertTrue('inside the window', FB.Open(KR_CHANNEL_TELEMETRY, R[20], P));
  AssertFalse('duplicate of the newest', FB.Open(KR_CHANNEL_TELEMETRY, R[79], P));
end;

procedure TTestKRRecordLayer.TestChannelBinding;
var
  R, P: TBytes;
begin
  R := FA.Seal(KR_CHANNEL_INPUT, KRBytesOf('x'));
  AssertFalse('a record of channel 3 replayed on channel 0', FB.Open(KR_CHANNEL_CONTROL, R, P));
end;

procedure TTestKRRecordLayer.TestWrongDirectionRejected;
var
  R, P: TBytes;
begin
  R := FA.Seal(KR_CHANNEL_CONTROL, KRBytesOf('x'));
  AssertFalse('reflected to its sender', FA.Open(KR_CHANNEL_CONTROL, R, P));
end;

{ ---------------- handshake ---------------- }

procedure TTestKRSecureHandshake.SetUp;
begin
  KREd25519NewKeyPair(FCaPriv, FCaPub);
  FToHost := TList.Create;
  FToClient := TList.Create;
  FRevocation := TKRRevocationList.Create;
  FTamperToHost := -1;
  FTamperToClient := -1;
end;

procedure TTestKRSecureHandshake.TearDown;
var
  B: TBytes;
begin
  while Pop(FToHost, B) do ;
  while Pop(FToClient, B) do ;
  FToHost.Free;
  FToClient.Free;
  FRevocation.Free;
end;

function TTestKRSecureHandshake.SendToHost(const ARaw: TBytes): Boolean;
var
  P: PBox;
begin
  New(P);
  P^.B := Copy(ARaw);
  if FSentToHost = FTamperToHost then P^.B[Length(P^.B) div 2] := P^.B[Length(P^.B) div 2] xor 1;
  Inc(FSentToHost);
  FToHost.Add(P);
  Result := True;
end;

function TTestKRSecureHandshake.SendToClient(const ARaw: TBytes): Boolean;
var
  P: PBox;
begin
  New(P);
  P^.B := Copy(ARaw);
  if FSentToClient = FTamperToClient then P^.B[Length(P^.B) - 40] := P^.B[Length(P^.B) - 40] xor 1;
  Inc(FSentToClient);
  FToClient.Add(P);
  Result := True;
end;

function TTestKRSecureHandshake.Pop(AList: TList; out ARaw: TBytes): Boolean;
var
  P: PBox;
begin
  Result := AList.Count > 0;
  ARaw := nil;
  if not Result then Exit;
  P := PBox(AList[0]);
  AList.Delete(0);
  ARaw := P^.B;
  Dispose(P);
end;

function TTestKRSecureHandshake.Creds(AKind: TKRCertKind; const AId: string; ARole: TKRRole;
  ANotAfter: Int64; ASerial: QWord; const ACaPriv: TBytes): TKRCredentials;
var
  C: TKRCertificate;
  Priv, Pub: TBytes;
begin
  KREd25519NewKeyPair(Priv, Pub);
  C := Default(TKRCertificate);
  C.Kind := AKind;
  C.Serial := ASerial;
  if AKind = kckDevice then C.SubjectId := KRDeviceIdFromPublicKey(Pub) else C.SubjectId := AId;
  C.DisplayName := 'Name ' + C.SubjectId;
  C.PublicKey := Pub;
  C.Role := ARole;
  C.Permissions := KRRolePermissions(ARole);
  C.NotBefore := ANotAfter - 30 * 86400; // always before NotAfter (an expired one too)
  if C.NotBefore > KRNowUnix - 3600 then C.NotBefore := KRNowUnix - 3600;
  C.NotAfter := ANotAfter;
  C.IssuerKeyId := KRIssuerKeyId(KREd25519PublicFromPrivate(ACaPriv));
  // built directly (no validity check), so that expired / foreign
  // credentials can be tested on the other side
  Result := Default(TKRCredentials);
  Result.CaPublicKey := FCaPub;
  Result.Certificate := KRSignCertificate(C, ACaPriv);
  KRDecodeCertificate(Result.Certificate, Result.Cert);
  Result.PrivateKey := Priv;
end;

function TTestKRSecureHandshake.DeviceCreds(ASerial: QWord): TKRCredentials;
begin
  Result := Creds(kckDevice, '', krrViewer, KRNowUnix + 86400, ASerial, FCaPriv);
end;

function TTestKRSecureHandshake.OperatorCreds(ARole: TKRRole; ASerial: QWord): TKRCredentials;
begin
  Result := Creds(kckOperator, 'op' + IntToStr(ASerial), ARole, KRNowUnix + 86400, ASerial, FCaPriv);
end;

function TTestKRSecureHandshake.Ident(const C: TKRCredentials): TKRIdentity;
begin
  Result := Default(TKRIdentity);
  Result.Id := C.Cert.SubjectId;
  Result.DisplayName := C.Cert.DisplayName;
  Result.IsDevice := C.Cert.Kind = kckDevice;
end;

procedure TTestKRSecureHandshake.Run(const AClientCred, AHostCred: TKRCredentials;
  const AExpected: string; AHostAllowsDev: Boolean; out ACl, AHo: TKRHandshake;
  out ACs, AHs: TKRHandshakeStatus; AClientInsecure: Boolean);
var
  B: TBytes;
  Progress: Boolean;
begin
  if AClientInsecure then
    ACl := TKRInsecureHandshake.Create(khrClient, Ident(AClientCred), @SendToHost, True)
  else
    ACl := TKRSecureHandshake.Create(khrClient, Ident(AClientCred), @SendToHost, AClientCred, FRevocation);
  AHo := TKRHostHandshakeSelector.Create(Ident(AHostCred), @SendToClient, AHostCred, FRevocation,
    AHostAllowsDev);
  ACl.ExpectedPeerId := AExpected;
  ACl.Mode := ksmUnattended;
  ACl.RequestedPermissions := [krpViewScreen, krpControlMouse, krpControlKeyboard];
  ACl.Start;
  ACs := khsContinue;
  AHs := khsContinue;
  repeat
    Progress := False;
    while (AHs = khsContinue) and Pop(FToHost, B) do
    begin
      AHs := AHo.Feed(B);
      Progress := True;
    end;
    while (ACs = khsContinue) and Pop(FToClient, B) do
    begin
      ACs := ACl.Feed(B);
      Progress := True;
    end;
  until not Progress;
end;

procedure TTestKRSecureHandshake.TestSuccessAndSharedKeys;
var
  Dev, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
  R, P: TBytes;
begin
  Dev := DeviceCreds(1);
  Op := OperatorCreds(krrOperator, 2);
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs);
  try
    AssertTrue('client done: ' + Cl.FailDetail, Cs = khsDone);
    AssertTrue('host done: ' + Ho.FailDetail, Hs = khsDone);
    AssertTrue(Cl.IsSecure and Ho.IsSecure);
    AssertTrue('host verified by the client', Cl.Peer.Verified and Cl.Peer.IsDevice);
    AssertEquals(Dev.Cert.SubjectId, Cl.Peer.Id);
    AssertTrue('operator verified by the host', Ho.Peer.Verified and not Ho.Peer.IsDevice);
    AssertEquals('op2', Ho.Peer.Id);
    AssertEquals(2, Integer(Ho.Peer.CertSerial));
    AssertTrue(Ho.Mode = ksmUnattended);
    // both sides derived the same application keys, in opposite directions
    R := Cl.Protection.Seal(KR_CHANNEL_CONTROL, KRBytesOf('hello host'));
    AssertTrue(Ho.Protection.Open(KR_CHANNEL_CONTROL, R, P));
    AssertEquals('hello host', TEncoding.ASCII.GetString(P));
    R := Ho.Protection.Seal(KR_CHANNEL_SCREEN, KRBytesOf('frame'));
    AssertTrue(Cl.Protection.Open(KR_CHANNEL_SCREEN, R, P));
    AssertTrue(Cl.Protection.IsSecure);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestOperatorPermissionsFromCertificate;
var
  Dev, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  Dev := DeviceCreds(3);
  Op := OperatorCreds(krrViewer, 4);
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs);
  try
    AssertTrue(Hs = khsDone);
    AssertTrue('a viewer may only view', Ho.Peer.MaxPermissions = [krpViewScreen]);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestForeignCaRejectedByHost;
var
  Dev, Op: TKRCredentials;
  OtherPriv, OtherPub: TBytes;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  KREd25519NewKeyPair(OtherPriv, OtherPub);
  Dev := DeviceCreds(5);
  Op := Creds(kckOperator, 'intruder', krrAdministrator, KRNowUnix + 86400, 6, OtherPriv);
  Op.CaPublicKey := FCaPub; // it trusts our CA to verify the host, but its own cert is foreign
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs);
  try
    AssertTrue(Hs = khsFailed);
    AssertTrue(Ho.FailReason = kcrAuthenticationFailed);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestForeignCaRejectedByClient;
var
  Dev, Op: TKRCredentials;
  OtherPriv, OtherPub: TBytes;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  KREd25519NewKeyPair(OtherPriv, OtherPub);
  Dev := Creds(kckDevice, '', krrViewer, KRNowUnix + 86400, 7, OtherPriv);
  Dev.CaPublicKey := OtherPub;
  Op := OperatorCreds(krrOperator, 8);
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs);
  try
    AssertTrue(Cs = khsFailed);
    AssertTrue(Cl.FailReason = kcrAuthenticationFailed);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestExpiredOperator;
var
  Dev, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  Dev := DeviceCreds(9);
  Op := Creds(kckOperator, 'old', krrOperator, KRNowUnix - 3600, 10, FCaPriv);
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs);
  try
    AssertTrue(Hs = khsFailed);
    AssertTrue(Ho.FailReason = kcrCertificateExpired);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestRevokedOperator;
var
  Dev, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
  Reason: string;
begin
  Dev := DeviceCreds(11);
  Op := OperatorCreds(krrOperator, 12);
  AssertTrue(FRevocation.Update(KRSignRevocationList(1, KRNowUnix, KRNowUnix + 60, [12], FCaPriv),
    FCaPub, Reason));
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs);
  try
    AssertTrue(Hs = khsFailed);
    AssertTrue(Ho.FailReason = kcrCertificateRevoked);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestHostIsNotTheTypedId;
var
  Dev, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  Dev := DeviceCreds(13);   // a genuine computer of the company ...
  Op := OperatorCreds(krrOperator, 14);
  Run(Op, Dev, 'KR-000-000-001', False, Cl, Ho, Cs, Hs); // ... but not the one typed
  try
    AssertTrue(Cs = khsFailed);
    AssertTrue(Cl.FailReason = kcrAuthenticationFailed);
    AssertTrue(Pos('not KR-000-000-001', Cl.FailDetail) > 0);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestTamperedHostHello;
var
  Dev, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  Dev := DeviceCreds(15);
  Op := OperatorCreds(krrOperator, 16);
  FTamperToClient := 0; // the HostHello (an attacker changes the ephemeral key / nonce)
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs);
  try
    AssertTrue('client refuses', Cs = khsFailed);
    AssertFalse('host never completes', Hs = khsDone);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestTamperedClientAuth;
var
  Dev, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  Dev := DeviceCreds(17);
  Op := OperatorCreds(krrOperator, 18);
  FTamperToHost := 1; // ClientAuth (index 0 is ClientHello)
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs);
  try
    AssertTrue(Hs = khsFailed);
    AssertTrue(Ho.FailReason = kcrSecurityError);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestSelectorRefusesDevWhenDisabled;
var
  Dev, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  Dev := DeviceCreds(19);
  Op := OperatorCreds(krrOperator, 20);
  Run(Op, Dev, Dev.Cert.SubjectId, False, Cl, Ho, Cs, Hs, True); // client offers only suite 0
  try
    AssertTrue(Hs = khsFailed);
    AssertTrue(Ho.FailReason = kcrSecurityError);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestSelectorDevWhenAllowedAndNoCredentials;
var
  NoCred, NoCredOp: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  NoCred := Default(TKRCredentials);
  NoCred.Cert.SubjectId := 'dev-host';
  NoCred.Cert.Kind := kckDevice;
  NoCredOp := Default(TKRCredentials);
  NoCredOp.Cert.SubjectId := 'dev-operator';
  NoCredOp.Cert.Kind := kckOperator;
  Run(NoCredOp, NoCred, 'dev-host', True, Cl, Ho, Cs, Hs, True);
  try
    AssertTrue('development handshake completes', (Hs = khsDone) and (Cs = khsDone));
    AssertFalse('and is reported as insecure', Ho.IsSecure or Ho.Protection.IsSecure);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

procedure TTestKRSecureHandshake.TestHostWithoutCredentialsRefusesSecure;
var
  NoCred, Op: TKRCredentials;
  Cl, Ho: TKRHandshake;
  Cs, Hs: TKRHandshakeStatus;
begin
  NoCred := Default(TKRCredentials);
  Op := OperatorCreds(krrOperator, 21);
  Run(Op, NoCred, 'x', True, Cl, Ho, Cs, Hs);
  try
    AssertTrue(Hs = khsFailed);
    AssertTrue(Ho.FailReason = kcrSecurityError);
  finally
    Cl.Free;
    Ho.Free;
  end;
end;

initialization
  RegisterTest(TTestKRRecordLayer);
  RegisterTest(TTestKRSecureHandshake);
end.
