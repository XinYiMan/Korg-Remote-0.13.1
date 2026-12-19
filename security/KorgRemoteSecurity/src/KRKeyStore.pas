{ KorgRemoteSecurity - protected storage of private keys and credential
  files (docs/ARCHITECTURE.md §7.6).

  Protected key file:
    "KRK1" u8 version(1) u32 iterations u32 memoryKB u8 parallelism
    bytes salt(16) bytes iv(16) bytes ciphertext bytes tag(32)
  K = Argon2id(secret, salt, iterations, memory, parallelism, 32)
  encKey || macKey = HKDF-SHA256(K, salt, "KR-KEYSTORE-V1", 64)
  ciphertext = AES-256-CTR(encKey, iv, private key)
  tag = HMAC-SHA256(macKey, every byte before the tag)  (Encrypt-then-MAC)
  The secret is the operator's password, or for a device the machine secret
  (a random file readable only by its owner).

  Text files: the CA public key is stored as hexadecimal; certificates
  (*.krc) and revocation lists (*.krl) are binary. }
unit KRKeyStore;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, KRTypes, KRBinary, KRCrypto, KRCertificates;

type
  TKRKdfParams = record
    Iterations: LongWord;
    MemoryKB: LongWord;
    Parallelism: Byte;
  end;

  { Everything a manager needs to authenticate itself and its peers. }
  TKRCredentials = record
    CaPublicKey: TBytes;
    Certificate: TBytes;          // raw, signed by the CA
    Cert: TKRCertificate;         // decoded
    PrivateKey: TBytes;           // Ed25519 seed of Cert.PublicKey
  end;

function KRDefaultKdfParams: TKRKdfParams;
{ Encrypts APrivate with ASecret. }
function KRProtectKey(const APrivate, ASecret: TBytes; const AParams: TKRKdfParams): TBytes;
{ False on a wrong secret or a damaged file (the tag does not match). }
function KRUnprotectKey(const AData, ASecret: TBytes; out APrivate: TBytes): Boolean;

procedure KRSaveProtectedKey(const AFileName: string; const APrivate, ASecret: TBytes;
  const AParams: TKRKdfParams);
function KRLoadProtectedKey(const AFileName: string; const ASecret: TBytes; out APrivate: TBytes): Boolean;

{ Random 32-byte secret in AFileName, created at the first call with
  permissions 0600 (owner only) on Unix. }
function KRLoadOrCreateMachineSecret(const AFileName: string): TBytes;

{ The device key of this computer: loaded from AKeyFile, or generated at
  the first call and protected with the machine secret (ASecretFile). The
  private key never leaves the computer: only its public key is exported
  for the company CA. }
function KRLoadOrCreateDeviceKey(const AKeyFile, ASecretFile: string; out APublic: TBytes): TBytes;

procedure KRSaveBytes(const AFileName: string; const AData: TBytes; APrivate: Boolean = False);
function KRLoadBytes(const AFileName: string): TBytes;
procedure KRSavePublicKey(const AFileName: string; const AKey: TBytes);
function KRLoadPublicKey(const AFileName: string): TBytes;

{ Loads and checks credentials: the certificate must be valid for ACaPublic
  at ANow, of kind AKind, and match the private key. Raises EKRCrypto with a
  readable message otherwise. }
function KRBuildCredentials(const ACaPublic, ACertificate, APrivate: TBytes; AKind: TKRCertKind;
  ANow: Int64): TKRCredentials;
function KRCredentialsValid(const C: TKRCredentials): Boolean;

implementation

{$IFDEF UNIX}
uses
  BaseUnix;
{$ENDIF}

const
  KEY_MAGIC: array[0..3] of Char = 'KRK1';
  KEY_INFO = 'KR-KEYSTORE-V1';

function KRDefaultKdfParams: TKRKdfParams;
begin
  Result.Iterations := 3;
  Result.MemoryKB := 64 * 1024;   // 64 MiB
  Result.Parallelism := 1;
end;

procedure DeriveKeys(const ASecret, ASalt: TBytes; const P: TKRKdfParams; out AEnc, AMac: TBytes);
var
  K, Both: TBytes;
