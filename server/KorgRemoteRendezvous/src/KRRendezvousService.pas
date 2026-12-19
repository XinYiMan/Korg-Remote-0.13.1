{ KorgRemoteRendezvous - the company rendezvous service (docs/ARCHITECTURE.md §4.5).

  Wraps TKorgRendezvousServer of KorgNetworkLibrary and adds:
  * registration authorization: a computer registering a stable id must
    prove it with its CA certificate and a fresh signature (KorgNetworkLibrary
    N1, KRVerifyRegistrationProof); revoked devices are refused; proofs
    cannot be replayed. Clients without a requested id (operators, and
    computers in development mode) get a random id;
  * lookup rate limit per requester (anti-scanning), lookups audited;
  * publication: revocation.krl / policy.krp dropped in PublishDirectory by
    the administration (signature checked here as well) are announced to
    every computer (N9) and retained for those registering later;
  * status: StatusDirectory/online.json (registered ids and library
    versions), and the server audit (JSON lines) next to it.
  No GUI: runs as a console program / systemd service. }
unit KRRendezvousService;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, SyncObjs, IniFiles, Generics.Collections,
  Korg.Network.Types, Korg.Network.Rendezvous,
  KRTypes, KRAudit, KRCrypto, KRCertificates, KRKeyStore, KRPolicy, KRProvisioningService;

type
  TKRRendezvousConfig = record
    TcpPort, UdpPort: Word;
    RelayHost: string;
    RelayPort: Word;
    CaPublicKeyFile: string;
    PublishDirectory: string;      // revocation.krl, policy.krp (optional)
    StatusDirectory: string;       // online.json + audit (optional)
    MaxLookupsPerMinute: Integer;  // per requester, 0 = unlimited
    ClientTtlSeconds: Integer;
    AuditRetentionDays: Integer;
    { automatic configuration of the computers (docs/PROVISIONING.md) }
    Provisioning: TKRProvisioningConfig;
    { 0.12.0: [Screen] ScalePercent = reduction of the image the computers
      transmit (10..100, 100 = full resolution), announced to every
      computer ('kr.settings') and re-read when the file changes }
    ScreenScalePercent: Integer;
    { 0.13.0: [Keyboard] Shortcuts = key combinations the operators may
      send (names of KRShortcutName; missing = all, empty = none).
      Announced and re-read like the previous one }
    Shortcuts: TKRShortcuts;
    { 0.13.1: [Computers] Autostart = 1: Korg Remote starts at every logon of
      the computers. Announced and re-read like the previous ones }
    Autostart: Boolean;
    ConfigFile: string;
  end;

  TKRRendezvousService = class;

  TKRServiceThread = class(TThread)
  private
    FOwner: TKRRendezvousService;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKRRendezvousService);
  end;

  TKRRendezvousService = class
  private
    FConfig: TKRRendezvousConfig;
    FServer: TKorgRendezvousServer;
    FCaPublic: TBytes;
    FNonces: TKRNonceCache;
    FRevocation: TKRRevocationList;
    FPolicySeq: QWord;
    FAudit: TKRAuditLog;
    FLock: TCriticalSection;
    FLookups: specialize TDictionary<string, specialize TList<QWord>>;
    FThread: TKRServiceThread;
    FCrlTime, FPolicyTime: LongInt;
    FConfigTime: LongInt;
    FSettingsText: string;          // last 'kr.settings' announced
    FLastStatus: QWord;
    FOnLog: TKorgLogEvent;
    FAccepted, FRefused: Integer;
    FProvisioning: TKRProvisioningService;
    procedure Log(const S: string);
    procedure ProvisioningLog(const S: string);
    procedure ServerLog(Sender: TObject; const MessageText: string);
    procedure AuthorizeRegistration(Sender: TObject; const ARequestedClientId: string;
      const AAuthData: TBytes; const APeerIP: string; var AAllow: Boolean; var AReason: string);
    procedure AuthorizeLookup(Sender: TObject; const ARequesterId, ATargetId: string;
      var AAllow: Boolean; var AReason: string);
    procedure CheckPublications;
    procedure WriteStatus;
  public
    constructor Create(const AConfig: TKRRendezvousConfig);
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    { Periodic work (publications, status); called by the internal thread. }
    procedure Step;
    property Server: TKorgRendezvousServer read FServer;
    property Revocation: TKRRevocationList read FRevocation;
    property Provisioning: TKRProvisioningService read FProvisioning;
    property Accepted: Integer read FAccepted;
    property Refused: Integer read FRefused;
    property OnLog: TKorgLogEvent read FOnLog write FOnLog;
  end;

