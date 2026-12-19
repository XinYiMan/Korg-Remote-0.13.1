{ Korg Remote - automatic configuration, computer side (docs/PROVISIONING.md).

  No LCL: used by the KorgRemote application (in worker threads) and by the
  console test. Every function is blocking with short timeouts.

  * KRDiscoverServers: UDP broadcast on the LAN (and unicast to the given
    addresses), list of the servers that answer.
  * KRFetchServerConfig / KRApplyServerConfig: downloads the configuration
    of a server and writes host.ini, client.ini and ca.pub in the data
    directory, keeping the values that do not come from the server.
  * KREnrollDevice / KREnrollOperator: asks (again) for the certificate of
    the device key or of the operator key; an issued certificate is saved
    next to the configuration. }
unit KRProvisionClient;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, IniFiles,
  IdGlobal, IdHTTP, IdUDPClient,
  KRTypes, KRLang, KRCrypto, KRCertificates, KRKeyStore, KRProvisioning;

type
  TKRServerInfo = record
    Name: string;
    Host: string;
    Port: Word;
    Fingerprint: string;
  end;
  TKRServerInfos = array of TKRServerInfo;

  TKRAppliedConfig = record
    ServerName: string;
    Fingerprint: string;
    RendezvousHost: string;
    DevicesMode: string;     // auto | manual | off
    OperatorsMode: string;
  end;

const
  KR_DEVICE_CERT_FILE = 'device.krc';
  KR_OPERATOR_CERT_FILE = 'operatore.krc';
  KR_OPERATOR_KEY_FILE = 'operatore.key';
  KR_CA_PUBLIC_FILE = 'ca.pub';

function KRDiscoverServers(APort: Word; ATimeoutMs: Integer; const AExtraHosts: array of string): TKRServerInfos;
{ "host", "host:port" -> host and port (default KR_PROVISION_DEFAULT_PORT). }
procedure KRSplitHostPort(const S: string; out AHost: string; out APort: Word);
function KRFetchServerConfig(const AHost: string; APort: Word; out AText, AError: string): Boolean;
{ Checks the configuration text (format, CA key, pinned fingerprint when
  APinFingerprint is not empty) and writes it into ADataDir. }
function KRApplyServerConfig(const AText, ADataDir, AProvHost: string; AProvPort: Word;
  const APinFingerprint: string; out AInfo: TKRAppliedConfig; out AError: string): Boolean;
function KRSendEnrollRequest(const AHost: string; APort: Word; const R: TKREnrollRequest): TKREnrollAnswer;

{ Host: the device key of ADataDir (created if missing) asks for its
  certificate; issued -> ADataDir/device.krc. }
function KREnrollDevice(const ADataDir, AHost: string; APort: Word; const AComputerName: string): TKREnrollAnswer;
{ Creates the operator key (protected with APassword) when missing. }
procedure KRCreateOperatorKey(const ADataDir, APassword: string);
{ The operator key asks for its certificate (the public key is stored in
  operatore.pub, so no password is needed to poll); issued ->
  ADataDir/operatore.krc. }
function KREnrollOperator(const ADataDir, AHost: string; APort: Word; const APassword, AId, AName,
  AComputer: string): TKREnrollAnswer;
{ Polling without the password: sends again the request saved by
  KREnrollOperator (operatore.req). }
function KRPollOperator(const ADataDir, AHost: string; APort: Word): TKREnrollAnswer;

{ True when the certificate file exists, is valid for the CA of the data
  directory and is not in its last third of validity. }
function KRCertificateUsable(const ADataDir, ACertFile: string; AKind: TKRCertKind): Boolean;

function KRLocalUserName: string;
function KRLocalComputerName: string;

implementation

function Bytes2Raw(const B: TIdBytes): RawByteString;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then Move(B[0], Result[1], Length(B));
end;

function Raw2Bytes(const S: RawByteString): TIdBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then Move(S[1], Result[0], Length(S));
end;

function StreamRaw(M: TMemoryStream): RawByteString;
begin
  SetLength(Result, M.Size);
  if M.Size > 0 then Move(M.Memory^, Result[1], M.Size);
end;

function KRLocalUserName: string;
begin
  Result := GetEnvironmentVariable('USERNAME');
  if Result = '' then Result := GetEnvironmentVariable('USER');
  if Result = '' then Result := 'utente';
end;

function KRLocalComputerName: string;
var
  SL: TStringList;
