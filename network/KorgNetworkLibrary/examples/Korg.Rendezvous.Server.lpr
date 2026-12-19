{ ===========================================================================
  Korg.Rendezvous.Server
  ---------------------------------------------------------------------------
  Minimal command-line host for TKorgRendezvousServer.

  Usage:
      Korg.Rendezvous.Server [tcpPort] [udpPort] [relayHost] [relayPort]

  Defaults to TCP 5900 / UDP 5901, advertising a relay at 127.0.0.1:5902
  (matching Korg.Relay.Server's default). Press Enter to stop.
  =========================================================================== }
program Korg.Rendezvous.Server;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Korg.Network.Types, Korg.Network.Rendezvous;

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
  Server: TKorgRendezvousServer;
  TcpPort, UdpPort, RelayPort: Word;
  RelayHost: string;
  LogSink: TLogSink;

begin
  TcpPort := KORG_DEFAULT_RENDEZVOUS_TCP_PORT;
  UdpPort := KORG_DEFAULT_RENDEZVOUS_UDP_PORT;
  RelayHost := '127.0.0.1';
  RelayPort := KORG_DEFAULT_RELAY_TCP_PORT;

  if ParamCount >= 1 then TcpPort := StrToIntDef(ParamStr(1), TcpPort);
  if ParamCount >= 2 then UdpPort := StrToIntDef(ParamStr(2), UdpPort);
  if ParamCount >= 3 then RelayHost := ParamStr(3);
  if ParamCount >= 4 then RelayPort := StrToIntDef(ParamStr(4), RelayPort);

  LogSink := TLogSink.Create;
  Server := TKorgRendezvousServer.Create(TcpPort, UdpPort);
  try
    Server.RelayHost := RelayHost;
    Server.RelayPort := RelayPort;
    Server.OnLog := @LogSink.OnLog;
    Server.Start;

    Writeln('Korg Rendezvous Server v', KORG_LIBRARY_VERSION);
    Writeln(Format('  TCP control port : %d', [TcpPort]));
    Writeln(Format('  UDP discovery port: %d', [UdpPort]));
    Writeln(Format('  advertised relay  : %s:%d', [RelayHost, RelayPort]));
    Writeln('Press Enter to stop.');
    Readln;
  finally
    Server.Free;
    LogSink.Free;
  end;
end.
