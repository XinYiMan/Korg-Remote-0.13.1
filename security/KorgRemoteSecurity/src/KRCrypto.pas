{ KorgRemoteSecurity - cryptographic primitives (docs/ARCHITECTURE.md §7.1).

  Thin wrappers over CryptoLib4Pascal (Xor-el, MIT), the only place where
  Korg Remote touches the library. No algorithm is implemented here:
    X25519 (RFC 7748), Ed25519 (RFC 8032), SHA-256, HMAC-SHA256 (RFC 2104),
    HKDF-SHA256 (RFC 5869), AES-256-CTR (NIST SP 800-38A), Argon2id
    (RFC 9106), TSecureRandom.
  Every function is verified against the published test vectors
  (tests/TestKRCrypto.pas). Functions raise EKRCrypto on invalid input;
  verification functions return False instead of raising. All functions are
  thread-safe (new engine objects per call; the shared random generator is
  locked). }
unit KRCrypto;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, SyncObjs;

const
  KR_X25519_SIZE = 32;
  KR_ED25519_PRIVATE_SIZE = 32;  // RFC 8032 seed
  KR_ED25519_PUBLIC_SIZE = 32;
  KR_ED25519_SIG_SIZE = 64;
  KR_SHA256_SIZE = 32;
  KR_AES256_KEY_SIZE = 32;
  KR_AES_BLOCK = 16;

type
  EKRCrypto = class(Exception);

function KRSecureRandom(ACount: Integer): TBytes;

function KRSha256(const AData: TBytes): TBytes;
{ SHA-256 of data that arrives in pieces (files). }
type
  IKRSha256 = interface
    procedure Update(const AData: TBytes; ACount: Integer);
    function Final: TBytes;
  end;
function KRNewSha256: IKRSha256;
function KRHmacSha256(const AKey, AData: TBytes): TBytes;
function KRHkdfSha256(const AIkm, ASalt, AInfo: TBytes; ALength: Integer): TBytes;
{ Encrypts or decrypts (same operation). AIv: 16 bytes, the initial counter block. }
function KRAes256Ctr(const AKey, AIv, AData: TBytes): TBytes;

procedure KRX25519NewKeyPair(out APrivate, APublic: TBytes);
function KRX25519PublicFromPrivate(const APrivate: TBytes): TBytes;
{ Raises EKRCrypto when the result is all zero (low-order peer key). }
function KRX25519Shared(const APrivate, APeerPublic: TBytes): TBytes;

procedure KREd25519NewKeyPair(out APrivate, APublic: TBytes);
function KREd25519PublicFromPrivate(const APrivate: TBytes): TBytes;
function KREd25519Sign(const APrivate, AMessage: TBytes): TBytes;
function KREd25519Verify(const APublic, AMessage, ASignature: TBytes): Boolean;

{ Argon2id, version 1.3. AMemoryKB in KiB. }
function KRArgon2id(const APassword, ASalt: TBytes; AIterations, AMemoryKB, AParallelism,
  ALength: Integer): TBytes;
{ Full form (RFC 9106 test vectors use a secret and associated data). }
function KRArgon2idFull(const APassword, ASalt, ASecret, AAssociated: TBytes; AIterations,
  AMemoryKB, AParallelism, ALength: Integer): TBytes;

function KRConstantTimeEqual(const A, B: TBytes): Boolean;
procedure KRWipe(var B: TBytes);
function KRToHex(const B: TBytes): string;
function KRFromHex(const S: string; out B: TBytes): Boolean;
function KRBytesOf(const S: RawByteString): TBytes;
function KRConcat(const Parts: array of TBytes): TBytes;

implementation

