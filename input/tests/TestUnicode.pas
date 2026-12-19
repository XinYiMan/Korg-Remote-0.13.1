unit TestUnicode;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  SysUtils, fpcunit, testregistry, KorgInputUnicode;

type
  TTestUnicode = class(TTestCase)
  published
    procedure TestDecodeValid;
    procedure TestDecodeInvalid;
    procedure TestEncodeRoundTrip;
    procedure TestUTF16Surrogates;
    procedure TestGraphemes;
  end;

implementation

procedure TTestUnicode.TestDecodeValid;
var
  C: TKICodePoints;
begin
  AssertTrue(KIUTF8Decode('aè€😀', C));
  AssertEquals(4, Length(C));
  AssertEquals(Ord('a'), C[0]);
  AssertEquals($E8, C[1]);
  AssertEquals($20AC, C[2]);
  AssertEquals($1F600, C[3]);
end;

procedure TTestUnicode.TestDecodeInvalid;
var
  C: TKICodePoints;
begin
  AssertFalse('overlong', KIUTF8Decode(#$C0#$80, C));
  AssertFalse('overlong 3', KIUTF8Decode(#$E0#$80#$AF, C));
  AssertFalse('surrogate', KIUTF8Decode(#$ED#$A0#$80, C));
  AssertFalse('truncated', KIUTF8Decode(#$E2#$82, C));
  AssertFalse('bad continuation', KIUTF8Decode(#$E2#$41#$AC, C));
  AssertFalse('> U+10FFFF', KIUTF8Decode(#$F4#$90#$80#$80, C));
  AssertFalse('stray continuation', KIUTF8Decode(#$80, C));
  AssertFalse('5-byte', KIUTF8Decode(#$F8#$88#$80#$80#$80, C));
end;

procedure TTestUnicode.TestEncodeRoundTrip;
var
  C: TKICodePoints;
  S: UTF8String;
begin
  S := 'Ünïcödé 日本 👨‍👩‍👧 🇮🇹';
  AssertTrue(KIUTF8Decode(RawByteString(S), C));
  AssertEquals(string(S), string(KICodePointsToUTF8(C)));
end;

procedure TTestUnicode.TestUTF16Surrogates;
var
  C: TKICodePoints;
  U: TKIUTF16;
begin
  SetLength(C, 2);
  C[0] := $1F600;
  C[1] := Ord('x');
  U := KICodePointsToUTF16(C);
  AssertEquals(3, Length(U));
  AssertEquals($D83D, U[0]);
  AssertEquals($DE00, U[1]);
  AssertEquals(Ord('x'), U[2]);
end;

procedure TTestUnicode.TestGraphemes;
var
  C: TKICodePoints;
  G: specialize TArray<TKICodePoints>;
begin
  { e + combining acute, family emoji (ZWJ), Italian flag (2 regional
    indicators), skin tone modifier, plain letter. }
  KIUTF8Decode('e'#$CC#$81 + '👨‍👩‍👧' + '🇮🇹' + '👍🏽' + 'z', C);
  G := KISplitGraphemes(C);
  AssertEquals(5, Length(G));
  AssertEquals(2, Length(G[0]));
  AssertEquals(5, Length(G[1]));
  AssertEquals(2, Length(G[2]));
  AssertEquals(2, Length(G[3]));
  AssertEquals(1, Length(G[4]));
  { Two flags in a row are two clusters. }
  KIUTF8Decode('🇮🇹🇫🇷', C);
  AssertEquals(2, Length(KISplitGraphemes(C)));
end;

initialization
  RegisterTest(TTestUnicode);
end.