begin
  {$IFDEF WINDOWS}
  Result := GetEnvironmentVariable('COMPUTERNAME');
  {$ELSE}
  Result := GetEnvironmentVariable('HOSTNAME');
  if (Result = '') and FileExists('/etc/hostname') then
  begin
    SL := TStringList.Create;
    try
      SL.LoadFromFile('/etc/hostname');
      if SL.Count > 0 then Result := Trim(SL[0]);
    finally
      SL.Free;
    end;
  end;
  {$ENDIF}
  if Result = '' then Result := 'computer';
end;

procedure KRSplitHostPort(const S: string; out AHost: string; out APort: Word);
var
  P: Integer;
begin
  AHost := Trim(S);
  APort := KR_PROVISION_DEFAULT_PORT;
  P := LastDelimiter(':', AHost);
  if (P > 0) and (Pos(':', AHost) = P) then  // not an IPv6 address
  begin
    APort := StrToIntDef(Copy(AHost, P + 1, MaxInt), KR_PROVISION_DEFAULT_PORT);
    AHost := Copy(AHost, 1, P - 1);
  end;
end;

function KRDiscoverServers(APort: Word; ATimeoutMs: Integer; const AExtraHosts: array of string): TKRServerInfos;
var
  U: TIdUDPClient;
  Q, Buf: TIdBytes;
  PeerIP: string;
  PeerPort: TIdPort;
  N, I: Integer;
  T0: QWord;
  SL: TStringList;
  Info: TKRServerInfo;
  Dup: Boolean;
  H: string;
  HP: Word;
begin
  Result := nil;
  Q := Raw2Bytes(KR_DISCOVERY_REQUEST);
  U := TIdUDPClient.Create(nil);
  SL := TStringList.Create;
  try
    U.BroadcastEnabled := True;
    try
      U.SendBuffer('255.255.255.255', APort, Q);
    except
      // no broadcast route (no network): the explicit addresses may still answer
    end;
    for I := 0 to High(AExtraHosts) do
      if Trim(AExtraHosts[I]) <> '' then
      try
        KRSplitHostPort(AExtraHosts[I], H, HP);
        U.SendBuffer(H, APort, Q);
      except
        // unknown name
      end;
    T0 := GetTickCount64;
    while GetTickCount64 - T0 < QWord(ATimeoutMs) do
    begin
      SetLength(Buf, 2048);
      PeerIP := '';
      PeerPort := 0;
      try
        N := U.ReceiveBuffer(Buf, PeerIP, PeerPort, ATimeoutMs - Integer(GetTickCount64 - T0));
      except
        Break;
      end;
      if N <= 0 then Break;
      SetLength(Buf, N);
      SL.Text := Bytes2Raw(Buf);
      if (SL.Count = 0) or (Trim(SL[0]) <> KR_DISCOVERY_REPLY) then Continue;
      Info := Default(TKRServerInfo);
      Info.Name := KRCleanText(SL.Values['Name'], 64);
      Info.Host := Trim(SL.Values['Host']);
      if Info.Host = '' then Info.Host := PeerIP;
      Info.Port := StrToIntDef(Trim(SL.Values['Port']), KR_PROVISION_DEFAULT_PORT);
      Info.Fingerprint := Trim(SL.Values['Fingerprint']);
      if Info.Name = '' then Info.Name := Info.Host;
      // the same server may answer from several addresses (loopback, LAN):
      // one entry per CA and port, the first address that answered
      Dup := False;
      for I := 0 to High(Result) do
        if (SameText(Result[I].Host, Info.Host) or
            ((Info.Fingerprint <> '') and KRSameFingerprint(Result[I].Fingerprint, Info.Fingerprint))) and
           (Result[I].Port = Info.Port) then Dup := True;
      if not Dup then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := Info;
      end;
    end;
  finally
    SL.Free;
    U.Free;
  end;
end;

function NewHttp: TIdHTTP;
begin
  Result := TIdHTTP.Create(nil);
  Result.ConnectTimeout := 5000;
  Result.ReadTimeout := 10000;
  Result.HandleRedirects := False;
  Result.Request.UserAgent := 'KorgRemote/' + KR_PRODUCT_VERSION;
end;

function Url(const AHost: string; APort: Word; const APath: string): string;
begin
  Result := 'http://' + AHost + ':' + IntToStr(APort) + APath;
end;

function KRFetchServerConfig(const AHost: string; APort: Word; out AText, AError: string): Boolean;
var
  H: TIdHTTP;
  M: TMemoryStream;
