{ ===========================================================================
  Korg.LocalLoopback.Test
  ---------------------------------------------------------------------------
  Fully automated, non-interactive integration test (see requirements
  section 21, "Local loopback test"). Starts a rendezvous server, a relay
  server and two clients (A and B) entirely in-process on localhost, then
  verifies:

      1. both clients register
      2. A discovers B (PEER_LOOKUP / PEER_INFO)
      3. A and B negotiate a session
      4. direct UDP works where possible
      5. the session remains alive across a heartbeat interval
      6. DATA travels A -> B
      7. DATA travels B -> A
      8. heartbeat keeps the session up (tested by waiting past one interval)
      9. disconnect is detected by the peer
     10. a file (1 MiB of random bytes) travels B -> A and arrives
         byte-for-byte identical; the SENDER is told it completed too
     11. two files queued back to back (one of them empty) both complete
     12. closing the session in the middle of a large transfer reports the
         transfer as failed on the sender (instead of waiting forever)

  Pass a command-line argument to force a fallback path, exercising section
  21's "test mode that disables UDP or TCP":

      Korg.LocalLoopback.Test            - UDP direct (both sides enabled)
      Korg.LocalLoopback.Test notcp      - UDP disabled -> forces TCP-direct
      Korg.LocalLoopback.Test relay      - UDP and TCP-direct disabled -> relay

  Exits with code 0 if every check passes, 1 otherwise, and prints a
  PASS/FAIL line for each check so it can be used as a CI smoke test.
  =========================================================================== }
program Korg.LocalLoopback.Test;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, SyncObjs,
  Korg.Network.Types, Korg.Network.Session, Korg.Network.Client,
  Korg.Network.Rendezvous, Korg.Network.Relay;

const
  TCP_PORT = 25900;
  UDP_PORT = 25901;
  RELAY_PORT = 25902;

type
  TCheckList = class
  private
    FLock: TCriticalSection;
    FPassCount, FFailCount: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Check(ACondition: Boolean; const AName: string);
    function AllPassed: Boolean;
  end;

constructor TCheckList.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TCheckList.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

procedure TCheckList.Check(ACondition: Boolean; const AName: string);
begin
  FLock.Enter;
  try
    if ACondition then
    begin
      Inc(FPassCount);
      Writeln('  [PASS] ', AName);
    end
    else
    begin
      Inc(FFailCount);
      Writeln('  [FAIL] ', AName);
    end;
    Flush(Output); // keep the log readable even if the process is killed
  finally
    FLock.Leave;
  end;
end;

function TCheckList.AllPassed: Boolean;
begin
  Result := FFailCount = 0;
end;

type
  { Holds one side (A or B) of the test: its client, its resulting session,
    and what it observed, all guarded by a lock since callbacks fire on
    background threads. }
  TTestPeer = class
  public
    Name: string;
    Client: TKorgClient;
    Session: IKorgPeerSession;
    Lock: TCriticalSection;
    Connected: Boolean;
    ReceivedChat: string;
    Disconnected: Boolean;
    DisconnectReason: string;
    FileCompletedCount, FileFailedCount: Integer;
    FileResult: string;
    constructor Create(const AName: string);
    destructor Destroy; override;
    procedure OnConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
    procedure OnSessionData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind; const AData: TBytes);
    procedure OnSessionDisconnected(Sender: TObject; const AReason: string);
    procedure OnLog(Sender: TObject; const MessageText: string);
    procedure OnFileCompleted(Sender: TObject; const ATransferId, AReason: string);
    procedure OnFileFailed(Sender: TObject; const ATransferId, AReason: string);
    function WaitFilesDone(ACount, ATimeoutMs: Integer): Boolean;
    function FileFailed: Boolean;
    function WaitConnected(ATimeoutMs: Integer): Boolean;
    function WaitChatReceived(ATimeoutMs: Integer): Boolean;
    function WaitDisconnected(ATimeoutMs: Integer): Boolean;
  end;

constructor TTestPeer.Create(const AName: string);
begin
  inherited Create;
  Name := AName;
  Lock := TCriticalSection.Create;
  Client := TKorgClient.Create;
  Client.OnConnected := @OnConnected;
  Client.OnLog := @OnLog;
end;

destructor TTestPeer.Destroy;
begin
  Client.Free;
  Lock.Free;
  inherited Destroy;
end;

