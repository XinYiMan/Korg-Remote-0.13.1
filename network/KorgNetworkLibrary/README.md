# Korg Network Library v0.3

> v0.3 (2026-11-21): requested/stable client ids with application authorization,
> lookup authorization, reliable-failure handling, oversize protection, registration
> keepalive (N7), relay
> bandwidth limit. Details and tests: [`CHANGES.md`](CHANGES.md).

A reusable Object Pascal / Free Pascal / Lazarus library providing the
**network and session layer** of a TeamViewer-like architecture.

This is **not** a remote-desktop implementation. It contains no screen
capture, no video codec, no input injection and no remote-desktop UI.
It provides everything *underneath* such an application: rendezvous
discovery, NAT traversal, transport fallback, and a persistent peer
session with explicit delivery semantics (unreliable/realtime, reliable
messages, and chunked file transfer).

```pascal
Client := TKorgClient.Create;
try
  Client.Configure('rendezvous.example.com', 5900, 5901);
  Client.OnConnected := @HandleConnected;
  Client.RegisterAsync;
  ...
  Session := Client.ConnectToPeer('KORG-ABC123');
  Session.OnData := @HandleData;
  Session.SendReliable(korgChannelChat, KorgBytes('hello'));
  Session.SendFile('C:\report.pdf');
finally
  Client.Free;
end;
```

The application never needs to know whether the session ended up on UDP,
TCP or a relay - `Session.ConnectionMethod` reports it, but the API is
identical either way.

## Project layout

```
KorgNetworkLibrary/
├── KorgNetworkLibrary.lpk      Lazarus package - the deliverable
├── README.md                   this file
├── src/                        the 7 library units (see below)
├── examples/                   3 runnable example programs
├── tests/                      FPCUnit tests + automated loopback test
└── docs/
    └── ARCHITECTURE.md         full design write-up, diagrams, security notes
```

### Units (`src/`)

| Unit                        | Responsibility                                             |
|-----------------------------|--------------------------------------------------------------|
| `Korg.Network.Types`        | Enums, records, constants, exceptions - no dependencies       |
| `Korg.Network.Protocol`     | Binary frame format, all message payload encode/decode        |
| `Korg.Network.Transport`    | `IKorgTransport` abstraction: UDP / TCP-framed / Relay         |
| `Korg.Network.Session`      | `IKorgPeerSession`: reliable/unreliable/file delivery, priority scheduler |
| `Korg.Network.Client`       | `TKorgClient`: registration, negotiation, transport selection  |
| `Korg.Network.Rendezvous`   | `TKorgRendezvousServer`: discovery + peer coordination         |
| `Korg.Network.Relay`        | `TKorgRelayServer`: last-resort forwarding fallback            |

There is **no umbrella unit**. The `.lpk` lists all 7 units explicitly and
sets `src` as its own unit search path, so opening `KorgNetworkLibrary.lpk`
in Lazarus and choosing **Compile** works with no manual path configuration.

## Requirements

- Free Pascal Compiler 3.2.2+ (`{$mode objfpc}{$H+}`)
- Lazarus 3.0+
- **Indy 10** installed as a Lazarus package (the `indylaz` package from the
  Online Package Manager, or built from the Indy 10 source tree). The
  `.lpk` declares `indylaz` as a required package the same way any
  Indy-based Lazarus project does.

Tested on Linux (x86_64). The code contains no platform-specific unit
guards beyond Indy's own cross-platform sockets and FPC's RTL, so Windows
and macOS builds are expected to work with a normal Lazarus + Indy 10
install; only Linux was available to verify a full build/run cycle for
this v0.2.

## Building

Open `KorgNetworkLibrary.lpk` in Lazarus and choose **Compile**, or from
the command line:

```
lazbuild KorgNetworkLibrary.lpk
lazbuild examples/Korg.Rendezvous.Server.lpi
lazbuild examples/Korg.Relay.Server.lpi
lazbuild examples/Korg.Client.Demo.lpi
lazbuild examples/Korg.Client.GUI.lpi
lazbuild tests/Korg.UnitTests.lpi
lazbuild tests/Korg.LocalLoopback.Test.lpi
```

(`lazbuild` needs to be able to resolve the `indylaz` package by name; if
it has never been opened in this Lazarus installation, register it once
with `lazbuild --add-package-link /path/to/indylaz.lpk`, or simply open it
once in the IDE via Package → Open Package File.)

## Trying it out

**Step-by-step test procedure (Italian): [`docs/GUIDA_TEST.md`](docs/GUIDA_TEST.md).**

Four example programs live in `examples/`:

- **`Korg.Rendezvous.Server`** - hosts discovery/coordination (TCP 5900,
  UDP 5901 by default).
