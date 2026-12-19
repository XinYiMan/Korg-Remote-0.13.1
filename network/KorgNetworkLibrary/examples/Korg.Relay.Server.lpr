{ ===========================================================================
  Korg.Relay.Server
  ---------------------------------------------------------------------------
  Minimal command-line host for TKorgRelayServer.

  Usage:
      Korg.Relay.Server [tcpPort]

  Defaults to TCP 5902. Press Enter to stop.
  =========================================================================== }
program Korg.Relay.Server;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Korg.Network.Types, Korg.Network.Relay;

type
  { TKorgLogEvent is "of object": a plain procedure cannot be assigned to
    it, so even this trivial log sink needs a method. }
  TLogSink = class
    procedure OnLog(Sender: TObject; const MessageText: string);
  end;

procedure TLogSink.OnLog(Sender: TObject; const MessageText: string);
begin
  Writeln(FormatDateTime('hh:nn:ss', Now), '  ', MessageText);
end;

var
  Server: TKorgRelayServer;
  TcpPort: Word;
  LogSink: TLogSink;

begin
  TcpPort := KORG_DEFAULT_RELAY_TCP_PORT;
  if ParamCount >= 1 then TcpPort := StrToIntDef(ParamStr(1), TcpPort);

  LogSink := TLogSink.Create;
  Server := TKorgRelayServer.Create(TcpPort);
  try
    Server.OnLog := @LogSink.OnLog;
    Server.Start;

    Writeln('Korg Relay Server v', KORG_LIBRARY_VERSION);
    Writeln(Format('  TCP relay port: %d', [TcpPort]));
    Writeln('Press Enter to stop.');
    Readln;
  finally
    Server.Free;
    LogSink.Free;
  end;
end.
