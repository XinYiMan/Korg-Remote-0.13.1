{ KorgRemoteManager - record layer, suite 1 (docs/ARCHITECTURE.md §7.5).

  record = u64 Seq | ciphertext | tag(32)
  IV     = u16 Channel | u64 Seq | 6 zero bytes   (initial AES-CTR counter block)
  ct     = AES-256-CTR(encKey, IV, plaintext)
  tag    = HMAC-SHA256(macKey, u16 Channel | u64 Seq | u32 len(ct) | ct)
  (all little-endian)

  * Separate keys per direction; one sequence counter per direction and
    channel: an (key, IV) pair is never reused.
  * Encrypt-then-MAC: the tag is verified in constant time BEFORE anything
    is decrypted.
  * Anti-replay: on reliable channels the sequence must be exactly the
    next one (the network layer delivers them in order: a gap, a replay or
    a reordering means an attack or a bug, the session is closed by the
    caller); on the unreliable telemetry channel a 64-entry sliding window
    (as IPsec / DTLS) accepts reordering, refuses duplicates and old records.
  * Seal / Open are thread-safe (one lock per direction). }
unit KRRecordLayer;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, SyncObjs, Generics.Collections, KRTypes, KRCrypto, KRLink;

const
  KR_RECORD_OVERHEAD = 8 + 32;

type
  TKRDirectionKeys = record
    Enc: TBytes;   // 32
    Mac: TBytes;   // 32
  end;

  TKRWindow = record
    Highest: QWord;
    Bits: QWord;      // bit i = Highest - i received
    Any: Boolean;
  end;

  TKRSecureProtection = class(TInterfacedObject, IKRRecordProtection)
  private
    FSend, FRecv: TKRDirectionKeys;
    FSendLock, FRecvLock: TCriticalSection;
    FSendSeq: specialize TDictionary<Word, QWord>;
    FRecvNext: specialize TDictionary<Word, QWord>;
    FWindows: specialize TDictionary<Word, TKRWindow>;
    FDescription: string;
    function Iv(AChannel: Word; ASeq: QWord): TBytes;
    function TagOf(const AMac: TBytes; AChannel: Word; ASeq: QWord; const ACt: TBytes): TBytes;
    function AcceptSeq(AChannel: Word; ASeq: QWord): Boolean;
  public
    constructor Create(const ASend, ARecv: TKRDirectionKeys; const ADescription: string);
    destructor Destroy; override;
    function Seal(AChannel: Word; const APlain: TBytes): TBytes;
    function Open(AChannel: Word; const ARecord: TBytes; out APlain: TBytes): Boolean;
    function Overhead: Integer;
    function IsSecure: Boolean;
    function Description: string;
  end;

{ Splits 128 bytes of key material: c2h.enc c2h.mac h2c.enc h2c.mac. }
procedure KRSplitKeys(const AMaterial: TBytes; out AClientToHost, AHostToClient: TKRDirectionKeys);

implementation

procedure KRSplitKeys(const AMaterial: TBytes; out AClientToHost, AHostToClient: TKRDirectionKeys);
begin
  if Length(AMaterial) <> 128 then
    raise EKRCrypto.Create('128 bytes of key material expected');
  AClientToHost.Enc := Copy(AMaterial, 0, 32);
  AClientToHost.Mac := Copy(AMaterial, 32, 32);
  AHostToClient.Enc := Copy(AMaterial, 64, 32);
  AHostToClient.Mac := Copy(AMaterial, 96, 32);
end;

procedure PutU64(var B: TBytes; AOffset: Integer; V: QWord);
var
  I: Integer;
begin
  for I := 0 to 7 do
    B[AOffset + I] := Byte(V shr (8 * I));
end;

function GetU64(const B: TBytes; AOffset: Integer): QWord;
var
  I: Integer;
begin
  Result := 0;
  for I := 7 downto 0 do
    Result := (Result shl 8) or B[AOffset + I];
end;

constructor TKRSecureProtection.Create(const ASend, ARecv: TKRDirectionKeys; const ADescription: string);
begin
  inherited Create;
  if (Length(ASend.Enc) <> 32) or (Length(ASend.Mac) <> 32) or (Length(ARecv.Enc) <> 32) or
     (Length(ARecv.Mac) <> 32) then
    raise EKRCrypto.Create('record keys must be 32 bytes');
  FSend := ASend;
  FRecv := ARecv;
  FSend.Enc := Copy(ASend.Enc);
  FSend.Mac := Copy(ASend.Mac);
  FRecv.Enc := Copy(ARecv.Enc);
  FRecv.Mac := Copy(ARecv.Mac);
  FDescription := ADescription;
  FSendLock := TCriticalSection.Create;
  FRecvLock := TCriticalSection.Create;
  FSendSeq := specialize TDictionary<Word, QWord>.Create;
  FRecvNext := specialize TDictionary<Word, QWord>.Create;
  FWindows := specialize TDictionary<Word, TKRWindow>.Create;
