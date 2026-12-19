{ KorgRemoteSecurity - access policy of the company, signed by the CA
  (docs/SECURITY.md §5, docs/ARCHITECTURE.md §7.3).

  "KRP1" u8 version(1) u64 sequence u64 issuedAt bytes issuerKeyId(8)
  u32 count  count * { str device  str subject  u32 permissions  u8 flags }
  bytes signature(64) = Ed25519(CA, "KR-POLICY-V1" || all the above)

  device : '*' or a device id (KR-ddd-ddd-ddd)
  subject: '*', an operator id, or 'role:viewer' / 'role:operator' /
           'role:administrator'
  flags  : bit0 attended sessions allowed, bit1 unattended sessions allowed

  Evaluation (host side): the permissions of every rule matching (device,
  operator) and allowing the requested mode are united; no matching rule =
  access denied. The result is further intersected with the certificate,
  the request, the local configuration and the local user's choice. A host
  without a policy keeps the phase-6 behaviour (certificate + local
  configuration). }
unit KRPolicy;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, KRTypes, KRBinary, KRCrypto, KRCertificates;

const
  KR_RULE_ATTENDED   = 1;
  KR_RULE_UNATTENDED = 2;
  KR_POLICY_MAX_RULES = 10000;

type
  TKRPolicyRule = record
    Device: string;
    Subject: string;
    Permissions: TKRPermissions;
    Flags: Byte;
  end;
  TKRPolicyRules = array of TKRPolicyRule;

  TKRPolicy = class
  private
    FLock: TCriticalSection;
    FRules: TKRPolicyRules;
    FSequence: QWord;
    FIssuedAt: Int64;
    FLoaded: Boolean;
    FRaw: TBytes;
  public
    constructor Create;
    destructor Destroy; override;
    { Replaces the policy when ARaw is valid, signed by ACaPublic, newer. }
    function Update(const ARaw, ACaPublic: TBytes; out AReason: string): Boolean;
    { False when no rule allows AMode for (ADeviceId, AOperatorId / ARole). }
    function Evaluate(const ADeviceId, AOperatorId: string; ARole: TKRRole; AMode: TKRSessionMode;
      out APermissions: TKRPermissions): Boolean;
    function Loaded: Boolean;
    function Sequence: QWord;
    function Rules: TKRPolicyRules;
    function Raw: TBytes;
  end;

function KRSignPolicy(ASequence: QWord; AIssuedAt: Int64; const ARules: TKRPolicyRules;
  const ACaPrivate: TBytes): TBytes;
{ Decodes and verifies without installing (Admin console, tests). }
function KRDecodePolicy(const ARaw, ACaPublic: TBytes; out ASequence: QWord; out AIssuedAt: Int64;
  out ARules: TKRPolicyRules; out AReason: string): Boolean;
function KRRuleMatches(const R: TKRPolicyRule; const ADeviceId, AOperatorId: string; ARole: TKRRole): Boolean;
function KRRoleSubject(ARole: TKRRole): string;

implementation

const
  POLICY_MAGIC: array[0..3] of Char = 'KRP1';
  POLICY_LABEL = 'KR-POLICY-V1';

function KRRoleSubject(ARole: TKRRole): string;
begin
  case ARole of
    krrViewer:        Result := 'role:viewer';
    krrOperator:      Result := 'role:operator';
    krrAdministrator: Result := 'role:administrator';
  else
    Result := 'role:?';
  end;
end;

function KRRuleMatches(const R: TKRPolicyRule; const ADeviceId, AOperatorId: string; ARole: TKRRole): Boolean;
begin
  Result := ((R.Device = '*') or (R.Device = ADeviceId)) and
    ((R.Subject = '*') or (R.Subject = AOperatorId) or (R.Subject = KRRoleSubject(ARole)));
end;

function KRSignPolicy(ASequence: QWord; AIssuedAt: Int64; const ARules: TKRPolicyRules;
  const ACaPrivate: TBytes): TBytes;
var
  W: TKRWriter;
  Tbs: TBytes;
  I: Integer;
begin
  if Length(ARules) > KR_POLICY_MAX_RULES then raise EKRCrypto.Create('too many policy rules');
  W := TKRWriter.Create;
  try
    for I := 0 to 3 do W.WriteU8(Ord(POLICY_MAGIC[I]));
    W.WriteU8(1);
    W.WriteU64(ASequence);
    W.WriteU64(QWord(AIssuedAt));
    W.WriteBytes(KRIssuerKeyId(KREd25519PublicFromPrivate(ACaPrivate)));
    W.WriteU32(Length(ARules));
    for I := 0 to High(ARules) do
    begin
      W.WriteString(ARules[I].Device);
      W.WriteString(ARules[I].Subject);
      W.WriteU32(KRPermissionsToBits(ARules[I].Permissions));
      W.WriteU8(ARules[I].Flags);
    end;
    Tbs := W.ToBytes;
  finally
    W.Free;
  end;
  W := TKRWriter.Create;
  try
    W.WriteRaw(Tbs);
    W.WriteBytes(KREd25519Sign(ACaPrivate, KRConcat([KRBytesOf(POLICY_LABEL), Tbs])));
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KRDecodePolicy(const ARaw, ACaPublic: TBytes; out ASequence: QWord; out AIssuedAt: Int64;
  out ARules: TKRPolicyRules; out AReason: string): Boolean;
