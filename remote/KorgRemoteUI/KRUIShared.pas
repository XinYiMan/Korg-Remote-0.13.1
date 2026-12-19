{ Korg Remote - code shared by the LCL applications (Client, Host).

  * TKRUIBridge: receives the events of TKRManager on library / session
    threads and replays them on the LCL main thread, in order, from its own
    locked queue (Application.QueueAsyncCall). Not TThread.Queue: FPC
    drops every entry queued by a thread when that TThread is destroyed
    (RemoveQueuedEvents compares the ThreadID even for Queue(nil, ...)),
    and the network library raises "session added" on short-lived threads:
    the event was lost, the session unknown to the UI and the approval
    request ignored. Use
    the manager in ManualRelease mode: a session pointer received here is
    valid until the application calls Manager.ReleaseSession.
  * Italian texts for states, permissions, reasons, transports.
  * Per-user configuration files and autostart of the resident host. }
unit KRUIShared;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, IniFiles, Forms, DateUtils,
  KRTypes, KRLang, KRConfig, KRSession, KRManager, KRCrypto, KRCertificates, KRKeyStore;

type
  TKRUISessionEvent = procedure(ASession: TKRSession) of object;
  TKRUIStateEvent = procedure(ASession: TKRSession; AOld, ANew: TKRSessionState) of object;
  TKRUIApprovalEvent = procedure(ASession: TKRHostSession) of object;
  TKRUITextEvent = procedure(const AText: string) of object;
  TKRUINotifyEvent = procedure of object;

  TKRUIBridge = class
  private
    FClosing: Boolean;
    FLock: TCriticalSection;
    FPending: TList;     // TKRUIEvent waiting for the main thread
    FPosted: Boolean;    // a Drain call is queued
    FOnAdded: TKRUISessionEvent;
    FOnState: TKRUIStateEvent;
    FOnFinished: TKRUISessionEvent;
    FOnApproval: TKRUIApprovalEvent;
    FOnLog: TKRUITextEvent;
    FOnRegistration: TKRUINotifyEvent;
    procedure MgrAdded(Sender: TKRManager; ASession: TKRSession);
    procedure MgrState(Sender: TKRManager; ASession: TKRSession; AOld, ANew: TKRSessionState);
    procedure MgrFinished(Sender: TKRManager; ASession: TKRSession);
    procedure MgrApproval(Sender: TKRManager; ASession: TKRHostSession);
    procedure MgrLog(Sender: TKRManager; const AMessage: string);
    procedure MgrRegistration(Sender: TKRManager);
    procedure Post(AEvent: TObject);
    procedure Drain(Data: PtrInt);
    function TakePending: TList;
  public
    constructor Create;
    destructor Destroy; override;
    { Hooks the manager events. Call before Manager.Start. }
    procedure Attach(AManager: TKRManager);
    { After Manager.Free (main thread): drops the session events still
      queued (their sessions are gone), delivers the log lines. }
    procedure DropSessionEvents;
    { After Manager.Free: drops the events still queued, for good. }
    procedure Shutdown;
    property Closing: Boolean read FClosing;
    property OnAdded: TKRUISessionEvent read FOnAdded write FOnAdded;
    property OnState: TKRUIStateEvent read FOnState write FOnState;
    property OnFinished: TKRUISessionEvent read FOnFinished write FOnFinished;
    property OnApproval: TKRUIApprovalEvent read FOnApproval write FOnApproval;
    property OnLog: TKRUITextEvent read FOnLog write FOnLog;
    property OnRegistration: TKRUINotifyEvent read FOnRegistration write FOnRegistration;
  end;

function KRUIStateText(S: TKRSessionState): string;
function KRUIPermissionText(P: TKRPermission): string;
function KRUIPermissionsText(P: TKRPermissions): string;
function KRUIReasonText(R: TKRCloseReason): string;
function KRUITransportText(T: TKRTransportKind): string;
function KRUIModeText(M: TKRSessionMode): string;
function KRUIRoleText(R: TKRRole): string;

{ <data dir>/<AName>.ini, or the --<AName>-config=<file> option
  (--host-config, --client-config).
  When the file does not exist yet and the company installed
  <system dir>/<AName>.ini, that file is copied: it is the default
  configuration of the installation (server, CA, policy of the computer),
  which the user can then change where allowed. }
