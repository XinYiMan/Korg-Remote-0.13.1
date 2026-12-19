{ KorgScreenLibrary - checksums and fast hashing.

  * KSCRC32: standard CRC-32 (IEEE 802.3, polynomial $EDB88320, the same
    as zlib/PNG), slicing-by-8 implementation (~1.5-3 GB/s). Used for
    message integrity. Byte-order independent.
  * KSHashTile: fast non-cryptographic 64-bit hash of a 2D pixel block
    (rows separated by a stride). Four independent multiply/rotate lanes
    (xxHash64-style rounds) for instruction-level parallelism. Used only
    for change detection, never on the wire, so the value may differ
    between CPU endianness without consequences. }
unit KorgScreenCRC;

{$I ../KorgScreen.inc}
{ Hashing relies on modular (wrapping) arithmetic. }
{$Q-}{$R-}

interface

function KSCRC32(Crc: LongWord; Data: PByte; Len: PtrUInt): LongWord;
function KSCRC32Of(Data: PByte; Len: PtrUInt): LongWord; inline;

{ Hash of Rows rows of RowBytes bytes each; consecutive rows are Stride
  bytes apart. RowBytes must be a multiple of 4. }
function KSHashTile(P: PByte; RowBytes, Rows, Stride: PtrInt): QWord;

function KSHash64(P: PByte; Len: PtrUInt): QWord;

implementation

var
  CrcTable: array[0..7, 0..255] of LongWord;

procedure InitCrcTable;
var
  I, J: Integer;
  C: LongWord;
begin
  for I := 0 to 255 do
  begin
    C := I;
    for J := 0 to 7 do
      if (C and 1) <> 0 then
        C := (C shr 1) xor $EDB88320
      else
        C := C shr 1;
    CrcTable[0, I] := C;
  end;
  for I := 0 to 255 do
  begin
    C := CrcTable[0, I];
    for J := 1 to 7 do
    begin
      C := CrcTable[0, C and $FF] xor (C shr 8);
      CrcTable[J, I] := C;
    end;
  end;
end;

function KSCRC32(Crc: LongWord; Data: PByte; Len: PtrUInt): LongWord;
var
  C, A, B: LongWord;
begin
  C := not Crc;
  { Byte-wise until 4-byte alignment would not matter for correctness;
    reads below assemble words byte by byte, so this is endian-neutral. }
  while Len >= 8 do
  begin
    A := C xor (LongWord(Data[0]) or (LongWord(Data[1]) shl 8) or
      (LongWord(Data[2]) shl 16) or (LongWord(Data[3]) shl 24));
    B := LongWord(Data[4]) or (LongWord(Data[5]) shl 8) or
      (LongWord(Data[6]) shl 16) or (LongWord(Data[7]) shl 24);
    C := CrcTable[7, A and $FF] xor CrcTable[6, (A shr 8) and $FF] xor
      CrcTable[5, (A shr 16) and $FF] xor CrcTable[4, A shr 24] xor
      CrcTable[3, B and $FF] xor CrcTable[2, (B shr 8) and $FF] xor
      CrcTable[1, (B shr 16) and $FF] xor CrcTable[0, B shr 24];
    Inc(Data, 8);
    Dec(Len, 8);
  end;
  while Len > 0 do
  begin
    C := CrcTable[0, (C xor Data^) and $FF] xor (C shr 8);
    Inc(Data);
    Dec(Len);
  end;
  Result := not C;
end;

function KSCRC32Of(Data: PByte; Len: PtrUInt): LongWord;
begin
  Result := KSCRC32(0, Data, Len);
end;

const
  P1: QWord = QWord($9E3779B185EBCA87);
  P2: QWord = QWord($C2B2AE3D27D4EB4F);
  P3: QWord = QWord($165667B19E3779F9);
  P4: QWord = QWord($85EBCA77C2B2AE63);
  P5: QWord = QWord($27D4EB2F165667C5);

function Round64(Acc, V: QWord): QWord; inline;
begin
  Acc := Acc + V * P2;
  Acc := RolQWord(Acc, 31);
  Result := Acc * P1;
end;

function Avalanche(H: QWord): QWord; inline;
begin
  H := H xor (H shr 33);
  H := H * P2;
  H := H xor (H shr 29);
  H := H * P3;
  H := H xor (H shr 32);
  Result := H;
end;

function KSHashTile(P: PByte; RowBytes, Rows, Stride: PtrInt): QWord;
var
  V1, V2, V3, V4: QWord;
  Row: PtrInt;
  Q: PByte;
  Remaining: PtrInt;
  Tail: QWord;
begin
  V1 := P1 + P2;
  V2 := P2;
  V3 := 0;
  V4 := QWord(0) - P1;
  for Row := 0 to Rows - 1 do
  begin
    Q := P;
    Remaining := RowBytes;
    while Remaining >= 32 do
    begin
      V1 := Round64(V1, unaligned(PQWord(Q)[0]));
      V2 := Round64(V2, unaligned(PQWord(Q)[1]));
      V3 := Round64(V3, unaligned(PQWord(Q)[2]));
      V4 := Round64(V4, unaligned(PQWord(Q)[3]));
      Inc(Q, 32);
      Dec(Remaining, 32);
    end;
    while Remaining >= 8 do
    begin
      V1 := Round64(V1, unaligned(PQWord(Q)^));
      Inc(Q, 8);
      Dec(Remaining, 8);
    end;
    if Remaining >= 4 then
    begin
      Tail := unaligned(PLongWord(Q)^);
      V2 := Round64(V2, Tail or (QWord(Row) shl 32));
    end;
    { Mix the row index so that identical rows in different order hash
      differently. }
    V3 := Round64(V3, QWord(Row));
    Inc(P, Stride);
  end;
  Result := RolQWord(V1, 1) + RolQWord(V2, 7) + RolQWord(V3, 12) +
    RolQWord(V4, 18);
  Result := (Result xor Round64(0, V1)) * P1 + P4;
  Result := (Result xor Round64(0, V2)) * P1 + P4;
  Result := (Result xor Round64(0, V3)) * P1 + P4;
  Result := (Result xor Round64(0, V4)) * P1 + P4;
  Result := Result + QWord(RowBytes) * P5 + QWord(Rows);
  Result := Avalanche(Result);
end;

function KSHash64(P: PByte; Len: PtrUInt): QWord;
var
  H: QWord;
begin
  H := KSHashTile(P, Len and not PtrUInt(3), 1, 0);
  { remaining 0..3 bytes }
  P := P + (Len and not PtrUInt(3));
  Len := Len and 3;
  while Len > 0 do
  begin
    H := (H xor P^) * P1;
    Inc(P);
    Dec(Len);
  end;
  Result := Avalanche(H);
end;

initialization
  InitCrcTable;

end.
