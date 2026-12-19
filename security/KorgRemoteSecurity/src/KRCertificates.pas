{ KorgRemoteSecurity - certificates, revocation list, registration proof
  (docs/ARCHITECTURE.md §7.2–7.3, docs/SECURITY.md).

  Own documented binary format (not X.509: no ASN.1 parser in the attack
  surface), little-endian, KRBinary conventions, Ed25519 signatures of the
  company CA with a domain-separation label:

  Certificate  "KRC1" u8 version(1) u8 kind u64 serial str subjectId
               str displayName bytes publicKey(32) u8 role u32 permissions
               u64 notBefore u64 notAfter (Unix seconds, UTC)
               bytes issuerKeyId(8) bytes extensions(<=1024)
               bytes signature(64) = Ed25519(CA, "KR-CERT-V1" || all the above)
  Revocation   "KRL1" u8 version(1) u64 sequence u64 issuedAt u64 nextUpdate
               bytes issuerKeyId(8) u32 count count*u64 serial
               bytes signature(64) = Ed25519(CA, "KR-CRL-V1" || all the above)
  Registration "KRR1" bytes certificate str requestedId u64 timeMs
  proof        bytes nonce(16) bytes signature(64) =
               Ed25519(device, "KR-REG-V1" || all the above)

  A device certificate is valid only if its subject id is the id derived
  from its public key (KRDeviceIdFromPublicKey): an id cannot be claimed
  with another key, even by mistake of the CA. }
unit KRCertificates;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, DateUtils, Generics.Collections,
  KRTypes, KRBinary, KRCrypto;

const
  KR_CERT_CLOCK_SKEW_SEC = 300;
  KR_REG_MAX_AGE_SEC = 300;
  KR_ISSUER_ID_SIZE = 8;

type
  TKRCertKind = (kckDevice = 1, kckOperator = 2);

  TKRCertificate = record
    Version: Byte;
    Kind: TKRCertKind;
    Serial: QWord;
    SubjectId: string;
    DisplayName: string;
    PublicKey: TBytes;
    Role: TKRRole;
    Permissions: TKRPermissions;
    NotBefore, NotAfter: Int64;
    IssuerKeyId: TBytes;
    Extensions: TBytes;
  end;

  { Thread-safe; shared by every session of a manager. }
  TKRRevocationList = class
  private
    FLock: TCriticalSection;
    FSerials: specialize THashSet<QWord>;
    FSequence: QWord;
    FIssuedAt, FNextUpdate: Int64;
    FRaw: TBytes;
  public
    constructor Create;
    destructor Destroy; override;
    { Replaces the list when ARaw is valid, signed by ACaPublic and newer.
      Returns False (list unchanged) otherwise, with the reason. }
    function Update(const ARaw, ACaPublic: TBytes; out AReason: string): Boolean;
    function IsRevoked(ASerial: QWord): Boolean;
    function Sequence: QWord;
    function Count: Integer;
    function Raw: TBytes;
  end;

  { Replay protection for registration proofs (server side). }
  TKRNonceCache = class
  private
    FLock: TCriticalSection;
    FSeen: specialize TDictionary<string, Int64>;
  public
    constructor Create;
    destructor Destroy; override;
    { False if the nonce was already seen within AMaxAgeSec. }
    function CheckAndAdd(const ANonce: TBytes; ANow: Int64; AMaxAgeSec: Integer): Boolean;
  end;

function KRNowUnix: Int64;
function KRIssuerKeyId(const ACaPublic: TBytes): TBytes;
function KRDeviceIdFromPublicKey(const APublic: TBytes): string;

{ --- certificates --- }
function KRSignCertificate(const C: TKRCertificate; const ACaPrivate: TBytes): TBytes;
function KRDecodeCertificate(const ARaw: TBytes; out C: TKRCertificate): Boolean;
{ Full verification: format, issuer, signature, validity period (with
  clock skew), kind, device id binding, revocation (ARevocation may be nil). }
function KRVerifyCertificate(const ARaw, ACaPublic: TBytes; AKind: TKRCertKind; ANow: Int64;
  ARevocation: TKRRevocationList; out C: TKRCertificate; out AReason: TKRCloseReason;
  out ADetail: string): Boolean;

