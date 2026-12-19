{ ===========================================================================
  Korg.Network.Transport
  ---------------------------------------------------------------------------
  Transport abstraction: IKorgTransport hides whether a persistent peer
  session actually runs over direct UDP, direct TCP or a relay. Every
  implementation exposes exactly the same tiny surface:

      Connect / Disconnect / Connected / SendFrame / OnFrame / OnDisconnected

  Korg.Network.Session (the next layer up) only ever talks to
  IKorgTransport - it has no Indy-specific code at all. This is the only
  unit, together with Korg.Network.Client, Korg.Network.Rendezvous and
  Korg.Network.Relay, that uses Indy directly.

  Design note on threading:
  A transport is always constructed AFTER the underlying socket has already
  completed its low-level handshake (UDP punch, TCP connect, or relay
  pairing). Constructing/"Connect"-ing a transport promotes an already
  live socket into a frame-pumping, persistent object; it never performs
  the handshake itself (that is negotiation logic, owned by
  Korg.Network.Client).
  =========================================================================== }
unit Korg.Network.Transport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs,
  IdGlobal, IdTCPConnection, IdTCPClient, IdUDPServer, IdSocketHandle,
  IdException, IdIOHandler, IdIOHandlerSocket,
  Korg.Network.Types, Korg.Network.Protocol;

