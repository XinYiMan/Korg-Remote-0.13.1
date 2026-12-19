unit TestKRCertificates;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpcunit, testregistry, KRTypes, KRCrypto, KRCertificates, KRKeyStore;

type
  TTestKRCertificates = class(TTestCase)
  private
    FCaPriv, FCaPub, FDevPriv, FDevPub, FOpPriv, FOpPub: TBytes;
    FNow: Int64;
    function DeviceCert(ASerial: QWord; ANotBefore, ANotAfter: Int64): TKRCertificate;
    function OperatorCert(ASerial: QWord; ARole: TKRRole): TKRCertificate;
    function Verify(const ARaw: TBytes; AKind: TKRCertKind; ARev: TKRRevocationList;
      out AReason: TKRCloseReason): Boolean;
  protected
    procedure SetUp; override;
  published
    procedure TestRoundTrip;
    procedure TestDeviceIdDerivation;
    procedure TestValidCertificates;
    procedure TestWrongCa;
    procedure TestTamperedCertificate;
    procedure TestExpiryAndNotYetValid;
    procedure TestKindMismatch;
    procedure TestDeviceIdMustMatchKey;
    procedure TestRevocation;
    procedure TestRevocationListRules;
    procedure TestRegistrationProof;
    procedure TestKeyStore;
    procedure TestCredentials;
  end;

implementation

procedure TTestKRCertificates.SetUp;
begin
  KREd25519NewKeyPair(FCaPriv, FCaPub);
  KREd25519NewKeyPair(FDevPriv, FDevPub);
  KREd25519NewKeyPair(FOpPriv, FOpPub);
  FNow := KRNowUnix;
end;

function TTestKRCertificates.DeviceCert(ASerial: QWord; ANotBefore, ANotAfter: Int64): TKRCertificate;
begin
  Result := Default(TKRCertificate);
  Result.Kind := kckDevice;
  Result.Serial := ASerial;
  Result.SubjectId := KRDeviceIdFromPublicKey(FDevPub);
  Result.DisplayName := 'PC contabilità';
  Result.PublicKey := FDevPub;
  Result.Role := krrViewer;
  Result.NotBefore := ANotBefore;
  Result.NotAfter := ANotAfter;
  Result.IssuerKeyId := KRIssuerKeyId(FCaPub);
end;

function TTestKRCertificates.OperatorCert(ASerial: QWord; ARole: TKRRole): TKRCertificate;
begin
  Result := Default(TKRCertificate);
  Result.Kind := kckOperator;
  Result.Serial := ASerial;
  Result.SubjectId := 'mario.rossi';
  Result.DisplayName := 'Mario Rossi';
  Result.PublicKey := FOpPub;
  Result.Role := ARole;
  Result.Permissions := KRRolePermissions(ARole);
  Result.NotBefore := FNow - 60;
  Result.NotAfter := FNow + 86400;
  Result.IssuerKeyId := KRIssuerKeyId(FCaPub);
end;

function TTestKRCertificates.Verify(const ARaw: TBytes; AKind: TKRCertKind; ARev: TKRRevocationList;
  out AReason: TKRCloseReason): Boolean;
var
  C: TKRCertificate;
  D: string;
begin
  Result := KRVerifyCertificate(ARaw, FCaPub, AKind, FNow, ARev, C, AReason, D);
end;

procedure TTestKRCertificates.TestRoundTrip;
var
  Raw: TBytes;
  C: TKRCertificate;
begin
  Raw := KRSignCertificate(OperatorCert(42, krrOperator), FCaPriv);
  AssertTrue(KRDecodeCertificate(Raw, C));
  AssertEquals(42, Integer(C.Serial));
  AssertEquals('mario.rossi', C.SubjectId);
  AssertEquals('Mario Rossi', C.DisplayName);
  AssertTrue(C.Role = krrOperator);
  AssertTrue(C.Permissions = KRRolePermissions(krrOperator));
  AssertTrue(KRConstantTimeEqual(C.PublicKey, FOpPub));
  AssertFalse('truncated', KRDecodeCertificate(Copy(Raw, 0, Length(Raw) - 1), C));
  AssertFalse('trailing byte', KRDecodeCertificate(KRConcat([Raw, TBytes.Create(0)]), C));
end;

procedure TTestKRCertificates.TestDeviceIdDerivation;
begin
  AssertTrue(KRIsValidDeviceId(KRDeviceIdFromPublicKey(FDevPub)));
  AssertEquals('deterministic', KRDeviceIdFromPublicKey(FDevPub), KRDeviceIdFromPublicKey(Copy(FDevPub)));
  AssertFalse('different keys, different ids',
    KRDeviceIdFromPublicKey(FDevPub) = KRDeviceIdFromPublicKey(FOpPub));
end;

procedure TTestKRCertificates.TestValidCertificates;
var
  R: TKRCloseReason;