function KRUIConfigFile(const AName: string): string;
{ Data directory (configurations, keys, certificates, audit), first found:
    --datadir=<dir>
    KR_DATA_DIR environment variable
    DataDir in the [KorgRemote] section of config.ini next to the
      executable (relative to the executable, %VARIABLES% expanded)
    Windows: C:\korgremote\   Linux: ~/.config/korgremote/ (XDG) }
function KRUIConfigDir: string;
{ config.ini next to the executable (may not exist). }
function KRUIAppIniFile: string;
{ Value of config.ini [KorgRemote] AKey ('' if absent). }
function KRUIAppSetting(const AKey: string): string;
{ /etc/korgremote/ (Linux), %ProgramData%\korgremote\ (Windows). }
function KRUISystemConfigDir: string;
{ Relative paths in [Security] are relative to the configuration file
  (e.g. Certificate=device.krc next to host.ini). }
function KRUIResolvePath(const AConfigFile, APath: string): string;
{ Only one instance of AName per user (the resident host): True if this
  process holds the lock (kept until the process ends). }
function KRUISingleInstance(const AName: string): Boolean;
{ Value of --name=value on the command line ('' if absent). }
function KRUIParam(const AName: string): string;
function KRUIHasFlag(const AName: string): Boolean;

type
  { Security files of an application ([Security] section of its INI). }
  TKRUISecurityFiles = record
    CaPublicKey: string;
    Certificate: string;
    PrivateKey: string;       // operator (password protected)
    RevocationList: string;
  end;

function KRUIReadSecurityFiles(const AConfigFile: string): TKRUISecurityFiles;
procedure KRUIWriteSecurityFiles(const AConfigFile: string; const F: TKRUISecurityFiles);
{ Host: creates (first time) or opens the device key in the configuration
  directory, exports device.pub, and loads the company credentials when
  configured. Returns False with a readable AStatus when the computer has
  no usable certificate (secure sessions unavailable). }
function KRUILoadDeviceCredentials(const AConfigFile: string; out ACred: TKRCredentials;
  out ARevocation: TBytes; out ADeviceId, AStatus: string): Boolean;
{ Client: operator credentials, private key opened with APassword. }
function KRUILoadOperatorCredentials(const AConfigFile: string; const APassword: string;
  out ACred: TKRCredentials; out ARevocation: TBytes; out AStatus: string): Boolean;
function KRUIDeviceKeyFile: string;
function KRUIDevicePublicKeyFile: string;

{ SIGTERM / SIGINT / SIGHUP (Unix): sets a flag instead of killing the
  process, so that the application can close its sessions (RELEASE_ALL)
  and the audit. Poll KRUITerminationRequested from a main-thread timer. }
procedure KRUIInstallTerminationHandler;
function KRUITerminationRequested: Boolean;

{ Autostart of an application at login for the current user (Linux: XDG
  autostart .desktop file; Windows: HKCU Run key). }
function KRUIAutostartEnabled(const AAppId: string): Boolean;
{ Windows: started for every user of the computer (HKLM Run key, set by an
  administrator), this user cannot change it. On Linux the user always can. }
function KRUIAutostartForEveryone(const AAppId: string): Boolean;
function KRUISetAutostart(const AAppId, ADisplayName, AExecutable, AArgs: string;
  AEnable: Boolean): Boolean;

const
  KRUI_INSECURE_BANNER = 'MODALITÀ DI SVILUPPO NON SICURA: nessuna cifratura, identità non verificate';   // shown with _()

implementation

{$IFDEF WINDOWS}
uses
  Windows, Registry;
{$ENDIF}
{$IFDEF UNIX}
uses
  BaseUnix, UnixType, Unix;
{$ENDIF}

var
  GTerminate: LongInt = 0;

{$IFDEF UNIX}
procedure TerminationSignal(Sig: cint); cdecl;
begin
  GTerminate := 1; // async-signal-safe: only a flag
end;
{$ENDIF}

procedure KRUIInstallTerminationHandler;
{$IFDEF UNIX}
var
  NA: SigActionRec;
{$ENDIF}
begin
  {$IFDEF UNIX}
  FillChar(NA, SizeOf(NA), 0);
  NA.sa_handler := SigActionHandler(@TerminationSignal);
  fpSigAction(SIGTERM, @NA, nil);
  fpSigAction(SIGINT, @NA, nil);
  fpSigAction(SIGHUP, @NA, nil);
  {$ENDIF}
