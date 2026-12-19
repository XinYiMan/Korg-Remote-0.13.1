{ KorgRemoteManager - TKRManager: the application engine
  (docs/ARCHITECTURE.md §4.3, §8, §11).

  * owns the TKorgClient of KorgNetworkLibrary (registration, NAT
    traversal, transport fallback);
  * routes every new network session: to the client session that asked
    for it, otherwise (host role) to a new host session;
  * local authorization policy (phase 4; phase 6/7 add the signed policy of
    the company CA), approval requests, resume tokens, the "one controlling
    session" rule;
  * supervisor thread: registration retries, freeing finished sessions and
    retired links after a grace period, expiry of resume tokens.

  Events are called from library / session / supervisor threads: an LCL
  application must hand them to the main thread (TThread.Queue). A session
  pointer stays valid until OnSessionRemoved returns. }
unit KRManager;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, Generics.Collections,
  Korg.Network.Types, Korg.Network.Session, Korg.Network.Client,
  KorgScreenCapture, KorgScreenPlatform, KorgInputManager, KorgInputPlatform,
  KRTypes, KRConfig, KRLink, KRAudit, KRHandshake, KRSession, KRCursor,
  KRCrypto, KRCertificates, KRKeyStore, KRSecureHandshake, KRPolicy, KRProtocol,
  KRFileStore;

