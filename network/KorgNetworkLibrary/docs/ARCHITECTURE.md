# Korg Network Library v0.2 - Architecture

## 1. Scope

This library is the network/session layer beneath a TeamViewer-like
application. It answers exactly one question for the application: *"give
me a persistent, bidirectional channel to peer X, and let me send data on
it with the delivery guarantees I ask for"* - and hides everything about
*how* that channel was established (rendezvous discovery, NAT traversal,
transport fallback) behind a single `IKorgPeerSession` interface.

It deliberately contains **nothing** about screen capture, video codecs,
input injection or UI. Those belong in a separate layer built on top of
this one.

## 2. Big picture

```
                         +--------------------------+
                         |   Rendezvous Server       |
                         |  (discovery + pairing)     |
                         +------------+---------------+
                                      |
                         TCP control / UDP discovery
                                      |
                 +--------------------+--------------------+
                 |                                         |
          +------+------+                           +------+------+
          |  Client A   |                           |  Client B   |
          +------+------+                           +------+------+
                 |                                         |
                 |            UDP direct (hole punch)       |
                 |<----------------------------------------->|
                 |            TCP direct (dial peer)          |
                 |<----------------------------------------->|
                 |                   Relay                   |
                 |<----------- TKorgRelayServer -------------->|
                 |                                         |
                 +--------------------------------------- +
                              one persistent
                              IKorgPeerSession
                        (UNRELIABLE | RELIABLE | FILE)
```

Connection negotiation always tries, in order: **UDP direct → TCP direct →
Relay**. Whichever succeeds first wins and becomes the session's
transport; the application never sees the difference except via
`Session.ConnectionMethod`.

## 3. Unit dependency graph

```
Korg.Network.Types   (records, enums, exceptions - no dependencies)
        ^
        |
Korg.Network.Protocol   (binary framing + payload codecs; depends on Types)
        ^
        |
Korg.Network.Transport   (IKorgTransport: UDP / TCP-framed / Relay; + Indy)
        ^
        |
Korg.Network.Session   (IKorgPeerSession: delivery semantics + scheduler)
        ^
        |
Korg.Network.Client   (TKorgClient: registration + negotiation + Indy)
        |
        +--- Korg.Network.Rendezvous   (server; depends on Transport, not Client)
        +--- Korg.Network.Relay        (server; depends on Transport, not Client)
```

`Rendezvous` and `Relay` are servers, not consumers of `Client`; they sit
beside it in the dependency graph, both built on the same `Protocol` /
`Transport` primitives so there is exactly one implementation of frame
parsing and one of connection-write-locking in the whole library.

## 4. Binary protocol

Every frame, on every connection (control, peer-to-peer, relay), uses the
same framing, always in explicit big-endian ("network") byte order -
never the host's native endianness:

```
 0        4        5              9        10
 +--------+--------+--------------+--------+-----------------+
 | Magic  | Version| PayloadLength| Command| Payload (N bytes)|
 | "KORG" | 1 byte | 4 bytes BE   | 1 byte |                  |
 +--------+--------+--------------+--------+-----------------+
```

- `Magic` = `'K','O','R','G'`. Any other value → reject the frame.
- `Version` must equal the compiled-in protocol version. A version
  mismatch is rejected, not guessed at.
- `PayloadLength` is checked against `KORG_MAX_FRAME_SIZE` (4 MiB)
  **before** any buffer is allocated for it, so an attacker cannot force a
  huge allocation just by lying about the length.
- `Command` must be one of the known `TKorgCommand` values (`HELLO`,
  `REGISTER`, `REGISTER_ACK`, `PEER_LOOKUP`, `PEER_INFO`, `PUNCH`,
  `PUNCH_ACK`, `SESSION_HELLO`, `SESSION_ACK`, `DATA`, `PING`, `PONG`,
  `RELAY_CONNECT`, `RELAY_READY`, `CLOSE`, `ERROR`); anything else is
  rejected.

