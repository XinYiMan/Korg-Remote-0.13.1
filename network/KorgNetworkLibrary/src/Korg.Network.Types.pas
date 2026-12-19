{ ===========================================================================
  Korg.Network.Types
  ---------------------------------------------------------------------------
  Common types, records, enumerations, constants and exception classes shared
  by every unit of the Korg Network Library.

  This unit has NO dependency on Indy and NO dependency on any other Korg
  unit. It sits at the bottom of the dependency graph:

      Korg.Network.Types
              ^
              |
      (every other Korg.Network.* unit)

  =========================================================================== }
unit Korg.Network.Types;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  { Library version, exposed for diagnostics/telemetry. }
  KORG_LIBRARY_VERSION = '0.4.2';

  { -- Default network configuration ------------------------------------- }
  KORG_DEFAULT_RENDEZVOUS_TCP_PORT = 5900;
  KORG_DEFAULT_RENDEZVOUS_UDP_PORT = 5901;
  KORG_DEFAULT_RELAY_TCP_PORT      = 5902;

  { -- Protocol / frame limits --------------------------------------------
    These bounds exist so that a malicious or corrupt peer can never force
    this library into an unbounded memory allocation. }
  KORG_MAX_FRAME_SIZE      = 4 * 1024 * 1024;  // 4 MiB absolute ceiling per frame
  KORG_MAX_UDP_DATAGRAM    = 60 * 1024;        // practical UDP payload ceiling
  KORG_DEFAULT_FILE_CHUNK_SIZE = 32 * 1024;    // 32 KiB per file chunk
  { v0.4.1: kernel buffer requested for the peer UDP socket (SO_RCVBUF and
    SO_SNDBUF). Windows defaults to 64 KiB, about ONE datagram of
    KORG_MAX_UDP_DATAGRAM: a burst (a screen frame) overflowed it and was
    recovered only through retransmissions, seconds later. The kernel may
    cap the value (Linux: net.core.rmem_max / wmem_max). }
  KORG_UDP_SOCKET_BUFFER = 8 * 1024 * 1024;

  { -- Flow-control bounds (see ARCHITECTURE.md, "Flow Control") ---------- }
  KORG_MAX_RELIABLE_QUEUE      = 1024;  // pending reliable messages per session
  KORG_MAX_UNRELIABLE_PER_CHAN = 1;     // realtime: only the newest frame is kept
  KORG_MAX_FILE_INFLIGHT_CHUNKS = 32;   // sliding window of unacked chunks
  KORG_MAX_CONCURRENT_FILE_TRANSFERS = 16; // per-session cap, each side

  { -- Reliability defaults ------------------------------------------------ }
  KORG_DEFAULT_RETRY_INTERVAL_MS = 250;
  KORG_DEFAULT_MAX_RETRIES       = 8;
  KORG_DEFAULT_HEARTBEAT_INTERVAL_MS = 3000;
  KORG_DEFAULT_HEARTBEAT_TIMEOUT_MS  = 12000;
  KORG_DEFAULT_PUNCH_INTERVAL_MS  = 300;
  KORG_DEFAULT_PUNCH_TIMEOUT_MS   = 4000;
  KORG_DEFAULT_TCP_CONNECT_TIMEOUT_MS = 4000;
  KORG_DEFAULT_NEGOTIATION_TIMEOUT_MS = 15000;
  KORG_CLIENT_TTL_SECONDS = 120;
  { v0.3: a registered client refreshes its registration this often (TCP
    PING to the rendezvous + UDP HELLO, which also keeps the NAT mapping of
    its UDP endpoint alive). Must stay well below KORG_CLIENT_TTL_SECONDS. }
  KORG_DEFAULT_KEEPALIVE_INTERVAL_MS = 30000;
  KORG_MAX_REGISTERED_CLIENTS = 10000;

  { -- Well-known logical channels -----------------------------------------
    Applications are free to define additional channel numbers; these are
    merely convenient, documented defaults. Channels 0..15 are reserved for
    the library and future protocol use. }
  korgChannelControl   = Word(0);
  korgChannelChat      = Word(1);
  korgChannelClipboard = Word(2);
  korgChannelInput     = Word(3);  // keyboard / mouse button events
  korgChannelScreen    = Word(4);  // realtime video/screen frames
  korgChannelTelemetry = Word(5);
  korgChannelFile      = Word(6);  // default channel for file transfers