end;

function KRUITerminationRequested: Boolean;
begin
  Result := GTerminate <> 0;
end;

type
  TKRUIEventKind = (uekAdded, uekState, uekFinished, uekApproval, uekLog, uekRegistration);

  TKRUIEvent = class
    Bridge: TKRUIBridge;
    Kind: TKRUIEventKind;
    Session: TKRSession;
    OldState, NewState: TKRSessionState;
    Text: string;
    procedure Execute;
  end;

procedure TKRUIEvent.Execute;
var
  B: TKRUIBridge;
begin
  B := Bridge;
  if not B.FClosing then
    case Kind of
      uekAdded:        if Assigned(B.FOnAdded) then B.FOnAdded(Session);
      uekState:        if Assigned(B.FOnState) then B.FOnState(Session, OldState, NewState);
      uekFinished:     if Assigned(B.FOnFinished) then B.FOnFinished(Session);
      uekApproval:     if Assigned(B.FOnApproval) then B.FOnApproval(TKRHostSession(Session));
      uekLog:          if Assigned(B.FOnLog) then B.FOnLog(Text);
      uekRegistration: if Assigned(B.FOnRegistration) then B.FOnRegistration();
    end;
end;

function NewEvent(B: TKRUIBridge; K: TKRUIEventKind; S: TKRSession): TKRUIEvent;
begin
  Result := TKRUIEvent.Create;
  Result.Bridge := B;
  Result.Kind := K;
  Result.Session := S;
end;

{ TKRUIBridge }

constructor TKRUIBridge.Create;
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FPending := TList.Create;
end;

destructor TKRUIBridge.Destroy;
begin
  Shutdown;
  FPending.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKRUIBridge.Post(AEvent: TObject);
var
  NeedCall: Boolean;
begin
  FLock.Enter;
  try
    if FClosing then
    begin
      AEvent.Free;
      Exit;
    end;
    FPending.Add(AEvent);
    NeedCall := not FPosted;
    FPosted := True;
  finally
    FLock.Leave;
  end;
  if NeedCall then
    Application.QueueAsyncCall(@Drain, 0); // thread safe, wakes the main thread
end;

function TKRUIBridge.TakePending: TList;
begin
  FLock.Enter;
  try
    Result := FPending;
    FPending := TList.Create;
    FPosted := False;
  finally
    FLock.Leave;
  end;
end;

procedure TKRUIBridge.Drain(Data: PtrInt);
var
  L: TList;
  I: Integer;
begin
  L := TakePending;
  try
    for I := 0 to L.Count - 1 do
    begin
      try
        TKRUIEvent(L[I]).Execute;
      except
        on E: Exception do
          if Assigned(FOnLog) then FOnLog(_('errore interno dell''interfaccia: ') + E.Message);
      end;
      TKRUIEvent(L[I]).Free;
      L[I] := nil;
    end;
  finally
    for I := 0 to L.Count - 1 do TObject(L[I]).Free; // only after an unexpected exit
    L.Free;
  end;
end;

procedure TKRUIBridge.DropSessionEvents;
var
  L: TList;
  I: Integer;
  E: TKRUIEvent;
begin
  L := TakePending;
  try
    for I := 0 to L.Count - 1 do
    begin
      E := TKRUIEvent(L[I]);
      if (E.Kind = uekLog) and not FClosing and Assigned(FOnLog) then FOnLog(E.Text);
      E.Free;
    end;
  finally
    L.Free;
  end;
end;

procedure TKRUIBridge.Attach(AManager: TKRManager);
begin
  AManager.OnSessionAdded := @MgrAdded;
  AManager.OnSessionState := @MgrState;
  AManager.OnSessionFinished := @MgrFinished;
  AManager.OnApprovalRequest := @MgrApproval;
  AManager.OnLog := @MgrLog;
  AManager.OnRegistrationChanged := @MgrRegistration;
end;

procedure TKRUIBridge.Shutdown;
var
  L: TList;
  I: Integer;
begin
  if not Assigned(FLock) then Exit;
  FLock.Enter;
  try
    FClosing := True;
  finally
    FLock.Leave;
  end;
  L := TakePending;
  for I := 0 to L.Count - 1 do TObject(L[I]).Free;
  L.Free;
  Application.RemoveAsyncCalls(Self);