begin
  Result := False;
  AText := '';
  AError := '';
  H := NewHttp;
  M := TMemoryStream.Create;
  try
    try
      H.Get(Url(AHost, APort, KR_PROVISION_PATH_CONFIG), M);
      AText := StreamRaw(M);
      Result := Pos('[KorgRemote]', AText) > 0;
      if not Result then AError := _('la risposta non è una configurazione di Korg Remote');
    except
      on E: Exception do
        AError := Format(_('server %s:%d non raggiungibile (%s)'), [AHost, APort, E.Message]);
    end;
  finally
    M.Free;
    H.Free;
  end;
end;

function KRSendEnrollRequest(const AHost: string; APort: Word; const R: TKREnrollRequest): TKREnrollAnswer;
var
  H: TIdHTTP;
  Src, Dst: TMemoryStream;
  Body: RawByteString;
begin
  Result := Default(TKREnrollAnswer);
  H := NewHttp;
  Src := TMemoryStream.Create;
  Dst := TMemoryStream.Create;
  try
    Body := KREnrollRequestToText(R);
    Src.WriteBuffer(Body[1], Length(Body));
    Src.Position := 0;
    H.Request.ContentType := 'text/plain';
    H.Request.CharSet := 'utf-8';
    try
      H.Post(Url(AHost, APort, KR_PROVISION_PATH_ENROLL), Src, Dst);
      Result := KREnrollAnswerFromText(StreamRaw(Dst));
    except
      on E: EIdHTTPProtocolException do
      begin
        Result.Status := kesPending;   // 429: retry later
        Result.Message := _('server occupato (') + IntToStr(E.ErrorCode) + ')';
      end;
      on E: Exception do
      begin
        Result.Status := kesInvalid;
        Result.Message := Format(_('server %s:%d non raggiungibile (%s)'), [AHost, APort, E.Message]);
      end;
    end;
  finally
    Dst.Free;
    Src.Free;
    H.Free;
  end;
end;

procedure SetValues(const AFile: string; const ASection: string; const ANames, AValues: array of string);
var
  Ini: TIniFile;
  I: Integer;
begin
  Ini := TIniFile.Create(AFile);
  try
    for I := 0 to High(ANames) do
      Ini.WriteString(ASection, ANames[I], AValues[I]);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
end;

function KRApplyServerConfig(const AText, ADataDir, AProvHost: string; AProvPort: Word;
  const APinFingerprint: string; out AInfo: TKRAppliedConfig; out AError: string): Boolean;
var
  Cfg: TMemIniFile;
  SL: TStringList;
  Dir, HostIni, ClientIni, Rdv, Tcp, Udp, Tr: string;
  Ca: TBytes;