- **`Korg.Relay.Server`** - hosts the fallback relay (TCP 5902 by default).
- **`Korg.Client.GUI`** - graphical (LCL) test client: register, connect,
  see the negotiated method, chat, send files with progress, and run
  ping / unreliable / reliable-burst tests. Options: `--registra`,
  `--connetti=ID`, `--no-udp`, `--no-tcp`, `--relay`, `--download=DIR`.
- **`Korg.Client.Demo`** - interactive CLI client (for headless machines): registers, prints its
  own `KORG-XXXXXX` id, asks for a peer id to connect to (or waits for an
  incoming connection if left blank), then lets you chat and send files.

Run two clients against one rendezvous+relay pair on localhost:

```
./Korg.Rendezvous.Server &
./Korg.Relay.Server &
./Korg.Client.GUI --registra &               # the window title shows KORG-XXXXXX
./Korg.Client.GUI --connetti=KORG-XXXXXX &
```

With the CLI client instead: type text to send chat, `/file <path>` to
send a file, or `/quit` to exit cleanly.

## Testing

- `tests/Korg.UnitTests.lpr` - FPCUnit tests for the wire protocol, endian
  handling, malformed-frame rejection, token/endpoint helpers and the
  client state machine. Run with `./Korg.UnitTests --format=plain --all`.
- `tests/Korg.LocalLoopback.Test.lpr` - a fully automated, non-interactive
  integration test: starts a rendezvous server, a relay server and two
  clients in-process, negotiates a real session, sends data both ways,
  transfers files (1 MiB verified byte for byte, a queued empty file, a
  transfer interrupted by a disconnect), waits through a heartbeat
  interval, and verifies disconnect detection.
  Exits non-zero if any check fails - suitable as a CI smoke test.
  Pass `notcp` or `relay` as an argument to force those fallback paths:
  `./Korg.LocalLoopback.Test relay`.

## Fixes found while building the GUI test client (2026-11-21)

Exercising file transfers end to end (which the original loopback test did
not cover) exposed several real bugs, now fixed and covered by tests:

1. **Thread-unsafe `Connected` check corrupted TCP streams** -
   `TKorgFramedConnection.WriteFrame`/`Connected` called Indy's
   `TIdTCPConnection.Connected`, which *reads* from the socket into the
   shared input buffer, from sender/heartbeat/application/relay threads
   while the reader thread was reading. Under load frames got mangled
   ("connection closed or protocol error"). Now only state flags are read.
2. **Unsigned loop counters** (`for I := 0 to Count - 1` with `UInt32`) in
   `KorgDecodeFileStartAck`, `KorgDecodeFileChunkAck` and the receiver's
   ack builder iterated 2^32 times on empty lists - i.e. on every
   FILE_START_ACK and every final ack - killing the reader thread. No file
   transfer could ever complete. Decoders also now reject list counts the
   payload cannot hold (no attacker-controlled huge allocation).
3. **UDP receive buffer** was Indy's default 8 KiB, silently truncating and
   dropping every 32 KiB file chunk over UDP-direct.
4. **Sender never learnt a transfer completed** (`HandleFileComplete` was
   empty) and kept the source file open; checksum failures were not
   reported to the sender; a lost final ack / FILE_COMPLETE stalled the
   transfer until the 30 s timeout. FILE_END is now a status probe sent by
   the sender when a transfer goes quiet; the receiver answers with its
   selective ack or repeats the final outcome. Empty files now complete.
5. **Transfers interrupted by a disconnect** were never reported; they now
   raise `OnFileTransferFailed`.
6. **SIGPIPE** (Linux): writing to a socket the peer had just closed killed
   the whole process (Indy sends without `MSG_NOSIGNAL`). The transport
   unit now ignores SIGPIPE so it surfaces as a normal disconnect.
7. Exceptions raised while handling a data frame (malformed payload or an
   application event handler) no longer escape into, and end, the
   transport's reader thread.
8. **Deadlock when closing during a large transfer** - replies produced
   while handling incoming frames (PONG, file acks, FILE_START_ACK,
   FILE_COMPLETE/FAILED) were written by the reader thread itself; they are
   now queued and written by the sender thread, so a reader never blocks on
   a socket write.
9. `TKorgFramedConnection.Disconnect` skipped the close when the
   flags-only check said "not connected", and Indy's default
   `Disconnect()` reads from the socket; closes are now unconditional
   `Disconnect(False)` (also for the relay/rendezvous cross-thread closes),
   which reliably wakes a thread blocked in `send()`. Before this, `Close`
   could hang forever (about 1 run in 6 of the loopback test in TCP mode).

## What v0.2 is and isn't

This is a **networking foundation**, not a finished product. See
`docs/ARCHITECTURE.md` for the full design write-up and, importantly, the
**security disclaimer** - v0.2 has no encryption and no strong
authentication, which is fine for trusted/internal use and prototyping but
must be addressed before any Internet-facing deployment.

## Licenza

MIT – Copyright (c) 2026 Sammarco Francesco. Testo completo in [`LICENSE`](LICENSE).
