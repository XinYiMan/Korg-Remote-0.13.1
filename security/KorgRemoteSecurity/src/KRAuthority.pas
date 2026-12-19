{ KorgRemoteSecurity - the company certification authority on disk.
  Used by the command-line tool (tools/KorgRemoteCA) and by the
  administration console (KorgRemoteAdmin): one implementation.

  <dir>/ca.pub            public key (hex) to distribute
  <dir>/ca.key            private key, encrypted with the CA password
  <dir>/serial            last certificate serial
  <dir>/issued/<id>.krc   issued certificates
  <dir>/issued.log        serial;kind;id;name;role;notAfter (one per line)
  <dir>/revoked           revoked serials (one per line)
  <dir>/crl-sequence      last revocation list sequence
  <dir>/revocation.krl    last revocation list
  <dir>/policy-sequence   last policy sequence
  <dir>/policy.krp        last signed policy }
unit KRAuthority;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, KRTypes, KRCrypto, KRCertificates, KRKeyStore, KRPolicy;

type
  TKRIssuedEntry = record
    Serial: QWord;
    Kind: TKRCertKind;
    SubjectId: string;
    DisplayName: string;
    Role: TKRRole;
    NotAfter: string;   // yyyy-mm-dd
    Revoked: Boolean;
  end;
  TKRIssuedEntries = array of TKRIssuedEntry;

  TKRAuthority = class
  private
    FDir: string;
    FPrivate, FPublic: TBytes;
    function NextCounter(const AFile: string): QWord;
    procedure AppendIssued(const C: TKRCertificate);
    function Issue(const APublic: TBytes; AKind: TKRCertKind; const AId, AName: string;
      ARole: TKRRole; ADays: Integer; out AFile: string): TKRCertificate;
    procedure NeedUnlocked;
  public
    constructor Create(const ADir: string);
    destructor Destroy; override;
    class function ExistsIn(const ADir: string): Boolean;
    { Creates a new CA (fails if one exists). Leaves it unlocked. }
    procedure Init(const APassword: string);
    function Unlock(const APassword: string): Boolean;
    procedure Lock;
    function Unlocked: Boolean;
    function PublicKey: TBytes;

    function IssueDevice(const APublic: TBytes; const AName: string; ADays: Integer;
      out AFile: string): TKRCertificate;
    function IssueOperator(const APublic: TBytes; const AId, AName: string; ARole: TKRRole;
      ADays: Integer; out AFile: string): TKRCertificate;
    function Issued: TKRIssuedEntries;
    procedure Revoke(ASerial: QWord);
    function RevokedSerials: TStringArray;
    { Signs and writes revocation.krl; returns it. }
    function MakeRevocationList(AValidDays: Integer): TBytes;
    { Signs and writes policy.krp; returns it. }
    function SignPolicy(const ARules: TKRPolicyRules): TBytes;
    { Rules of the last signed policy (empty if none). }
    function CurrentPolicyRules: TKRPolicyRules;
    property Directory: string read FDir;
  end;

function KRKindName(K: TKRCertKind): string;

implementation

function KRKindName(K: TKRCertKind): string;
begin
  if K = kckDevice then Result := 'device' else Result := 'operator';
end;

constructor TKRAuthority.Create(const ADir: string);
begin
  inherited Create;
  FDir := IncludeTrailingPathDelimiter(ExpandFileName(ADir));
end;

destructor TKRAuthority.Destroy;
begin
  Lock;
  inherited Destroy;
end;

class function TKRAuthority.ExistsIn(const ADir: string): Boolean;
begin
  Result := FileExists(IncludeTrailingPathDelimiter(ExpandFileName(ADir)) + 'ca.key');
end;

procedure TKRAuthority.Init(const APassword: string);
begin
  if ExistsIn(FDir) then raise EKRCrypto.Create('a CA already exists in ' + FDir);
  if Length(APassword) < 8 then raise EKRCrypto.Create('the CA password must have at least 8 characters');
  ForceDirectories(FDir);
  KREd25519NewKeyPair(FPrivate, FPublic);
  KRSaveProtectedKey(FDir + 'ca.key', FPrivate, KRBytesOf(APassword), KRDefaultKdfParams);
  KRSavePublicKey(FDir + 'ca.pub', FPublic);
