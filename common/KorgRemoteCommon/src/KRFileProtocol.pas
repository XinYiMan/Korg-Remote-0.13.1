{ KorgRemoteCommon - messages of the file transfer (docs/PROTOCOL.md).

  They travel only on KR_CHANNEL_FILE, inside the encrypted record layer,
  and only between peers that both declare kcapFileTransfer. Same header and
  rules as KRProtocol: little-endian, unknown trailing fields ignored, the
  decoders never raise.

  The operator drives everything; the assisted computer only answers:

    LIST_REQ  ->                 one page of a folder ('' = the places)
              <- LIST
    PUT       ->                 operator -> assisted
              <- START(Offset)   Offset > 0: continues an interrupted copy
    DATA...   -> <- ACK...
    END(hash) ->
              <- RESULT
    GET       ->                 assisted -> operator
              <- START, DATA...  -> ACK...
              <- END(hash)
    RESULT    ->
    CANCEL    either direction
    MKDIR     -> <- OP_RESULT

  RelPath always uses '/', whatever the system. }
unit KRFileProtocol;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, KRBinary;

const
  KR_MSG_FILE_LIST_REQ  = 32;
  KR_MSG_FILE_LIST      = 33;
  KR_MSG_FILE_PUT       = 34;
  KR_MSG_FILE_GET       = 35;
  KR_MSG_FILE_START     = 36;
  KR_MSG_FILE_DATA      = 37;
  KR_MSG_FILE_ACK       = 38;
  KR_MSG_FILE_END       = 39;
  KR_MSG_FILE_RESULT    = 40;
  KR_MSG_FILE_CANCEL    = 41;
  KR_MSG_FILE_MKDIR     = 42;
  KR_MSG_FILE_OP_RESULT = 43;

  KR_MAX_PATH_LENGTH = 4096;         // bytes, UTF-8
  KR_MAX_FILE_CHUNK  = 256 * 1024;
  KR_MAX_LIST_PAGE   = 4096;         // entries in one LIST message
  KR_FILE_HASH_SIZE  = 32;
  KR_MAX_FILE_KEY    = 64;

type
  { Append only. }
  TKRFileStatus = (
    kfsOk,
    kfsNotAllowed,       // no permission for files
    kfsNotFound,
    kfsAccessDenied,
    kfsExists,           // skipped: already there
    kfsDiskFull,
    kfsIoError,
    kfsBadName,
    kfsChecksum,
    kfsCancelled,
    kfsBusy,
    kfsNotRegular,       // not a normal file
    kfsChanged,          // the file changed during the copy
    kfsProtocol
  );

  TKRFileConflict = (kfcKeepBoth, kfcOverwrite, kfcSkip);

  TKRFileKind = (kfkFile, kfkFolder, kfkDrive, kfkHome, kfkDesktop, kfkDocuments, kfkDownloads,
    kfkOther);

  TKRFileEntry = record
    Kind: TKRFileKind;
    Link: Boolean;                  // symbolic link
    Hidden: Boolean;
    Name: UTF8String;
    Path: UTF8String;               // only for places: where it leads
    Size: QWord;
    MTime: Int64;                   // Unix time, UTC; 0 = unknown
  end;
  TKRFileEntries = array of TKRFileEntry;

  TKRFileListReq = record
    ReqId: LongWord;
    Start: LongWord;                // index of the first entry wanted
    Path: UTF8String;
  end;

  TKRFileList = record
    ReqId: LongWord;
    Status: TKRFileStatus;
    Path, Parent: UTF8String;       // canonical; Parent '' = the places
    Total, Start: LongWord;
    Truncated: Boolean;             // folder with too many entries
    Entries: TKRFileEntries;
  end;

  TKRFilePut = record
    Id: LongWord;
    Conflict: TKRFileConflict;
    DestDir: UTF8String;            // '' = the desktop of the assisted user
    RelPath: UTF8String;            // ends with '/' = only create the folder
    Size: QWord;
    MTime: Int64;
    Key: UTF8String;                // names the partial file
    Resume: Boolean;                // True: use the partial file if present
  end;

  TKRFileGet = record
    Id: LongWord;
    Path: UTF8String;
    Offset: QWord;                  // bytes already received
    ExpectSize: QWord;              // valid when Offset > 0
    ExpectMTime: Int64;
  end;

  TKRFileStart = record
    Id: LongWord;
    Status: TKRFileStatus;
    Size: QWord;
    MTime: Int64;
    Offset: QWord;
  end;

  TKRFileData = record
    Id: LongWord;
    Offset: QWord;
    Data: TBytes;
  end;

  TKRFileAck = record
    Id: LongWord;
    Received: QWord;
  end;

  TKRFileEnd = record
    Id: LongWord;
    Hash: TBytes;
  end;

  { RESULT, CANCEL and OP_RESULT have the same body }
  TKRFileResult = record
    Id: LongWord;
    Status: TKRFileStatus;
    Path: UTF8String;               // final name
  end;

  TKRFileMkDir = record
    ReqId: LongWord;
    Dir, Name: UTF8String;
  end;

