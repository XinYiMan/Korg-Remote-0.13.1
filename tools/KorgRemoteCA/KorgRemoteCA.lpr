{ Korg Remote - company certification authority, command line
  (docs/SECURITY.md §6). Same implementation (TKRAuthority) as the
  administration console KorgRemoteAdmin.

    init      <ca-dir>
    keygen    <key-file> <pub-file>                 operator key (password protected)
    device    <ca-dir> <pub-file> <name> [days]     certificate for a computer
    operator  <ca-dir> <pub-file> <id> <name> <viewer|operator|administrator> [days]
    revoke    <ca-dir> <serial>
    crl       <ca-dir> [valid-days]                 writes <ca-dir>/revocation.krl
    policy    <ca-dir> <rules.txt>                  writes <ca-dir>/policy.krp
    list      <ca-dir>
    show      <file.krc>

  rules.txt: one rule per line "device;subject;permissions;modes", e.g.
    *;role:operator;view,mouse,keyboard;attended
    KR-123-456-789;mario.rossi;view,mouse,keyboard;attended,unattended
  Passwords: KR_CA_PASSWORD / KR_KEY_PASSWORD, otherwise asked without echo. }
program KorgRemoteCA;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads, BaseUnix, termio,{$ENDIF}
  Classes, SysUtils, DateUtils,
  KRTypes, KRCrypto, KRCertificates, KRKeyStore, KRPolicy, KRAuthority;

function ReadSecret(const APrompt, AEnv: string; AConfirm: Boolean): string;

  function ReadHidden: string;
  {$IFDEF UNIX}
  var
    T, Old: Termios;
  {$ENDIF}
  begin
    {$IFDEF UNIX}
    if IsATTY(StdInputHandle) = 1 then
    begin
      TCGetAttr(StdInputHandle, Old);
      T := Old;
      T.c_lflag := T.c_lflag and not ECHO;
      TCSetAttr(StdInputHandle, TCSANOW, T);
      try
        Readln(Result);
      finally
        TCSetAttr(StdInputHandle, TCSANOW, Old);
        Writeln;
      end;
      Exit;
    end;
    {$ENDIF}
    Readln(Result);
  end;

begin
  Result := GetEnvironmentVariable(AEnv);
  if Result = '' then
  begin
    Write(APrompt, ': ');
    Result := ReadHidden;
    if AConfirm then
    begin
      Write('Ripetere: ');
      if ReadHidden <> Result then raise Exception.Create('le password non coincidono');
    end;
  end;
  if Length(Result) < 8 then raise Exception.Create('password troppo corta (minimo 8 caratteri)');
end;

function Open(const ADir: string): TKRAuthority;
begin
  if not TKRAuthority.ExistsIn(ADir) then raise Exception.Create('nessuna CA in ' + ADir);
  Result := TKRAuthority.Create(ADir);
  if not Result.Unlock(ReadSecret('Password della CA', 'KR_CA_PASSWORD', False)) then
  begin
    Result.Free;
    raise Exception.Create('password della CA errata o file danneggiato');
  end;
end;

function ParseRole(const S: string): TKRRole;
begin
  if S = 'viewer' then Result := krrViewer
  else if S = 'operator' then Result := krrOperator
  else if S = 'administrator' then Result := krrAdministrator
  else raise Exception.Create('ruolo non valido: ' + S + ' (viewer, operator, administrator)');
end;

function ParseRules(const AFile: string): TKRPolicyRules;
var
  SL: TStringList;
  P, Items: TStringArray;
  I, J: Integer;
  R: TKRPolicyRule;
  L: string;
begin
  Result := nil;
  SL := TStringList.Create;
  try
    SL.LoadFromFile(AFile);
    for I := 0 to SL.Count - 1 do
    begin
      L := Trim(SL[I]);
      if (L = '') or (L[1] = '#') then Continue;
      P := L.Split(';');
      if Length(P) <> 4 then raise Exception.CreateFmt('riga %d: servono 4 campi', [I + 1]);
      R := Default(TKRPolicyRule);
      R.Device := Trim(P[0]);
      R.Subject := Trim(P[1]);
      Items := P[2].Split(',');
      for J := 0 to High(Items) do
        case Trim(Items[J]) of
          'view': Include(R.Permissions, krpViewScreen);
          'mouse': Include(R.Permissions, krpControlMouse);
          'keyboard': Include(R.Permissions, krpControlKeyboard);
          'file': Include(R.Permissions, krpFileTransfer);
          '': ;
        else
          raise Exception.CreateFmt('riga %d: permesso sconosciuto "%s"', [I + 1, Items[J]]);
        end;
      Items := P[3].Split(',');
      for J := 0 to High(Items) do
        case Trim(Items[J]) of
          'attended': R.Flags := R.Flags or KR_RULE_ATTENDED;
          'unattended': R.Flags := R.Flags or KR_RULE_UNATTENDED;
          '': ;
        else
          raise Exception.CreateFmt('riga %d: modalità sconosciuta "%s"', [I + 1, Items[J]]);
        end;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := R;
    end;
  finally
    SL.Free;
  end;
end;

procedure Show(const AFile: string);
var
  C: TKRCertificate;
begin
  if not KRDecodeCertificate(KRLoadBytes(AFile), C) then
    raise Exception.Create('non è un certificato Korg Remote: ' + AFile);
  Writeln('certificato ', C.Serial);
  if C.Kind = kckDevice then Writeln('  tipo        computer') else Writeln('  tipo        operatore');
  Writeln('  id          ', C.SubjectId);
  Writeln('  nome        ', C.DisplayName);
  Writeln('  ruolo       ', KRRoleName(C.Role));
  Writeln('  permessi    ', KRPermissionsToText(C.Permissions));
  Writeln('  valido dal  ', FormatDateTime('yyyy-mm-dd hh:nn', UnixToDateTime(C.NotBefore)), ' UTC');
  Writeln('  valido al   ', FormatDateTime('yyyy-mm-dd hh:nn', UnixToDateTime(C.NotAfter)), ' UTC');
  Writeln('  emittente   ', KRToHex(C.IssuerKeyId));