type
  TKRManager = class;

  TKRManagerNotify = procedure(Sender: TKRManager) of object;
  TKRSessionNotify = procedure(Sender: TKRManager; ASession: TKRSession) of object;
  TKRSessionStateNotify = procedure(Sender: TKRManager; ASession: TKRSession;
    AOld, ANew: TKRSessionState) of object;
  TKRApprovalNotify = procedure(Sender: TKRManager; ASession: TKRHostSession) of object;
  TKRClientNotify = procedure(Sender: TKRManager; ASession: TKRClientSession) of object;
  TKRLogNotify = procedure(Sender: TKRManager; const AMessage: string) of object;

  TKRManagerOptions = record
    Config: TKRConfig;
    Identity: TKRIdentity;         // this device (host) or operator (client)
    EnableHost: Boolean;
    EnableClient: Boolean;
    { Register with Identity.Id as stable network id (requires the server
      to authorize it, KorgNetworkLibrary N1). False = random id. }
    RequestStableId: Boolean;
    { nil = best native backend of the system }
    ScreenBackendFactory: TKRScreenBackendFactory;
    InjectBackendFactory: TKRInjectBackendFactory;
    { read the real pointer shape of this computer (X11 XFixes); False in
      tests that use fake backends }
    NativeCursor: Boolean;
    { True (LCL applications): a finished session is freed only after the
      application calls ReleaseSession, so pointers handed to the main
      thread through TThread.Queue stay valid. False: freed automatically
      SESSION_FREE_GRACE_MS after it closed. }
    ManualRelease: Boolean;
    { Company credentials (phase 6). Valid credentials: the secure handshake
      is used, the identity comes from the certificate, and a host registers
      with its certificate's device id (stable), proving it to the server. }
    Credentials: TKRCredentials;
    { optional initial revocation list (raw, signed by the CA) }
    RevocationList: TBytes;
    { TEST ONLY: register with this id instead of the certificate's. A real
      rendezvous refuses it (the proof does not match); used to simulate a
      compromised rendezvous in the integration tests. }
    TestRegistrationIdOverride: string;
    { optional initial access policy (raw, signed by the CA) }
    PolicyDocument: TBytes;
    { Directory where the last valid revocation list / policy received from
      the rendezvous are kept (revocation.krl, policy.krp), and reloaded at
      start: a restart never goes back to an older document. '' = none. }
    SecurityCacheDir: string;
    { network test switches (forced fallback) }
    DisableUdp, DisableTcpDirect: Boolean;
  end;

  { Access password of attended sessions (TeamViewer-like): the assisted
    computer shows a random password, or the user sets a personal one; the
    operator must type it, then the user still approves the request.
    Argon2id verifier: the plain password is not kept by the manager. }
  TKRPasswordVerifier = record
    Salt, Hash: TBytes;            // empty Hash: no password required
    Iterations, MemoryKB: LongWord;
  end;

  TKRPasswordFailures = record
    Count: Integer;
    LockedUntil: QWord;
  end;

  TKRResumeEntry = record
    OperatorId: string;
    Granted: TKRPermissions;
    Mode: TKRSessionMode;
    Expiry: QWord;                 // 0 = the session is still alive
  end;

  TKRRetired = record
    Link: TKRLink;
    Since: QWord;
  end;

  TKRSupervisor = class(TThread)
  private
    FOwner: TKRManager;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKRManager);
  end;

  TKRManager = class(TKRSessionOwner)
  private
    FOptions: TKRManagerOptions;
    FLock: TCriticalSection;
    FNet: TKorgClient;
    FAudit: TKRAuditLog;
    FSessions: specialize TList<TKRSession>;
    FFinished: specialize TList<TKRSession>;
    FFinishedAt: specialize TList<QWord>;   // 0 = waiting for ReleaseSession
    FPendingConnect: specialize TDictionary<string, TKRClientSession>;
    FConnectQueue: TStringList;          // peer ids to dial (supervisor thread)
    FResume: specialize TDictionary<string, TKRResumeEntry>;
    FRetired: specialize TList<TKRRetired>;
    FController: TKRHostSession;         // session holding the control slot (one at a time)
    FControllers: Integer;
    FSupervisor: TKRSupervisor;
    FStarted, FStopping: Boolean;
    FRegistered: Boolean;
    FLastRegisterAttempt: QWord;
    FRegisterBackoffMs: QWord;
    FRegisterEvent: TEvent;
    FDeferredLogged: Boolean;
    FRevocation: TKRRevocationList;
    FPolicy: TKRPolicy;
    FSecure: Boolean;
    FAccessVerifier: TKRPasswordVerifier;
    FPwdFailures: specialize TDictionary<string, TKRPasswordFailures>;
    { 0.12.0 }
    FScreenScale: Integer;               // % from the server ('kr.settings'), under FLock
    FShortcuts: TKRShortcuts;            // enabled by the server, under FLock
    FServerAutostart: Boolean;           // 0.13.1: start at logon wanted by the server, under FLock
    FHostChat: TKRChatLog;               // chat of the sessions received by this computer
    { events }
    FOnSessionAdded: TKRSessionNotify;
    FOnSessionRemoved: TKRSessionNotify;
    FOnSessionFinished: TKRSessionNotify;
    FOnSessionState: TKRSessionStateNotify;
    FOnApprovalRequest: TKRApprovalNotify;
    FOnFrame: TKRClientNotify;
    FOnMonitorsChanged: TKRClientNotify;
    FOnRegistrationChanged: TKRManagerNotify;
    FOnLog: TKRLogNotify;

    procedure NetAnnouncement(Sender: TObject; const ATopic: string; const AData: TBytes);
    procedure ApplyServerSettings(const AData: TBytes);
    procedure CacheDocument(const AName: string; const AData: TBytes);
    procedure LoadCachedDocuments;
    procedure NetConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
    procedure NetError(Sender: TObject; const AMessage: string);
    procedure NetLog(Sender: TObject; const MessageText: string);
    procedure NetBuildAuth(Sender: TObject; const ARequestedClientId: string; var AAuthData: TBytes);
    procedure SupervisorStep;
    procedure TryRegister;
    procedure DoLog(const AMessage: string);
    function ActiveHostSessions(AExcept: TKRSession): Integer;
    function CheckAccessPassword(const AOperatorId, APassword: string;
      var ADecision: TKRAuthDecision): Boolean;
  public
    constructor Create(const AOptions: TKRManagerOptions);
    destructor Destroy; override;
    { Starts the engine; registration runs in the background. }
    procedure Start;
    { Start + waits up to ATimeoutMs for the first registration. }
    function StartAndWait(ATimeoutMs: Cardinal): Boolean;
    { Closes every session (Disconnect sent), stops the network. }
    procedure Stop;

    { Client role: opens a session to ADeviceId. Raises when the client role
      is disabled or a session to that computer is already open. }
    function Connect(const ADeviceId: string; AMode: TKRSessionMode;
      APermissions: TKRPermissions; const AAccessPassword: string = ''): TKRClientSession;
    { Host: password required for attended sessions (any thread). An empty
      verifier (KRNoPassword) requires none. Resets the failure counters. }
    procedure SetAccessPassword(const AVerifier: TKRPasswordVerifier);
    { Snapshot of the open sessions (pointers valid until OnSessionRemoved). }
    function Sessions: specialize TArray<TKRSession>;
    function SessionCount: Integer;
    function NetworkId: string;
    function Registered: Boolean;
    function ControllingSession: TKRHostSession;
    { Replaces the revocation list (newer, signed by the CA). Sessions of a
      revoked certificate end within ~2 s. }
    function UpdateRevocationList(const ARaw: TBytes; out AReason: string): Boolean;
    { True when the manager has company credentials (secure sessions). }
    { Replaces the access policy (newer, signed by the CA). }
    function UpdatePolicy(const ARaw: TBytes; out AReason: string): Boolean;
    property Secure: Boolean read FSecure;
    { 0.12.0, host: chat with the operators connected to this computer.
      HostSendChat sends a line written here to every connected session. }
    property HostChat: TKRChatLog read FHostChat;
    function HostSendChat(const AFrom, AText: string): Boolean;
    { 0.12.0: reduction of the image decided by the server (10..100 %) }
    function ScreenScale: Integer;
    property Revocation: TKRRevocationList read FRevocation;
    property Policy: TKRPolicy read FPolicy;
    { ManualRelease mode: the application no longer uses ASession (after
      OnSessionFinished). Any thread; the session is freed by the supervisor. }
    procedure ReleaseSession(ASession: TKRSession);

    { TKRSessionOwner }
    function OwnerConfig: TKRConfig; override;
    function OwnerIdentity: TKRIdentity; override;
    function OwnerAudit: TKRAuditLog; override;
    procedure OwnerLog(ASession: TKRSession; const AMessage: string); override;
    procedure OwnerStateChanged(ASession: TKRSession; AOld, ANew: TKRSessionState); override;
    procedure OwnerSessionFinished(ASession: TKRSession); override;
    procedure OwnerRetireLink(ALink: TKRLink); override;
    function OwnerCreateHandshake(ASession: TKRSession; ARole: TKRHandshakeRole): TKRHandshake; override;
    function OwnerRevocation: TKRRevocationList; override;
    function OwnerAuthorize(ASession: TKRHostSession; const APeer: TKRIdentity; AMode: TKRSessionMode;
      ARequested: TKRPermissions; const AResumeToken: TBytes;
      const AAccessPassword: string): TKRAuthDecision; override;
    procedure OwnerApprovalRequest(ASession: TKRHostSession); override;
    procedure OwnerStoreResume(ASession: TKRHostSession; const AToken: TBytes); override;
    procedure OwnerSessionLinkLost(ASession: TKRHostSession; const AToken: TBytes); override;
    function OwnerTryAcquireControl(ASession: TKRHostSession): Boolean; override;
    procedure OwnerReleaseControl(ASession: TKRHostSession); override;
    function OwnerCreateScreenBackend: TKSCaptureBackend; override;
    function OwnerCreateInjectBackend: TKIInjectBackend; override;
    function OwnerCreateCursorSource: TKRCursorSource; override;
    procedure OwnerRequestConnect(ASession: TKRClientSession); override;
    procedure OwnerCancelConnect(ASession: TKRClientSession); override;
    procedure OwnerFrame(ASession: TKRClientSession); override;
    procedure OwnerMonitorsChanged(ASession: TKRClientSession); override;
    function OwnerScreenScale: Integer; override;
    function OwnerShortcuts: TKRShortcuts; override;
    procedure OwnerChat(ASession: TKRHostSession; const AFrom, AText: string); override;

    { 0.13.1: the server wants Korg Remote to start at every logon (any
      thread). False until the server has said it. }
    function ServerAutostart: Boolean;

    property Options: TKRManagerOptions read FOptions;
    property Audit: TKRAuditLog read FAudit;
    property OnSessionAdded: TKRSessionNotify read FOnSessionAdded write FOnSessionAdded;
    property OnSessionRemoved: TKRSessionNotify read FOnSessionRemoved write FOnSessionRemoved;
    { The session reached Closed (control thread of the session). }
    property OnSessionFinished: TKRSessionNotify read FOnSessionFinished write FOnSessionFinished;
    property OnSessionState: TKRSessionStateNotify read FOnSessionState write FOnSessionState;
    { Host, attended mode: the local user must call ASession.Approve or
      ASession.Reject (any thread) before ApprovalTimeoutSec. Without a
      handler every attended request is rejected. }
    property OnApprovalRequest: TKRApprovalNotify read FOnApprovalRequest write FOnApprovalRequest;
    property OnFrame: TKRClientNotify read FOnFrame write FOnFrame;
    property OnMonitorsChanged: TKRClientNotify read FOnMonitorsChanged write FOnMonitorsChanged;
    property OnRegistrationChanged: TKRManagerNotify read FOnRegistrationChanged write FOnRegistrationChanged;
    property OnLog: TKRLogNotify read FOnLog write FOnLog;
  end;

function KRDefaultManagerOptions: TKRManagerOptions;

const
  { wrong passwords of one operator before a pause }
  KR_PASSWORD_MAX_FAILURES = 5;
  KR_PASSWORD_LOCK_MS = 60000;
  KR_PASSWORD_ALPHABET = 'abcdefghjkmnpqrstuvwxyz23456789'; // no 0/o, 1/l/i
  KR_PASSWORD_ITERATIONS = 2;
  KR_PASSWORD_MEMORY_KB = 8192;