function KRDefaultRendezvousConfig: TKRRendezvousConfig;
function KRLoadRendezvousConfig(const AFileName: string): TKRRendezvousConfig;

implementation

function KRDefaultRendezvousConfig: TKRRendezvousConfig;
begin
  Result := Default(TKRRendezvousConfig);
  Result.TcpPort := KORG_DEFAULT_RENDEZVOUS_TCP_PORT;
  Result.UdpPort := KORG_DEFAULT_RENDEZVOUS_UDP_PORT;
  Result.RelayHost := '127.0.0.1';
  Result.RelayPort := KORG_DEFAULT_RELAY_TCP_PORT;
  Result.MaxLookupsPerMinute := 30;
  Result.ClientTtlSeconds := KORG_CLIENT_TTL_SECONDS;
  Result.AuditRetentionDays := 365;
  Result.Provisioning := KRDefaultProvisioningConfig;
  Result.ScreenScalePercent := 100;
  Result.Shortcuts := KR_ALL_SHORTCUTS;
end;

function ReadShortcuts(Ini: TCustomIniFile): TKRShortcuts;
begin
  if Ini.ValueExists('Keyboard', 'Shortcuts') then
    Result := KRShortcutsFromText(Ini.ReadString('Keyboard', 'Shortcuts', ''))
  else
    Result := KR_ALL_SHORTCUTS;
end;

function ReadAutostart(Ini: TCustomIniFile): Boolean;
begin
  Result := Ini.ReadBool('Computers', 'Autostart', False);
end;

function ReadScreenScale(Ini: TCustomIniFile): Integer;
begin
  Result := Ini.ReadInteger('Screen', 'ScalePercent', 100);
  if Result < 10 then Result := 10;
  if Result > 100 then Result := 100;
end;

function KRLoadRendezvousConfig(const AFileName: string): TKRRendezvousConfig;
var
  Ini: TIniFile;
begin
  Result := KRDefaultRendezvousConfig;
  if not FileExists(AFileName) then
    raise Exception.Create('configuration not found: ' + AFileName);
  Ini := TIniFile.Create(AFileName);
  try
    Result.TcpPort := Ini.ReadInteger('Rendezvous', 'TcpPort', Result.TcpPort);
    Result.UdpPort := Ini.ReadInteger('Rendezvous', 'UdpPort', Result.UdpPort);
    Result.RelayHost := Ini.ReadString('Relay', 'Host', Result.RelayHost);
    Result.RelayPort := Ini.ReadInteger('Relay', 'Port', Result.RelayPort);
    Result.CaPublicKeyFile := Ini.ReadString('Security', 'CaPublicKey', '');
    Result.PublishDirectory := Ini.ReadString('Security', 'PublishDirectory', '');
    Result.StatusDirectory := Ini.ReadString('Status', 'Directory', '');
    Result.MaxLookupsPerMinute := Ini.ReadInteger('Limits', 'MaxLookupsPerMinute', Result.MaxLookupsPerMinute);
    Result.ClientTtlSeconds := Ini.ReadInteger('Limits', 'ClientTtlSeconds', Result.ClientTtlSeconds);
    Result.AuditRetentionDays := Ini.ReadInteger('Status', 'AuditRetentionDays', Result.AuditRetentionDays);
    Result.Provisioning := KRLoadProvisioningConfig(Ini, AFileName);
    Result.Provisioning.RendezvousTcpPort := Result.TcpPort;
    Result.Provisioning.RendezvousUdpPort := Result.UdpPort;
    Result.ScreenScalePercent := ReadScreenScale(Ini);
    Result.Shortcuts := ReadShortcuts(Ini);
    Result.Autostart := ReadAutostart(Ini);
    Result.ConfigFile := ExpandFileName(AFileName);
  finally
    Ini.Free;
  end;
  if (Result.ClientTtlSeconds < 10) or (Result.ClientTtlSeconds > 3600) then
    raise Exception.Create('ClientTtlSeconds outside 10..3600');
