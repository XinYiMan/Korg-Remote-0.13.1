{ KorgRemoteSecurity - automatic configuration of the computers
  ("provisioning", docs/PROVISIONING.md).

  Shared by the provisioning service of the rendezvous server, by the
  server configurator and by the KorgRemote application. No network code
  here (the transport is HTTP in KRProvisioningService / KRProvisionClient).

  * Enrollment request: a computer (device key) or a person who wants to
    give assistance (operator key, protected by the person's password) asks
    the company CA for a certificate. The request is signed with the key it
    asks to certify (proof of possession). Text format, UTF-8, one
    "Name=Value" per line:
        Kind=device|operator   PublicKey=<hex>   Name=   RequestedId=
        Computer=   User=   Time=<unix seconds>   Signature=<hex>
    Signature = Ed25519(key, "KR-ENROLL-V1" || kind || pub || name ||
                        requestedId || computer || user || time)
  * Enrollment store (a directory on the server):
        pending/<rid>.req    requests waiting for the administrator
        issued/<rid>.krc     certificates ready for the computer
        rejected/<rid>.txt   refused requests (reason)
    <rid> = first 16 bytes of SHA-256(public key), hex: the same key always
    gives the same request, so asking again is idempotent (polling).
  * CA lock: the service (automatic approval) and the configurator
    (manual approval) can issue certificates with the same CA directory;
    KRCaLock serialises them (serial numbers). }
unit KRProvisioning;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, KRTypes, KRBinary, KRCrypto, KRCertificates, KRKeyStore,
  KRAuthority;

const
  KR_PROVISION_DEFAULT_PORT = 5903;   // HTTP
  KR_DISCOVERY_DEFAULT_PORT = 5904;   // UDP broadcast
  KR_DISCOVERY_REQUEST = 'KR-DISCOVER 1';
  KR_DISCOVERY_REPLY = 'KR-SERVER 1';
  KR_PROVISION_PATH_CONFIG = '/kr/v1/config';
  KR_PROVISION_PATH_ENROLL = '/kr/v1/enroll';
  KR_PROVISION_PATH_CRL = '/kr/v1/revocation.krl';
  { an issued certificate is renewed in the last third of its validity,
    at most this many days before its end }
  KR_ENROLL_RENEW_DAYS = 30;

type
  TKREnrollStatus = (kesPending, kesIssued, kesRejected, kesDisabled, kesInvalid);

  TKREnrollRequest = record
    Kind: TKRCertKind;
    PublicKey: TBytes;
    Name: string;          // computer name, or name of the person
    RequestedId: string;   // operator id (login); empty for devices
    Computer: string;
    UserName: string;
    TimeUnix: Int64;
    Signature: TBytes;
    { set by the server }
    PeerIP: string;
    ReceivedAt: string;
  end;
  TKREnrollRequests = array of TKREnrollRequest;

  TKREnrollAnswer = record
    Status: TKREnrollStatus;
    Certificate: TBytes;   // when Status = kesIssued
    Message: string;
  end;

  { How the server answers new requests. }
  TKREnrollPolicy = record
    AcceptDevices: Boolean;
    AcceptOperators: Boolean;
    AutoApproveDevices: Boolean;
    AutoApproveOperators: Boolean;
    DeviceDays: Integer;
    OperatorDays: Integer;
    OperatorRole: TKRRole;     // role of automatically approved operators
  end;

  TKREnrollStore = class
  private
    FDir: string;
    function PendingFile(const ARid: string): string;
    function IssuedFile(const ARid: string): string;
    function RejectedFile(const ARid: string): string;
  public
    constructor Create(const ADir: string);
    { Server side: answers a verified request. AAllowNew = False for an old
      request (time outside ±1 day): only the existing state is returned. AAuthority, when unlocked,
      is used for automatic approval; ARevocation (may be nil) makes a
      revoked certificate count as missing. }
    function Process(const R: TKREnrollRequest; const APolicy: TKREnrollPolicy;
      AAuthority: TKRAuthority; const ACaPublic: TBytes; ARevocation: TKRRevocationList;
      AAllowNew: Boolean = True): TKREnrollAnswer;
    function Pending: TKREnrollRequests;
    function PendingCount: Integer;
    { Administrator: issues the certificate of a pending request. AId and
      AName replace the requested ones (operators); ARole for operators. }
    function Approve(const ARid: string; AAuthority: TKRAuthority; const AId, AName: string;
      ARole: TKRRole; ADays: Integer): TKRCertificate;
    procedure Reject(const ARid, AReason: string);
    { Forgets a rejection, so that the computer can ask again. }
    procedure ClearRejection(const ARid: string);
    property Directory: string read FDir;
  end;

function KRKindFromName(const S: string; out K: TKRCertKind): Boolean;
function KREnrollStatusName(S: TKREnrollStatus): string;
function KREnrollStatusFromName(const S: string): TKREnrollStatus;
function KREnrollRequestId(const APublic: TBytes): string;
function KREnrollSignedData(const R: TKREnrollRequest): TBytes;
procedure KRSignEnrollRequest(var R: TKREnrollRequest; const APrivate: TBytes);
{ Format, key size, signature, plausible time (±1 day). }
function KRVerifyEnrollRequest(const R: TKREnrollRequest; ANow: Int64; out AReason: string): Boolean;
function KREnrollRequestToText(const R: TKREnrollRequest): string;
function KREnrollRequestFromText(const S: string; out R: TKREnrollRequest; out AReason: string): Boolean;
function KREnrollAnswerToText(const A: TKREnrollAnswer): string;
function KREnrollAnswerFromText(const S: string): TKREnrollAnswer;

{ "1A2B-3C4D-5E6F-7A8B-9C0D": first 10 bytes of SHA-256 of the CA key.
  Shown by the configurator and by the computers: comparing it proves that
  the configuration came from the right server. }
function KRCaFingerprint(const ACaPublic: TBytes): string;
function KRSameFingerprint(const A, B: string): Boolean;
{ Lower case, [a-z0-9._-@], at most 64 characters. }
function KRSanitizeOperatorId(const S: string): string;
{ One line, without control characters, at most AMax characters. }
function KRCleanText(const S: string; AMax: Integer): string;

{ Exclusive use of a CA directory between processes (directory
  <ACaDir>/.lock; a lock older than 60 s is considered abandoned). }
function KRCaLock(const ACaDir: string; ATimeoutMs: Integer = 10000): Boolean;
procedure KRCaUnlock(const ACaDir: string);

{ Password of the CA for automatic approval, kept in a file next to the
  server configuration (owner only on Unix). }
procedure KRSaveCaPasswordFile(const AFileName, APassword: string);
function KRLoadCaPasswordFile(const AFileName: string): string;

implementation

const
  ENROLL_LABEL = 'KR-ENROLL-V1';

function KRKindFromName(const S: string; out K: TKRCertKind): Boolean;
begin
  Result := True;
  if SameText(S, 'device') then K := kckDevice
  else if SameText(S, 'operator') then K := kckOperator
  else Result := False;
end;

function KREnrollStatusName(S: TKREnrollStatus): string;
begin
  case S of
    kesPending:  Result := 'pending';
    kesIssued:   Result := 'issued';
    kesRejected: Result := 'rejected';
    kesDisabled: Result := 'disabled';
  else
    Result := 'invalid';
  end;
end;

function KREnrollStatusFromName(const S: string): TKREnrollStatus;
var
  X: TKREnrollStatus;
begin
  for X := Low(TKREnrollStatus) to High(TKREnrollStatus) do
    if SameText(S, KREnrollStatusName(X)) then Exit(X);
  Result := kesInvalid;
end;

function KRCleanText(const S: string; AMax: Integer): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    if S[I] >= ' ' then Result := Result + S[I];
  Result := Trim(Result);
  // cut on a UTF-8 character boundary
  if Length(Result) > AMax then
  begin
    SetLength(Result, AMax);
    while (Length(Result) > 0) and ((Ord(Result[Length(Result)]) and $C0) = $80) do
      SetLength(Result, Length(Result) - 1);
    if (Length(Result) > 0) and (Ord(Result[Length(Result)]) >= $C0) then
      SetLength(Result, Length(Result) - 1);
  end;
end;

function KRSanitizeOperatorId(const S: string): string;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := LowerCase(S[I]);
    if C in ['a'..'z', '0'..'9', '.', '_', '-', '@'] then Result := Result + C
    else if C = ' ' then Result := Result + '.';
  end;
  Result := Copy(Result, 1, 64);
end;

function KREnrollRequestId(const APublic: TBytes): string;
begin
  Result := LowerCase(KRToHex(Copy(KRSha256(APublic), 0, 16)));
end;

function KREnrollSignedData(const R: TKREnrollRequest): TBytes;
var
  W: TKRWriter;
begin
  W := TKRWriter.Create;
  try
    W.WriteRaw(KRBytesOf(ENROLL_LABEL));
    W.WriteU8(Ord(R.Kind));
    W.WriteBytes(R.PublicKey);
    W.WriteString(UTF8String(R.Name));
    W.WriteString(UTF8String(R.RequestedId));
    W.WriteString(UTF8String(R.Computer));
    W.WriteString(UTF8String(R.UserName));
    W.WriteU64(QWord(R.TimeUnix));
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

procedure KRSignEnrollRequest(var R: TKREnrollRequest; const APrivate: TBytes);
begin
  R.Name := KRCleanText(R.Name, 64);
  R.RequestedId := KRSanitizeOperatorId(R.RequestedId);
  R.Computer := KRCleanText(R.Computer, 64);
  R.UserName := KRCleanText(R.UserName, 64);
  if R.TimeUnix = 0 then R.TimeUnix := KRNowUnix;
  R.PublicKey := KREd25519PublicFromPrivate(APrivate);
  R.Signature := KREd25519Sign(APrivate, KREnrollSignedData(R));
end;

function KRVerifyEnrollRequest(const R: TKREnrollRequest; ANow: Int64; out AReason: string): Boolean;
begin
  Result := False;
  AReason := '';
  if Length(R.PublicKey) <> KR_ED25519_PUBLIC_SIZE then
    AReason := 'invalid public key'
  else if (R.Kind = kckOperator) and (R.RequestedId = '') then
    AReason := 'missing operator id'
  else if (R.TimeUnix < ANow - 86400) or (R.TimeUnix > ANow + 86400) then
    AReason := 'request time too far from the server time (check the clock)'
  else if not KREd25519Verify(R.PublicKey, KREnrollSignedData(R), R.Signature) then
    AReason := 'bad signature'
  else
    Result := True;
end;

function KREnrollRequestToText(const R: TKREnrollRequest): string;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.Add('Kind=' + KRKindName(R.Kind));
    SL.Add('PublicKey=' + KRToHex(R.PublicKey));
    SL.Add('Name=' + KRCleanText(R.Name, 64));
    SL.Add('RequestedId=' + KRCleanText(R.RequestedId, 64));
    SL.Add('Computer=' + KRCleanText(R.Computer, 64));
    SL.Add('User=' + KRCleanText(R.UserName, 64));
    SL.Add('Time=' + IntToStr(R.TimeUnix));
    SL.Add('Signature=' + KRToHex(R.Signature));
    if R.PeerIP <> '' then SL.Add('PeerIP=' + KRCleanText(R.PeerIP, 64));
    if R.ReceivedAt <> '' then SL.Add('ReceivedAt=' + KRCleanText(R.ReceivedAt, 32));
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

function KREnrollRequestFromText(const S: string; out R: TKREnrollRequest; out AReason: string): Boolean;
var
  SL: TStringList;
begin
  Result := False;
  R := Default(TKREnrollRequest);
  AReason := '';
  if Length(S) > 8192 then
  begin
    AReason := 'request too long';
    Exit;
  end;
  SL := TStringList.Create;
  try
    SL.Text := S;
    if not KRKindFromName(Trim(SL.Values['Kind']), R.Kind) then
    begin
      AReason := 'unknown kind';
      Exit;
    end;
    if not KRFromHex(Trim(SL.Values['PublicKey']), R.PublicKey) or
       not KRFromHex(Trim(SL.Values['Signature']), R.Signature) then
    begin
      AReason := 'invalid hexadecimal field';
      Exit;
    end;
    R.Name := SL.Values['Name'];
    R.RequestedId := SL.Values['RequestedId'];
    R.Computer := SL.Values['Computer'];
    R.UserName := SL.Values['User'];
    R.TimeUnix := StrToInt64Def(Trim(SL.Values['Time']), 0);
    R.PeerIP := SL.Values['PeerIP'];
    R.ReceivedAt := SL.Values['ReceivedAt'];
    Result := True;
  finally
    SL.Free;
  end;
end;

function KREnrollAnswerToText(const A: TKREnrollAnswer): string;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.Add('Status=' + KREnrollStatusName(A.Status));
    if Length(A.Certificate) > 0 then SL.Add('Certificate=' + KRToHex(A.Certificate));
    SL.Add('Message=' + KRCleanText(A.Message, 300));
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

function KREnrollAnswerFromText(const S: string): TKREnrollAnswer;
var
  SL: TStringList;
begin
  Result := Default(TKREnrollAnswer);
  SL := TStringList.Create;
  try
    SL.Text := S;
    Result.Status := KREnrollStatusFromName(Trim(SL.Values['Status']));
    Result.Message := SL.Values['Message'];
    if (Result.Status = kesIssued) and
       not KRFromHex(Trim(SL.Values['Certificate']), Result.Certificate) then
    begin
      Result.Status := kesInvalid;
      Result.Message := 'certificate not readable';
    end;
  finally
    SL.Free;
  end;
end;

function KRCaFingerprint(const ACaPublic: TBytes): string;
var
  H: string;
  I: Integer;
begin
  H := UpperCase(KRToHex(Copy(KRSha256(ACaPublic), 0, 10)));
  Result := '';
  for I := 0 to 4 do
  begin
    if I > 0 then Result := Result + '-';
    Result := Result + Copy(H, I * 4 + 1, 4);
  end;
end;

function KRSameFingerprint(const A, B: string): Boolean;

  function Norm(const S: string): string;
  var
    I: Integer;
  begin
    Result := '';
    for I := 1 to Length(S) do
      if S[I] in ['0'..'9', 'a'..'f', 'A'..'F'] then Result := Result + UpCase(S[I]);
  end;

begin
  Result := (Norm(A) <> '') and (Norm(A) = Norm(B));
end;

{ lock }

function KRCaLock(const ACaDir: string; ATimeoutMs: Integer): Boolean;
var
  L: string;
  T0: QWord;
  Age: LongInt;
begin
  L := IncludeTrailingPathDelimiter(ACaDir) + '.lock';
  T0 := GetTickCount64;
  repeat
    if CreateDir(L) then Exit(True);
    Age := FileAge(L);
    if (Age <> -1) and (SecondsBetween(Now, FileDateToDateTime(Age)) > 60) then
      RemoveDir(L)
    else
      Sleep(50);
  until GetTickCount64 - T0 > QWord(ATimeoutMs);
  Result := False;
end;

procedure KRCaUnlock(const ACaDir: string);
begin
  RemoveDir(IncludeTrailingPathDelimiter(ACaDir) + '.lock');
end;

procedure KRSaveCaPasswordFile(const AFileName, APassword: string);
begin
  KRSaveBytes(AFileName, KRBytesOf(APassword), True);
end;

function KRLoadCaPasswordFile(const AFileName: string): string;
var
  B: TBytes;
begin
  Result := '';
  if (AFileName = '') or not FileExists(AFileName) then Exit;
  B := KRLoadBytes(AFileName);
  SetLength(Result, Length(B));
  if Length(B) > 0 then Move(B[0], Result[1], Length(B));
  KRWipe(B);
  Result := Trim(Result);
end;

{ TKREnrollStore }

constructor TKREnrollStore.Create(const ADir: string);
begin
  inherited Create;
  FDir := IncludeTrailingPathDelimiter(ExpandFileName(ADir));
end;

function TKREnrollStore.PendingFile(const ARid: string): string;
begin
  Result := FDir + 'pending' + PathDelim + ARid + '.req';
end;

function TKREnrollStore.IssuedFile(const ARid: string): string;
begin
  Result := FDir + 'issued' + PathDelim + ARid + '.krc';
end;

function TKREnrollStore.RejectedFile(const ARid: string): string;
begin
  Result := FDir + 'rejected' + PathDelim + ARid + '.txt';
end;

function ReadTextFile(const F: string): string;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.LoadFromFile(F);
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

procedure WriteTextFile(const F, S: string);
var
  SL: TStringList;
begin
  ForceDirectories(ExtractFileDir(F));
  SL := TStringList.Create;
  try
    SL.Text := S;
    SL.SaveToFile(F);
  finally
    SL.Free;
  end;
end;

function ValidRid(const ARid: string): Boolean;
var
  I: Integer;
begin
  Result := Length(ARid) = 32;
  if Result then
    for I := 1 to Length(ARid) do
      if not (ARid[I] in ['0'..'9', 'a'..'f']) then Exit(False);
end;

function IssueFor(AAuthority: TKRAuthority; const R: TKREnrollRequest; const AId, AName: string;
  ARole: TKRRole; ADays: Integer): TBytes;
var
  F: string;
begin
  if not KRCaLock(AAuthority.Directory) then
    raise EKRCrypto.Create('the certification authority is busy, retry');
  try
    if R.Kind = kckDevice then
      AAuthority.IssueDevice(R.PublicKey, AName, ADays, F)
    else
      AAuthority.IssueOperator(R.PublicKey, AId, AName, ARole, ADays, F);
    Result := KRLoadBytes(F);
  finally
    KRCaUnlock(AAuthority.Directory);
  end;
end;

{ renewal: in the last third of the validity, at most KR_ENROLL_RENEW_DAYS }
function RenewMargin(const C: TKRCertificate): Int64;
begin
  Result := (C.NotAfter - C.NotBefore) div 3;
  if Result > Int64(KR_ENROLL_RENEW_DAYS) * 86400 then Result := Int64(KR_ENROLL_RENEW_DAYS) * 86400;
end;

function TKREnrollStore.Process(const R: TKREnrollRequest; const APolicy: TKREnrollPolicy;
  AAuthority: TKRAuthority; const ACaPublic: TBytes; ARevocation: TKRRevocationList;
  AAllowNew: Boolean): TKREnrollAnswer;
var
  Rid, Name, Detail: string;
  Raw: TBytes;
  C: TKRCertificate;
  Reason: TKRCloseReason;
  Auto: Boolean;
  Days: Integer;
  Pend: TKREnrollRequest;
begin
  Result := Default(TKREnrollAnswer);
  Rid := KREnrollRequestId(R.PublicKey);
  if ((R.Kind = kckDevice) and not APolicy.AcceptDevices) or
     ((R.Kind = kckOperator) and not APolicy.AcceptOperators) then
  begin
    Result.Status := kesDisabled;
    Result.Message := 'automatic registration disabled on this server';
    Exit;
  end;
  // 1. a certificate already issued for this key (still good)
  if FileExists(IssuedFile(Rid)) then
  begin
    Raw := KRLoadBytes(IssuedFile(Rid));
    if KRVerifyCertificate(Raw, ACaPublic, R.Kind, KRNowUnix, ARevocation, C, Reason, Detail) and
       (C.NotAfter - KRNowUnix > RenewMargin(C)) then
    begin
      Result.Status := kesIssued;
      Result.Certificate := Raw;
      Result.Message := Format('certificate %s valid until %s', [C.SubjectId,
        FormatDateTime('yyyy-mm-dd', UnixToDateTime(C.NotAfter))]);
      Exit;
    end;
    // expired, about to expire, revoked or from another CA: ask again
    DeleteFile(IssuedFile(Rid));
  end;
  // 2. refused by the administrator
  if FileExists(RejectedFile(Rid)) then
  begin
    Result.Status := kesRejected;
    Result.Message := Trim(ReadTextFile(RejectedFile(Rid)));
    Exit;
  end;
  // an old request (polling) only reads the state, it never creates one
  if not AAllowNew then
  begin
    if FileExists(PendingFile(Rid)) then
    begin
      Result.Status := kesPending;
      Result.Message := 'request received, waiting for the approval of the administrator';
    end
    else
    begin
      Result.Status := kesInvalid;
      Result.Message := 'request expired: send it again';
    end;
    Exit;
  end;
  // 3. automatic approval
  if R.Kind = kckDevice then
  begin
    Auto := APolicy.AutoApproveDevices;
    Days := APolicy.DeviceDays;
  end
  else
  begin
    Auto := APolicy.AutoApproveOperators;
    Days := APolicy.OperatorDays;
  end;
  if Auto and Assigned(AAuthority) and AAuthority.Unlocked then
  begin
    Name := R.Name;
    if Name = '' then Name := R.Computer;
    Raw := IssueFor(AAuthority, R, R.RequestedId, Name, APolicy.OperatorRole, Days);
    KRSaveBytes(IssuedFile(Rid), Raw);
    DeleteFile(PendingFile(Rid));
    Result.Status := kesIssued;
    Result.Certificate := Raw;
    Result.Message := 'certificate issued automatically';
    Exit;
  end;
  // 4. waiting for the administrator (the newest request replaces the old one)
  Pend := R;
  if Pend.ReceivedAt = '' then Pend.ReceivedAt := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
  WriteTextFile(PendingFile(Rid), KREnrollRequestToText(Pend));
  Result.Status := kesPending;
  Result.Message := 'request received, waiting for the approval of the administrator';
end;

function TKREnrollStore.Pending: TKREnrollRequests;
var
  SR: TSearchRec;
  R: TKREnrollRequest;
  Why: string;
begin
  Result := nil;
  if FindFirst(FDir + 'pending' + PathDelim + '*.req', faAnyFile, SR) = 0 then
  try
    repeat
      try
        if KREnrollRequestFromText(ReadTextFile(FDir + 'pending' + PathDelim + SR.Name), R, Why) then
        begin
          SetLength(Result, Length(Result) + 1);
          Result[High(Result)] := R;
        end;
      except
        // a file being written: next refresh
      end;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

function TKREnrollStore.PendingCount: Integer;
begin
  Result := Length(Pending);
end;

function TKREnrollStore.Approve(const ARid: string; AAuthority: TKRAuthority; const AId, AName: string;
  ARole: TKRRole; ADays: Integer): TKRCertificate;
var
  R: TKREnrollRequest;
  Why, Id: string;
  Raw: TBytes;
begin
  if not ValidRid(ARid) or not FileExists(PendingFile(ARid)) then
    raise EKRCrypto.Create('request not found');
  if not KREnrollRequestFromText(ReadTextFile(PendingFile(ARid)), R, Why) then
    raise EKRCrypto.Create('damaged request: ' + Why);
  Id := KRSanitizeOperatorId(AId);
  if (R.Kind = kckOperator) and (Id = '') then
    raise EKRCrypto.Create('the operator id is required');
  Raw := IssueFor(AAuthority, R, Id, KRCleanText(AName, 64), ARole, ADays);
  KRSaveBytes(IssuedFile(ARid), Raw);
  DeleteFile(PendingFile(ARid));
  if not KRDecodeCertificate(Raw, Result) then
    raise EKRCrypto.Create('issued certificate not readable');
end;

procedure TKREnrollStore.Reject(const ARid, AReason: string);
begin
  if not ValidRid(ARid) then raise EKRCrypto.Create('invalid request id');
  WriteTextFile(RejectedFile(ARid), KRCleanText(AReason, 200));
  DeleteFile(PendingFile(ARid));
end;

procedure TKREnrollStore.ClearRejection(const ARid: string);
begin
  if ValidRid(ARid) then DeleteFile(RejectedFile(ARid));
end;

end.