{ --- revocation --- }
function KRSignRevocationList(ASequence: QWord; AIssuedAt, ANextUpdate: Int64;
  const ASerials: array of QWord; const ACaPrivate: TBytes): TBytes;

{ --- registration proof (KorgNetworkLibrary N1 AuthData) --- }
function KRMakeRegistrationProof(const ACertificate, APrivate: TBytes; const ARequestedId: string;
  ANowMs: Int64): TBytes;
function KRVerifyRegistrationProof(const AProof: TBytes; const ARequestedId: string;
  const ACaPublic: TBytes; ANowMs: Int64; ARevocation: TKRRevocationList; ANonces: TKRNonceCache;
  out ADetail: string): Boolean;

implementation

const
  CERT_MAGIC: array[0..3] of Char = 'KRC1';
  CRL_MAGIC: array[0..3] of Char = 'KRL1';
  REG_MAGIC: array[0..3] of Char = 'KRR1';
  CERT_LABEL = 'KR-CERT-V1';
  CRL_LABEL = 'KR-CRL-V1';
  REG_LABEL = 'KR-REG-V1';

function KRNowUnix: Int64;
begin
  Result := DateTimeToUnix(LocalTimeToUniversal(Now));
end;

function KRIssuerKeyId(const ACaPublic: TBytes): TBytes;
begin
  Result := Copy(KRSha256(ACaPublic), 0, KR_ISSUER_ID_SIZE);
end;

function KRDeviceIdFromPublicKey(const APublic: TBytes): string;
var
  H: TBytes;
  N: LongWord;
begin
  H := KRSha256(APublic);
  N := LongWord(H[0]) or (LongWord(H[1]) shl 8) or (LongWord(H[2]) shl 16) or (LongWord(H[3]) shl 24);
  Result := KRDeviceIdFromNumber(N mod 1000000000);
end;

procedure WriteMagic(W: TKRWriter; const M: array of Char);
var
  I: Integer;
begin
  for I := 0 to 3 do W.WriteU8(Ord(M[I]));
end;

function ReadMagic(R: TKRReader; const M: array of Char): Boolean;
var
  I: Integer;
begin
  Result := True;
  for I := 0 to 3 do
    if R.ReadU8 <> Ord(M[I]) then Result := False;
end;

function Labelled(const ALabel: string; const AData: TBytes): TBytes;
begin
  Result := KRConcat([KRBytesOf(ALabel), AData]);
end;

{ --- certificates --- }

function CertTbs(const C: TKRCertificate): TBytes;
var
  W: TKRWriter;
begin
  W := TKRWriter.Create;
  try
    WriteMagic(W, CERT_MAGIC);
    W.WriteU8(1);
    W.WriteU8(Ord(C.Kind));
    W.WriteU64(C.Serial);
    W.WriteString(C.SubjectId);
    W.WriteString(C.DisplayName);
    W.WriteBytes(C.PublicKey);
    W.WriteU8(Ord(C.Role));
    W.WriteU32(KRPermissionsToBits(C.Permissions));
    W.WriteU64(QWord(C.NotBefore));
    W.WriteU64(QWord(C.NotAfter));
    W.WriteBytes(C.IssuerKeyId);
    W.WriteBytes(C.Extensions);
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KRSignCertificate(const C: TKRCertificate; const ACaPrivate: TBytes): TBytes;
var
  Tbs: TBytes;
  W: TKRWriter;
begin
  if Length(C.PublicKey) <> KR_ED25519_PUBLIC_SIZE then
    raise EKRCrypto.Create('certificate public key must be 32 bytes');
  if (C.SubjectId = '') or (Length(C.SubjectId) > 64) then
    raise EKRCrypto.Create('invalid subject id');
  Tbs := CertTbs(C);
  W := TKRWriter.Create;
  try
    W.WriteRaw(Tbs);
    W.WriteBytes(KREd25519Sign(ACaPrivate, Labelled(CERT_LABEL, Tbs)));
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function DecodeCert(const ARaw: TBytes; out C: TKRCertificate; out ATbs, ASig: TBytes): Boolean;
var
  R: TKRReader;
  B: Byte;
  TbsLen: Integer;
