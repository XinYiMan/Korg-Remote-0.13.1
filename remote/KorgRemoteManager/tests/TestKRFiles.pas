{ File transfer: the operator's side and the assisted side connected back
  to back in memory, on real folders of the temporary directory. }
unit TestKRFiles;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, KRFileProtocol, KRFileStore, KRFileTransfer, KRCrypto;

type
  TTestKRFiles = class(TTestCase)
  private
    FDir, FLocal, FRemote: string;
    FToServer, FToClient: array of TBytes;
    FServer: TKRFileServer;
    FClient: TKRFileClient;
    FReceived, FSent, FRefused: Integer;
    FTamper: Boolean;
    FMaxQueued: Int64;
    FDelivered: Integer;
    function SendToServer(const AMsg: TBytes): Boolean;
    function SendToClient(const AMsg: TBytes): Boolean;
    function MaxSize: Integer;
    procedure OnEvent(AEvent: TKRFileEvent; const APath: string; ASize: Int64; AStatus: TKRFileStatus);
    procedure Step;
    { runs until nothing moves; AMaxMessages > 0: stops after that many }
    procedure Run(AMaxMessages: Integer = 0);
    procedure CutLine;
    procedure MakeFile(const APath: string; ASize: Integer; ASeed: Integer = 1);
    procedure CheckSame(const A, B: string);
    function Item(AIndex: Integer): TKRFileItem;
    function PartFiles(const ADir: string): Integer;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestUploadAndDownload;
    procedure TestEmptyFileAndDate;
    procedure TestFolderBothWays;
    procedure TestConflicts;
    procedure TestFolderKeepBoth;
    procedure TestPermission;
    procedure TestCancel;
    procedure TestResumeUpload;
    procedure TestResumeDownload;
    procedure TestChangedWhileDown;
    procedure TestTamperedDataRefused;
    procedure TestListingPaged;
    procedure TestPlacesAndMakeFolder;
    procedure TestNamesNeverEscape;
    procedure TestProtocolFuzz;
    procedure TestWindowBounded;
  end;

implementation

function TTestKRFiles.SendToServer(const AMsg: TBytes): Boolean;
var
  B: TBytes;
begin
  B := Copy(AMsg);
  if FTamper and (B[0] = KR_MSG_FILE_DATA) then B[High(B)] := B[High(B)] xor 1;
  SetLength(FToServer, Length(FToServer) + 1);
  FToServer[High(FToServer)] := B;
  Result := True;
end;

function TTestKRFiles.SendToClient(const AMsg: TBytes): Boolean;
begin
  SetLength(FToClient, Length(FToClient) + 1);
  FToClient[High(FToClient)] := Copy(AMsg);
  Result := True;
end;

function TTestKRFiles.MaxSize: Integer;
begin
  Result := 60 * 1024;
end;

procedure TTestKRFiles.OnEvent(AEvent: TKRFileEvent; const APath: string; ASize: Int64;
  AStatus: TKRFileStatus);
begin
  case AEvent of
    kfeReceived: Inc(FReceived);
    kfeSent: Inc(FSent);
    kfeRefused: Inc(FRefused);
  end;
end;

procedure TTestKRFiles.Step;
var
  B: TBytes;
  Q: Int64;
  I: Integer;
begin
  Q := 0;
  for I := 0 to High(FToServer) do Inc(Q, Length(FToServer[I]));
  if Q > FMaxQueued then FMaxQueued := Q;
  if Length(FToServer) > 0 then
  begin
    B := FToServer[0];
    Delete(FToServer, 0, 1);
    Inc(FDelivered);
    AssertTrue('server accepts', FServer.HandleMessage(B));
  end;
  if Length(FToClient) > 0 then
  begin
    B := FToClient[0];
    Delete(FToClient, 0, 1);
    Inc(FDelivered);
    AssertTrue('client accepts', FClient.HandleMessage(B));
  end;
end;

procedure TTestKRFiles.Run(AMaxMessages: Integer);
var
  Idle: Integer;
