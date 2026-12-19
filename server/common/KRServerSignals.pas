{ Korg Remote servers - termination signals (SIGTERM / SIGINT / SIGHUP on
  Unix, Ctrl+C on Windows) turned into a flag the main loop polls, so the
  services stop in order (audit, sessions). }
unit KRServerSignals;

{$mode objfpc}{$H+}

interface

procedure KRInstallServerSignals;
function KRStopRequested: Boolean;

implementation

uses
  {$IFDEF UNIX}BaseUnix{$ENDIF}{$IFDEF WINDOWS}Windows{$ENDIF};

var
  GStop: LongInt = 0;

{$IFDEF UNIX}
procedure OnSignal(Sig: cint); cdecl;
begin
  GStop := 1;
end;
{$ENDIF}
{$IFDEF WINDOWS}
function OnCtrl(CtrlType: DWORD): BOOL; stdcall;
begin
  GStop := 1;
  Result := True;
end;
{$ENDIF}

procedure KRInstallServerSignals;
{$IFDEF UNIX}
var
  NA: SigActionRec;
{$ENDIF}
begin
  {$IFDEF UNIX}
  FillChar(NA, SizeOf(NA), 0);
  NA.sa_handler := SigActionHandler(@OnSignal);
  fpSigAction(SIGTERM, @NA, nil);
  fpSigAction(SIGINT, @NA, nil);
  fpSigAction(SIGHUP, @NA, nil);
  {$ENDIF}
  {$IFDEF WINDOWS}
  SetConsoleCtrlHandler(@OnCtrl, True);
  {$ENDIF}
end;

function KRStopRequested: Boolean;
begin
  Result := GStop <> 0;
end;

end.