function KRNoPassword: TKRPasswordVerifier;
{ Verifier of APassword (Argon2id, random salt). }
function KRMakePasswordVerifier(const APassword: string): TKRPasswordVerifier;
function KRCheckPassword(const AVerifier: TKRPasswordVerifier; const APassword: string): Boolean;
{ 'argon2id$<iterations>$<memoryKB>$<salt hex>$<hash hex>' (host.ini) }
function KRPasswordVerifierToText(const AVerifier: TKRPasswordVerifier): string;
function KRPasswordVerifierFromText(const S: string; out AVerifier: TKRPasswordVerifier): Boolean;
{ Random password to show on the screen (ALength characters, ~5 bits each). }
function KRRandomAccessPassword(ALength: Integer = 8): string;

implementation

const
  SESSION_FREE_GRACE_MS = 2000;
  LINK_FREE_GRACE_MS = 30000;
  REGISTER_TIMEOUT_MS = 5000;
  REGISTER_BACKOFF_MAX_MS = 30000;

function KRUIModeName(M: TKRSessionMode): string;
begin
  if M = ksmUnattended then Result := 'unattended' else Result := 'attended';
end;

function KRDefaultManagerOptions: TKRManagerOptions;
begin
  Result := Default(TKRManagerOptions);
  Result.Config := KRDefaultConfig;
  Result.EnableHost := False;
  Result.EnableClient := True;
  Result.NativeCursor := True;
end;

function TokenKey(const AToken: TBytes): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AToken) do
    Result := Result + IntToHex(AToken[I], 2);
end;

{ TKRSupervisor }

constructor TKRSupervisor.Create(AOwner: TKRManager);
begin
  FOwner := AOwner;
  inherited Create(False);
end;

procedure TKRSupervisor.Execute;
begin
  while not Terminated do
  begin
    try
      FOwner.SupervisorStep;
    except
      on E: Exception do
        FOwner.DoLog('supervisor: ' + E.Message);
    end;
    Sleep(100);
  end;
end;

{ TKRManager }

constructor TKRManager.Create(const AOptions: TKRManagerOptions);
var
  Err: string;
  Opt: TKorgSessionOptions;
begin
  inherited Create;
  FOptions := AOptions;
  if not KRValidateConfig(FOptions.Config, Err) then
    raise Exception.Create('invalid configuration: ' + Err);
  if FOptions.Identity.Id = '' then
    raise Exception.Create('the local identity has no id');
  FLock := TCriticalSection.Create;
  FScreenScale := 100;
  FShortcuts := KR_ALL_SHORTCUTS;
  FHostChat := TKRChatLog.Create;
  FRegisterEvent := TEvent.Create(nil, True, False, '');
  FSessions := specialize TList<TKRSession>.Create;
  FFinished := specialize TList<TKRSession>.Create;
  FFinishedAt := specialize TList<QWord>.Create;
  FPendingConnect := specialize TDictionary<string, TKRClientSession>.Create;
  FConnectQueue := TStringList.Create;
  FResume := specialize TDictionary<string, TKRResumeEntry>.Create;
  FPwdFailures := specialize TDictionary<string, TKRPasswordFailures>.Create;
  FRetired := specialize TList<TKRRetired>.Create;
  FRevocation := TKRRevocationList.Create;
  FPolicy := TKRPolicy.Create;
  FSecure := KRCredentialsValid(FOptions.Credentials);
  if FSecure then
  begin
    // the identity is the one certified by the company CA
    FOptions.Identity.Id := FOptions.Credentials.Cert.SubjectId;
    FOptions.Identity.DisplayName := FOptions.Credentials.Cert.DisplayName;
    FOptions.Identity.IsDevice := FOptions.Credentials.Cert.Kind = kckDevice;
    FOptions.Identity.Role := FOptions.Credentials.Cert.Role;
    FOptions.Identity.Verified := True;
    if FOptions.Identity.IsDevice and FOptions.EnableHost then
      FOptions.RequestStableId := True;
    if (Length(FOptions.RevocationList) > 0) and
       not FRevocation.Update(FOptions.RevocationList, FOptions.Credentials.CaPublicKey, Err) then
      raise Exception.Create('revocation list refused: ' + Err);
    if (Length(FOptions.PolicyDocument) > 0) and
       not FPolicy.Update(FOptions.PolicyDocument, FOptions.Credentials.CaPublicKey, Err) then
      raise Exception.Create('policy refused: ' + Err);
    LoadCachedDocuments;
  end;
  FAudit := TKRAuditLog.Create(FOptions.Config.LogDirectory, FOptions.Config.AuditRetentionDays,
    FOptions.Identity.Id);
  FRegisterBackoffMs := 1000;

  FNet := TKorgClient.Create;
  FNet.Configure(FOptions.Config.RendezvousHost, FOptions.Config.RendezvousTcpPort,
    FOptions.Config.RendezvousUdpPort, FOptions.Config.LocalTcpPort);
  Opt := KorgDefaultSessionOptions;
  // bounded flow control above keeps the backlog small; give the reliable
  // layer 10 s before it declares the path dead (KorgNetworkLibrary N3)
  Opt.RetryIntervalMs := 500;
  Opt.MaxRetries := 20;
  Opt.HeartbeatIntervalMs := FOptions.Config.HeartbeatIntervalMs;
  Opt.HeartbeatTimeoutMs := FOptions.Config.HeartbeatTimeoutMs;
  FNet.SessionOptions := Opt;
  FNet.DisableUdp := FOptions.DisableUdp or (FOptions.Config.Transport in [ktmTcp, ktmRelay]);
  FNet.DisableTcpDirect := FOptions.DisableTcpDirect or (FOptions.Config.Transport = ktmRelay);
  if FOptions.RequestStableId then
    FNet.RequestedClientId := FOptions.Identity.Id;
  if FOptions.TestRegistrationIdOverride <> '' then
    FNet.RequestedClientId := FOptions.TestRegistrationIdOverride;
  FNet.OnConnected := @NetConnected;
  FNet.OnError := @NetError;
  FNet.OnLog := @NetLog;
  FNet.OnBuildRegistrationAuth := @NetBuildAuth;
  FNet.OnAnnouncement := @NetAnnouncement;
end;

destructor TKRManager.Destroy;
var
  I: Integer;
begin
  Stop;
  for I := 0 to FRetired.Count - 1 do
    FRetired[I].Link.Free;
  FRetired.Free;
  FResume.Free;
  FPwdFailures.Free;
  FConnectQueue.Free;
  FPendingConnect.Free;
  FFinishedAt.Free;
  FFinished.Free;
  FSessions.Free;
  FNet.Free;
  FAudit.Free;
  FRevocation.Free;
  FPolicy.Free;
  FRegisterEvent.Free;
  FHostChat.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKRManager.DoLog(const AMessage: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMessage);
end;

