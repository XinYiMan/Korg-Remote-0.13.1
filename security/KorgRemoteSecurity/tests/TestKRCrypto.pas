{ KorgRemoteSecurity - primitives against the published test vectors. }
unit TestKRCrypto;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpcunit, testregistry, KRCrypto;

type
  TTestKRCrypto = class(TTestCase)
  private
    function H(const S: string): TBytes;
    procedure Eq(const AName, AExpectedHex: string; const AActual: TBytes);
  published
    procedure TestSha256;
    procedure TestHmacRfc4231;
    procedure TestHkdfRfc5869;
    procedure TestAesCtrSp80038a;
    procedure TestX25519Rfc7748;
    procedure TestX25519RandomAgreement;
    procedure TestEd25519Rfc8032;
    procedure TestEd25519RejectsTampering;
    procedure TestArgon2idRfc9106;
    procedure TestHelpers;
    procedure TestRandom;
  end;

implementation

function TTestKRCrypto.H(const S: string): TBytes;
begin
  AssertTrue('hex ' + S, KRFromHex(S, Result));
end;

procedure TTestKRCrypto.Eq(const AName, AExpectedHex: string; const AActual: TBytes);
begin
  AssertEquals(AName, LowerCase(AExpectedHex), KRToHex(AActual));
end;

procedure TTestKRCrypto.TestSha256;
begin
  Eq('SHA-256("abc")', 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    KRSha256(KRBytesOf('abc')));
  Eq('SHA-256("")', 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    KRSha256(nil));
end;

procedure TTestKRCrypto.TestHmacRfc4231;
begin
  // test case 1
  Eq('RFC 4231 #1', 'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7',
    KRHmacSha256(H('0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b'), KRBytesOf('Hi There')));
  // test case 2
  Eq('RFC 4231 #2', '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
    KRHmacSha256(KRBytesOf('Jefe'), KRBytesOf('what do ya want for nothing?')));
end;

procedure TTestKRCrypto.TestHkdfRfc5869;
begin
  // A.1
  Eq('RFC 5869 A.1', '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865',
    KRHkdfSha256(H('0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b'), H('000102030405060708090a0b0c'),
      H('f0f1f2f3f4f5f6f7f8f9'), 42));
  // A.3 (empty salt and info)
  Eq('RFC 5869 A.3', '8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8',
    KRHkdfSha256(H('0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b'), nil, nil, 42));
end;

procedure TTestKRCrypto.TestAesCtrSp80038a;
var
  Key, Iv, Pt: TBytes;
begin
  // NIST SP 800-38A F.5.5 CTR-AES256.Encrypt (and F.5.6 decrypt = same)
  Key := H('603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4');
  Iv := H('f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff');
  Pt := H('6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51' +
          '30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710');
  Eq('SP 800-38A F.5.5', '601ec313775789a5b7a7f504bbf3d228f443e3ca4d62b59aca84e990cacaf5c5' +
    '2b0930daa23de94ce87017ba2d84988ddfc9c58db67aada613c2dd08457941a6', KRAes256Ctr(Key, Iv, Pt));
  Eq('decrypt', KRToHex(Pt), KRAes256Ctr(Key, Iv, KRAes256Ctr(Key, Iv, Pt)));
  // a partial block works (stream mode)
  AssertEquals(5, Length(KRAes256Ctr(Key, Iv, H('0102030405'))));
end;

procedure TTestKRCrypto.TestX25519Rfc7748;
var
  APriv, BPriv: TBytes;
begin
  // RFC 7748 section 6.1
  APriv := H('77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a');
  BPriv := H('5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb');
  Eq('Alice public', '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a',
    KRX25519PublicFromPrivate(APriv));
  Eq('Bob public', 'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f',
    KRX25519PublicFromPrivate(BPriv));
  Eq('shared', '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742',
    KRX25519Shared(APriv, H('de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f')));
end;

