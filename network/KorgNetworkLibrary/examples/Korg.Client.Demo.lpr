{ ===========================================================================
  Korg.Client.Demo
  ---------------------------------------------------------------------------
  Command-line client demonstrating the full TKorgClient / IKorgPeerSession
  flow end to end:

      1. connects to a rendezvous server and registers
      2. prints its own Client ID
      3. asks the operator for a peer ID to connect to
      4. negotiates a connection (UDP direct / TCP direct / relay)
      5. prints which method was actually selected
      6. keeps the session alive, sending/receiving chat text and files
      7. exits cleanly on /quit

  Run two instances (in two terminals, against the same rendezvous+relay)
  to test a real peer-to-peer session on localhost:

      Korg.Rendezvous.Server &
      Korg.Relay.Server &
      Korg.Client.Demo 127.0.0.1        (note the printed KORG-XXXXXX id)
      Korg.Client.Demo 127.0.0.1        (in a second terminal, connect to it)

  Console commands once connected:
      /file <path>   send a file (reliable, chunked, resumable-by-design)
      /quit          close the session and exit
      anything else  sent as a reliable chat message

  All the event properties on TKorgClient/IKorgPeerSession are "of object"
  method pointers, so every handler below is a method of TDemoApp rather
  than a plain procedure.
  =========================================================================== }
program Korg.Client.Demo;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, SyncObjs,
  Korg.Network.Types, Korg.Network.Session, Korg.Network.Client;

const
  MethodNames: array[TKorgConnectionMethod] of string =
    ('unknown', 'UDP direct', 'TCP direct', 'relay');
  StateNames: array[TKorgClientState] of string =
    ('Disconnected', 'Connecting', 'Registered', 'Negotiating', 'Connected', 'Stopping');

type
  TDemoApp = class
  private
    FClient: TKorgClient;
    FSession: IKorgPeerSession;
    FConsoleLock: TCriticalSection;
    procedure SafeWriteln(const S: string);
    procedure HookSessionEvents;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Run;

    // TKorgClient events
    procedure OnLog(Sender: TObject; const MessageText: string);
    procedure OnClientError(Sender: TObject; const AMessage: string);
    procedure OnClientStateChanged(Sender: TObject; AOldState, ANewState: TKorgClientState);
    procedure OnClientConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);

    // IKorgPeerSession events
    procedure OnSessionData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind; const AData: TBytes);
    procedure OnSessionDisconnected(Sender: TObject; const AReason: string);
    procedure OnMessageFailed(Sender: TObject; AMessageId: Int64; AChannel: Word);
    procedure OnFileStarted(Sender: TObject; const ATransferId, AFileName: string; ATotalBytes: Int64);
    procedure OnFileProgress(Sender: TObject; const AProgress: TKorgFileProgress);
    procedure OnFileCompleted(Sender: TObject; const ATransferId, AReason: string);
    procedure OnFileFailed(Sender: TObject; const ATransferId, AReason: string);
  end;

constructor TDemoApp.Create;
begin
  inherited Create;
  FConsoleLock := TCriticalSection.Create;
  FClient := TKorgClient.Create;
end;

destructor TDemoApp.Destroy;
begin
  FClient.Free;
  FConsoleLock.Free;
  inherited Destroy;
end;

procedure TDemoApp.SafeWriteln(const S: string);
begin
  FConsoleLock.Enter;
  try
    Writeln(S);
  finally
    FConsoleLock.Leave;
  end;
end;

procedure TDemoApp.OnLog(Sender: TObject; const MessageText: string);
begin
  SafeWriteln('[log] ' + MessageText);
end;

procedure TDemoApp.OnClientError(Sender: TObject; const AMessage: string);
begin
  SafeWriteln('[error] ' + AMessage);
end;

procedure TDemoApp.OnClientStateChanged(Sender: TObject; AOldState, ANewState: TKorgClientState);
begin
  SafeWriteln(Format('[state] %s -> %s', [StateNames[AOldState], StateNames[ANewState]]));
end;

procedure TDemoApp.OnSessionData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind;
  const AData: TBytes);
begin
  if AChannel = korgChannelChat then
    SafeWriteln('peer> ' + KorgBytesToStr(AData))
  else
    SafeWriteln(Format('[data] channel=%d kind=%d bytes=%d', [AChannel, Ord(AKind), Length(AData)]));
end;

procedure TDemoApp.OnSessionDisconnected(Sender: TObject; const AReason: string);
begin
  SafeWriteln('[session] disconnected: ' + AReason);
end;

procedure TDemoApp.OnMessageFailed(Sender: TObject; AMessageId: Int64; AChannel: Word);
begin
  SafeWriteln(Format('[reliable] message %d on channel %d ultimately failed (retries exhausted)',
    [AMessageId, AChannel]));
end;