uses
  ClpISecureRandom, ClpSecureRandom,
  ClpIDigest, ClpDigestUtilities,
  ClpIMac, ClpHMac,
  ClpIHkdfParameters, ClpHkdfParameters, ClpIHkdfBytesGenerator, ClpHkdfBytesGenerator,
  ClpIBufferedCipher, ClpCipherUtilities,
  ClpIKeyParameter, ClpKeyParameter, ClpIParametersWithIV, ClpParametersWithIV,
  ClpICipherParameters,
  ClpIX25519PrivateKeyParameters, ClpX25519PrivateKeyParameters,
  ClpIX25519PublicKeyParameters, ClpX25519PublicKeyParameters,
  ClpIX25519Agreement, ClpX25519Agreement,
  ClpIEd25519, ClpEd25519,
  ClpIEd25519PrivateKeyParameters, ClpEd25519PrivateKeyParameters,
  ClpIEd25519PublicKeyParameters, ClpEd25519PublicKeyParameters,
  ClpISigner, ClpIEd25519Signer, ClpEd25519Signer,
  ClpIArgon2ParametersGenerator, ClpArgon2ParametersGenerator;

var
  GRandomLock: TCriticalSection;
  GRandom: ISecureRandom;

function Need(const B: TBytes; ASize: Integer; const AWhat: string): TBytes;
begin
  if Length(B) <> ASize then
    raise EKRCrypto.CreateFmt('%s must be %d bytes', [AWhat, ASize]);
  Result := B;
end;

function KRSecureRandom(ACount: Integer): TBytes;
begin
  Result := nil;
  SetLength(Result, ACount);
  if ACount = 0 then Exit;
  GRandomLock.Enter;
  try
    if GRandom = nil then
      GRandom := TSecureRandom.Create();
    GRandom.NextBytes(Result);
  finally
    GRandomLock.Leave;
  end;
end;

function KRSha256(const AData: TBytes): TBytes;
var
  D: IDigest;
begin
  D := TDigestUtilities.GetDigest('SHA-256');
  Result := nil;
  SetLength(Result, D.GetDigestSize);
  if Length(AData) > 0 then
    D.BlockUpdate(AData, 0, Length(AData));
  D.DoFinal(Result, 0);
end;

type
  TKRSha256 = class(TInterfacedObject, IKRSha256)
  private
    FDigest: IDigest;
  public
    constructor Create;
    procedure Update(const AData: TBytes; ACount: Integer);
    function Final: TBytes;
  end;

constructor TKRSha256.Create;
begin
  inherited Create;
  FDigest := TDigestUtilities.GetDigest('SHA-256');
end;

procedure TKRSha256.Update(const AData: TBytes; ACount: Integer);
begin
  if ACount > 0 then FDigest.BlockUpdate(AData, 0, ACount);
end;

function TKRSha256.Final: TBytes;
begin
  Result := nil;
  SetLength(Result, FDigest.GetDigestSize);
  FDigest.DoFinal(Result, 0);
end;

function KRNewSha256: IKRSha256;
begin
  Result := TKRSha256.Create;
end;

function KRHmacSha256(const AKey, AData: TBytes): TBytes;
var
  M: IMac;
begin
  if Length(AKey) = 0 then raise EKRCrypto.Create('empty HMAC key');
  M := THMac.Create(TDigestUtilities.GetDigest('SHA-256'));
  M.Init(TKeyParameter.Create(AKey) as IKeyParameter);
  if Length(AData) > 0 then
    M.BlockUpdate(AData, 0, Length(AData));
  Result := nil;
  SetLength(Result, M.GetMacSize);
  M.DoFinal(Result, 0);
end;

function KRHkdfSha256(const AIkm, ASalt, AInfo: TBytes; ALength: Integer): TBytes;
var
  G: IHkdfBytesGenerator;
begin
  if (ALength <= 0) or (ALength > 255 * 32) then
    raise EKRCrypto.Create('invalid HKDF output length');
  G := THkdfBytesGenerator.Create(TDigestUtilities.GetDigest('SHA-256'));
  G.Init(THkdfParameters.Create(AIkm, ASalt, AInfo) as IHkdfParameters);
  Result := nil;
  SetLength(Result, ALength);
  G.GenerateBytes(Result, 0, ALength);
end;

function KRAes256Ctr(const AKey, AIv, AData: TBytes): TBytes;
var
  C: IBufferedCipher;