For stream transports (TCP direct, relay, the rendezvous control channel)
`TKorgFrameParser` reassembles frames from arbitrary read chunks,
correctly handling a frame split across reads and several frames arriving
in one read. For UDP, one datagram is always exactly one frame - no
reassembly needed, and `KorgDecodeSingleFrame` additionally checks that
the buffer length matches the declared payload length exactly (no
trailing garbage tolerated).

### Delivery-semantics sub-protocol

`DATA` frames carry a second, inner tag (`TKorgDataKind`) so the transport
layer stays completely ignorant of delivery semantics:

```
DATA frame payload = [ DataKind: 1 byte ][ semantic-specific fields... ]

  kdkUnreliableFrame  - Channel, Sequence, Timestamp, Payload
  kdkReliableMessage  - Channel, Sequence, Payload
  kdkReliableAck      - Channel, Sequence
  kdkFileStart        - TransferId, FileName, TotalSize, ChunkSize, TotalChunks, Checksum
  kdkFileStartAck     - TransferId, Accepted, AlreadyHaveChunks[], Reason
  kdkFileChunk        - TransferId, SeqNo, Payload
  kdkFileChunkAck     - TransferId, ReceivedCount, TotalChunks, MissingChunks[]
  kdkFileEnd          - TransferId
  kdkFileComplete     - TransferId, Success, Reason
  kdkFileFailed       - TransferId, Reason
```

This is exactly the mechanism that lets the *same* reliable channel run
over UDP, TCP or relay: `Korg.Network.Session` only ever calls
`IKorgTransport.SendFrame(kcData, ...)` - the byte-level choice of
UDP/TCP/relay never appears above the transport layer.

## 5. Channel independence: delivery semantics vs. transport

```
                     TKorgPeerSession
                            |
        +-------------------+-------------------+
        |                   |                    |
   SendUnreliable      SendReliable           SendFile
        |                   |                    |
        v                   v                    v
   newest-wins,        seq + ack +          FILE_START /
   sequence-checked    retry + reorder      CHUNK / selective
   for staleness       per channel          ACK, per-chunk
                                             retransmit only
        |                   |                    |
        +-------------------+-------------------+
                            |
                   priority scheduler
              (High > Normal > Low > Bulk)
                            |
                     IKorgTransport
                            |
              +-------------+-------------+
              |             |             |
            UDP           TCP          Relay
```

`Korg.Network.Session` never hard-codes "UDP = unreliable" or "TCP =
reliable". Every one of the three delivery semantics is implemented on
top of `IKorgTransport.SendFrame`/`OnFrame`, so:

- Unreliable/realtime data prefers UDP when available (lowest latency,
  loss tolerated) but works identically - just with TCP's own
  in-order/no-loss guarantees riding underneath - if the session ended up
  on TCP-direct or relay. The staleness check (§6) still applies, so an
  out-of-order arrival is still discarded consistently regardless of
  transport.
- Reliable messages get their *own* application-level ack/retry/reorder
  logic (§7) regardless of transport, because even "reliable" TCP does not
  give you message-level delivery confirmation or a `MessageId` handle to
  correlate `OnMessageDelivered`/`OnMessageFailed` against.
- File transfer (§8) is chunked and windowed identically regardless of
  transport.

### Priority scheduling

A single sender thread per session drains four internal queues in strict
priority order on every iteration:

| Priority | Contents                                          |
|----------|----------------------------------------------------|
| High     | control/input/chat/clipboard reliable messages + acks + PING replies |
| Normal   | other reliable application messages                 |
| Low      | unreliable/realtime frames (screen, telemetry) - **coalesced**: only the newest frame per channel is kept if the sender falls behind |
| Bulk     | file-transfer chunks                                |

High is always drained before Normal, before Low, before Bulk. A large
file transfer therefore can never delay a chat message or a mouse click -
it only ever gets scheduled once every higher tier is empty for that
iteration. Realtime data is deliberately placed above Bulk but below
reliable messages: screen frames should stay timely, but a control message
still wins if both are pending.

### Flow control

Every queue is bounded:

- Reliable messages: `KORG_MAX_RELIABLE_QUEUE` (1024) outstanding
  (sent-but-unacked) messages per session. `SendReliable` returns `0`
  immediately if the queue is full - it never blocks or grows unbounded.
