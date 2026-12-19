{ KorgInputLibrary - Unicode helpers for text mode.

  Strict UTF-8 decoding (no overlong forms, no surrogates, max U+10FFFF),
  UTF-16 conversion with surrogate pairs (Windows SendInput / macOS
  CGEventKeyboardSetUnicodeString) and a simple grapheme splitter used to
  keep combining sequences in the same injected chunk. }
unit KorgInputUnicode;

{$I ../KorgInput.inc}

interface

uses
  SysUtils;

type
  TKICodePoints = array of LongWord;
  TKIUTF16 = array of Word;

function KIIsValidCodePoint(CP: LongWord): Boolean; inline;
{ Decodes strict UTF-8. Returns False on any malformed sequence. }
function KIUTF8Decode(const S: RawByteString; out CPs: TKICodePoints): Boolean;
function KIIsValidUTF8(const S: RawByteString): Boolean;
function KICodePointToUTF8(CP: LongWord): UTF8String;
function KICodePointsToUTF8(const CPs: TKICodePoints): UTF8String;
function KICodePointsToUTF16(const CPs: TKICodePoints): TKIUTF16;
function KIUTF16Units(CP: LongWord): Integer; inline;
{ True for code points that combine with the previous one (combining
  marks, variation selectors, ZWJ, emoji modifiers, tag characters). }
function KIIsCombining(CP: LongWord): Boolean;
{ Splits a code point array into user-perceived characters (approximate
  grapheme clusters: base + combining marks / ZWJ sequences / regional
  indicator pairs). }
function KISplitGraphemes(const CPs: TKICodePoints): specialize TArray<TKICodePoints>;
{ Simple case mapping for logical keys (ASCII + Latin-1 + basic Greek /
  Cyrillic). }
function KILowerCodePoint(CP: LongWord): LongWord;

implementation

function KIIsValidCodePoint(CP: LongWord): Boolean;
begin
  Result := (CP <= $10FFFF) and not ((CP >= $D800) and (CP <= $DFFF));
end;

function KIUTF8Decode(const S: RawByteString; out CPs: TKICodePoints): Boolean;
var
  I, N, Cnt, Need: Integer;
  B: Byte;
  CP, MinCP: LongWord;
begin
  CPs := nil;
  N := Length(S);
  SetLength(CPs, N);
  Cnt := 0;
  I := 1;
  while I <= N do
  begin
    B := Byte(S[I]);
    if B < $80 then
    begin
      CP := B; Need := 0; MinCP := 0;
    end
    else if (B and $E0) = $C0 then
    begin
      CP := B and $1F; Need := 1; MinCP := $80;
    end
    else if (B and $F0) = $E0 then
    begin
      CP := B and $0F; Need := 2; MinCP := $800;
    end
    else if (B and $F8) = $F0 then
    begin
      CP := B and $07; Need := 3; MinCP := $10000;
    end
    else
      Exit(False);
    if I + Need > N then
      Exit(False);
    while Need > 0 do
    begin
      Inc(I);
      B := Byte(S[I]);
      if (B and $C0) <> $80 then
        Exit(False);
      CP := (CP shl 6) or (B and $3F);
      Dec(Need);
    end;
    if (CP < MinCP) or not KIIsValidCodePoint(CP) then
      Exit(False);
    CPs[Cnt] := CP;
    Inc(Cnt);
    Inc(I);
  end;
  SetLength(CPs, Cnt);
  Result := True;
end;

function KIIsValidUTF8(const S: RawByteString): Boolean;
var
  Dummy: TKICodePoints;
begin
  Result := KIUTF8Decode(S, Dummy);
end;

function KICodePointToUTF8(CP: LongWord): UTF8String;
begin
  if not KIIsValidCodePoint(CP) then
    CP := $FFFD;
  if CP < $80 then
    Result := Chr(CP)
  else if CP < $800 then
    Result := Chr($C0 or (CP shr 6)) + Chr($80 or (CP and $3F))
  else if CP < $10000 then
    Result := Chr($E0 or (CP shr 12)) + Chr($80 or ((CP shr 6) and $3F)) +
      Chr($80 or (CP and $3F))
  else
    Result := Chr($F0 or (CP shr 18)) + Chr($80 or ((CP shr 12) and $3F)) +
      Chr($80 or ((CP shr 6) and $3F)) + Chr($80 or (CP and $3F));
  SetCodePage(RawByteString(Result), CP_UTF8, False);