procedure TTestPeer.OnLog(Sender: TObject; const MessageText: string);
begin
  Writeln('    [', Name, '] ', MessageText);
end;

procedure TTestPeer.OnConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
begin
  Lock.Enter;
  try
    Session := ASession;
    Connected := True;
  finally
    Lock.Leave;
  end;
  Session.SetOnData(@OnSessionData);
  Session.SetOnDisconnected(@OnSessionDisconnected);
  Session.SetOnFileTransferCompleted(@OnFileCompleted);
  Session.SetOnFileTransferFailed(@OnFileFailed);
end;

procedure TTestPeer.OnFileCompleted(Sender: TObject; const ATransferId, AReason: string);
begin
  Lock.Enter;
  try
    Inc(FileCompletedCount);
    FileResult := AReason;
  finally
    Lock.Leave;
  end;
end;

procedure TTestPeer.OnFileFailed(Sender: TObject; const ATransferId, AReason: string);
begin
  Lock.Enter;
  try
    Inc(FileFailedCount);
    FileResult := AReason;
  finally
    Lock.Leave;
  end;
end;

function TTestPeer.FileFailed: Boolean;
begin
  Lock.Enter;
  try
    Result := FileFailedCount > 0;
  finally
    Lock.Leave;
  end;
end;

{ True once ACount transfers have finished (completed or failed) on this side. }
function TTestPeer.WaitFilesDone(ACount, ATimeoutMs: Integer): Boolean;
var
  Deadline: Int64;
begin
  Deadline := GetTickCount64 + ATimeoutMs;
  repeat
    Lock.Enter;
    try
      Result := FileCompletedCount + FileFailedCount >= ACount;
    finally
      Lock.Leave;
    end;
    if Result then Exit;
    Sleep(50);
  until GetTickCount64 > Deadline;
end;

function FilesIdentical(const A, B: string): Boolean;
var
  FA, FB: TMemoryStream;
begin
  Result := False;
  if not (FileExists(A) and FileExists(B)) then Exit;
  FA := TMemoryStream.Create;
  FB := TMemoryStream.Create;
  try
    try
      FA.LoadFromFile(A);
      FB.LoadFromFile(B);
      Result := (FA.Size = FB.Size) and CompareMem(FA.Memory, FB.Memory, FA.Size);
    except
      Result := False; // e.g. receiver still holds the file open: not identical yet
    end;
  finally
    FA.Free;
    FB.Free;
  end;
end;

procedure MakeRandomFile(const AFileName: string; ASize: Integer);
var
  F: TFileStream;
  Buf: TBytes;
  I: Integer;
begin
  SetLength(Buf, ASize);
  for I := 0 to ASize - 1 do
    Buf[I] := Byte(Random(256));
  F := TFileStream.Create(AFileName, fmCreate);
  try
    F.WriteBuffer(Buf[0], ASize);
  finally
    F.Free;
  end;
end;

procedure TTestPeer.OnSessionData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind;
  const AData: TBytes);
begin
  if AChannel = korgChannelChat then
  begin
    Lock.Enter;
    try
      ReceivedChat := KorgBytesToStr(AData);
    finally
      Lock.Leave;
    end;
  end;
end;

procedure TTestPeer.OnSessionDisconnected(Sender: TObject; const AReason: string);
begin
  Lock.Enter;
  try
    Disconnected := True;
    DisconnectReason := AReason;
  finally
    Lock.Leave;
  end;
end;

function TTestPeer.WaitConnected(ATimeoutMs: Integer): Boolean;
var
  Deadline: Int64;
begin
  Deadline := GetTickCount64 + ATimeoutMs;
  repeat
    Lock.Enter;
    try
      Result := Connected;
    finally
      Lock.Leave;
    end;
    if Result then Exit;
    Sleep(50);
  until GetTickCount64 > Deadline;
end;

function TTestPeer.WaitChatReceived(ATimeoutMs: Integer): Boolean;
var
  Deadline: Int64;
begin
  Deadline := GetTickCount64 + ATimeoutMs;
  repeat
    Lock.Enter;
    try
      Result := ReceivedChat <> '';
    finally
      Lock.Leave;
    end;
    if Result then Exit;
    Sleep(50);
  until GetTickCount64 > Deadline;
end;

function TTestPeer.WaitDisconnected(ATimeoutMs: Integer): Boolean;
var
  Deadline: Int64;