- Unreliable/realtime: at most one pending frame per channel (the
  coalescing described above) - never an unbounded backlog.
- File transfer: a sliding window (`KORG_MAX_FILE_INFLIGHT_CHUNKS` = 32
  chunks in flight) bounds how much unacknowledged data can be buffered at
  once; chunks are read from disk on demand, not preloaded into memory.
- Reliable receive-side reordering buffers are capped at
  `KORG_MAX_RELIABLE_QUEUE` entries per channel so a misbehaving or buggy
  peer cannot force unbounded memory growth by sending sequence numbers
  far ahead of what has been delivered.

## 6. Unreliable / realtime delivery

Every unreliable packet carries `Channel`, `Sequence`, `Timestamp` and
`Payload`. The receiver tracks the highest sequence number seen per
channel using wraparound-aware comparison
(`Int32(NewSeq - OldSeq) > 0`, the same trick TCP itself uses for its
sequence numbers) and discards any arrival that is not newer than what it
already has - satisfying "if frame 100 is lost but 101 arrives, 100 must
never be retransmitted, and the receiver processes the newest valid
frame" without needing any acknowledgement traffic at all.

On the sender side, `SendUnreliable` never queues more than one pending
frame per channel: if the application calls `SendUnreliable` again on the
same channel before the previous frame has been transmitted, the previous
one is silently replaced (§5's "coalescing"). This is the mechanism
behind "frame 100 pending, frame 101 pending → discard 100, send 102" -
in this design there is structurally never more than one frame per
channel waiting to be sent, so the newest one is always exactly what gets
transmitted next.

## 7. Reliable message delivery

Each logical channel has an independent, monotonically increasing send
sequence number. `SendReliable`:

1. Assigns the next sequence number for that channel.
2. Encodes a `kdkReliableMessage` frame and hands it to the priority
   scheduler (High or Normal, based on the channel - see §5).
3. Tracks it in a pending-ack list with `FirstSentTick`/`LastSentTick`/
   `RetryCount`, and returns a local `MessageId` (`Int64`) the application
   can correlate against `OnMessageDelivered`/`OnMessageFailed`.

A background watchdog (running on the same sender thread, interleaved with
actual sends) periodically scans the pending-ack list: any entry whose
`LastSentTick` is older than `RetryIntervalMs` (default 250 ms) gets
re-queued and its `RetryCount` incremented; once `RetryCount` exceeds
`MaxRetries` (default 8), the message is dropped and `OnMessageFailed`
fires. `OnMessageDelivered` fires the moment a matching `kdkReliableAck`
arrives.

On the receive side, each channel tracks `NextExpectedSeq` plus a bounded
out-of-order reorder buffer (needed because UDP does not guarantee order,
even though TCP/relay happen to): an arrival matching `NextExpectedSeq` is
delivered immediately and then the buffer is drained for any
already-buffered follow-ons; an arrival ahead of that is buffered; an
arrival behind it is a duplicate (already delivered) and is dropped - but
**still acknowledged**, so the sender's retry timer stops even if the
original ack was lost. This guarantees in-order delivery within a channel
regardless of which transport is underneath.

Acks themselves are fire-and-forget: they are scheduled at High priority
through the same scheduler but are never added to the pending-ack list
(nobody acknowledges an acknowledgement), so they cannot spuriously
trigger `OnMessageFailed`.

## 8. Reliable bulk / file transfer

```
Sender                                   Receiver
  |-- FILE_START (id, name, size, ------->|
  |    chunkSize, totalChunks, crc32)     |-- creates file, pre-sized
  |<------------------ FILE_START_ACK ----|   to TotalSize
  |                                       |
  |-- FILE_CHUNK(id, seq=0, bytes) ------>|-- writes at seq*chunkSize
  |-- FILE_CHUNK(id, seq=1, bytes) ------>|
  |-- FILE_CHUNK(id, seq=2, bytes) --X    |   (lost)
  |-- FILE_CHUNK(id, seq=3, bytes) ------>|
  |<---- FILE_CHUNK_ACK(missing=[2]) -----|   periodic selective ack
  |-- FILE_CHUNK(id, seq=2, bytes) ------>|   resend ONLY chunk 2
  |<---- FILE_CHUNK_ACK(missing=[]) ------|   all present -> complete
  |<------------- FILE_COMPLETE ----------|   (crc32 verified)
```

- `FILE_START` carries a transfer id (a fresh GUID-derived token), the
  display filename (the receiver strips any directory component from it -
  no path traversal via a hostile filename), total size, chunk size,
  total chunk count and a CRC-32 of the whole file.
- The receiver pre-sizes the destination file to `TotalSize` so chunks can
  be written at `SeqNo * ChunkSize` in **any order** - no requirement that
  chunks arrive sequentially.
- Chunks are scheduled at **Bulk** priority (lowest of all four tiers, see
  §5) with a bounded sliding window (`KORG_MAX_FILE_INFLIGHT_CHUNKS`), so
  a large transfer never starves control traffic and never buffers the
  whole file in memory - it is streamed from disk chunk by chunk.
- The receiver periodically (every 8 chunks, and on apparent completion)
  sends a `FILE_CHUNK_ACK` listing every chunk index still missing. The
  sender retransmits **exactly** those indices (tracked in a
  `NeedsRetransmit` bitset, see the note below) and nothing else - never
  the whole file.
- On receiving every chunk, the receiver re-hashes the completed file and
  compares it against the `FILE_START` checksum before reporting success;
  a mismatch fires `OnFileTransferFailed` instead of `OnFileTransferCompleted`.
- A transfer that goes quiet for 30 seconds (no chunk, no ack) is aborted
  and reported via `OnFileTransferFailed`.
- Concurrent incoming transfers per session are capped
  (`KORG_MAX_CONCURRENT_FILE_TRANSFERS` = 16) so a peer cannot exhaust
  file handles by opening unlimited transfers.

> **Implementation note - retransmitting only the gap.** An earlier
> version of this logic simply rewound the "next chunk to send" pointer to
> the lowest missing index, which resent every chunk *after* that index
> too, including ones already acknowledged - violating "never retransmit
> the complete file". The final implementation instead keeps a
> `NeedsRetransmit[]` flag per chunk index; the scheduler drains any
> flagged index first (exactly the reported gaps), then falls back to
> sending genuinely new chunks. This is exercised in
> `Korg.LocalLoopback.Test` a for a modestly sized transfer path and is a
> good candidate for a dedicated packet-loss simulation test in a future
> version.

### File resume - designed for, not fully implemented in v0.2

The protocol already carries what resume needs:

- `TKorgFileStartAck.AlreadyHaveChunks[]` exists on the wire today
  (currently always sent empty) specifically so a future version can have
  the receiver report "I already have chunks 0..749 of this transfer" when
  it recognizes a resumed transfer (e.g. by matching filename + size +
  checksum against a partial file left over from an earlier session), and
  the sender can seed its chunk-acked bitmap from that list before sending
  anything.
- Chunks are already addressed by absolute index (`SeqNo`) rather than by
  stream position, so writing/reading in a different order than they were
  originally sent is already correct.

What is missing for *cross-session* resume (surviving a full disconnect
and reconnect, not just packet loss within one session) is: (a) a stable
transfer identity that survives a reconnect (today's `TransferId` is a
fresh GUID per `SendFile` call), and (b) receiver-side bookkeeping of
partial files across sessions. Both are additive - no existing frame
field needs to change shape to add them.

## 9. Rendezvous server and peer coordination

`TKorgRendezvousServer` keeps an in-memory table of registered clients
(`ClientId`, public TCP endpoint, public UDP endpoint, last-seen
timestamps, a reference to the live control connection), protected by a
critical section. A background sweep every 5 seconds removes clients that
have not been heard from on their TCP control connection for
`KORG_CLIENT_TTL_SECONDS` (120s) - a backstop for connections that vanish
without a clean disconnect; a normal disconnect removes the entry
immediately. Total registered clients are capped
(`KORG_MAX_REGISTERED_CLIENTS`) with new registrations rejected once full.

**The critical part is bidirectional coordination.** When client A sends
`PEER_LOOKUP(B)`:

1. The server generates a fresh `SessionToken`.
2. It replies to A with `PEER_INFO` describing B's endpoints + the token.
3. It **also proactively pushes** `PEER_INFO` describing A + the *same*
   token to B, over B's own already-open control connection - B never
   asked for this and does not need to.

Both clients now hold identical negotiation state (same token, each
other's advertised endpoints) without a second round trip. Both then run
the *exact same* negotiation logic (§10-12) - there is no special-cased
"initiator" vs. "acceptor" code path; whichever side's lookup triggered
the pairing is irrelevant from that point on.

## 10. UDP NAT traversal (hole punching)

1. Each client binds one local UDP socket at registration time and keeps
   it open for the client's entire lifetime (never closed and reopened
   per peer) - `Korg.Network.Client` demultiplexes all traffic on that
   single socket: rendezvous discovery, in-flight punch handshakes for
   multiple concurrent peer negotiations, and (once promoted) established
   peer sessions, using `TKorgUdpTransport`'s non-owning "fed" mode
   (`InjectDatagram`/`MatchesSource`) rather than each transport grabbing
   the socket's event handler exclusively.
2. The client sends a `HELLO` datagram containing its `ClientId` to the
   rendezvous server's UDP port; the server records the *source* address
   of that datagram as the client's public/reflexive UDP endpoint (a
   STUN-like technique) and echoes it back so the client also learns its
   own mapping.