end;

procedure TKRUIBridge.MgrAdded(Sender: TKRManager; ASession: TKRSession);
begin
  Post(NewEvent(Self, uekAdded, ASession));
end;

procedure TKRUIBridge.MgrState(Sender: TKRManager; ASession: TKRSession; AOld, ANew: TKRSessionState);
var
  E: TKRUIEvent;
begin
  E := NewEvent(Self, uekState, ASession);
  E.OldState := AOld;
  E.NewState := ANew;
  Post(E);
end;

procedure TKRUIBridge.MgrFinished(Sender: TKRManager; ASession: TKRSession);
begin
  Post(NewEvent(Self, uekFinished, ASession));
end;

procedure TKRUIBridge.MgrApproval(Sender: TKRManager; ASession: TKRHostSession);
begin
  Post(NewEvent(Self, uekApproval, ASession));
end;

procedure TKRUIBridge.MgrLog(Sender: TKRManager; const AMessage: string);
var
  E: TKRUIEvent;
begin
  E := NewEvent(Self, uekLog, nil);
  E.Text := FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + AMessage;
  Post(E);
end;

procedure TKRUIBridge.MgrRegistration(Sender: TKRManager);
begin
  Post(NewEvent(Self, uekRegistration, nil));
end;

{ security files }

function KRUIDeviceKeyFile: string;
begin
  Result := KRUIConfigDir + 'device.key';
end;

function KRUIDevicePublicKeyFile: string;
begin
  Result := KRUIConfigDir + 'device.pub';
end;

function KRUIReadSecurityFiles(const AConfigFile: string): TKRUISecurityFiles;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(AConfigFile);
  try
    Result.CaPublicKey := Trim(Ini.ReadString('Security', 'CaPublicKey', ''));
    Result.Certificate := Trim(Ini.ReadString('Security', 'Certificate', ''));
    Result.PrivateKey := Trim(Ini.ReadString('Security', 'PrivateKey', ''));
    Result.RevocationList := Trim(Ini.ReadString('Security', 'RevocationList', ''));
  finally
    Ini.Free;
  end;
end;

procedure KRUIWriteSecurityFiles(const AConfigFile: string; const F: TKRUISecurityFiles);
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(AConfigFile);
  try
    Ini.WriteString('Security', 'CaPublicKey', F.CaPublicKey);
    Ini.WriteString('Security', 'Certificate', F.Certificate);
    Ini.WriteString('Security', 'PrivateKey', F.PrivateKey);
    Ini.WriteString('Security', 'RevocationList', F.RevocationList);
  finally
    Ini.Free;
  end;
end;

function ValidityText(const C: TKRCertificate): string;
begin
  Result := FormatDateTime('dd/mm/yyyy', UnixToDateTime(C.NotAfter));
end;

function LoadCommon(const F: TKRUISecurityFiles; out ACa, ACert, ARev: TBytes; out AStatus: string): Boolean;
begin
  Result := False;
  ACa := nil;
  ACert := nil;
  ARev := nil;
  if (F.CaPublicKey = '') or (F.Certificate = '') then
  begin
    AStatus := _('nessun certificato aziendale configurato');
    Exit;
  end;
  try
    ACa := KRLoadPublicKey(F.CaPublicKey);
    ACert := KRLoadBytes(F.Certificate);
    if F.RevocationList <> '' then
      ARev := KRLoadBytes(F.RevocationList);
    Result := True;
  except
    on E: Exception do
      AStatus := _('file di sicurezza non leggibili: ') + E.Message;
  end;
end;

function KRUILoadDeviceCredentials(const AConfigFile: string; out ACred: TKRCredentials;
  out ARevocation: TBytes; out ADeviceId, AStatus: string): Boolean;
var
  F: TKRUISecurityFiles;
  Priv, Pub, Ca, Cert: TBytes;
