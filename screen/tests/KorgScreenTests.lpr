{ KorgScreenLibrary automated tests (fpcunit, console).

  Run:  ./KorgScreenTests --all --format=plain
        ./KorgScreenTests --suite=TTestReconstruction --format=plain }
program KorgScreenTests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, consoletestrunner,
  KSTestUtils, TestCore, TestProtocol, TestReconstruction, TestManager;

var
  App: TTestRunner;

begin
  DefaultFormat := fPlain;
  DefaultRunAllTests := True;
  App := TTestRunner.Create(nil);
  try
    App.Initialize;
    App.Title := 'KorgScreenLibrary tests';
    App.Run;
  finally
    App.Free;
  end;
end.
