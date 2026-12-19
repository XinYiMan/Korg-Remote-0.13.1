{ Korg Remote - integration test of the automatic configuration.

  The real provisioning service (as the rendezvous runs it) on local ports,
  and the functions the KorgRemote application uses on a computer:
  discovery, configuration download and application, device certificate
  issued automatically, operator request approved by the administrator
  (the store the configurator uses), polling without password, pinned CA
  fingerprint, invalid and tampered requests, revocation list.

    KRProvisioningTest [work-dir]        exit code 0 = all passed }
program KRProvisioningTest;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, IniFiles,
  KRTypes, KRLang, KRCrypto, KRCertificates, KRKeyStore, KRAuthority, KRProvisioning,
  KRProvisioningService, KRProvisionClient;

const
  HTTP_PORT = 31953;
  UDP_PORT = 31954;
  CA_PASSWORD = 'password-ca-prova';
  OP_PASSWORD = 'password-operatore';

var
  Passed, Failed: Integer;
  W: string;

procedure Check(ACond: Boolean; const AMsg: string);
begin
  if ACond then
  begin
    Inc(Passed);
    Writeln('  [PASS] ', AMsg);
  end
  else
  begin
    Inc(Failed);
    Writeln('  [FAIL] ', AMsg);
  end;
end;

type
  TLogger = class
    procedure Log(const S: string);
  end;

procedure TLogger.Log(const S: string);
begin
  Writeln('     server: ', S);
end;

function ReadIni(const F, S, K: string): string;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(F);
  try
    Result := Ini.ReadString(S, K, '');
  finally
    Ini.Free;
  end;
end;

procedure DelTree(const D: string);
var
  SR: TSearchRec;