begin
  Need(AKey, KR_AES256_KEY_SIZE, 'AES key');
  Need(AIv, KR_AES_BLOCK, 'AES-CTR IV');
  if Length(AData) = 0 then Exit(nil);
  C := TCipherUtilities.GetCipher('AES/CTR/NOPADDING');
  C.Init(True, TParametersWithIV.Create(TKeyParameter.Create(AKey) as IKeyParameter, AIv)
    as IParametersWithIV);
  Result := C.DoFinal(AData);
end;

{ --- X25519 --- }

procedure KRX25519NewKeyPair(out APrivate, APublic: TBytes);
var
  P: IX25519PrivateKeyParameters;
begin
  APrivate := KRSecureRandom(KR_X25519_SIZE);
  P := TX25519PrivateKeyParameters.Create(APrivate, 0);
  APublic := P.GeneratePublicKey.GetEncoded;
end;

function KRX25519PublicFromPrivate(const APrivate: TBytes): TBytes;
var
  P: IX25519PrivateKeyParameters;
begin
  Need(APrivate, KR_X25519_SIZE, 'X25519 private key');
  P := TX25519PrivateKeyParameters.Create(APrivate, 0);
  Result := P.GeneratePublicKey.GetEncoded;
end;

function KRX25519Shared(const APrivate, APeerPublic: TBytes): TBytes;
var
  A: IX25519Agreement;
  I: Integer;
  Acc: Byte;
begin
  Need(APrivate, KR_X25519_SIZE, 'X25519 private key');
  Need(APeerPublic, KR_X25519_SIZE, 'X25519 public key');
  A := TX25519Agreement.Create();
  A.Init(TX25519PrivateKeyParameters.Create(APrivate, 0) as IX25519PrivateKeyParameters);
  Result := nil;
  SetLength(Result, A.AgreementSize);
  try
    A.CalculateAgreement(TX25519PublicKeyParameters.Create(APeerPublic, 0)
      as IX25519PublicKeyParameters, Result, 0);
  except
    on E: Exception do
      raise EKRCrypto.Create('X25519 agreement failed: ' + E.Message);
  end;
  Acc := 0;
  for I := 0 to High(Result) do Acc := Acc or Result[I];
  if Acc = 0 then
    raise EKRCrypto.Create('X25519: low-order peer key');
end;

{ --- Ed25519 --- }

procedure KREd25519NewKeyPair(out APrivate, APublic: TBytes);
begin
  APrivate := KRSecureRandom(KR_ED25519_PRIVATE_SIZE);
  APublic := KREd25519PublicFromPrivate(APrivate);
end;

function KREd25519PublicFromPrivate(const APrivate: TBytes): TBytes;
var
  P: IEd25519PrivateKeyParameters;
begin
  Need(APrivate, KR_ED25519_PRIVATE_SIZE, 'Ed25519 private key');
  P := TEd25519PrivateKeyParameters.Create(TEd25519.Create() as IEd25519, APrivate, 0);
  Result := P.GeneratePublicKey.GetEncoded;
end;

function KREd25519Sign(const APrivate, AMessage: TBytes): TBytes;
var
  S: ISigner;
begin
  Need(APrivate, KR_ED25519_PRIVATE_SIZE, 'Ed25519 private key');
  S := TEd25519Signer.Create(TEd25519.Create() as IEd25519) as IEd25519Signer;
  S.Init(True, TEd25519PrivateKeyParameters.Create(TEd25519.Create() as IEd25519, APrivate, 0)
    as IEd25519PrivateKeyParameters);
  if Length(AMessage) > 0 then
    S.BlockUpdate(AMessage, 0, Length(AMessage));
  Result := S.GenerateSignature;
end;

function KREd25519Verify(const APublic, AMessage, ASignature: TBytes): Boolean;
var
  S: ISigner;
