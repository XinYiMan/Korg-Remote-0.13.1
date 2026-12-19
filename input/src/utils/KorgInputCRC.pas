{ KorgInputLibrary - CRC-32 (IEEE 802.3, poly $EDB88320, as zlib/PNG and
  KorgScreenLibrary). }
unit KorgInputCRC;

{$I ../KorgInput.inc}

interface

function KICRC32(Data: PByte; Len: SizeInt; Seed: LongWord = 0): LongWord;

implementation

var
  Table: array[0..255] of LongWord;

procedure InitTable;
var
  I, J: Integer;
  C: LongWord;
begin
  for I := 0 to 255 do
  begin
    C := I;
    for J := 0 to 7 do
      if (C and 1) <> 0 then
        C := $EDB88320 xor (C shr 1)
      else
        C := C shr 1;
    Table[I] := C;
  end;
end;

function KICRC32(Data: PByte; Len: SizeInt; Seed: LongWord): LongWord;
var
  I: SizeInt;
begin
  Result := not Seed;
  for I := 0 to Len - 1 do
    Result := Table[(Result xor Data[I]) and $FF] xor (Result shr 8);
  Result := not Result;
end;

initialization
  InitTable;
end.