begin
  Idle := 0;
  FDelivered := 0;
  while Idle < 3 do
  begin
    FClient.Tick;
    FServer.Tick;
    if (Length(FToServer) = 0) and (Length(FToClient) = 0) then Inc(Idle) else Idle := 0;
    while (Length(FToServer) > 0) or (Length(FToClient) > 0) do
    begin
      Step;
      if (AMaxMessages > 0) and (FDelivered >= AMaxMessages) then Exit;
    end;
  end;
end;

procedure TTestKRFiles.CutLine;
begin
  FToServer := nil;
  FToClient := nil;
  FClient.LinkDown;
  // the assisted side loses its session, the new one knows nothing
  FServer.Stop(60);
  FServer.Free;
  FServer := TKRFileServer.Create(@SendToClient, @MaxSize, @OnEvent);
  FServer.SetAllowed(True);
  FClient.LinkUp;
end;

procedure TTestKRFiles.MakeFile(const APath: string; ASize: Integer; ASeed: Integer);
var
  F: TFileStream;
  B: TBytes;
  I: Integer;
begin
  B := nil;
  SetLength(B, ASize);
  for I := 0 to ASize - 1 do B[I] := Byte((I * 31 + ASeed * 7 + I div 251) and $FF);
  F := TFileStream.Create(APath, fmCreate);
  try
    if ASize > 0 then F.WriteBuffer(B[0], ASize);
  finally
    F.Free;
  end;
end;

function LoadFile(const APath: string): TBytes;
var
  F: TFileStream;
begin
  Result := nil;
  F := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then F.ReadBuffer(Result[0], F.Size);
  finally
    F.Free;
  end;
end;

procedure TTestKRFiles.CheckSame(const A, B: string);
begin
  AssertTrue(B + ' exists', FileExists(B));
  AssertEquals(B, KRToHex(KRSha256(LoadFile(A))), KRToHex(KRSha256(LoadFile(B))));
end;

function TTestKRFiles.Item(AIndex: Integer): TKRFileItem;
begin
  Result := FClient.Items[AIndex];
end;

function TTestKRFiles.PartFiles(const ADir: string): Integer;
var
  SR: TSearchRec;
begin
  Result := 0;
  if FindFirst(ADir + '/*' + KR_PART_EXT, faAnyFile, SR) = 0 then
  begin
    repeat Inc(Result) until FindNext(SR) <> 0;
    FindClose(SR);
  end;
end;

procedure RemoveTree(const ADir: string);
var
  SR: TSearchRec;
begin
  if FindFirst(ADir + '/*', faAnyFile or faSymLink{%H-}, SR) = 0 then
  begin
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if ((SR.Attr and faDirectory) <> 0) and ((SR.Attr and faSymLink{%H-}) = 0) then
        RemoveTree(ADir + '/' + SR.Name)
      else
        DeleteFile(ADir + '/' + SR.Name);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  RemoveDir(ADir);
end;

procedure TTestKRFiles.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'krfiles-' + KRToHex(KRSecureRandom(6));
  FLocal := FDir + PathDelim + 'local';
  FRemote := FDir + PathDelim + 'remote';
  ForceDirectories(FLocal);
  ForceDirectories(FRemote);
  FReceived := 0;
  FSent := 0;
  FRefused := 0;
  FTamper := False;
  FMaxQueued := 0;
  FServer := TKRFileServer.Create(@SendToClient, @MaxSize, @OnEvent);
  FClient := TKRFileClient.Create(@SendToServer, @MaxSize);
  FServer.SetAllowed(True);
  FClient.SetAllowed(True);
  FClient.LinkUp;
end;

procedure TTestKRFiles.TearDown;
begin
  FreeAndNil(FClient);
  FreeAndNil(FServer);
  KRPurgeParts(True);
  FToServer := nil;
  FToClient := nil;
  RemoveTree(FDir);
end;

