{ ===========================================================================
  Korg.Client.GUI
  ---------------------------------------------------------------------------
  Graphical (LCL) test client for the Korg Network Library.

  Usage:  Korg.Client.GUI [rendezvousHost [tcpPort [udpPort]]] [options]

    --registra        register automatically at startup
    --connetti=ID     register, then connect to peer ID (e.g. KORG-AB12CD)
    --no-udp          disable UDP hole punching (TCP direct or relay)
    --no-tcp          disable TCP direct
    --relay           --no-udp + --no-tcp: force the relay
    --download=DIR    folder for received files

  Without options the values only pre-fill the fields and nothing starts
  until you press "Registra".

  Start two instances against the same Rendezvous + Relay servers, register
  both, paste one's ID into the other and press "Connetti". See
  docs/GUIDA_TEST.md for the full test procedure.
  =========================================================================== }
program Korg.Client.GUI;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms,
  Korg.ClientGui.Main;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Title := 'Korg Client';
  Application.Initialize;
  Application.CreateForm(TKorgMainForm, KorgMainForm);
  Application.Run;
end.