end;

{ TKRServiceThread }

constructor TKRServiceThread.Create(AOwner: TKRRendezvousService);
begin
  FOwner := AOwner;
  inherited Create(False);
end;

procedure TKRServiceThread.Execute;
var
  I: Integer;
begin
  while not Terminated do
  begin
    try
      FOwner.Step;
    except
      on E: Exception do FOwner.Log('service: ' + E.Message);
    end;
    for I := 1 to 10 do
      if not Terminated then Sleep(100);
  end;
end;

{ TKRRendezvousService }

constructor TKRRendezvousService.Create(const AConfig: TKRRendezvousConfig);
begin
  inherited Create;
  FConfig := AConfig;
  if FConfig.CaPublicKeyFile = '' then
    raise Exception.Create('CaPublicKey is required: computers prove their id with their certificate');
  FCaPublic := KRLoadPublicKey(FConfig.CaPublicKeyFile);
  FLock := TCriticalSection.Create;
  FNonces := TKRNonceCache.Create;
  FRevocation := TKRRevocationList.Create;
  FLookups := specialize TDictionary<string, specialize TList<QWord>>.Create;
  FAudit := TKRAuditLog.Create(FConfig.StatusDirectory, FConfig.AuditRetentionDays, 'rendezvous');
  FServer := TKorgRendezvousServer.Create(FConfig.TcpPort, FConfig.UdpPort);
  FServer.RelayHost := FConfig.RelayHost;
  FServer.RelayPort := FConfig.RelayPort;
  FServer.ClientTtlSeconds := FConfig.ClientTtlSeconds;
  FServer.OnAuthorizeRegistration := @AuthorizeRegistration;
  FServer.OnAuthorizeLookup := @AuthorizeLookup;
  FServer.OnLog := @ServerLog;
end;

destructor TKRRendezvousService.Destroy;
var
  L: specialize TList<QWord>;
begin
  Stop;
  FServer.Free;
  for L in FLookups.Values do L.Free;
  FLookups.Free;
  FRevocation.Free;
  FNonces.Free;
  FAudit.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKRRendezvousService.Log(const S: string);
begin
  if Assigned(FOnLog) then FOnLog(Self, S);
end;

procedure TKRRendezvousService.ServerLog(Sender: TObject; const MessageText: string);
begin
  Log(MessageText);
end;

procedure TKRRendezvousService.ProvisioningLog(const S: string);
begin
  Log(S);
end;

procedure TKRRendezvousService.Start;
begin
  // publications first: computers registering right away get them
  CheckPublications;
  FServer.Start;
  if FConfig.Provisioning.Enabled then
  begin
    FProvisioning := TKRProvisioningService.Create(FConfig.Provisioning, FCaPublic, FRevocation);
    FProvisioning.OnLog := @ProvisioningLog;
    try
      FProvisioning.Start;
    except
      on E: Exception do
      begin
        Log('provisioning not started: ' + E.Message);
        FreeAndNil(FProvisioning);
      end;
    end;
  end;
  FAudit.Add(kaeServiceStart, Format('rendezvous TCP %d UDP %d, relay %s:%d',
    [FConfig.TcpPort, FConfig.UdpPort, FConfig.RelayHost, FConfig.RelayPort]));
  FThread := TKRServiceThread.Create(Self);
end;