function KRFileStatusName(S: TKRFileStatus): string;

function KREncodeFileListReq(const M: TKRFileListReq): TBytes;
function KRDecodeFileListReq(const Data: TBytes; out M: TKRFileListReq): Boolean;
function KREncodeFileList(const M: TKRFileList): TBytes;
function KRDecodeFileList(const Data: TBytes; out M: TKRFileList): Boolean;
{ bytes one entry takes in a LIST message }
function KRFileEntrySize(const E: TKRFileEntry): Integer;
function KREncodeFilePut(const M: TKRFilePut): TBytes;
function KRDecodeFilePut(const Data: TBytes; out M: TKRFilePut): Boolean;
function KREncodeFileGet(const M: TKRFileGet): TBytes;
function KRDecodeFileGet(const Data: TBytes; out M: TKRFileGet): Boolean;
function KREncodeFileStart(const M: TKRFileStart): TBytes;
function KRDecodeFileStart(const Data: TBytes; out M: TKRFileStart): Boolean;
{ Only the first ACount bytes of M.Data. }
function KREncodeFileData(const M: TKRFileData; ACount: Integer): TBytes;
function KRDecodeFileData(const Data: TBytes; out M: TKRFileData): Boolean;
function KREncodeFileAck(const M: TKRFileAck): TBytes;
function KRDecodeFileAck(const Data: TBytes; out M: TKRFileAck): Boolean;
function KREncodeFileEnd(const M: TKRFileEnd): TBytes;
function KRDecodeFileEnd(const Data: TBytes; out M: TKRFileEnd): Boolean;
{ AType: KR_MSG_FILE_RESULT, KR_MSG_FILE_CANCEL or KR_MSG_FILE_OP_RESULT }
function KREncodeFileResult(AType: Byte; const M: TKRFileResult): TBytes;
function KRDecodeFileResult(const Data: TBytes; out M: TKRFileResult): Boolean;
function KREncodeFileMkDir(const M: TKRFileMkDir): TBytes;
function KRDecodeFileMkDir(const Data: TBytes; out M: TKRFileMkDir): Boolean;

implementation

const
  HEADER_SIZE = 4;
  MAX_MESSAGE = 4 * 1024 * 1024;

function NewMessage(AType: Byte): TKRWriter;
begin
  Result := TKRWriter.Create;
  Result.WriteU8(AType);
  Result.WriteU8(0);
  Result.WriteU16(0);
end;

function Finish(W: TKRWriter): TBytes;
begin
  try
    Result := W.ToBytes;
  finally
    W.Free;
  end;
end;

