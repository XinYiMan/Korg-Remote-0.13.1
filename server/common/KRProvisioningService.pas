{ KorgRemote server - automatic configuration of the computers
  (docs/PROVISIONING.md). Runs inside the rendezvous service.

  * UDP discovery (default port 5904): a computer of the LAN sends
    "KR-DISCOVER 1" in broadcast; every server answers with its name, the
    address and port of this service and the fingerprint of its CA.
  * HTTP (default port 5903), plain text UTF-8:
      GET  /kr/v1/config          everything a computer needs: rendezvous
                                  address and ports, transport, CA public key,
                                  default host options, enrollment mode
      POST /kr/v1/enroll          signed enrollment request (KRProvisioning);
                                  answer: issued (with the certificate) /
                                  pending / rejected / disabled. Asking again
                                  with the same key is the way to poll.
      GET  /kr/v1/revocation.krl  last revocation list (binary)
  The configuration is public information (no secrets): its authenticity is
  given by the CA fingerprint, that the computers can pin (config.ini). }
unit KRProvisioningService;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, IniFiles, Generics.Collections,
  IdGlobal, IdContext, IdCustomHTTPServer, IdHTTPServer, IdUDPServer, IdSocketHandle,
  KRTypes, KRCrypto, KRCertificates, KRKeyStore, KRAuthority, KRProvisioning;

type
  TKRProvisioningConfig = record
    Enabled: Boolean;
    Port: Word;                // HTTP, 0 = disabled
    DiscoveryPort: Word;       // UDP, 0 = no discovery
    ServerName: string;
    PublicHost: string;        // rendezvous address for the computers ('' = the address they used)
    RendezvousTcpPort, RendezvousUdpPort: Word;
    Transport: string;         // auto | tcp | relay
    HostAllowAttended: Boolean;
    HostAllowUnattended: Boolean;
    EnrollDirectory: string;
    CaDirectory: string;       // for automatic approval
    CaPasswordFile: string;
    Policy: TKREnrollPolicy;
    MaxRequestsPerMinute: Integer;  // enrollment requests per address
  end;

  TKRLogProc = procedure(const S: string) of object;

  TKRProvisioningService = class
  private
    FConfig: TKRProvisioningConfig;
    FCaPublic: TBytes;
    FRevocation: TKRRevocationList;
    FStore: TKREnrollStore;
    FAuthority: TKRAuthority;
    FHttp: TIdHTTPServer;
    FUdp: TIdUDPServer;
    FLock: TCriticalSection;
    FRate: specialize TDictionary<string, specialize TList<QWord>>;
    FOnLog: TKRLogProc;
    FIssued, FPendingAnswers: Integer;
    procedure Log(const S: string);
    function RateOk(const AIP: string): Boolean;
    procedure HttpCommand(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
      AResponseInfo: TIdHTTPResponseInfo);
    procedure UdpRead(AThread: TIdUDPListenerThread; const AData: TIdBytes; ABinding: TIdSocketHandle);
    function HandleEnroll(const ABody, APeerIP: string): string;
  public
    constructor Create(const AConfig: TKRProvisioningConfig; const ACaPublic: TBytes;
      ARevocation: TKRRevocationList);
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    { The configuration sent to a computer that reached the server at ALocalIP. }
    function ConfigText(const ALocalIP: string): string;
    function DiscoveryText: string;
    function GetAutoReady: Boolean;
    property AutoApprovalReady: Boolean read GetAutoReady;
    property Issued: Integer read FIssued;
    property OnLog: TKRLogProc read FOnLog write FOnLog;
  end;

function KRDefaultProvisioningConfig: TKRProvisioningConfig;
{ [Provisioning] and [Enrollment] of rendezvous.ini; relative paths are
  relative to the file. }
function KRLoadProvisioningConfig(Ini: TCustomIniFile; const AIniFile: string): TKRProvisioningConfig;
function KREnrollModeName(AAccept, AAuto: Boolean): string;

implementation

function KREnrollModeName(AAccept, AAuto: Boolean): string;
begin
  if not AAccept then Result := 'off'
  else if AAuto then Result := 'auto'
  else Result := 'manual';
end;