begin
  Result := False;
  if (Length(APublic) <> KR_ED25519_PUBLIC_SIZE) or (Length(ASignature) <> KR_ED25519_SIG_SIZE) then
    Exit;
  try
    S := TEd25519Signer.Create(TEd25519.Create() as IEd25519) as IEd25519Signer;
    S.Init(False, TEd25519PublicKeyParameters.Create(APublic, 0) as IEd25519PublicKeyParameters);
    if Length(AMessage) > 0 then
      S.BlockUpdate(AMessage, 0, Length(AMessage));
    Result := S.VerifySignature(ASignature);
  except
    Result := False; // malformed public key or signature
  end;
end;

{ --- Argon2id --- }

function KRArgon2id(const APassword, ASalt: TBytes; AIterations, AMemoryKB, AParallelism,
  ALength: Integer): TBytes;
begin
  Result := KRArgon2idFull(APassword, ASalt, nil, nil, AIterations, AMemoryKB, AParallelism, ALength);
end;

function KRArgon2idFull(const APassword, ASalt, ASecret, AAssociated: TBytes; AIterations,
  AMemoryKB, AParallelism, ALength: Integer): TBytes;
var
  G: IArgon2ParametersGenerator;
begin
  if (Length(ASalt) < 8) or (AIterations < 1) or (AMemoryKB < 8 * AParallelism) or
     (AParallelism < 1) or (ALength < 4) then
    raise EKRCrypto.Create('invalid Argon2 parameters');
  G := TArgon2ParametersGenerator.Create();
  try
    G.Init(TCryptoLibArgon2Type.Argon2ID, TCryptoLibArgon2Version.Argon2Version13, APassword,
      ASalt, ASecret, AAssociated, AIterations, AMemoryKB, AParallelism,
      TCryptoLibArgon2MemoryCostType.MemoryAsKB);
    Result := Copy((G.GenerateDerivedMacParameters(ALength * 8) as IKeyParameter).GetKey());
  finally
    G.Clear();
  end;
end;

{ --- helpers --- }

function KRConstantTimeEqual(const A, B: TBytes): Boolean;
var
  I: Integer;
  D: Byte;
begin
  if Length(A) <> Length(B) then Exit(False);
  D := 0;
  for I := 0 to High(A) do
    D := D or (A[I] xor B[I]);
  Result := D = 0;
end;

procedure KRWipe(var B: TBytes);
begin
  if Length(B) > 0 then
    FillChar(B[0], Length(B), 0);
  B := nil;
end;

function KRToHex(const B: TBytes): string;
const
  H: array[0..15] of Char = '0123456789abcdef';
var
  I: Integer;
begin
  SetLength(Result, Length(B) * 2);
  for I := 0 to High(B) do
  begin
    Result[I * 2 + 1] := H[B[I] shr 4];
    Result[I * 2 + 2] := H[B[I] and 15];
  end;
end;

function KRFromHex(const S: string; out B: TBytes): Boolean;
var
  I, V: Integer;
  T: string;
begin
  B := nil;
  T := Trim(S);
  Result := (Length(T) mod 2) = 0;
  if not Result then Exit;
  SetLength(B, Length(T) div 2);
  for I := 0 to High(B) do
  begin
    if not TryStrToInt('$' + Copy(T, I * 2 + 1, 2), V) then
    begin
      B := nil;
      Exit(False);
    end;
    B[I] := V;
  end;
end;

function KRBytesOf(const S: RawByteString): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then Move(S[1], Result[0], Length(S));
end;

function KRConcat(const Parts: array of TBytes): TBytes;
var
  I, N, P: Integer;
begin
  N := 0;
  for I := 0 to High(Parts) do Inc(N, Length(Parts[I]));
  Result := nil;
  SetLength(Result, N);
  P := 0;
  for I := 0 to High(Parts) do
    if Length(Parts[I]) > 0 then
    begin
      Move(Parts[I][0], Result[P], Length(Parts[I]));
      Inc(P, Length(Parts[I]));
    end;
end;

initialization
  GRandomLock := TCriticalSection.Create;

finalization
  GRandom := nil;
  GRandomLock.Free;

end.
