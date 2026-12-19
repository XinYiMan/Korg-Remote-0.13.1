{ KorgScreenLibrary - memory helpers.

  * KSAllocAligned / KSFreeAligned: 64-byte aligned blocks (cache line)
    for pixel surfaces.
  * TKSByteBuffer: growable, reusable byte buffer. Reset keeps the
    capacity, so steady-state encoding performs no allocations.
  * TKSObjectPool: thread-safe pool of reusable objects. }
unit KorgScreenMemory;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, Classes, SyncObjs;

const
  KS_ALIGNMENT = 64;

function KSAllocAligned(Size: PtrUInt): Pointer;
procedure KSFreeAligned(P: Pointer);

{ True if Len bytes at A and B are identical. Compares 32 bytes per
  iteration (FPC 3.2's CompareByte is several times slower). }
function KSMemEqual(A, B: PByte; Len: PtrUInt): Boolean;

type
  TKSByteBuffer = class
  private
    FData: TBytes;
    FSize: PtrInt;
    function GetMemory: PByte; inline;
    function GetCapacity: PtrInt; inline;
  public
    procedure Reset; inline;
    procedure EnsureCapacity(ACapacity: PtrInt);
    { Grows the buffer by Count bytes and returns a pointer to them. }
    function Reserve(Count: PtrInt): PByte;
    procedure Append(const Buf; Count: PtrInt);
    procedure SetSize(ASize: PtrInt);
    { Copy of the content as an independent dynamic array. }
    function ToBytes: TBytes;
    property Memory: PByte read GetMemory;
    property Size: PtrInt read FSize;
    property Capacity: PtrInt read GetCapacity;
    property Bytes: TBytes read FData;
  end;

  TKSObjectFactory = function: TObject of object;

  { Simple bounded pool. Objects beyond MaxIdle are freed on release. }
  TKSObjectPool = class
  private
    FLock: TCriticalSection;
    FItems: TList;
    FFactory: TKSObjectFactory;
    FMaxIdle: Integer;
    FCreated: Integer;
  public
    constructor Create(AFactory: TKSObjectFactory; AMaxIdle: Integer);
    destructor Destroy; override;
    function Acquire: TObject;
    procedure Release(Obj: TObject);
    function IdleCount: Integer;
    property CreatedCount: Integer read FCreated;
  end;

implementation

type
  { Header stored just before an aligned block. }
  PAlignedHeader = ^TAlignedHeader;
  TAlignedHeader = record
    Original: Pointer;
  end;

function KSAllocAligned(Size: PtrUInt): Pointer;
var
  Raw: Pointer;
  Addr: PtrUInt;
begin
  if Size = 0 then
    Size := 1;
  GetMem(Raw, Size + KS_ALIGNMENT + SizeOf(TAlignedHeader));
  Addr := (PtrUInt(Raw) + SizeOf(TAlignedHeader) + KS_ALIGNMENT - 1) and
    not PtrUInt(KS_ALIGNMENT - 1);
  PAlignedHeader(Addr - SizeOf(TAlignedHeader))^.Original := Raw;
  Result := Pointer(Addr);
end;

procedure KSFreeAligned(P: Pointer);
begin
  if P <> nil then
    FreeMem(PAlignedHeader(PtrUInt(P) - SizeOf(TAlignedHeader))^.Original);
end;

function KSMemEqual(A, B: PByte; Len: PtrUInt): Boolean;
begin
  while Len >= 32 do
  begin
    if (unaligned(PQWord(A)[0]) <> unaligned(PQWord(B)[0])) or
       (unaligned(PQWord(A)[1]) <> unaligned(PQWord(B)[1])) or
       (unaligned(PQWord(A)[2]) <> unaligned(PQWord(B)[2])) or
       (unaligned(PQWord(A)[3]) <> unaligned(PQWord(B)[3])) then
      Exit(False);
    Inc(A, 32);
    Inc(B, 32);
    Dec(Len, 32);
  end;
  while Len >= 8 do
  begin
    if unaligned(PQWord(A)^) <> unaligned(PQWord(B)^) then
      Exit(False);
    Inc(A, 8);
    Inc(B, 8);
    Dec(Len, 8);
  end;
  while Len > 0 do
  begin
    if A^ <> B^ then
      Exit(False);
    Inc(A);
    Inc(B);
    Dec(Len);
  end;
  Result := True;
end;

{ TKSByteBuffer }

function TKSByteBuffer.GetMemory: PByte;
begin
  if Length(FData) = 0 then
    Result := nil
  else
    Result := @FData[0];
end;

function TKSByteBuffer.GetCapacity: PtrInt;
begin
  Result := Length(FData);
end;

procedure TKSByteBuffer.Reset;
begin
  FSize := 0;
end;

procedure TKSByteBuffer.EnsureCapacity(ACapacity: PtrInt);
var
  NewCap: PtrInt;
begin
  if ACapacity <= Length(FData) then
    Exit;
  NewCap := Length(FData);
  if NewCap < 256 then
    NewCap := 256;
  while NewCap < ACapacity do
    NewCap := NewCap + NewCap div 2;
  SetLength(FData, NewCap);
end;

function TKSByteBuffer.Reserve(Count: PtrInt): PByte;
begin
  EnsureCapacity(FSize + Count);
  Result := @FData[FSize];
  Inc(FSize, Count);
end;

procedure TKSByteBuffer.Append(const Buf; Count: PtrInt);
begin
  if Count <= 0 then
    Exit;
  Move(Buf, Reserve(Count)^, Count);
end;

procedure TKSByteBuffer.SetSize(ASize: PtrInt);
begin
  EnsureCapacity(ASize);
  FSize := ASize;
end;

function TKSByteBuffer.ToBytes: TBytes;
begin
  SetLength(Result, FSize);
  if FSize > 0 then
    Move(FData[0], Result[0], FSize);
end;

{ TKSObjectPool }

constructor TKSObjectPool.Create(AFactory: TKSObjectFactory; AMaxIdle: Integer);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FItems := TList.Create;
  FFactory := AFactory;
  FMaxIdle := AMaxIdle;
end;

destructor TKSObjectPool.Destroy;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
    TObject(FItems[I]).Free;
  FItems.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKSObjectPool.Acquire: TObject;
begin
  Result := nil;
  FLock.Acquire;
  try
    if FItems.Count > 0 then
    begin
      Result := TObject(FItems[FItems.Count - 1]);
      FItems.Delete(FItems.Count - 1);
    end;
  finally
    FLock.Release;
  end;
  if Result = nil then
  begin
    Result := FFactory();
    InterLockedIncrement(FCreated);
  end;
end;

procedure TKSObjectPool.Release(Obj: TObject);
begin
  if Obj = nil then
    Exit;
  FLock.Acquire;
  try
    if FItems.Count < FMaxIdle then
    begin
      FItems.Add(Obj);
      Obj := nil;
    end;
  finally
    FLock.Release;
  end;
  Obj.Free;
end;

function TKSObjectPool.IdleCount: Integer;
begin
  FLock.Acquire;
  try
    Result := FItems.Count;
  finally
    FLock.Release;
  end;
end;

end.