3. Once both sides have `PEER_INFO` (§9), each starts sending `PUNCH`
   frames (carrying the session token) toward the peer's *reported*
   endpoint every `KORG_DEFAULT_PUNCH_INTERVAL_MS` (300 ms), for up to
   `KORG_DEFAULT_PUNCH_TIMEOUT_MS` (4 s).
4. Whichever side receives a token-matching `PUNCH`/`PUNCH_ACK` first
   **adopts the observed source address** as the confirmed peer endpoint -
   even if it differs from what the rendezvous server reported, since NAT
   mapping can shift the source port. This is standard, pragmatic
   hole-punching practice: trust what you actually received from, not
   what a third party predicted.
5. Both sides exchange `SESSION_HELLO`/`SESSION_ACK` (still carrying the
   token) to confirm the path is open in both directions before treating
   it as usable.
6. Once confirmed, the same UDP socket is wrapped in a `TKorgUdpTransport`
   and handed to a new `TKorgPeerSession` - **the socket is never closed
   and reopened**; it is promoted in place, exactly as required.

**Limitation, stated plainly:** symmetric NAT (where a router assigns a
*different* external port for every distinct destination) defeats this
technique, because the "endpoint a peer will see" cannot be predicted or
even usefully learned from the rendezvous server. When UDP punching does
not converge within its timeout, negotiation falls through to TCP-direct
and then relay - this is expected and handled, not an error condition.