begin
  Result := False;
  ACred := Default(TKRCredentials);
  ARevocation := nil;
  ADeviceId := '';
  try
    Priv := KRLoadOrCreateDeviceKey(KRUIDeviceKeyFile, KRUIConfigDir + 'machine.secret', Pub);
    KRSavePublicKey(KRUIDevicePublicKeyFile, Pub);
    ADeviceId := KRDeviceIdFromPublicKey(Pub);
  except
    on E: Exception do
    begin
      AStatus := _('chiave del dispositivo non disponibile: ') + E.Message;
      Exit;
    end;
  end;
  F := KRUIReadSecurityFiles(AConfigFile);
  F.CaPublicKey := KRUIResolvePath(AConfigFile, F.CaPublicKey);
  F.Certificate := KRUIResolvePath(AConfigFile, F.Certificate);
  F.PrivateKey := KRUIResolvePath(AConfigFile, F.PrivateKey);
  F.RevocationList := KRUIResolvePath(AConfigFile, F.RevocationList);
  if not LoadCommon(F, Ca, Cert, ARevocation, AStatus) then Exit;
  try
    ACred := KRBuildCredentials(Ca, Cert, Priv, kckDevice, KRNowUnix);
    AStatus := Format(_('certificato %s valido fino al %s'), [ACred.Cert.SubjectId, ValidityText(ACred.Cert)]);
    Result := True;
  except
    on E: Exception do
      AStatus := _('certificato non utilizzabile: ') + E.Message;
  end;
  KRWipe(Priv);
end;

function KRUILoadOperatorCredentials(const AConfigFile: string; const APassword: string;
  out ACred: TKRCredentials; out ARevocation: TBytes; out AStatus: string): Boolean;
var
  F: TKRUISecurityFiles;
  Priv, Ca, Cert: TBytes;
begin
  Result := False;
  ACred := Default(TKRCredentials);
  F := KRUIReadSecurityFiles(AConfigFile);
  F.CaPublicKey := KRUIResolvePath(AConfigFile, F.CaPublicKey);
  F.Certificate := KRUIResolvePath(AConfigFile, F.Certificate);
  F.PrivateKey := KRUIResolvePath(AConfigFile, F.PrivateKey);
  F.RevocationList := KRUIResolvePath(AConfigFile, F.RevocationList);
  if not LoadCommon(F, Ca, Cert, ARevocation, AStatus) then Exit;
  if F.PrivateKey = '' then
  begin
    AStatus := _('chiave privata non configurata');
    Exit;
  end;
  try
    if not KRLoadProtectedKey(F.PrivateKey, KRBytesOf(APassword), Priv) then
    begin
      AStatus := _('password della chiave errata');
      Exit;
    end;
    ACred := KRBuildCredentials(Ca, Cert, Priv, kckOperator, KRNowUnix);
    AStatus := Format(_('%s (%s) - certificato valido fino al %s'), [ACred.Cert.DisplayName,
      KRUIRoleText(ACred.Cert.Role), ValidityText(ACred.Cert)]);
    Result := True;
  except
    on E: Exception do
      AStatus := _('credenziali non utilizzabili: ') + E.Message;
  end;
  KRWipe(Priv);
end;

{ texts }

function KRUIStateText(S: TKRSessionState): string;
begin
  case S of
    kssDisconnected:       Result := _('Non connesso');
    kssConnecting:         Result := _('Connessione in corso');
    kssAuthenticating:     Result := _('Autenticazione');
    kssWaitingForApproval: Result := _('In attesa di approvazione');
    kssConnected:          Result := _('Connesso');
    kssActive:             Result := _('Attiva');
    kssPaused:             Result := _('In pausa');
    kssReconnecting:       Result := _('Riconnessione in corso');
    kssClosing:            Result := _('Chiusura');
    kssClosed:             Result := _('Chiusa');
    kssError:              Result := _('Errore');
  else
    Result := '?';
  end;
end;

function KRUIPermissionText(P: TKRPermission): string;
begin
  case P of
    krpViewScreen:      Result := _('visualizzazione');
    krpControlMouse:    Result := _('mouse');
    krpControlKeyboard: Result := _('tastiera');
    krpUnattended:      Result := _('non presidiato');
    krpManageConfig:    Result := _('configurazione');
    krpFileTransfer:    Result := _('file');
  else
    Result := '?';
  end;
end;

function KRUIPermissionsText(P: TKRPermissions): string;
var
  X: TKRPermission;
begin
  Result := '';
  for X in P do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + KRUIPermissionText(X);
  end;
  if Result = '' then Result := _('nessuno');
end;