procedure TTestKRFiles.TestUploadAndDownload;
begin
  MakeFile(FLocal + '/relazione è.pdf', 1234567);
  MakeFile(FRemote + '/registro.log', 777777, 3);
  FClient.Upload(FLocal + '/relazione è.pdf', FRemote, kfcKeepBoth);
  FClient.Download(FRemote + '/registro.log', False, FLocal, kfcKeepBoth);
  AssertTrue(FClient.Busy);
  Run;
  AssertFalse(FClient.Busy);
  AssertEquals(Ord(kfiDone), Ord(Item(0).State));
  AssertEquals(Ord(kfiDone), Ord(Item(1).State));
  AssertEquals(1234567, Item(0).BytesDone);
  AssertEquals(777777, Item(1).BytesTotal);
  CheckSame(FLocal + '/relazione è.pdf', FRemote + '/relazione è.pdf');
  CheckSame(FRemote + '/registro.log', FLocal + '/registro.log');
  AssertEquals(FRemote + PathDelim + 'relazione è.pdf', Item(0).ResultPath);
  AssertEquals(1, FReceived);
  AssertEquals(1, FSent);
  AssertEquals(2, FServer.Activity.FilesReceived + FServer.Activity.FilesSent);
  AssertFalse(FServer.Activity.Active);
  AssertEquals(0, PartFiles(FRemote) + PartFiles(FLocal));
  FClient.ClearFinished;
  AssertEquals(0, Length(FClient.Items));
end;

procedure TTestKRFiles.TestEmptyFileAndDate;
begin
  MakeFile(FLocal + '/vuoto.txt', 0);
  MakeFile(FLocal + '/vecchio.txt', 10);
  FileSetDate(FLocal + '/vecchio.txt', DateTimeToFileDate(EncodeDate(2020, 5, 17)));
  FClient.Upload(FLocal + '/vuoto.txt', FRemote, kfcKeepBoth);
  FClient.Upload(FLocal + '/vecchio.txt', FRemote, kfcKeepBoth);
  Run;
  CheckSame(FLocal + '/vuoto.txt', FRemote + '/vuoto.txt');
  AssertEquals(FileAge(FLocal + '/vecchio.txt'), FileAge(FRemote + '/vecchio.txt'));
end;

procedure TTestKRFiles.TestFolderBothWays;
var
  I: Integer;
begin
  ForceDirectories(FLocal + '/progetto/sotto/vuota');
  for I := 1 to 40 do MakeFile(FLocal + '/progetto/f' + IntToStr(I), I * 100, I);
  MakeFile(FLocal + '/progetto/sotto/x.bin', 200000);
  FClient.Upload(FLocal + '/progetto', FRemote, kfcKeepBoth);
  Run;
  AssertEquals(Ord(kfiDone), Ord(Item(0).State));
  AssertEquals(41, Item(0).FilesDone);
  AssertEquals(41, Item(0).FilesTotal);
  AssertEquals(Item(0).BytesTotal, Item(0).BytesDone);
  AssertTrue(DirectoryExists(FRemote + '/progetto/sotto/vuota'));
  CheckSame(FLocal + '/progetto/f7', FRemote + '/progetto/f7');
  // and back, under another name since the original is there
  FClient.Download(FRemote + '/progetto', True, FLocal, kfcKeepBoth);
  Run;
  AssertEquals(Ord(kfiDone), Ord(Item(1).State));
  AssertEquals(41, Item(1).FilesDone);
  AssertTrue(DirectoryExists(FLocal + '/progetto (2)/sotto/vuota'));
  CheckSame(FLocal + '/progetto/sotto/x.bin', FLocal + '/progetto (2)/sotto/x.bin');
end;

procedure TTestKRFiles.TestConflicts;
begin
  MakeFile(FLocal + '/a.txt', 100, 1);
  MakeFile(FRemote + '/a.txt', 50, 2);
  FClient.Upload(FLocal + '/a.txt', FRemote, kfcSkip);
  Run;
  AssertEquals(Ord(kfiSkipped), Ord(Item(0).State));
  AssertEquals(50, Length(LoadFile(FRemote + '/a.txt')));
  FClient.Upload(FLocal + '/a.txt', FRemote, kfcKeepBoth);
  Run;
  AssertEquals(50, Length(LoadFile(FRemote + '/a.txt')));
  CheckSame(FLocal + '/a.txt', FRemote + '/a (2).txt');
  FClient.Upload(FLocal + '/a.txt', FRemote, kfcOverwrite);
  Run;
  CheckSame(FLocal + '/a.txt', FRemote + '/a.txt');
  // the same on the operator's side
  FClient.Download(FRemote + '/a.txt', False, FLocal, kfcSkip);
  FClient.Download(FRemote + '/a.txt', False, FLocal, kfcKeepBoth);
  Run;
  AssertEquals(Ord(kfiSkipped), Ord(Item(3).State));
  AssertTrue(FileExists(FLocal + '/a (2).txt'));