begin
  Result := False;
  C := Default(TKRCertificate);
  ATbs := nil;
  ASig := nil;
  if (Length(ARaw) < 16) or (Length(ARaw) > KR_MAX_CERTIFICATE) then Exit;
  R := TKRReader.Create(ARaw);
  try
    try
      if not ReadMagic(R, CERT_MAGIC) then Exit;
      C.Version := R.ReadU8;
      if C.Version <> 1 then Exit;
      B := R.ReadU8;
      if not (B in [Ord(kckDevice), Ord(kckOperator)]) then Exit;
      C.Kind := TKRCertKind(B);
      C.Serial := R.ReadU64;
      C.SubjectId := R.ReadString(64);
      C.DisplayName := R.ReadString(KR_MAX_NAME_LENGTH);
      C.PublicKey := R.ReadBytes(KR_ED25519_PUBLIC_SIZE);
      if Length(C.PublicKey) <> KR_ED25519_PUBLIC_SIZE then Exit;
      if not KRTryRoleFromByte(R.ReadU8, C.Role) then Exit;
      C.Permissions := KRPermissionsFromBits(R.ReadU32);
      C.NotBefore := Int64(R.ReadU64);
      C.NotAfter := Int64(R.ReadU64);
      C.IssuerKeyId := R.ReadBytes(KR_ISSUER_ID_SIZE);
      if Length(C.IssuerKeyId) <> KR_ISSUER_ID_SIZE then Exit;
      C.Extensions := R.ReadBytes(1024);
      TbsLen := R.Position;
      ASig := R.ReadBytes(KR_ED25519_SIG_SIZE);
      if (Length(ASig) <> KR_ED25519_SIG_SIZE) or not R.Eof then Exit;
      ATbs := Copy(ARaw, 0, TbsLen);
      Result := (C.SubjectId <> '') and (C.NotAfter > C.NotBefore);
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KRDecodeCertificate(const ARaw: TBytes; out C: TKRCertificate): Boolean;
var
  Tbs, Sig: TBytes;
begin
  Result := DecodeCert(ARaw, C, Tbs, Sig);
end;

function KRVerifyCertificate(const ARaw, ACaPublic: TBytes; AKind: TKRCertKind; ANow: Int64;
  ARevocation: TKRRevocationList; out C: TKRCertificate; out AReason: TKRCloseReason;
  out ADetail: string): Boolean;
var
  Tbs, Sig: TBytes;
begin
  Result := False;
  AReason := kcrAuthenticationFailed;
  ADetail := '';
  if not DecodeCert(ARaw, C, Tbs, Sig) then
  begin
    ADetail := 'malformed certificate';
    Exit;
  end;
  if not KRConstantTimeEqual(C.IssuerKeyId, KRIssuerKeyId(ACaPublic)) then
  begin
    ADetail := 'certificate issued by another authority';
    Exit;
  end;
  if not KREd25519Verify(ACaPublic, Labelled(CERT_LABEL, Tbs), Sig) then
  begin
    ADetail := 'invalid certificate signature';
    Exit;
  end;
  if C.Kind <> AKind then
  begin
    ADetail := 'wrong certificate kind';
    Exit;
  end;
  if (C.Kind = kckDevice) and (C.SubjectId <> KRDeviceIdFromPublicKey(C.PublicKey)) then
  begin
    ADetail := 'device id does not match the device key';
    Exit;
  end;
  if ANow + KR_CERT_CLOCK_SKEW_SEC < C.NotBefore then
  begin
    AReason := kcrCertificateExpired;
    ADetail := 'certificate not yet valid';
    Exit;
  end;
  if ANow - KR_CERT_CLOCK_SKEW_SEC > C.NotAfter then
  begin
    AReason := kcrCertificateExpired;
    ADetail := 'certificate expired';
    Exit;
  end;
  if Assigned(ARevocation) and ARevocation.IsRevoked(C.Serial) then
  begin
    AReason := kcrCertificateRevoked;
    ADetail := Format('certificate %d revoked', [C.Serial]);
    Exit;
  end;
  AReason := kcrNone;
  Result := True;
end;

{ --- revocation --- }

function KRSignRevocationList(ASequence: QWord; AIssuedAt, ANextUpdate: Int64;
  const ASerials: array of QWord; const ACaPrivate: TBytes): TBytes;