begin
  AssertTrue('device', Verify(KRSignCertificate(DeviceCert(1, FNow - 10, FNow + 100), FCaPriv),
    kckDevice, nil, R));
  AssertTrue('operator', Verify(KRSignCertificate(OperatorCert(2, krrOperator), FCaPriv),
    kckOperator, nil, R));
end;

procedure TTestKRCertificates.TestWrongCa;
var
  OtherPriv, OtherPub: TBytes;
  R: TKRCloseReason;
  C: TKRCertificate;
  Cert: TKRCertificate;
  D: string;
begin
  KREd25519NewKeyPair(OtherPriv, OtherPub);
  // signed by another CA that pretends to be ours (same issuer id)
  Cert := OperatorCert(3, krrAdministrator);
  AssertFalse('forged signature', Verify(KRSignCertificate(Cert, OtherPriv), kckOperator, nil, R));
  AssertTrue(R = kcrAuthenticationFailed);
  // a genuine certificate of another company
  Cert.IssuerKeyId := KRIssuerKeyId(OtherPub);
  AssertFalse('other authority', KRVerifyCertificate(KRSignCertificate(Cert, OtherPriv), FCaPub,
    kckOperator, FNow, nil, C, R, D));
  AssertEquals('certificate issued by another authority', D);
end;

procedure TTestKRCertificates.TestTamperedCertificate;
var
  Raw: TBytes;
  R: TKRCloseReason;
  I: Integer;
  Rejected: Integer;
begin
  Raw := KRSignCertificate(OperatorCert(4, krrViewer), FCaPriv);
  Rejected := 0;
  // flipping any single byte must invalidate the certificate
  for I := 0 to High(Raw) do
  begin
    Raw[I] := Raw[I] xor $01;
    if not Verify(Raw, kckOperator, nil, R) then Inc(Rejected);
    Raw[I] := Raw[I] xor $01;
  end;
  AssertEquals('every modified byte rejected', Length(Raw), Rejected);
end;

procedure TTestKRCertificates.TestExpiryAndNotYetValid;
var
  R: TKRCloseReason;
begin
  AssertFalse('expired', Verify(KRSignCertificate(DeviceCert(5, FNow - 7200, FNow - 3600), FCaPriv),
    kckDevice, nil, R));
  AssertTrue(R = kcrCertificateExpired);
  AssertFalse('not yet valid', Verify(KRSignCertificate(DeviceCert(6, FNow + 3600, FNow + 7200),
    FCaPriv), kckDevice, nil, R));
  AssertTrue(R = kcrCertificateExpired);
  AssertTrue('within the clock skew', Verify(KRSignCertificate(DeviceCert(7, FNow + 60, FNow + 7200),
    FCaPriv), kckDevice, nil, R));
end;

procedure TTestKRCertificates.TestKindMismatch;
var
  R: TKRCloseReason;
begin
  AssertFalse('operator used as device', Verify(KRSignCertificate(OperatorCert(8, krrOperator),
    FCaPriv), kckDevice, nil, R));
end;

procedure TTestKRCertificates.TestDeviceIdMustMatchKey;
var
  C: TKRCertificate;
  R: TKRCloseReason;
begin
  C := DeviceCert(9, FNow - 10, FNow + 100);
  C.SubjectId := 'KR-000-000-001'; // an id that is not derived from this key
  AssertFalse(Verify(KRSignCertificate(C, FCaPriv), kckDevice, nil, R));
end;

procedure TTestKRCertificates.TestRevocation;
var
  L: TKRRevocationList;
  Reason: string;
  R: TKRCloseReason;
  Raw: TBytes;
begin
  L := TKRRevocationList.Create;
  try
    Raw := KRSignCertificate(OperatorCert(10, krrOperator), FCaPriv);
    AssertTrue(Verify(Raw, kckOperator, L, R));
    AssertTrue(L.Update(KRSignRevocationList(1, FNow, FNow + 3600, [99, 10], FCaPriv), FCaPub, Reason));
    AssertTrue(L.IsRevoked(10));
    AssertFalse(Verify(Raw, kckOperator, L, R));
    AssertTrue(R = kcrCertificateRevoked);
  finally
    L.Free;
  end;
end;

procedure TTestKRCertificates.TestRevocationListRules;
var
  L: TKRRevocationList;
  Reason: string;
  OtherPriv, OtherPub, Raw: TBytes;
