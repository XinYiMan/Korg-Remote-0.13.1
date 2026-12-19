{ KorgRemoteManager - file transfer between the operator and the assisted
  computer (docs/ARCHITECTURE.md, section 13).

  TKRFileServer runs on the assisted computer and only answers.
  TKRFileClient runs on the operator's computer: it keeps the list of the
  copies (files and whole folders, in both directions), does them one at a
  time and survives a network loss, continuing from where it was.

  Both are driven by one worker thread of the session (HandleMessage, Tick);
  the methods marked "any thread" are for the interface. Nothing here knows
  about sessions or encryption: the messages go out through ASend.

  Flow control: the sender keeps a window of unacknowledged bytes and
  adapts it to the measured delay, so that a copy does not fill the queues
  in front of the screen and of the input on a slow line. }
unit KRFileTransfer;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, SyncObjs, KRFileProtocol, KRFileStore, KRCrypto;

type
  TKRFileSend = function(const AMsg: TBytes): Boolean of object;
  TKRFileMaxSize = function: Integer of object;

  { One file going out. }
  TKRFileOut = class
  private
    FId: LongWord;
    FSource: TKRFileSource;
    FAcked: Int64;
    FWindow: Int64;
    FMinDelay: Integer;
    FLastShrink: QWord;
    FMarks: array of record
      Upto: Int64;
      Tick: QWord;
    end;
    FMarkCount: Integer;
    FEndSent: Boolean;
    FBuffer: TBytes;
  public
    { Takes ownership of ASource, already at the first byte to send. }
    constructor Create(AId: LongWord; ASource: TKRFileSource);
    destructor Destroy; override;
    { Sends what the window allows; after the last byte, the hash. }
    function Pump(ASend: TKRFileSend; AMaxMessage: Integer): TKRFileStatus;
    procedure Ack(AReceived: Int64);
    property Id: LongWord read FId;
    property Source: TKRFileSource read FSource;
    property Acked: Int64 read FAcked;
    property Window: Int64 read FWindow;
  end;

  TKRFileEvent = (kfeReceived, kfeSent, kfeRefused);
  TKRFileEventHandler = procedure(AEvent: TKRFileEvent; const APath: string; ASize: Int64;
    AStatus: TKRFileStatus) of object;

  { What the assisted person sees. }
  TKRFileActivity = record
    Active: Boolean;
    Sending: Boolean;          // True: from this computer to the operator
    Name: string;
    Size, Done: Int64;
    FilesReceived, FilesSent: Integer;
  end;

  TKRFileServer = class
  private
    type
      TIncoming = record
        Id: LongWord;
        Sink: TKRFileSink;
      end;
  private
    FSend: TKRFileSend;
    FMaxSize: TKRFileMaxSize;
    FOnEvent: TKRFileEventHandler;
    FLock: TCriticalSection;       // FActivity, FAllowed
    FAllowed: Boolean;
    FActivity: TKRFileActivity;
    FIn: array of TIncoming;
    FOut: array of TKRFileOut;
    FFolder: TKRFolder;            // the folder being listed, page by page
    FFolderAsked: string;
    function FindIn(AId: LongWord): Integer;
    function FindOut(AId: LongWord): Integer;
    procedure RemoveIn(AIndex: Integer);
    procedure RemoveOut(AIndex: Integer);
    procedure Event(AEvent: TKRFileEvent; const APath: string; ASize: Int64; AStatus: TKRFileStatus);
    procedure Show(ASending: Boolean; const APath: string; ASize, ADone: Int64);
    procedure ShowIdle;
    procedure Reply(AType: Byte; AId: LongWord; AStatus: TKRFileStatus; const APath: string = '');
    procedure ReplyStart(AId: LongWord; AStatus: TKRFileStatus; ASize, AMTime, AOffset: Int64);
    procedure DoList(const M: TKRFileListReq);
    procedure DoPut(const M: TKRFilePut);
    procedure DoGet(const M: TKRFileGet);
    procedure PumpOut(AIndex: Integer);
    function GetAllowed: Boolean;
  public
    constructor Create(ASend: TKRFileSend; AMaxSize: TKRFileMaxSize; AOnEvent: TKRFileEventHandler);
    destructor Destroy; override;
    { False: malformed message (protocol violation). }
    function HandleMessage(const AMsg: TBytes): Boolean;
    procedure Tick;
    { any thread: without the permission everything is refused, the copies
      in progress stop at the next message or tick }
    procedure SetAllowed(AValue: Boolean);
    { Link lost: partial files can be resumed for AKeepSeconds (0: deleted). }
    procedure Stop(AKeepSeconds: Integer);
    { any thread }
    function Activity: TKRFileActivity;
  end;

  { ----------------------------------------------------------------- }

  TKRFileItemState = (
    kfiWaiting,
    kfiPreparing,      // reading the folders
    kfiCopying,
    kfiDone,
    kfiPartial,        // a folder with some file not copied
    kfiSkipped,
    kfiFailed,
    kfiCancelled
  );

  { One line of the list: a file or a whole folder. }
  TKRFileItem = record
    Id: LongWord;
    Upload: Boolean;           // True: from the operator to the assisted computer
    IsFolder: Boolean;
    Name: string;
    Source: string;            // full path on the side that sends
    DestDir: string;           // folder on the side that receives ('' = desktop)
    ResultPath: string;        // where it ended up
    State: TKRFileItemState;
    Status: TKRFileStatus;     // why it failed
    FilesTotal, FilesDone, FilesFailed, FilesSkipped: Integer;
    BytesTotal, BytesDone: Int64;
    Speed: Int64;              // bytes per second
    CurrentFile: string;
  end;
  TKRFileItems = array of TKRFileItem;

  TKRFileClient = class
  private
    type
      TJob = record
        Source: string;
        RelPath: string;       // with '/', ends with '/' for a folder
        Size: Int64;
      end;
      TRow = class
      public
        Item: TKRFileItem;     // under FLock
        Cancel: Boolean;       // under FLock
        Conflict: TKRFileConflict;
        { worker thread only }
        Jobs: array of TJob;
        JobCount: Integer;
        JobIndex: Integer;
        Top: string;           // name of the top folder as sent
        NewTop: string;        // as really created
        Pending: TStringList;  // remote folders still to read: rel path
        procedure AddJob(const ASource, ARelPath: string; ASize: Int64);
        destructor Destroy; override;
      end;
      TStep = (stIdle, stListing, stWaitStart, stSending, stWaitResult, stReceiving);
  private
    FSend: TKRFileSend;
    FMaxSize: TKRFileMaxSize;
    FLock: TCriticalSection;
    FRows: TList;
    FNextId: LongWord;
    FFinished: QWord;              // counter of the finished rows
    FAllowed: Boolean;
    { remote folder shown by the interface, under FLock }
    FWanted: string;
    FWantedSet: Boolean;
    FRemote: TKRFolder;
    FRemoteSerial: QWord;
    FMkDirs: TStringList;          // dir + #1 + name
    FOpStatus: TKRFileStatus;
    FOpSerial: QWord;
    { worker thread only }
    FReady: Boolean;
    FRow: TRow;
    FStep: TStep;
    FJobId: LongWord;
    FJobKey: string;
    FResume: Boolean;
    FOut: TKRFileOut;
    FSink: TKRFileSink;
    FJobDone: Int64;               // bytes of the current file counted in the row
    FListId: LongWord;             // request of the interface, 0 = none
    FListPart: TKRFolder;
    FScanId: LongWord;             // request of a folder being copied
    FScanRel: string;
    FScanPath: string;
    FSpeedTick: QWord;
    FSpeedBytes: Int64;
    FMoved: Int64;                 // bytes moved since ever
    function NewId: LongWord;
    function AddRow(AUpload, AFolder: Boolean; const ASource, AName, ADestDir: string;
      AConflict: TKRFileConflict): LongWord;
    function FindRow(AId: LongWord): TRow;
    procedure SetRowState(ARow: TRow; AState: TKRFileItemState; AStatus: TKRFileStatus);
    procedure NextRow;
    procedure StartRow;
    procedure ScanLocal(const APath, ARel: string);
    procedure AskScan;
    procedure StartJob;
    procedure JobProgress(ADone: Int64);
    procedure JobFinished(AStatus: TKRFileStatus; const APath: string);
    procedure DropJob(ATellPeer: Boolean; AStatus: TKRFileStatus);
    procedure FinishRow;
    procedure FailRow(AStatus: TKRFileStatus);
    function JobRel(const AJob: TJob): string;
    procedure PumpOut;
    procedure AskFolder;
    procedure HandleList(const M: TKRFileList);
    procedure HandleStart(const M: TKRFileStart);
    function IsCancelled(ARow: TRow): Boolean;
  public
    constructor Create(ASend: TKRFileSend; AMaxSize: TKRFileMaxSize);
    destructor Destroy; override;
    { worker thread }
    function HandleMessage(const AMsg: TBytes): Boolean;
    procedure Tick;
    { called while no worker is running }
    procedure LinkUp;
    procedure LinkDown;
    { End of the session: what is not finished never will be. }
    procedure Abort;
    { --- any thread --- }
    { What the assisted computer allows; False fails the copies in progress. }
    procedure SetAllowed(AValue: Boolean);
    { ALocal: file or folder of this computer. ADestDir = '': the desktop of
      the assisted person. }
    function Upload(const ALocal, ADestDir: string; AConflict: TKRFileConflict): LongWord;
    function Download(const ARemote: string; AFolder: Boolean; const ADestDir: string;
      AConflict: TKRFileConflict): LongWord;
    procedure Cancel(AId: LongWord);
    procedure CancelAll;
    procedure ClearFinished;
    function Items: TKRFileItems;
    { Grows by one each time a copy ends (well or badly). }
    function FinishedCount: QWord;
    function Busy: Boolean;
    { Asks a folder of the assisted computer ('' = the places); the answer
      is in RemoteFolder when RemoteSerial changes. }
    procedure RequestFolder(const APath: string);
    function RemoteSerial: QWord;
    function RemoteFolder: TKRFolder;
    procedure RequestMakeFolder(const ADir, AName: string);
    { Result of the last RequestMakeFolder. }
    function OperationResult(out AStatus: TKRFileStatus): QWord;
  end;