end;

procedure TTestKRFiles.TestFolderKeepBoth;
begin
  ForceDirectories(FLocal + '/d');
  ForceDirectories(FRemote + '/d');
  MakeFile(FLocal + '/d/uno', 10);
  MakeFile(FRemote + '/d/uno', 20);
  FClient.Upload(FLocal + '/d', FRemote, kfcKeepBoth);
  Run;
  AssertEquals(20, Length(LoadFile(FRemote + '/d/uno')));
  CheckSame(FLocal + '/d/uno', FRemote + '/d (2)/uno');
  // merged into the same folder when replacing
  FClient.Upload(FLocal + '/d', FRemote, kfcOverwrite);
  Run;
  CheckSame(FLocal + '/d/uno', FRemote + '/d/uno');
  AssertFalse(DirectoryExists(FRemote + '/d (3)'));
end;

procedure TTestKRFiles.TestPermission;
begin
  MakeFile(FLocal + '/grande.bin', 3000000);
  FServer.SetAllowed(False);
  FClient.Upload(FLocal + '/grande.bin', FRemote, kfcKeepBoth);
  FClient.RequestFolder(FRemote);
  Run;
  AssertEquals(Ord(kfiFailed), Ord(Item(0).State));
  AssertEquals(Ord(kfsNotAllowed), Ord(Item(0).Status));
  AssertEquals(Ord(kfsNotAllowed), Ord(FClient.RemoteFolder.Status));
  AssertEquals(0, Length(FClient.RemoteFolder.Entries));
  AssertEquals(1, FRefused);
  // withdrawn in the middle of a copy
  FServer.SetAllowed(True);
  FClient.Upload(FLocal + '/grande.bin', FRemote, kfcKeepBoth);
  Run(30);
  AssertEquals(Ord(kfiCopying), Ord(Item(1).State));
  FServer.SetAllowed(False);
  Run;
  AssertEquals(Ord(kfiFailed), Ord(Item(1).State));
  AssertFalse(FileExists(FRemote + '/grande.bin'));
  AssertEquals('no partial file left', 0, PartFiles(FRemote));
end;

procedure TTestKRFiles.TestCancel;
var
  A, B: LongWord;
begin
  MakeFile(FLocal + '/uno.bin', 3000000);
  MakeFile(FRemote + '/due.bin', 3000000);
  MakeFile(FLocal + '/tre.bin', 1000);
  A := FClient.Upload(FLocal + '/uno.bin', FRemote, kfcKeepBoth);
  B := FClient.Download(FRemote + '/due.bin', False, FLocal, kfcKeepBoth);
  FClient.Upload(FLocal + '/tre.bin', FRemote, kfcKeepBoth);
  Run(30);
  FClient.Cancel(A);
  FClient.Cancel(B);
  Run;
  AssertEquals(Ord(kfiCancelled), Ord(Item(0).State));
  AssertEquals(Ord(kfiCancelled), Ord(Item(1).State));
  AssertEquals('the others go on', Ord(kfiDone), Ord(Item(2).State));
  AssertEquals(0, PartFiles(FRemote) + PartFiles(FLocal));
  // cancelled while receiving
  B := FClient.Download(FRemote + '/due.bin', False, FLocal, kfcKeepBoth);
  Run(40);
  AssertEquals(1, PartFiles(FLocal));
  FClient.CancelAll;
  Run;
  AssertEquals(0, PartFiles(FLocal));
  AssertFalse(FServer.Activity.Active);
end;

procedure TTestKRFiles.TestResumeUpload;
var
  Before: Int64;
