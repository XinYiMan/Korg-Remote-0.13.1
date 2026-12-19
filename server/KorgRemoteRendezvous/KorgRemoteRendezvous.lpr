{ Korg Remote - rendezvous server (Linux service / console).
    KorgRemoteRendezvous [--config=/etc/korgremote/rendezvous.ini]
    KorgRemoteRendezvous --credits
  Stops cleanly on SIGTERM / SIGINT. Logs on standard output (journald). }
program KorgRemoteRendezvous;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, KRTypes, KRServerSignals, KRRendezvousService;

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
  Result := '/etc/korgremote/rendezvous.ini';
  for I := 1 to ParamCount do
    if Pos('--config=', ParamStr(I)) = 1 then
      Result := Copy(ParamStr(I), 10, MaxInt);
end;

var
  Svc: TKRRendezvousService;
  L: TLog;
begin
  if (ParamCount >= 1) and (ParamStr(1) = '--credits') then
  begin
    Writeln(KRCreditsText('KorgRemoteRendezvous'));
    Halt(0);
  end;
  L := TLog.Create;
  L.OnLog(nil, KRCreditsLine);
  try
    try
      Svc := TKRRendezvousService.Create(KRLoadRendezvousConfig(ConfigFile));
    except
      on E: Exception do
      begin
        Writeln(StdErr, 'KorgRemoteRendezvous: ', E.Message);
        Halt(1);
      end;
    end;
    try
      Svc.OnLog := @L.OnLog;
      KRInstallServerSignals;
      Svc.Start;
      L.OnLog(nil, 'Korg Remote rendezvous started (' + ConfigFile + ')');
      while not KRStopRequested do
        Sleep(200);
      L.OnLog(nil, 'stopping');
      Svc.Stop;
    finally
      Svc.Free;
    end;
  finally
    L.Free;
  end;
end.