function OpenBody(const Data: TBytes; AType: Byte): TKRReader;
begin
  Result := nil;
  if (Length(Data) < HEADER_SIZE) or (Length(Data) > MAX_MESSAGE) or (Data[0] <> AType) then Exit;
  Result := TKRReader.Create(Data, HEADER_SIZE, Length(Data) - HEADER_SIZE);
end;

{ a path or name: never with a NUL }
function ReadPath(R: TKRReader): UTF8String;
var
  I: Integer;
begin
  Result := R.ReadString(KR_MAX_PATH_LENGTH);
  for I := 1 to Length(Result) do
    if Result[I] = #0 then raise EKRProtocolError.Create('NUL in a path');
end;

function ReadStatus(R: TKRReader): TKRFileStatus;
var
  B: Byte;
begin
  B := R.ReadU8;
  if B <= Ord(High(TKRFileStatus)) then Result := TKRFileStatus(B)
  else Result := kfsIoError;   // a status of a newer version is still a failure
end;

function ReadSize(R: TKRReader): QWord;
begin
  Result := R.ReadU64;
  if Result > QWord(High(Int64)) then raise EKRProtocolError.Create('file size out of range');
end;

function KRFileStatusName(S: TKRFileStatus): string;
const
  N: array[TKRFileStatus] of string = ('ok', 'not allowed', 'not found', 'access denied',
    'already present', 'disk full', 'read/write error', 'invalid name', 'verification failed',
    'cancelled', 'busy', 'not a regular file', 'changed during the copy', 'protocol error');
begin
  Result := N[S];
end;

function KREncodeFileListReq(const M: TKRFileListReq): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_FILE_LIST_REQ);
  W.WriteU32(M.ReqId);
  W.WriteU32(M.Start);
  W.WriteString(M.Path);
  Result := Finish(W);
end;

function KRDecodeFileListReq(const Data: TBytes; out M: TKRFileListReq): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRFileListReq);
  R := OpenBody(Data, KR_MSG_FILE_LIST_REQ);
  if R = nil then Exit;
  try
    try
      M.ReqId := R.ReadU32;
      M.Start := R.ReadU32;
      M.Path := ReadPath(R);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KRFileEntrySize(const E: TKRFileEntry): Integer;
begin
  Result := 2 + 2 + Length(E.Name) + 2 + Length(E.Path) + 8 + 8;
end;

function KREncodeFileList(const M: TKRFileList): TBytes;
var
  W: TKRWriter;
  I: Integer;
  F: Byte;
begin
  W := NewMessage(KR_MSG_FILE_LIST);
  W.WriteU32(M.ReqId);
  W.WriteU8(Ord(M.Status));
  W.WriteString(M.Path);
  W.WriteString(M.Parent);
  W.WriteU32(M.Total);
  W.WriteU32(M.Start);
  W.WriteBool(M.Truncated);
  W.WriteU16(Length(M.Entries));
  for I := 0 to High(M.Entries) do
  begin
    W.WriteU8(Ord(M.Entries[I].Kind));
    F := 0;
    if M.Entries[I].Link then F := F or 1;
    if M.Entries[I].Hidden then F := F or 2;
    W.WriteU8(F);
    W.WriteString(M.Entries[I].Name);
    W.WriteString(M.Entries[I].Path);
    W.WriteU64(M.Entries[I].Size);
    W.WriteU64(QWord(M.Entries[I].MTime));
  end;
  Result := Finish(W);
end;

function KRDecodeFileList(const Data: TBytes; out M: TKRFileList): Boolean;
var
  R: TKRReader;
  I, N: Integer;
  B: Byte;