begin
  K := KRArgon2id(ASecret, ASalt, P.Iterations, P.MemoryKB, P.Parallelism, 32);
  Both := KRHkdfSha256(K, ASalt, KRBytesOf(KEY_INFO), 64);
  AEnc := Copy(Both, 0, 32);
  AMac := Copy(Both, 32, 32);
  KRWipe(K);
  KRWipe(Both);
end;

function KRProtectKey(const APrivate, ASecret: TBytes; const AParams: TKRKdfParams): TBytes;
var
  W: TKRWriter;
  Salt, Iv, Enc, Mac, Body: TBytes;
  I: Integer;
begin
  if Length(ASecret) = 0 then raise EKRCrypto.Create('empty secret');
  Salt := KRSecureRandom(16);
  Iv := KRSecureRandom(16);
  DeriveKeys(ASecret, Salt, AParams, Enc, Mac);
  W := TKRWriter.Create;
  try
    for I := 0 to 3 do W.WriteU8(Ord(KEY_MAGIC[I]));
    W.WriteU8(1);
    W.WriteU32(AParams.Iterations);
    W.WriteU32(AParams.MemoryKB);
    W.WriteU8(AParams.Parallelism);
    W.WriteBytes(Salt);
    W.WriteBytes(Iv);
    W.WriteBytes(KRAes256Ctr(Enc, Iv, APrivate));
    Body := W.ToBytes;
  finally
    W.Free;
  end;
  W := TKRWriter.Create;
  try
    W.WriteRaw(Body);
    W.WriteBytes(KRHmacSha256(Mac, Body));
    Result := W.ToBytes;
  finally
    W.Free;
  end;
  KRWipe(Enc);
  KRWipe(Mac);
end;

function KRUnprotectKey(const AData, ASecret: TBytes; out APrivate: TBytes): Boolean;
var
  R: TKRReader;
  P: TKRKdfParams;
  Salt, Iv, Ct, Tag, Enc, Mac: TBytes;
  I, BodyLen: Integer;
begin
  Result := False;
  APrivate := nil;
  R := TKRReader.Create(AData);
  try
    try
      for I := 0 to 3 do
        if R.ReadU8 <> Ord(KEY_MAGIC[I]) then Exit;
      if R.ReadU8 <> 1 then Exit;
      P.Iterations := R.ReadU32;
      P.MemoryKB := R.ReadU32;
      P.Parallelism := R.ReadU8;
      Salt := R.ReadBytes(64);
      Iv := R.ReadBytes(16);
      Ct := R.ReadBytes(1024);
      BodyLen := R.Position;
      Tag := R.ReadBytes(32);
      if (Length(Iv) <> 16) or (Length(Tag) <> 32) or not R.Eof then Exit;
      // refuse parameters that would make loading a file a denial of service
      if (P.Iterations < 1) or (P.Iterations > 20) or (P.MemoryKB > 1024 * 1024) or
         (P.Parallelism < 1) or (P.Parallelism > 16) then Exit;
    except
      on EKRProtocolError do Exit;
    end;
  finally
    R.Free;
  end;
  try
    DeriveKeys(ASecret, Salt, P, Enc, Mac);
  except
    on EKRCrypto do Exit;
  end;
  try
    if not KRConstantTimeEqual(KRHmacSha256(Mac, Copy(AData, 0, BodyLen)), Tag) then Exit;
    APrivate := KRAes256Ctr(Enc, Iv, Ct);
    Result := True;
  finally
    KRWipe(Enc);
    KRWipe(Mac);
  end;
end;

procedure KRSaveBytes(const AFileName: string; const AData: TBytes; APrivate: Boolean);
var
  F: TFileStream;
begin
  ForceDirectories(ExtractFileDir(ExpandFileName(AFileName)));
  F := TFileStream.Create(AFileName, fmCreate);
  try
    {$IFDEF UNIX}
    if APrivate then fpChmod(AFileName, &600);
    {$ENDIF}
    if Length(AData) > 0 then F.WriteBuffer(AData[0], Length(AData));
  finally
    F.Free;
  end;
end;

function KRLoadBytes(const AFileName: string): TBytes;
var
  F: TFileStream;
