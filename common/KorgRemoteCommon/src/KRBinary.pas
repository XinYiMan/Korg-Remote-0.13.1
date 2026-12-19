{ KorgRemoteCommon - little-endian binary writer / reader.

  Same conventions as KorgScreenLibrary and KorgInputLibrary (little-endian,
  integers written byte by byte, strings = u16 length + UTF-8 bytes) so the
  whole Korg Remote stack reads alike. The reader treats every buffer as
  untrusted: each read is bounds-checked and raises EKRProtocolError, never
  reads past the end, never allocates more than the buffer can hold. }
unit KRBinary;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

type
  EKRProtocolError = class(Exception);

  TKRWriter = class
  private
    FData: TBytes;
    FLen: Integer;
    procedure Need(ACount: Integer);
  public
    constructor Create(AInitialCapacity: Integer = 256);
    procedure WriteU8(V: Byte);
    procedure WriteU16(V: Word);
    procedure WriteU32(V: LongWord);
    procedure WriteU64(V: QWord);
    procedure WriteI32(V: LongInt);
    procedure WriteBool(V: Boolean);
    { u16 length + UTF-8 bytes; raises if longer than 65535 bytes. }
    procedure WriteString(const S: UTF8String);
    { u32 length + bytes. }
    procedure WriteBytes(const B: TBytes);
    { bytes without length (fixed-size fields). }
    procedure WriteRaw(const B: TBytes); overload;
    procedure WriteRaw(P: PByte; ACount: Integer); overload;
    function ToBytes: TBytes;
    property Length: Integer read FLen;
  end;

  TKRReader = class
  private
    FData: TBytes;
    FPos: Integer;
    FLimit: Integer;
    procedure Need(ACount: Integer);
  public
    constructor Create(const AData: TBytes); overload;
    { Reads AData[AOffset .. AOffset+ACount-1] only. }
    constructor Create(const AData: TBytes; AOffset, ACount: Integer); overload;
    function ReadU8: Byte;
    function ReadU16: Word;
    function ReadU32: LongWord;
    function ReadU64: QWord;
    function ReadI32: LongInt;
    function ReadBool: Boolean;
    { AMaxLen: maximum accepted byte length (<= 65535). }
    function ReadString(AMaxLen: Integer = 65535): UTF8String;
    { AMaxLen: maximum accepted byte length. }
    function ReadBytes(AMaxLen: Integer): TBytes;
    function ReadRaw(ACount: Integer): TBytes;
    procedure Skip(ACount: Integer);
    function Remaining: Integer;
    function Eof: Boolean;
    property Position: Integer read FPos;
  end;

implementation

{ TKRWriter }

constructor TKRWriter.Create(AInitialCapacity: Integer);
begin
  inherited Create;
  if AInitialCapacity < 16 then AInitialCapacity := 16;
  SetLength(FData, AInitialCapacity);
  FLen := 0;
end;

procedure TKRWriter.Need(ACount: Integer);
var
  NewCap: Integer;
begin
  if FLen + ACount <= System.Length(FData) then Exit;
  NewCap := System.Length(FData) * 2;
  if NewCap < FLen + ACount then NewCap := FLen + ACount;
  SetLength(FData, NewCap);
end;

procedure TKRWriter.WriteU8(V: Byte);
begin
  Need(1);
  FData[FLen] := V;
  Inc(FLen);
end;

procedure TKRWriter.WriteU16(V: Word);
begin
  Need(2);
  FData[FLen] := Byte(V);
  FData[FLen + 1] := Byte(V shr 8);
  Inc(FLen, 2);
end;

procedure TKRWriter.WriteU32(V: LongWord);
var
  I: Integer;
begin
  Need(4);
  for I := 0 to 3 do
    FData[FLen + I] := Byte(V shr (8 * I));
  Inc(FLen, 4);
end;

procedure TKRWriter.WriteU64(V: QWord);
var
  I: Integer;
begin
  Need(8);
  for I := 0 to 7 do
    FData[FLen + I] := Byte(V shr (8 * I));
  Inc(FLen, 8);
end;

procedure TKRWriter.WriteI32(V: LongInt);
begin
  WriteU32(LongWord(V));
end;

procedure TKRWriter.WriteBool(V: Boolean);
begin
  if V then WriteU8(1) else WriteU8(0);