begin
  Deadline := GetTickCount64 + ATimeoutMs;
  repeat
    Lock.Enter;
    try
      Result := Disconnected;
    finally
      Lock.Leave;
    end;
    if Result then Exit;
    Sleep(50);
  until GetTickCount64 > Deadline;
end;

var
  Rendezvous: TKorgRendezvousServer;
  Relay: TKorgRelayServer;
  PeerA, PeerB: TTestPeer;
  Checks: TCheckList;
  Mode: string;
  DisableUdp, DisableTcp: Boolean;
  ExpectedMethod: TKorgConnectionMethod;
  FastOptions: TKorgSessionOptions;
  WorkDir, SrcFile, DstFile: string;
begin
  Randomize;
  Mode := '';
  if ParamCount >= 1 then Mode := LowerCase(ParamStr(1));
  DisableUdp := (Mode = 'notcp') or (Mode = 'relay');
  DisableTcp := (Mode = 'relay');

  if Mode = 'relay' then ExpectedMethod := kcmRelay
  else if Mode = 'notcp' then ExpectedMethod := kcmTcpDirect
  else ExpectedMethod := kcmUdpDirect;

  Writeln('=== Korg Network Library local loopback test (mode=', Mode, ') ===');

  Checks := TCheckList.Create;
  Rendezvous := TKorgRendezvousServer.Create(TCP_PORT, UDP_PORT);
  Relay := TKorgRelayServer.Create(RELAY_PORT);
  PeerA := TTestPeer.Create('A');
  PeerB := TTestPeer.Create('B');
  try
    Rendezvous.RelayHost := '127.0.0.1';
    Rendezvous.RelayPort := RELAY_PORT;
    Rendezvous.Start;
    Relay.Start;

    // Use a short heartbeat so the "session survives past a heartbeat
    // interval" and "disconnect is detected promptly" checks run fast.
    FastOptions := KorgDefaultSessionOptions;
    FastOptions.HeartbeatIntervalMs := 500;
    FastOptions.HeartbeatTimeoutMs := 2500;
    PeerA.Client.SessionOptions := FastOptions;
    PeerB.Client.SessionOptions := FastOptions;

    PeerA.Client.DisableUdp := DisableUdp;
    PeerB.Client.DisableUdp := DisableUdp;
    PeerA.Client.DisableTcpDirect := DisableTcp;
    PeerB.Client.DisableTcpDirect := DisableTcp;

    PeerA.Client.Configure('127.0.0.1', TCP_PORT, UDP_PORT);
    PeerB.Client.Configure('127.0.0.1', TCP_PORT, UDP_PORT);

    Checks.Check(PeerA.Client.Register(5000), '1. client A registers');
    Checks.Check(PeerB.Client.Register(5000), '1. client B registers');
    Writeln('    A = ', PeerA.Client.ClientId, ', B = ', PeerB.Client.ClientId);

    // Give the UDP reflexive-endpoint discovery a moment to land before A
    // looks B up, so the UDP-direct path actually has a chance to work.
    Sleep(500);

    try
      PeerA.Client.ConnectToPeer(PeerB.Client.ClientId, 10000);
      Checks.Check(True, '2+3. A discovers and negotiates a session with B');
    except
      on E: Exception do
        Checks.Check(False, '2+3. A discovers and negotiates a session with B (' + E.Message + ')');
    end;
    // ConnectToPeer's return value and PeerA.OnConnected's callback both
    // resolve to the same session object; WaitConnected confirms the
    // callback-recorded one (PeerA.Session) is in place.
    Checks.Check(PeerA.WaitConnected(2000), '3. A session object is live');
    Checks.Check(PeerB.WaitConnected(5000), '3. B received the session too (bidirectional coordination)');

    if Assigned(PeerA.Session) then
      Checks.Check(PeerA.Session.ConnectionMethod = ExpectedMethod,
        Format('4. negotiated method matches expectation (%d)', [Ord(ExpectedMethod)]));

    if Assigned(PeerA.Session) and Assigned(PeerB.Session) then
    begin
      Checks.Check(PeerA.Session.Connected and PeerB.Session.Connected,
        '5. both sides report Connected immediately after negotiation');

      PeerA.Session.SendReliable(korgChannelChat, KorgBytes('hello from A'));
      Checks.Check(PeerB.WaitChatReceived(3000), '6. DATA travels A -> B');

      PeerB.Session.SendReliable(korgChannelChat, KorgBytes('hello from B'));
      Checks.Check(PeerA.WaitChatReceived(3000), '7. DATA travels B -> A');

      // 10. file transfer B -> A, verified byte for byte.
      WorkDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
        'korg-loopback-' + IntToStr(GetProcessID);
      ForceDirectories(WorkDir + PathDelim + 'in');
      SrcFile := WorkDir + PathDelim + 'payload.bin';
      DstFile := WorkDir + PathDelim + 'in' + PathDelim + 'payload.bin';
      MakeRandomFile(SrcFile, 1024 * 1024);
      PeerA.Session.DownloadDirectory := WorkDir + PathDelim + 'in';
      PeerB.Session.SendFile(SrcFile);
      Checks.Check(PeerA.WaitFilesDone(1, 30000) and not PeerA.FileFailed,
        '10. file transfer B -> A completes on the receiver (' + PeerA.FileResult + ')');
      Checks.Check(FilesIdentical(SrcFile, DstFile),
        '10. received file is byte-for-byte identical');
      Checks.Check(PeerB.WaitFilesDone(1, 10000) and not PeerB.FileFailed,
        '10. the sender is notified that the transfer completed');
      Checks.Check(PeerA.Session.Connected and PeerB.Session.Connected,
        '10. session still alive after the file transfer');

      // 11. two queued files, one empty: the bulk slot must be released
      // after each so the next one starts, and a 0-byte file must finish.
      MakeRandomFile(WorkDir + PathDelim + 'second.bin', 100 * 1024 + 7);
      with TFileStream.Create(WorkDir + PathDelim + 'empty.bin', fmCreate) do Free;
      PeerB.Session.SendFile(WorkDir + PathDelim + 'second.bin');
      PeerB.Session.SendFile(WorkDir + PathDelim + 'empty.bin');
      Checks.Check(PeerA.WaitFilesDone(3, 30000) and not PeerA.FileFailed,
        '11. two queued files (one empty) complete on the receiver');
      Checks.Check(PeerB.WaitFilesDone(3, 10000) and not PeerB.FileFailed,
        '11. ... and on the sender');
      Checks.Check(FilesIdentical(WorkDir + PathDelim + 'second.bin',
          WorkDir + PathDelim + 'in' + PathDelim + 'second.bin') and
        FileExists(WorkDir + PathDelim + 'in' + PathDelim + 'empty.bin'),
        '11. both queued files arrived intact');

      // 8. heartbeat: sleep past two heartbeat intervals and confirm the
      // session is still alive purely on the strength of PING/PONG.
      Sleep(1500);
      Checks.Check(PeerA.Session.Connected and PeerB.Session.Connected,
        '8. heartbeat keeps the session alive past its interval');

      // 12 + 9. start a large transfer, then close A's side mid-way: B must
      // notice the disconnect AND be told its transfer failed.
      MakeRandomFile(WorkDir + PathDelim + 'big.bin', 64 * 1024 * 1024);
      PeerB.Session.SendFile(WorkDir + PathDelim + 'big.bin');
      Sleep(100);
      PeerA.Session.Close;
      Checks.Check(PeerB.WaitDisconnected(4000), '9. peer disconnect is detected');
      Checks.Check(PeerB.WaitFilesDone(4, 4000) and PeerB.FileFailed,
        '12. the interrupted transfer is reported as failed to the sender (' +
        PeerB.FileResult + ')');
    end
    else
    begin
      Checks.Check(False, '5. both sides report Connected immediately after negotiation');
      Checks.Check(False, '6. DATA travels A -> B');
      Checks.Check(False, '7. DATA travels B -> A');
      Checks.Check(False, '8. heartbeat keeps the session alive past its interval');
      Checks.Check(False, '9. peer disconnect is detected');
    end;

  finally
    if Assigned(PeerA.Session) then PeerA.Session.Close;
    if Assigned(PeerB.Session) then PeerB.Session.Close;
    PeerA.Client.Stop;
    PeerB.Client.Stop;
    Relay.Stop;
    Rendezvous.Stop;

    PeerA.Free;
    PeerB.Free;
    Relay.Free;
    Rendezvous.Free;
  end;

  Writeln('===================================================================');
  if Checks.AllPassed then
  begin
    Writeln('ALL CHECKS PASSED');
    Checks.Free;
    Halt(0);
  end
  else
  begin
    Writeln('SOME CHECKS FAILED');
    Checks.Free;
    Halt(1);
  end;
end.
