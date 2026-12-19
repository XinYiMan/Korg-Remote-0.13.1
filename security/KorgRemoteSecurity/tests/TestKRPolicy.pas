unit TestKRPolicy;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  KRTypes, KRCrypto, KRCertificates, KRKeyStore, KRPolicy, KRAuthority;

type
  TTestKRPolicy = class(TTestCase)
  private
    FCaPriv, FCaPub: TBytes;
    function Rule(const ADevice, ASubject: string; APerms: TKRPermissions; AFlags: Byte): TKRPolicyRule;
  protected
    procedure SetUp; override;
  published
    procedure TestEvaluate;
    procedure TestNoMatchDenies;
    procedure TestSequenceAndSignature;
  end;

  TTestKRAuthority = class(TTestCase)
  private
    FDir: string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestLifecycle;
  end;

implementation

procedure TTestKRPolicy.SetUp;
begin
  KREd25519NewKeyPair(FCaPriv, FCaPub);
end;

function TTestKRPolicy.Rule(const ADevice, ASubject: string; APerms: TKRPermissions;
  AFlags: Byte): TKRPolicyRule;
begin
  Result.Device := ADevice;
  Result.Subject := ASubject;
  Result.Permissions := APerms;
  Result.Flags := AFlags;
end;

procedure TTestKRPolicy.TestEvaluate;
var
  P: TKRPolicy;
  Rules: TKRPolicyRules;
  Perm: TKRPermissions;
  Reason: string;
begin
  SetLength(Rules, 3);
  Rules[0] := Rule('*', 'role:operator', [krpViewScreen, krpControlMouse], KR_RULE_ATTENDED);
  Rules[1] := Rule('KR-111-111-111', 'mario', [krpControlKeyboard], KR_RULE_ATTENDED or KR_RULE_UNATTENDED);
  Rules[2] := Rule('*', '*', [krpViewScreen], KR_RULE_ATTENDED);
  P := TKRPolicy.Create;
  try
    AssertTrue(Reason, P.Update(KRSignPolicy(1, KRNowUnix, Rules, FCaPriv), FCaPub, Reason));
    AssertTrue(P.Evaluate('KR-111-111-111', 'mario', krrOperator, ksmAttended, Perm));
    AssertTrue('rules are united', Perm = [krpViewScreen, krpControlMouse, krpControlKeyboard]);
    AssertTrue(P.Evaluate('KR-111-111-111', 'mario', krrOperator, ksmUnattended, Perm));
    AssertTrue('unattended only from rule 1', Perm = [krpControlKeyboard]);
    AssertFalse('nobody else unattended', P.Evaluate('KR-222-222-222', 'mario', krrOperator, ksmUnattended, Perm));
    AssertTrue(P.Evaluate('KR-222-222-222', 'anna', krrViewer, ksmAttended, Perm));
    AssertTrue('a viewer: only the catch-all rule', Perm = [krpViewScreen]);
  finally
    P.Free;
  end;
end;

procedure TTestKRPolicy.TestNoMatchDenies;
var
  P: TKRPolicy;
  Rules: TKRPolicyRules;
  Perm: TKRPermissions;
  Reason: string;
begin
  SetLength(Rules, 1);
  Rules[0] := Rule('KR-111-111-111', 'role:administrator', [krpViewScreen], KR_RULE_ATTENDED);
  P := TKRPolicy.Create;
  try
    AssertFalse(P.Loaded);
    P.Update(KRSignPolicy(1, KRNowUnix, Rules, FCaPriv), FCaPub, Reason);
    AssertTrue(P.Loaded);
    AssertFalse(P.Evaluate('KR-111-111-111', 'x', krrOperator, ksmAttended, Perm));
    AssertTrue(Perm = []);
  finally
    P.Free;
  end;
end;

procedure TTestKRPolicy.TestSequenceAndSignature;
var
  P: TKRPolicy;
  Rules: TKRPolicyRules;
  OtherPriv, OtherPub, Raw: TBytes;
  Reason: string;
