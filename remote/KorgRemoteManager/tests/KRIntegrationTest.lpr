{ KorgRemoteManager - automated in-process integration test
  (docs/ARCHITECTURE.md §17.5).

  Real rendezvous and relay servers, real network sessions, real
  KorgScreenLibrary and KorgInputLibrary engines; only the platform
  backends are replaced: screen = TKSImageCaptureBackend (synthetic
  desktop with two monitors, one at negative coordinates), input =
  TKIRecordingInjectBackend (records what would be injected).

  Runs in the INSECURE DEVELOPMENT MODE (phase 4): no encryption.

     KRIntegrationTest            UDP direct
     KRIntegrationTest notcp      UDP disabled -> TCP direct
     KRIntegrationTest relay      UDP and TCP direct disabled -> relay

  Exit code 0 when every check passes. }
program KRIntegrationTest;

{$mode objfpc}{$H+}
{$modeswitch arrayoperators}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, SyncObjs,
  Korg.Network.Types, Korg.Network.Rendezvous, Korg.Network.Relay,
  KorgScreenTypes, KorgScreenBuffer, KorgScreenCapture, KorgScreenReceiver,
  KorgInputTypes, KorgInputKeyboard, KorgInputManager, KorgInputSender,
  KRTypes, KRConfig, KRAudit, KRHandshake, KRSession, KRManager, KRBridge,
  KRCrypto, KRCertificates, KRKeyStore, KRPolicy, KRRendezvousService, KorgScreenScale,
  KRFileProtocol, KRFileStore, KRFileTransfer, KRProtocol;

const
  TCP_PORT = 27900;
  UDP_PORT = 27901;
  RELAY_PORT = 27902;
  MON_A = 1001;
  MON_B = 1002;

var
  PassCount: Integer = 0;
  FailCount: Integer = 0;
  ModeName: string = 'udp';
  NoUdp: Boolean = False;
  NoTcp: Boolean = False;
  SecureMode: Boolean = False;
  CurTcp: Word = TCP_PORT;
  CurUdp: Word = UDP_PORT;
  CaPriv, CaPub: TBytes;
  NextSerial: QWord = 100;
  SecureSvc: TKRRendezvousService = nil;
  TmpDir, PublishDir, StatusDir: string;

procedure Check(ACondition: Boolean; const AName: string);
begin
  if ACondition then
  begin
    Inc(PassCount);
    Writeln('  [PASS] ', AName);
  end
  else
  begin
    Inc(FailCount);
    Writeln('  [FAIL] ', AName);
  end;
  Flush(Output);
end;

type
  TBoolFunc = function: Boolean of object;
  TFakeComputer = class;

  { Image backend that leaves the fake computer when the session frees it. }
  TTrackedScreen = class(TKSImageCaptureBackend)
  public
    Owner: TFakeComputer;
    destructor Destroy; override;
  end;

  { Recording backend that hands its log to the fake computer when the
    session frees it (the receiver owns its backend). }
  TArchivingInjector = class(TKIRecordingInjectBackend)
  public
    Owner: TFakeComputer;
    destructor Destroy; override;
  end;

  { Synthetic "computer": monitors, screen backends and input backends
    created for each host session. }
  TFakeComputer = class
  public
    Name: string;
    Lock: TCriticalSection;
    Monitors: TKSMonitorInfoArray;
    Content: array of TKSImage;           // current desktop content per monitor
    Screens: TList;                       // TKSImageCaptureBackend created (owned by the managers)
    Injectors: TList;                     // live TArchivingInjector
    Archive: TKIInjectedActionArray;      // actions of the injectors already freed
    ApprovalAnswer: Integer;              // 0 = none, 1 = approve, 2 = reject
    ApprovalPermissions: TKRPermissions;
    ApprovalRequests: Integer;
    constructor Create(const AName: string);
    destructor Destroy; override;
    function NewScreen: TKSCaptureBackend;
    function NewInjector: TKIInjectBackend;
    procedure Paint(AMonitor: Integer; const R: TKSRect; AColor: LongWord);
    { Fills a whole monitor with random pixels (incompressible). }
    procedure PaintNoise(AMonitor: Integer);
    function LastInjector: TKIRecordingInjectBackend;
    function AllActions: TKIInjectedActionArray;
    procedure ClearActions;
    procedure OnApproval(Sender: TKRManager; ASession: TKRHostSession);
  end;

  TLogSink = class
    Prefix: string;
    Verbose: Boolean;
    procedure OnLog(Sender: TKRManager; const AMessage: string);
  end;

procedure TLogSink.OnLog(Sender: TKRManager; const AMessage: string);
begin
  if Verbose then
    Writeln('    ', Prefix, ' ', AMessage);
end;

function WaitFor(ATimeoutMs: Integer; AFunc: TBoolFunc): Boolean;
var
  T0: QWord;
begin
  T0 := GetTickCount64;
  repeat
    if AFunc() then Exit(True);
    Sleep(20);
  until GetTickCount64 - T0 > QWord(ATimeoutMs);
  Result := AFunc();
end;

{ TFakeComputer }

constructor TFakeComputer.Create(const AName: string);
var
  I, X, Y: Integer;
begin
  inherited Create;
  Name := AName;
  Lock := TCriticalSection.Create;
  Screens := TList.Create;
  Injectors := TList.Create;
  SetLength(Monitors, 2);
  Monitors[0] := KSMonitor(MON_A, -640, 0, 640, 480, False, 'left');
  Monitors[1] := KSMonitor(MON_B, 0, 0, 1024, 768, True, 'main');
  SetLength(Content, 2);
  for I := 0 to 1 do
  begin
    Content[I] := TKSImage.Create(Monitors[I].Width, Monitors[I].Height);
    for Y := 0 to Content[I].Height - 1 do
      for X := 0 to Content[I].Width - 1 do
        Content[I].SetPixel(X, Y, KSRGB((X * 7 + I * 50) and $FF, (Y * 3) and $FF, ((X xor Y) + I) and $FF));
  end;
end;

destructor TFakeComputer.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(Content) do Content[I].Free;
  Screens.Free;
  Injectors.Free;
  Lock.Free;
  inherited Destroy;
end;

destructor TTrackedScreen.Destroy;
begin
  Owner.Lock.Enter;
  try
    Owner.Screens.Remove(Self);
  finally
    Owner.Lock.Leave;
  end;
  inherited Destroy;
end;

function TFakeComputer.NewScreen: TKSCaptureBackend;
var
  B: TTrackedScreen;
  I: Integer;
begin
  B := TTrackedScreen.Create;
  B.Owner := Self;
  B.SetMonitors(Monitors);
  Lock.Enter;
  try
    for I := 0 to High(Monitors) do
      B.SetMonitorImage(Monitors[I].MonitorID, Content[I]);
    Screens.Add(B);
  finally
    Lock.Leave;
  end;
  Result := B;
end;

destructor TArchivingInjector.Destroy;
var
  A: TKIInjectedAction;
begin
  Owner.Lock.Enter;
  try
    for A in Actions do
      Owner.Archive := Owner.Archive + [A];
    Owner.Injectors.Remove(Self);
  finally
    Owner.Lock.Leave;
  end;
  inherited Destroy;
end;

function TFakeComputer.AllActions: TKIInjectedActionArray;
var
  I: Integer;
  A: TKIInjectedAction;
begin
  Lock.Enter;
  try
    Result := Copy(Archive);
    for I := 0 to Injectors.Count - 1 do
      for A in TKIRecordingInjectBackend(Injectors[I]).Actions do
        Result := Result + [A];
  finally
    Lock.Leave;
  end;
end;

procedure TFakeComputer.ClearActions;
var
  I: Integer;