begin
  MakeFile(FLocal + '/grande.bin', 5000000);
  FClient.Upload(FLocal + '/grande.bin', FRemote, kfcKeepBoth);
  Run(120);
  Before := Item(0).BytesDone;
  AssertTrue(Before > 500000);
  CutLine;
  AssertEquals('kept for the resume', 1, PartFiles(FRemote));
  Run(4);
  AssertTrue('continues, does not start again', Item(0).BytesDone >= Before);
  Run;
  AssertEquals(Ord(kfiDone), Ord(Item(0).State));
  AssertEquals(5000000, Item(0).BytesDone);
  CheckSame(FLocal + '/grande.bin', FRemote + '/grande.bin');
  AssertEquals(0, PartFiles(FRemote));
end;

procedure TTestKRFiles.TestResumeDownload;
var
  Before: Int64;
begin
  MakeFile(FRemote + '/grande.bin', 5000000);
  FClient.Download(FRemote + '/grande.bin', False, FLocal, kfcKeepBoth);
  Run(120);
  Before := Item(0).BytesDone;
  AssertTrue(Before > 500000);
  CutLine;
  Run(4);
  AssertTrue(Item(0).BytesDone >= Before);
  Run;
  AssertEquals(Ord(kfiDone), Ord(Item(0).State));
  CheckSame(FRemote + '/grande.bin', FLocal + '/grande.bin');
end;

procedure TTestKRFiles.TestChangedWhileDown;
begin
  MakeFile(FRemote + '/grande.bin', 5000000, 1);
  FClient.Download(FRemote + '/grande.bin', False, FLocal, kfcKeepBoth);
  Run(120);
  CutLine;
  MakeFile(FRemote + '/grande.bin', 4000000, 9);
  Run;
  AssertEquals(Ord(kfiDone), Ord(Item(0).State));
  AssertEquals(4000000, Item(0).BytesDone);
  CheckSame(FRemote + '/grande.bin', FLocal + '/grande.bin');
end;

procedure TTestKRFiles.TestTamperedDataRefused;
begin
  MakeFile(FLocal + '/a.bin', 100000);
  FTamper := True;
  FClient.Upload(FLocal + '/a.bin', FRemote, kfcKeepBoth);
  Run;
  AssertEquals(Ord(kfiFailed), Ord(Item(0).State));
  AssertEquals(Ord(kfsChecksum), Ord(Item(0).Status));
  AssertFalse(FileExists(FRemote + '/a.bin'));
  AssertEquals(0, PartFiles(FRemote));
end;

procedure TTestKRFiles.TestListingPaged;
var
  I: Integer;
  F: TKRFolder;
begin
  ForceDirectories(FRemote + '/zeta');
  for I := 1 to 1500 do
    MakeFile(FRemote + '/documento con un nome piuttosto lungo ' + Format('%.4d', [I]) + '.txt', 1);
  FClient.RequestFolder(FRemote);
  Run;
  AssertEquals(1, FClient.RemoteSerial);
  F := FClient.RemoteFolder;
  AssertEquals(Ord(kfsOk), Ord(F.Status));
  AssertEquals(FRemote, F.Path);
  AssertEquals(FDir, F.Parent);
  AssertEquals(1501, Length(F.Entries));
  AssertEquals('folders first', 'zeta', F.Entries[0].Name);
  AssertEquals('documento con un nome piuttosto lungo 1500.txt', F.Entries[1500].Name);
  FClient.RequestFolder(FRemote + '/non esiste');
  Run;
  AssertEquals(Ord(kfsNotFound), Ord(FClient.RemoteFolder.Status));
  FClient.RequestFolder('relativo');
  Run;
  AssertEquals(Ord(kfsNotFound), Ord(FClient.RemoteFolder.Status));
end;

procedure TTestKRFiles.TestPlacesAndMakeFolder;
var
  St: TKRFileStatus;