procedure TTestKRCrypto.TestX25519RandomAgreement;
var
  A1, A2, B1, B2: TBytes;
  Raised: Boolean;
begin
  KRX25519NewKeyPair(A1, A2);
  KRX25519NewKeyPair(B1, B2);
  AssertEquals(KRToHex(KRX25519Shared(A1, B2)), KRToHex(KRX25519Shared(B1, A2)));
  Raised := False;
  try
    KRX25519Shared(A1, H(StringOfChar('0', 64))); // all-zero (low order) public key
  except
    on EKRCrypto do Raised := True;
  end;
  AssertTrue('low-order key refused', Raised);
end;

procedure TTestKRCrypto.TestEd25519Rfc8032;
var
  Sk1, Sk2: TBytes;
begin
  // RFC 8032 section 7.1, TEST 1 (empty message) and TEST 2 (one byte)
  Sk1 := H('9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60');
  Eq('TEST 1 public', 'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a',
    KREd25519PublicFromPrivate(Sk1));
  Eq('TEST 1 signature', 'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b',
    KREd25519Sign(Sk1, nil));
  Sk2 := H('4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb');
  Eq('TEST 2 public', '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c',
    KREd25519PublicFromPrivate(Sk2));
  Eq('TEST 2 signature', '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00',
    KREd25519Sign(Sk2, H('72')));
  AssertTrue('TEST 2 verifies', KREd25519Verify(KREd25519PublicFromPrivate(Sk2), H('72'),
    KREd25519Sign(Sk2, H('72'))));
end;

procedure TTestKRCrypto.TestEd25519RejectsTampering;
var
  Sk, Pk, Sig, Msg: TBytes;
begin
  KREd25519NewKeyPair(Sk, Pk);
  Msg := KRBytesOf('Korg Remote');
  Sig := KREd25519Sign(Sk, Msg);
  AssertTrue(KREd25519Verify(Pk, Msg, Sig));
  Msg[0] := Msg[0] xor 1;
  AssertFalse('modified message', KREd25519Verify(Pk, Msg, Sig));
  Msg[0] := Msg[0] xor 1;
  Sig[10] := Sig[10] xor $80;
  AssertFalse('modified signature', KREd25519Verify(Pk, Msg, Sig));
  AssertFalse('short signature', KREd25519Verify(Pk, Msg, Copy(Sig, 0, 63)));
  AssertFalse('garbage public key', KREd25519Verify(KRSecureRandom(31), Msg, Sig));
end;

procedure TTestKRCrypto.TestArgon2idRfc9106;
begin
  // RFC 9106 section 5.3 (Argon2id, t=3, m=32 KiB, p=4)
  Eq('RFC 9106 5.3', '0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659',
    KRArgon2idFull(H(StringOfChar('0', 0) + '0101010101010101010101010101010101010101010101010101010101010101'),
      H('02020202020202020202020202020202'), H('0303030303030303'), H('040404040404040404040404'),
      3, 32, 4, 32));
end;

procedure TTestKRCrypto.TestHelpers;
var
  B: TBytes;
begin
  AssertTrue(KRConstantTimeEqual(H('0102'), H('0102')));
  AssertFalse(KRConstantTimeEqual(H('0102'), H('0103')));
  AssertFalse(KRConstantTimeEqual(H('0102'), H('010203')));
  AssertFalse(KRFromHex('0g', B));
  AssertFalse(KRFromHex('123', B));
  B := H('aabb');
  KRWipe(B);
  AssertEquals(0, Length(B));
  AssertEquals('0102aa', KRToHex(KRConcat([H('01'), nil, H('02aa')])));
end;

procedure TTestKRCrypto.TestRandom;
var
  A, B: TBytes;
begin
  A := KRSecureRandom(32);
  B := KRSecureRandom(32);
  AssertEquals(32, Length(A));
  AssertFalse(KRConstantTimeEqual(A, B));
end;

initialization
  RegisterTest(TTestKRCrypto);
end.