begin
  Lock.Enter;
  try
    Archive := nil;
    for I := 0 to Injectors.Count - 1 do
      TKIRecordingInjectBackend(Injectors[I]).ClearActions;
  finally
    Lock.Leave;
  end;
end;

function TFakeComputer.NewInjector: TKIInjectBackend;
var
  B: TArchivingInjector;
begin
  B := TArchivingInjector.Create;
  B.Owner := Self;
  B.SetMonitors(KIFromKSMonitorsKR(Monitors));
  Lock.Enter;
  try
    Injectors.Add(B);
  finally
    Lock.Leave;
  end;
  Result := B;
end;

procedure TFakeComputer.Paint(AMonitor: Integer; const R: TKSRect; AColor: LongWord);
var
  I: Integer;
  B: TKSImageCaptureBackend;
begin
  Lock.Enter;
  try
    Content[AMonitor].FillRect(R, AColor);
    for I := 0 to Screens.Count - 1 do
    begin
      B := TKSImageCaptureBackend(Screens[I]);
      B.SetMonitorImage(Monitors[AMonitor].MonitorID, Content[AMonitor]);
      B.MarkChanged(Monitors[AMonitor].MonitorID, R);
    end;
  finally
    Lock.Leave;
  end;
end;

procedure TFakeComputer.PaintNoise(AMonitor: Integer);
var
  I, X, Y: Integer;
  B: TKSImageCaptureBackend;
  R: TKSRect;
begin
  Lock.Enter;
  try
    for Y := 0 to Content[AMonitor].Height - 1 do
      for X := 0 to Content[AMonitor].Width - 1 do
        Content[AMonitor].SetPixel(X, Y, KSRGB(Random(256), Random(256), Random(256)));
    R := TKSRect.Make(0, 0, Content[AMonitor].Width, Content[AMonitor].Height);
    for I := 0 to Screens.Count - 1 do
    begin
      B := TKSImageCaptureBackend(Screens[I]);
      B.SetMonitorImage(Monitors[AMonitor].MonitorID, Content[AMonitor]);
      B.MarkChanged(Monitors[AMonitor].MonitorID, R);
    end;
  finally
    Lock.Leave;
  end;
end;

function TFakeComputer.LastInjector: TKIRecordingInjectBackend;
begin
  Lock.Enter;
  try
    if Injectors.Count = 0 then Result := nil
    else Result := TKIRecordingInjectBackend(Injectors[Injectors.Count - 1]);
  finally
    Lock.Leave;
  end;
end;

procedure TFakeComputer.OnApproval(Sender: TKRManager; ASession: TKRHostSession);
begin
  Lock.Enter;
  try
    Inc(ApprovalRequests);
  finally
    Lock.Leave;
  end;
  case ApprovalAnswer of
    1: ASession.Approve(ApprovalPermissions);
    2: ASession.Reject('the user said no');
  end;
end;

{ ------------------------------------------------------------------ }

{ --- company credentials (secure mode) --- }

function MakeCreds(AKind: TKRCertKind; const AId: string; ARole: TKRRole; ANotAfter: Int64;
  const ASigner: TBytes; out ASerial: QWord): TKRCredentials;
var
  C: TKRCertificate;
  Priv, Pub: TBytes;
begin
  KREd25519NewKeyPair(Priv, Pub);
  Inc(NextSerial);
  ASerial := NextSerial;
  C := Default(TKRCertificate);
  C.Kind := AKind;
  C.Serial := ASerial;
  if AKind = kckDevice then C.SubjectId := KRDeviceIdFromPublicKey(Pub) else C.SubjectId := AId;
  C.DisplayName := 'Cert ' + AId;
  C.PublicKey := Pub;
  C.Role := ARole;
  C.Permissions := KRRolePermissions(ARole);
  C.NotBefore := ANotAfter - 30 * 86400;
  C.NotAfter := ANotAfter;
  C.IssuerKeyId := KRIssuerKeyId(KREd25519PublicFromPrivate(ASigner));
  Result := Default(TKRCredentials);
  Result.CaPublicKey := CaPub;
  Result.Certificate := KRSignCertificate(C, ASigner);
  KRDecodeCertificate(Result.Certificate, Result.Cert);
  Result.PrivateKey := Priv;
end;

function DeviceCreds(const AName: string): TKRCredentials;
var
  S: QWord;
begin
  Result := MakeCreds(kckDevice, AName, krrViewer, KRNowUnix + 86400, CaPriv, S);
end;

function OperatorCreds(const AId: string; ARole: TKRRole; out ASerial: QWord): TKRCredentials;
begin
  Result := MakeCreds(kckOperator, AId, ARole, KRNowUnix + 86400, CaPriv, ASerial);
end;

type
  { what the phase-7 rendezvous does: only devices proving their id register it }
  TRegAuth = class
    Nonces: TKRNonceCache;
    Accepted, Refused: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure Authorize(Sender: TObject; const ARequestedClientId: string; const AAuthData: TBytes;
      const APeerIP: string; var AAllow: Boolean; var AReason: string);
  end;

constructor TRegAuth.Create;
begin
  Nonces := TKRNonceCache.Create;
end;

destructor TRegAuth.Destroy;
begin
  Nonces.Free;
  inherited Destroy;
end;

procedure TRegAuth.Authorize(Sender: TObject; const ARequestedClientId: string; const AAuthData: TBytes;
  const APeerIP: string; var AAllow: Boolean; var AReason: string);
var
  D: string;
begin
  if ARequestedClientId = '' then
  begin
    AAllow := True; // operators: random network id
    Exit;
  end;
  AAllow := KRVerifyRegistrationProof(AAuthData, ARequestedClientId, CaPub, KRNowUnix * 1000, nil,
    Nonces, D);
  AReason := D;
  if AAllow then Inc(Accepted) else Inc(Refused);
end;

function BaseConfig(AAllowInsecure: Boolean): TKRConfig;
begin
  Result := KRDefaultConfig;
  Result.RendezvousHost := '127.0.0.1';
  Result.RendezvousTcpPort := CurTcp;
  Result.RendezvousUdpPort := CurUdp;
  Result.AllowInsecureDevelopment := AAllowInsecure;
  Result.ReconnectWindowSec := 30;
  Result.ApprovalTimeoutSec := 10;
  Result.MaxFps := 30;
end;

function NewHost(AComputer: TFakeComputer; AAllowInsecure: Boolean; ALog: TLogSink;
  const ACred: TKRCredentials): TKRManager;
var
  O: TKRManagerOptions;
begin
  O := KRDefaultManagerOptions;
  O.Config := BaseConfig(AAllowInsecure);
  O.Config.AllowUnattended := True;
  O.Identity := Default(TKRIdentity);
  O.Identity.Id := 'host-' + AComputer.Name;
  O.Identity.DisplayName := 'PC ' + AComputer.Name;
  O.Identity.IsDevice := True;
  O.EnableHost := True;
  O.EnableClient := False;
  O.ScreenBackendFactory := @AComputer.NewScreen;
  O.InjectBackendFactory := @AComputer.NewInjector;
  O.NativeCursor := False; // fake computer: position from the recording backend
  O.Credentials := ACred;
  O.DisableUdp := NoUdp;
  O.DisableTcpDirect := NoTcp;
  Result := TKRManager.Create(O);
  Result.OnApprovalRequest := @AComputer.OnApproval;
  Result.OnLog := @ALog.OnLog;
end;

function NewClient(const AOperator: string; AAllowInsecure: Boolean; ALog: TLogSink;
  const ACred: TKRCredentials): TKRManager;
var
  O: TKRManagerOptions;