begin
  Result := False;
  AInfo := Default(TKRAppliedConfig);
  AError := '';
  Dir := IncludeTrailingPathDelimiter(ADataDir);
  SL := TStringList.Create;
  Cfg := TMemIniFile.Create('');
  try
    SL.Text := AText;
    Cfg.SetStrings(SL);
    if Cfg.ReadInteger('KorgRemote', 'Format', 0) <> 1 then
    begin
      AError := _('formato della configurazione non supportato');
      Exit;
    end;
    if not KRFromHex(Trim(Cfg.ReadString('Security', 'CaPublicKey', '')), Ca) or
       (Length(Ca) <> KR_ED25519_PUBLIC_SIZE) then
    begin
      AError := _('chiave della CA mancante o non valida');
      Exit;
    end;
    AInfo.Fingerprint := KRCaFingerprint(Ca);
    if (Trim(APinFingerprint) <> '') and not KRSameFingerprint(APinFingerprint, AInfo.Fingerprint) then
    begin
      AError := Format(_('l''impronta della CA del server (%s) non corrisponde a quella attesa (%s): ' +
        'configurazione rifiutata'), [AInfo.Fingerprint, APinFingerprint]);
      Exit;
    end;
    Rdv := Trim(Cfg.ReadString('Server', 'RendezvousHost', ''));
    if Rdv = '' then Rdv := AProvHost;
    Tcp := IntToStr(Cfg.ReadInteger('Server', 'RendezvousTcpPort', 5900));
    Udp := IntToStr(Cfg.ReadInteger('Server', 'RendezvousUdpPort', 5901));
    Tr := Trim(Cfg.ReadString('Server', 'Transport', 'auto'));
    AInfo.ServerName := KRCleanText(Cfg.ReadString('KorgRemote', 'ServerName', AProvHost), 64);
    AInfo.RendezvousHost := Rdv;
    AInfo.DevicesMode := Trim(Cfg.ReadString('Enrollment', 'Devices', 'manual'));
    AInfo.OperatorsMode := Trim(Cfg.ReadString('Enrollment', 'Operators', 'manual'));
    ForceDirectories(Dir);
    KRSavePublicKey(Dir + KR_CA_PUBLIC_FILE, Ca);
    HostIni := Dir + 'host.ini';
    ClientIni := Dir + 'client.ini';
    SetValues(HostIni, 'Server', ['RendezvousHost', 'RendezvousTcpPort', 'RendezvousUdpPort', 'Transport'],
      [Rdv, Tcp, Udp, Tr]);
    SetValues(ClientIni, 'Server', ['RendezvousHost', 'RendezvousTcpPort', 'RendezvousUdpPort', 'Transport'],
      [Rdv, Tcp, Udp, Tr]);
    SetValues(HostIni, 'Host', ['AllowAttended', 'AllowUnattended'],
      [Cfg.ReadString('Host', 'AllowAttended', '1'), Cfg.ReadString('Host', 'AllowUnattended', '0')]);
    SetValues(HostIni, 'Security', ['AllowInsecureDevelopment', 'CaPublicKey', 'Certificate'],
      ['0', KR_CA_PUBLIC_FILE, KR_DEVICE_CERT_FILE]);
    SetValues(ClientIni, 'Security', ['AllowInsecureDevelopment', 'CaPublicKey', 'Certificate', 'PrivateKey'],
      ['0', KR_CA_PUBLIC_FILE, KR_OPERATOR_CERT_FILE, KR_OPERATOR_KEY_FILE]);
    SetValues(HostIni, 'Provisioning', ['Server', 'Port', 'ServerName', 'Fingerprint', 'Devices', 'Operators'],
      [AProvHost, IntToStr(AProvPort), AInfo.ServerName, AInfo.Fingerprint, AInfo.DevicesMode, AInfo.OperatorsMode]);
    SetValues(ClientIni, 'Provisioning', ['Server', 'Port', 'ServerName', 'Fingerprint', 'Devices', 'Operators'],
      [AProvHost, IntToStr(AProvPort), AInfo.ServerName, AInfo.Fingerprint, AInfo.DevicesMode, AInfo.OperatorsMode]);
    Result := True;
  finally
    Cfg.Free;
    SL.Free;
  end;
end;

function KRCertificateUsable(const ADataDir, ACertFile: string; AKind: TKRCertKind): Boolean;
var
  Dir, Detail: string;
  Ca, Raw: TBytes;
  C: TKRCertificate;
  Reason: TKRCloseReason;
begin
  Result := False;
  Dir := IncludeTrailingPathDelimiter(ADataDir);
  if not FileExists(Dir + KR_CA_PUBLIC_FILE) or not FileExists(Dir + ACertFile) then Exit;
  try
    Ca := KRLoadPublicKey(Dir + KR_CA_PUBLIC_FILE);
    Raw := KRLoadBytes(Dir + ACertFile);
    Result := KRVerifyCertificate(Raw, Ca, AKind, KRNowUnix, nil, C, Reason, Detail) and
      (C.NotAfter - KRNowUnix > (C.NotAfter - C.NotBefore) div 3);
  except
    Result := False;
  end;
end;

function SaveIssued(const A: TKREnrollAnswer; const ADataDir, AFile: string; AKind: TKRCertKind;
  const APublic: TBytes): TKREnrollAnswer;
var
  C: TKRCertificate;
  Ca: TBytes;
  Reason: TKRCloseReason;
  Detail: string;
begin
  Result := A;
  if A.Status <> kesIssued then Exit;
  // never save a certificate that does not match our key and our CA
  Ca := KRLoadPublicKey(IncludeTrailingPathDelimiter(ADataDir) + KR_CA_PUBLIC_FILE);
  if not KRVerifyCertificate(A.Certificate, Ca, AKind, KRNowUnix, nil, C, Reason, Detail) or
     not KRConstantTimeEqual(C.PublicKey, APublic) then
  begin
    Result.Status := kesInvalid;
    Result.Message := _('certificato ricevuto non valido: ') + Detail;
    Exit;
  end;
  KRSaveBytes(IncludeTrailingPathDelimiter(ADataDir) + AFile, A.Certificate);