function KRUIReasonText(R: TKRCloseReason): string;
begin
  case R of
    kcrNone:                 Result := '';
    kcrLocalClose:           Result := _('chiusa da questo computer');
    kcrRemoteClose:          Result := _('chiusa dall''altro computer');
    kcrUserRejected:         Result := _('rifiutata dall''utente');
    kcrApprovalTimeout:      Result := _('nessuna risposta alla richiesta');
    kcrPolicyDenied:         Result := _('non consentita dalle regole');
    kcrAuthenticationFailed: Result := _('autenticazione fallita');
    kcrCertificateRevoked:   Result := _('credenziale revocata');
    kcrCertificateExpired:   Result := _('credenziale scaduta');
    kcrIncompatibleVersion:  Result := _('versione incompatibile');
    kcrTimeout:              Result := _('il computer remoto non risponde');
    kcrNetworkLost:          Result := _('connessione di rete persa');
    kcrProtocolError:        Result := _('errore di protocollo');
    kcrSecurityError:        Result := _('errore di sicurezza');
    kcrBusy:                 Result := _('computer occupato');
    kcrAdminRevoked:         Result := _('accesso revocato dall''amministratore');
    kcrReconnectExpired:     Result := _('riconnessione non riuscita in tempo');
    kcrShutdown:             Result := _('applicazione chiusa');
    kcrUserInterrupted:      Result := _('interrotta dall''utente del computer');
    kcrWrongPassword:        Result := _('password di accesso errata');
  else
    Result := '?';
  end;
end;

function KRUITransportText(T: TKRTransportKind): string;
begin
  case T of
    ktkUdpDirect: Result := _('UDP diretto');
    ktkTcpDirect: Result := _('TCP diretto');
    ktkRelay:     Result := 'relay';
  else
    Result := '-';
  end;
end;

function KRUIModeText(M: TKRSessionMode): string;
begin
  if M = ksmUnattended then Result := _('non presidiata') else Result := _('presidiata');
end;

function KRUIRoleText(R: TKRRole): string;
begin
  case R of
    krrViewer:        Result := _('Visualizzatore');
    krrOperator:      Result := _('Operatore');
    krrAdministrator: Result := _('Amministratore');
  else
    Result := '?';
  end;
end;

{ files }

function KRUIParam(const AName: string): string;
var
  I: Integer;
  P: string;
begin
  Result := '';
  for I := 1 to ParamCount do
  begin
    P := ParamStr(I);
    if Pos('--' + AName + '=', P) = 1 then
      Exit(Copy(P, Length(AName) + 4, MaxInt));
  end;
end;

function KRUIHasFlag(const AName: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if ParamStr(I) = '--' + AName then Exit(True);
end;

function KRUIAppIniFile: string;
begin
  Result := ExtractFilePath(ExpandFileName(ParamStr(0))) + 'config.ini';
end;

function KRUIAppSetting(const AKey: string): string;
var
  Ini: TIniFile;
begin
  Result := '';
  if not FileExists(KRUIAppIniFile) then Exit;
  Ini := TIniFile.Create(KRUIAppIniFile);
  try
    Result := Trim(Ini.ReadString('KorgRemote', AKey, ''));
  finally
    Ini.Free;
  end;
end;

{ %NAME% -> value of the environment variable NAME (Windows style, also on Unix) }
function ExpandVars(const S: string): string;
var
  I, J: Integer;
begin
  Result := '';
  I := 1;
  while I <= Length(S) do
  begin
    if S[I] = '%' then
    begin
      J := I + 1;
      while (J <= Length(S)) and (S[J] <> '%') do Inc(J);
      if (J <= Length(S)) and (J > I + 1) then
      begin
        Result := Result + SysUtils.GetEnvironmentVariable(Copy(S, I + 1, J - I - 1));
        I := J + 1;
        Continue;
      end;
    end;
    Result := Result + S[I];
    Inc(I);
  end;
end;

function KRUIConfigDir: string;
var
  Drive: string;
begin
  Result := KRUIParam('datadir');
  if Result = '' then Result := SysUtils.GetEnvironmentVariable('KR_DATA_DIR');
  if Result = '' then
  begin
    Result := ExpandVars(KRUIAppSetting('DataDir'));
    if Result <> '' then
      Result := KRUIResolvePath(KRUIAppIniFile, Result);
  end;
  if Result = '' then
  begin
    {$IFDEF WINDOWS}
    Drive := SysUtils.GetEnvironmentVariable('SystemDrive');
    if Drive = '' then Drive := 'C:';
    Result := IncludeTrailingPathDelimiter(Drive) + 'korgremote';
    {$ELSE}
    Drive := '';
    Result := SysUtils.GetEnvironmentVariable('XDG_CONFIG_HOME');
    if Result = '' then
      Result := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('HOME')) + '.config';
    Result := IncludeTrailingPathDelimiter(Result) + 'korgremote';
    {$ENDIF}
  end;
  Result := IncludeTrailingPathDelimiter(ExpandFileName(Result));