## 11. TCP-direct fallback

Every client also runs an inbound `TIdTCPServer` ("peer listener") on a
port advertised at registration time, and can dial out to a peer's
advertised port with `Korg.Network.Transport.KorgDialTcp`. This is a
normal client/server style connection where whichever end accepts an
inbound connection stays passive; there is **no attempt at TCP
simultaneous-open NAT traversal** here - if neither side is reachable via
a plain dial, TCP-direct simply fails and negotiation moves on to relay.
That is a deliberate, documented scope limit for v0.2 (true TCP
simultaneous-open is a materially harder, separate technique).

**Deterministic dial tie-break.** Both sides know both `ClientId`s before
this phase starts, so *only the side whose `ClientId` sorts first
(`Owner.ClientId < PeerId`)* actively dials out; the other side only ever
accepts (its listener is always running regardless). Earlier in
development this library let **both** sides dial each other
symmetrically, matching the "try everything, whoever completes first
wins" philosophy used for UDP and relay. For TCP this turned out to be a
real bug, not just redundant effort: dialing both ways can produce **two
independent physical TCP connections** for the same token, each of which
a *different* side may consider its own winner (A's own outbound dial vs.
A's peer listener accepting B's outbound dial). Since a connection judged
a "loser" gets disconnected, one side could rip the socket out from under
a connection the *other* side had already committed to as its winner,
crashing on the next send. The deterministic tie-break removes the
ambiguity by construction: there is only ever one physical connection
attempt per pairing. The accepting side still waits (bounded by
`KORG_DEFAULT_TCP_CONNECT_TIMEOUT_MS`) for that inbound connection before
falling through to relay, so a slow dial is not penalized.