procedure TKRManager.Start;
begin
  if FStarted then Exit;
  FStarted := True;
  FStopping := False;
  FAudit.Add(kaeServiceStart, Format('host=%s client=%s', [BoolToStr(FOptions.EnableHost, True),
    BoolToStr(FOptions.EnableClient, True)]));
  if FOptions.Config.AllowInsecureDevelopment then
  begin
    FAudit.Add(kaeInsecureMode, 'insecure development mode enabled: no encryption, ' +
      'identities not verified');
    DoLog('WARNING: insecure development mode enabled');
  end;
  FSupervisor := TKRSupervisor.Create(Self);
end;

function TKRManager.StartAndWait(ATimeoutMs: Cardinal): Boolean;
begin
  Start;
  Result := FRegisterEvent.WaitFor(ATimeoutMs) = wrSignaled;
end;

procedure TKRManager.Stop;
var
  All: specialize TArray<TKRSession>;
  S: TKRSession;
  T0: QWord;
  Busy: Boolean;
  I: Integer;
begin
  if not FStarted then Exit;
  FStopping := True;
  // 1. close every session (each sends Disconnect and releases its inputs)
  All := Sessions;
  for S in All do
    S.Close(kcrShutdown, 'application shutting down', True);
  T0 := GetTickCount64;
  repeat
    FLock.Enter;
    try
      Busy := FSessions.Count > 0;
    finally
      FLock.Leave;
    end;
    if Busy then Sleep(20);
  until not Busy or (GetTickCount64 - T0 > 10000);
  // 2. supervisor, then the remaining sessions
  if Assigned(FSupervisor) then
  begin
    FSupervisor.Terminate;
    FSupervisor.WaitFor;
    FreeAndNil(FSupervisor);
  end;
  FLock.Enter;
  try
    All := FSessions.ToArray;
    FSessions.Clear;
    for S in All do FFinished.Add(S);
  finally
    FLock.Leave;
  end;
  for I := 0 to FFinished.Count - 1 do
  begin
    if Assigned(FOnSessionRemoved) then FOnSessionRemoved(Self, FFinished[I]);
    FFinished[I].Free;
  end;
  FFinished.Clear;
  FFinishedAt.Clear;
  // 3. network: no thread can call into a link after this
  FNet.Stop;
  FAudit.Add(kaeServiceStop, '');
  FStarted := False;
end;

procedure TKRManager.NetBuildAuth(Sender: TObject; const ARequestedClientId: string;
  var AAuthData: TBytes);
begin
  // the device proves it owns the id it asks for (KorgNetworkLibrary N1):
  // its certificate + a signature over the id, a timestamp and a nonce
  if FSecure and (ARequestedClientId <> '') then
    AAuthData := KRMakeRegistrationProof(FOptions.Credentials.Certificate,
      FOptions.Credentials.PrivateKey, ARequestedClientId, KRNowUnix * 1000)
  else
    AAuthData := nil;
end;

procedure TKRManager.TryRegister;
var
  Ok: Boolean;
begin
  if FNet.State <> kcsDisconnected then Exit;
  FLastRegisterAttempt := GetTickCount64;
  FNet.Stop; // releases what a previous (failed or lost) registration left (N5b)
  Ok := FNet.Register(REGISTER_TIMEOUT_MS);
  FLock.Enter;
  try
    FRegistered := Ok;
  finally
    FLock.Leave;
  end;
  if Ok then
  begin
    FRegisterBackoffMs := 1000;
    FDeferredLogged := False;
    FAudit.Add(kaeRegistered, 'network id ' + FNet.ClientId);
    DoLog('registered as ' + FNet.ClientId);
    FRegisterEvent.SetEvent;
  end
  else
  begin
    FAudit.Add(kaeRegistrationFailed, 'retry in ' + IntToStr(FRegisterBackoffMs div 1000) + ' s');
    FRegisterBackoffMs := FRegisterBackoffMs * 2;
    if FRegisterBackoffMs > REGISTER_BACKOFF_MAX_MS then FRegisterBackoffMs := REGISTER_BACKOFF_MAX_MS;
  end;
  if Assigned(FOnRegistrationChanged) then FOnRegistrationChanged(Self);
end;

function TKRManager.ActiveHostSessions(AExcept: TKRSession): Integer;
var
  S: TKRSession;
begin
  Result := 0;
  for S in FSessions do
    if (S <> AExcept) and S.IsHost and not (S.State in [kssClosing, kssClosed]) then
      Inc(Result);
end;

procedure TKRManager.SupervisorStep;
var
  Now: QWord;
  NetUp, HasSessions, WasRegistered: Boolean;
  Peers: TStringList;
  P: string;
  I: Integer;
  ToFree: specialize TList<TKRSession>;
  Keys: specialize TList<string>;
  K: string;
  E: TKRResumeEntry;
begin
  Now := GetTickCount64;
  if FStopping then Exit;

  // registration with the rendezvous server
  NetUp := FNet.State in [kcsRegistered, kcsNegotiating, kcsConnected];
  FLock.Enter;
  try
    WasRegistered := FRegistered;
    if not NetUp then FRegistered := False;
    HasSessions := FSessions.Count > 0;
  finally
    FLock.Leave;
  end;
  if WasRegistered and not NetUp then
  begin
    FAudit.Add(kaeNetworkError, 'connection to the rendezvous server lost');
    if Assigned(FOnRegistrationChanged) then FOnRegistrationChanged(Self);
  end;
  if not NetUp and (Now - FLastRegisterAttempt >= FRegisterBackoffMs) then
  begin
    // KorgNetworkLibrary cannot re-register while sessions created by the
    // previous registration are alive (they share its UDP socket): wait
    if HasSessions then
    begin
      if not FDeferredLogged then
      begin
        DoLog('rendezvous lost: re-registration deferred until the open sessions end');
        FDeferredLogged := True;
      end;
    end
    else
      TryRegister;
  end;

  // outgoing connection requests
  if FNet.State in [kcsRegistered, kcsNegotiating, kcsConnected] then
  begin
    Peers := TStringList.Create;
    try
      FLock.Enter;
      try
        Peers.Assign(FConnectQueue);
        FConnectQueue.Clear;
      finally
        FLock.Leave;
      end;
      for P in Peers do
        try
          FNet.ConnectToPeerAsync(P);
        except
          on Ex: Exception do DoLog('connect to ' + P + ': ' + Ex.Message);
        end;
    finally
      Peers.Free;
    end;
  end;

  // finished sessions: freed after a grace period, never by their own thread
  ToFree := specialize TList<TKRSession>.Create;
  try
    FLock.Enter;
    try
      for I := FFinished.Count - 1 downto 0 do
        if (FFinishedAt[I] <> 0) and (Now - FFinishedAt[I] >= SESSION_FREE_GRACE_MS) then
        begin
          ToFree.Add(FFinished[I]);
          FFinished.Delete(I);
          FFinishedAt.Delete(I);
        end;
      // retired links: a network thread may still be inside a callback
      for I := FRetired.Count - 1 downto 0 do
        if Now - FRetired[I].Since >= LINK_FREE_GRACE_MS then
        begin
          FRetired[I].Link.Free;
          FRetired.Delete(I);
        end;
      // expired resume tokens
      Keys := specialize TList<string>.Create;
      try
        for K in FResume.Keys do
        begin
          E := FResume[K];
          if (E.Expiry <> 0) and (Now > E.Expiry) then Keys.Add(K);
        end;
        for K in Keys do FResume.Remove(K);
      finally
        Keys.Free;
      end;
    finally
      FLock.Leave;
    end;
    KRPurgeParts;   // copies interrupted by the network and never resumed
    for I := 0 to ToFree.Count - 1 do
    begin
      if Assigned(FOnSessionRemoved) then FOnSessionRemoved(Self, ToFree[I]);
      ToFree[I].Free;
    end;
  finally
    ToFree.Free;
  end;