begin
  KREd25519NewKeyPair(OtherPriv, OtherPub);
  L := TKRRevocationList.Create;
  try
    AssertTrue(L.Update(KRSignRevocationList(5, FNow, FNow + 3600, [1, 2], FCaPriv), FCaPub, Reason));
    AssertFalse('older sequence refused',
      L.Update(KRSignRevocationList(4, FNow, FNow + 3600, [], FCaPriv), FCaPub, Reason));
    AssertFalse('same sequence refused',
      L.Update(KRSignRevocationList(5, FNow, FNow + 3600, [], FCaPriv), FCaPub, Reason));
    AssertFalse('other CA refused',
      L.Update(KRSignRevocationList(9, FNow, FNow + 3600, [], OtherPriv), FCaPub, Reason));
    Raw := KRSignRevocationList(6, FNow, FNow + 3600, [3], FCaPriv);
    Raw[20] := Raw[20] xor 1;
    AssertFalse('tampered list refused', L.Update(Raw, FCaPub, Reason));
    AssertTrue('list unchanged by the refusals', L.IsRevoked(2) and (L.Sequence = 5));
    AssertTrue(L.Update(KRSignRevocationList(6, FNow, FNow + 3600, [3], FCaPriv), FCaPub, Reason));
    AssertFalse('a newer list can un-revoke', L.IsRevoked(2));
    AssertTrue(L.IsRevoked(3));
  finally
    L.Free;
  end;
end;

procedure TTestKRCertificates.TestRegistrationProof;
var
  Cert, Proof: TBytes;
  Id, D: string;
  N: TKRNonceCache;
  NowMs: Int64;
  L: TKRRevocationList;
begin
  Cert := KRSignCertificate(DeviceCert(20, FNow - 10, FNow + 3600), FCaPriv);
  Id := KRDeviceIdFromPublicKey(FDevPub);
  NowMs := FNow * 1000;
  N := TKRNonceCache.Create;
  L := TKRRevocationList.Create;
  try
    Proof := KRMakeRegistrationProof(Cert, FDevPriv, Id, NowMs);
    AssertTrue(D, KRVerifyRegistrationProof(Proof, Id, FCaPub, NowMs, L, N, D));
    AssertFalse('replay refused', KRVerifyRegistrationProof(Proof, Id, FCaPub, NowMs, L, N, D));
    AssertEquals('replayed registration proof', D);
    Proof := KRMakeRegistrationProof(Cert, FDevPriv, Id, NowMs);
    AssertFalse('other id', KRVerifyRegistrationProof(Proof, 'KR-111-222-333', FCaPub, NowMs, L, N, D));
    Proof := KRMakeRegistrationProof(Cert, FDevPriv, Id, NowMs - 600 * 1000);
    AssertFalse('too old', KRVerifyRegistrationProof(Proof, Id, FCaPub, NowMs, L, N, D));
    Proof := KRMakeRegistrationProof(Cert, FOpPriv, Id, NowMs); // signed with a key that is not the device's
    AssertFalse('wrong key', KRVerifyRegistrationProof(Proof, Id, FCaPub, NowMs, L, N, D));
    L.Update(KRSignRevocationList(1, FNow, FNow + 60, [20], FCaPriv), FCaPub, D);
    Proof := KRMakeRegistrationProof(Cert, FDevPriv, Id, NowMs);
    AssertFalse('revoked device', KRVerifyRegistrationProof(Proof, Id, FCaPub, NowMs, L, N, D));
  finally
    L.Free;
    N.Free;
  end;
end;

procedure TTestKRCertificates.TestKeyStore;
var
  P: TKRKdfParams;
  Data, Out1: TBytes;
  Secret: TBytes;
begin
  P := KRDefaultKdfParams;
  P.MemoryKB := 1024; // fast for the test
  Secret := KRBytesOf('password è giusta');
  Data := KRProtectKey(FOpPriv, Secret, P);
  AssertTrue(KRUnprotectKey(Data, Secret, Out1));
  AssertTrue(KRConstantTimeEqual(Out1, FOpPriv));
  AssertFalse('wrong password', KRUnprotectKey(Data, KRBytesOf('password sbagliata'), Out1));
  Data[Length(Data) - 40] := Data[Length(Data) - 40] xor 1;
  AssertFalse('damaged file', KRUnprotectKey(Data, Secret, Out1));
  AssertFalse('garbage', KRUnprotectKey(KRSecureRandom(100), Secret, Out1));
end;

procedure TTestKRCertificates.TestCredentials;
var
  Cred: TKRCredentials;
  Raised: Boolean;
  Cert: TBytes;
begin
  Cert := KRSignCertificate(OperatorCert(30, krrOperator), FCaPriv);
  Cred := KRBuildCredentials(FCaPub, Cert, FOpPriv, kckOperator, FNow);
  AssertTrue(KRCredentialsValid(Cred));
  Raised := False;
  try
    KRBuildCredentials(FCaPub, Cert, FDevPriv, kckOperator, FNow); // key of somebody else
  except
    on EKRCrypto do Raised := True;
  end;
  AssertTrue('mismatching private key refused', Raised);
end;

initialization
  RegisterTest(TTestKRCertificates);
end.
