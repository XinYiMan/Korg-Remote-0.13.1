unit TestKRProvisioning;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  KRTypes, KRCrypto, KRCertificates, KRKeyStore, KRAuthority, KRProvisioning;

type
  TTestKRProvisioning = class(TTestCase)
  private
    FDir: string;
    FCa: TKRAuthority;
    function NewRequest(AKind: TKRCertKind; out APriv: TBytes): TKREnrollRequest;
    function Policy(AAutoDev, AAutoOp: Boolean): TKREnrollPolicy;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestRequestSignature;
    procedure TestTextRoundTrip;
    procedure TestAutoDevice;
    procedure TestManualOperator;
    procedure TestRejectAndDisabled;
    procedure TestRenewRevoked;
    procedure TestFingerprintAndIds;
    procedure TestCaLock;
  end;

implementation

procedure DelTree(const D: string);
var
  SR: TSearchRec;
begin
  if FindFirst(IncludeTrailingPathDelimiter(D) + '*', faAnyFile or faDirectory, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then DelTree(IncludeTrailingPathDelimiter(D) + SR.Name)
      else DeleteFile(IncludeTrailingPathDelimiter(D) + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  RemoveDir(D);
end;

procedure TTestKRProvisioning.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'kr-prov-test-' + IntToStr(GetProcessID);
  DelTree(FDir);
  FCa := TKRAuthority.Create(FDir + PathDelim + 'ca');
  FCa.Init('password-della-ca');
end;

procedure TTestKRProvisioning.TearDown;
begin
  FCa.Free;
  DelTree(FDir);
end;

function TTestKRProvisioning.NewRequest(AKind: TKRCertKind; out APriv: TBytes): TKREnrollRequest;
var
  Pub: TBytes;
begin
  KREd25519NewKeyPair(APriv, Pub);
  Result := Default(TKREnrollRequest);
  Result.Kind := AKind;
  Result.Name := 'PC Contabilità';
  Result.Computer := 'PC-CONTAB';
  Result.UserName := 'mrossi';
  if AKind = kckOperator then
  begin
    Result.Name := 'Mario Rossi';
    Result.RequestedId := 'Mario Rossi';
  end;
  KRSignEnrollRequest(Result, APriv);
end;

function TTestKRProvisioning.Policy(AAutoDev, AAutoOp: Boolean): TKREnrollPolicy;
begin
  Result := Default(TKREnrollPolicy);
  Result.AcceptDevices := True;
  Result.AcceptOperators := True;
  Result.AutoApproveDevices := AAutoDev;
  Result.AutoApproveOperators := AAutoOp;
  Result.DeviceDays := 365;
  Result.OperatorDays := 90;
  Result.OperatorRole := krrOperator;
end;

procedure TTestKRProvisioning.TestRequestSignature;
var
  R: TKREnrollRequest;
  Priv: TBytes;
  Why: string;
begin
  R := NewRequest(kckDevice, Priv);
  AssertTrue('valid request', KRVerifyEnrollRequest(R, KRNowUnix, Why));
  R.Name := 'altro nome';
  AssertFalse('changed name breaks the signature', KRVerifyEnrollRequest(R, KRNowUnix, Why));
  R := NewRequest(kckDevice, Priv);
  AssertFalse('time too far', KRVerifyEnrollRequest(R, KRNowUnix + 3 * 86400, Why));
  R := NewRequest(kckOperator, Priv);
  AssertEquals('operator id sanitised', 'mario.rossi', R.RequestedId);
  AssertTrue('operator request valid', KRVerifyEnrollRequest(R, KRNowUnix, Why));
end;

procedure TTestKRProvisioning.TestTextRoundTrip;
var
  R, R2: TKREnrollRequest;
  Priv: TBytes;
  Why: string;
  A, A2: TKREnrollAnswer;
begin
  R := NewRequest(kckOperator, Priv);
  AssertTrue('parse', KREnrollRequestFromText(KREnrollRequestToText(R), R2, Why));
  AssertTrue('same kind', R2.Kind = kckOperator);
  AssertEquals('UTF-8 name kept', R.Name, R2.Name);
  AssertTrue('still verifies after the round trip', KRVerifyEnrollRequest(R2, KRNowUnix, Why));
  AssertFalse('garbage refused', KREnrollRequestFromText('Kind=boh', R2, Why));
  A := Default(TKREnrollAnswer);
  A.Status := kesIssued;
  A.Certificate := KRBytesOf('xyz');
  A.Message := 'ok' + LineEnding + 'injected=1';
  A2 := KREnrollAnswerFromText(KREnrollAnswerToText(A));
  AssertTrue('answer status', A2.Status = kesIssued);
  AssertEquals('answer certificate', KRToHex(A.Certificate), KRToHex(A2.Certificate));
  AssertEquals('message on one line', 'okinjected=1', A2.Message);
end;

procedure TTestKRProvisioning.TestAutoDevice;
var
  S: TKREnrollStore;
  R: TKREnrollRequest;
  Priv: TBytes;
  A, A2: TKREnrollAnswer;
  Cred: TKRCredentials;
begin
  S := TKREnrollStore.Create(FDir + PathDelim + 'enroll');
  try
    R := NewRequest(kckDevice, Priv);
    A := S.Process(R, Policy(True, False), FCa, FCa.PublicKey, nil);
    AssertTrue('issued at once', A.Status = kesIssued);
    Cred := KRBuildCredentials(FCa.PublicKey, A.Certificate, Priv, kckDevice, KRNowUnix);
    AssertEquals('device id from the key', KRDeviceIdFromPublicKey(R.PublicKey), Cred.Cert.SubjectId);
    AssertEquals('name of the computer', 'PC Contabilità', Cred.Cert.DisplayName);
    A2 := S.Process(R, Policy(True, False), FCa, FCa.PublicKey, nil);
    AssertTrue('asking again: same certificate', (A2.Status = kesIssued) and
      (KRToHex(A2.Certificate) = KRToHex(A.Certificate)));
    AssertEquals('one certificate issued', 1, Length(FCa.Issued));
    FCa.Lock;
    R := NewRequest(kckDevice, Priv);
    A := S.Process(R, Policy(True, False), FCa, FCa.PublicKey, nil);
    AssertTrue('CA locked (no password): pending', A.Status = kesPending);
  finally
    S.Free;
  end;
end;

procedure TTestKRProvisioning.TestManualOperator;
var
  S: TKREnrollStore;
  R: TKREnrollRequest;
  Priv: TBytes;
  A: TKREnrollAnswer;
  P: TKREnrollRequests;
  C: TKRCertificate;
  Cred: TKRCredentials;
begin
  S := TKREnrollStore.Create(FDir + PathDelim + 'enroll');
  try
    R := NewRequest(kckOperator, Priv);
    R.PeerIP := '10.0.0.7';
    A := S.Process(R, Policy(True, False), FCa, FCa.PublicKey, nil);
    AssertTrue('operator waits for the administrator', A.Status = kesPending);
    P := S.Pending;
    AssertEquals('one pending request', 1, Length(P));
    AssertEquals('requester address kept', '10.0.0.7', P[0].PeerIP);
    AssertTrue('pending again when polling', S.Process(R, Policy(True, False), FCa, FCa.PublicKey, nil).Status = kesPending);
    AssertEquals('still one', 1, S.PendingCount);
    C := S.Approve(KREnrollRequestId(R.PublicKey), FCa, 'm.rossi', 'Mario Rossi (IT)', krrAdministrator, 30);
    AssertEquals('id chosen by the administrator', 'm.rossi', C.SubjectId);
    AssertEquals('no pending', 0, S.PendingCount);
    A := S.Process(R, Policy(True, False), FCa, FCa.PublicKey, nil);
    AssertTrue('issued on the next poll', A.Status = kesIssued);
    Cred := KRBuildCredentials(FCa.PublicKey, A.Certificate, Priv, kckOperator, KRNowUnix);
    AssertTrue('role', Cred.Cert.Role = krrAdministrator);
  finally
    S.Free;
  end;
end;

procedure TTestKRProvisioning.TestRejectAndDisabled;
var
  S: TKREnrollStore;
  R: TKREnrollRequest;
  Priv: TBytes;
  Pol: TKREnrollPolicy;
begin
  S := TKREnrollStore.Create(FDir + PathDelim + 'enroll');
  try
    R := NewRequest(kckOperator, Priv);
    S.Process(R, Policy(False, False), FCa, FCa.PublicKey, nil);
    S.Reject(KREnrollRequestId(R.PublicKey), 'non autorizzato');
    AssertTrue('rejected', S.Process(R, Policy(False, False), FCa, FCa.PublicKey, nil).Status = kesRejected);
    S.ClearRejection(KREnrollRequestId(R.PublicKey));
    AssertTrue('after clearing: pending again', S.Process(R, Policy(False, False), FCa, FCa.PublicKey, nil).Status = kesPending);
    Pol := Policy(True, True);
    Pol.AcceptOperators := False;
    AssertTrue('operators disabled', S.Process(R, Pol, FCa, FCa.PublicKey, nil).Status = kesDisabled);
    try
      S.Approve('../../etc/passwd', FCa, 'x', 'x', krrOperator, 1);
      Fail('bad request id accepted');
    except
      on E: EKRCrypto do ;
    end;
  finally
    S.Free;
  end;
end;

procedure TTestKRProvisioning.TestRenewRevoked;
var
  S: TKREnrollStore;
  R: TKREnrollRequest;
  Priv: TBytes;
  A, A2: TKREnrollAnswer;
  Crl: TKRRevocationList;
  C: TKRCertificate;
  Why: string;
begin
  S := TKREnrollStore.Create(FDir + PathDelim + 'enroll');
  Crl := TKRRevocationList.Create;
  try
    R := NewRequest(kckDevice, Priv);
    A := S.Process(R, Policy(True, False), FCa, FCa.PublicKey, Crl);
    AssertTrue('issued', A.Status = kesIssued);
    KRDecodeCertificate(A.Certificate, C);
    FCa.Revoke(C.Serial);
    AssertTrue('list updated', Crl.Update(FCa.MakeRevocationList(30), FCa.PublicKey, Why));
    A2 := S.Process(R, Policy(True, False), FCa, FCa.PublicKey, Crl);
    AssertTrue('revoked: a new certificate', (A2.Status = kesIssued) and
      (KRToHex(A2.Certificate) <> KRToHex(A.Certificate)));
    A2 := S.Process(R, Policy(False, False), FCa, FCa.PublicKey, Crl);
    AssertTrue('the new one is kept', A2.Status = kesIssued);
  finally
    Crl.Free;
    S.Free;
  end;
end;

procedure TTestKRProvisioning.TestFingerprintAndIds;
var
  F: string;
begin
  F := KRCaFingerprint(FCa.PublicKey);
  AssertEquals('format', 24, Length(F));
  AssertTrue('compare ignoring separators and case', KRSameFingerprint(F, LowerCase(StringReplace(F, '-', ' ', [rfReplaceAll]))));
  AssertFalse('empty never matches', KRSameFingerprint('', ''));
  AssertEquals('request id: 32 hex', 32, Length(KREnrollRequestId(FCa.PublicKey)));
  AssertEquals('operator id', 'luca.bianchi', KRSanitizeOperatorId('Luca Bianchi'));
  AssertEquals('clean text', 'ab', KRCleanText(#9'a'#10'b ', 10));
  AssertEquals('UTF-8 boundary', 'abc', KRCleanText('abcà', 4));
end;

procedure TTestKRProvisioning.TestCaLock;
begin
  AssertTrue('first lock', KRCaLock(FCa.Directory, 100));
  AssertFalse('second lock waits and fails', KRCaLock(FCa.Directory, 200));
  KRCaUnlock(FCa.Directory);
  AssertTrue('after unlock', KRCaLock(FCa.Directory, 100));
  KRCaUnlock(FCa.Directory);
end;

initialization
  RegisterTest(TTestKRProvisioning);
end.
