{ Korg Remote - administration console.
    KorgRemoteAdmin [--config=<file>] [--check] [--no-splash] }
program KorgRemoteAdmin;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, KRLang, KRUILang, KRUIShared, KRUILogo, uAdminMain;

{$R *.res}

begin
  RequireDerivedFormResource := False;
  Application.Title := _('Korg Remote - Amministrazione');
  Application.Scaled := True;
  Application.Initialize;
  if not KRUIHasFlag('check') then KRUISplashShow(_('Amministrazione'));
  Application.CreateForm(TFormAdmin, FormAdmin);
  KRUISplashDone;
  if KRUIHasFlag('check') then
  begin
    ExitCode := FormAdmin.RunCheck;
    Exit;
  end;
  Application.Run;
end.