end;

function KREnrollDevice(const ADataDir, AHost: string; APort: Word; const AComputerName: string): TKREnrollAnswer;
var
  Dir: string;
  Priv, Pub: TBytes;
  R: TKREnrollRequest;
begin
  Dir := IncludeTrailingPathDelimiter(ADataDir);
  Priv := KRLoadOrCreateDeviceKey(Dir + 'device.key', Dir + 'machine.secret', Pub);
  try
    KRSavePublicKey(Dir + 'device.pub', Pub);
    R := Default(TKREnrollRequest);
    R.Kind := kckDevice;
    R.Name := AComputerName;
    R.Computer := KRLocalComputerName;
    R.UserName := KRLocalUserName;
    KRSignEnrollRequest(R, Priv);
  finally
    KRWipe(Priv);
  end;
  Result := SaveIssued(KRSendEnrollRequest(AHost, APort, R), Dir, KR_DEVICE_CERT_FILE, kckDevice, Pub);
end;

procedure KRCreateOperatorKey(const ADataDir, APassword: string);
var
  Dir: string;
  Priv, Pub: TBytes;
begin
  Dir := IncludeTrailingPathDelimiter(ADataDir);
  if FileExists(Dir + KR_OPERATOR_KEY_FILE) then Exit;
  KREd25519NewKeyPair(Priv, Pub);
  try
    ForceDirectories(Dir);
    KRSaveProtectedKey(Dir + KR_OPERATOR_KEY_FILE, Priv, KRBytesOf(APassword), KRDefaultKdfParams);
    KRSavePublicKey(Dir + 'operatore.pub', Pub);
  finally
    KRWipe(Priv);
  end;
end;

function KREnrollOperator(const ADataDir, AHost: string; APort: Word; const APassword, AId, AName,
  AComputer: string): TKREnrollAnswer;
var
  Dir: string;
  Priv, Pub: TBytes;
  R: TKREnrollRequest;
  SL: TStringList;
begin
  Result := Default(TKREnrollAnswer);
  Dir := IncludeTrailingPathDelimiter(ADataDir);
  KRCreateOperatorKey(ADataDir, APassword);
  if not KRLoadProtectedKey(Dir + KR_OPERATOR_KEY_FILE, KRBytesOf(APassword), Priv) then
  begin
    Result.Status := kesInvalid;
    Result.Message := _('password della chiave errata');
    Exit;
  end;
  try
    Pub := KREd25519PublicFromPrivate(Priv);
    KRSavePublicKey(Dir + 'operatore.pub', Pub);
    R := Default(TKREnrollRequest);
    R.Kind := kckOperator;
    R.Name := AName;
    R.RequestedId := AId;
    R.Computer := AComputer;
    R.UserName := KRLocalUserName;
    KRSignEnrollRequest(R, Priv);
  finally
    KRWipe(Priv);
  end;
  // kept to poll later without the password (it contains only public data)
  SL := TStringList.Create;
  try
    SL.Text := KREnrollRequestToText(R);
    SL.SaveToFile(Dir + 'operatore.req');
  finally
    SL.Free;
  end;
  Result := SaveIssued(KRSendEnrollRequest(AHost, APort, R), Dir, KR_OPERATOR_CERT_FILE, kckOperator, Pub);
end;

function KRPollOperator(const ADataDir, AHost: string; APort: Word): TKREnrollAnswer;
var
  Dir, Why: string;
  R: TKREnrollRequest;
  SL: TStringList;
begin
  Result := Default(TKREnrollAnswer);
  Dir := IncludeTrailingPathDelimiter(ADataDir);
  if not FileExists(Dir + 'operatore.req') then
  begin
    Result.Status := kesInvalid;
    Result.Message := _('nessuna richiesta inviata');
    Exit;
  end;
  SL := TStringList.Create;
  try
    SL.LoadFromFile(Dir + 'operatore.req');
    if not KREnrollRequestFromText(SL.Text, R, Why) then
    begin
      Result.Status := kesInvalid;
      Result.Message := Why;
      Exit;
    end;
  finally
    SL.Free;
  end;
  // an old request is still accepted by the server to read its state
  Result := SaveIssued(KRSendEnrollRequest(AHost, APort, R), Dir, KR_OPERATOR_CERT_FILE, kckOperator,
    R.PublicKey);
end;

end.