end;

procedure TKRManager.NetConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
var
  CS: TKRClientSession;
  HS: TKRHostSession;
  Link: TKRLink;
begin
  Link := TKRLink.Create(ASession, APeerId);
  FLock.Enter;
  try
    if FStopping then
      CS := nil
    else if FPendingConnect.TryGetValue(APeerId, CS) then
      FPendingConnect.Remove(APeerId);
  finally
    FLock.Leave;
  end;
  if FStopping then
  begin
    Link.Close;
    OwnerRetireLink(Link);
    Exit;
  end;
  if Assigned(CS) then
  begin
    CS.AttachLink(Link);
    Exit;
  end;
  if not FOptions.EnableHost then
  begin
    DoLog('incoming connection from ' + APeerId + ' refused: host role disabled');
    Link.Close;
    OwnerRetireLink(Link);
    Exit;
  end;
  HS := TKRHostSession.Create(Self, APeerId);
  FLock.Enter;
  try
    FSessions.Add(HS);
  finally
    FLock.Leave;
  end;
  if Assigned(FOnSessionAdded) then FOnSessionAdded(Self, HS);
  HS.AttachLink(Link);
end;

procedure TKRManager.NetError(Sender: TObject; const AMessage: string);
const
  NOT_FOUND = 'peer not found: ';
var
  Target: string;
  CS: TKRClientSession;
begin
  DoLog('network: ' + AMessage);
  // the rendezvous does not know the id: close the first attempt at once
  // instead of waiting CLIENT_CONNECT_TIMEOUT_MS (reconnections keep trying)
  if Copy(AMessage, 1, Length(NOT_FOUND)) <> NOT_FOUND then Exit;
  Target := Trim(Copy(AMessage, Length(NOT_FOUND) + 1, MaxInt));
  CS := nil;
  FLock.Enter;
  try
    if not FPendingConnect.TryGetValue(Target, CS) then CS := nil;
  finally
    FLock.Leave;
  end;
  if Assigned(CS) and (CS.State = kssConnecting) then
    CS.Close(kcrTimeout, 'computer non in linea o ID errato', False);
end;

procedure TKRManager.NetLog(Sender: TObject; const MessageText: string);
begin
  if FOptions.Config.DiagnosticLog then
    DoLog('net: ' + MessageText);
end;

function TKRManager.Connect(const ADeviceId: string; AMode: TKRSessionMode;
  APermissions: TKRPermissions; const AAccessPassword: string): TKRClientSession;
var
  S: TKRSession;
  Busy: Boolean;
  Id: string;
begin
  // the rendezvous looks ids up case-sensitively: "kr-560-805-644" typed by
  // hand was "peer not found" and the session waited for nothing (0.11.1)
  Id := KRNormalizeDeviceId(ADeviceId);
  if Id = '' then Id := Trim(ADeviceId); // not a KR- id (development ids)
  if not FOptions.EnableClient then
    raise Exception.Create('the client role is disabled');
  if not FStarted or FStopping then
    raise Exception.Create('the manager is not running');
  if Id = '' then
    raise Exception.Create('empty device id');
  Busy := False;
  FLock.Enter;
  try
    for S in FSessions do
      if not S.IsHost and (TKRClientSession(S).Target = Id) and
         not (S.State in [kssClosing, kssClosed]) then
        Busy := True;
    if Busy then
      raise Exception.Create('a session to this computer is already open');
    if Cardinal(FSessions.Count) >= FOptions.Config.MaxSessions then
      raise Exception.Create('too many open sessions');
    Result := TKRClientSession.Create(Self, Id, AMode, APermissions, AAccessPassword);
    FSessions.Add(Result);
  finally
    FLock.Leave;
  end;
  if Assigned(FOnSessionAdded) then FOnSessionAdded(Self, Result);
  Result.Begin_;
end;

function TKRManager.Sessions: specialize TArray<TKRSession>;
begin
  FLock.Enter;
  try
    Result := FSessions.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.SessionCount: Integer;
begin
  FLock.Enter;
  try
    Result := FSessions.Count;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.NetworkId: string;
begin
  Result := FNet.ClientId;
end;

function TKRManager.Registered: Boolean;
begin
  FLock.Enter;
  try
    Result := FRegistered;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.ControllingSession: TKRHostSession;
begin
  FLock.Enter;
  try
    Result := FController;
  finally
    FLock.Leave;
  end;
end;

{ --- TKRSessionOwner --- }

function TKRManager.OwnerConfig: TKRConfig;
begin
  Result := FOptions.Config;
end;

function TKRManager.OwnerIdentity: TKRIdentity;
begin
  Result := FOptions.Identity;
  // development mode: the id the operator typed is the (random) network id
  if Result.IsDevice and not FSecure then
    Result.Id := FNet.ClientId;
end;

function TKRManager.OwnerAudit: TKRAuditLog;
begin
  Result := FAudit;
end;

procedure TKRManager.OwnerLog(ASession: TKRSession; const AMessage: string);
var
  Who: string;
begin
  if ASession.IsHost then Who := 'host' else Who := 'client';
  DoLog(Format('[%s %s] %s', [Who, ASession.PeerNetId, AMessage]));
end;

procedure TKRManager.OwnerStateChanged(ASession: TKRSession; AOld, ANew: TKRSessionState);
begin
  if Assigned(FOnSessionState) then
    FOnSessionState(Self, ASession, AOld, ANew);
end;

procedure TKRManager.OwnerSessionFinished(ASession: TKRSession);
begin
  FLock.Enter;
  try
    if FSessions.Remove(ASession) >= 0 then
    begin
      FFinished.Add(ASession);
      if FOptions.ManualRelease then
        FFinishedAt.Add(0)
      else
        FFinishedAt.Add(GetTickCount64);
    end;
    if FController = ASession then
    begin
      FController := nil;
      FControllers := 0;
    end;
  finally
    FLock.Leave;
  end;
  if Assigned(FOnSessionFinished) then
    FOnSessionFinished(Self, ASession);
end;

procedure TKRManager.ReleaseSession(ASession: TKRSession);
var
  I: Integer;