Once connected, both sides exchange `SESSION_HELLO`/`SESSION_ACK` over the
TCP connection to confirm the session token, then the connection is
wrapped in a `TKorgTcpFramedTransport` and promoted into a session exactly
like the UDP path - the raw socket is kept open, never
connect-ack-disconnect.

## 12. Relay fallback

`TKorgRelayServer` is the mechanism of last resort. Both peers
independently dial the relay's TCP port and send `RELAY_CONNECT(token)`.
The relay server pairs the two connections that present the same token
and replies `RELAY_READY` to both; from then on it forwards every frame
read from one side to the other, verbatim, in both directions.

**Concurrency.** `TIdTCPServer` gives every accepted connection its own
dedicated thread. Side A's thread only ever reads from A and writes to B;
side B's thread only ever reads from B and writes to A. There is no
shared read-A/write-B/read-B/write-A loop that could stall one direction
while servicing the other - the two directions are structurally
independent workers, satisfying the requirement without any bespoke
thread-pool code.

**The "first side waits" hazard, and its fix.** The side that connects
first has nothing to forward yet - it must wait for the second side to
arrive. The first implementation of that wait *(re-entering the
handshake-parsing code path and blocking on another `ReadOneFrame`)* had a
real bug: once the second side arrived and promoted the connection to
"forwarding", the *first* side's stale, already-in-flight
`ReadOneFrame` call could end up reading the *first real application data
frame* and misinterpret it as a malformed handshake, dropping the
connection. The fix makes the wait explicit: the first side blocks on a
per-pairing `TEvent`, signalled once the second side arrives and both
sides are promoted; only the *next* `OnExecute` invocation (guaranteed to
see the promoted stage) ever calls `ReadOneFrame` for real data. That
wait is itself polled in short slices (200 ms) rather than one long
`WaitFor`, specifically so it notices the connection dying (its own
timeout elsewhere, or the server shutting down) instead of blocking
graceful shutdown for the full pairing timeout regardless of what actually
happened to the socket.

Resource limits: maximum concurrent pairings (`MaxPairings`, default
4096), an incomplete-pairing timeout (`KORG_RELAY_PAIRING_TIMEOUT_MS` =
20 s) reaped by a background sweep, invalid/duplicate tokens rejected, and
the same maximum-frame-size enforcement as everywhere else in the
protocol.

## 13. Session lifecycle

```
kcsDisconnected -> kcsConnecting -> kcsRegistered <-> kcsNegotiating <-> kcsConnected
       ^                                  |                                  |
       +----------------- kcsStopping <--+----------------------------------+
```

- `Disconnected` → `Connecting`: `RegisterAsync`/`Register` called; binds
  sockets, dials the rendezvous control connection.
- `Connecting` → `Registered`: `REGISTER_ACK` received.
- `Registered` ↔ `Negotiating`: a `ConnectToPeerAsync` call (or an
  unsolicited incoming `PEER_INFO` push) starts at least one pending
  negotiation; the state reverts once none remain.