begin
  FClient.RequestFolder('');
  Run;
  AssertTrue(Length(FClient.RemoteFolder.Entries) >= 2);
  AssertTrue(FClient.RemoteFolder.Entries[0].Path <> '');
  FClient.RequestMakeFolder(FRemote, 'nuova cartella');
  Run;
  AssertEquals(1, FClient.OperationResult(St));
  AssertEquals(Ord(kfsOk), Ord(St));
  AssertTrue(DirectoryExists(FRemote + '/nuova cartella'));
  FClient.RequestMakeFolder(FRemote, 'nuova cartella');
  Run;
  AssertEquals(2, FClient.OperationResult(St));
  AssertEquals(Ord(kfsExists), Ord(St));
  FClient.RequestMakeFolder(FRemote, '../fuori');
  Run;
  FClient.OperationResult(St);
  AssertEquals(Ord(kfsBadName), Ord(St));
  AssertFalse(DirectoryExists(FDir + '/fuori'));
end;

procedure TTestKRFiles.TestNamesNeverEscape;
var
  N: string;
  S: string;
  P: TKRFilePut;
  D: TKRFileList;
begin
  for S in TStringArray.Create('', '/', '/etc/passwd', '..', '../x', 'a/../../x', 'a//b', './x', 'a/..') do
    AssertFalse('"' + S + '"', KRSafeRelPath(S, N));
  AssertTrue(KRSafeRelPath('a/b c/d.txt', N));
  AssertEquals('a' + PathDelim + 'b c' + PathDelim + 'd.txt', N);
  // a hostile operator program
  P := Default(TKRFilePut);
  P.Id := 5;
  P.DestDir := FRemote;
  P.RelPath := '../fuori.txt';
  P.Key := 'abcd';
  P.Size := 0;
  AssertTrue(FServer.HandleMessage(KREncodeFilePut(P)));
  AssertEquals(1, FRefused);
  P.Key := '../x';
  AssertFalse('key', FServer.HandleMessage(KREncodeFilePut(P)));
  FToClient := nil;
  // a hostile assisted computer: the folder holds "../../x"
  FClient.Download(FRemote + '/d', True, FLocal, kfcKeepBoth);
  FClient.Tick;
  AssertEquals(1, Length(FToServer));
  D := Default(TKRFileList);
  D.ReqId := FToServer[0][4] or (LongWord(FToServer[0][5]) shl 8);
  D.Path := FRemote + '/d';
  D.Total := 2;
  SetLength(D.Entries, 2);
  D.Entries[0].Name := '../../x';
  D.Entries[1].Name := '..';
  D.Entries[1].Kind := kfkFolder;
  FToServer := nil;
  AssertTrue(FClient.HandleMessage(KREncodeFileList(D)));
  Run;
  AssertFalse(FileExists(FDir + '/x'));
  AssertFalse(FClient.Busy);
end;

procedure TTestKRFiles.TestProtocolFuzz;
var
  I, J: Integer;
  B: TBytes;
  P: TKRFilePut;
begin
  RandSeed := 4711;
  P := Default(TKRFilePut);
  P.Id := 1;
  P.DestDir := FRemote;
  P.RelPath := 'f';
  P.Key := 'ab';
  P.Size := 100;
  B := KREncodeFilePut(P);
  for I := 0 to High(B) - 1 do
    AssertFalse('truncated', KRDecodeFilePut(Copy(B, 0, I), P));
  for I := 1 to 20000 do
  begin
    B := nil;
    SetLength(B, 4 + Random(60));
    for J := 0 to High(B) do B[J] := Random(256);
    B[0] := 32 + Random(16);
    if B[0] = KR_MSG_FILE_MKDIR then Continue;
    FServer.HandleMessage(B);
    FClient.HandleMessage(B);
  end;
  FToClient := nil;
  FToServer := nil;
end;

procedure TTestKRFiles.TestWindowBounded;
begin
  MakeFile(FLocal + '/grande.bin', 12000000);
  FClient.Upload(FLocal + '/grande.bin', FRemote, kfcKeepBoth);
  Run;
  AssertTrue(Format('%d bytes queued', [FMaxQueued]), FMaxQueued < 4500000);
  CheckSame(FLocal + '/grande.bin', FRemote + '/grande.bin');
end;

initialization
  RegisterTest(TTestKRFiles);
end.