function KRDefaultProvisioningConfig: TKRProvisioningConfig;
begin
  Result := Default(TKRProvisioningConfig);
  Result.Enabled := False;
  Result.Port := KR_PROVISION_DEFAULT_PORT;
  Result.DiscoveryPort := KR_DISCOVERY_DEFAULT_PORT;
  Result.ServerName := 'Korg Remote';
  Result.RendezvousTcpPort := 5900;
  Result.RendezvousUdpPort := 5901;
  Result.Transport := 'auto';
  Result.HostAllowAttended := True;
  Result.HostAllowUnattended := False;
  Result.Policy.AcceptDevices := True;
  Result.Policy.AcceptOperators := True;
  Result.Policy.AutoApproveDevices := True;
  Result.Policy.AutoApproveOperators := False;
  Result.Policy.DeviceDays := 365;
  Result.Policy.OperatorDays := 365;
  Result.Policy.OperatorRole := krrOperator;
  Result.MaxRequestsPerMinute := 20;
end;

procedure ParseMode(const S: string; out AAccept, AAuto: Boolean; ADefAccept, ADefAuto: Boolean);
begin
  AAccept := ADefAccept;
  AAuto := ADefAuto;
  if SameText(S, 'off') then begin AAccept := False; AAuto := False; end
  else if SameText(S, 'manual') then begin AAccept := True; AAuto := False; end
  else if SameText(S, 'auto') then begin AAccept := True; AAuto := True; end;
end;