begin
  FLock.Enter;
  try
    I := FFinished.IndexOf(ASession);
    if (I >= 0) and (FFinishedAt[I] = 0) then
      FFinishedAt[I] := GetTickCount64 - SESSION_FREE_GRACE_MS; // free at the next step
  finally
    FLock.Leave;
  end;
end;

function TKRManager.OwnerCreateHandshake(ASession: TKRSession; ARole: TKRHandshakeRole): TKRHandshake;
begin
  if ARole = khrHost then
    Result := TKRHostHandshakeSelector.Create(OwnerIdentity, @ASession.HandshakeSend,
      FOptions.Credentials, FRevocation, FOptions.Config.AllowInsecureDevelopment)
  else if FSecure then
    Result := TKRSecureHandshake.Create(khrClient, OwnerIdentity, @ASession.HandshakeSend,
      FOptions.Credentials, FRevocation)
  else
    Result := TKRInsecureHandshake.Create(khrClient, OwnerIdentity, @ASession.HandshakeSend,
      FOptions.Config.AllowInsecureDevelopment);
end;

procedure TKRManager.CacheDocument(const AName: string; const AData: TBytes);
begin
  if FOptions.SecurityCacheDir = '' then Exit;
  try
    KRSaveBytes(IncludeTrailingPathDelimiter(FOptions.SecurityCacheDir) + AName, AData);
  except
    on E: Exception do DoLog('cannot cache ' + AName + ': ' + E.Message);
  end;
end;

procedure TKRManager.LoadCachedDocuments;
var
  D, Reason: string;
begin
  if FOptions.SecurityCacheDir = '' then Exit;
  D := IncludeTrailingPathDelimiter(FOptions.SecurityCacheDir);
  // only accepted if valid and newer than what the configuration gave
  if FileExists(D + 'revocation.krl') then
    FRevocation.Update(KRLoadBytes(D + 'revocation.krl'), FOptions.Credentials.CaPublicKey, Reason);
  if FileExists(D + 'policy.krp') then
    FPolicy.Update(KRLoadBytes(D + 'policy.krp'), FOptions.Credentials.CaPublicKey, Reason);
end;

procedure TKRManager.NetAnnouncement(Sender: TObject; const ATopic: string; const AData: TBytes);
var
  Reason: string;
begin
  // documents signed by the company CA: the rendezvous is not trusted for them
  if ATopic = 'kr.crl' then
  begin
    if UpdateRevocationList(AData, Reason) then
      DoLog(Format('revocation list %d received from the server', [FRevocation.Sequence]))
    else if FSecure then
      DoLog('revocation list from the server not applied: ' + Reason);
  end
  else if ATopic = 'kr.policy' then
  begin
    if UpdatePolicy(AData, Reason) then
      DoLog(Format('policy %d received from the server', [FPolicy.Sequence]))
    else if FSecure then
      DoLog('policy from the server not applied: ' + Reason);
  end
  else if ATopic = KR_TOPIC_SETTINGS then
    ApplyServerSettings(AData);
end;

{ 'kr.settings': "Name=Value" lines from the rendezvous (not signed: only
  settings that cannot weaken the security travel this way). }
procedure TKRManager.ApplyServerSettings(const AData: TBytes);
var
  SL: TStringList;
  P, I: Integer;
  Changed, KeysChanged, Auto, AutoChanged: Boolean;
  Keys: TKRShortcuts;
  Snapshot: specialize TArray<TKRSession>;
  S: TKRSession;
begin
  SL := TStringList.Create;
  try
    SL.Text := TEncoding.UTF8.GetString(AData);
    P := StrToIntDef(Trim(SL.Values[KR_SETTING_SCREEN_SCALE]), 100);
    // a server before 0.13 does not say: all of them
    I := SL.IndexOfName(KR_SETTING_SHORTCUTS);
    if I < 0 then Keys := KR_ALL_SHORTCUTS
    else Keys := KRShortcutsFromText(SL.ValueFromIndex[I]);
    Auto := Trim(SL.Values[KR_SETTING_AUTOSTART]) = '1';
  finally
    SL.Free;
  end;
  if P < 10 then P := 10;
  if P > 100 then P := 100;
  FLock.Enter;
  try
    Changed := P <> FScreenScale;
    FScreenScale := P;
    KeysChanged := Keys <> FShortcuts;
    FShortcuts := Keys;
    AutoChanged := Auto <> FServerAutostart;
    FServerAutostart := Auto;
    Snapshot := FSessions.ToArray;
    // the open sessions change scale at once (control thread of each)
    if Changed then
      for S in Snapshot do
        if S.IsHost then
          TKRHostSession(S).RequestScreenScale;
    if KeysChanged then
      for S in Snapshot do
        if S.IsHost then
          TKRHostSession(S).RequestShortcuts;
  finally
    FLock.Leave;
  end;
  if Changed then
    DoLog(Format('server settings: screen transmitted at %d %%', [P]));
  if KeysChanged then
    DoLog('server settings: key combinations enabled: ' + KRShortcutsToText(Keys));
  if AutoChanged then
    DoLog('server settings: start at logon: ' + BoolToStr(Auto, 'always', 'user''s choice'));
end;

function TKRManager.ServerAutostart: Boolean;
begin
  FLock.Enter;
  try
    Result := FServerAutostart;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.ScreenScale: Integer;
begin
  FLock.Enter;
  try
    Result := FScreenScale;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.OwnerShortcuts: TKRShortcuts;
begin
  FLock.Enter;
  try
    Result := FShortcuts;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.OwnerScreenScale: Integer;
begin
  Result := ScreenScale;
end;

procedure TKRManager.OwnerChat(ASession: TKRHostSession; const AFrom, AText: string);
var
  S: TKRSession;
begin
  FHostChat.Add(AFrom, AText, False);
  // the other operators connected to this computer see it too
  FLock.Enter;
  try
    for S in FSessions do
      if S.IsHost and (S <> ASession) then
        S.SendChat(AFrom, AText);
  finally
    FLock.Leave;
  end;
end;

function TKRManager.HostSendChat(const AFrom, AText: string): Boolean;
var
  S: TKRSession;
  T: string;
begin
  Result := False;
  T := KRCleanChatText(AText);
  if T = '' then Exit;
  FLock.Enter;
  try
    for S in FSessions do
      if S.IsHost and S.SendChat(AFrom, T) then
        Result := True;
  finally
    FLock.Leave;
  end;
  if Result then
    FHostChat.Add(AFrom, T, True);
end;

function TKRManager.UpdatePolicy(const ARaw: TBytes; out AReason: string): Boolean;
begin
  if not FSecure then
  begin
    AReason := 'no company credentials';
    Exit(False);
  end;
  Result := FPolicy.Update(ARaw, FOptions.Credentials.CaPublicKey, AReason);
  if Result then
  begin
    CacheDocument('policy.krp', ARaw);
    FAudit.Add(kaeConfigChanged, Format('policy %d applied (%d rules)', [FPolicy.Sequence,
      Length(FPolicy.Rules)]));
  end
  else if AReason <> 'not newer than the current policy' then
    FAudit.Add(kaeSecurityError, 'policy refused: ' + AReason);
