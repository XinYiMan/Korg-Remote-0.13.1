unit TestKRManagerUnits;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, SyncObjs, fpcunit, testregistry,
  KRTypes, KRProtocol, KRWorker, KRAudit, KRHandshake, KRLink, KRRandom, KRManager;

type
  TTestKRWorker = class(TTestCase)
  private
    FLock: TCriticalSection;
    FSeen: TStringList;
    FTicks: Integer;
    procedure OnItem(const AItem: TKRWorkItem);
    procedure OnTick;
    procedure OnSlowItem(const AItem: TKRWorkItem);
    procedure OnRaise(const AItem: TKRWorkItem);
    procedure OnError(const AMessage: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestOrderAndTick;
    procedure TestLimitsAndForce;
    procedure TestExceptionDoesNotStopWorker;
  end;

  TTestKRAudit = class(TTestCase)
  private
    FDir: string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestEscapingAndNoInjection;
    procedure TestFileAndCsvExport;
    procedure TestRetention;
  end;

  { Two handshakes wired back to back in memory. }
  TTestKRHandshake = class(TTestCase)
  private
    FToHost, FToClient: TList;  // PBytes queues
    function SendToHost(const ARaw: TBytes): Boolean;
    function SendToClient(const ARaw: TBytes): Boolean;
    function Pop(AList: TList; out ARaw: TBytes): Boolean;
    function Identity(const AId: string; ADevice: Boolean; ARole: TKRRole): TKRIdentity;
    procedure Pump(AClient, AHost: TKRHandshake; out AClientSt, AHostSt: TKRHandshakeStatus);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestDevCredentials;
    procedure TestCompleteHandshake;
    procedure TestHostRefusesWhenInsecureDisabled;
    procedure TestClientRefusesWhenInsecureDisabled;
    procedure TestWrongHostIdentityRejected;
    procedure TestDuplicateHelloIgnoredAndRetransmitted;
    procedure TestUnexpectedMessageFails;
  end;

  TTestKRMisc = class(TTestCase)
  published
    procedure TestInsecureProtection;
    procedure TestRandom;
    procedure TestAccessPassword;
  end;

implementation

type
  PBytesBox = ^TBytesBox;
  TBytesBox = record
    B: TBytes;
  end;

{ --- worker --- }

procedure TTestKRWorker.SetUp;
begin
  FLock := TCriticalSection.Create;
  FSeen := TStringList.Create;
  FTicks := 0;
end;

procedure TTestKRWorker.TearDown;
begin
  FSeen.Free;
  FLock.Free;
end;

procedure TTestKRWorker.OnItem(const AItem: TKRWorkItem);
begin
  FLock.Enter;
  try
    FSeen.Add(IntToStr(AItem.Channel) + ':' + IntToStr(Length(AItem.Data)));
  finally
    FLock.Leave;
  end;
end;

procedure TTestKRWorker.OnTick;
begin
  FLock.Enter;
  try
    Inc(FTicks);
  finally
    FLock.Leave;
  end;
end;

procedure TTestKRWorker.OnSlowItem(const AItem: TKRWorkItem);
begin
  Sleep(200);
  OnItem(AItem);
end;

procedure TTestKRWorker.OnRaise(const AItem: TKRWorkItem);
begin
  if AItem.Channel = 1 then
    raise Exception.Create('boom');
  OnItem(AItem);
end;

procedure TTestKRWorker.OnError(const AMessage: string);
begin
  FLock.Enter;
  try
    FSeen.Add('error');
  finally
    FLock.Leave;
  end;
end;

procedure TTestKRWorker.TestOrderAndTick;
var
  W: TKRWorker;
  I: Integer;
  B: TBytes;
begin
  W := TKRWorker.Create('t', @OnItem, @OnTick, 20, 100, 1 shl 20, @OnError);
  try
    for I := 1 to 50 do
    begin
      SetLength(B, I);
      AssertTrue(W.Push(I, B));
    end;
    Sleep(300);
  finally
    W.StopAndWait;
    W.Free;
  end;
  AssertEquals(50, FSeen.Count);
  for I := 1 to 50 do
    AssertEquals('order', Format('%d:%d', [I, I]), FSeen[I - 1]);
  AssertTrue('ticks while idle: ' + IntToStr(FTicks), FTicks >= 5);
end;

procedure TTestKRWorker.TestLimitsAndForce;
var
  W: TKRWorker;
  B: TBytes;
begin
  SetLength(B, 10);
  W := TKRWorker.Create('t', @OnSlowItem, nil, 1000, 2, 25, @OnError);
  try
    AssertTrue(W.Push(1, B));      // taken by the worker (sleeps 200 ms)
    Sleep(50);
    AssertTrue(W.Push(2, B));
    AssertTrue(W.Push(3, B));
    AssertFalse('item limit', W.Push(4, B));
    AssertTrue('forced push ignores the limit', W.PushForce(5, B));
  finally
    W.StopAndWait;
    W.Free;
  end;
  W := TKRWorker.Create('t', @OnSlowItem, nil, 1000, 100, 25, @OnError);
  try
    AssertTrue(W.Push(1, B));
    Sleep(50);
    AssertTrue(W.Push(2, B));
    AssertTrue(W.Push(3, B));
    AssertFalse('byte limit', W.Push(4, B));
  finally
    W.StopAndWait;
    W.Free;
  end;
end;

procedure TTestKRWorker.TestExceptionDoesNotStopWorker;
var
  W: TKRWorker;
begin
  W := TKRWorker.Create('t', @OnRaise, nil, 50, 100, 1 shl 20, @OnError);
  try
    W.Push(1, nil);
    W.Push(2, nil);
    Sleep(200);
  finally
    W.StopAndWait;
    W.Free;
  end;
  AssertEquals(2, FSeen.Count);
  AssertEquals('error', FSeen[0]);
  AssertEquals('2:0', FSeen[1]);
end;

{ --- audit --- }

procedure TTestKRAudit.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'kraudit-' + IntToStr(GetProcessID) + PathDelim;
end;

procedure TTestKRAudit.TearDown;
var
  SR: TSearchRec;
begin
  if FindFirst(FDir + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name <> '.') and (SR.Name <> '..') then DeleteFile(FDir + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  RemoveDir(FDir);
end;

procedure TTestKRAudit.TestEscapingAndNoInjection;
var
  A: TKRAuditLog;
  L: TStringArray;
begin
  A := TKRAuditLog.Create('', 30, 'dev-1');
  try
    A.Add(kaeRejected, 'sid', 'peer"x', 'name' + #10 + '{"event":"forged"}', [krpViewScreen],
      'reason', 'a\b');
    L := A.RecentLines;
    AssertEquals(1, Length(L));
    AssertTrue('quote escaped', Pos('"peer":"peer\"x"', L[0]) > 0);
    AssertTrue('no line break', Pos(#10, L[0]) = 0);
    AssertTrue('backslash escaped', Pos('a\\b', L[0]) > 0);
    AssertTrue('permissions', Pos('view-screen', L[0]) > 0);
    AssertEquals(1, A.CountEvent(kaeRejected));
    AssertEquals('injected text does not count as an event', 0, A.CountEvent(kaeApproved));
  finally
    A.Free;
  end;
end;

procedure TTestKRAudit.TestFileAndCsvExport;
var
  A: TKRAuditLog;
  SL: TStringList;
  N: Integer;
begin
  A := TKRAuditLog.Create(FDir, 30, 'dev-1');
  try
    A.Add(kaeServiceStart, 'start');
    A.Add(kaeApproved, 'sid', 'op-1', 'Mario "M" Rossi', [krpViewScreen, krpControlMouse], '', 'ok');
    N := A.ExportCsv(FDir + 'export.csv');
    AssertEquals(2, N);
  finally
    A.Free;
  end;
  SL := TStringList.Create;
  try
    SL.LoadFromFile(FDir + 'export.csv');
    AssertEquals(3, SL.Count);
    AssertEquals('time;event;local;session;peer;peerName;permissions;reason;detail', SL[0]);
    AssertTrue(Pos('"approved"', SL[2]) > 0);
    AssertTrue('CSV quote doubling', Pos('"Mario ""M"" Rossi"', SL[2]) > 0);
  finally
    SL.Free;
  end;
end;

procedure TTestKRAudit.TestRetention;
var
  A: TKRAuditLog;
  Old: TStringList;
begin
  ForceDirectories(FDir);
  Old := TStringList.Create;
  try
    Old.Add('{"event":"old"}');
    Old.SaveToFile(FDir + 'audit-2001-01-01.jsonl');
  finally
    Old.Free;
  end;
  A := TKRAuditLog.Create(FDir, 30, 'dev-1');
  try
    A.Add(kaeServiceStart, 'start'); // first write of the day purges
  finally
    A.Free;
  end;
  AssertFalse('file older than the retention deleted', FileExists(FDir + 'audit-2001-01-01.jsonl'));
end;

{ --- handshake --- }

procedure TTestKRHandshake.SetUp;
begin
  FToHost := TList.Create;
  FToClient := TList.Create;
end;

procedure TTestKRHandshake.TearDown;
var
  B: TBytes;
begin
  while Pop(FToHost, B) do ;
  while Pop(FToClient, B) do ;
  FToHost.Free;
  FToClient.Free;
end;

function TTestKRHandshake.SendToHost(const ARaw: TBytes): Boolean;
var
  P: PBytesBox;
begin
  New(P);
  P^.B := ARaw;
  FToHost.Add(P);
  Result := True;
end;

function TTestKRHandshake.SendToClient(const ARaw: TBytes): Boolean;
var
  P: PBytesBox;
begin
  New(P);
  P^.B := ARaw;
  FToClient.Add(P);
  Result := True;
end;

function TTestKRHandshake.Pop(AList: TList; out ARaw: TBytes): Boolean;
var
  P: PBytesBox;
begin
  Result := AList.Count > 0;
  ARaw := nil;
  if not Result then Exit;
  P := PBytesBox(AList[0]);
  AList.Delete(0);
  ARaw := P^.B;
  Dispose(P);
end;

function TTestKRHandshake.Identity(const AId: string; ADevice: Boolean; ARole: TKRRole): TKRIdentity;
begin
  Result := Default(TKRIdentity);
  Result.Id := AId;
  Result.DisplayName := 'Name of ' + AId;
  Result.IsDevice := ADevice;
  Result.Role := ARole;
end;

procedure TTestKRHandshake.Pump(AClient, AHost: TKRHandshake; out AClientSt, AHostSt: TKRHandshakeStatus);
var
  B: TBytes;
  Progress: Boolean;
begin
  AClientSt := khsContinue;
  AHostSt := khsContinue;
  repeat
    Progress := False;
    while (AHostSt = khsContinue) and Pop(FToHost, B) do
    begin
      AHostSt := AHost.Feed(B);
      Progress := True;
    end;
    while (AClientSt = khsContinue) and Pop(FToClient, B) do
    begin
      AClientSt := AClient.Feed(B);
      Progress := True;
    end;
  until not Progress;
end;

procedure TTestKRHandshake.TestDevCredentials;
var
  I, P: TKRIdentity;
begin
  I := Identity('op|1', False, krrOperator);
  I.DisplayName := 'A|B';
  AssertTrue(KRParseDevCredential(KRDevCredential(I), P));
  AssertEquals('separator removed from fields', 'op 1', P.Id);
  AssertFalse(P.IsDevice);
  AssertTrue(P.Role = krrOperator);
  AssertFalse('never verified', P.Verified);
  AssertTrue(P.MaxPermissions = KRRolePermissions(krrOperator));
  AssertFalse('garbage', KRParseDevCredential(TBytes.Create(1, 2, 3), P));
  AssertFalse('wrong role', KRParseDevCredential(TBytes.Create(Ord('K'), Ord('R')), P));
end;

procedure TTestKRHandshake.TestCompleteHandshake;
var
  C, H: TKRInsecureHandshake;
  CS, HS: TKRHandshakeStatus;
begin
  C := TKRInsecureHandshake.Create(khrClient, Identity('op-1', False, krrOperator), @SendToHost, True);
  H := TKRInsecureHandshake.Create(khrHost, Identity('KR-1', True, krrViewer), @SendToClient, True);
  try
    C.ExpectedPeerId := 'KR-1';
    C.Mode := ksmUnattended;
    C.RequestedPermissions := [krpViewScreen, krpControlMouse];
    C.ResumeToken := KRRandomBytes(KR_RESUME_TOKEN_SIZE);
    C.Start;
    Pump(C, H, CS, HS);
    AssertTrue('client done', CS = khsDone);
    AssertTrue('host done', HS = khsDone);
    AssertEquals('KR-1', C.Peer.Id);
    AssertTrue(C.Peer.IsDevice);
    AssertEquals('op-1', H.Peer.Id);
    AssertTrue(H.Mode = ksmUnattended);
    AssertTrue(H.RequestedPermissions = [krpViewScreen, krpControlMouse]);
    AssertEquals(KR_RESUME_TOKEN_SIZE, Length(H.ResumeToken));
    AssertFalse('development protection is not secure', H.Protection.IsSecure);
    AssertFalse(C.IsSecure);
  finally
    C.Free;
    H.Free;
  end;
end;

procedure TTestKRHandshake.TestHostRefusesWhenInsecureDisabled;
var
  C, H: TKRInsecureHandshake;
  CS, HS: TKRHandshakeStatus;
begin
  C := TKRInsecureHandshake.Create(khrClient, Identity('op-1', False, krrOperator), @SendToHost, True);
  H := TKRInsecureHandshake.Create(khrHost, Identity('KR-1', True, krrViewer), @SendToClient, False);
  try
    C.Start;
    Pump(C, H, CS, HS);
    AssertTrue(HS = khsFailed);
    AssertTrue(H.FailReason = kcrSecurityError);
  finally
    C.Free;
    H.Free;
  end;
end;

procedure TTestKRHandshake.TestClientRefusesWhenInsecureDisabled;
var
  C, H: TKRInsecureHandshake;
  CS, HS: TKRHandshakeStatus;
begin
  C := TKRInsecureHandshake.Create(khrClient, Identity('op-1', False, krrOperator), @SendToHost, False);
  H := TKRInsecureHandshake.Create(khrHost, Identity('KR-1', True, krrViewer), @SendToClient, True);
  try
    C.Start;
    Pump(C, H, CS, HS);
    AssertTrue(CS = khsFailed);
    AssertTrue(C.FailReason = kcrSecurityError);
  finally
    C.Free;
    H.Free;
  end;
end;

procedure TTestKRHandshake.TestWrongHostIdentityRejected;
var
  C, H: TKRInsecureHandshake;
  CS, HS: TKRHandshakeStatus;
begin
  C := TKRInsecureHandshake.Create(khrClient, Identity('op-1', False, krrOperator), @SendToHost, True);
  H := TKRInsecureHandshake.Create(khrHost, Identity('KR-EVIL', True, krrViewer), @SendToClient, True);
  try
    C.ExpectedPeerId := 'KR-1';
    C.Start;
    Pump(C, H, CS, HS);
    AssertTrue(CS = khsFailed);
    AssertTrue(C.FailReason = kcrAuthenticationFailed);
  finally
    C.Free;
    H.Free;
  end;
end;

procedure TTestKRHandshake.TestDuplicateHelloIgnoredAndRetransmitted;
var
  C, H: TKRInsecureHandshake;
  B, Hello: TBytes;
  St: TKRHandshakeStatus;
begin
  C := TKRInsecureHandshake.Create(khrClient, Identity('op-1', False, krrOperator), @SendToHost, True);
  H := TKRInsecureHandshake.Create(khrHost, Identity('KR-1', True, krrViewer), @SendToClient, True);
  try
    C.Start;
    AssertTrue(Pop(FToHost, Hello));     // first hello "lost"
    C.Tick(GetTickCount64 + 1500);       // retransmission
    AssertTrue('hello retransmitted', Pop(FToHost, B));
    AssertTrue('identical retransmission', (Length(B) = Length(Hello)) and
      (CompareByte(B[0], Hello[0], Length(B)) = 0));
    AssertTrue(H.Feed(B) = khsContinue);
    St := H.Feed(B);                     // duplicate after the answer
    AssertTrue('duplicate hello ignored', St = khsContinue);
  finally
    C.Free;
    H.Free;
  end;
end;

procedure TTestKRHandshake.TestUnexpectedMessageFails;
var
  H: TKRInsecureHandshake;
  HB: TKRHeartbeat;
begin
  H := TKRInsecureHandshake.Create(khrHost, Identity('KR-1', True, krrViewer), @SendToClient, True);
  try
    HB.SendTimeUs := 1;
    HB.EchoTimeUs := 0;
    AssertTrue(H.Feed(KREncodeHeartbeat(HB)) = khsFailed);
    AssertTrue(H.FailReason = kcrProtocolError);
  finally
    H.Free;
  end;
end;

{ --- misc --- }

procedure TTestKRMisc.TestInsecureProtection;
var
  P: IKRRecordProtection;
  B, O: TBytes;
begin
  P := TKRInsecureProtection.Create;
  B := TBytes.Create(1, 2, 3);
  AssertEquals(3, Length(P.Seal(0, B)));
  AssertTrue(P.Open(0, B, O));
  AssertEquals(3, Length(O));
  AssertFalse('empty record refused', P.Open(0, nil, O));
  AssertFalse(P.IsSecure);
  AssertEquals(0, P.Overhead);
end;

procedure TTestKRMisc.TestRandom;
var
  A, B: TBytes;
  S1, S2: TKRSessionId;
begin
  A := KRRandomBytes(32);
  B := KRRandomBytes(32);
  AssertEquals(32, Length(A));
  AssertFalse('two draws differ', CompareByte(A[0], B[0], 32) = 0);
  S1 := KRNewSessionId;
  S2 := KRNewSessionId;
  AssertFalse(KRIsNullSessionId(S1));
  AssertFalse(KRSameSessionId(S1, S2));
end;

function KRToHexStr(const B: TBytes): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(B) do Result := Result + IntToHex(B[I], 2);
end;

procedure TTestKRMisc.TestAccessPassword;
var
  V, V2: TKRPasswordVerifier;
  P, Q: string;
  I: Integer;
begin
  // random password: 8 characters of the unambiguous alphabet, different draws
  P := KRRandomAccessPassword(8);
  Q := KRRandomAccessPassword(8);
  AssertEquals(8, Length(P));
  AssertTrue('two draws differ', P <> Q);
  for I := 1 to Length(P) do
    AssertTrue('alphabet: ' + P[I], Pos(P[I], KR_PASSWORD_ALPHABET) > 0);
  // verifier
  V := KRMakePasswordVerifier(P);
  AssertTrue(KRCheckPassword(V, P));
  AssertFalse(KRCheckPassword(V, Q));
  AssertFalse('empty', KRCheckPassword(V, ''));
  AssertFalse('case matters', KRCheckPassword(V, UpperCase(P)));
  AssertTrue('no verifier: nothing required', KRCheckPassword(KRNoPassword, ''));
  // same password, different salt
  V2 := KRMakePasswordVerifier(P);
  AssertFalse('salted', KRToHexStr(V.Hash) = KRToHexStr(V2.Hash));
  // text form (host.ini): round trip, the password itself never appears
  AssertTrue(KRPasswordVerifierFromText(KRPasswordVerifierToText(V), V2));
  AssertTrue(KRCheckPassword(V2, P));
  AssertEquals(0, Pos(P, KRPasswordVerifierToText(V)));
  AssertEquals('', KRPasswordVerifierToText(KRNoPassword));
  AssertFalse('garbage', KRPasswordVerifierFromText('argon2id$2$8192$zz$00', V2));
  AssertFalse('other algorithm', KRPasswordVerifierFromText('md5$1$1$00$00', V2));
  AssertFalse('empty text', KRPasswordVerifierFromText('', V2));
  AssertEquals(0, Length(V2.Hash));
end;

initialization
  RegisterTest(TTestKRWorker);
  RegisterTest(TTestKRAudit);
  RegisterTest(TTestKRHandshake);
  RegisterTest(TTestKRMisc);
end.
