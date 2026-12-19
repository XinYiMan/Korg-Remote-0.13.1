{ KorgRemoteCommon - configuration of the Korg Remote applications.

  Stored as an INI file (FCL IniFiles, no LCL). Every value read from disk
  is validated: out-of-range values fall back to the default and are
  reported in Warnings, so a damaged file never produces an unusable
  configuration. Security decisions (who may connect, unattended access)
  are NOT taken from this file: they come from the signed policy of the
  company CA (docs/ARCHITECTURE.md §7.3). The local flags here can only
  restrict further. }
unit KRConfig;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, IniFiles, KRTypes;

type
  TKRQualityProfile = (kqpAuto, kqpSpeed, kqpQuality);
  { paths tried for a session: auto = UDP direct, TCP direct, relay;
    tcp = no UDP (networks that block it); relay = always through the relay }
  TKRTransportMode = (ktmAuto, ktmTcp, ktmRelay);

  TKRConfig = record
    { servers }
    RendezvousHost: string;
    RendezvousTcpPort: Word;
    RendezvousUdpPort: Word;
    { local TCP port for direct inbound connections (0 = automatic) }
    LocalTcpPort: Word;
    Transport: TKRTransportMode;   // [Server] Transport = auto | tcp | relay
    { sessions }
    HandshakeTimeoutMs: LongWord;
    ApprovalTimeoutSec: LongWord;
    ReconnectWindowSec: LongWord;
    HeartbeatIntervalMs: LongWord;
    HeartbeatTimeoutMs: LongWord;
    MaxSessions: LongWord;             // client: open sessions; host: viewers
    MaxControllingSessions: LongWord;  // host: sessions with input at the same time
    { screen }
    QualityProfile: TKRQualityProfile;
    MaxFps: LongWord;
    { host-side local restrictions (can only restrict the signed policy) }
    AllowAttended: Boolean;
    AllowUnattended: Boolean;
    AllowFileTransfer: Boolean;        // 0.13.0: default True
    { security: development mode WITHOUT encryption and WITHOUT verified
      identities (phase 4 only, before KorgRemoteSecurity). Never enable
      outside a test laboratory. Default False. }
    AllowInsecureDevelopment: Boolean;
    { logging }
    LogDirectory: string;
    AuditRetentionDays: LongWord;
    DiagnosticLog: Boolean;
  end;

const
  KR_DEFAULT_RENDEZVOUS_TCP_PORT = 5900;  // same defaults as KorgNetworkLibrary
  KR_DEFAULT_RENDEZVOUS_UDP_PORT = 5901;

function KRDefaultConfig: TKRConfig;
{ Loads AFileName (missing file = defaults). AWarnings receives one line per
  value that was invalid and replaced by its default. }
function KRLoadConfig(const AFileName: string; AWarnings: TStrings): TKRConfig;
procedure KRSaveConfig(const AFileName: string; const AConfig: TKRConfig);
{ Checks the whole record; returns False with the first problem. }
function KRValidateConfig(const AConfig: TKRConfig; out AError: string): Boolean;
function KRQualityProfileName(P: TKRQualityProfile): string;

implementation

const
  SEC_SERVER = 'Server';
  SEC_SESSION = 'Session';
  SEC_SCREEN = 'Screen';
  SEC_HOST = 'Host';
  SEC_LOG = 'Log';
  SEC_SECURITY = 'Security';

function KRDefaultConfig: TKRConfig;
begin
  Result := Default(TKRConfig);
  Result.RendezvousHost := '';
  Result.RendezvousTcpPort := KR_DEFAULT_RENDEZVOUS_TCP_PORT;
  Result.RendezvousUdpPort := KR_DEFAULT_RENDEZVOUS_UDP_PORT;
  Result.LocalTcpPort := 0;
  Result.HandshakeTimeoutMs := 15000;
  Result.ApprovalTimeoutSec := 60;
  Result.ReconnectWindowSec := 60;
  Result.HeartbeatIntervalMs := 3000;
  Result.HeartbeatTimeoutMs := 12000;
  Result.MaxSessions := 8;
  Result.MaxControllingSessions := 1;
  Result.QualityProfile := kqpAuto;
  Result.MaxFps := 30;
  Result.AllowAttended := True;
  Result.AllowUnattended := False; // must be enabled explicitly
  Result.AllowFileTransfer := True;
  Result.AllowInsecureDevelopment := False;
  Result.LogDirectory := '';
  Result.AuditRetentionDays := 180;
  Result.DiagnosticLog := False;