end;

function TKRAuthority.Unlock(const APassword: string): Boolean;
begin
  Lock;
  FPublic := KRLoadPublicKey(FDir + 'ca.pub');
  Result := KRLoadProtectedKey(FDir + 'ca.key', KRBytesOf(APassword), FPrivate) and
    KRConstantTimeEqual(KREd25519PublicFromPrivate(FPrivate), FPublic);
  if not Result then KRWipe(FPrivate);
end;

procedure TKRAuthority.Lock;
begin
  KRWipe(FPrivate);
end;

function TKRAuthority.Unlocked: Boolean;
begin
  Result := Length(FPrivate) = KR_ED25519_PRIVATE_SIZE;
end;

procedure TKRAuthority.NeedUnlocked;
begin
  if not Unlocked then raise EKRCrypto.Create('the CA is locked');
end;

function TKRAuthority.PublicKey: TBytes;
begin
  if Length(FPublic) = 0 then FPublic := KRLoadPublicKey(FDir + 'ca.pub');
  Result := Copy(FPublic);
end;

function TKRAuthority.NextCounter(const AFile: string): QWord;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    if FileExists(FDir + AFile) then SL.LoadFromFile(FDir + AFile);
    if (SL.Count = 0) or (Trim(SL[0]) = '') then Result := 1 else Result := StrToQWord(Trim(SL[0])) + 1;
    SL.Text := IntToStr(Result);
    SL.SaveToFile(FDir + AFile);
  finally
    SL.Free;
  end;
end;

procedure TKRAuthority.AppendIssued(const C: TKRCertificate);
var
  F: TextFile;
  Name: string;
begin
  Name := FDir + 'issued.log';
  AssignFile(F, Name);
  if FileExists(Name) then Append(F) else Rewrite(F);
  try
    Writeln(F, Format('%d;%s;%s;%s;%d;%s', [C.Serial, KRKindName(C.Kind), C.SubjectId,
      StringReplace(C.DisplayName, ';', ',', [rfReplaceAll]), Ord(C.Role),
      FormatDateTime('yyyy-mm-dd', UnixToDateTime(C.NotAfter))]));
  finally
    CloseFile(F);
  end;
end;

function TKRAuthority.Issue(const APublic: TBytes; AKind: TKRCertKind; const AId, AName: string;
  ARole: TKRRole; ADays: Integer; out AFile: string): TKRCertificate;
begin
  NeedUnlocked;
  if Length(APublic) <> KR_ED25519_PUBLIC_SIZE then raise EKRCrypto.Create('invalid public key');
  if (ADays < 1) or (ADays > 3650) then raise EKRCrypto.Create('validity must be 1..3650 days');
  Result := Default(TKRCertificate);
  Result.Kind := AKind;
  Result.Serial := NextCounter('serial');
  if AKind = kckDevice then Result.SubjectId := KRDeviceIdFromPublicKey(APublic) else Result.SubjectId := AId;
  if (Result.SubjectId = '') or (Length(Result.SubjectId) > 64) then raise EKRCrypto.Create('invalid id');
  Result.DisplayName := AName;
  Result.PublicKey := Copy(APublic);
  Result.Role := ARole;
  if AKind = kckDevice then Result.Permissions := [] else Result.Permissions := KRRolePermissions(ARole);
  Result.NotBefore := KRNowUnix - 60;
  Result.NotAfter := KRNowUnix + Int64(ADays) * 86400;
  Result.IssuerKeyId := KRIssuerKeyId(PublicKey);
  ForceDirectories(FDir + 'issued');
  AFile := FDir + 'issued' + PathDelim + Result.SubjectId + '.krc';
  KRSaveBytes(AFile, KRSignCertificate(Result, FPrivate));
  AppendIssued(Result);