end;

procedure TKRWriter.WriteString(const S: UTF8String);
var
  L: Integer;
begin
  L := System.Length(S);
  if L > 65535 then
    raise EKRProtocolError.Create('string longer than 65535 bytes');
  WriteU16(Word(L));
  if L > 0 then
    WriteRaw(PByte(@S[1]), L);
end;

procedure TKRWriter.WriteBytes(const B: TBytes);
begin
  WriteU32(LongWord(System.Length(B)));
  WriteRaw(B);
end;

procedure TKRWriter.WriteRaw(const B: TBytes);
begin
  if System.Length(B) > 0 then
    WriteRaw(@B[0], System.Length(B));
end;

procedure TKRWriter.WriteRaw(P: PByte; ACount: Integer);
begin
  if ACount <= 0 then Exit;
  Need(ACount);
  Move(P^, FData[FLen], ACount);
  Inc(FLen, ACount);
end;

function TKRWriter.ToBytes: TBytes;
begin
  Result := Copy(FData, 0, FLen);
end;

{ TKRReader }

constructor TKRReader.Create(const AData: TBytes);
begin
  Create(AData, 0, System.Length(AData));
end;

constructor TKRReader.Create(const AData: TBytes; AOffset, ACount: Integer);
begin
  inherited Create;
  if (AOffset < 0) or (ACount < 0) or (Int64(AOffset) + ACount > System.Length(AData)) then
    raise EKRProtocolError.Create('reader range outside the buffer');
  FData := AData;
  FPos := AOffset;
  FLimit := AOffset + ACount;
end;

procedure TKRReader.Need(ACount: Integer);
begin
  if (ACount < 0) or (Int64(FPos) + ACount > FLimit) then
    raise EKRProtocolError.Create('truncated message');
end;

function TKRReader.ReadU8: Byte;
begin
  Need(1);
  Result := FData[FPos];
  Inc(FPos);
end;

function TKRReader.ReadU16: Word;
begin
  Need(2);
  Result := Word(FData[FPos]) or (Word(FData[FPos + 1]) shl 8);
  Inc(FPos, 2);
end;

function TKRReader.ReadU32: LongWord;
var
  I: Integer;
begin
  Need(4);
  Result := 0;
  for I := 3 downto 0 do
    Result := (Result shl 8) or FData[FPos + I];
  Inc(FPos, 4);
end;

function TKRReader.ReadU64: QWord;
var
  I: Integer;
begin
  Need(8);
  Result := 0;
  for I := 7 downto 0 do
    Result := (Result shl 8) or FData[FPos + I];
  Inc(FPos, 8);
end;

function TKRReader.ReadI32: LongInt;
begin
  Result := LongInt(ReadU32);
end;

function TKRReader.ReadBool: Boolean;
var
  B: Byte;
begin
  B := ReadU8;
  if B > 1 then
    raise EKRProtocolError.Create('invalid boolean');
  Result := B = 1;
end;

function TKRReader.ReadString(AMaxLen: Integer): UTF8String;
var
  L: Word;
begin
  L := ReadU16;
  if L > AMaxLen then
    raise EKRProtocolError.Create('string exceeds its limit');
  Need(L);
  SetLength(Result, L);
  if L > 0 then
    Move(FData[FPos], Result[1], L);
  Inc(FPos, L);
end;

function TKRReader.ReadBytes(AMaxLen: Integer): TBytes;
var
  L: LongWord;
begin
  L := ReadU32;
  if (AMaxLen < 0) or (L > LongWord(AMaxLen)) then
    raise EKRProtocolError.Create('byte block exceeds its limit');
  Result := ReadRaw(Integer(L));
end;

function TKRReader.ReadRaw(ACount: Integer): TBytes;
begin
  Need(ACount);
  Result := nil;
  SetLength(Result, ACount);
  if ACount > 0 then
    Move(FData[FPos], Result[0], ACount);
  Inc(FPos, ACount);
end;

procedure TKRReader.Skip(ACount: Integer);
begin
  Need(ACount);
  Inc(FPos, ACount);
end;

function TKRReader.Remaining: Integer;
begin
  Result := FLimit - FPos;
end;

function TKRReader.Eof: Boolean;
begin
  Result := FPos >= FLimit;
end;

end.