end;

procedure Usage;
begin
  Writeln('KorgRemoteCA - autorità di certificazione aziendale di Korg Remote');
  Writeln('  init      <ca-dir>');
  Writeln('  keygen    <key-file> <pub-file>');
  Writeln('  device    <ca-dir> <pub-file> <nome> [giorni]');
  Writeln('  operator  <ca-dir> <pub-file> <id> <nome> <viewer|operator|administrator> [giorni]');
  Writeln('  revoke    <ca-dir> <seriale>');
  Writeln('  crl       <ca-dir> [giorni di validità]');
  Writeln('  policy    <ca-dir> <regole.txt>');
  Writeln('  list      <ca-dir>');
  Writeln('  show      <file.krc>');
  Writeln('  credits   (anche --credits)');
  Writeln;
  Writeln(KRCreditsLine);
end;

var
  Cmd, F: string;
  A: TKRAuthority;
  Priv, Pub: TBytes;
  C: TKRCertificate;
  E: TKRIssuedEntry;
  Days: Integer;
begin
  if ParamCount < 1 then
  begin
    Usage;
    Halt(2);
  end;
  Cmd := ParamStr(1);
  if (Cmd = 'credits') or (Cmd = '--credits') then
  begin
    Writeln(KRCreditsText('KorgRemoteCA'));
    Halt(0);
  end;
  A := nil;
  try
    try
      if (Cmd = 'init') and (ParamCount = 2) then
      begin
        A := TKRAuthority.Create(ParamStr(2));
        A.Init(ReadSecret('Nuova password della CA', 'KR_CA_PASSWORD', True));
        Writeln('CA creata in ', A.Directory);
        Writeln('  ca.pub  da distribuire a computer, operatori e server');
        Writeln('  ca.key  SEGRETA: resta su questo computer (copia di sicurezza offline)');
      end
      else if (Cmd = 'keygen') and (ParamCount = 3) then
      begin
        KREd25519NewKeyPair(Priv, Pub);
        KRSaveProtectedKey(ParamStr(2), Priv, KRBytesOf(ReadSecret('Password della chiave',
          'KR_KEY_PASSWORD', True)), KRDefaultKdfParams);
        KRSavePublicKey(ParamStr(3), Pub);
        KRWipe(Priv);
        Writeln('chiave privata: ', ParamStr(2), '   chiave pubblica: ', ParamStr(3));
      end
      else if (Cmd = 'device') and (ParamCount in [4, 5]) then
      begin
        Days := 365;
        if ParamCount = 5 then Days := StrToInt(ParamStr(5));
        A := Open(ParamStr(2));
        C := A.IssueDevice(KRLoadPublicKey(ParamStr(3)), ParamStr(4), Days, F);
        Writeln('emesso il certificato ', C.Serial, ' per ', C.SubjectId, ' (', C.DisplayName, ') -> ', F);
      end
      else if (Cmd = 'operator') and (ParamCount in [6, 7]) then
      begin
        Days := 365;
        if ParamCount = 7 then Days := StrToInt(ParamStr(7));
        A := Open(ParamStr(2));
        C := A.IssueOperator(KRLoadPublicKey(ParamStr(3)), ParamStr(4), ParamStr(5),
          ParseRole(ParamStr(6)), Days, F);
        Writeln('emesso il certificato ', C.Serial, ' per ', C.SubjectId, ' (', C.DisplayName, ') -> ', F);
      end
      else if (Cmd = 'revoke') and (ParamCount = 3) then
      begin
        A := TKRAuthority.Create(ParamStr(2));
        A.Revoke(StrToQWord(ParamStr(3)));
        Writeln('certificato ', ParamStr(3), ' revocato: generare e pubblicare la lista con "crl"');
      end
      else if (Cmd = 'crl') and (ParamCount in [2, 3]) then
      begin
        Days := 30;
        if ParamCount = 3 then Days := StrToInt(ParamStr(3));
        A := Open(ParamStr(2));
        A.MakeRevocationList(Days);
        Writeln(Format('lista di revoca scritta (%d certificati revocati): %srevocation.krl',
          [Length(A.RevokedSerials), A.Directory]));
      end
      else if (Cmd = 'policy') and (ParamCount = 3) then
      begin
        A := Open(ParamStr(2));
        A.SignPolicy(ParseRules(ParamStr(3)));
        Writeln(Format('policy firmata (%d regole): %spolicy.krp', [Length(A.CurrentPolicyRules), A.Directory]));
      end
      else if (Cmd = 'list') and (ParamCount = 2) then
      begin
        A := TKRAuthority.Create(ParamStr(2));
        for E in A.Issued do
          Writeln(Format('%5d  %-9s %-24s %-28s %-14s %s%s', [E.Serial, KRKindName(E.Kind), E.SubjectId,
            E.DisplayName, KRRoleName(E.Role), E.NotAfter, BoolToStr(E.Revoked, '  REVOCATO', '')]));
      end
      else if (Cmd = 'show') and (ParamCount = 2) then
        Show(ParamStr(2))
      else
      begin
        Usage;
        Halt(2);
      end;
    finally
      A.Free;
    end;
  except
    on Ex: Exception do
    begin
      Writeln(StdErr, 'errore: ', Ex.Message);
      Halt(1);
    end;
  end;
end.