- `Negotiating` → `Connected`: at least one negotiation has ever
  succeeded and none are currently pending (an idle "have connected at
  least once" resting state, distinct from `Registered`'s "never
  connected yet").
- Any of the above → `Stopping` → `Disconnected`: `Stop`/`Destroy`.

Illegal transitions (e.g. `Disconnected` straight to `Connected`) are
rejected by `KorgIsValidStateTransition` (a pure function, unit-tested
directly) and merely logged, never silently allowed.

A `TKorgPeerSession`, once created, is independent of the negotiation
machinery that produced it - `Client.ConnectToPeer` returns a plain
`IKorgPeerSession` that has no reference back to `TKorgClient` at all; it
owns its transport and its own sender/heartbeat threads and can be used
(and closed) completely on its own.

## 14. Heartbeat and disconnect detection

Once a session starts, a dedicated heartbeat thread sends `PING` every
`HeartbeatIntervalMs` (default 3 s) and tracks the last `PONG` received.
If no `PONG` arrives within `HeartbeatTimeoutMs` (default 12 s), the
session concludes the peer is gone and transitions to disconnected,
firing `OnDisconnected` - this is what lets a torn-down peer (crashed
process, cable pulled, NAT mapping expired) be detected even though
nothing at the TCP/UDP layer necessarily reports it promptly.

A graceful close (`Session.Close`) sends a `CLOSE` frame *and* marks the
underlying transport disconnected immediately (not just the session-level
"disconnected" flag) - this closes a real race: on an accept-side (Indy
owned) connection, the underlying socket object's lifetime is controlled
by Indy's own per-connection thread, not by us, so leaving the
transport's own "connected" flag stale after a graceful peer close opened
a window where that thread could tear the connection down while a lookup
was still using it. See `Korg.Network.Transport`'s `GetConnected` /
`GetDescription`, which are also defensively wrapped so a race on that
Indy-owned boundary degrades to "treat as disconnected" rather than a
crash.

## 15. Threading model

| Thread                                   | Owned by                | Lifetime |
|-------------------------------------------|--------------------------|----------|
| Sender thread                              | `TKorgPeerSession`       | session lifetime; drains priority queues, runs the retry/timeout watchdogs |
| Heartbeat thread                           | `TKorgPeerSession`       | session lifetime; PING/PONG |
| Frame reader thread                        | `TKorgTcpFramedTransport`/`TKorgUdpTransport` (outbound only) | transport lifetime; blocking reads |
| Control-connection reader thread           | `TKorgClient`            | client lifetime; reads the rendezvous control channel |
| Negotiation thread (one per attempt)       | `TKorgClient`            | until the attempt resolves (success, failure, or timeout) |
| Indy's own per-connection threads          | `TIdTCPServer` instances (peer listener, rendezvous, relay) | per accepted connection |
| Indy's own UDP listener thread(s)          | `TIdUDPServer` instances | socket lifetime |

Shared mutable state is protected by `TCriticalSection` (built on
`TRTLCriticalSection`); no lock is ever held across a blocking network
call - locked sections only ever touch in-memory state, with the actual
`SendFrame`/socket call made after releasing the lock.

**Shutdown safety.** Every self-managed thread follows the same pattern to
avoid a thread joining itself: `Disconnect`/`Close` checks
`GetCurrentThreadId` against the thread's own id; if a thread is
disconnecting *itself* (e.g. its own read loop detected the peer closing),
it sets `FreeOnTerminate := True` and returns without waiting, letting the
runtime reclaim it; if a *different* thread is closing it down, it calls
`WaitFor` and frees it normally. `TKorgClient.Stop` additionally waits
(bounded) for all in-flight negotiation threads to finish before tearing
down the shared UDP socket and peer listener, so a negotiation thread can
never be left dereferencing a client that no longer exists.

Negotiation objects (`TKorgPendingNegotiation`) are reference-counted via
a trivial marker interface (`IKorgNegotiationRef`) rather than manually
freed: the lookup table, the negotiation's own thread, and any transient
accept-path holder all keep the object alive for exactly as long as they
are using it, and it is destroyed automatically once the last reference
is released - this sidesteps manual "who frees it and when" bookkeeping
across the several threads that can legitimately touch one negotiation
(the negotiation's own thread trying UDP/TCP/relay in sequence, *and* an
independent inbound accept on the peer listener, both racing to be first
to call `Complete`).

## 16. Error handling

Core library code never silently swallows an exception it can
meaningfully react to. Three exception classes:

- `EKorgNetworkException` - generic networking failure (socket error,
  timeout, capacity exceeded).
- `EKorgProtocolException` - a frame or message violates the wire format
  (bad magic/version/length, truncated payload).
- `EKorgConnectionException` - establishing or maintaining a
  rendezvous/peer connection failed in a way the caller must react to
  (e.g. `ConnectToPeer` timing out or being rejected).

Best-effort cleanup code (closing an already-broken socket, logging a
diagnostic string) intentionally catches and discards exceptions at that
narrow point only, with a comment explaining why - never a blanket
"catch everything, log nothing" anywhere else.

## 17. Logging

`TKorgLogEvent = procedure(Sender: TObject; const MessageText: string) of
object` is exposed as an optional `OnLog` property on `TKorgClient`,
`TKorgRendezvousServer`, `TKorgRelayServer` and `TKorgPeerSession`. The
library never logs anywhere on its own (no console output, no file I/O) -
if `OnLog` is not assigned, nothing happens. It has no dependency on any
logging framework.

## 18. Deployment topology

A minimal deployment is one rendezvous server plus one relay server,
reachable by every client:

```
                    Internet / LAN
                          |
        +-----------------+-----------------+
        |                                   |
  rendezvous:5900/5901               relay:5902
        |                                   |
        +---------------+-------------------+
                         |
              +----------+----------+
              |                     |
          Client A               Client B
        (behind NAT)          (behind NAT)
```

The rendezvous and relay servers can run on the same host (as the example
programs do by default) or be scaled independently - a relay server holds
no rendezvous state and a rendezvous server never forwards application
data, so they can be deployed and scaled separately if needed. Both are
plain `TObject`-based classes with no GUI dependency, so they run
equally well as a console service on Windows, Linux or macOS.

## 19. Security disclaimer

**v0.2 is a networking foundation, not a production-secure system.** Read
this before deploying anything built on it to the open Internet:

- **No encryption.** All traffic - control, negotiation and application
  data - is sent in clear binary framing. Anyone who can observe the
  network path can read everything, including file contents and chat
  text.
- **No strong authentication.** `ClientId`s are unauthenticated identifiers
  assigned by the rendezvous server; nothing proves a client claiming an
  id is who it says it is, and nothing authenticates the rendezvous/relay
  servers to clients either.
- **Session tokens are not cryptographically hardened for adversarial
  use.** They are generated via `TGuid.NewGuid` (sourced from the
  platform's UUID facility, *not* Pascal's `Random()`), which is a
  reasonable, platform-independent source of a hard-to-guess value for
  v0.2's purpose of correlating a negotiation between two honest parties
  coordinated by a trusted rendezvous server - but it has not been
  reviewed as a defense against a determined adversary, and the tokens
  are never rotated or bound to anything beyond a single negotiation.
- **No replay protection, no rate limiting beyond simple capacity caps,
  no relay quotas per client.** A capacity cap (`KORG_MAX_REGISTERED_CLIENTS`,
  `MaxPairings`) prevents unbounded resource growth, but does not prevent
  a client that IS accepted from using more than its fair share.
- **File integrity, not security.** The CRC-32 checksum on file transfers
  is a transport-error detector (catches corruption/truncation), not a
  cryptographic integrity guarantee - it is trivially forgeable by an
  active attacker.

Before any Internet-facing deployment, add (at minimum): authenticated
client identity, TLS or another authenticated-encryption transport (Indy
ships `IdSSLOpenSSL` for exactly this), cryptographically-reviewed session
tokens with replay protection, per-client rate limiting and relay quotas,
and server certificate/key management. None of that is implemented here
by design - the brief for v0.2 was to get the networking architecture
right first (rendezvous → negotiation → UDP/TCP/relay → persistent
session → data + heartbeat + disconnect) and treat security hardening as
a v0.3 concern, and this document says so plainly rather than pretending
otherwise.

## 20. Known v0.2 limitations (recap)

- Symmetric NAT defeats UDP hole punching (§10) - relay fallback covers
  this case, at the cost of relay bandwidth/latency.
- TCP-direct is plain dial/accept, not true TCP simultaneous-open NAT
  traversal (§11).
- File resume across a full disconnect/reconnect is designed for on the
  wire but not implemented end-to-end yet (§8).
- No encryption/strong authentication (§19).
- Verified end-to-end on Linux for this release; Windows/macOS builds are
  expected to work (Indy 10 and FPC's RTL are cross-platform and no
  platform-specific code was introduced) but were not separately verified
  in this environment.