end;

function KRQualityProfileName(P: TKRQualityProfile): string;
begin
  case P of
    kqpSpeed:   Result := 'speed';
    kqpQuality: Result := 'quality';
  else
    Result := 'auto';
  end;
end;

function KRValidateConfig(const AConfig: TKRConfig; out AError: string): Boolean;

  function Fail(const S: string): Boolean;
  begin
    AError := S;
    Result := False;
  end;

begin
  AError := '';
  with AConfig do
  begin
    if Length(RendezvousHost) > 253 then Exit(Fail('RendezvousHost too long'));
    if RendezvousTcpPort = 0 then Exit(Fail('RendezvousTcpPort must not be 0'));
    if RendezvousUdpPort = 0 then Exit(Fail('RendezvousUdpPort must not be 0'));
    if (HandshakeTimeoutMs < 1000) or (HandshakeTimeoutMs > 120000) then
      Exit(Fail('HandshakeTimeoutMs outside 1000..120000'));
    if (ApprovalTimeoutSec < 5) or (ApprovalTimeoutSec > 600) then
      Exit(Fail('ApprovalTimeoutSec outside 5..600'));
    if ReconnectWindowSec > 3600 then Exit(Fail('ReconnectWindowSec above 3600'));
    if (HeartbeatIntervalMs < 500) or (HeartbeatIntervalMs > 60000) then
      Exit(Fail('HeartbeatIntervalMs outside 500..60000'));
    if HeartbeatTimeoutMs < 2 * HeartbeatIntervalMs then
      Exit(Fail('HeartbeatTimeoutMs must be at least twice HeartbeatIntervalMs'));
    if HeartbeatTimeoutMs > 300000 then Exit(Fail('HeartbeatTimeoutMs above 300000'));
    if (MaxSessions < 1) or (MaxSessions > 64) then Exit(Fail('MaxSessions outside 1..64'));
    if MaxControllingSessions > MaxSessions then
      Exit(Fail('MaxControllingSessions above MaxSessions'));
    if (MaxFps < 1) or (MaxFps > 60) then Exit(Fail('MaxFps outside 1..60'));
    if (AuditRetentionDays < 1) or (AuditRetentionDays > 3650) then
      Exit(Fail('AuditRetentionDays outside 1..3650'));
  end;
  Result := True;
end;

function KRLoadConfig(const AFileName: string; AWarnings: TStrings): TKRConfig;
var
  Ini: TIniFile;
  D: TKRConfig;

  procedure Warn(const S: string);
  begin
    if Assigned(AWarnings) then AWarnings.Add(S);
  end;

  function ReadU(const Sec, Key: string; ADefault, AMin, AMax: Int64): Int64;
  var
    S: string;
    V: Int64;
  begin
    S := Trim(Ini.ReadString(Sec, Key, ''));
    if S = '' then Exit(ADefault);
    if not TryStrToInt64(S, V) or (V < AMin) or (V > AMax) then
    begin
      Warn(Format('[%s] %s = "%s" invalid, default %d used', [Sec, Key, S, ADefault]));
      Exit(ADefault);
    end;
    Result := V;
  end;

  function ReadB(const Sec, Key: string; ADefault: Boolean): Boolean;
  var
    S: string;
  begin
    S := LowerCase(Trim(Ini.ReadString(Sec, Key, '')));
    if S = '' then Exit(ADefault);
    if (S = '1') or (S = 'true') or (S = 'yes') then Exit(True);
    if (S = '0') or (S = 'false') or (S = 'no') then Exit(False);
    Warn(Format('[%s] %s = "%s" invalid, default used', [Sec, Key, S]));
    Result := ADefault;
  end;