var
  R: TKRReader;
  I, N, TbsLen: Integer;
  Issuer, Sig: TBytes;
begin
  Result := False;
  ARules := nil;
  ASequence := 0;
  AIssuedAt := 0;
  AReason := 'malformed policy';
  if (Length(ARaw) < 16) or (Length(ARaw) > 16 * 1024 * 1024) then Exit;
  R := TKRReader.Create(ARaw);
  try
    try
      for I := 0 to 3 do
        if R.ReadU8 <> Ord(POLICY_MAGIC[I]) then Exit;
      if R.ReadU8 <> 1 then Exit;
      ASequence := R.ReadU64;
      AIssuedAt := Int64(R.ReadU64);
      Issuer := R.ReadBytes(KR_ISSUER_ID_SIZE);
      N := R.ReadU32;
      if (N > KR_POLICY_MAX_RULES) or (Int64(N) * 9 > R.Remaining) then Exit;
      SetLength(ARules, N);
      for I := 0 to N - 1 do
      begin
        ARules[I].Device := R.ReadString(64);
        ARules[I].Subject := R.ReadString(128);
        ARules[I].Permissions := KRPermissionsFromBits(R.ReadU32);
        ARules[I].Flags := R.ReadU8;
      end;
      TbsLen := R.Position;
      Sig := R.ReadBytes(KR_ED25519_SIG_SIZE);
      if not R.Eof then Exit;
    except
      on EKRProtocolError do Exit;
    end;
  finally
    R.Free;
  end;
  if not KRConstantTimeEqual(Issuer, KRIssuerKeyId(ACaPublic)) or
     not KREd25519Verify(ACaPublic, KRConcat([KRBytesOf(POLICY_LABEL), Copy(ARaw, 0, TbsLen)]), Sig) then
  begin
    AReason := 'invalid policy signature';
    ARules := nil;
    Exit;
  end;
  AReason := '';
  Result := True;
end;

{ TKRPolicy }

constructor TKRPolicy.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TKRPolicy.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

function TKRPolicy.Update(const ARaw, ACaPublic: TBytes; out AReason: string): Boolean;
var
  Seq: QWord;
  At: Int64;
  R: TKRPolicyRules;
begin
  Result := KRDecodePolicy(ARaw, ACaPublic, Seq, At, R, AReason);
  if not Result then Exit;
  FLock.Enter;
  try
    if FLoaded and (Seq <= FSequence) then
    begin
      AReason := 'not newer than the current policy';
      Exit(False);
    end;
    FRules := R;
    FSequence := Seq;
    FIssuedAt := At;
    FRaw := Copy(ARaw);
    FLoaded := True;
  finally
    FLock.Leave;
  end;
end;

function TKRPolicy.Evaluate(const ADeviceId, AOperatorId: string; ARole: TKRRole; AMode: TKRSessionMode;
  out APermissions: TKRPermissions): Boolean;
var
  I: Integer;
  Need: Byte;
begin
  APermissions := [];
  if AMode = ksmUnattended then Need := KR_RULE_UNATTENDED else Need := KR_RULE_ATTENDED;
  Result := False;
  FLock.Enter;
  try
    for I := 0 to High(FRules) do
      if ((FRules[I].Flags and Need) <> 0) and KRRuleMatches(FRules[I], ADeviceId, AOperatorId, ARole) then
      begin
        APermissions := APermissions + FRules[I].Permissions;
        Result := True;
      end;
  finally
    FLock.Leave;
  end;
end;

function TKRPolicy.Loaded: Boolean;
begin
  FLock.Enter;
  try
    Result := FLoaded;
  finally
    FLock.Leave;
  end;
end;

function TKRPolicy.Sequence: QWord;
begin
  FLock.Enter;
  try
    Result := FSequence;
  finally
    FLock.Leave;
  end;
end;

function TKRPolicy.Rules: TKRPolicyRules;
begin
  FLock.Enter;
  try
    Result := Copy(FRules);
  finally
    FLock.Leave;
  end;
end;

function TKRPolicy.Raw: TBytes;
begin
  FLock.Enter;
  try
    Result := Copy(FRaw);
  finally
    FLock.Leave;
  end;
end;

end.