begin
  Result := False;
  M := Default(TKRFileList);
  R := OpenBody(Data, KR_MSG_FILE_LIST);
  if R = nil then Exit;
  try
    try
      M.ReqId := R.ReadU32;
      M.Status := ReadStatus(R);
      M.Path := ReadPath(R);
      M.Parent := ReadPath(R);
      M.Total := R.ReadU32;
      M.Start := R.ReadU32;
      M.Truncated := R.ReadBool;
      N := R.ReadU16;
      if N > KR_MAX_LIST_PAGE then raise EKRProtocolError.Create('too many entries');
      SetLength(M.Entries, N);
      for I := 0 to N - 1 do
      begin
        B := R.ReadU8;
        if B <= Ord(High(TKRFileKind)) then M.Entries[I].Kind := TKRFileKind(B)
        else M.Entries[I].Kind := kfkOther;
        B := R.ReadU8;
        M.Entries[I].Link := (B and 1) <> 0;
        M.Entries[I].Hidden := (B and 2) <> 0;
        M.Entries[I].Name := ReadPath(R);
        M.Entries[I].Path := ReadPath(R);
        M.Entries[I].Size := ReadSize(R);
        M.Entries[I].MTime := Int64(R.ReadU64);
      end;
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeFilePut(const M: TKRFilePut): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_FILE_PUT);
  W.WriteU32(M.Id);
  W.WriteU8(Ord(M.Conflict));
  W.WriteString(M.DestDir);
  W.WriteString(M.RelPath);
  W.WriteU64(M.Size);
  W.WriteU64(QWord(M.MTime));
  W.WriteString(M.Key);
  W.WriteBool(M.Resume);
  Result := Finish(W);
end;

function KRDecodeFilePut(const Data: TBytes; out M: TKRFilePut): Boolean;
var
  R: TKRReader;
  B: Byte;
  I: Integer;
begin
  Result := False;
  M := Default(TKRFilePut);
  R := OpenBody(Data, KR_MSG_FILE_PUT);
  if R = nil then Exit;
  try
    try
      M.Id := R.ReadU32;
      B := R.ReadU8;
      if B > Ord(High(TKRFileConflict)) then raise EKRProtocolError.Create('invalid conflict rule');
      M.Conflict := TKRFileConflict(B);
      M.DestDir := ReadPath(R);
      M.RelPath := ReadPath(R);
      M.Size := ReadSize(R);
      M.MTime := Int64(R.ReadU64);
      M.Key := R.ReadString(KR_MAX_FILE_KEY);
      // becomes part of a file name
      for I := 1 to Length(M.Key) do
        if not (M.Key[I] in ['0'..'9', 'a'..'f']) then
          raise EKRProtocolError.Create('invalid transfer key');
      M.Resume := R.ReadBool;
      Result := (M.RelPath <> '') and (M.Key <> '');
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeFileGet(const M: TKRFileGet): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_FILE_GET);
  W.WriteU32(M.Id);
  W.WriteString(M.Path);
  W.WriteU64(M.Offset);
  W.WriteU64(M.ExpectSize);
  W.WriteU64(QWord(M.ExpectMTime));
  Result := Finish(W);
end;

function KRDecodeFileGet(const Data: TBytes; out M: TKRFileGet): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRFileGet);
  R := OpenBody(Data, KR_MSG_FILE_GET);
  if R = nil then Exit;
  try
    try
      M.Id := R.ReadU32;
      M.Path := ReadPath(R);
      M.Offset := ReadSize(R);
      M.ExpectSize := ReadSize(R);
      M.ExpectMTime := Int64(R.ReadU64);
      Result := M.Path <> '';
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeFileStart(const M: TKRFileStart): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_FILE_START);
  W.WriteU32(M.Id);
  W.WriteU8(Ord(M.Status));
  W.WriteU64(M.Size);
  W.WriteU64(QWord(M.MTime));
  W.WriteU64(M.Offset);
  Result := Finish(W);
end;

function KRDecodeFileStart(const Data: TBytes; out M: TKRFileStart): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRFileStart);
  R := OpenBody(Data, KR_MSG_FILE_START);
  if R = nil then Exit;
  try
    try
      M.Id := R.ReadU32;
      M.Status := ReadStatus(R);
      M.Size := ReadSize(R);
      M.MTime := Int64(R.ReadU64);
      M.Offset := ReadSize(R);
      Result := M.Offset <= M.Size;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeFileData(const M: TKRFileData; ACount: Integer): TBytes;