type
  TKorgRawFrameEvent = procedure(Sender: TObject; ACommand: TKorgCommand; const APayload: TBytes) of object;
  TKorgRawNotifyEvent = procedure(Sender: TObject; const AReason: string) of object;

  { ------------------------------------------------------------------------
    TKorgFramedConnection: reusable read/write wrapper around any
    TIdTCPConnection (works identically for an outbound TIdTCPClient and
    for an inbound TIdContext.Connection). Centralizes frame parsing and
    write serialization so this logic exists exactly once in the whole
    library, used by the rendezvous control channel, the relay forwarder,
    the client's control connection and TKorgTcpFramedTransport. }
  TKorgFramedConnection = class
  private
    FConnection: TIdTCPConnection;
    FOwnsConnection: Boolean;
    FMaxFrameSize: Integer;
    FWriteLock: TCriticalSection;
  public
    constructor Create(AConnection: TIdTCPConnection; AOwnsConnection: Boolean = False;
      AMaxFrameSize: Integer = KORG_MAX_FRAME_SIZE);
    destructor Destroy; override;

    { Blocks until one complete, valid frame has been read. Returns False
      if the connection was closed or a malformed frame was encountered
      (either way, the caller must stop pumping and treat this as a
      disconnect). }
    function ReadOneFrame(out AFrame: TKorgFrame): Boolean;

    { Thread-safe write of one frame. Returns False if the write failed
      (connection already gone). }
    function WriteFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;

    function Connected: Boolean;
    procedure Disconnect;

    property Connection: TIdTCPConnection read FConnection;
  end;

  { ------------------------------------------------------------------------
    IKorgTransport: the single abstraction Korg.Network.Session depends on. }
  IKorgTransport = interface
    function GetMethod: TKorgConnectionMethod;
    function GetConnected: Boolean;
    function GetDescription: string;

    { Starts pumping frames (spawns a background reader where needed).
      Returns False if the transport is already disconnected/unusable. }
    function Connect: Boolean;
    procedure Disconnect;
    function SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;

    procedure SetOnFrame(AHandler: TKorgRawFrameEvent);
    procedure SetOnDisconnected(AHandler: TKorgRawNotifyEvent);

    property Method: TKorgConnectionMethod read GetMethod;
    property Connected: Boolean read GetConnected;
    property Description: string read GetDescription;
  end;

  { ------------------------------------------------------------------------
    TKorgUdpTransport: wraps an already-bound, already-punched TIdUDPServer.
    The socket is never closed after the NAT-traversal handshake; this
    class merely takes over its OnUDPRead event and restricts traffic to
    the confirmed peer endpoint. }
  TKorgUdpTransport = class(TInterfacedObject, IKorgTransport)
  private
    FServer: TIdUDPServer;
    FOwnsServer: Boolean;
    FRemoteHost: string;
    FRemotePort: Word;
    FConnected: Boolean;
    FLock: TCriticalSection;
    FHooksOwnEvent: Boolean;
    FOnFrame: TKorgRawFrameEvent;
    FOnDisconnected: TKorgRawNotifyEvent;
    procedure HandleUDPRead(AThread: TIdUDPListenerThread; const AData: TIdBytes;
      ABinding: TIdSocketHandle);
    procedure ProcessDatagram(const AData: TBytes; const ASourceIP: string; ASourcePort: Word);
  public
    { AHookOwnEvent = True (default): this transport takes over the
      server's OnUDPRead exclusively - simple, but only one peer can ever
      use this socket. Pass False when an owner (Korg.Network.Client) needs
      to demultiplex one shared, NAT-punched UDP socket across the
      rendezvous control channel and several concurrent peer sessions; in
      that mode the owner must call InjectDatagram for every datagram
      whose source matches this transport's confirmed remote endpoint. }
    constructor Create(AServer: TIdUDPServer; AOwnsServer: Boolean;
      const ARemoteHost: string; ARemotePort: Word; AHookOwnEvent: Boolean = True);
    destructor Destroy; override;

    function GetMethod: TKorgConnectionMethod;
    function GetConnected: Boolean;
    function GetDescription: string;
    function Connect: Boolean;
    procedure Disconnect;
    function SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
    procedure SetOnFrame(AHandler: TKorgRawFrameEvent);
    procedure SetOnDisconnected(AHandler: TKorgRawNotifyEvent);

    { Used only when this transport was created with AHookOwnEvent = False:
      the owner feeds it every datagram from the shared socket; datagrams
      whose source does not match the confirmed remote endpoint are
      ignored (the owner is expected to have already routed them
      elsewhere). Returns True if the datagram belonged to this transport
      and was dispatched (or discarded as malformed/duplicate). }
    function InjectDatagram(const AData: TBytes; const ASourceIP: string; ASourcePort: Word): Boolean;
    function MatchesSource(const ASourceIP: string; ASourcePort: Word): Boolean;
  end;

  { Forward declaration for the reader thread used by outbound stream
    transports (TCP-direct initiator and Relay - both always dial out). }
  TKorgTcpFramedTransport = class;

  TKorgFrameReaderThread = class(TThread)
  private
    FOwner: TKorgTcpFramedTransport;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgTcpFramedTransport);
  end;

  { ------------------------------------------------------------------------
    TKorgTcpFramedTransport: wraps a TKorgFramedConnection, used for both
    TCP-direct and Relay transports (they are wire-identical once the
    initial handshake/pairing is done - only the Method label differs).

    Two operating modes:
      * Outbound (ASpawnReaderThread = True): this class owns a background
        TKorgFrameReaderThread that continuously reads frames. Used for
        the TCP-direct initiator and for both sides of a Relay connection
        (both peers always dial the relay).
      * Inline (ASpawnReaderThread = False): no thread is spawned; the
        owner (Korg.Network.Client's inbound TIdTCPServer) drives reading
        by calling PumpOnce() once per Indy OnExecute invocation, reusing
        Indy's own per-connection thread instead of adding a new one. }
  TKorgTcpFramedTransport = class(TInterfacedObject, IKorgTransport)
  private
    FFramedConnection: TKorgFramedConnection;
    FMethod: TKorgConnectionMethod;
    FSpawnReaderThread: Boolean;
    FReaderThread: TKorgFrameReaderThread;
    FConnected: Boolean;
    FOnFrame: TKorgRawFrameEvent;
    FOnDisconnected: TKorgRawNotifyEvent;
    FLock: TCriticalSection;
    procedure DoDisconnected(const AReason: string);
  public
    constructor Create(AFramedConnection: TKorgFramedConnection;
      AMethod: TKorgConnectionMethod; ASpawnReaderThread: Boolean);
    destructor Destroy; override;

    function GetMethod: TKorgConnectionMethod;
    function GetConnected: Boolean;
    function GetDescription: string;
    function Connect: Boolean;
    procedure Disconnect;
    function SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
    procedure SetOnFrame(AHandler: TKorgRawFrameEvent);
    procedure SetOnDisconnected(AHandler: TKorgRawNotifyEvent);

    { Used only in inline mode by the owner's Indy server thread. Reads and
      dispatches exactly one frame. Returns False when the connection has
      closed (the caller should stop invoking PumpOnce and tear down). }
    function PumpOnce: Boolean;
  end;

{ Convenience constructors -------------------------------------------------}

{ Dials out to AHost:APort and returns a live TIdTCPClient, or raises
  EKorgConnectionException. Caller owns the result. }
function KorgDialTcp(const AHost: string; APort: Word; ATimeoutMs: Integer): TIdTCPClient;

implementation

{$IFDEF UNIX}
uses
  BaseUnix;
{$ENDIF}

{ ===========================================================================
  TKorgFramedConnection
  =========================================================================== }

constructor TKorgFramedConnection.Create(AConnection: TIdTCPConnection;
  AOwnsConnection: Boolean; AMaxFrameSize: Integer);
begin
  inherited Create;
  FConnection := AConnection;
  FOwnsConnection := AOwnsConnection;
  FMaxFrameSize := AMaxFrameSize;
  FWriteLock := TCriticalSection.Create;
end;

destructor TKorgFramedConnection.Destroy;
begin
  if FOwnsConnection and Assigned(FConnection) then
  begin
    try
      FConnection.Disconnect;
    except
      // best-effort
    end;
    FConnection.Free;
  end;
  FWriteLock.Free;
  inherited Destroy;
end;

function TKorgFramedConnection.ReadOneFrame(out AFrame: TKorgFrame): Boolean;
var
  Header: TIdBytes;
  PayloadBuf: TIdBytes;
  PayloadLen: Integer;
  Cmd: TKorgCommand;
  ByteVal: Byte;
begin
  Result := False;
  try
    if not FConnection.Connected then Exit;

    SetLength(Header, 0);
    FConnection.IOHandler.ReadBytes(Header, KORG_FRAME_HEADER_SIZE, False);
    if Length(Header) <> KORG_FRAME_HEADER_SIZE then Exit;

    if (Header[0] <> KORG_FRAME_MAGIC[0]) or (Header[1] <> KORG_FRAME_MAGIC[1]) or
       (Header[2] <> KORG_FRAME_MAGIC[2]) or (Header[3] <> KORG_FRAME_MAGIC[3]) then Exit;
    if Header[4] <> KORG_PROTOCOL_VERSION then Exit;

    PayloadLen := Integer(KorgReadUInt32BE(TBytes(Header), 5));
    if (PayloadLen < 0) or (PayloadLen > FMaxFrameSize) then Exit;

    ByteVal := Header[9];
    if (ByteVal < Ord(Low(TKorgCommand))) or (ByteVal > Ord(High(TKorgCommand))) then Exit;
    Cmd := TKorgCommand(ByteVal);

    SetLength(PayloadBuf, 0);
    if PayloadLen > 0 then
      FConnection.IOHandler.ReadBytes(PayloadBuf, PayloadLen, False);

    AFrame.Command := Cmd;
    SetLength(AFrame.Payload, PayloadLen);
    if PayloadLen > 0 then
      Move(PayloadBuf[0], AFrame.Payload[0], PayloadLen);

    Result := True;
  except
    on E: Exception do
      Result := False; // connection closed, timed out, or reset - treat as disconnect
  end;
end;

function TKorgFramedConnection.WriteFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
var
  Wire: TBytes;
begin
  Result := False;
  FWriteLock.Enter;
  try
    try
      // NOT FConnection.Connected: see TKorgFramedConnection.Connected.
      if not Connected then Exit;
      Wire := KorgEncodeFrame(ACommand, APayload);
      FConnection.IOHandler.Write(TIdBytes(Wire), Length(Wire));
      Result := True;
    except
      on E: Exception do
        Result := False;
    end;
  finally
    FWriteLock.Leave;
  end;
end;

function TKorgFramedConnection.Connected: Boolean;
var
  H: TIdIOHandler;
begin
  { IMPORTANT: this must NOT call TIdTCPConnection.Connected.
    Indy's TIdIOHandlerStack.Connected performs ReadFromSource(), i.e. it
    reads pending bytes from the socket into the IOHandler's InputBuffer.
    This method is called from many threads (session sender, heartbeat,
    application, the relay forwarding the OTHER peer's traffic) while the
    connection's single reader thread is blocked in ReadBytes on that same
    InputBuffer. TIdBuffer is not thread-safe, so the concurrent read
    corrupts the byte stream: frames get mangled and the reader reports
    "connection closed or protocol error". It is rarely visible with small
    chat messages but deterministic under file-transfer load.
    Here we only inspect state flags, never touching the socket. A remote
    close is still detected promptly by the reader thread itself.

    For an accept-side connection (AOwnsConnection = False) the underlying
    TIdContext/TIdTCPConnection's lifetime is managed by Indy's own
    per-connection thread; treat any failure to even ask as "not
    connected" rather than letting it crash the caller. }
  Result := False;
  try
    if not Assigned(FConnection) then Exit;
    H := FConnection.IOHandler;
    if not Assigned(H) then Exit;
    Result := H.Opened and not H.ClosedGracefully;
    if Result and (H is TIdIOHandlerSocket) then
      Result := TIdIOHandlerSocket(H).BindingAllocated;
  except
    Result := False;
  end;
end;

procedure TKorgFramedConnection.Disconnect;
begin
  try
    // Always close, unconditionally: Indy itself skips an IOHandler that is
    // not open. ANotifyPeer = False because the default (True) calls
    // TIdTCPConnection.Connected, which reads from the socket - unsafe here,
    // this runs on a different thread than the connection's reader.
    // Closing shuts the socket down (SHUT_RDWR), which also wakes any thread
    // blocked in a send() on it.
    if Assigned(FConnection) then
      FConnection.Disconnect(False);
  except
    // best-effort: closing an already-broken socket must never raise
  end;
end;

{ ===========================================================================
  TKorgUdpTransport
  =========================================================================== }

constructor TKorgUdpTransport.Create(AServer: TIdUDPServer; AOwnsServer: Boolean;
  const ARemoteHost: string; ARemotePort: Word; AHookOwnEvent: Boolean);
begin
  inherited Create;
  FServer := AServer;
  FOwnsServer := AOwnsServer;
  FRemoteHost := ARemoteHost;
  FRemotePort := ARemotePort;
  FHooksOwnEvent := AHookOwnEvent;
  FLock := TCriticalSection.Create;
  FConnected := True;
  if FHooksOwnEvent then
    FServer.OnUDPRead := @HandleUDPRead;
end;

destructor TKorgUdpTransport.Destroy;
begin
  Disconnect;
  FLock.Free;
  inherited Destroy;
end;

function TKorgUdpTransport.GetMethod: TKorgConnectionMethod;
begin
  Result := kcmUdpDirect;
end;

function TKorgUdpTransport.GetConnected: Boolean;
begin
  FLock.Enter;
  try
    Result := FConnected;
  finally
    FLock.Leave;
  end;
end;

function TKorgUdpTransport.GetDescription: string;
begin
  Result := Format('udp://%s:%d', [FRemoteHost, FRemotePort]);
end;

function TKorgUdpTransport.Connect: Boolean;
begin
  // The socket is already bound and punched by the time this class exists;
  // "connecting" here only means "start accepting frames", which happened
  // in the constructor already. Kept for interface symmetry.
  Result := GetConnected;
end;

procedure TKorgUdpTransport.Disconnect;
begin
  FLock.Enter;
  try
    if not FConnected then Exit;
    FConnected := False;
  finally
    FLock.Leave;
  end;
  if FHooksOwnEvent and Assigned(FServer) then
    FServer.OnUDPRead := nil;
  if FOwnsServer and Assigned(FServer) then
  begin
    try
      FServer.Active := False;
    except
      // best-effort
    end;
    FreeAndNil(FServer);
  end;
end;

function TKorgUdpTransport.SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
var
  Wire: TBytes;
begin
  Result := False;
  if not GetConnected then Exit;
  Wire := KorgEncodeFrame(ACommand, APayload);
  if Length(Wire) > KORG_MAX_UDP_DATAGRAM then
    raise EKorgProtocolException.CreateFmt(
      'UDP frame of %d bytes exceeds practical datagram ceiling of %d bytes',
      [Length(Wire), KORG_MAX_UDP_DATAGRAM]);
  try
    FServer.SendBuffer(FRemoteHost, FRemotePort, Wire);
    Result := True;
  except
    on E: Exception do
      Result := False;
  end;
end;

procedure TKorgUdpTransport.SetOnFrame(AHandler: TKorgRawFrameEvent);
begin
  FLock.Enter;
  try
    FOnFrame := AHandler;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgUdpTransport.SetOnDisconnected(AHandler: TKorgRawNotifyEvent);
begin
  FLock.Enter;
  try
    FOnDisconnected := AHandler;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgUdpTransport.HandleUDPRead(AThread: TIdUDPListenerThread;
  const AData: TIdBytes; ABinding: TIdSocketHandle);
begin
  ProcessDatagram(TBytes(AData), ABinding.PeerIP, ABinding.PeerPort);
end;

function TKorgUdpTransport.MatchesSource(const ASourceIP: string; ASourcePort: Word): Boolean;
begin
  FLock.Enter;
  try
    Result := FConnected and (ASourceIP = FRemoteHost) and
      ((ASourcePort = FRemotePort) or (ASourcePort = 0));
  finally
    FLock.Leave;
  end;
end;

function TKorgUdpTransport.InjectDatagram(const AData: TBytes; const ASourceIP: string;
  ASourcePort: Word): Boolean;
begin
  Result := MatchesSource(ASourceIP, ASourcePort);
  if Result then
    ProcessDatagram(AData, ASourceIP, ASourcePort);
end;

procedure TKorgUdpTransport.ProcessDatagram(const AData: TBytes; const ASourceIP: string;
  ASourcePort: Word);
var
  Frame: TKorgFrame;
  Handler: TKorgRawFrameEvent;
  IsLive: Boolean;
begin
  FLock.Enter;
  try
    IsLive := FConnected;
    // NAT re-mapping tolerance: accept datagrams from the confirmed IP even
    // if the source port drifted, and adopt the new port going forward.
    if IsLive and (ASourceIP = FRemoteHost) and (ASourcePort <> FRemotePort) then
      FRemotePort := ASourcePort;
    if IsLive and (ASourceIP <> FRemoteHost) then
      IsLive := False; // datagram from an unexpected source: silently dropped
    Handler := FOnFrame;
  finally
    FLock.Leave;
  end;
  if not IsLive then Exit;
  if not KorgDecodeSingleFrame(AData, Length(AData), Frame) then Exit; // malformed: drop, UDP has no framing to resync
  if Assigned(Handler) then
    Handler(Self, Frame.Command, Frame.Payload);
end;

{ ===========================================================================
  TKorgFrameReaderThread
  =========================================================================== }

constructor TKorgFrameReaderThread.Create(AOwner: TKorgTcpFramedTransport);
begin
  inherited Create(True);
  FOwner := AOwner;
  FreeOnTerminate := False;
end;

procedure TKorgFrameReaderThread.Execute;
var
  Frame: TKorgFrame;
  Handler: TKorgRawFrameEvent;
begin
  while not Terminated do
  begin
    if not FOwner.FFramedConnection.ReadOneFrame(Frame) then
    begin
      if not Terminated then
        FOwner.DoDisconnected('connection closed or protocol error');
      Break;
    end;
    FOwner.FLock.Enter;
    try
      Handler := FOwner.FOnFrame;
    finally
      FOwner.FLock.Leave;
    end;
    if Assigned(Handler) then
      Handler(FOwner, Frame.Command, Frame.Payload);
  end;
end;

{ ===========================================================================
  TKorgTcpFramedTransport
  =========================================================================== }

constructor TKorgTcpFramedTransport.Create(AFramedConnection: TKorgFramedConnection;
  AMethod: TKorgConnectionMethod; ASpawnReaderThread: Boolean);
begin
  inherited Create;
  FFramedConnection := AFramedConnection;
  FMethod := AMethod;
  FSpawnReaderThread := ASpawnReaderThread;
  FConnected := True;
  FLock := TCriticalSection.Create;
end;

destructor TKorgTcpFramedTransport.Destroy;
begin
  Disconnect;
  FFramedConnection.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKorgTcpFramedTransport.GetMethod: TKorgConnectionMethod;
begin
  Result := FMethod;
end;

function TKorgTcpFramedTransport.GetConnected: Boolean;
begin
  FLock.Enter;
  try
    Result := FConnected and FFramedConnection.Connected;
  finally
    FLock.Leave;
  end;
end;

function TKorgTcpFramedTransport.GetDescription: string;
const
  Names: array[TKorgConnectionMethod] of string = ('unknown', 'udp-direct', 'tcp-direct', 'relay');
begin
  Result := Names[FMethod];
  try
    if Assigned(FFramedConnection) and Assigned(FFramedConnection.Connection) and
       FFramedConnection.Connected then
      Result := Result + '://' + FFramedConnection.Connection.Socket.Binding.PeerIP + ':' +
        IntToStr(FFramedConnection.Connection.Socket.Binding.PeerPort);
  except
    // diagnostic-only string: never let a racy accept-side teardown crash the caller
  end;
end;

function TKorgTcpFramedTransport.Connect: Boolean;
begin
  Result := GetConnected;
  if not Result then Exit;
  if FSpawnReaderThread and not Assigned(FReaderThread) then
  begin
    FReaderThread := TKorgFrameReaderThread.Create(Self);
    FReaderThread.Start;
  end;
end;

procedure TKorgTcpFramedTransport.Disconnect;
var
  WasConnected: Boolean;
begin
  FLock.Enter;
  try
    WasConnected := FConnected;
    FConnected := False;
  finally
    FLock.Leave;
  end;
  if not WasConnected then Exit;

  FFramedConnection.Disconnect; // unblocks any in-progress ReadBytes

  if Assigned(FReaderThread) then
  begin
    if GetCurrentThreadId <> FReaderThread.ThreadID then
    begin
      FReaderThread.WaitFor;
      FreeAndNil(FReaderThread);
    end
    else
      FReaderThread.FreeOnTerminate := True; // self-disconnect: let it clean itself up
  end;
end;

function TKorgTcpFramedTransport.SendFrame(ACommand: TKorgCommand; const APayload: TBytes): Boolean;
begin
  Result := GetConnected and FFramedConnection.WriteFrame(ACommand, APayload);
end;

procedure TKorgTcpFramedTransport.SetOnFrame(AHandler: TKorgRawFrameEvent);
begin
  FLock.Enter;
  try
    FOnFrame := AHandler;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgTcpFramedTransport.SetOnDisconnected(AHandler: TKorgRawNotifyEvent);
begin
  FLock.Enter;
  try
    FOnDisconnected := AHandler;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgTcpFramedTransport.DoDisconnected(const AReason: string);
var
  Handler: TKorgRawNotifyEvent;
begin
  FLock.Enter;
  try
    FConnected := False;
    Handler := FOnDisconnected;
  finally
    FLock.Leave;
  end;
  if Assigned(Handler) then
    Handler(Self, AReason);
end;

function TKorgTcpFramedTransport.PumpOnce: Boolean;
var
  Frame: TKorgFrame;
  Handler: TKorgRawFrameEvent;
begin
  Result := FFramedConnection.ReadOneFrame(Frame);
  if not Result then
  begin
    DoDisconnected('connection closed or protocol error');
    Exit;
  end;
  FLock.Enter;
  try
    Handler := FOnFrame;
  finally
    FLock.Leave;
  end;
  if Assigned(Handler) then
    Handler(Self, Frame.Command, Frame.Payload);
end;

{ ===========================================================================
  Convenience constructors
  =========================================================================== }

function KorgDialTcp(const AHost: string; APort: Word; ATimeoutMs: Integer): TIdTCPClient;
begin
  Result := TIdTCPClient.Create(nil);
  try
    Result.Host := AHost;
    Result.Port := APort;
    Result.ConnectTimeout := ATimeoutMs;
    Result.ReadTimeout := -1;
    try
      Result.Connect;
    except
      on E: Exception do
        raise EKorgConnectionException.CreateFmt('Failed to connect to %s:%d - %s',
          [AHost, APort, E.Message]);
    end;
  except
    Result.Free;
    raise;
  end;
end;

{$IFDEF UNIX}
initialization
  { Writing to a TCP socket the peer has already closed raises SIGPIPE,
    whose default action terminates the WHOLE process. Indy's Unix stack
    does not pass MSG_NOSIGNAL for TCP sends, so a peer that disconnects
    while we are sending (e.g. it closes in the middle of a file transfer)
    would kill the application - and the relay/rendezvous servers.
    Ignoring SIGPIPE turns that into an ordinary EPIPE error, which the
    transport already treats as a disconnect. This is process-wide; an
    application that really needs SIGPIPE can re-install its own handler
    after this unit has been initialized. }
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
{$ENDIF}
end.