type
  {$ifndef FPC_HAS_TBYTES}
  // Most FPC versions already declare TBytes in SysUtils; this is a guard
  // for older configurations only and is normally never activated.
  TBytes = array of Byte;
  {$endif}

  { -----------------------------------------------------------------------
    Connection method actually established for a peer session. Never
    hard-coded by the application: TKorgClient decides it during
    negotiation and the session merely reports it. }
  TKorgConnectionMethod = (
    kcmUnknown,
    kcmUdpDirect,
    kcmTcpDirect,
    kcmRelay
  );

  { Client state machine, as seen from TKorgClient. }
  TKorgClientState = (
    kcsDisconnected,
    kcsConnecting,
    kcsRegistered,
    kcsNegotiating,
    kcsConnected,
    kcsStopping
  );

  { Logical delivery semantics. Orthogonal to TKorgConnectionMethod: the
    same logical channel can run over UDP, TCP or Relay transparently. }
  TKorgDeliveryKind = (
    kdkUnreliable,  // newest-wins realtime data, loss tolerated
    kdkReliable,    // ordered, acknowledged, retransmitted messages
    kdkFile         // chunked, windowed, resumable-by-design bulk transfer
  );

  { Internal scheduling priority used by the session's send scheduler.
    Higher priority classes are always drained first so that bulk transfers
    can never starve control traffic. }
  TKorgPriority = (
    kprHigh,    // control / input / chat / acks / pings
    kprNormal,  // generic reliable application messages
    kprLow,     // unreliable realtime data (screen, telemetry)
    kprBulk     // file transfer chunks
  );

  { Outcome of an asynchronous file transfer or reliable message. }
  TKorgTransferStatus = (
    ktsPending,
    ktsInProgress,
    ktsCompleted,
    ktsFailed,
    ktsCancelled
  );

  { -----------------------------------------------------------------------
    A network endpoint: host/IP + port + protocol name ("udp"/"tcp"),
    plus a flag telling whether this is the reflexive (public, as seen by
    the rendezvous server) address or a locally-bound one. }
  TKorgEndpoint = record
    Host: string;
    Port: Word;
    Protocol: string;
    IsPublic: Boolean;
  end;

  { Information the rendezvous server hands out about a peer. }
  TKorgPeerInfo = record
    ClientId: string;
    UdpEndpoint: TKorgEndpoint;
    TcpEndpoint: TKorgEndpoint;
    RelayHost: string;
    RelayPort: Word;
    SessionToken: string;
  end;

  { Result of a connection negotiation attempt. }
  TKorgConnectResult = record
    Success: Boolean;
    Method: TKorgConnectionMethod;
    PeerId: string;
    ErrorMessage: string;
  end;

  { Progress snapshot for a file transfer, passed to OnFileTransferProgress. }
  TKorgFileProgress = record
    TransferId: string;
    FileName: string;
    BytesTransferred: Int64;
    TotalBytes: Int64;
    Percentage: Double;
  end;

  { -----------------------------------------------------------------------
    Logging. Entirely optional: the library never requires a logging
    framework and never writes to any console/file on its own. }
  TKorgLogEvent = procedure(Sender: TObject; const MessageText: string) of object;

  { -----------------------------------------------------------------------
    Exception hierarchy. Core library code never swallows exceptions
    silently; it raises one of these (or lets Indy's own exceptions
    propagate, which callers may also catch as Exception). }
  EKorgException = class(Exception);

    { Raised for generic networking failures (socket errors, timeouts). }
    EKorgNetworkException = class(EKorgException);

    { Raised when a frame or message violates the wire protocol
      (bad magic, unsupported version, oversized length, truncated data). }
    EKorgProtocolException = class(EKorgException);

    { Raised when establishing or maintaining a peer/rendezvous connection
      fails in a way the caller must react to. }
    EKorgConnectionException = class(EKorgException);

{ Builds a UTF-8 TBytes payload from a string; the inverse of KorgBytesToStr. }
function KorgBytes(const S: string): TBytes;

{ Recovers a UTF-8 string previously produced by KorgBytes. }
function KorgBytesToStr(const B: TBytes): string;

{ Generates a reasonably strong, platform-independent random-looking token
  suitable for session correlation. NOT a cryptographic primitive - see
  the security disclaimer in README.md / docs/ARCHITECTURE.md. Uses
  TGuid.NewGuid, which on every supported platform is sourced from the OS
  random/UUID facility (not the Pascal Random() PRNG). }
function KorgNewToken: string;

{ Generates a short, human-friendly client id in the form "KORG-XXXXXX"
  (6 uppercase hex characters derived from a fresh GUID). }
function KorgNewClientId: string;

{ Parses a "host:port" string into a TKorgEndpoint. Returns False (and
  leaves AEndpoint untouched) if the string is not well formed. }
function KorgTryParseEndpoint(const S, AProtocol: string; out AEndpoint: TKorgEndpoint): Boolean;

{ Formats an endpoint back into "host:port". }
function KorgEndpointToString(const AEndpoint: TKorgEndpoint): string;

function KorgMakeEndpoint(const AHost: string; APort: Word; const AProtocol: string;
  AIsPublic: Boolean = False): TKorgEndpoint;

{ Returns True if the client-state transition AFrom -> ATo is one the
  library's state machine actually performs. Pure function, exercised
  directly by the unit tests. }
