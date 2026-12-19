{ Korg Remote - one program to receive assistance (resident, notification
  area) and to give it.

    KorgRemote [--minimized] [--datadir=<dir>] [--host-config=<file>]
               [--client-config=<file>] [--server=<host[:port]>|auto]
               [--no-host] [--no-setup] [--no-splash]
               [--connect=<id> [--unattended] [--viewonly]
                [--selftest=<png>] [--selftest-input=<x>,<y>,<text>]]

  --server   configures the computer from the company server without
             questions (also --server=auto: first server found in the LAN)
  --no-host  only gives assistance (implied by --selftest)
  --no-splash  no start screen with the logo (never shown with --minimized
             or --selftest)
  --set-access-password
             sets the personal access password of this computer (attended
             sessions) from the KR_ACCESS_PASSWORD environment variable,
             or removes it when the variable is empty, then exits

  Only one process per computer and data directory receives assistance:
  a second start only shows a message, or, with --connect, gives
  assistance without the "receive" part. }
program KorgRemote;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, Dialogs, SysUtils, KRLang, KRUILang, KRUIShared, KRUILogo, KRProvisioning, KRProvisionClient, uHostPanel, uMain;

{$R *.res}

{ --server=<host[:port]>|auto : configuration without questions }
procedure ConfigureFromCommandLine;
var
  S, H, Txt, Err: string;
  P: Word;
  L: TKRServerInfos;
  A: TKRAppliedConfig;
begin
  S := KRUIParam('server');
  if S = '' then Exit;
  if SameText(S, 'auto') then
  begin
    L := KRDiscoverServers(KR_DISCOVERY_DEFAULT_PORT, 2000, []);
    if Length(L) = 0 then
    begin
      Writeln(StdErr, 'KorgRemote: no server found in the network');
      Exit;
    end;
    H := L[0].Host;
    P := L[0].Port;
  end
  else
    KRSplitHostPort(S, H, P);
  if KRFetchServerConfig(H, P, Txt, Err) and
     KRApplyServerConfig(Txt, KRUIConfigDir, H, P, KRUIAppSetting('CaFingerprint'), A, Err) then
  begin
    Writeln(Format('KorgRemote: configured for "%s" (%s:%d), CA fingerprint %s',
      [A.ServerName, H, P, A.Fingerprint]));
    Flush(Output);
  end
  else
    Writeln(StdErr, 'KorgRemote: configuration from ', H, ' failed: ', Err);
end;

{ --set-access-password : scripted installations }
procedure SetAccessPasswordFromEnvironment;
var
  Pwd: string;
begin
  Pwd := GetEnvironmentVariable('KR_ACCESS_PASSWORD');
  if (Pwd <> '') and (Length(Pwd) < KR_PERSONAL_PASSWORD_MIN) then
  begin
    Writeln(StdErr, Format('KorgRemote: the password must have at least %d characters',
      [KR_PERSONAL_PASSWORD_MIN]));
    Halt(2);
  end;
  KRHostSetPersonalPassword(KRUIConfigFile('host'), Pwd);
  if Pwd = '' then
    Writeln('KorgRemote: personal access password removed (random password)')
  else
    Writeln('KorgRemote: personal access password set in ', KRUIConfigFile('host'));
  Writeln('KorgRemote: a running Korg Remote applies it at its next start');
  Halt(0);
end;

var
  HostEnabled: Boolean;
  WaitStart: QWord;
begin
  RequireDerivedFormResource := False;
  Application.Title := 'Korg Remote';
  Application.Scaled := True;
  Application.Initialize;
  if KRUIHasFlag('set-access-password') then SetAccessPasswordFromEnvironment;
  HostEnabled := not KRUIHasFlag('no-host') and (KRUIParam('selftest') = '');
  // one process per computer receives assistance (autostart + menu)
  if HostEnabled and KRUIRestarted then
  begin
    // new language: the previous process is closing its sessions
    WaitStart := GetTickCount64;
    while not KRUISingleInstance('host') and (GetTickCount64 - WaitStart < 20000) do Sleep(200);
  end;
  if HostEnabled and not KRUISingleInstance('host') then
  begin
    if KRUIParam('connect') = '' then
    begin
      if not KRUIHasFlag('minimized') then
        MessageDlg(_('Korg Remote è già in esecuzione (icona nell''area di notifica).'), mtInformation, [mbOK], 0);
      Halt(0);
    end;
    HostEnabled := False;
  end;
  ConfigureFromCommandLine;
  MainHostEnabled := HostEnabled;
  // start screen with the logo (not at the automatic start nor in the self-test)
  if not KRUIHasFlag('minimized') and (KRUIParam('selftest') = '') then
    KRUISplashShow;
  Application.CreateForm(TFormMain, FormMain);
  KRUISplashDone;
  Application.Run;
end.