end;

function TKRManager.OwnerRevocation: TKRRevocationList;
begin
  Result := FRevocation;
end;

function TKRManager.UpdateRevocationList(const ARaw: TBytes; out AReason: string): Boolean;
begin
  if not FSecure then
  begin
    AReason := 'no company credentials';
    Exit(False);
  end;
  Result := FRevocation.Update(ARaw, FOptions.Credentials.CaPublicKey, AReason);
  if Result then
  begin
    CacheDocument('revocation.krl', ARaw);
    FAudit.Add(kaeConfigChanged, Format('revocation list %d applied (%d certificates)',
      [FRevocation.Sequence, FRevocation.Count]));
  end
  else if AReason <> 'not newer than the current list' then
    FAudit.Add(kaeSecurityError, 'revocation list refused: ' + AReason);
end;

procedure TKRManager.OwnerRetireLink(ALink: TKRLink);
var
  R: TKRRetired;
  I: Integer;
begin
  if not Assigned(ALink) then Exit;
  FLock.Enter;
  try
    for I := 0 to FRetired.Count - 1 do
      if FRetired[I].Link = ALink then Exit; // already retired
    R.Link := ALink;
    R.Since := GetTickCount64;
    FRetired.Add(R);
  finally
    FLock.Leave;
  end;
end;

function TKRManager.OwnerAuthorize(ASession: TKRHostSession; const APeer: TKRIdentity;
  AMode: TKRSessionMode; ARequested: TKRPermissions; const AResumeToken: TBytes;
  const AAccessPassword: string): TKRAuthDecision;
var
  Cfg: TKRConfig;
  E: TKRResumeEntry;
  Key: string;
  Found: Boolean;
  PolicyPerms: TKRPermissions;
begin
  Result := Default(TKRAuthDecision);
  Result.Reason := kcrPolicyDenied;
  Cfg := FOptions.Config;
  if not FOptions.EnableHost then
  begin
    Result.Detail := 'this computer does not accept remote sessions';
    Exit;
  end;
  if not APeer.Verified and not Cfg.AllowInsecureDevelopment then
  begin
    Result.Reason := kcrAuthenticationFailed;
    Result.Detail := 'operator identity not verified';
    Exit;
  end;
  FLock.Enter;
  try
    if Cardinal(ActiveHostSessions(ASession)) >= Cfg.MaxSessions then
    begin
      Result.Reason := kcrBusy;
      Result.Detail := 'too many sessions on this computer';
      Exit;
    end;
    // resume after a network loss: same operator, inside the window
    Found := False;
    if Length(AResumeToken) > 0 then
    begin
      Key := TokenKey(AResumeToken);
      if FResume.TryGetValue(Key, E) then
      begin
        FResume.Remove(Key); // single use
        Found := (E.Expiry <> 0) and (GetTickCount64 <= E.Expiry) and (E.OperatorId = APeer.Id) and
          (E.Mode = AMode);
      end;
    end;
  finally
    FLock.Leave;
  end;
  Result.Granted := ARequested * APeer.MaxPermissions *
    [krpViewScreen, krpControlMouse, krpControlKeyboard, krpFileTransfer];
  if not Cfg.AllowFileTransfer then Exclude(Result.Granted, krpFileTransfer);
  // company policy (phase 7): what the CA allows this operator on this computer
  if FSecure and FPolicy.Loaded then
  begin
    if not FPolicy.Evaluate(FOptions.Identity.Id, APeer.Id, APeer.Role, AMode, PolicyPerms) then
    begin
      Result.Detail := Format('the company policy does not allow %s %s sessions on %s',
        [APeer.Id, KRUIModeName(AMode), FOptions.Identity.Id]);
      Exit;
    end;
    Result.Granted := Result.Granted * PolicyPerms;
  end;
  if Found then
  begin
    Result.Granted := Result.Granted * E.Granted;
    Result.Resumed := True;
    Result.NeedApproval := False;
  end
  else if AMode = ksmUnattended then
  begin
    if not Cfg.AllowUnattended then
    begin
      Result.Detail := 'unattended access is not enabled on this computer';
      Exit;
    end;
    if not (krpUnattended in APeer.MaxPermissions) then
    begin
      Result.Detail := 'the operator is not authorized for unattended access';
      Exit;
    end;
    Result.NeedApproval := False;
  end
  else
  begin
    if not Cfg.AllowAttended then
    begin
      Result.Detail := 'attended sessions are disabled on this computer';
      Exit;
    end;
    // the password first: a wrong one does not disturb the user with a request
    if not CheckAccessPassword(APeer.Id, AAccessPassword, Result) then Exit;
    Result.NeedApproval := True;
  end;
  if Result.Granted = [] then
  begin
    Result.Detail := 'no permission can be granted';
    Exit;
  end;
  Result.Allowed := True;
  Result.Reason := kcrNone;
end;

procedure TKRManager.SetAccessPassword(const AVerifier: TKRPasswordVerifier);
begin
  FLock.Enter;
  try
    FAccessVerifier := AVerifier;
    FPwdFailures.Clear;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.CheckAccessPassword(const AOperatorId, APassword: string;
  var ADecision: TKRAuthDecision): Boolean;
var
  V: TKRPasswordVerifier;
  F: TKRPasswordFailures;
  NowMs: QWord;
  Ok: Boolean;
begin
  NowMs := GetTickCount64;
  FLock.Enter;
  try
    V := FAccessVerifier;
    if Length(V.Hash) = 0 then Exit(True); // no password required
    if FPwdFailures.TryGetValue(AOperatorId, F) and (F.LockedUntil > NowMs) then
    begin
      ADecision.Reason := kcrWrongPassword;
      ADecision.Detail := Format('too many wrong passwords: retry in %d s',
        [(F.LockedUntil - NowMs) div 1000 + 1]);
      Exit(False);
    end;
  finally
    FLock.Leave;
  end;
  Ok := KRCheckPassword(V, APassword); // Argon2id, outside the lock
  FLock.Enter;
  try
    if Ok then
      FPwdFailures.Remove(AOperatorId)
    else
    begin
      if not FPwdFailures.TryGetValue(AOperatorId, F) then F := Default(TKRPasswordFailures);
      Inc(F.Count);
      if F.Count >= KR_PASSWORD_MAX_FAILURES then
      begin
        F.Count := 0;
        F.LockedUntil := NowMs + KR_PASSWORD_LOCK_MS;
      end;
      FPwdFailures.AddOrSetValue(AOperatorId, F);
    end;
  finally
    FLock.Leave;
  end;
  if not Ok then
  begin
    ADecision.Reason := kcrWrongPassword;
    if APassword = '' then
      ADecision.Detail := 'this computer requires the access password shown on its screen'
    else
      ADecision.Detail := 'wrong access password';
  end;
  Result := Ok;
