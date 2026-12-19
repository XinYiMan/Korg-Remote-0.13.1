{ KorgRemoteCommon - FPCUnit console test runner.
    KorgRemoteCommonTests --all --format=plain }
program KorgRemoteCommonTests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  consoletestrunner,
  TestKRCore, TestKRProtocol, TestKRLang;

var
  App: TTestRunner;
begin
  App := TTestRunner.Create(nil);
  App.Initialize;
  App.Title := 'KorgRemoteCommon tests';
  App.Run;
  App.Free;
end.