var
  Q, Err: string;
begin
  D := KRDefaultConfig;
  Result := D;
  if not FileExists(AFileName) then Exit;
  Ini := TIniFile.Create(AFileName);
  try
    Result.RendezvousHost := Trim(Ini.ReadString(SEC_SERVER, 'RendezvousHost', D.RendezvousHost));
    Result.RendezvousTcpPort := ReadU(SEC_SERVER, 'RendezvousTcpPort', D.RendezvousTcpPort, 1, 65535);
    Result.RendezvousUdpPort := ReadU(SEC_SERVER, 'RendezvousUdpPort', D.RendezvousUdpPort, 1, 65535);
    Result.LocalTcpPort := ReadU(SEC_SERVER, 'LocalTcpPort', D.LocalTcpPort, 0, 65535);
    Q := LowerCase(Trim(Ini.ReadString(SEC_SERVER, 'Transport', 'auto')));
    if Q = 'tcp' then Result.Transport := ktmTcp
    else if Q = 'relay' then Result.Transport := ktmRelay
    else
    begin
      if Q <> 'auto' then
        Warn(Format('[%s] Transport = "%s" invalid, auto used', [SEC_SERVER, Q]));
      Result.Transport := ktmAuto;
    end;

    Result.HandshakeTimeoutMs := ReadU(SEC_SESSION, 'HandshakeTimeoutMs', D.HandshakeTimeoutMs, 1000, 120000);
    Result.ApprovalTimeoutSec := ReadU(SEC_SESSION, 'ApprovalTimeoutSec', D.ApprovalTimeoutSec, 5, 600);
    Result.ReconnectWindowSec := ReadU(SEC_SESSION, 'ReconnectWindowSec', D.ReconnectWindowSec, 0, 3600);
    Result.HeartbeatIntervalMs := ReadU(SEC_SESSION, 'HeartbeatIntervalMs', D.HeartbeatIntervalMs, 500, 60000);
    Result.HeartbeatTimeoutMs := ReadU(SEC_SESSION, 'HeartbeatTimeoutMs', D.HeartbeatTimeoutMs, 1000, 300000);
    Result.MaxSessions := ReadU(SEC_SESSION, 'MaxSessions', D.MaxSessions, 1, 64);
    Result.MaxControllingSessions := ReadU(SEC_SESSION, 'MaxControllingSessions',
      D.MaxControllingSessions, 0, 64);

    Q := LowerCase(Trim(Ini.ReadString(SEC_SCREEN, 'QualityProfile', 'auto')));
    if Q = 'speed' then Result.QualityProfile := kqpSpeed
    else if Q = 'quality' then Result.QualityProfile := kqpQuality
    else
    begin
      if Q <> 'auto' then
        Warn(Format('[%s] QualityProfile = "%s" invalid, auto used', [SEC_SCREEN, Q]));
      Result.QualityProfile := kqpAuto;
    end;
    Result.MaxFps := ReadU(SEC_SCREEN, 'MaxFps', D.MaxFps, 1, 60);

    Result.AllowAttended := ReadB(SEC_HOST, 'AllowAttended', D.AllowAttended);
    Result.AllowUnattended := ReadB(SEC_HOST, 'AllowUnattended', D.AllowUnattended);
    Result.AllowFileTransfer := ReadB(SEC_HOST, 'AllowFileTransfer', D.AllowFileTransfer);

    Result.AllowInsecureDevelopment := ReadB(SEC_SECURITY, 'AllowInsecureDevelopment',
      D.AllowInsecureDevelopment);
    Result.LogDirectory := Trim(Ini.ReadString(SEC_LOG, 'Directory', D.LogDirectory));
    Result.AuditRetentionDays := ReadU(SEC_LOG, 'AuditRetentionDays', D.AuditRetentionDays, 1, 3650);
    Result.DiagnosticLog := ReadB(SEC_LOG, 'Diagnostic', D.DiagnosticLog);
  finally
    Ini.Free;
  end;

  // cross-field rules: fall back to defaults for the related values
  if Result.HeartbeatTimeoutMs < 2 * Result.HeartbeatIntervalMs then
  begin
    Warn('HeartbeatTimeoutMs below twice HeartbeatIntervalMs: defaults used for both');
    Result.HeartbeatIntervalMs := D.HeartbeatIntervalMs;
    Result.HeartbeatTimeoutMs := D.HeartbeatTimeoutMs;
  end;
  if Result.MaxControllingSessions > Result.MaxSessions then
  begin
    Warn('MaxControllingSessions above MaxSessions: reduced');
    Result.MaxControllingSessions := Result.MaxSessions;
  end;
  if not KRValidateConfig(Result, Err) then
  begin
    Warn('configuration invalid (' + Err + '): defaults used');
    Result := D;
  end;