end;

function KICodePointsToUTF8(const CPs: TKICodePoints): UTF8String;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(CPs) do
    Result := Result + KICodePointToUTF8(CPs[I]);
end;

function KIUTF16Units(CP: LongWord): Integer;
begin
  if CP >= $10000 then
    Result := 2
  else
    Result := 1;
end;

function KICodePointsToUTF16(const CPs: TKICodePoints): TKIUTF16;
var
  I, N: Integer;
  C: LongWord;
begin
  Result := nil;
  N := 0;
  for I := 0 to High(CPs) do
    Inc(N, KIUTF16Units(CPs[I]));
  SetLength(Result, N);
  N := 0;
  for I := 0 to High(CPs) do
  begin
    C := CPs[I];
    if C >= $10000 then
    begin
      Dec(C, $10000);
      Result[N] := $D800 or (C shr 10);
      Result[N + 1] := $DC00 or (C and $3FF);
      Inc(N, 2);
    end
    else
    begin
      Result[N] := C;
      Inc(N);
    end;
  end;
end;

function KIIsCombining(CP: LongWord): Boolean;
begin
  case CP of
    $0300..$036F, $0483..$0489, $0591..$05BD, $0610..$061A, $064B..$065F,
    $0670, $06D6..$06DC, $06DF..$06E4, $0900..$0903, $093A..$094F,
    $0951..$0957, $0981..$0983, $09BC..$09D7, $0E31, $0E34..$0E3A,
    $0E47..$0E4E, $1AB0..$1AFF, $1DC0..$1DFF, $200C, $200D, $20D0..$20FF,
    $302A..$302F, $3099, $309A, $FE00..$FE0F, $FE20..$FE2F,
    $1F3FB..$1F3FF, $E0020..$E007F, $E0100..$E01EF:
      Result := True;
  else
    Result := False;
  end;
end;

function KISplitGraphemes(const CPs: TKICodePoints): specialize TArray<TKICodePoints>;
var
  I, N: Integer;
  Cur: TKICodePoints;
  PrevZWJ, PrevRI: Boolean;

  procedure Push;
  begin
    if Length(Cur) > 0 then
    begin
      SetLength(Result, N + 1);
      Result[N] := Cur;
      Inc(N);
      Cur := nil;
    end;
  end;

  procedure Add(CP: LongWord);
  begin
    SetLength(Cur, Length(Cur) + 1);
    Cur[High(Cur)] := CP;
  end;

begin
  Result := nil;
  N := 0;
  Cur := nil;
  PrevZWJ := False;
  PrevRI := False;
  for I := 0 to High(CPs) do
  begin
    if (Length(Cur) > 0) and (KIIsCombining(CPs[I]) or PrevZWJ or
      (PrevRI and (CPs[I] >= $1F1E6) and (CPs[I] <= $1F1FF))) then
    begin
      Add(CPs[I]);
      { A regional indicator pair is complete after two code points. }
      PrevRI := False;
    end
    else
    begin
      Push;
      Add(CPs[I]);
      PrevRI := (CPs[I] >= $1F1E6) and (CPs[I] <= $1F1FF);
    end;
    PrevZWJ := CPs[I] = $200D;
  end;
  Push;
end;

function KILowerCodePoint(CP: LongWord): LongWord;
begin
  case CP of
    Ord('A')..Ord('Z'), $C0..$D6, $D8..$DE: Result := CP + 32;
    $391..$3A1, $3A3..$3AB: Result := CP + 32;     // Greek
    $410..$42F: Result := CP + 32;                 // Cyrillic
    $400..$40F: Result := CP + 80;
  else
    Result := CP;
  end;
end;

end.