{ Last component of a path of any system. }
function KRAnyFileName(const APath: string): string;
{ Joins a folder and a name with the separator the folder uses. }
function KRJoinRemote(const ADir, AName: string): string;
function KRFileItemFinished(AState: TKRFileItemState): Boolean;

implementation

const
  MAX_ACTIVE = 4;                       // server: copies at the same time, each way
  WINDOW_MIN = 64 * 1024;
  WINDOW_START = 256 * 1024;
  WINDOW_MAX = 4 * 1024 * 1024;
  CHUNK_MAX = 32 * 1024;
  DELAY_GOOD_MS = 120;                  // above the smallest delay seen
  DELAY_BAD_MS = 300;
  MAX_ROW_FILES = 200000;

function KRAnyFileName(const APath: string): string;
var
  I, L: Integer;
begin
  L := Length(APath);
  while (L > 0) and (APath[L] in ['/', '\']) do Dec(L);
  I := L;
  while (I > 0) and not (APath[I] in ['/', '\']) do Dec(I);
  Result := Copy(APath, I + 1, L - I);
end;

function KRJoinRemote(const ADir, AName: string): string;
var
  Sep: string;
begin
  if ADir = '' then Exit(AName);
  if ADir[1] = '/' then Sep := '/' else Sep := '\';
  if ADir[Length(ADir)] = Sep[1] then Result := ADir + AName
  else Result := ADir + Sep + AName;
end;

function KRFileItemFinished(AState: TKRFileItemState): Boolean;
begin
  Result := AState >= kfiDone;
end;

function ChunkFor(AMaxMessage: Integer): Integer;
begin
  Result := AMaxMessage - 64;
  if Result > CHUNK_MAX then Result := CHUNK_MAX;
  if Result < 1024 then Result := 1024;
end;

{ ===================================================================== }
{ TKRFileOut                                                            }
{ ===================================================================== }

constructor TKRFileOut.Create(AId: LongWord; ASource: TKRFileSource);
begin
  inherited Create;
  FId := AId;
  FSource := ASource;
  FAcked := ASource.Offset;
  FWindow := WINDOW_START;
  FMinDelay := MaxInt;
end;

destructor TKRFileOut.Destroy;
begin
  FSource.Free;
  inherited Destroy;
end;

function TKRFileOut.Pump(ASend: TKRFileSend; AMaxMessage: Integer): TKRFileStatus;
var
  M: TKRFileData;
  E: TKRFileEnd;
  Chunk, N: Integer;
begin
  Result := kfsOk;
  if FEndSent then Exit;
  Chunk := ChunkFor(AMaxMessage);
  while (FSource.Offset < FSource.Size) and (FSource.Offset - FAcked < FWindow) do
  begin
    M.Id := FId;
    M.Offset := FSource.Offset;
    Result := FSource.Read(FBuffer, Chunk, N);
    if Result <> kfsOk then Exit;
    M.Data := FBuffer;
    if not ASend(KREncodeFileData(M, N)) then Exit;  // the link is gone: the session knows
    if FMarkCount >= Length(FMarks) then SetLength(FMarks, FMarkCount + 64);
    FMarks[FMarkCount].Upto := FSource.Offset;
    FMarks[FMarkCount].Tick := GetTickCount64;
    Inc(FMarkCount);
  end;
  if FSource.Offset >= FSource.Size then
  begin
    FEndSent := True;
    E.Id := FId;
    E.Hash := FSource.Hash;
    ASend(KREncodeFileEnd(E));
  end;
end;

procedure TKRFileOut.Ack(AReceived: Int64);
var
  N, I, D: Integer;
  Now64: QWord;
begin
  if (AReceived <= FAcked) or (AReceived > FSource.Offset) then Exit;
  FAcked := AReceived;
  Now64 := GetTickCount64;
  N := 0;
  D := -1;
  while (N < FMarkCount) and (FMarks[N].Upto <= AReceived) do
  begin
    D := Now64 - FMarks[N].Tick;
    Inc(N);
  end;
  if N = 0 then Exit;
  for I := N to FMarkCount - 1 do FMarks[I - N] := FMarks[I];
  Dec(FMarkCount, N);
  if D < FMinDelay then FMinDelay := D;
  if D <= FMinDelay + DELAY_GOOD_MS then
  begin
    if FWindow < WINDOW_MAX then Inc(FWindow, CHUNK_MAX);
  end
  else if (D > FMinDelay + DELAY_BAD_MS) and (Now64 - FLastShrink > QWord(D)) then
  begin
    // once per round trip
    FLastShrink := Now64;
    FWindow := FWindow * 2 div 3;
    if FWindow < WINDOW_MIN then FWindow := WINDOW_MIN;
  end;
end;

{ ===================================================================== }
{ TKRFileServer                                                         }
{ ===================================================================== }

constructor TKRFileServer.Create(ASend: TKRFileSend; AMaxSize: TKRFileMaxSize;
  AOnEvent: TKRFileEventHandler);
begin
  inherited Create;
  FSend := ASend;
  FMaxSize := AMaxSize;
  FOnEvent := AOnEvent;
  FLock := TCriticalSection.Create;
end;

destructor TKRFileServer.Destroy;
begin
  Stop(0);
  FLock.Free;
  inherited Destroy;
end;

procedure TKRFileServer.Stop(AKeepSeconds: Integer);
var
  P: string;
begin
  while Length(FIn) > 0 do
  begin
    if AKeepSeconds > 0 then
    begin
      P := FIn[High(FIn)].Sink.PartPath;
      FIn[High(FIn)].Sink.KeepPart;
      KRRememberPart(P, AKeepSeconds);
    end;
    RemoveIn(High(FIn));
  end;
  while Length(FOut) > 0 do RemoveOut(High(FOut));
  ShowIdle;
end;

function TKRFileServer.GetAllowed: Boolean;
begin
  FLock.Enter;
  Result := FAllowed;
  FLock.Leave;
end;

procedure TKRFileServer.SetAllowed(AValue: Boolean);
begin
  FLock.Enter;
  FAllowed := AValue;
  FLock.Leave;
end;

function TKRFileServer.Activity: TKRFileActivity;
begin
  FLock.Enter;
  try
    Result := FActivity;
  finally
    FLock.Leave;
  end;
end;

procedure TKRFileServer.Show(ASending: Boolean; const APath: string; ASize, ADone: Int64);
begin
  FLock.Enter;
  try
    FActivity.Active := True;
    FActivity.Sending := ASending;
    FActivity.Name := ExtractFileName(APath);
    FActivity.Size := ASize;
    FActivity.Done := ADone;
  finally
    FLock.Leave;
  end;
end;

procedure TKRFileServer.ShowIdle;
begin
  if (Length(FIn) > 0) or (Length(FOut) > 0) then Exit;
  FLock.Enter;
  FActivity.Active := False;
  FLock.Leave;
end;

procedure TKRFileServer.Event(AEvent: TKRFileEvent; const APath: string; ASize: Int64;
  AStatus: TKRFileStatus);
begin
  FLock.Enter;
  case AEvent of
    kfeReceived: Inc(FActivity.FilesReceived);
    kfeSent: Inc(FActivity.FilesSent);
  end;
  FLock.Leave;
  if Assigned(FOnEvent) then FOnEvent(AEvent, APath, ASize, AStatus);
end;

function TKRFileServer.FindIn(AId: LongWord): Integer;
begin
  for Result := 0 to High(FIn) do
    if FIn[Result].Id = AId then Exit;
  Result := -1;
end;

function TKRFileServer.FindOut(AId: LongWord): Integer;
begin
  for Result := 0 to High(FOut) do
    if FOut[Result].Id = AId then Exit;
  Result := -1;
end;

procedure TKRFileServer.RemoveIn(AIndex: Integer);
begin
  FIn[AIndex].Sink.Free;
  FIn[AIndex] := FIn[High(FIn)];
  SetLength(FIn, Length(FIn) - 1);
end;

procedure TKRFileServer.RemoveOut(AIndex: Integer);
begin
  FOut[AIndex].Free;
  FOut[AIndex] := FOut[High(FOut)];
  SetLength(FOut, Length(FOut) - 1);
end;

procedure TKRFileServer.Reply(AType: Byte; AId: LongWord; AStatus: TKRFileStatus; const APath: string);
var
  M: TKRFileResult;
begin
  M.Id := AId;
  M.Status := AStatus;
  M.Path := APath;
  FSend(KREncodeFileResult(AType, M));
end;

procedure TKRFileServer.ReplyStart(AId: LongWord; AStatus: TKRFileStatus; ASize, AMTime, AOffset: Int64);
var
  M: TKRFileStart;
begin
  M.Id := AId;
  M.Status := AStatus;
  M.Size := ASize;
  M.MTime := AMTime;
  M.Offset := AOffset;
  FSend(KREncodeFileStart(M));
end;

procedure TKRFileServer.DoList(const M: TKRFileListReq);
var
  A: TKRFileList;
  I, Room: Integer;
begin
  A := Default(TKRFileList);
  A.ReqId := M.ReqId;
  A.Path := M.Path;
  if not GetAllowed then
  begin
    A.Status := kfsNotAllowed;
    FSend(KREncodeFileList(A));
    Exit;
  end;
  if (M.Start = 0) or (FFolderAsked <> M.Path) then
  begin
    FFolder := KRListFolder(M.Path);
    FFolderAsked := M.Path;
  end;
  A.Status := FFolder.Status;
  A.Path := FFolder.Path;
  A.Parent := FFolder.Parent;
  A.Truncated := FFolder.Truncated;
  A.Total := Length(FFolder.Entries);
  A.Start := M.Start;
  // one page at a time, asked by the operator: the queue never fills
  Room := FMaxSize();
  if Room > 48 * 1024 then Room := 48 * 1024;
  Dec(Room, 64 + Length(A.Path) + Length(A.Parent));
  I := M.Start;
  while (I < Length(FFolder.Entries)) and (Length(A.Entries) < KR_MAX_LIST_PAGE) do
  begin
    Dec(Room, KRFileEntrySize(FFolder.Entries[I]));
    if (Room < 0) and (Length(A.Entries) > 0) then Break;
    SetLength(A.Entries, Length(A.Entries) + 1);
    A.Entries[High(A.Entries)] := FFolder.Entries[I];
    Inc(I);
  end;
  if I >= Length(FFolder.Entries) then
  begin
    FFolder := Default(TKRFolder);   // last page: memory released
    FFolderAsked := #0;
  end;
  FSend(KREncodeFileList(A));
end;

procedure TKRFileServer.DoPut(const M: TKRFilePut);
var
  S: TKRFileSink;
  St: TKRFileStatus;
  Dir, P, N, Rel: string;
begin
  Dir := M.DestDir;
  if Dir = '' then Dir := KRDesktopFolder;
  Rel := M.RelPath;
  if not GetAllowed then
  begin
    ReplyStart(M.Id, kfsNotAllowed, 0, 0, 0);
    Event(kfeRefused, KRJoinRemote(Dir, Rel), M.Size, kfsNotAllowed);
    Exit;
  end;
  if Rel[Length(Rel)] = '/' then
  begin
    // only a folder; a new one when "keep both" and it is the top one
    P := '';
    if (M.Conflict = kfcKeepBoth) and KRSafeRelPath(Rel, N) and (Pos(PathDelim, N) = 0) then
      Rel := ExtractFileName(KRFreeName(IncludeTrailingPathDelimiter(Dir) + N));
    St := KRMakeFolder(Dir, Rel, P);
    Reply(KR_MSG_FILE_RESULT, M.Id, St, P);
    Exit;
  end;
  if (Length(FIn) >= MAX_ACTIVE) or (FindIn(M.Id) >= 0) then
  begin
    ReplyStart(M.Id, kfsBusy, 0, 0, 0);
    Exit;
  end;
  S := TKRFileSink.Create;
  St := S.Open(Dir, Rel, M.Size, M.MTime, M.Conflict, M.Key, M.Resume);
  if St <> kfsOk then
  begin
    ReplyStart(M.Id, St, 0, 0, 0);
    if St <> kfsExists then Event(kfeRefused, KRJoinRemote(Dir, Rel), M.Size, St);
    S.Free;
    Exit;
  end;
  SetLength(FIn, Length(FIn) + 1);
  FIn[High(FIn)].Id := M.Id;
  FIn[High(FIn)].Sink := S;
  Show(False, S.FinalPath, S.Size, S.Received);
  ReplyStart(M.Id, kfsOk, S.Size, S.MTime, S.Received);
end;

procedure TKRFileServer.DoGet(const M: TKRFileGet);
var
  S: TKRFileSource;
  St: TKRFileStatus;
  Offset: Int64;
begin
  if not GetAllowed then
  begin
    ReplyStart(M.Id, kfsNotAllowed, 0, 0, 0);
    Event(kfeRefused, M.Path, 0, kfsNotAllowed);
    Exit;
  end;
  if (Length(FOut) >= MAX_ACTIVE) or (FindOut(M.Id) >= 0) then
  begin
    ReplyStart(M.Id, kfsBusy, 0, 0, 0);
    Exit;
  end;
  S := TKRFileSource.Create;
  St := S.Open(M.Path);
  Offset := 0;
  if (St = kfsOk) and (M.Offset > 0) and (Int64(M.ExpectSize) = S.Size) and
     (M.ExpectMTime = S.MTime) and (Int64(M.Offset) <= S.Size) then
  begin
    Offset := M.Offset;
    St := S.SkipTo(Offset);
  end;
  if St <> kfsOk then
  begin
    ReplyStart(M.Id, St, 0, 0, 0);
    Event(kfeRefused, M.Path, 0, St);
    S.Free;
    Exit;
  end;
  SetLength(FOut, Length(FOut) + 1);
  FOut[High(FOut)] := TKRFileOut.Create(M.Id, S);
  Show(True, S.Path, S.Size, Offset);
  ReplyStart(M.Id, kfsOk, S.Size, S.MTime, Offset);
  PumpOut(High(FOut));
end;

procedure TKRFileServer.PumpOut(AIndex: Integer);
var
  St: TKRFileStatus;
  O: TKRFileOut;
begin
  O := FOut[AIndex];
  St := O.Pump(FSend, FMaxSize());
  Show(True, O.Source.Path, O.Source.Size, O.Acked);
  if St <> kfsOk then
  begin
    Reply(KR_MSG_FILE_CANCEL, O.Id, St);
    Event(kfeRefused, O.Source.Path, O.Source.Size, St);
    RemoveOut(AIndex);
    ShowIdle;
  end;
end;

function TKRFileServer.HandleMessage(const AMsg: TBytes): Boolean;
var
  LR: TKRFileListReq;
  PU: TKRFilePut;
  GE: TKRFileGet;
  DA: TKRFileData;
  AK: TKRFileAck;
  EN: TKRFileEnd;
  RE: TKRFileResult;
  MK: TKRFileMkDir;
  I: Integer;
  St: TKRFileStatus;
  P: string;
begin
  Result := False;
  if Length(AMsg) < 4 then Exit;
  Tick;   // a permission withdrawn counts from now
  case AMsg[0] of
    KR_MSG_FILE_LIST_REQ:
      begin
        Result := KRDecodeFileListReq(AMsg, LR);
        if Result then DoList(LR);
      end;
    KR_MSG_FILE_PUT:
      begin
        Result := KRDecodeFilePut(AMsg, PU);
        if Result then DoPut(PU);
      end;
    KR_MSG_FILE_GET:
      begin
        Result := KRDecodeFileGet(AMsg, GE);
        if Result then DoGet(GE);
      end;
    KR_MSG_FILE_DATA:
      begin
        Result := KRDecodeFileData(AMsg, DA);
        if not Result then Exit;
        I := FindIn(DA.Id);
        if I < 0 then Exit;      // cancelled meanwhile
        St := FIn[I].Sink.Write(DA.Offset, DA.Data);
        if St <> kfsOk then
        begin
          Reply(KR_MSG_FILE_CANCEL, DA.Id, St);
          Event(kfeRefused, FIn[I].Sink.FinalPath, FIn[I].Sink.Size, St);
          RemoveIn(I);
          ShowIdle;
          Exit;
        end;
        AK.Id := DA.Id;
        AK.Received := FIn[I].Sink.Received;
        FSend(KREncodeFileAck(AK));
        Show(False, FIn[I].Sink.FinalPath, FIn[I].Sink.Size, FIn[I].Sink.Received);
      end;
    KR_MSG_FILE_ACK:
      begin
        Result := KRDecodeFileAck(AMsg, AK);
        if not Result then Exit;
        I := FindOut(AK.Id);
        if I < 0 then Exit;
        FOut[I].Ack(AK.Received);
        PumpOut(I);
      end;
    KR_MSG_FILE_END:
      begin
        Result := KRDecodeFileEnd(AMsg, EN);
        if not Result then Exit;
        I := FindIn(EN.Id);
        if I < 0 then Exit;
        St := FIn[I].Sink.Finish(EN.Hash);
        P := FIn[I].Sink.FinalPath;
        if St = kfsOk then Event(kfeReceived, P, FIn[I].Sink.Size, St)
        else Event(kfeRefused, P, FIn[I].Sink.Size, St);
        RemoveIn(I);
        ShowIdle;
        Reply(KR_MSG_FILE_RESULT, EN.Id, St, P);
      end;
    KR_MSG_FILE_RESULT:
      begin
        // the operator has the file
        Result := KRDecodeFileResult(AMsg, RE);
        if not Result then Exit;
        I := FindOut(RE.Id);
        if I < 0 then Exit;
        if RE.Status = kfsOk then Event(kfeSent, FOut[I].Source.Path, FOut[I].Source.Size, kfsOk)
        else Event(kfeRefused, FOut[I].Source.Path, FOut[I].Source.Size, RE.Status);
        RemoveOut(I);
        ShowIdle;
      end;
    KR_MSG_FILE_CANCEL:
      begin
        Result := KRDecodeFileResult(AMsg, RE);
        if not Result then Exit;
        I := FindIn(RE.Id);
        if I >= 0 then
        begin
          Event(kfeRefused, FIn[I].Sink.FinalPath, FIn[I].Sink.Size, RE.Status);
          RemoveIn(I);
        end;
        I := FindOut(RE.Id);
        if I >= 0 then
        begin
          Event(kfeRefused, FOut[I].Source.Path, FOut[I].Source.Size, RE.Status);
          RemoveOut(I);
        end;
        ShowIdle;
      end;
    KR_MSG_FILE_MKDIR:
      begin
        Result := KRDecodeFileMkDir(AMsg, MK);
        if not Result then Exit;
        P := '';
        if not GetAllowed then St := kfsNotAllowed
        else if FileExists(KRJoinRemote(MK.Dir, MK.Name)) or
          DirectoryExists(KRJoinRemote(MK.Dir, MK.Name)) then St := kfsExists
        else if Pos('/', MK.Name) > 0 then St := kfsBadName
        else St := KRMakeFolder(MK.Dir, MK.Name, P);
        Reply(KR_MSG_FILE_OP_RESULT, MK.ReqId, St, P);
      end;
  else
    Result := True;   // a message of a newer version
  end;
end;

procedure TKRFileServer.Tick;
var
  I: Integer;
begin
  if GetAllowed then Exit;
  for I := High(FIn) downto 0 do
  begin
    Reply(KR_MSG_FILE_CANCEL, FIn[I].Id, kfsNotAllowed);
    Event(kfeRefused, FIn[I].Sink.FinalPath, FIn[I].Sink.Size, kfsNotAllowed);
    RemoveIn(I);
  end;
  for I := High(FOut) downto 0 do
  begin
    Reply(KR_MSG_FILE_CANCEL, FOut[I].Id, kfsNotAllowed);
    Event(kfeRefused, FOut[I].Source.Path, FOut[I].Source.Size, kfsNotAllowed);
    RemoveOut(I);
  end;
  ShowIdle;
end;

{ ===================================================================== }
{ TKRFileClient                                                         }
{ ===================================================================== }

destructor TKRFileClient.TRow.Destroy;
begin
  Pending.Free;
  inherited Destroy;
end;

procedure TKRFileClient.TRow.AddJob(const ASource, ARelPath: string; ASize: Int64);
begin
  if JobCount >= Length(Jobs) then SetLength(Jobs, JobCount * 2 + 16);
  Jobs[JobCount].Source := ASource;
  Jobs[JobCount].RelPath := ARelPath;
  Jobs[JobCount].Size := ASize;
  Inc(JobCount);
end;

constructor TKRFileClient.Create(ASend: TKRFileSend; AMaxSize: TKRFileMaxSize);
begin
  inherited Create;
  FSend := ASend;
  FMaxSize := AMaxSize;
  FLock := TCriticalSection.Create;
  FRows := TList.Create;
  FMkDirs := TStringList.Create;
end;

destructor TKRFileClient.Destroy;
var
  I: Integer;
begin
  FreeAndNil(FOut);
  FreeAndNil(FSink);
  for I := 0 to FRows.Count - 1 do TRow(FRows[I]).Free;
  FRows.Free;
  FMkDirs.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKRFileClient.NewId: LongWord;
begin
  FLock.Enter;
  Inc(FNextId);
  Result := FNextId;
  FLock.Leave;
end;

function TKRFileClient.AddRow(AUpload, AFolder: Boolean; const ASource, AName, ADestDir: string;
  AConflict: TKRFileConflict): LongWord;
var
  R: TRow;
begin
  R := TRow.Create;
  R.Conflict := AConflict;
  R.Item.Upload := AUpload;
  R.Item.IsFolder := AFolder;
  R.Item.Source := ASource;
  R.Item.Name := AName;
  R.Item.DestDir := ADestDir;
  Result := NewId;
  R.Item.Id := Result;
  FLock.Enter;
  try
    FRows.Add(R);
  finally
    FLock.Leave;
  end;
end;

function TKRFileClient.Upload(const ALocal, ADestDir: string; AConflict: TKRFileConflict): LongWord;
var
  P: string;
begin
  P := ExcludeTrailingPathDelimiter(ExpandFileName(ALocal));
  Result := AddRow(True, DirectoryExists(P), P, ExtractFileName(P), ADestDir, AConflict);
end;

function TKRFileClient.Download(const ARemote: string; AFolder: Boolean; const ADestDir: string;
  AConflict: TKRFileConflict): LongWord;
begin
  Result := AddRow(False, AFolder, ARemote, KRAnyFileName(ARemote), ADestDir, AConflict);
end;

function TKRFileClient.FindRow(AId: LongWord): TRow;
var
  I: Integer;
begin
  for I := 0 to FRows.Count - 1 do
    if TRow(FRows[I]).Item.Id = AId then Exit(TRow(FRows[I]));
  Result := nil;
end;

procedure TKRFileClient.Cancel(AId: LongWord);
var
  R: TRow;
begin
  FLock.Enter;
  try
    R := FindRow(AId);
    if Assigned(R) and not KRFileItemFinished(R.Item.State) then R.Cancel := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKRFileClient.CancelAll;
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := 0 to FRows.Count - 1 do
      if not KRFileItemFinished(TRow(FRows[I]).Item.State) then TRow(FRows[I]).Cancel := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKRFileClient.ClearFinished;
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := FRows.Count - 1 downto 0 do
      if KRFileItemFinished(TRow(FRows[I]).Item.State) then
      begin
        TRow(FRows[I]).Free;
        FRows.Delete(I);
      end;
  finally
    FLock.Leave;
  end;
end;

function TKRFileClient.Items: TKRFileItems;
var
  I: Integer;
begin
  Result := nil;
  FLock.Enter;
  try
    SetLength(Result, FRows.Count);
    for I := 0 to FRows.Count - 1 do Result[I] := TRow(FRows[I]).Item;
  finally
    FLock.Leave;
  end;
end;

function TKRFileClient.FinishedCount: QWord;
begin
  FLock.Enter;
  Result := FFinished;
  FLock.Leave;
end;

function TKRFileClient.Busy: Boolean;
var
  I: Integer;
begin
  Result := False;
  FLock.Enter;
  try
    for I := 0 to FRows.Count - 1 do
      if not KRFileItemFinished(TRow(FRows[I]).Item.State) then Exit(True);
  finally
    FLock.Leave;
  end;
end;

procedure TKRFileClient.RequestFolder(const APath: string);
begin
  FLock.Enter;
  try
    FWanted := APath;
    FWantedSet := True;
  finally
    FLock.Leave;
  end;
end;

function TKRFileClient.RemoteSerial: QWord;
begin
  FLock.Enter;
  Result := FRemoteSerial;
  FLock.Leave;
end;

function TKRFileClient.RemoteFolder: TKRFolder;
begin
  FLock.Enter;
  try
    Result := FRemote;
  finally
    FLock.Leave;
  end;
end;

procedure TKRFileClient.RequestMakeFolder(const ADir, AName: string);
begin
  FLock.Enter;
  try
    FMkDirs.Add(ADir + #1 + AName);
  finally
    FLock.Leave;
  end;
end;

function TKRFileClient.OperationResult(out AStatus: TKRFileStatus): QWord;
begin
  FLock.Enter;
  try
    AStatus := FOpStatus;
    Result := FOpSerial;
  finally
    FLock.Leave;
  end;
end;

procedure TKRFileClient.SetAllowed(AValue: Boolean);
begin
  FLock.Enter;
  FAllowed := AValue;
  FLock.Leave;
end;

function TKRFileClient.IsCancelled(ARow: TRow): Boolean;
begin
  FLock.Enter;
  Result := ARow.Cancel;
  FLock.Leave;
end;

procedure TKRFileClient.SetRowState(ARow: TRow; AState: TKRFileItemState; AStatus: TKRFileStatus);
begin
  FLock.Enter;
  try
    if KRFileItemFinished(AState) and not KRFileItemFinished(ARow.Item.State) then Inc(FFinished);
    ARow.Item.State := AState;
    if AStatus <> kfsOk then ARow.Item.Status := AStatus;
    if KRFileItemFinished(AState) then
    begin
      ARow.Item.Speed := 0;
      ARow.Item.CurrentFile := '';
    end;
  finally
    FLock.Leave;
  end;
end;

{ --- link --- }

procedure TKRFileClient.LinkUp;
begin
  FReady := True;
  FListId := 0;
end;

procedure TKRFileClient.LinkDown;
begin
  FReady := False;
  FListId := 0;
  FScanId := 0;
  // the current file starts again from what the other side really has; the
  // received part stays open here
  if FStep in [stWaitStart, stSending, stWaitResult, stReceiving] then
  begin
    FResume := True;
    FreeAndNil(FOut);
    FStep := stIdle;
  end
  else if FStep = stListing then
    FStep := stIdle;
  if Assigned(FRow) then
  begin
    FLock.Enter;
    FRow.Item.Speed := 0;
    FLock.Leave;
  end;
end;

procedure TKRFileClient.Abort;
var
  I: Integer;
begin
  FReady := False;
  FreeAndNil(FOut);
  FreeAndNil(FSink);
  FStep := stIdle;
  FRow := nil;
  for I := 0 to FRows.Count - 1 do
    if not KRFileItemFinished(TRow(FRows[I]).Item.State) then
      SetRowState(TRow(FRows[I]), kfiCancelled, kfsCancelled);
end;

{ --- worker --- }

procedure TKRFileClient.Tick;
var
  Now64: QWord;
  I: Integer;
  R: TRow;
  Ok: Boolean;
begin
  if not FReady then Exit;
  FLock.Enter;
  Ok := FAllowed;
  FLock.Leave;
  // rows cancelled while waiting
  R := nil;
  repeat
    FLock.Enter;
    try
      R := nil;
      for I := 0 to FRows.Count - 1 do
        if (TRow(FRows[I]).Item.State = kfiWaiting) and (TRow(FRows[I]) <> FRow) and
           (TRow(FRows[I]).Cancel or not Ok) then
        begin
          R := TRow(FRows[I]);
          Break;
        end;
    finally
      FLock.Leave;
    end;
    if Assigned(R) then
      if Ok then SetRowState(R, kfiCancelled, kfsCancelled)
      else SetRowState(R, kfiFailed, kfsNotAllowed);
  until R = nil;
  if Assigned(FRow) then
  begin
    if IsCancelled(FRow) then
    begin
      DropJob(True, kfsCancelled);
      R := FRow;
      FRow := nil;
      SetRowState(R, kfiCancelled, kfsCancelled);
    end
    else if not Ok then
    begin
      DropJob(True, kfsNotAllowed);
      R := FRow;
      FRow := nil;
      SetRowState(R, kfiFailed, kfsNotAllowed);
    end;
  end;
  if Ok then AskFolder;
  if FRow = nil then
  begin
    if Ok then NextRow;
  end
  else if FStep = stIdle then
  begin
    // after a reconnection: the folder scan or the file goes on
    if FRow.JobIndex < 0 then AskScan else StartJob;
  end;
  Now64 := GetTickCount64;
  if Now64 - FSpeedTick >= 1000 then
  begin
    if Assigned(FRow) and (FSpeedTick <> 0) then
    begin
      FLock.Enter;
      try
        I := (FMoved - FSpeedBytes) * 1000 div Int64(Now64 - FSpeedTick);
        if FRow.Item.Speed = 0 then FRow.Item.Speed := I
        else FRow.Item.Speed := (FRow.Item.Speed * 2 + I) div 3;
      finally
        FLock.Leave;
      end;
    end;
    FSpeedTick := Now64;
    FSpeedBytes := FMoved;
  end;
end;

procedure TKRFileClient.AskFolder;
var
  Q: TKRFileListReq;
  MK: TKRFileMkDir;
  S: string;
  P: Integer;
begin
  S := '';
  FLock.Enter;
  try
    if FMkDirs.Count > 0 then
    begin
      S := FMkDirs[0];
      FMkDirs.Delete(0);
    end;
  finally
    FLock.Leave;
  end;
  if S <> '' then
  begin
    P := Pos(#1, S);
    MK.ReqId := NewId;
    MK.Dir := Copy(S, 1, P - 1);
    MK.Name := Copy(S, P + 1, MaxInt);
    FSend(KREncodeFileMkDir(MK));
  end;
  FLock.Enter;
  try
    if not FWantedSet then Exit;   // a new request replaces the one in progress
    FWantedSet := False;
    Q.Path := FWanted;
  finally
    FLock.Leave;
  end;
  FListId := NewId;
  FListPart := Default(TKRFolder);
  Q.ReqId := FListId;
  Q.Start := 0;
  FSend(KREncodeFileListReq(Q));
end;

procedure TKRFileClient.NextRow;
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := 0 to FRows.Count - 1 do
      if TRow(FRows[I]).Item.State = kfiWaiting then
      begin
        FRow := TRow(FRows[I]);
        Break;
      end;
  finally
    FLock.Leave;
  end;
  if Assigned(FRow) then StartRow;
end;

procedure TKRFileClient.StartRow;
var
  SafeTop: string;
begin
  SetRowState(FRow, kfiPreparing, kfsOk);
  FResume := False;
  FRow.JobIndex := -1;
  FRow.Top := FRow.Item.Name;
  FRow.NewTop := FRow.Top;
  if FRow.Top = '' then
  begin
    FailRow(kfsBadName);     // the root of a drive
    Exit;
  end;
  if not FRow.Item.IsFolder then
  begin
    FRow.AddJob(FRow.Item.Source, FRow.Top, 0);
    FRow.JobIndex := 0;
    StartJob;
    Exit;
  end;
  if FRow.Item.Upload then
  begin
    ScanLocal(FRow.Item.Source, FRow.Top + '/');
    if Assigned(FRow) then
    begin
      FRow.JobIndex := 0;
      StartJob;
    end;
  end
  else
  begin
    // the names come from the other computer: checked one by one at the copy
    if not KRSafeFileName(FRow.Top, SafeTop) then
    begin
      FailRow(kfsBadName);
      Exit;
    end;
    if FRow.Conflict = kfcKeepBoth then
      FRow.NewTop := ExtractFileName(KRFreeName(IncludeTrailingPathDelimiter(FRow.Item.DestDir) + SafeTop))
    else
      FRow.NewTop := SafeTop;
    FRow.AddJob('', FRow.Top + '/', 0);
    FRow.Pending := TStringList.Create;
    FRow.Pending.Add(FRow.Top + '/' + #1 + FRow.Item.Source);
    AskScan;
  end;
end;

{ Folders of this computer. Links to folders are not followed: they could
  lead outside, or round in circles. }
procedure TKRFileClient.ScanLocal(const APath, ARel: string);
var
  F: TKRFolder;
  I: Integer;
begin
  if not Assigned(FRow) or IsCancelled(FRow) then Exit;
  FRow.AddJob(APath, ARel, 0);
  F := KRListFolder(APath);
  if F.Status <> kfsOk then
  begin
    FLock.Enter;
    Inc(FRow.Item.FilesFailed);
    FRow.Item.Status := F.Status;
    FLock.Leave;
    Exit;
  end;
  for I := 0 to High(F.Entries) do
  begin
    if FRow.JobCount >= MAX_ROW_FILES then Exit;
    if F.Entries[I].Kind = kfkFolder then
    begin
      if not F.Entries[I].Link then
        ScanLocal(IncludeTrailingPathDelimiter(APath) + F.Entries[I].Name, ARel + F.Entries[I].Name + '/');
    end
    else
    begin
      FRow.AddJob(IncludeTrailingPathDelimiter(APath) + F.Entries[I].Name, ARel + F.Entries[I].Name,
        F.Entries[I].Size);
      FLock.Enter;
      Inc(FRow.Item.FilesTotal);
      Inc(FRow.Item.BytesTotal, F.Entries[I].Size);
      FLock.Leave;
    end;
  end;
end;

{ Folders of the assisted computer: one question at a time. }
procedure TKRFileClient.AskScan;
var
  Q: TKRFileListReq;
  S: string;
  P: Integer;
begin
  if FRow.Pending.Count = 0 then
  begin
    FRow.JobIndex := 0;
    FStep := stIdle;
    StartJob;
    Exit;
  end;
  S := FRow.Pending[FRow.Pending.Count - 1];
  P := Pos(#1, S);
  FScanRel := Copy(S, 1, P - 1);
  FScanPath := Copy(S, P + 1, MaxInt);
  FScanId := NewId;
  FStep := stListing;
  Q.ReqId := FScanId;
  Q.Start := 0;
  Q.Path := FScanPath;
  FListPart.Truncated := False;
  FSend(KREncodeFileListReq(Q));
end;

procedure TKRFileClient.HandleList(const M: TKRFileList);
var
  I, N: Integer;
  Q: TKRFileListReq;
  Nm, P: string;
  More: Boolean;
begin
  More := (M.Status = kfsOk) and (Length(M.Entries) > 0) and
    (QWord(M.Start) + Length(M.Entries) < M.Total);
  if (M.ReqId = FListId) and (FListId <> 0) then
  begin
    if M.Start <> LongWord(Length(FListPart.Entries)) then Exit;
    FListPart.Status := M.Status;
    FListPart.Path := M.Path;
    FListPart.Parent := M.Parent;
    FListPart.Truncated := M.Truncated;
    N := Length(FListPart.Entries);
    if N + Length(M.Entries) > KR_MAX_FOLDER_ENTRIES then More := False
    else
    begin
      SetLength(FListPart.Entries, N + Length(M.Entries));
      for I := 0 to High(M.Entries) do FListPart.Entries[N + I] := M.Entries[I];
    end;
    if More then
    begin
      Q.ReqId := FListId;
      Q.Start := Length(FListPart.Entries);
      Q.Path := M.Path;
      FSend(KREncodeFileListReq(Q));
      Exit;
    end;
    FListId := 0;
    FLock.Enter;
    try
      FRemote := FListPart;
      Inc(FRemoteSerial);
    finally
      FLock.Leave;
    end;
    FListPart := Default(TKRFolder);
    Exit;
  end;
  if (FStep <> stListing) or (M.ReqId <> FScanId) or not Assigned(FRow) then Exit;
  if M.Start = 0 then FRow.Pending.Delete(FRow.Pending.Count - 1);
  if M.Status <> kfsOk then
  begin
    FLock.Enter;
    Inc(FRow.Item.FilesFailed);
    FRow.Item.Status := M.Status;
    FLock.Leave;
  end;
  for I := 0 to High(M.Entries) do
  begin
    if FRow.JobCount >= MAX_ROW_FILES then Break;
    Nm := M.Entries[I].Name;
    if (Nm = '') or (Pos('/', Nm) > 0) then Continue;
    P := KRJoinRemote(M.Path, Nm);
    if M.Entries[I].Kind = kfkFolder then
    begin
      if M.Entries[I].Link then Continue;
      FRow.AddJob('', FScanRel + Nm + '/', 0);
      FRow.Pending.Add(FScanRel + Nm + '/' + #1 + P);
    end
    else
    begin
      FRow.AddJob(P, FScanRel + Nm, M.Entries[I].Size);
      FLock.Enter;
      Inc(FRow.Item.FilesTotal);
      Inc(FRow.Item.BytesTotal, M.Entries[I].Size);
      FLock.Leave;
    end;
  end;
  if More then
  begin
    Q.ReqId := FScanId;
    Q.Start := M.Start + LongWord(Length(M.Entries));
    Q.Path := FScanPath;
    FSend(KREncodeFileListReq(Q));
  end
  else
    AskScan;
end;

{ The relative path with the top folder as it was really created. }
function TKRFileClient.JobRel(const AJob: TJob): string;
begin
  if FRow.Item.IsFolder then
    Result := FRow.NewTop + Copy(AJob.RelPath, Length(FRow.Top) + 1, MaxInt)
  else
    Result := AJob.RelPath;
end;

procedure TKRFileClient.StartJob;
var
  J: TJob;
  PU: TKRFilePut;
  GE: TKRFileGet;
  S: TKRFileSource;
  St: TKRFileStatus;
  Native, P: string;
  IsDir: Boolean;
begin
  // a loop, not a recursion: folders can hold thousands of files
  while Assigned(FRow) and (FStep = stIdle) do
  begin
    if FRow.JobIndex >= FRow.JobCount then
    begin
      FinishRow;
      Exit;
    end;
    if IsCancelled(FRow) then Exit;    // the tick closes it
    J := FRow.Jobs[FRow.JobIndex];
    IsDir := J.RelPath[Length(J.RelPath)] = '/';
    if not FResume then
    begin
      FJobDone := 0;
      FJobKey := KRToHex(KRSecureRandom(8));
    end;
    FLock.Enter;
    FRow.Item.State := kfiCopying;
    if not IsDir then FRow.Item.CurrentFile := KRAnyFileName(J.RelPath);
    FLock.Leave;
    FJobId := NewId;
    if FRow.Item.Upload then
    begin
      PU := Default(TKRFilePut);
      PU.Id := FJobId;
      PU.Conflict := FRow.Conflict;
      PU.DestDir := FRow.Item.DestDir;
      PU.RelPath := JobRel(J);
      PU.Key := LowerCase(FJobKey);
      PU.Resume := FResume;
      FResume := False;
      if IsDir then
      begin
        FStep := stWaitResult;
        FSend(KREncodeFilePut(PU));
        Exit;
      end;
      S := TKRFileSource.Create;
      St := S.Open(J.Source);
      if St <> kfsOk then
      begin
        S.Free;
        JobFinished(St, '');
        Continue;
      end;
      FRow.Jobs[FRow.JobIndex].Size := S.Size;
      if not FRow.Item.IsFolder then
      begin
        FLock.Enter;
        FRow.Item.FilesTotal := 1;
        FRow.Item.BytesTotal := S.Size;
        FLock.Leave;
      end;
      PU.Size := S.Size;
      PU.MTime := S.MTime;
      FOut := TKRFileOut.Create(FJobId, S);
      FStep := stWaitStart;
      FSend(KREncodeFilePut(PU));
      Exit;
    end;
    // --- from the assisted computer ---
    if IsDir then
    begin
      St := KRMakeFolder(FRow.Item.DestDir, JobRel(J), P);
      if (St = kfsOk) and (FRow.JobIndex = 0) then
      begin
        FLock.Enter;
        FRow.Item.ResultPath := P;
        FLock.Leave;
      end;
      FResume := False;
      JobFinished(St, P);
      Continue;
    end;
    if not KRSafeRelPath(JobRel(J), Native) then
    begin
      FResume := False;
      JobFinished(kfsBadName, '');
      Continue;
    end;
    P := IncludeTrailingPathDelimiter(FRow.Item.DestDir) + Native;
    if (FRow.Conflict = kfcSkip) and (FileExists(P) or DirectoryExists(P)) then
    begin
      FResume := False;
      JobFinished(kfsExists, P);
      Continue;
    end;
    GE := Default(TKRFileGet);
    GE.Id := FJobId;
    GE.Path := J.Source;
    if FResume and Assigned(FSink) then
    begin
      GE.Offset := FSink.Received;
      GE.ExpectSize := FSink.Size;
      GE.ExpectMTime := FSink.MTime;
    end
    else
      FreeAndNil(FSink);
    FResume := False;
    FStep := stWaitStart;
    FSend(KREncodeFileGet(GE));
  end;
end;

procedure TKRFileClient.HandleStart(const M: TKRFileStart);
var
  St: TKRFileStatus;
  J: TJob;
begin
  if (FStep <> stWaitStart) or (M.Id <> FJobId) then Exit;
  if M.Status <> kfsOk then
  begin
    DropJob(False, M.Status);
    JobFinished(M.Status, '');
    StartJob;
    Exit;
  end;
  J := FRow.Jobs[FRow.JobIndex];
  if FRow.Item.Upload then
  begin
    St := kfsOk;
    if Int64(M.Offset) > FOut.Source.Size then St := kfsProtocol
    else if M.Offset > 0 then
    begin
      St := FOut.Source.SkipTo(M.Offset);
      FOut.FAcked := M.Offset;
    end;
    if St <> kfsOk then
    begin
      DropJob(True, St);
      JobFinished(St, '');
      StartJob;
      Exit;
    end;
    JobProgress(M.Offset);
    FStep := stSending;
    PumpOut;
    Exit;
  end;
  // download
  if not FRow.Item.IsFolder then
  begin
    FLock.Enter;
    FRow.Item.FilesTotal := 1;
    FRow.Item.BytesTotal := M.Size;
    FLock.Leave;
  end;
  FRow.Jobs[FRow.JobIndex].Size := M.Size;
  if FSink = nil then
  begin
    FSink := TKRFileSink.Create;
    St := FSink.Open(FRow.Item.DestDir, JobRel(J), M.Size, M.MTime, FRow.Conflict, LowerCase(FJobKey), False);
    if (St = kfsOk) and (M.Offset <> 0) then St := kfsProtocol;
  end
  else if Int64(M.Offset) <> FSink.Received then
  begin
    // the original changed while the network was down: from the beginning
    St := FSink.Restart(M.Size, M.MTime);
    if (St = kfsOk) and (M.Offset <> 0) then St := kfsProtocol;
  end
  else
    St := kfsOk;
  if St <> kfsOk then
  begin
    DropJob(True, St);
    JobFinished(St, '');
    StartJob;
    Exit;
  end;
  JobProgress(FSink.Received);
  FStep := stReceiving;
end;

procedure TKRFileClient.PumpOut;
var
  St: TKRFileStatus;
begin
  St := FOut.Pump(FSend, FMaxSize());
  if St <> kfsOk then
  begin
    DropJob(True, St);
    JobFinished(St, '');
    StartJob;
  end;
end;

procedure TKRFileClient.JobProgress(ADone: Int64);
begin
  FLock.Enter;
  try
    Inc(FRow.Item.BytesDone, ADone - FJobDone);
  finally
    FLock.Leave;
  end;
  if ADone > FJobDone then Inc(FMoved, ADone - FJobDone);
  FJobDone := ADone;
end;

{ Stops the current file; the partial file here is deleted. }
procedure TKRFileClient.DropJob(ATellPeer: Boolean; AStatus: TKRFileStatus);
var
  M: TKRFileResult;
begin
  if ATellPeer and (FStep in [stWaitStart, stSending, stWaitResult, stReceiving]) then
  begin
    M.Id := FJobId;
    M.Status := AStatus;
    M.Path := '';
    FSend(KREncodeFileResult(KR_MSG_FILE_CANCEL, M));
  end;
  FreeAndNil(FOut);
  FreeAndNil(FSink);
  FResume := False;
  FScanId := 0;
  FStep := stIdle;
end;

procedure TKRFileClient.JobFinished(AStatus: TKRFileStatus; const APath: string);
var
  IsDir: Boolean;
  J: TJob;
  Moved: Int64;
begin
  J := FRow.Jobs[FRow.JobIndex];
  IsDir := J.RelPath[Length(J.RelPath)] = '/';
  FreeAndNil(FOut);
  FreeAndNil(FSink);
  FStep := stIdle;
  FLock.Enter;
  try
    if AStatus <> kfsOk then
    begin
      // what was not copied leaves the total, or the bar would never end
      Moved := FJobDone;
      Dec(FRow.Item.BytesDone, Moved);
      if FRow.Item.IsFolder then Dec(FRow.Item.BytesTotal, J.Size);
      if AStatus = kfsExists then Inc(FRow.Item.FilesSkipped)
      else
      begin
        Inc(FRow.Item.FilesFailed);
        FRow.Item.Status := AStatus;
      end;
    end
    else if not IsDir then
    begin
      Inc(FRow.Item.FilesDone);
      if not FRow.Item.IsFolder then FRow.Item.ResultPath := APath;
    end;
  finally
    FLock.Leave;
  end;
  FJobDone := 0;
  Inc(FRow.JobIndex);
  if (AStatus in [kfsNotAllowed, kfsDiskFull]) or
     ((AStatus <> kfsOk) and IsDir and (FRow.JobIndex = 1)) then
    FailRow(AStatus);   // the rest would fail too
end;

procedure TKRFileClient.FailRow(AStatus: TKRFileStatus);
var
  R: TRow;
begin
  R := FRow;
  FRow := nil;
  FStep := stIdle;
  SetRowState(R, kfiFailed, AStatus);
end;

procedure TKRFileClient.FinishRow;
var
  R: TRow;
  S: TKRFileItemState;
begin
  R := FRow;
  FRow := nil;
  FStep := stIdle;
  FLock.Enter;
  with R.Item do
    if FilesFailed > 0 then
    begin
      if FilesDone + FilesSkipped > 0 then S := kfiPartial else S := kfiFailed;
    end
    else if (FilesSkipped > 0) and (FilesDone = 0) then S := kfiSkipped
    else S := kfiDone;
  FLock.Leave;
  SetRowState(R, S, kfsOk);
end;

function TKRFileClient.HandleMessage(const AMsg: TBytes): Boolean;
var
  LI: TKRFileList;
  ST: TKRFileStart;
  DA: TKRFileData;
  AK: TKRFileAck;
  EN: TKRFileEnd;
  RE: TKRFileResult;
  S: TKRFileStatus;
  P: string;
begin
  Result := False;
  if Length(AMsg) < 4 then Exit;
  case AMsg[0] of
    KR_MSG_FILE_LIST:
      begin
        Result := KRDecodeFileList(AMsg, LI);
        if Result then HandleList(LI);
      end;
    KR_MSG_FILE_START:
      begin
        Result := KRDecodeFileStart(AMsg, ST);
        if Result then HandleStart(ST);
      end;
    KR_MSG_FILE_ACK:
      begin
        Result := KRDecodeFileAck(AMsg, AK);
        if not Result or (AK.Id <> FJobId) or (FStep <> stSending) then Exit;
        FOut.Ack(AK.Received);
        JobProgress(FOut.Acked);
        PumpOut;
      end;
    KR_MSG_FILE_DATA:
      begin
        Result := KRDecodeFileData(AMsg, DA);
        if not Result or (DA.Id <> FJobId) or (FStep <> stReceiving) then Exit;
        S := FSink.Write(DA.Offset, DA.Data);
        if S <> kfsOk then
        begin
          DropJob(True, S);
          JobFinished(S, '');
          StartJob;
          Exit;
        end;
        AK.Id := DA.Id;
        AK.Received := FSink.Received;
        FSend(KREncodeFileAck(AK));
        JobProgress(FSink.Received);
      end;
    KR_MSG_FILE_END:
      begin
        Result := KRDecodeFileEnd(AMsg, EN);
        if not Result or (EN.Id <> FJobId) or (FStep <> stReceiving) then Exit;
        S := FSink.Finish(EN.Hash);
        P := FSink.FinalPath;
        RE.Id := EN.Id;
        RE.Status := S;
        RE.Path := '';         // the operator's folders are nobody's business
        FSend(KREncodeFileResult(KR_MSG_FILE_RESULT, RE));
        JobFinished(S, P);
        StartJob;
      end;
    KR_MSG_FILE_RESULT, KR_MSG_FILE_CANCEL:
      begin
        Result := KRDecodeFileResult(AMsg, RE);
        if not Result or (RE.Id <> FJobId) or (FStep = stIdle) or not Assigned(FRow) then Exit;
        if (AMsg[0] = KR_MSG_FILE_CANCEL) and (RE.Status = kfsOk) then RE.Status := kfsCancelled;
        if (RE.Status = kfsOk) and (FStep = stWaitResult) and (FRow.JobIndex = 0) and
           FRow.Item.IsFolder then
        begin
          // the top folder, perhaps with a new name
          FRow.NewTop := KRAnyFileName(RE.Path);
          if FRow.NewTop = '' then FRow.NewTop := FRow.Top;
          FLock.Enter;
          FRow.Item.ResultPath := RE.Path;
          FLock.Leave;
        end;
        JobFinished(RE.Status, RE.Path);
        StartJob;
      end;
    KR_MSG_FILE_OP_RESULT:
      begin
        Result := KRDecodeFileResult(AMsg, RE);
        if not Result then Exit;
        FLock.Enter;
        FOpStatus := RE.Status;
        Inc(FOpSerial);
        FLock.Leave;
      end;
  else
    Result := True;
  end;
end;

end.