var
  W: TKRWriter;
  Tbs: TBytes;
  I: Integer;
begin
  W := TKRWriter.Create;
  try
    WriteMagic(W, CRL_MAGIC);
    W.WriteU8(1);
    W.WriteU64(ASequence);
    W.WriteU64(QWord(AIssuedAt));
    W.WriteU64(QWord(ANextUpdate));
    W.WriteBytes(KRIssuerKeyId(KREd25519PublicFromPrivate(ACaPrivate)));
    W.WriteU32(Length(ASerials));
    for I := 0 to High(ASerials) do
      W.WriteU64(ASerials[I]);
    Tbs := W.ToBytes;
  finally
    W.Free;
  end;
  W := TKRWriter.Create;
  try
    W.WriteRaw(Tbs);
    W.WriteBytes(KREd25519Sign(ACaPrivate, Labelled(CRL_LABEL, Tbs)));
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

constructor TKRRevocationList.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FSerials := specialize THashSet<QWord>.Create;
end;

destructor TKRRevocationList.Destroy;
begin
  FSerials.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKRRevocationList.Update(const ARaw, ACaPublic: TBytes; out AReason: string): Boolean;
var
  R: TKRReader;
  Seq: QWord;
  IssuedAt, NextUpdate: Int64;
  N, I, TbsLen: Integer;
  Serials: array of QWord;
  Issuer, Sig: TBytes;
begin
  Result := False;
  AReason := '';
  if (Length(ARaw) < 16) or (Length(ARaw) > 16 * 1024 * 1024) then
  begin
    AReason := 'invalid size';
    Exit;
  end;
  R := TKRReader.Create(ARaw);
  try
    try
      if not ReadMagic(R, CRL_MAGIC) or (R.ReadU8 <> 1) then
      begin
        AReason := 'not a revocation list';
        Exit;
      end;
      Seq := R.ReadU64;
      IssuedAt := Int64(R.ReadU64);
      NextUpdate := Int64(R.ReadU64);
      Issuer := R.ReadBytes(KR_ISSUER_ID_SIZE);
      N := R.ReadU32;
      if Int64(N) * 8 > R.Remaining then
      begin
        AReason := 'truncated';
        Exit;
      end;
      SetLength(Serials, N);
      for I := 0 to N - 1 do
        Serials[I] := R.ReadU64;
      TbsLen := R.Position;
      Sig := R.ReadBytes(KR_ED25519_SIG_SIZE);
      if not R.Eof then
      begin
        AReason := 'trailing data';
        Exit;
      end;
    except
      on EKRProtocolError do
      begin
        AReason := 'malformed';
        Exit;
      end;
    end;
  finally
    R.Free;
  end;
  if not KRConstantTimeEqual(Issuer, KRIssuerKeyId(ACaPublic)) or
     not KREd25519Verify(ACaPublic, Labelled(CRL_LABEL, Copy(ARaw, 0, TbsLen)), Sig) then
  begin
    AReason := 'invalid signature';
    Exit;
  end;
  FLock.Enter;
  try
    if (FRaw <> nil) and (Seq <= FSequence) then
    begin
      AReason := 'not newer than the current list';
      Exit;
    end;
    FSerials.Clear;
    for I := 0 to N - 1 do
      FSerials.Add(Serials[I]);
    FSequence := Seq;
    FIssuedAt := IssuedAt;
    FNextUpdate := NextUpdate;
    FRaw := Copy(ARaw);
  finally
    FLock.Leave;
  end;
  Result := True;
end;

function TKRRevocationList.IsRevoked(ASerial: QWord): Boolean;
begin
  FLock.Enter;
  try
    Result := FSerials.Contains(ASerial);
  finally
    FLock.Leave;
  end;
end;

function TKRRevocationList.Sequence: QWord;
begin
  FLock.Enter;
  try
    Result := FSequence;
  finally
    FLock.Leave;
  end;
end;

function TKRRevocationList.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FSerials.Count;
  finally
    FLock.Leave;
  end;
end;

function TKRRevocationList.Raw: TBytes;
begin
  FLock.Enter;
  try
    Result := Copy(FRaw);
  finally
    FLock.Leave;
  end;
end;

{ --- nonce cache --- }

constructor TKRNonceCache.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FSeen := specialize TDictionary<string, Int64>.Create;
end;