function KorgIsValidStateTransition(AFrom, ATo: TKorgClientState): Boolean;

{ v0.4: compares dotted versions ("0.4.0"); missing parts count as 0,
  anything unparsable as 0. Result <0, 0, >0. }
function KorgCompareVersions(const A, B: string): Integer;

const
  { first library version that understands ANNOUNCE (N9) }
  KORG_ANNOUNCE_MIN_VERSION = '0.4.0';
  KORG_MAX_ANNOUNCE_TOPICS = 32;

implementation

function KorgCompareVersions(const A, B: string): Integer;
var
  PA, PB: TStringArray;
  I, VA, VB: Integer;
begin
  PA := A.Split('.');
  PB := B.Split('.');
  for I := 0 to 2 do
  begin
    VA := 0;
    VB := 0;
    if I < Length(PA) then VA := StrToIntDef(PA[I], 0);
    if I < Length(PB) then VB := StrToIntDef(PB[I], 0);
    if VA <> VB then Exit(VA - VB);
  end;
  Result := 0;
end;


function KorgBytes(const S: string): TBytes;
var
  U: RawByteString;
begin
  // Treat 'string' as a raw byte-preserving AnsiString (the FPC default
  // under {$mode objfpc}{$H+}); this keeps wire content byte-for-byte
  // predictable across platforms without pulling in codepage conversion.
  U := S;
  SetLength(Result, Length(U));
  if Length(U) > 0 then
    Move(U[1], Result[0], Length(U));
end;

function KorgBytesToStr(const B: TBytes): string;
var
  U: RawByteString;
begin
  SetLength(U, Length(B));
  if Length(B) > 0 then
    Move(B[0], U[1], Length(B));
  Result := U;
end;

function KorgNewToken: string;
var
  G: TGuid;
begin
  CreateGUID(G);
  Result := StringReplace(StringReplace(GUIDToString(G), '{', '', []), '}', '', []);
end;

function KorgNewClientId: string;
var
  G: TGuid;
  S: string;
begin
  CreateGUID(G);
  S := StringReplace(GUIDToString(G), '{', '', []);
  S := StringReplace(S, '}', '', []);
  S := StringReplace(S, '-', '', [rfReplaceAll]);
  Result := 'KORG-' + UpperCase(Copy(S, 1, 6));
end;

function KorgMakeEndpoint(const AHost: string; APort: Word; const AProtocol: string;
  AIsPublic: Boolean): TKorgEndpoint;
begin
  Result.Host := AHost;
  Result.Port := APort;
  Result.Protocol := AProtocol;
  Result.IsPublic := AIsPublic;
end;

function KorgTryParseEndpoint(const S, AProtocol: string; out AEndpoint: TKorgEndpoint): Boolean;
var
  P: Integer;
  HostPart, PortPart: string;
  PortVal: Integer;
begin
  Result := False;
  P := System.Pos(':', S);
  // Support IPv6-ish [host]:port as well as plain host:port. We only need
  // the simple case for v0.2 (IPv4 / hostnames) but do not crash on others.
  if (Length(S) > 0) and (S[1] = '[') then
  begin
    P := System.Pos(']:', S);
    if P = 0 then Exit;
    HostPart := Copy(S, 2, P - 2);
    PortPart := Copy(S, P + 2, Length(S));
  end
  else
  begin
    if P = 0 then Exit;
    HostPart := Copy(S, 1, P - 1);
    PortPart := Copy(S, P + 1, Length(S));
  end;
  if (HostPart = '') or (PortPart = '') then Exit;
  if not TryStrToInt(PortPart, PortVal) then Exit;
  if (PortVal < 0) or (PortVal > 65535) then Exit;
  AEndpoint := KorgMakeEndpoint(HostPart, Word(PortVal), AProtocol);
  Result := True;
end;

function KorgEndpointToString(const AEndpoint: TKorgEndpoint): string;
begin
  Result := AEndpoint.Host + ':' + IntToStr(AEndpoint.Port);
end;

function KorgIsValidStateTransition(AFrom, ATo: TKorgClientState): Boolean;
begin
  // The state machine driven by TKorgClient. Kept here as a pure function
  // so it can be unit-tested without any live socket.
  case AFrom of
    kcsDisconnected:
      Result := ATo in [kcsConnecting];
    kcsConnecting:
      Result := ATo in [kcsRegistered, kcsDisconnected];
    kcsRegistered:
      Result := ATo in [kcsNegotiating, kcsStopping, kcsDisconnected];
    kcsNegotiating:
      Result := ATo in [kcsConnected, kcsRegistered, kcsStopping, kcsDisconnected];
    kcsConnected:
      Result := ATo in [kcsNegotiating, kcsStopping, kcsDisconnected];
    kcsStopping:
      Result := ATo in [kcsDisconnected];
  else
    Result := False;
  end;
end;

end.