begin
  KREd25519NewKeyPair(OtherPriv, OtherPub);
  SetLength(Rules, 1);
  Rules[0] := Rule('*', '*', [krpViewScreen], KR_RULE_ATTENDED);
  P := TKRPolicy.Create;
  try
    AssertTrue(P.Update(KRSignPolicy(5, KRNowUnix, Rules, FCaPriv), FCaPub, Reason));
    AssertFalse('older refused', P.Update(KRSignPolicy(4, KRNowUnix, Rules, FCaPriv), FCaPub, Reason));
    AssertFalse('other CA refused', P.Update(KRSignPolicy(9, KRNowUnix, Rules, OtherPriv), FCaPub, Reason));
    Raw := KRSignPolicy(6, KRNowUnix, Rules, FCaPriv);
    Raw[30] := Raw[30] xor 1;
    AssertFalse('tampered refused', P.Update(Raw, FCaPub, Reason));
    AssertEquals(5, Integer(P.Sequence));
  finally
    P.Free;
  end;
end;

procedure TTestKRAuthority.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'kr-ca-test-' + IntToStr(GetProcessID);
end;

procedure TTestKRAuthority.TearDown;

  procedure Del(const D: string);
  var
    SR: TSearchRec;
  begin
    if FindFirst(IncludeTrailingPathDelimiter(D) + '*', faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        if (SR.Attr and faDirectory) <> 0 then Del(IncludeTrailingPathDelimiter(D) + SR.Name)
        else DeleteFile(IncludeTrailingPathDelimiter(D) + SR.Name);
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
    RemoveDir(D);
  end;

begin
  Del(FDir);
end;

procedure TTestKRAuthority.TestLifecycle;
var
  A: TKRAuthority;
  DevPriv, DevPub, OpPriv, OpPub, Crl: TBytes;
  C1, C2: TKRCertificate;
  F: string;
  E: TKRIssuedEntries;
  L: TKRRevocationList;
  Reason: string;
  Rules: TKRPolicyRules;
  Raised: Boolean;
begin
  KREd25519NewKeyPair(DevPriv, DevPub);
  KREd25519NewKeyPair(OpPriv, OpPub);
  A := TKRAuthority.Create(FDir);
  try
    A.Init('password-della-ca');
    C1 := A.IssueDevice(DevPub, 'PC 1', 30, F);
    AssertTrue(FileExists(F));
    AssertEquals(KRDeviceIdFromPublicKey(DevPub), C1.SubjectId);
    C2 := A.IssueOperator(OpPub, 'anna', 'Anna', krrOperator, 30, F);
    AssertEquals(2, Integer(C2.Serial));
    Raised := False;
    try
      A.Init('password-della-ca');
    except
      on EKRCrypto do Raised := True;
    end;
    AssertTrue('no second CA in the same directory', Raised);
  finally
    A.Free;
  end;
  A := TKRAuthority.Create(FDir);
  try
    AssertFalse('wrong password', A.Unlock('sbagliata!!'));
    AssertTrue(A.Unlock('password-della-ca'));
    E := A.Issued;
    AssertEquals(2, Length(E));
    AssertEquals('anna', E[1].SubjectId);
    A.Revoke(2);
    Crl := A.MakeRevocationList(30);
    E := A.Issued;
    AssertTrue(E[1].Revoked and not E[0].Revoked);
    L := TKRRevocationList.Create;
    try
      AssertTrue(L.Update(Crl, A.PublicKey, Reason));
      AssertTrue(L.IsRevoked(2));
    finally
      L.Free;
    end;
    SetLength(Rules, 1);
    Rules[0].Device := '*';
    Rules[0].Subject := 'role:operator';
    Rules[0].Permissions := [krpViewScreen];
    Rules[0].Flags := KR_RULE_ATTENDED;
    A.SignPolicy(Rules);
    AssertEquals(1, Length(A.CurrentPolicyRules));
    AssertEquals('role:operator', A.CurrentPolicyRules[0].Subject);
  finally
    A.Free;
  end;
end;

initialization
  RegisterTest(TTestKRPolicy);
  RegisterTest(TTestKRAuthority);
end.