procedure TKRRendezvousService.Stop;
begin
  if Assigned(FThread) then
  begin
    FThread.Terminate;
    FThread.WaitFor;
    FreeAndNil(FThread);
    FreeAndNil(FProvisioning);
    FServer.Stop;
    FAudit.Add(kaeServiceStop, '');
  end;
end;

procedure TKRRendezvousService.Step;
begin
  CheckPublications;
  if GetTickCount64 - FLastStatus >= 10000 then
  begin
    FLastStatus := GetTickCount64;
    WriteStatus;
  end;
end;

procedure TKRRendezvousService.AuthorizeRegistration(Sender: TObject; const ARequestedClientId: string;
  const AAuthData: TBytes; const APeerIP: string; var AAllow: Boolean; var AReason: string);
var
  D: string;
begin
  if ARequestedClientId = '' then
  begin
    AAllow := True; // random id: operators, or computers without certificate
    Exit;
  end;
  AAllow := KRVerifyRegistrationProof(AAuthData, ARequestedClientId, FCaPublic, KRNowUnix * 1000,
    FRevocation, FNonces, D);
  AReason := D;
  if AAllow then
  begin
    InterLockedIncrement(FAccepted);
    FAudit.Add(kaeRegistered, '', ARequestedClientId, '', [], '', 'from ' + APeerIP);
  end
  else
  begin
    InterLockedIncrement(FRefused);
    FAudit.Add(kaeRegistrationFailed, '', ARequestedClientId, '', [], D, 'from ' + APeerIP);
    Log(Format('registration of %s from %s refused: %s', [ARequestedClientId, APeerIP, D]));
  end;
end;

procedure TKRRendezvousService.AuthorizeLookup(Sender: TObject; const ARequesterId, ATargetId: string;
  var AAllow: Boolean; var AReason: string);
var
  L: specialize TList<QWord>;
  Now64: QWord;
begin
  AAllow := True;
  if FConfig.MaxLookupsPerMinute > 0 then
  begin
    Now64 := GetTickCount64;
    FLock.Enter;
    try
      if not FLookups.TryGetValue(ARequesterId, L) then
      begin
        L := specialize TList<QWord>.Create;
        FLookups.Add(ARequesterId, L);
      end;
      while (L.Count > 0) and (Now64 - L[0] > 60000) do L.Delete(0);
      if L.Count >= FConfig.MaxLookupsPerMinute then
        AAllow := False
      else
        L.Add(Now64);
    finally
      FLock.Leave;
    end;
  end;
  if AAllow then
    FAudit.Add(kaePeerLookup, '', ATargetId, '', [], '', 'requested by ' + ARequesterId)
  else
  begin
    AReason := 'too many lookups, retry later';
    FAudit.Add(kaeLookupRefused, '', ATargetId, '', [], 'rate limit', 'requested by ' + ARequesterId);
  end;
end;

procedure TKRRendezvousService.CheckPublications;
var
  F, Reason, Txt: string;
  T: LongInt;
  Raw: TBytes;
  Seq: QWord;
  At: Int64;
  Rules: TKRPolicyRules;
  Ini: TIniFile;