var
  W: TKRWriter;
begin
  W := TKRWriter.Create(ACount + 32);
  W.WriteU8(KR_MSG_FILE_DATA);
  W.WriteU8(0);
  W.WriteU16(0);
  W.WriteU32(M.Id);
  W.WriteU64(M.Offset);
  W.WriteU32(ACount);
  if ACount > 0 then W.WriteRaw(@M.Data[0], ACount);
  Result := Finish(W);
end;

function KRDecodeFileData(const Data: TBytes; out M: TKRFileData): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRFileData);
  R := OpenBody(Data, KR_MSG_FILE_DATA);
  if R = nil then Exit;
  try
    try
      M.Id := R.ReadU32;
      M.Offset := ReadSize(R);
      M.Data := R.ReadBytes(KR_MAX_FILE_CHUNK);
      Result := Length(M.Data) > 0;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeFileAck(const M: TKRFileAck): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_FILE_ACK);
  W.WriteU32(M.Id);
  W.WriteU64(M.Received);
  Result := Finish(W);
end;

function KRDecodeFileAck(const Data: TBytes; out M: TKRFileAck): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRFileAck);
  R := OpenBody(Data, KR_MSG_FILE_ACK);
  if R = nil then Exit;
  try
    try
      M.Id := R.ReadU32;
      M.Received := ReadSize(R);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeFileEnd(const M: TKRFileEnd): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_FILE_END);
  W.WriteU32(M.Id);
  W.WriteRaw(M.Hash);
  Result := Finish(W);
end;

function KRDecodeFileEnd(const Data: TBytes; out M: TKRFileEnd): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRFileEnd);
  R := OpenBody(Data, KR_MSG_FILE_END);
  if R = nil then Exit;
  try
    try
      M.Id := R.ReadU32;
      M.Hash := R.ReadRaw(KR_FILE_HASH_SIZE);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeFileResult(AType: Byte; const M: TKRFileResult): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(AType);
  W.WriteU32(M.Id);
  W.WriteU8(Ord(M.Status));
  W.WriteString(M.Path);
  Result := Finish(W);
end;

function KRDecodeFileResult(const Data: TBytes; out M: TKRFileResult): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRFileResult);
  if (Length(Data) < HEADER_SIZE) or
     not (Data[0] in [KR_MSG_FILE_RESULT, KR_MSG_FILE_CANCEL, KR_MSG_FILE_OP_RESULT]) then Exit;
  R := OpenBody(Data, Data[0]);
  if R = nil then Exit;
  try
    try
      M.Id := R.ReadU32;
      M.Status := ReadStatus(R);
      M.Path := ReadPath(R);
      Result := True;
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

function KREncodeFileMkDir(const M: TKRFileMkDir): TBytes;
var
  W: TKRWriter;
begin
  W := NewMessage(KR_MSG_FILE_MKDIR);
  W.WriteU32(M.ReqId);
  W.WriteString(M.Dir);
  W.WriteString(M.Name);
  Result := Finish(W);
end;

function KRDecodeFileMkDir(const Data: TBytes; out M: TKRFileMkDir): Boolean;
var
  R: TKRReader;
begin
  Result := False;
  M := Default(TKRFileMkDir);
  R := OpenBody(Data, KR_MSG_FILE_MKDIR);
  if R = nil then Exit;
  try
    try
      M.ReqId := R.ReadU32;
      M.Dir := ReadPath(R);
      M.Name := ReadPath(R);
      Result := (M.Dir <> '') and (M.Name <> '');
    except
      on EKRProtocolError do Result := False;
    end;
  finally
    R.Free;
  end;
end;

end.