function Resolve(const ABase, APath: string): string;
begin
  Result := Trim(APath);
  if (Result = '') or (ExtractFileDrive(Result) <> '') or (Result[1] in ['/', '\']) then Exit;
  Result := ExpandFileName(ExtractFilePath(ExpandFileName(ABase)) + Result);
end;

function KRLoadProvisioningConfig(Ini: TCustomIniFile; const AIniFile: string): TKRProvisioningConfig;
var
  R: Integer;
begin
  Result := KRDefaultProvisioningConfig;
  Result.Enabled := Ini.ReadBool('Provisioning', 'Enabled', False);
  Result.Port := Ini.ReadInteger('Provisioning', 'Port', Result.Port);
  Result.DiscoveryPort := Ini.ReadInteger('Provisioning', 'DiscoveryPort', Result.DiscoveryPort);
  Result.ServerName := KRCleanText(Ini.ReadString('Provisioning', 'ServerName', Result.ServerName), 64);
  Result.PublicHost := Trim(Ini.ReadString('Provisioning', 'PublicHost', ''));
  Result.Transport := LowerCase(Trim(Ini.ReadString('Provisioning', 'Transport', 'auto')));
  if (Result.Transport <> 'tcp') and (Result.Transport <> 'relay') then Result.Transport := 'auto';
  Result.HostAllowAttended := Ini.ReadBool('Provisioning', 'HostAllowAttended', True);
  Result.HostAllowUnattended := Ini.ReadBool('Provisioning', 'HostAllowUnattended', False);
  Result.EnrollDirectory := Resolve(AIniFile, Ini.ReadString('Enrollment', 'Directory', ''));
  Result.CaDirectory := Resolve(AIniFile, Ini.ReadString('Enrollment', 'CaDirectory', ''));
  Result.CaPasswordFile := Resolve(AIniFile, Ini.ReadString('Enrollment', 'CaPasswordFile', ''));
  with Result.Policy do
  begin
    ParseMode(Ini.ReadString('Enrollment', 'Devices', 'auto'), AcceptDevices, AutoApproveDevices, True, True);
    ParseMode(Ini.ReadString('Enrollment', 'Operators', 'manual'), AcceptOperators, AutoApproveOperators, True, False);
    DeviceDays := Ini.ReadInteger('Enrollment', 'DeviceDays', DeviceDays);
    OperatorDays := Ini.ReadInteger('Enrollment', 'OperatorDays', OperatorDays);
    if (DeviceDays < 1) or (DeviceDays > 3650) then DeviceDays := 365;
    if (OperatorDays < 1) or (OperatorDays > 3650) then OperatorDays := 365;
    R := Ini.ReadInteger('Enrollment', 'OperatorRole', Ord(krrOperator));
    if (R < Ord(Low(TKRRole))) or (R > Ord(High(TKRRole))) then R := Ord(krrOperator);
    OperatorRole := TKRRole(R);
  end;
  Result.MaxRequestsPerMinute := Ini.ReadInteger('Enrollment', 'MaxRequestsPerMinute', Result.MaxRequestsPerMinute);
  if Result.Enabled and (Result.EnrollDirectory = '') then
    raise Exception.Create('[Enrollment] Directory is required when [Provisioning] Enabled=1');
end;

{ TKRProvisioningService }

constructor TKRProvisioningService.Create(const AConfig: TKRProvisioningConfig; const ACaPublic: TBytes;
  ARevocation: TKRRevocationList);
begin
  inherited Create;
  FConfig := AConfig;
  FCaPublic := Copy(ACaPublic);
  FRevocation := ARevocation;
  FLock := TCriticalSection.Create;
  FRate := specialize TDictionary<string, specialize TList<QWord>>.Create;
  FStore := TKREnrollStore.Create(FConfig.EnrollDirectory);
end;

destructor TKRProvisioningService.Destroy;
var
  L: specialize TList<QWord>;
begin
  Stop;
  FStore.Free;
  for L in FRate.Values do L.Free;
  FRate.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKRProvisioningService.Log(const S: string);
begin
  if Assigned(FOnLog) then FOnLog('provisioning: ' + S);
end;

function TKRProvisioningService.GetAutoReady: Boolean;
begin
  Result := Assigned(FAuthority) and FAuthority.Unlocked;
end;

procedure TKRProvisioningService.Start;
var
  Pwd: string;
  B: TIdSocketHandle;
begin
  ForceDirectories(FConfig.EnrollDirectory);
  if (FConfig.Policy.AutoApproveDevices or FConfig.Policy.AutoApproveOperators) and
     (FConfig.CaDirectory <> '') then
  begin
    if TKRAuthority.ExistsIn(FConfig.CaDirectory) then
    begin
      FAuthority := TKRAuthority.Create(FConfig.CaDirectory);
      Pwd := KRLoadCaPasswordFile(FConfig.CaPasswordFile);
      if (Pwd = '') or not FAuthority.Unlock(Pwd) then
      begin
        Log('CA password missing or wrong: every request waits for the administrator');
        FreeAndNil(FAuthority);
      end
      else if not KRConstantTimeEqual(FAuthority.PublicKey, FCaPublic) then
      begin
        Log('the CA in ' + FConfig.CaDirectory + ' is not the CA of CaPublicKey: automatic approval disabled');
        FreeAndNil(FAuthority);
      end;
      Pwd := StringOfChar(' ', Length(Pwd));
    end
    else
      Log('no CA in ' + FConfig.CaDirectory + ': every request waits for the administrator');
  end;
  if FConfig.Port <> 0 then
  begin
    FHttp := TIdHTTPServer.Create(nil);
    FHttp.DefaultPort := FConfig.Port;
    FHttp.KeepAlive := False;
    FHttp.MaxConnections := 64;
    FHttp.ServerSoftware := 'KorgRemote/' + KR_PRODUCT_VERSION;
    FHttp.ParseParams := False;
    FHttp.OnCommandGet := @HttpCommand;
    FHttp.Active := True;
  end;
  if FConfig.DiscoveryPort <> 0 then
  begin
    FUdp := TIdUDPServer.Create(nil);
    B := FUdp.Bindings.Add;
    B.IP := '0.0.0.0';
    B.Port := FConfig.DiscoveryPort;
    FUdp.BroadcastEnabled := True;
    FUdp.ThreadedEvent := True;
    FUdp.OnUDPRead := @UdpRead;
    FUdp.Active := True;
  end;
  Log(Format('listening on HTTP %d, discovery UDP %d; devices %s, operators %s%s',
    [FConfig.Port, FConfig.DiscoveryPort,
     KREnrollModeName(FConfig.Policy.AcceptDevices, FConfig.Policy.AutoApproveDevices),
     KREnrollModeName(FConfig.Policy.AcceptOperators, FConfig.Policy.AutoApproveOperators),
     BoolToStr(GetAutoReady, ' (CA ready for automatic approval)', '')]));
end;

procedure TKRProvisioningService.Stop;
begin
  if Assigned(FUdp) then
  begin
    FUdp.Active := False;
    FreeAndNil(FUdp);
  end;
  if Assigned(FHttp) then
  begin
    FHttp.Active := False;
    FreeAndNil(FHttp);
  end;
  if Assigned(FAuthority) then
  begin
    FAuthority.Lock;
    FreeAndNil(FAuthority);
  end;
end;

function TKRProvisioningService.ConfigText(const ALocalIP: string): string;
var
  SL: TStringList;
  H: string;
begin
  H := FConfig.PublicHost;
  if H = '' then H := ALocalIP;
  SL := TStringList.Create;
  try
    SL.Add('; Korg Remote - configuration for the computers of this server');
    SL.Add('[KorgRemote]');
    SL.Add('Format=1');
    SL.Add('ServerName=' + FConfig.ServerName);
    SL.Add('Fingerprint=' + KRCaFingerprint(FCaPublic));
    SL.Add('ProvisioningPort=' + IntToStr(FConfig.Port));
    SL.Add('');
    SL.Add('[Server]');
    SL.Add('RendezvousHost=' + H);
    SL.Add('RendezvousTcpPort=' + IntToStr(FConfig.RendezvousTcpPort));
    SL.Add('RendezvousUdpPort=' + IntToStr(FConfig.RendezvousUdpPort));
    SL.Add('Transport=' + FConfig.Transport);
    SL.Add('');
    SL.Add('[Host]');
    SL.Add('AllowAttended=' + BoolToStr(FConfig.HostAllowAttended, '1', '0'));
    SL.Add('AllowUnattended=' + BoolToStr(FConfig.HostAllowUnattended, '1', '0'));
    SL.Add('');
    SL.Add('[Security]');
    SL.Add('CaPublicKey=' + KRToHex(FCaPublic));
    SL.Add('');
    SL.Add('[Enrollment]');
    SL.Add('Devices=' + KREnrollModeName(FConfig.Policy.AcceptDevices, FConfig.Policy.AutoApproveDevices));
    SL.Add('Operators=' + KREnrollModeName(FConfig.Policy.AcceptOperators, FConfig.Policy.AutoApproveOperators));
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

function TKRProvisioningService.DiscoveryText: string;
begin
  Result := KR_DISCOVERY_REPLY + #10 +
    'Name=' + FConfig.ServerName + #10 +
    'Host=' + FConfig.PublicHost + #10 +
    'Port=' + IntToStr(FConfig.Port) + #10 +
    'Fingerprint=' + KRCaFingerprint(FCaPublic) + #10;
end;

function TKRProvisioningService.RateOk(const AIP: string): Boolean;
var
  L: specialize TList<QWord>;
  T: QWord;
begin
  if FConfig.MaxRequestsPerMinute <= 0 then Exit(True);
  T := GetTickCount64;
  FLock.Enter;
  try
    if not FRate.TryGetValue(AIP, L) then
    begin
      if FRate.Count > 10000 then
      begin
        for L in FRate.Values do L.Free;
        FRate.Clear;
      end;
      L := specialize TList<QWord>.Create;
      FRate.Add(AIP, L);
    end;
    while (L.Count > 0) and (T - L[0] > 60000) do L.Delete(0);
    Result := L.Count < FConfig.MaxRequestsPerMinute;
    if Result then L.Add(T);
  finally
    FLock.Leave;
  end;
end;

function TKRProvisioningService.HandleEnroll(const ABody, APeerIP: string): string;
var
  R: TKREnrollRequest;
  A: TKREnrollAnswer;
  Why, Who: string;
  Fresh: Boolean;
begin
  A := Default(TKREnrollAnswer);
  Fresh := False;
  // the signature is always checked; an old request may only poll its state
  if KREnrollRequestFromText(ABody, R, Why) and KRVerifyEnrollRequest(R, R.TimeUnix, Why) then
    Fresh := KRVerifyEnrollRequest(R, KRNowUnix, Why)
  else
    R.Signature := nil;
  if R.Signature = nil then
  begin
    A.Status := kesInvalid;
    A.Message := Why;
    Log('invalid request from ' + APeerIP + ': ' + Why);
    Exit(KREnrollAnswerToText(A));
  end;
  R.PeerIP := APeerIP;
  if R.Kind = kckDevice then Who := 'computer ' + KRDeviceIdFromPublicKey(R.PublicKey)
  else Who := 'operator ' + R.RequestedId;
  FLock.Enter;  // one request at a time: the CA and the store are not thread-safe
  try
    try
      A := FStore.Process(R, FConfig.Policy, FAuthority, FCaPublic, FRevocation, Fresh);
    except
      on E: Exception do
      begin
        A.Status := kesPending;
        A.Message := 'server busy, retry later';
        Log('enrollment of ' + Who + ' failed: ' + E.Message);
      end;
    end;
  finally
    FLock.Leave;
  end;
  if (A.Status = kesIssued) and (A.Message = 'certificate issued automatically') then
  begin
    InterLockedIncrement(FIssued);
    Log(Format('%s "%s" (%s, %s): certificate issued', [Who, R.Name, R.Computer, APeerIP]));
  end
  else if A.Status = kesPending then
  begin
    InterLockedIncrement(FPendingAnswers);
    Log(Format('%s "%s" (%s, %s): waiting for approval', [Who, R.Name, R.Computer, APeerIP]));
  end;
  Result := KREnrollAnswerToText(A);
end;

function StreamText(S: TStream; AMax: Integer): string;
begin
  Result := '';
  if not Assigned(S) then Exit;
  S.Position := 0;
  if S.Size > AMax then Exit;
  SetLength(Result, S.Size);
  if S.Size > 0 then S.ReadBuffer(Result[1], S.Size);
end;

procedure Reply(AResponseInfo: TIdHTTPResponseInfo; ACode: Integer; const AType: string; const AData: RawByteString);
var
  M: TMemoryStream;
begin
  AResponseInfo.ResponseNo := ACode;
  AResponseInfo.ContentType := AType;
  M := TMemoryStream.Create;
  if Length(AData) > 0 then M.WriteBuffer(AData[1], Length(AData));
  M.Position := 0;
  AResponseInfo.ContentStream := M;   // freed by Indy
  AResponseInfo.FreeContentStream := True;
end;

procedure TKRProvisioningService.HttpCommand(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
  AResponseInfo: TIdHTTPResponseInfo);
var
  Doc: string;
  Raw: TBytes;
  S: RawByteString;
begin
  Doc := ARequestInfo.Document;
  try
    if (ARequestInfo.CommandType = hcGET) and (Doc = KR_PROVISION_PATH_CONFIG) then
      Reply(AResponseInfo, 200, 'text/plain; charset=utf-8', ConfigText(AContext.Binding.IP))
    else if (ARequestInfo.CommandType = hcPOST) and (Doc = KR_PROVISION_PATH_ENROLL) then
    begin
      if not RateOk(ARequestInfo.RemoteIP) then
        Reply(AResponseInfo, 429, 'text/plain; charset=utf-8',
          'Status=pending' + #10 + 'Message=too many requests, retry later' + #10)
      else
        Reply(AResponseInfo, 200, 'text/plain; charset=utf-8',
          HandleEnroll(StreamText(ARequestInfo.PostStream, 16384), ARequestInfo.RemoteIP));
    end
    else if (ARequestInfo.CommandType = hcGET) and (Doc = KR_PROVISION_PATH_CRL) and
            Assigned(FRevocation) and (FRevocation.Sequence > 0) then
    begin
      Raw := FRevocation.Raw;
      SetLength(S, Length(Raw));
      if Length(Raw) > 0 then Move(Raw[0], S[1], Length(Raw));
      Reply(AResponseInfo, 200, 'application/octet-stream', S);
    end
    else
      Reply(AResponseInfo, 404, 'text/plain', 'not found' + #10);
  except
    on E: Exception do
    begin
      Log('HTTP ' + Doc + ': ' + E.Message);
      Reply(AResponseInfo, 500, 'text/plain', 'error' + #10);
    end;
  end;
end;

procedure TKRProvisioningService.UdpRead(AThread: TIdUDPListenerThread; const AData: TIdBytes;
  ABinding: TIdSocketHandle);
var
  Q: string;
begin
  if Length(AData) > 64 then Exit;
  SetLength(Q, Length(AData));
  if Length(AData) > 0 then Move(AData[0], Q[1], Length(AData));
  if Trim(Q) <> KR_DISCOVERY_REQUEST then Exit;
  Q := DiscoveryText;   // raw UTF-8 bytes, no code page conversion
  try
    ABinding.SendTo(ABinding.PeerIP, ABinding.PeerPort, RawToBytes(Q[1], Length(Q)), ABinding.IPVersion);
  except
    // the requester went away
  end;
end;

end.