begin
  // settings for every computer: at start, then whenever rendezvous.ini changes
  if FConfig.ConfigFile <> '' then
  begin
    T := FileAge(FConfig.ConfigFile);
    if (T <> -1) and (T <> FConfigTime) then
    begin
      FConfigTime := T;
      try
        Ini := TIniFile.Create(FConfig.ConfigFile);
        try
          FConfig.ScreenScalePercent := ReadScreenScale(Ini);
          FConfig.Shortcuts := ReadShortcuts(Ini);
          FConfig.Autostart := ReadAutostart(Ini);
        finally
          Ini.Free;
        end;
      except
        on E: Exception do Log('settings not re-read: ' + E.Message);
      end;
    end;
  end;
  Txt := KR_SETTING_SCREEN_SCALE + '=' + IntToStr(FConfig.ScreenScalePercent) + #10 +
    KR_SETTING_SHORTCUTS + '=' + KRShortcutsToText(FConfig.Shortcuts) + #10 +
    KR_SETTING_AUTOSTART + '=' + BoolToStr(FConfig.Autostart, '1', '0') + #10;
  if Txt <> FSettingsText then
  begin
    FSettingsText := Txt;
    FServer.Announce(KR_TOPIC_SETTINGS, TEncoding.UTF8.GetBytes(Txt));
    Log(Format('settings announced: screen at %d %%, start at logon: %s, key combinations: %s',
      [FConfig.ScreenScalePercent, BoolToStr(FConfig.Autostart, 'always', 'user''s choice'),
       KRShortcutsToText(FConfig.Shortcuts)]));
  end;
  if FConfig.PublishDirectory = '' then Exit;
  F := IncludeTrailingPathDelimiter(FConfig.PublishDirectory) + 'revocation.krl';
  T := FileAge(F);
  if (T <> -1) and (T <> FCrlTime) then
  begin
    FCrlTime := T;
    Raw := KRLoadBytes(F);
    if FRevocation.Update(Raw, FCaPublic, Reason) then
    begin
      FServer.Announce('kr.crl', Raw);
      FAudit.Add(kaeDocumentPublished, Format('revocation list %d (%d certificates)',
        [FRevocation.Sequence, FRevocation.Count]));
      Log(Format('revocation list %d published', [FRevocation.Sequence]));
    end
    else
      Log('revocation list not published: ' + Reason);
  end;
  F := IncludeTrailingPathDelimiter(FConfig.PublishDirectory) + 'policy.krp';
  T := FileAge(F);
  if (T <> -1) and (T <> FPolicyTime) then
  begin
    FPolicyTime := T;
    Raw := KRLoadBytes(F);
    if KRDecodePolicy(Raw, FCaPublic, Seq, At, Rules, Reason) and (Seq > FPolicySeq) then
    begin
      FPolicySeq := Seq;
      FServer.Announce('kr.policy', Raw);
      FAudit.Add(kaeDocumentPublished, Format('policy %d (%d rules)', [Seq, Length(Rules)]));
      Log(Format('policy %d published', [Seq]));
    end
    else
      Log('policy not published: ' + IfThen(Reason <> '', Reason, 'not newer'));
  end;
end;

procedure TKRRendezvousService.WriteStatus;
var
  Ids: TStringArray;
  SL: TStringList;
  I: Integer;
  Sep: string;
begin
  if FConfig.StatusDirectory = '' then Exit;
  Ids := FServer.RegisteredIds;
  SL := TStringList.Create;
  try
    SL.Add('{');
    SL.Add(Format('  "time": "%s",', [FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now)]));
    SL.Add(Format('  "revocationSequence": %d,', [FRevocation.Sequence]));
    SL.Add(Format('  "policySequence": %d,', [FPolicySeq]));
    SL.Add('  "clients": [');
    for I := 0 to High(Ids) do
    begin
      if I < High(Ids) then Sep := ',' else Sep := '';
      SL.Add(Format('    {"id": "%s", "version": "%s", "certified": %s}%s',
        [KRJsonEscape(Ids[I], 64), KRJsonEscape(FServer.ClientVersionOf(Ids[I]), 32),
         BoolToStr(KRIsValidDeviceId(Ids[I]), 'true', 'false'), Sep]));
    end;
    SL.Add('  ]');
    SL.Add('}');
    ForceDirectories(FConfig.StatusDirectory);
    SL.SaveToFile(IncludeTrailingPathDelimiter(FConfig.StatusDirectory) + 'online.json.tmp');
    {$IFDEF WINDOWS}
    DeleteFile(IncludeTrailingPathDelimiter(FConfig.StatusDirectory) + 'online.json');
    {$ENDIF}
    RenameFile(IncludeTrailingPathDelimiter(FConfig.StatusDirectory) + 'online.json.tmp',
      IncludeTrailingPathDelimiter(FConfig.StatusDirectory) + 'online.json');
  finally
    SL.Free;
  end;
end;

end.