end;

function TKRAuthority.IssueDevice(const APublic: TBytes; const AName: string; ADays: Integer;
  out AFile: string): TKRCertificate;
begin
  Result := Issue(APublic, kckDevice, '', AName, krrViewer, ADays, AFile);
end;

function TKRAuthority.IssueOperator(const APublic: TBytes; const AId, AName: string; ARole: TKRRole;
  ADays: Integer; out AFile: string): TKRCertificate;
begin
  Result := Issue(APublic, kckOperator, AId, AName, ARole, ADays, AFile);
end;

function TKRAuthority.RevokedSerials: TStringArray;
var
  SL: TStringList;
  I: Integer;
begin
  Result := nil;
  SL := TStringList.Create;
  try
    if FileExists(FDir + 'revoked') then SL.LoadFromFile(FDir + 'revoked');
    for I := 0 to SL.Count - 1 do
      if Trim(SL[I]) <> '' then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := Trim(SL[I]);
      end;
  finally
    SL.Free;
  end;
end;

function TKRAuthority.Issued: TKRIssuedEntries;
var
  SL: TStringList;
  P: TStringArray;
  Rev: TStringArray;
  I, J, R: Integer;
  E: TKRIssuedEntry;
begin
  Result := nil;
  Rev := RevokedSerials;
  SL := TStringList.Create;
  try
    if FileExists(FDir + 'issued.log') then SL.LoadFromFile(FDir + 'issued.log');
    for I := 0 to SL.Count - 1 do
    begin
      P := SL[I].Split(';');
      if Length(P) < 6 then Continue;
      E := Default(TKRIssuedEntry);
      E.Serial := StrToQWordDef(P[0], 0);
      if P[1] = 'device' then E.Kind := kckDevice else E.Kind := kckOperator;
      E.SubjectId := P[2];
      E.DisplayName := P[3];
      R := StrToIntDef(P[4], 0);
      if (R >= 0) and (R <= Ord(High(TKRRole))) then E.Role := TKRRole(R);
      E.NotAfter := P[5];
      for J := 0 to High(Rev) do
        if Rev[J] = P[0] then E.Revoked := True;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := E;
    end;
  finally
    SL.Free;
  end;
end;

procedure TKRAuthority.Revoke(ASerial: QWord);
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    if FileExists(FDir + 'revoked') then SL.LoadFromFile(FDir + 'revoked');
    if SL.IndexOf(IntToStr(ASerial)) < 0 then SL.Add(IntToStr(ASerial));
    SL.SaveToFile(FDir + 'revoked');
  finally
    SL.Free;
  end;
end;

function TKRAuthority.MakeRevocationList(AValidDays: Integer): TBytes;
var
  Rev: TStringArray;
  Serials: array of QWord;
  I: Integer;
begin
  NeedUnlocked;
  Rev := RevokedSerials;
  Serials := nil;
  SetLength(Serials, Length(Rev));
  for I := 0 to High(Rev) do Serials[I] := StrToQWord(Rev[I]);
  Result := KRSignRevocationList(NextCounter('crl-sequence'), KRNowUnix,
    KRNowUnix + Int64(AValidDays) * 86400, Serials, FPrivate);
  KRSaveBytes(FDir + 'revocation.krl', Result);
end;

function TKRAuthority.SignPolicy(const ARules: TKRPolicyRules): TBytes;
begin
  NeedUnlocked;
  Result := KRSignPolicy(NextCounter('policy-sequence'), KRNowUnix, ARules, FPrivate);
  KRSaveBytes(FDir + 'policy.krp', Result);
end;

function TKRAuthority.CurrentPolicyRules: TKRPolicyRules;
var
  Seq: QWord;
  At: Int64;
  Reason: string;
begin
  Result := nil;
  if FileExists(FDir + 'policy.krp') then
    if not KRDecodePolicy(KRLoadBytes(FDir + 'policy.krp'), PublicKey, Seq, At, Result, Reason) then
      Result := nil;
end;

end.