end;

function KRUISystemConfigDir: string;
begin
  {$IFDEF WINDOWS}
  Result := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('ProgramData')) + 'korgremote' + PathDelim;
  {$ELSE}
  Result := SysUtils.GetEnvironmentVariable('KR_SYSTEM_CONFIG_DIR'); // tests / non-standard installs
  if Result = '' then Result := '/etc/korgremote';
  Result := IncludeTrailingPathDelimiter(Result);
  {$ENDIF}
end;

function KRUIConfigFile(const AName: string): string;
var
  Sys: string;
  S: TMemoryStream;
begin
  Result := KRUIParam(AName + '-config');
  if Result = '' then
  begin
    Result := KRUIConfigDir + AName + '.ini';
    Sys := KRUISystemConfigDir + AName + '.ini';
    if not FileExists(Result) and FileExists(Sys) then
    begin
      ForceDirectories(ExtractFileDir(Result));
      S := TMemoryStream.Create;
      try
        try
          S.LoadFromFile(Sys);
          S.SaveToFile(Result);
        except
          // unreadable company file: the application starts with defaults
        end;
      finally
        S.Free;
      end;
    end;
  end;
  Result := ExpandFileName(Result);
  ForceDirectories(ExtractFileDir(Result));
end;

function KRUIResolvePath(const AConfigFile, APath: string): string;
begin
  Result := APath;
  if (Result = '') or (ExtractFileDrive(Result) <> '') or (Result[1] in ['/', '\']) then Exit;
  Result := ExpandFileName(ExtractFilePath(ExpandFileName(AConfigFile)) + Result);
end;

{$IFDEF UNIX}
var
  GInstanceFd: cint = -1;

function KRUISingleInstance(const AName: string): Boolean;
var
  F: string;
begin
  if GInstanceFd >= 0 then Exit(True);
  F := KRUIConfigFile(AName) + '.lock';  // per configuration (also with --config)
  ForceDirectories(ExtractFileDir(F));
  GInstanceFd := FpOpen(F, O_RDWR or O_CREAT, &600);
  if GInstanceFd < 0 then Exit(True); // cannot lock: do not prevent the start
  // not inherited by the programs started from here: they would keep the lock
  FpFcntl(GInstanceFd, F_SETFD, 1 { FD_CLOEXEC });
  Result := FpFlock(GInstanceFd, LOCK_EX or LOCK_NB) = 0;
  if not Result then
  begin
    FpClose(GInstanceFd);
    GInstanceFd := -1;
  end;
end;
{$ELSE}
var
  GInstanceMutex: THandle = 0;

function KRUISingleInstance(const AName: string): Boolean;
var
  N: string;
  I: Integer;
begin
  if GInstanceMutex <> 0 then Exit(True);
  // one per computer and data directory (C:\korgremote is shared by the
  // users of the computer: one device key, one host at a time)
  N := LowerCase(KRUIConfigFile(AName));
  for I := 1 to Length(N) do
    if N[I] in ['\', ':', '/'] then N[I] := '_';
  GInstanceMutex := CreateMutex(nil, True, PChar('Global\korgremote-' + N));
  if GInstanceMutex = 0 then
    GInstanceMutex := CreateMutex(nil, True, PChar('Local\korgremote-' + N));
  // read before any other call
  Result := (GInstanceMutex <> 0) and (GetLastError <> ERROR_ALREADY_EXISTS);
  if not Result and (GInstanceMutex <> 0) then
  begin
    // not ours: keeping it open would make a second attempt succeed
    CloseHandle(GInstanceMutex);
    GInstanceMutex := 0;
  end;
end;
{$ENDIF}

{$IFDEF WINDOWS}
const
  RUN_KEY = '\Software\Microsoft\Windows\CurrentVersion\Run';

function RunValueExists(ARoot: HKEY; AView: LongWord; const AAppId: string): Boolean;
var
  R: TRegistry;
begin
  R := TRegistry.Create(KEY_READ or AView);
  try
    R.RootKey := ARoot;
    Result := R.OpenKeyReadOnly(RUN_KEY) and R.ValueExists(AAppId);
  finally
    R.Free;
  end;
end;

function KRUIAutostartForEveryone(const AAppId: string): Boolean;
const
  VIEW_64 = $0100;  // KEY_WOW64_64KEY
  VIEW_32 = $0200;  // KEY_WOW64_32KEY
begin
  Result := RunValueExists(HKEY_LOCAL_MACHINE, VIEW_64, AAppId) or
    RunValueExists(HKEY_LOCAL_MACHINE, VIEW_32, AAppId);
end;

function KRUIAutostartEnabled(const AAppId: string): Boolean;
begin
  Result := RunValueExists(HKEY_CURRENT_USER, 0, AAppId) or KRUIAutostartForEveryone(AAppId);
end;

function KRUISetAutostart(const AAppId, ADisplayName, AExecutable, AArgs: string;
  AEnable: Boolean): Boolean;
var
  R: TRegistry;
begin
  Result := False;
  R := TRegistry.Create;
  try
    if not R.OpenKey(RUN_KEY, True) then Exit;
    if AEnable then
      R.WriteString(AAppId, '"' + AExecutable + '" ' + AArgs)
    else if R.ValueExists(AAppId) then
      R.DeleteValue(AAppId);
    Result := True;
  finally
    R.Free;
  end;
end;
{$ELSE}
function AutostartFile(const AAppId: string): string;
var
  Dir: string;
begin
  Dir := SysUtils.GetEnvironmentVariable('XDG_CONFIG_HOME');
  if Dir = '' then
    Dir := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('HOME')) + '.config';
  Result := IncludeTrailingPathDelimiter(Dir) + 'autostart' + PathDelim + AAppId + '.desktop';
end;

function SYSTEM_AUTOSTART_DIR: string;
begin
  Result := SysUtils.GetEnvironmentVariable('KR_SYSTEM_AUTOSTART_DIR'); // tests
  if Result = '' then Result := '/etc/xdg/autostart';
  Result := IncludeTrailingPathDelimiter(Result);
end;

function IsHiddenEntry(const F: string): Boolean;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    try
      SL.LoadFromFile(F);
    except
      Exit(False);
    end;
    Result := SL.IndexOf('Hidden=true') >= 0;
  finally
    SL.Free;
  end;
end;

{ The user entry (same file name) overrides the system one (XDG autostart
  specification): Hidden=true there disables the system entry for this user. }
function KRUIAutostartForEveryone(const AAppId: string): Boolean;
begin
  Result := False;
end;

function KRUIAutostartEnabled(const AAppId: string): Boolean;
var
  F: string;
begin
  F := AutostartFile(AAppId);
  if FileExists(F) then
    Result := not IsHiddenEntry(F)
  else
    Result := FileExists(SYSTEM_AUTOSTART_DIR + AAppId + '.desktop');
end;

function KRUISetAutostart(const AAppId, ADisplayName, AExecutable, AArgs: string;
  AEnable: Boolean): Boolean;
var
  SL: TStringList;
  F: string;
begin
  F := AutostartFile(AAppId);
  if FileExists(F) and not DeleteFile(F) then Exit(False);
  if AEnable = FileExists(SYSTEM_AUTOSTART_DIR + AAppId + '.desktop') then
    Exit(True);  // the system entry alone gives the wanted state
  ForceDirectories(ExtractFileDir(F));
  SL := TStringList.Create;
  try
    SL.Add('[Desktop Entry]');
    SL.Add('Type=Application');
    SL.Add('Name=' + ADisplayName);
    if not AEnable then SL.Add('Hidden=true');  // hides the system entry
    SL.Add('Exec="' + AExecutable + '" ' + AArgs);
    SL.Add('X-GNOME-Autostart-enabled=true');
    SL.Add('NoDisplay=false');
    try
      SL.SaveToFile(F);
      Result := True;
    except
      Result := False;
    end;
  finally
    SL.Free;
  end;
end;
{$ENDIF}

end.
