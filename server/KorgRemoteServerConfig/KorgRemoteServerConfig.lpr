{ Korg Remote - visual configurator of the server (rendezvous, relay,
  company CA, automatic configuration of the computers).
    KorgRemoteServerConfig [--dir=<server folder>] [--no-splash]
    KorgRemoteServerConfig --dir=<folder> --init|--list|--approve-all ...  (no window) }
program KorgRemoteServerConfig;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, KRLang, KRUILang, KRUILogo, uServerConfig;

{$R *.res}

begin
  RequireDerivedFormResource := False;
  Application.Title := _('Korg Remote - Configuratore del server');
  Application.Scaled := True;
  Application.Initialize;
  if KRScriptedMode then
  begin
    FormServerConfig := TFormServerConfig.Create(nil);
    try
      ExitCode := FormServerConfig.RunScripted;
    finally
      FormServerConfig.Free;
    end;
    Exit;
  end;
  KRUISplashShow(_('Configuratore del server'));
  Application.CreateForm(TFormServerConfig, FormServerConfig);
  KRUISplashDone;
  Application.Run;
end.
