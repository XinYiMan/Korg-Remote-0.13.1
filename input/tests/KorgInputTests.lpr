{ KorgInputLibrary automated tests (fpcunit, console).

  Run:  ./KorgInputTests --all --format=plain
        ./KorgInputTests --suite=TTestSecurity --format=plain }
program KorgInputTests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  Classes, SysUtils, consoletestrunner,
  TestKeyboard, TestUnicode, TestProtocol, TestCoordinates, TestSecurity,
  TestEndToEnd, TestPlatformHelpers
  {$IFDEF KI_WITH_SCREEN}, TestScreenBridge{$ENDIF};

var
  App: TTestRunner;

begin
  DefaultFormat := fPlain;
  DefaultRunAllTests := True;
  App := TTestRunner.Create(nil);
  try
    App.Initialize;
    App.Title := 'KorgInputLibrary tests';
    App.Run;
  finally
    App.Free;
  end;
end.