end;

destructor TKRSecureProtection.Destroy;
begin
  KRWipe(FSend.Enc);
  KRWipe(FSend.Mac);
  KRWipe(FRecv.Enc);
  KRWipe(FRecv.Mac);
  FWindows.Free;
  FRecvNext.Free;
  FSendSeq.Free;
  FRecvLock.Free;
  FSendLock.Free;
  inherited Destroy;
end;

function TKRSecureProtection.Iv(AChannel: Word; ASeq: QWord): TBytes;
begin
  Result := nil;
  SetLength(Result, 16);
  FillChar(Result[0], 16, 0);
  Result[0] := Byte(AChannel);
  Result[1] := Byte(AChannel shr 8);
  PutU64(Result, 2, ASeq);
end;

function TKRSecureProtection.TagOf(const AMac: TBytes; AChannel: Word; ASeq: QWord;
  const ACt: TBytes): TBytes;
var
  H: TBytes;
  L: LongWord;
begin
  H := nil;
  SetLength(H, 14);
  H[0] := Byte(AChannel);
  H[1] := Byte(AChannel shr 8);
  PutU64(H, 2, ASeq);
  L := Length(ACt);
  H[10] := Byte(L);
  H[11] := Byte(L shr 8);
  H[12] := Byte(L shr 16);
  H[13] := Byte(L shr 24);
  Result := KRHmacSha256(AMac, KRConcat([H, ACt]));
end;

function TKRSecureProtection.Seal(AChannel: Word; const APlain: TBytes): TBytes;
var
  Seq: QWord;
  Ct, Tag: TBytes;
begin
  FSendLock.Enter;
  try
    if not FSendSeq.TryGetValue(AChannel, Seq) then Seq := 0;
    if Seq = High(QWord) then
      raise EKRCrypto.Create('record sequence exhausted');
    FSendSeq.AddOrSetValue(AChannel, Seq + 1);
  finally
    FSendLock.Leave;
  end;
  Ct := KRAes256Ctr(FSend.Enc, Iv(AChannel, Seq), APlain);
  Tag := TagOf(FSend.Mac, AChannel, Seq, Ct);
  Result := nil;
  SetLength(Result, 8);
  PutU64(Result, 0, Seq);
  Result := KRConcat([Result, Ct, Tag]);
end;

function TKRSecureProtection.AcceptSeq(AChannel: Word; ASeq: QWord): Boolean;
var
  Next, Diff: QWord;
  W: TKRWindow;
begin
  if KRIsReliableChannel(AChannel) then
  begin
    if not FRecvNext.TryGetValue(AChannel, Next) then Next := 0;
    Result := ASeq = Next;
    if Result then FRecvNext.AddOrSetValue(AChannel, Next + 1);
    Exit;
  end;
  // unreliable channel: sliding window
  if not FWindows.TryGetValue(AChannel, W) then
    W := Default(TKRWindow);
  if not W.Any then
  begin
    W.Any := True;
    W.Highest := ASeq;
    W.Bits := 1;
    Result := True;
  end
  else if ASeq > W.Highest then
  begin
    Diff := ASeq - W.Highest;
    if Diff >= 64 then W.Bits := 1 else W.Bits := (W.Bits shl Diff) or 1;
    W.Highest := ASeq;
    Result := True;
  end
  else
  begin
    Diff := W.Highest - ASeq;
    if Diff >= 64 then Exit(False);                      // too old
    if (W.Bits and (QWord(1) shl Diff)) <> 0 then Exit(False); // duplicate
    W.Bits := W.Bits or (QWord(1) shl Diff);
    Result := True;
  end;
  FWindows.AddOrSetValue(AChannel, W);
end;

function TKRSecureProtection.Open(AChannel: Word; const ARecord: TBytes; out APlain: TBytes): Boolean;
var
  Seq: QWord;
  Ct, Tag: TBytes;
begin
  Result := False;
  APlain := nil;
  if Length(ARecord) < KR_RECORD_OVERHEAD then Exit;
  Seq := GetU64(ARecord, 0);
  Ct := Copy(ARecord, 8, Length(ARecord) - KR_RECORD_OVERHEAD);
  Tag := Copy(ARecord, Length(ARecord) - 32, 32);
  if not KRConstantTimeEqual(TagOf(FRecv.Mac, AChannel, Seq, Ct), Tag) then Exit;
  FRecvLock.Enter;
  try
    if not AcceptSeq(AChannel, Seq) then Exit;
  finally
    FRecvLock.Leave;
  end;
  APlain := KRAes256Ctr(FRecv.Enc, Iv(AChannel, Seq), Ct);
  Result := True;
end;

function TKRSecureProtection.Overhead: Integer;
begin
  Result := KR_RECORD_OVERHEAD;
end;

function TKRSecureProtection.IsSecure: Boolean;
begin
  Result := True;
end;

function TKRSecureProtection.Description: string;
begin
  Result := FDescription;
end;

end.