begin
  if FindFirst(IncludeTrailingPathDelimiter(D) + '*', faAnyFile or faDirectory, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then DelTree(IncludeTrailingPathDelimiter(D) + SR.Name)
      else DeleteFile(IncludeTrailingPathDelimiter(D) + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  RemoveDir(D);
end;

var
  Ca: TKRAuthority;
  Cfg: TKRProvisioningConfig;
  Svc: TKRProvisioningService;
  Crl: TKRRevocationList;
  Lg: TLogger;
  Servers: TKRServerInfos;
  Txt, Err, Pc, Pc2, Why, LangDir: string;
  Lang, OldLang: TKRLanguage;
  Applied: TKRAppliedConfig;
  A: TKREnrollAnswer;
  Cred: TKRCredentials;
  Priv, Pub, Raw: TBytes;
  Store: TKREnrollStore;
  P: TKREnrollRequests;
  C: TKRCertificate;
  R: TKREnrollRequest;
  I: Integer;
begin
  if ParamCount >= 1 then W := ParamStr(1)
  else W := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'kr-prov-' + IntToStr(GetProcessID);
  W := IncludeTrailingPathDelimiter(ExpandFileName(W));
  DelTree(W);
  ForceDirectories(W);
  Pc := W + 'pc' + PathDelim;
  Pc2 := W + 'pc2' + PathDelim;
  Lg := TLogger.Create;
  Crl := TKRRevocationList.Create;

  Writeln('-- server: CA, provisioning service');
  Ca := TKRAuthority.Create(W + 'ca');
  Ca.Init(CA_PASSWORD);
  Ca.Lock;
  KRSaveCaPasswordFile(W + 'ca.password', CA_PASSWORD);
  Cfg := KRDefaultProvisioningConfig;
  Cfg.Enabled := True;
  Cfg.Port := HTTP_PORT;
  Cfg.DiscoveryPort := UDP_PORT;
  Cfg.ServerName := 'Server di prova Contabilità';
  Cfg.RendezvousTcpPort := 31900;
  Cfg.RendezvousUdpPort := 31901;
  Cfg.Transport := 'tcp';
  Cfg.HostAllowUnattended := True;
  Cfg.EnrollDirectory := W + 'enroll';
  Cfg.CaDirectory := W + 'ca';
  Cfg.CaPasswordFile := W + 'ca.password';
  Svc := TKRProvisioningService.Create(Cfg, Ca.PublicKey, Crl);
  Svc.OnLog := @Lg.Log;
  try
    Svc.Start;
    Check(Svc.AutoApprovalReady, 'CA unlocked from the password file (automatic approval)');

    Writeln('-- discovery');
    Servers := KRDiscoverServers(UDP_PORT, 1500, ['127.0.0.1']);
    Check(Length(Servers) >= 1, Format('server found (%d)', [Length(Servers)]));
    if Length(Servers) >= 1 then
    begin
      Check(Servers[0].Name = 'Server di prova Contabilità', 'name with accents: ' + Servers[0].Name);
      Check(Servers[0].Port = HTTP_PORT, 'provisioning port announced');
      Check(KRSameFingerprint(Servers[0].Fingerprint, KRCaFingerprint(Ca.PublicKey)), 'CA fingerprint announced');
    end;

    Writeln('-- configuration of a new computer');
    Check(KRFetchServerConfig('127.0.0.1', HTTP_PORT, Txt, Err), 'configuration downloaded ' + Err);
    Check(not KRApplyServerConfig(Txt, Pc, '127.0.0.1', HTTP_PORT, '0000-1111-2222-3333-4444', Applied, Err),
      'wrong pinned fingerprint: refused');
    Check(not FileExists(Pc + 'host.ini'), 'nothing written when refused');
    Check(KRApplyServerConfig(Txt, Pc, '127.0.0.1', HTTP_PORT, KRCaFingerprint(Ca.PublicKey), Applied, Err),
      'right pinned fingerprint: applied ' + Err);
    Check(ReadIni(Pc + 'host.ini', 'Server', 'RendezvousHost') = '127.0.0.1',
      'rendezvous = the address used to reach the server');
    Check(ReadIni(Pc + 'host.ini', 'Server', 'RendezvousTcpPort') = '31900', 'rendezvous TCP port');
    Check(ReadIni(Pc + 'client.ini', 'Server', 'Transport') = 'tcp', 'transport for the operator too');
    Check(ReadIni(Pc + 'host.ini', 'Host', 'AllowUnattended') = '1', 'host defaults of the server');
    Check(ReadIni(Pc + 'host.ini', 'Security', 'Certificate') = 'device.krc', 'relative certificate path');
    Check(ReadIni(Pc + 'client.ini', 'Security', 'PrivateKey') = 'operatore.key', 'operator key path');
    Check(KRConstantTimeEqual(KRLoadPublicKey(Pc + 'ca.pub'), Ca.PublicKey), 'ca.pub written');
    Check(Applied.DevicesMode = 'auto', 'devices approved automatically');
    Check(Applied.OperatorsMode = 'manual', 'operators approved by the administrator');

    // 0.13.1: the names in the files never follow the language of the interface
    OldLang := KRLanguage;
    for Lang := Low(TKRLanguage) to High(TKRLanguage) do
    begin
      KRSetLanguage(Lang);
      LangDir := W + 'lang' + IntToStr(Ord(Lang)) + PathDelim;
      Check(KRApplyServerConfig(Txt, LangDir, '127.0.0.1', HTTP_PORT, '', Applied, Err) and
        (ReadIni(LangDir + 'host.ini', 'Server', 'RendezvousHost') = '127.0.0.1') and
        (ReadIni(LangDir + 'client.ini', 'Server', 'RendezvousHost') = '127.0.0.1') and
        (ReadIni(LangDir + 'host.ini', 'Provisioning', 'Server') = '127.0.0.1') and
        (ReadIni(LangDir + 'client.ini', 'Provisioning', 'Server') = '127.0.0.1'),
        Format('same files with the interface in %s', [KR_LANGUAGE_CODES[Lang]]));
    end;
    KRSetLanguage(OldLang);

    Writeln('-- certificate of the computer (automatic)');
    Check(not KRCertificateUsable(Pc, KR_DEVICE_CERT_FILE, kckDevice), 'no certificate yet');
    A := KREnrollDevice(Pc, '127.0.0.1', HTTP_PORT, 'PC Contabilità 1');
    Check(A.Status = kesIssued, 'issued: ' + A.Message);
    Check(KRCertificateUsable(Pc, KR_DEVICE_CERT_FILE, kckDevice), 'device.krc saved and valid');
    Pub := nil;
    Priv := KRLoadOrCreateDeviceKey(Pc + 'device.key', Pc + 'machine.secret', Pub);
    try
      Cred := KRBuildCredentials(Ca.PublicKey, KRLoadBytes(Pc + KR_DEVICE_CERT_FILE), Priv, kckDevice, KRNowUnix);
      Check(Cred.Cert.SubjectId = KRDeviceIdFromPublicKey(Pub), 'certified id ' + Cred.Cert.SubjectId);
      Check(Cred.Cert.DisplayName = 'PC Contabilità 1', 'computer name');
    except
      on E: Exception do Check(False, 'credentials: ' + E.Message);
    end;
    KRWipe(Priv);
    A := KREnrollDevice(Pc, '127.0.0.1', HTTP_PORT, 'PC Contabilità 1');
    Check((A.Status = kesIssued) and (Length(Ca.Issued) = 1), 'asking again: same certificate, no new one');

    Writeln('-- operator: request, approval by the administrator, polling');
    A := KREnrollOperator(Pc, '127.0.0.1', HTTP_PORT, OP_PASSWORD, 'Anna Verdi', 'Anna Verdi', 'PC-CONTAB');
    Check(A.Status = kesPending, 'operator request pending: ' + A.Message);
    Check(FileExists(Pc + 'operatore.key') and FileExists(Pc + 'operatore.req'), 'key and request kept');
    Check(not FileExists(Pc + KR_OPERATOR_CERT_FILE), 'no certificate before the approval');
    A := KRPollOperator(Pc, '127.0.0.1', HTTP_PORT);
    Check(A.Status = kesPending, 'polling without password: still pending');
    Store := TKREnrollStore.Create(W + 'enroll');
    try
      P := Store.Pending;
      Check((Length(P) = 1) and (P[0].RequestedId = 'anna.verdi') and (P[0].PeerIP = '127.0.0.1'),
        'the configurator sees the request (id, address)');
      if Length(P) = 1 then
      begin
        Ca.Unlock(CA_PASSWORD);
        C := Store.Approve(KREnrollRequestId(P[0].PublicKey), Ca, 'a.verdi', 'Anna Verdi', krrOperator, 180);
        Ca.Lock;
        Check(C.SubjectId = 'a.verdi', 'approved with the id chosen by the administrator');
      end;
    finally
      Store.Free;
    end;
    A := KRPollOperator(Pc, '127.0.0.1', HTTP_PORT);
    Check(A.Status = kesIssued, 'next poll: certificate issued');
    Check(KRCertificateUsable(Pc, KR_OPERATOR_CERT_FILE, kckOperator), 'operatore.krc saved and valid');
    Check(KRLoadProtectedKey(Pc + 'operatore.key', KRBytesOf(OP_PASSWORD), Priv), 'key opens with the password');
    try
      Cred := KRBuildCredentials(Ca.PublicKey, KRLoadBytes(Pc + KR_OPERATOR_CERT_FILE), Priv, kckOperator, KRNowUnix);
      Check(Cred.Cert.Role = krrOperator, 'operator credentials usable');
    except
      on E: Exception do Check(False, 'operator credentials: ' + E.Message);
    end;
    KRWipe(Priv);
    A := KREnrollOperator(Pc, '127.0.0.1', HTTP_PORT, 'sbagliata', 'x', 'x', 'x');
    Check((A.Status = kesInvalid) and (Pos('password', A.Message) > 0), 'wrong key password detected locally');

    Writeln('-- a second computer, attacks');
    Check(KRFetchServerConfig('127.0.0.1', HTTP_PORT, Txt, Err) and
      KRApplyServerConfig(Txt, Pc2, '127.0.0.1', HTTP_PORT, '', Applied, Err), 'second computer configured');
    KREd25519NewKeyPair(Priv, Pub);
    R := Default(TKREnrollRequest);
    R.Kind := kckOperator;
    R.Name := 'Intruso';
    R.RequestedId := 'admin';
    KRSignEnrollRequest(R, Priv);
    R.RequestedId := 'a.verdi';   // changed after the signature
    A := KRSendEnrollRequest('127.0.0.1', HTTP_PORT, R);
    Check(A.Status = kesInvalid, 'tampered request refused: ' + A.Message);
    R.RequestedId := 'admin';
    R.TimeUnix := KRNowUnix - 5 * 86400;
    KRSignEnrollRequest(R, Priv);
    A := KRSendEnrollRequest('127.0.0.1', HTTP_PORT, R);
    Check(A.Status = kesInvalid, 'old request of an unknown key cannot create a request: ' + A.Message);
    Check(not KREnrollRequestFromText('Kind=device'#10'PublicKey=zz', R, Why), 'garbage refused');
    A := KRSendEnrollRequest('127.0.0.1', HTTP_PORT, Default(TKREnrollRequest));
    Check(A.Status = kesInvalid, 'empty request refused');

    Writeln('-- revocation: the computer gets a new certificate');
    KRDecodeCertificate(KRLoadBytes(Pc + KR_DEVICE_CERT_FILE), C);
    Ca.Unlock(CA_PASSWORD);
    Ca.Revoke(C.Serial);
    Raw := Ca.MakeRevocationList(30);
    Ca.Lock;
    Check(Crl.Update(Raw, Ca.PublicKey, Why), 'list published to the service');
    A := KREnrollDevice(Pc, '127.0.0.1', HTTP_PORT, 'PC Contabilità 1');
    KRDecodeCertificate(KRLoadBytes(Pc + KR_DEVICE_CERT_FILE), C);
    Check((A.Status = kesIssued) and not Crl.IsRevoked(C.Serial), 'revoked certificate replaced');

    Writeln('-- rate limit');
    I := 0;
    repeat
      A := KREnrollDevice(Pc2, '127.0.0.1', HTTP_PORT, 'PC 2');
      Inc(I);
    until (A.Status <> kesIssued) or (I > 30);
    Check((A.Status = kesPending) and (I <= 21), Format('too many requests answered "retry later" after %d', [I]));
  finally
    Svc.Free;
    Ca.Free;
    Crl.Free;
    Lg.Free;
  end;
  Writeln(Format('passed %d, failed %d', [Passed, Failed]));
  if Failed = 0 then DelTree(W);
  if Failed > 0 then Halt(1);
end.