end;

{ access password }

function KRNoPassword: TKRPasswordVerifier;
begin
  Result := Default(TKRPasswordVerifier);
end;

function PasswordHash(const APassword: string; const ASalt: TBytes; AIterations, AMemoryKB: LongWord): TBytes;
begin
  Result := KRArgon2id(KRBytesOf(UTF8Encode(APassword)), ASalt, AIterations, AMemoryKB, 1, 32);
end;

function KRMakePasswordVerifier(const APassword: string): TKRPasswordVerifier;
begin
  Result.Iterations := KR_PASSWORD_ITERATIONS;
  Result.MemoryKB := KR_PASSWORD_MEMORY_KB;
  Result.Salt := KRSecureRandom(16);
  Result.Hash := PasswordHash(APassword, Result.Salt, Result.Iterations, Result.MemoryKB);
end;

function KRCheckPassword(const AVerifier: TKRPasswordVerifier; const APassword: string): Boolean;
begin
  if Length(AVerifier.Hash) = 0 then Exit(True);
  if (APassword = '') or (Length(APassword) > KR_MAX_PASSWORD_LENGTH) then Exit(False);
  Result := KRConstantTimeEqual(AVerifier.Hash,
    PasswordHash(APassword, AVerifier.Salt, AVerifier.Iterations, AVerifier.MemoryKB));
end;

function KRPasswordVerifierToText(const AVerifier: TKRPasswordVerifier): string;
begin
  if Length(AVerifier.Hash) = 0 then Exit('');
  Result := Format('argon2id$%d$%d$%s$%s', [AVerifier.Iterations, AVerifier.MemoryKB,
    KRToHex(AVerifier.Salt), KRToHex(AVerifier.Hash)]);
end;

function KRPasswordVerifierFromText(const S: string; out AVerifier: TKRPasswordVerifier): Boolean;
var
  P: TStringArray;
  T, M: LongInt;
begin
  Result := False;
  AVerifier := KRNoPassword;
  P := Trim(S).Split(['$']);
  if (Length(P) <> 5) or (P[0] <> 'argon2id') then Exit;
  if not TryStrToInt(P[1], T) or not TryStrToInt(P[2], M) then Exit;
  if (T < 1) or (T > 10) or (M < 1024) or (M > 262144) then Exit;
  if not KRFromHex(P[3], AVerifier.Salt) or not KRFromHex(P[4], AVerifier.Hash) then Exit;
  if (Length(AVerifier.Salt) < 8) or (Length(AVerifier.Hash) <> 32) then Exit;
  AVerifier.Iterations := T;
  AVerifier.MemoryKB := M;
  Result := True;
end;

function KRRandomAccessPassword(ALength: Integer): string;
var
  R: TBytes;
  I, N: Integer;
begin
  Result := '';
  N := Length(KR_PASSWORD_ALPHABET);
  while Length(Result) < ALength do
  begin
    R := KRSecureRandom(32);
    for I := 0 to High(R) do
      // rejection sampling: no modulo bias
      if (R[I] < (256 div N) * N) and (Length(Result) < ALength) then
        Result := Result + KR_PASSWORD_ALPHABET[R[I] mod N + 1];
  end;
end;

procedure TKRManager.OwnerApprovalRequest(ASession: TKRHostSession);
begin
  if Assigned(FOnApprovalRequest) then
    FOnApprovalRequest(Self, ASession)
  else
    ASession.Reject('no local user interface to approve the request');
end;

procedure TKRManager.OwnerStoreResume(ASession: TKRHostSession; const AToken: TBytes);
var
  E: TKRResumeEntry;
begin
  E.OperatorId := ASession.Peer.Id;
  E.Granted := ASession.Granted;
  E.Mode := ASession.Mode;
  E.Expiry := 0; // not usable while the session is alive
  FLock.Enter;
  try
    FResume.AddOrSetValue(TokenKey(AToken), E);
  finally
    FLock.Leave;
  end;
end;

procedure TKRManager.OwnerSessionLinkLost(ASession: TKRHostSession; const AToken: TBytes);
var
  E: TKRResumeEntry;
  Key: string;
begin
  Key := TokenKey(AToken);
  FLock.Enter;
  try
    if FResume.TryGetValue(Key, E) then
    begin
      E.Expiry := GetTickCount64 + QWord(FOptions.Config.ReconnectWindowSec) * 1000;
      FResume[Key] := E;
    end;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.OwnerTryAcquireControl(ASession: TKRHostSession): Boolean;
begin
  FLock.Enter;
  try
    Result := (FController = nil) or (FController = ASession);
    if FOptions.Config.MaxControllingSessions = 0 then Result := False;
    if Result then FController := ASession;
  finally
    FLock.Leave;
  end;
end;

procedure TKRManager.OwnerReleaseControl(ASession: TKRHostSession);
begin
  FLock.Enter;
  try
    if FController = ASession then FController := nil;
  finally
    FLock.Leave;
  end;
end;

function TKRManager.OwnerCreateScreenBackend: TKSCaptureBackend;
begin
  if Assigned(FOptions.ScreenBackendFactory) then
    Result := FOptions.ScreenBackendFactory()
  else
    Result := nil; // TKorgScreenManager.Initialize('') picks the best native backend
end;

function TKRManager.OwnerCreateInjectBackend: TKIInjectBackend;
begin
  if Assigned(FOptions.InjectBackendFactory) then
    Result := FOptions.InjectBackendFactory()
  else
    Result := KICreateInjectBackend; // raises when the system has none
end;

function TKRManager.OwnerCreateCursorSource: TKRCursorSource;
begin
  if FOptions.NativeCursor then
    Result := KRCreateNativeCursorSource
  else
    Result := nil;
end;

procedure TKRManager.OwnerRequestConnect(ASession: TKRClientSession);
begin
  FLock.Enter;
  try
    FPendingConnect.AddOrSetValue(ASession.Target, ASession);
    if FConnectQueue.IndexOf(ASession.Target) < 0 then
      FConnectQueue.Add(ASession.Target);
  finally
    FLock.Leave;
  end;
end;

procedure TKRManager.OwnerCancelConnect(ASession: TKRClientSession);
var
  CS: TKRClientSession;
  I: Integer;
begin
  FLock.Enter;
  try
    if FPendingConnect.TryGetValue(ASession.Target, CS) and (CS = ASession) then
      FPendingConnect.Remove(ASession.Target);
    I := FConnectQueue.IndexOf(ASession.Target);
    if I >= 0 then FConnectQueue.Delete(I);
  finally
    FLock.Leave;
  end;
end;

procedure TKRManager.OwnerFrame(ASession: TKRClientSession);
begin
  if Assigned(FOnFrame) then FOnFrame(Self, ASession);
end;

procedure TKRManager.OwnerMonitorsChanged(ASession: TKRClientSession);
begin
  if Assigned(FOnMonitorsChanged) then FOnMonitorsChanged(Self, ASession);
end;

end.
