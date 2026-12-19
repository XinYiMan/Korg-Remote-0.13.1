{ KorgRemoteManager - FPCUnit tests of the components (worker, audit,
  development handshake, record protection, random).
    KRManagerUnitTests --all --format=plain }
program KRManagerUnitTests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  consoletestrunner, TestKRManagerUnits, TestKRSecure, TestKRFiles;

var
  App: TTestRunner;
begin
  App := TTestRunner.Create(nil);
  App.Initialize;
  App.Title := 'KorgRemoteManager unit tests';
  App.Run;
  App.Free;
end.