end;

procedure KRSaveConfig(const AFileName: string; const AConfig: TKRConfig);
var
  Ini: TIniFile;
  Dir: string;
begin
  Dir := ExtractFileDir(AFileName);
  if (Dir <> '') and not DirectoryExists(Dir) then
    ForceDirectories(Dir);
  Ini := TIniFile.Create(AFileName);
  try
    Ini.WriteString(SEC_SERVER, 'RendezvousHost', AConfig.RendezvousHost);
    Ini.WriteInteger(SEC_SERVER, 'RendezvousTcpPort', AConfig.RendezvousTcpPort);
    Ini.WriteInteger(SEC_SERVER, 'RendezvousUdpPort', AConfig.RendezvousUdpPort);
    Ini.WriteInteger(SEC_SERVER, 'LocalTcpPort', AConfig.LocalTcpPort);
    case AConfig.Transport of
      ktmTcp: Ini.WriteString(SEC_SERVER, 'Transport', 'tcp');
      ktmRelay: Ini.WriteString(SEC_SERVER, 'Transport', 'relay');
    else
      Ini.WriteString(SEC_SERVER, 'Transport', 'auto');
    end;
    Ini.WriteString(SEC_SESSION, 'HandshakeTimeoutMs', IntToStr(AConfig.HandshakeTimeoutMs));
    Ini.WriteString(SEC_SESSION, 'ApprovalTimeoutSec', IntToStr(AConfig.ApprovalTimeoutSec));
    Ini.WriteString(SEC_SESSION, 'ReconnectWindowSec', IntToStr(AConfig.ReconnectWindowSec));
    Ini.WriteString(SEC_SESSION, 'HeartbeatIntervalMs', IntToStr(AConfig.HeartbeatIntervalMs));
    Ini.WriteString(SEC_SESSION, 'HeartbeatTimeoutMs', IntToStr(AConfig.HeartbeatTimeoutMs));
    Ini.WriteString(SEC_SESSION, 'MaxSessions', IntToStr(AConfig.MaxSessions));
    Ini.WriteString(SEC_SESSION, 'MaxControllingSessions', IntToStr(AConfig.MaxControllingSessions));
    Ini.WriteString(SEC_SCREEN, 'QualityProfile', KRQualityProfileName(AConfig.QualityProfile));
    Ini.WriteString(SEC_SCREEN, 'MaxFps', IntToStr(AConfig.MaxFps));
    Ini.WriteBool(SEC_HOST, 'AllowAttended', AConfig.AllowAttended);
    Ini.WriteBool(SEC_HOST, 'AllowUnattended', AConfig.AllowUnattended);
    Ini.WriteBool(SEC_HOST, 'AllowFileTransfer', AConfig.AllowFileTransfer);
    Ini.WriteBool(SEC_SECURITY, 'AllowInsecureDevelopment', AConfig.AllowInsecureDevelopment);
    Ini.WriteString(SEC_LOG, 'Directory', AConfig.LogDirectory);
    Ini.WriteString(SEC_LOG, 'AuditRetentionDays', IntToStr(AConfig.AuditRetentionDays));
    Ini.WriteBool(SEC_LOG, 'Diagnostic', AConfig.DiagnosticLog);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
end;

end.