begin
  O := KRDefaultManagerOptions;
  O.Config := BaseConfig(AAllowInsecure);
  O.Identity := Default(TKRIdentity);
  O.Identity.Id := AOperator;
  O.Identity.DisplayName := 'Operator ' + AOperator;
  O.Identity.Role := krrOperator;
  O.EnableHost := False;
  O.EnableClient := True;
  O.DisableUdp := NoUdp;
  O.DisableTcpDirect := NoTcp;
  O.Credentials := ACred;
  Result := TKRManager.Create(O);
  Result.OnLog := @ALog.OnLog;
end;

{ ---- checks expressed as methods so WaitFor can poll them ---- }

type
  TProbe = class
  public
    Client: TKRClientSession;
    Computer: TFakeComputer;
    Host: TKRManager;
    Img: TKSImage;
    TargetState: TKRSessionState;
    MinFrames: QWord;
    WantSerial: QWord;
    function IsActive: Boolean;
    function IsClosed: Boolean;
    function IsReconnecting: Boolean;
    function InState: Boolean;
    function ScreenMatches: Boolean;
    function HasRemoteMonitors: Boolean;
    function HostHasSession: Boolean;
    function HostSessionCountZero: Boolean;
    function FramesAtLeast: Boolean;
    function RttMeasured: Boolean;
  public
    { 0.12.0 }
    ExpectScale: Integer;
    function ScaleIs: Boolean;
    function ReducedLayout: Boolean;
    function HostGotChat: Boolean;
    function FilesIdle: Boolean;
    function CopyMoving: Boolean;
    function RemoteFolderRead: Boolean;
    function ShortcutAnswered: Boolean;
    function OneShortcut: Boolean;
    function ClientGotChat: Boolean;
    constructor Create;
    destructor Destroy; override;
  end;

constructor TProbe.Create;
begin
  Img := TKSImage.Create;
end;

destructor TProbe.Destroy;
begin
  Img.Free;
  inherited Destroy;
end;

function TProbe.IsActive: Boolean;
begin
  Result := Client.State = kssActive;
end;

function TProbe.IsClosed: Boolean;
begin
  Result := Client.State = kssClosed;
end;

function TProbe.IsReconnecting: Boolean;
begin
  Result := Client.State = kssReconnecting;
end;

function TProbe.InState: Boolean;
begin
  Result := Client.State = TargetState;
end;

function TProbe.ScreenMatches: Boolean;
var
  I: Integer;
begin
  Result := False;
  if not Assigned(Client.ScreenReceiver) then Exit;
  Computer.Lock.Enter;
  try
    for I := 0 to High(Computer.Monitors) do
    begin
      if not Client.ScreenReceiver.GetMonitorImage(Computer.Monitors[I].MonitorID, Img) then Exit;
      if not Img.SameContent(Computer.Content[I]) then Exit;
    end;
  finally
    Computer.Lock.Leave;
  end;
  Result := True;
end;

function TProbe.ScaleIs: Boolean;
begin
  Result := Client.ScreenScale = ExpectScale;
end;

{ the receiver has the monitors at ExpectScale % of the real size }
function TProbe.ReducedLayout: Boolean;
var
  M: TKSMonitorInfoArray;
  I: Integer;
begin
  Result := False;
  if not Assigned(Client.ScreenReceiver) then Exit;
  M := Client.ScreenReceiver.GetMonitors;
  if Length(M) <> Length(Computer.Monitors) then Exit;
  for I := 0 to High(M) do
    if (M[I].Width <> KSScaledLength(Computer.Monitors[I].Width, ExpectScale)) or
       (M[I].Height <> KSScaledLength(Computer.Monitors[I].Height, ExpectScale)) or
       not Client.ScreenReceiver.GetMonitorImage(M[I].MonitorID, Img) or
       (Img.Width <> M[I].Width) then
      Exit;
  Result := True;
end;

function TProbe.FilesIdle: Boolean;
begin
  Result := not Client.Files.Busy;
end;

{ the last copy has moved something and is not finished }
function TProbe.CopyMoving: Boolean;
var
  L: TKRFileItems;
begin
  L := Client.Files.Items;
  Result := (Length(L) > 0) and (L[High(L)].State = kfiCopying) and (L[High(L)].BytesDone > 1000000);
end;

function TProbe.RemoteFolderRead: Boolean;
begin
  Result := Client.Files.RemoteSerial >= WantSerial;
end;

function TProbe.ShortcutAnswered: Boolean;
var
  M: TKRShortcutMsg;
begin
  Result := Client.ShortcutOutcome(M) >= WantSerial;
end;

function TProbe.OneShortcut: Boolean;
begin
  Result := Client.ShortcutsAvailable.Enabled = [kscWinD];
end;

procedure WriteTestFile(const APath: string; ASize: Integer);
var
  F: TFileStream;
  B: TBytes;
  I: Integer;
begin
  B := nil;
  SetLength(B, ASize);
  for I := 0 to ASize - 1 do B[I] := Byte(I * 13 + I div 7919);
  F := TFileStream.Create(APath, fmCreate);
  try
    F.WriteBuffer(B[0], ASize);
  finally
    F.Free;
  end;
end;

function HashOf(const APath: string): TBytes;
var
  S: TKRFileSource;
begin
  Result := nil;
  S := TKRFileSource.Create;
  try
    if (S.Open(APath) = kfsOk) and (S.SkipTo(S.Size) = kfsOk) then Result := S.Hash;
  finally
    S.Free;
  end;
end;

function SameFiles(const A, B: string): Boolean;
begin
  Result := FileExists(A) and FileExists(B) and KRConstantTimeEqual(HashOf(A), HashOf(B)) and
    (Length(HashOf(A)) = 32);
end;

procedure RemoveTree(const ADir: string);
var
  F: TKRFolder;
  I: Integer;
begin
  F := KRListFolder(ADir);
  for I := 0 to High(F.Entries) do
    if F.Entries[I].Kind = kfkFolder then RemoveTree(ADir + '/' + F.Entries[I].Name)
    else DeleteFile(ADir + '/' + F.Entries[I].Name);
  RemoveDir(ADir);
end;

function TProbe.HostGotChat: Boolean;
begin
  Result := Host.HostChat.LastSerial >= 1;
end;

function TProbe.ClientGotChat: Boolean;
var
  L: TKRChatLines;
  I: Integer;
begin
  Result := False;
  L := Client.Chat.Since(0);
  for I := 0 to High(L) do
    if not L[I].Mine then Exit(True);
end;

function TProbe.HasRemoteMonitors: Boolean;
begin
  Result := Assigned(Client.InputSender) and (Client.InputSender.Coordinates.Count = 2);
end;

function TProbe.HostHasSession: Boolean;
begin
  Result := Host.SessionCount > 0;
end;

function TProbe.HostSessionCountZero: Boolean;
begin
  Result := Host.SessionCount = 0;
end;

function TProbe.FramesAtLeast: Boolean;
begin
  Result := Client.GetStats.FramesCompleted >= MinFrames;
end;

function TProbe.RttMeasured: Boolean;
begin
  Result := Client.GetStats.RttMs >= 0;
end;

function HostSessionOf(AHost: TKRManager): TKRHostSession;
var
  S: TKRSession;
begin
  Result := nil;
  for S in AHost.Sessions do
    if S.IsHost and (S.State in [kssActive, kssPaused, kssConnected]) then
      Exit(TKRHostSession(S));
end;

function HasAction(PC: TFakeComputer; AKind: TKIInjectedActionKind; AButtonOrKey: LongWord;
  ADown: Boolean): Boolean;
var
  A: TKIInjectedAction;
