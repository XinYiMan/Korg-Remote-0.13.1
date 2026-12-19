{ Korg Remote - relay server (Linux service / console).
    KorgRemoteRelay [--config=/etc/korgremote/relay.ini]
    KorgRemoteRelay --credits
  Stops cleanly on SIGTERM / SIGINT. Logs on standard output (journald). }
program KorgRemoteRelay;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, KRTypes, KRServerSignals, KRRelayService;

type
  TLog = class
    procedure OnLog(Sender: TObject; const S: string);
  end;

procedure TLog.OnLog(Sender: TObject; const S: string);
begin
  Writeln(FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), '  ', S);
  Flush(Output);
end;

function ConfigFile: string;
var
  I: Integer;
begin
  Result := '/etc/korgremote/relay.ini';
  for I := 1 to ParamCount do
    if Pos('--config=', ParamStr(I)) = 1 then
      Result := Copy(ParamStr(I), 10, MaxInt);
end;

var
  Svc: TKRRelayService;
  L: TLog;
begin
  if (ParamCount >= 1) and (ParamStr(1) = '--credits') then
  begin
    Writeln(KRCreditsText('KorgRemoteRelay'));
    Halt(0);
  end;
  L := TLog.Create;
  L.OnLog(nil, KRCreditsLine);
  try
    try
      Svc := TKRRelayService.Create(KRLoadRelayConfig(ConfigFile));
    except
      on E: Exception do
      begin
        Writeln(StdErr, 'KorgRemoteRelay: ', E.Message);
        Halt(1);
      end;
    end;
    try
      Svc.OnLog := @L.OnLog;
      KRInstallServerSignals;
      Svc.Start;
      while not KRStopRequested do
      begin
        Sleep(200);
        Svc.Step;
      end;
      L.OnLog(nil, 'stopping');
      Svc.Stop;
    finally
      Svc.Free;
    end;
  finally
    L.Free;
  end;
end.
