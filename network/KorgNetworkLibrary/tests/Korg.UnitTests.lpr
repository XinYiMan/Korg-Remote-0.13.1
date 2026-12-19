{ ===========================================================================
  Korg.UnitTests
  ---------------------------------------------------------------------------
  FPCUnit console test runner for Korg.Tests.Protocol (see requirements
  section 22, "Unit tests"). Uses FPC's bundled fcl-fpcunit package, so it
  needs no Lazarus IDE package installation - only the KorgNetworkLibrary
  package itself.

  Usage:
      Korg.UnitTests --all              run everything, human-readable
      Korg.UnitTests --format=plain     plain text (good for CI logs)
      Korg.UnitTests --list             list all registered tests
      Korg.UnitTests -o result.xml -a   XML report to file

  Exit code is non-zero if any test fails, so it is CI-friendly.
  =========================================================================== }
program Korg.UnitTests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF} // v0.3 tests start real session threads
  consoletestrunner,
  Korg.Tests.Protocol,
  Korg.Tests.V03;

type
  TKorgTestRunner = class(TTestRunner)
  end;

var
  Application: TKorgTestRunner;
begin
  Application := TKorgTestRunner.Create(nil);
  Application.Initialize;
  Application.Title := 'Korg Network Library Unit Tests';
  Application.Run;
  Application.Free;
end.