begin
  Result := False;
  for A in PC.AllActions do
    if A.Kind = AKind then
      case AKind of
        kiaButton: if (Ord(A.Button) = Integer(AButtonOrKey)) and (A.Down = ADown) then Exit(True);
        kiaKey:    if (A.KeyCode = AButtonOrKey) and (A.Down = ADown) then Exit(True);
        kiaMove:   Exit(True);
      end;
end;

function HasMoveTo(PC: TFakeComputer; X, Y: Integer): Boolean;
var
  A: TKIInjectedAction;
begin
  Result := False;
  for A in PC.AllActions do
    if (A.Kind = kiaMove) and (A.X = X) and (A.Y = Y) then Exit(True);
end;

function WaitRegistered(AManager: TKRManager; AWanted: Boolean; ATimeoutMs: Integer): Boolean;
var
  T0: QWord;
begin
  T0 := GetTickCount64;
  repeat
    if AManager.Registered = AWanted then Exit(True);
    Sleep(100);
  until GetTickCount64 - T0 > QWord(ATimeoutMs);
  Result := False;
end;

function WaitPolicy(AHost: TKRManager; ASeq: QWord; ATimeoutMs: Integer): Boolean;
var
  T0: QWord;
begin
  T0 := GetTickCount64;
  repeat
    if AHost.Policy.Sequence >= ASeq then Exit(True);
    Sleep(50);
  until GetTickCount64 - T0 > QWord(ATimeoutMs);
  Result := False;
end;

procedure SecureChecks(PC: TFakeComputer; Host: TKRManager; Log: TLogSink; Pr: TProbe);
var
  OpV, OpF, OpE, OpR, Rogue, OpH, OpP: TKRManager;
  Rules: TKRPolicyRules;
  CS: TKRClientSession;
  OtherPriv, OtherPub, Raw: TBytes;
  Serial: QWord;
  Reason, VictimId: string;
  Ok: Boolean;
  Rdv3: TKorgRendezvousServer;
  RogueOpt: TKRManagerOptions;
  Cred: TKRCredentials;
begin
  Writeln('-- secure: operator with the Viewer role');
  OpV := NewClient('viewer', False, Log, OperatorCreds('viewer', krrViewer, Serial));
  try
    Check(OpV.StartAndWait(8000), 'viewer registers');
    PC.ApprovalAnswer := 1;
    PC.ApprovalPermissions := [krpViewScreen, krpControlMouse, krpControlKeyboard];
    CS := OpV.Connect(Host.NetworkId, ksmAttended, [krpViewScreen, krpControlMouse, krpControlKeyboard]);
    Pr.Client := CS;
    Ok := WaitFor(20000, @Pr.IsActive);
    Check(Ok, 'viewer session active');
    Check(CS.Granted = [krpViewScreen], 'the certificate limits it to viewing: ' +
      KRPermissionsToText(CS.Granted));
    CS.Close;
    WaitFor(5000, @Pr.IsClosed);
  finally
    OpV.Free;
  end;

  Writeln('-- secure: certificate of another authority');
  KREd25519NewKeyPair(OtherPriv, OtherPub);
  Cred := MakeCreds(kckOperator, 'intruder', krrAdministrator, KRNowUnix + 86400, OtherPriv, Serial);
  OpF := NewClient('intruder', False, Log, Cred);
  try
    Check(OpF.StartAndWait(8000), 'intruder registers (as any client can)');
    CS := OpF.Connect(Host.NetworkId, ksmUnattended, [krpViewScreen]);
    Pr.Client := CS;
    Ok := WaitFor(15000, @Pr.IsClosed);
    Check(Ok and (CS.CloseReason = kcrAuthenticationFailed), 'refused: ' + KRCloseReasonText(CS.CloseReason) +
      ' (' + CS.CloseDetail + ')');
  finally
    OpF.Free;
  end;

  Writeln('-- secure: expired certificate');
  Cred := MakeCreds(kckOperator, 'old', krrOperator, KRNowUnix - 7200, CaPriv, Serial);
  OpE := NewClient('old', False, Log, Cred);
  try
    Check(OpE.StartAndWait(8000), 'expired operator registers');
    CS := OpE.Connect(Host.NetworkId, ksmUnattended, [krpViewScreen]);
    Pr.Client := CS;
    Ok := WaitFor(15000, @Pr.IsClosed);
    Check(Ok and (CS.CloseReason = kcrCertificateExpired), 'refused: ' + KRCloseReasonText(CS.CloseReason));
  finally
    OpE.Free;
  end;

  Writeln('-- secure: revocation during the session');
  OpR := NewClient('leaver', False, Log, OperatorCreds('leaver', krrOperator, Serial));
  try
    Check(OpR.StartAndWait(8000), 'operator registers');
    CS := OpR.Connect(Host.NetworkId, ksmUnattended, [krpViewScreen, krpControlMouse]);
    Pr.Client := CS;
    Ok := WaitFor(20000, @Pr.IsActive);
    Check(Ok, 'session active before the revocation');
    Raw := KRSignRevocationList(1, KRNowUnix, KRNowUnix + 3600, [Serial], CaPriv);
    // the administration publishes it: the rendezvous announces it (N9)
    KRSaveBytes(PublishDir + 'revocation.krl', Raw);
    Ok := WaitFor(10000, @Pr.IsClosed);
    Check(Ok and (CS.CloseReason = kcrCertificateRevoked),
      'session ended by the published revocation: ' + KRCloseReasonText(CS.CloseReason));
    Check(Host.Revocation.Sequence = 1, 'the host received the list from the rendezvous');
    Sleep(2500); // the previous session is released
    CS := OpR.Connect(Host.NetworkId, ksmUnattended, [krpViewScreen]);
    Pr.Client := CS;
    Ok := WaitFor(15000, @Pr.IsClosed);
    Check(Ok and (CS.CloseReason = kcrCertificateRevoked), 'new attempt refused: ' +
      KRCloseReasonText(CS.CloseReason));
    Check(not Host.UpdateRevocationList(Raw, Reason), 'an old list cannot replace the current one');
  finally
    OpR.Free;
  end;

  Writeln('-- secure: company policy published by the administration');
  OpP := NewClient('op-pol', False, Log, OperatorCreds('op-pol', krrOperator, Serial));
  try
    Check(OpP.StartAndWait(8000), 'operator registers');
    SetLength(Rules, 1);
    Rules[0].Device := '*';
    Rules[0].Subject := 'role:operator';
    Rules[0].Permissions := [krpViewScreen, krpControlMouse, krpControlKeyboard];
    Rules[0].Flags := KR_RULE_ATTENDED;
    KRSaveBytes(PublishDir + 'policy.krp', KRSignPolicy(1, KRNowUnix, Rules, CaPriv));
    Ok := WaitPolicy(Host, 1, 8000);
    Check(Ok, 'the host received the policy');
    CS := OpP.Connect(Host.NetworkId, ksmUnattended, [krpViewScreen]);
    Pr.Client := CS;
    Ok := WaitFor(15000, @Pr.IsClosed);
    Check(Ok and (CS.CloseReason = kcrPolicyDenied), 'unattended refused by the policy: ' +
      KRCloseReasonText(CS.CloseReason) + ' (' + CS.CloseDetail + ')');
    Sleep(2500);
    PC.ApprovalAnswer := 1;
    PC.ApprovalPermissions := [krpViewScreen, krpControlMouse];
    CS := OpP.Connect(Host.NetworkId, ksmAttended, [krpViewScreen]);
    Pr.Client := CS;
    Ok := WaitFor(20000, @Pr.IsActive);
    Check(Ok, 'attended still allowed by the policy');
    CS.Close;
    WaitFor(5000, @Pr.IsClosed);
    Rules[0].Flags := KR_RULE_ATTENDED or KR_RULE_UNATTENDED;
    Rules[0].Permissions := [krpViewScreen];
    Sleep(1100); // a new file time for the publication watcher
    KRSaveBytes(PublishDir + 'policy.krp', KRSignPolicy(2, KRNowUnix, Rules, CaPriv));
    Ok := WaitPolicy(Host, 2, 8000);
    Check(Ok, 'the host received the new policy');
    Sleep(2500);
    CS := OpP.Connect(Host.NetworkId, ksmUnattended, [krpViewScreen, krpControlMouse]);
    Pr.Client := CS;
    Ok := WaitFor(20000, @Pr.IsActive);
    Check(Ok and (CS.Granted = [krpViewScreen]), 'unattended now allowed, limited to the policy: ' +
      KRPermissionsToText(CS.Granted));
    CS.Close;
    WaitFor(5000, @Pr.IsClosed);
  finally
    OpP.Free;
  end;
  Check(FileExists(StatusDir + 'online.json') and (Pos(Host.NetworkId,
    TEncoding.ASCII.GetString(KRLoadBytes(StatusDir + 'online.json'))) > 0),
    'online.json lists the certified computer');

  Writeln('-- secure: a device cannot register another device''s id');
  VictimId := Host.NetworkId;
  RogueOpt := KRDefaultManagerOptions;
  RogueOpt.Config := BaseConfig(False);
  RogueOpt.Identity.Id := 'rogue';
  RogueOpt.EnableHost := True;
  RogueOpt.EnableClient := False;
  RogueOpt.NativeCursor := False;
  RogueOpt.ScreenBackendFactory := @PC.NewScreen;
  RogueOpt.InjectBackendFactory := @PC.NewInjector;
  RogueOpt.Credentials := DeviceCreds('rogue');     // a genuine certificate, for ANOTHER id
  RogueOpt.TestRegistrationIdOverride := VictimId;
  Rogue := TKRManager.Create(RogueOpt);
  try
    Check(not Rogue.StartAndWait(6000), 'registration of ' + VictimId + ' refused by the rendezvous');
  finally
    Rogue.Free;
  end;

  Writeln('-- secure: compromised rendezvous redirects the operator');
  Rdv3 := TKorgRendezvousServer.Create(TCP_PORT + 20, UDP_PORT + 20);
  Rdv3.RelayHost := '127.0.0.1';
  Rdv3.RelayPort := RELAY_PORT;
  Rdv3.AllowUnverifiedClientIds := True;  // the attacker controls it
  Rdv3.Start;
  CurTcp := TCP_PORT + 20;
  CurUdp := UDP_PORT + 20;
  try
    RogueOpt.Config := BaseConfig(False);
    Rogue := TKRManager.Create(RogueOpt);
    OpH := NewClient('op-1', False, Log, OperatorCreds('op-1', krrOperator, Serial));
    try
      Check(Rogue.StartAndWait(8000) and (Rogue.NetworkId = VictimId),
        'the rogue computer holds ' + VictimId + ' on the compromised rendezvous');
      Check(OpH.StartAndWait(8000), 'operator registers on the compromised rendezvous');
      CS := OpH.Connect(VictimId, ksmUnattended, [krpViewScreen, krpControlMouse, krpControlKeyboard]);
      Pr.Client := CS;
      Ok := WaitFor(15000, @Pr.IsClosed);
      Check(Ok and (CS.CloseReason = kcrAuthenticationFailed) and (Pos('not ' + VictimId, CS.CloseDetail) > 0),
        'the operator detects the substitution: ' + CS.CloseDetail);
    finally
      OpH.Free;
      Rogue.Free;
    end;
  finally
    CurTcp := TCP_PORT;
    CurUdp := UDP_PORT;
    Rdv3.Stop;
    Rdv3.Free;
  end;
