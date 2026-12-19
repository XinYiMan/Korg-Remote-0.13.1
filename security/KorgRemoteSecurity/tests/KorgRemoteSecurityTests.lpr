{ KorgRemoteSecurity - FPCUnit tests.  KorgRemoteSecurityTests --all --format=plain }
program KorgRemoteSecurityTests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  consoletestrunner, TestKRCrypto, TestKRCertificates, TestKRPolicy, TestKRProvisioning;

var
  App: TTestRunner;
begin
  App := TTestRunner.Create(nil);
  App.Initialize;
  App.Title := 'KorgRemoteSecurity tests';
  App.Run;
  App.Free;
end.