procedure TDemoApp.OnFileStarted(Sender: TObject; const ATransferId, AFileName: string; ATotalBytes: Int64);
begin
  SafeWriteln(Format('[file] %s started (%s, %d bytes)', [ATransferId, AFileName, ATotalBytes]));
end;

procedure TDemoApp.OnFileProgress(Sender: TObject; const AProgress: TKorgFileProgress);
begin
  SafeWriteln(Format('[file] %s: %d/%d bytes (%.1f%%)',
    [AProgress.TransferId, AProgress.BytesTransferred, AProgress.TotalBytes, AProgress.Percentage]));
end;

procedure TDemoApp.OnFileCompleted(Sender: TObject; const ATransferId, AReason: string);
begin
  SafeWriteln(Format('[file] %s completed -> %s', [ATransferId, AReason]));
end;

procedure TDemoApp.OnFileFailed(Sender: TObject; const ATransferId, AReason: string);
begin
  SafeWriteln(Format('[file] %s FAILED: %s', [ATransferId, AReason]));
end;

procedure TDemoApp.HookSessionEvents;
begin
  FSession.SetOnData(@OnSessionData);
  FSession.SetOnDisconnected(@OnSessionDisconnected);
  FSession.SetOnMessageFailed(@OnMessageFailed);
  FSession.SetOnFileTransferStarted(@OnFileStarted);
  FSession.SetOnFileTransferProgress(@OnFileProgress);
  FSession.SetOnFileTransferCompleted(@OnFileCompleted);
  FSession.SetOnFileTransferFailed(@OnFileFailed);
end;

procedure TDemoApp.OnClientConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
begin
  FSession := ASession;
  SafeWriteln(Format('[connected] peer=%s method=%s',
    [APeerId, MethodNames[FSession.ConnectionMethod]]));
  HookSessionEvents;
end;

procedure TDemoApp.Run;
var
  RendezvousHost, PeerId, FilePath, Line: string;
  TcpPort, UdpPort: Word;
begin
  RendezvousHost := '127.0.0.1';
  TcpPort := KORG_DEFAULT_RENDEZVOUS_TCP_PORT;
  UdpPort := KORG_DEFAULT_RENDEZVOUS_UDP_PORT;
  if ParamCount >= 1 then RendezvousHost := ParamStr(1);
  if ParamCount >= 2 then TcpPort := StrToIntDef(ParamStr(2), TcpPort);
  if ParamCount >= 3 then UdpPort := StrToIntDef(ParamStr(3), UdpPort);

  FClient.OnLog := @OnLog;
  FClient.OnError := @OnClientError;
  FClient.OnConnectionStateChanged := @OnClientStateChanged;
  FClient.OnConnected := @OnClientConnected;

  FClient.Configure(RendezvousHost, TcpPort, UdpPort);
  Writeln('Registering with rendezvous ', RendezvousHost, ':', TcpPort, ' ...');
  if not FClient.Register(KORG_DEFAULT_NEGOTIATION_TIMEOUT_MS) then
  begin
    Writeln('Registration failed - is the rendezvous server running?');
    Halt(1);
  end;
  Writeln('Registered. Your Client ID is: ', FClient.ClientId);

  Write('Enter peer Client ID to connect to (blank = wait for an incoming connection): ');
  Readln(PeerId);
  PeerId := Trim(PeerId);

  if PeerId <> '' then
  begin
    Writeln('Connecting to ', PeerId, ' ...');
    try
      FSession := FClient.ConnectToPeer(PeerId, KORG_DEFAULT_NEGOTIATION_TIMEOUT_MS);
      Writeln('Connected via ', MethodNames[FSession.ConnectionMethod]);
      HookSessionEvents;
    except
      on E: Exception do
      begin
        Writeln('Connection failed: ', E.Message);
        Halt(1);
      end;
    end;
  end
  else
    Writeln('Waiting for an incoming connection (give your Client ID to the other side) ...');

  Writeln('Type text to send as chat, "/file <path>" to send a file, "/quit" to exit.');
  repeat
    Readln(Line);
    if not Assigned(FSession) then
    begin
      SafeWriteln('(no active session yet)');
      Continue;
    end;
    if Line = '/quit' then
      Break
    else if Copy(Line, 1, 6) = '/file ' then
    begin
      FilePath := Trim(Copy(Line, 7, MaxInt));
      try
        SafeWriteln('Sending file: ' + FilePath);
        FSession.SendFile(FilePath);
      except
        on E: Exception do
          SafeWriteln('Could not send file: ' + E.Message);
      end;
    end
    else if Line <> '' then
      FSession.SendReliable(korgChannelChat, KorgBytes(Line));
  until False;

  if Assigned(FSession) then
    FSession.Close;
  FClient.Stop;
end;

var
  App: TDemoApp;
begin
  App := TDemoApp.Create;
  try
    App.Run;
  finally
    App.Free;
  end;
end.