end;

procedure Main;
var
  Rendezvous: TKorgRendezvousServer;
  Relay: TKorgRelayServer;
  PC1, PC2: TFakeComputer;
  Host1, Host2, Op1, Op2, OpNoDev: TKRManager;
  AutoWait: Integer;
  Log: TLogSink;
  Pr, Pr2: TProbe;
  CS, CS2: TKRClientSession;
  HS: TKRHostSession;
  Ok: Boolean;
  St: TKRSessionStats;
  Lines: TStringArray;
  M, K: Boolean;
  I: Integer;
  Started: QWord;
  NoCred: TKRCredentials;
  Serial: QWord;
  SvcCfg: TKRRendezvousConfig;
  ChatL: TKRChatLines;
  OldId: string;
  T0, Stalls0: QWord;
  FileDir: string;
  FileOpt: LongWord;
  FileRows: TKRFileItems;
  Answer: TKRShortcutMsg;
begin
  for I := 1 to ParamCount do
  begin
    if ParamStr(I) = 'notcp' then
    begin
      ModeName := 'tcp-direct';
      NoUdp := True;
    end
    else if ParamStr(I) = 'relay' then
    begin
      ModeName := 'relay';
      NoUdp := True;
      NoTcp := True;
    end
    else if ParamStr(I) = 'secure' then
      SecureMode := True;
  end;
  NoCred := Default(TKRCredentials);
  if SecureMode then
  begin
    KREd25519NewKeyPair(CaPriv, CaPub);
    ModeName := ModeName + ', secure';
    Writeln('== KRIntegrationTest (', ModeName, ') - company certificates, encrypted sessions');
  end
  else
    Writeln('== KRIntegrationTest (', ModeName, ') - INSECURE development mode');
  Started := GetTickCount64;
  Log := TLogSink.Create;
  Log.Verbose := GetEnvironmentVariable('KR_VERBOSE') <> '';
  if SecureMode then
  begin
    // the real rendezvous service of phase 7: registration proofs, publications
    TmpDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'kr-it-' + IntToStr(GetProcessID) + PathDelim;
    PublishDir := TmpDir + 'publish' + PathDelim;
    StatusDir := TmpDir + 'status' + PathDelim;
    ForceDirectories(PublishDir);
    KRSavePublicKey(TmpDir + 'ca.pub', CaPub);
    SvcCfg := KRDefaultRendezvousConfig;
    SvcCfg.TcpPort := TCP_PORT;
    SvcCfg.UdpPort := UDP_PORT;
    SvcCfg.RelayHost := '127.0.0.1';
    SvcCfg.RelayPort := RELAY_PORT;
    SvcCfg.CaPublicKeyFile := TmpDir + 'ca.pub';
    SvcCfg.PublishDirectory := PublishDir;
    SvcCfg.StatusDirectory := StatusDir;
    SvcCfg.MaxLookupsPerMinute := 0;
    SecureSvc := TKRRendezvousService.Create(SvcCfg);
    Rendezvous := SecureSvc.Server;
  end
  else
    Rendezvous := TKorgRendezvousServer.Create(TCP_PORT, UDP_PORT);
  Relay := TKorgRelayServer.Create(RELAY_PORT);
  PC1 := TFakeComputer.Create('one');
  PC2 := TFakeComputer.Create('two');
  Pr := TProbe.Create;
  Pr2 := TProbe.Create;
  try
    if Assigned(SecureSvc) then
      SecureSvc.Start
    else
    begin
      Rendezvous.RelayHost := '127.0.0.1';
      Rendezvous.RelayPort := RELAY_PORT;
      Rendezvous.Start;
    end;
    Relay.Start;

    if SecureMode then
    begin
      Host1 := NewHost(PC1, False, Log, DeviceCreds('one'));
      Host2 := NewHost(PC2, False, Log, NoCred);  // no certificate, insecure mode NOT allowed
      Op1 := NewClient('op-1', False, Log, OperatorCreds('op-1', krrOperator, Serial));
      Op2 := NewClient('op-2', False, Log, OperatorCreds('op-2', krrOperator, Serial));
    end
    else
    begin
      Host1 := NewHost(PC1, True, Log, NoCred);
      Host2 := NewHost(PC2, False, Log, NoCred);  // insecure mode NOT allowed on this one
      Op1 := NewClient('op-1', True, Log, NoCred);
      Op2 := NewClient('op-2', True, Log, NoCred);
    end;
    OpNoDev := NewClient('op-3', False, Log, NoCred);
    try
      Writeln('-- start');
      Check(Host1.StartAndWait(8000), 'host 1 registers');
      Check(Host2.StartAndWait(8000), 'host 2 registers');
      Check(Op1.StartAndWait(8000), 'operator 1 registers');
      Check(Op2.StartAndWait(8000), 'operator 2 registers');
      Check(OpNoDev.StartAndWait(8000), 'operator 3 registers');

      Writeln('-- attended session: approval with reduced permissions');
      PC1.ApprovalAnswer := 1;
      PC1.ApprovalPermissions := [krpViewScreen, krpControlMouse]; // keyboard refused
      CS := Op1.Connect(Host1.NetworkId, ksmAttended, [krpViewScreen, krpControlMouse, krpControlKeyboard]);
      Pr.Client := CS;
      Pr.Computer := PC1;
      Pr.Host := Host1;
      Ok := WaitFor(20000, @Pr.IsActive);
      Check(Ok, 'session becomes Active (' + KRSessionStateName(CS.State) + ')');
      Check(PC1.ApprovalRequests = 1, 'the host asked the local user once');
      Check(CS.Granted = [krpViewScreen, krpControlMouse], 'granted = view + mouse: ' +
        KRPermissionsToText(CS.Granted));
      Check(CS.Peer.Id = Host1.NetworkId, 'client sees the host identity');
      if SecureMode then
      begin
        Check(CS.Peer.Verified, 'host identity verified by certificate');
        Check(KRIsValidDeviceId(Host1.NetworkId), 'host registered with its certified device id ' +
          Host1.NetworkId);
        Check(SecureSvc.Accepted >= 1, 'the rendezvous service verified the registration proof');
      end
      else
        Check(not CS.Peer.Verified, 'development identity reported as NOT verified');

      Writeln('-- screen');
      Check(WaitFor(15000, @Pr.ScreenMatches), 'both monitors reconstructed pixel by pixel');
      Check(Length(CS.Monitors) = 2, 'client knows the 2 monitors');
      PC1.Paint(1, TKSRect.Make(100, 100, 200, 50), KSRGB(255, 0, 0));
      PC1.Paint(0, TKSRect.Make(0, 0, 640, 10), KSRGB(0, 255, 0));
      Check(WaitFor(10000, @Pr.ScreenMatches), 'incremental update applied on both monitors');

      Writeln('-- large frame (more than the 2 MiB flow window)');
      HS := HostSessionOf(Host1);
      Stalls0 := 0;
      if Assigned(HS) then Stalls0 := HS.GetStats.FlowStalls;
      T0 := GetTickCount64;
      PC1.PaintNoise(0);
      PC1.PaintNoise(1);
      Ok := WaitFor(15000, @Pr.ScreenMatches);
      T0 := GetTickCount64 - T0;
      Check(Ok, Format('incompressible ~3 MB update reconstructed (%d ms)', [T0]));
      Sleep(1200); // host statistics are refreshed once a second
      Check(Assigned(HS) and (HS.GetStats.FlowStalls = Stalls0),
        'no flow-control stall (the pump never waits for an ack inside a frame)');
      Check(T0 < 2500, Format('large update delivered without waiting for the ack timeout (%d ms)', [T0]));

      Writeln('-- chat (0.12.0)');
      Check(CS.ChatAvailable, 'the host offers the chat');
      Check(CS.SendChatText('ciao, '#$C3#$A8' tutto a posto?'), 'operator sends a chat line');
      Check(WaitFor(5000, @Pr.HostGotChat), 'the host received the line');
      ChatL := Host1.HostChat.Since(0);
      Check((Length(ChatL) = 1) and (ChatL[0].Text = 'ciao, '#$C3#$A8' tutto a posto?') and not ChatL[0].Mine,
        'text intact on the host');
      if Length(ChatL) = 1 then
        Check(ChatL[0].From <> '', 'host shows the sender: ' + ChatL[0].From);
      Check(Host1.HostSendChat('Utente', 'tutto bene, grazie'), 'the assisted person answers');
      Check(WaitFor(5000, @Pr.ClientGotChat), 'the operator received the answer');
      ChatL := CS.Chat.Since(0);
      Check((Length(ChatL) = 2) and (ChatL[1].From = 'Utente') and (ChatL[1].Text = 'tutto bene, grazie'),
        'answer intact on the operator side');

      Writeln('-- screen reduced by the server (0.12.0)');
      Pr.ExpectScale := 100;
      Check(Pr.ScaleIs, 'full resolution by default');
      Rendezvous.Announce(KR_TOPIC_SETTINGS, TEncoding.UTF8.GetBytes(KR_SETTING_SCREEN_SCALE + '=50'#10));
      Pr.ExpectScale := 50;
      Check(WaitFor(5000, @Pr.ScaleIs), 'the client learns the scale (50 %)');
      Check(Host1.ScreenScale = 50, 'the host applies the scale of the server');
      PC1.Paint(0, TKSRect.Make(0, 0, 300, 40), KSRGB(0, 0, 255));
      Check(WaitFor(10000, @Pr.ReducedLayout), 'the receiver has the monitors at half size');
      Rendezvous.Announce(KR_TOPIC_SETTINGS, TEncoding.UTF8.GetBytes(KR_SETTING_SCREEN_SCALE + '=100'#10));
      Pr.ExpectScale := 100;
      Check(WaitFor(5000, @Pr.ScaleIs), 'back to full resolution');
      PC1.Paint(0, TKSRect.Make(0, 0, 300, 40), KSRGB(255, 255, 0));
      Check(WaitFor(15000, @Pr.ScreenMatches), 'pixel-exact screen again at 100 %');

      Writeln('-- input');
      Check(WaitFor(5000, @Pr.HasRemoteMonitors), 'sender received the remote monitor layout');
      CS.SetInputEnabled(True, True);
      Sleep(300);
      HS := HostSessionOf(Host1);
      Check(Assigned(HS) and HS.HasControl, 'host session holds the control slot');
      PC1.ClearActions;
      CS.InputSender.MouseMoveTo(-600, 20);       // on the left monitor (negative x)
      CS.InputSender.MouseButton(kmbLeft, True);
      CS.InputSender.KeyDown(KIK_A, Ord('a'));    // keyboard NOT granted
      CS.InputSender.Flush;
      Sleep(800);
      Check(HasMoveTo(PC1, -600, 20), 'mouse move reproduced at (-600,20)');
      Check(HasAction(PC1, kiaButton, Ord(kmbLeft), True), 'left button pressed on the host');
      Check(not HasAction(PC1, kiaKey, KIK_A, True), 'key refused: keyboard not granted');

      Writeln('-- revocation releases everything (RELEASE_ALL)');
      HS.SetPermissions([krpViewScreen], kcrAdminRevoked);
      Sleep(800);
      Check(HasAction(PC1, kiaButton, Ord(kmbLeft), False), 'left button released by the revocation');
      Check(CS.Granted = [krpViewScreen], 'client notified: ' + KRPermissionsToText(CS.Granted));
      CS.InputEnabled(M, K);
      Check(not M and not K, 'client input disabled after revocation');
      PC1.ClearActions;
      CS.InputSender.MouseMoveTo(10, 10);
      CS.InputSender.Flush;
      Sleep(500);
      Check(not HasMoveTo(PC1, 10, 10), 'mouse refused after revocation');

      Writeln('-- statistics');
      Check(WaitFor(5000, @Pr.RttMeasured), 'RTT measured: ' + IntToStr(CS.GetStats.RttMs) + ' ms');
      St := CS.GetStats;
      Check(St.FramesCompleted >= 2, Format('frames completed: %d', [St.FramesCompleted]));
      Check(St.BytesIn > 0, Format('bytes received: %d', [St.BytesIn]));
      Check(St.Transport <> ktkUnknown, 'transport: ' + KRTransportKindName(St.Transport));
      if SecureMode then Check(St.Secure, 'session encrypted (record layer suite 1)')
      else Check(not St.Secure, 'session reported as NOT encrypted');

      Writeln('-- close by the operator');
      CS.Close(kcrLocalClose, 'done', True);
      Check(WaitFor(5000, @Pr.IsClosed), 'client session closed');
      Check(WaitFor(5000, @Pr.HostSessionCountZero), 'host session closed too (no reconnection)');
      Check(CS.CloseReason = kcrLocalClose, 'close reason: ' + KRCloseReasonText(CS.CloseReason));

      FileDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'kr-it-files-' + IntToStr(GetProcessID) + '/';
      ForceDirectories(FileDir + 'qui');
      ForceDirectories(FileDir + 'la');
      WriteTestFile(FileDir + 'qui/grande.bin', 80000000);

      Writeln('-- unattended session, held key, network loss, reconnection');
      CS := Op1.Connect(Host1.NetworkId, ksmUnattended, [krpViewScreen, krpControlMouse, krpControlKeyboard,
        krpFileTransfer]);
      Pr.Client := CS;
      Check(WaitFor(20000, @Pr.IsActive), 'unattended session Active without approval');
      Check(PC1.ApprovalRequests = 1, 'no approval asked for unattended access');
      Check(WaitFor(15000, @Pr.ScreenMatches), 'screen synchronized');
      Check(WaitFor(5000, @Pr.HasRemoteMonitors), 'monitor layout received');
      CS.SetInputEnabled(True, True);
      Sleep(300);
      PC1.ClearActions;
      CS.InputSender.KeyDown(KIK_A, Ord('a'));
      CS.InputSender.Flush;
      Sleep(600);
      Check(HasAction(PC1, kiaKey, KIK_A, True), 'key A held down on the host');
      Pr.MinFrames := CS.GetStats.FramesCompleted;
      HS := HostSessionOf(Host1);
      Check(Assigned(HS), 'host session found');
      // a copy in progress when the network drops
      FileOpt := CS.Files.Upload(FileDir + 'qui/grande.bin', FileDir + 'la', kfcKeepBoth);
      Check((FileOpt > 0) and WaitFor(10000, @Pr.CopyMoving), 'copy in progress');
      if Assigned(HS) then HS.SimulateNetworkLoss;
      Sleep(500);
      Check(HasAction(PC1, kiaKey, KIK_A, False), 'key A released on the host when the network dropped');
      Check(WaitFor(20000, @Pr.IsActive) and (CS.ReconnectCount = 1),
        Format('client reconnected automatically (reconnections: %d)', [CS.ReconnectCount]));
      Check(WaitFor(15000, @Pr.ScreenMatches), 'screen resynchronized after the reconnection');
      PC1.Paint(1, TKSRect.Make(0, 500, 800, 100), KSRGB(0, 0, 255));
      Check(WaitFor(10000, @Pr.ScreenMatches), 'updates flow after the reconnection');
      Check(Host1.Audit.CountEvent(kaeReconnected) >= 1, 'host audit: reconnected');
      Check(WaitFor(120000, @Pr.FilesIdle) and SameFiles(FileDir + 'qui/grande.bin', FileDir + 'la/grande.bin'),
        'the interrupted copy continued and is identical');

      Writeln('-- files in both directions (0.13.0)');
      Check(CS.FilesAvailable, 'the operator may copy files');
      Pr.WantSerial := CS.Files.RemoteSerial + 1;
      CS.Files.RequestFolder(FileDir + 'la');
      Check(WaitFor(5000, @Pr.RemoteFolderRead) and (Length(CS.Files.RemoteFolder.Entries) = 1),
        'folder of the remote computer read');
      WriteTestFile(FileDir + 'la/registro.log', 2500000);
      ForceDirectories(FileDir + 'la/cartella/sotto');
      WriteTestFile(FileDir + 'la/cartella/sotto/x', 30000);
      CS.Files.Download(FileDir + 'la/registro.log', False, FileDir + 'qui', kfcKeepBoth);
      CS.Files.Download(FileDir + 'la/cartella', True, FileDir + 'qui', kfcKeepBoth);
      PC1.Paint(1, TKSRect.Make(0, 100, 800, 100), KSRGB(10, 90, 255));
      Check(WaitFor(60000, @Pr.FilesIdle) and SameFiles(FileDir + 'la/registro.log', FileDir + 'qui/registro.log') and
        SameFiles(FileDir + 'la/cartella/sotto/x', FileDir + 'qui/cartella/sotto/x'), 'file and folder received');
      Check(WaitFor(10000, @Pr.ScreenMatches), 'the screen goes on during the copies');
      Check((Host1.Audit.CountEvent(kaeFileReceived) = 1) and (Host1.Audit.CountEvent(kaeFileSent) = 2),
        'host audit: files received and sent');
      HS := HostSessionOf(Host1);
      Check(Assigned(HS) and (HS.FileActivity.FilesSent = 2), 'the assisted person sees what was copied');

      Writeln('-- key combinations (0.13.0)');
      Check(CS.ShortcutsAvailable.Enabled = KR_ALL_SHORTCUTS, 'all enabled by default');
      PC1.ClearActions;
      Pr.WantSerial := CS.ShortcutOutcome(Answer) + 1;
      Check(CS.SendShortcut(kscCtrlShiftEsc) and WaitFor(5000, @Pr.ShortcutAnswered), 'Ctrl+Shift+Esc answered');
      CS.ShortcutOutcome(Answer);
      Check((Answer.Shortcut = kscCtrlShiftEsc) and (Answer.Outcome = ksrSent), 'outcome: sent');
      Check(HasAction(PC1, kiaKey, KIK_CONTROLLEFT, True) and HasAction(PC1, kiaKey, KIK_SHIFTLEFT, True) and
        HasAction(PC1, kiaKey, KIK_ESCAPE, True) and HasAction(PC1, kiaKey, KIK_ESCAPE, False) and
        HasAction(PC1, kiaKey, KIK_CONTROLLEFT, False), 'pressed and released on the remote computer');
      Rendezvous.Announce(KR_TOPIC_SETTINGS, TEncoding.UTF8.GetBytes(KR_SETTING_SHORTCUTS + '=win-d'#10));
      Check(WaitFor(5000, @Pr.OneShortcut), 'the server leaves only Win+D');
      Check(not Host1.ServerAutostart, 'start at logon: the user decides unless the server says otherwise');
      Rendezvous.Announce(KR_TOPIC_SETTINGS, TEncoding.UTF8.GetBytes(
        KR_SETTING_SHORTCUTS + '=win-d'#10 + KR_SETTING_AUTOSTART + '=1'#10));
      for AutoWait := 1 to 50 do
        if Host1.ServerAutostart then Break else Sleep(100);
      Check(Host1.ServerAutostart, 'start at logon wanted by the server');
      Check(not CS.SendShortcut(kscCtrlAltDel), 'a disabled combination is not sent');
      PC1.ClearActions;
      CS.InputSender.SendShortcut([KIK_ALTLEFT], KIK_F4);
      CS.InputSender.Flush;
      Sleep(400);
      Check(not HasAction(PC1, kiaKey, KIK_F4, True), 'nor does it pass when typed');
      Rendezvous.Announce(KR_TOPIC_SETTINGS, TEncoding.UTF8.GetBytes(KR_SETTING_SCREEN_SCALE + '=100'#10));
      Sleep(300);
      Check(not Host1.ServerAutostart, 'setting withdrawn: the user decides again');

      Writeln('-- files refused when the permission is withdrawn');
      if Assigned(HS) then HS.SetPermissions([krpViewScreen, krpControlMouse, krpControlKeyboard]);
      Sleep(500);
      Check(not CS.FilesAvailable, 'files no longer available to the operator');
      CS.Files.Upload(FileDir + 'qui/registro.log', FileDir + 'la', kfcOverwrite);
      Check(WaitFor(5000, @Pr.FilesIdle), 'the copy does not stay waiting');
      FileRows := CS.Files.Items;
      Check(FileRows[High(FileRows)].State = kfiFailed, 'the copy is refused');

      Writeln('-- multiple sessions: one controller at a time');
      Pr2.Computer := PC1;
      Pr2.Host := Host1;
      CS2 := Op2.Connect(Host1.NetworkId, ksmUnattended, [krpViewScreen, krpControlMouse]);
      Pr2.Client := CS2;
      Check(WaitFor(20000, @Pr2.IsActive), 'second operator connected at the same time');
      Check(WaitFor(15000, @Pr2.ScreenMatches), 'second operator sees the screen');
      CS2.SetInputEnabled(True, False);
      Sleep(600);
      Check(not (krpControlMouse in CS2.Granted), 'second operator refused control (busy): ' +
        KRPermissionsToText(CS2.Granted));
      Check(Assigned(Host1.ControllingSession) and (Host1.ControllingSession.PeerNetId = Op1.NetworkId),
        'control stays with the first operator');
      CS2.Close;
      CS.Close;
      Check(WaitFor(5000, @Pr.IsClosed) and WaitFor(5000, @Pr2.IsClosed), 'both sessions closed');

      Writeln('-- rendezvous stopped and restarted (server maintenance)');
      CS := Op1.Connect(Host1.NetworkId, ksmUnattended, [krpViewScreen]);
      Pr.Client := CS;
      Check(WaitFor(20000, @Pr.IsActive) and WaitFor(15000, @Pr.ScreenMatches), 'session open');
      OldId := Host1.NetworkId;
      Rendezvous.Stop;
      Check(WaitRegistered(Host1, False, 15000), 'the host noticed the rendezvous went away');
      PC1.Paint(1, TKSRect.Make(100, 100, 300, 200), KSRGB(0, 200, 0));
      Check(WaitFor(10000, @Pr.ScreenMatches) and (CS.State = kssActive),
        'the open session keeps working without the rendezvous');
      CS.Close;
      Check(WaitFor(5000, @Pr.IsClosed), 'session closed');
      Rendezvous.Start;
      Check(WaitRegistered(Host1, True, 45000) and WaitRegistered(Op1, True, 45000) and
        WaitRegistered(Host2, True, 45000) and WaitRegistered(Op2, True, 45000) and
        WaitRegistered(OpNoDev, True, 45000), 'every computer and operator registered again after the restart');
      if SecureMode then
        Check(Host1.NetworkId = OldId, 'the certified id is the same after the restart: ' + Host1.NetworkId);
      CS := Op1.Connect(Host1.NetworkId, ksmUnattended, [krpViewScreen]);
      Pr.Client := CS;
      Check(WaitFor(20000, @Pr.IsActive) and WaitFor(15000, @Pr.ScreenMatches),
        'new session after the restart');
      CS.Close;
      Check(WaitFor(5000, @Pr.IsClosed), 'session closed');

      Writeln('-- rejected by the local user');
      PC1.ApprovalAnswer := 2;
      CS := Op1.Connect(Host1.NetworkId, ksmAttended, [krpViewScreen]);
      Pr.Client := CS;
      Check(WaitFor(15000, @Pr.IsClosed), 'session closed');
      Check(CS.CloseReason = kcrUserRejected, 'reason: ' + KRCloseReasonText(CS.CloseReason));

      Writeln('-- insecure development mode refused');
      CS := Op1.Connect(Host2.NetworkId, ksmUnattended, [krpViewScreen]);
      Pr.Client := CS;
      Check(WaitFor(15000, @Pr.IsClosed), 'host with insecure mode disabled: session refused');
      Check(CS.CloseReason = kcrSecurityError, 'reason: ' + KRCloseReasonText(CS.CloseReason) +
        ' (' + CS.CloseDetail + ')');
      CS := OpNoDev.Connect(Host1.NetworkId, ksmUnattended, [krpViewScreen]);
      Pr.Client := CS;
      Check(WaitFor(15000, @Pr.IsClosed), 'client with insecure mode disabled: session refused');
      Check(CS.CloseReason = kcrSecurityError, 'reason: ' + KRCloseReasonText(CS.CloseReason) +
        ' (' + CS.CloseDetail + ')');

      Writeln('-- audit');
      Check(Host1.Audit.CountEvent(kaeApprovalRequested) >= 2, 'approval requests audited');
      Check(Host1.Audit.CountEvent(kaeApproved) >= 1, 'approval audited');
      Check(Host1.Audit.CountEvent(kaeRejected) >= 1, 'rejection audited');
      if SecureMode then
        Check(Host1.Audit.CountEvent(kaeInsecureMode) = 0, 'no insecure-mode event')
      else
        Check(Host1.Audit.CountEvent(kaeInsecureMode) >= 1, 'insecure mode audited');
      Check(Host1.Audit.CountEvent(kaePermissionsChanged) >= 1, 'permission change audited');
      Check(Host1.Audit.CountEvent(kaeSessionClosed) >= 3, 'session ends audited');
      Lines := Host1.Audit.RecentLines(1000);
      Ok := True;
      for I := 0 to High(Lines) do
        if (Pos('"a"', Lines[I]) > 0) or (Pos('KIK', Lines[I]) > 0) then Ok := False;
      Check(Ok, 'no typed content in the audit');

      if SecureMode then
        SecureChecks(PC1, Host1, Log, Pr);
    finally
      Writeln('-- shutdown');
      if Pos('kr-it-files-', FileDir) > 0 then RemoveTree(ExcludeTrailingPathDelimiter(FileDir));
      OpNoDev.Free;
      Op2.Free;
      Op1.Free;
      Host2.Free;
      Host1.Free;
    end;
  finally
    Pr2.Free;
    Pr.Free;
    PC2.Free;
    PC1.Free;
    Relay.Stop;
    Relay.Free;
    if Assigned(SecureSvc) then
      FreeAndNil(SecureSvc)   // stops and frees its server
    else
    begin
      Rendezvous.Stop;
      Rendezvous.Free;
    end;
    Log.Free;
  end;
  Writeln('===================================================================');
  Writeln(Format('mode %s: passed %d, failed %d (%.1f s)', [ModeName, PassCount, FailCount,
    (GetTickCount64 - Started) / 1000]));
end;

begin
  // the whole test runs in Main so that every managed local is finalized
  // before the process ends (heaptrc then reports only real leaks)
  Main;
  if FailCount = 0 then
  begin
    Writeln('ALL CHECKS PASSED');
    Halt(0);
  end;
  Writeln('SOME CHECKS FAILED');
  Halt(1);
end.