destructor TKRNonceCache.Destroy;
begin
  FSeen.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKRNonceCache.CheckAndAdd(const ANonce: TBytes; ANow: Int64; AMaxAgeSec: Integer): Boolean;
var
  K: string;
  Old: specialize TList<string>;
  P: specialize TPair<string, Int64>;
begin
  K := KRToHex(ANonce);
  FLock.Enter;
  try
    // forget what is older than the acceptance window: a replay of it is
    // refused by the timestamp check anyway
    if FSeen.Count > 1000 then
    begin
      Old := specialize TList<string>.Create;
      try
        for P in FSeen do
          if ANow - P.Value > 2 * AMaxAgeSec then Old.Add(P.Key);
        for K in Old do FSeen.Remove(K);
      finally
        Old.Free;
      end;
      K := KRToHex(ANonce);
    end;
    Result := not FSeen.ContainsKey(K);
    if Result then FSeen.Add(K, ANow);
  finally
    FLock.Leave;
  end;
end;

{ --- registration proof --- }

function KRMakeRegistrationProof(const ACertificate, APrivate: TBytes; const ARequestedId: string;
  ANowMs: Int64): TBytes;
var
  W: TKRWriter;
  Tbs: TBytes;
begin
  W := TKRWriter.Create;
  try
    WriteMagic(W, REG_MAGIC);
    W.WriteBytes(ACertificate);
    W.WriteString(ARequestedId);
    W.WriteU64(QWord(ANowMs));
    W.WriteBytes(KRSecureRandom(16));
    Tbs := W.ToBytes;
  finally
    W.Free;
  end;
  W := TKRWriter.Create;
  try
    W.WriteRaw(Tbs);
    W.WriteBytes(KREd25519Sign(APrivate, Labelled(REG_LABEL, Tbs)));
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function KRVerifyRegistrationProof(const AProof: TBytes; const ARequestedId: string;
  const ACaPublic: TBytes; ANowMs: Int64; ARevocation: TKRRevocationList; ANonces: TKRNonceCache;
  out ADetail: string): Boolean;
var
  R: TKRReader;
  Cert, Nonce, Sig: TBytes;
  Id: string;
  T: Int64;
  TbsLen: Integer;
  C: TKRCertificate;
  Reason: TKRCloseReason;
begin
  Result := False;
  ADetail := 'malformed registration proof';
  if (Length(AProof) < 16) or (Length(AProof) > 2 * KR_MAX_CERTIFICATE) then Exit;
  R := TKRReader.Create(AProof);
  try
    try
      if not ReadMagic(R, REG_MAGIC) then Exit;
      Cert := R.ReadBytes(KR_MAX_CERTIFICATE);
      Id := R.ReadString(64);
      T := Int64(R.ReadU64);
      Nonce := R.ReadBytes(16);
      TbsLen := R.Position;
      Sig := R.ReadBytes(KR_ED25519_SIG_SIZE);
      if (Length(Nonce) <> 16) or not R.Eof then Exit;
    except
      on EKRProtocolError do Exit;
    end;
  finally
    R.Free;
  end;
  if Id <> ARequestedId then
  begin
    ADetail := 'proof made for another id';
    Exit;
  end;
  if not KRVerifyCertificate(Cert, ACaPublic, kckDevice, ANowMs div 1000, ARevocation, C,
     Reason, ADetail) then Exit;
  if C.SubjectId <> ARequestedId then
  begin
    ADetail := 'certificate issued for another id';
    Exit;
  end;
  if Abs(ANowMs - T) > Int64(KR_REG_MAX_AGE_SEC) * 1000 then
  begin
    ADetail := 'registration proof too old or clock skew';
    Exit;
  end;
  if not KREd25519Verify(C.PublicKey, Labelled(REG_LABEL, Copy(AProof, 0, TbsLen)), Sig) then
  begin
    ADetail := 'invalid registration signature';
    Exit;
  end;
  if Assigned(ANonces) and not ANonces.CheckAndAdd(Nonce, ANowMs div 1000, KR_REG_MAX_AGE_SEC) then
  begin
    ADetail := 'replayed registration proof';
    Exit;
  end;
  ADetail := '';
  Result := True;
end;

end.