begin
  Result := nil;
  F := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    if F.Size > 64 * 1024 * 1024 then raise EKRCrypto.Create('file too large: ' + AFileName);
    SetLength(Result, F.Size);
    if F.Size > 0 then F.ReadBuffer(Result[0], F.Size);
  finally
    F.Free;
  end;
end;

procedure KRSaveProtectedKey(const AFileName: string; const APrivate, ASecret: TBytes;
  const AParams: TKRKdfParams);
begin
  KRSaveBytes(AFileName, KRProtectKey(APrivate, ASecret, AParams), True);
end;

function KRLoadProtectedKey(const AFileName: string; const ASecret: TBytes; out APrivate: TBytes): Boolean;
begin
  Result := KRUnprotectKey(KRLoadBytes(AFileName), ASecret, APrivate);
end;

function KRLoadOrCreateMachineSecret(const AFileName: string): TBytes;
var
  B: TBytes;
  S: string;
begin
  if FileExists(AFileName) then
  begin
    B := KRLoadBytes(AFileName);
    SetLength(S, Length(B));
    if Length(B) > 0 then Move(B[0], S[1], Length(B));
    if not KRFromHex(Trim(S), Result) or (Length(Result) <> 32) then
      raise EKRCrypto.Create('damaged machine secret: ' + AFileName);
    Exit;
  end;
  Result := KRSecureRandom(32);
  KRSaveBytes(AFileName, KRBytesOf(KRToHex(Result) + LineEnding), True);
end;

function KRLoadOrCreateDeviceKey(const AKeyFile, ASecretFile: string; out APublic: TBytes): TBytes;
var
  Secret: TBytes;
begin
  Secret := KRLoadOrCreateMachineSecret(ASecretFile);
  try
    if FileExists(AKeyFile) then
    begin
      if not KRLoadProtectedKey(AKeyFile, Secret, Result) then
        raise EKRCrypto.Create('device key cannot be opened with this machine secret: ' + AKeyFile);
    end
    else
    begin
      KREd25519NewKeyPair(Result, APublic);
      KRSaveProtectedKey(AKeyFile, Result, Secret, KRDefaultKdfParams);
    end;
    APublic := KREd25519PublicFromPrivate(Result);
  finally
    KRWipe(Secret);
  end;
end;

procedure KRSavePublicKey(const AFileName: string; const AKey: TBytes);
begin
  KRSaveBytes(AFileName, KRBytesOf(KRToHex(AKey) + LineEnding));
end;

function KRLoadPublicKey(const AFileName: string): TBytes;
var
  B: TBytes;
  S: string;
begin
  B := KRLoadBytes(AFileName);
  SetLength(S, Length(B));
  if Length(B) > 0 then Move(B[0], S[1], Length(B));
  if not KRFromHex(Trim(S), Result) or (Length(Result) <> KR_ED25519_PUBLIC_SIZE) then
    raise EKRCrypto.Create('not a public key: ' + AFileName);
end;

function KRBuildCredentials(const ACaPublic, ACertificate, APrivate: TBytes; AKind: TKRCertKind;
  ANow: Int64): TKRCredentials;
var
  Reason: TKRCloseReason;
  Detail: string;
begin
  Result := Default(TKRCredentials);
  if Length(ACaPublic) <> KR_ED25519_PUBLIC_SIZE then
    raise EKRCrypto.Create('invalid CA public key');
  if not KRVerifyCertificate(ACertificate, ACaPublic, AKind, ANow, nil, Result.Cert, Reason, Detail) then
    raise EKRCrypto.Create('own certificate refused: ' + Detail);
  if not KRConstantTimeEqual(KREd25519PublicFromPrivate(APrivate), Result.Cert.PublicKey) then
    raise EKRCrypto.Create('the private key does not belong to the certificate');
  Result.CaPublicKey := Copy(ACaPublic);
  Result.Certificate := Copy(ACertificate);
  Result.PrivateKey := Copy(APrivate);
end;

function KRCredentialsValid(const C: TKRCredentials): Boolean;
begin
  Result := (Length(C.CaPublicKey) = KR_ED25519_PUBLIC_SIZE) and (Length(C.Certificate) > 0) and
    (Length(C.PrivateKey) = KR_ED25519_PRIVATE_SIZE);
end;

end.
