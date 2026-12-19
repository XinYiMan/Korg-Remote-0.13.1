# Korg Network Library – Changes

## v0.4.2 – 2026-12-09

### N11 – No sequence gap when the reliable queue is full
*Why:* `TKorgPeerSession.SendReliable` numbered the message (per channel)
and only then asked `EnqueueReliable` to queue it; when the queue of
messages waiting for an ack was full (`KORG_MAX_RELIABLE_QUEUE`) the message
was refused (result 0) but its number was already used. The receiver then
waited forever for the missing number and kept every later message of that
channel in its reorder buffer: the channel stopped.
* Numbering and queueing now happen in one step under `FLock`; a refused
  message consumes no number. The caller may simply send it again.
* Wire protocol unchanged. `KORG_LIBRARY_VERSION = '0.4.2'`.
  Backup before the change: `korg/backup/KorgNetworkLibrary-0.4.1-prima-seqgap-20261209.tar.gz`.

## v0.4.1 – 2026-12-04

### N10 – Larger UDP socket buffers
*Why:* on Windows the screen of Korg Remote refreshed about every 10 s over
direct UDP. Datagrams are up to `KORG_MAX_UDP_DATAGRAM` (60 KiB) and the
application sends bursts of up to 2 MiB; the default Windows UDP receive
buffer (64 KiB) holds about one datagram, so most of every burst was dropped
and recovered only by retransmission.
* `KORG_UDP_SOCKET_BUFFER` = 8 MiB; `TKorgClient.RegisterAsync` sets
  `SO_RCVBUF` and `SO_SNDBUF` on every binding of the peer UDP socket right
  after opening it (best effort: errors are ignored; Linux caps the value at
  `net.core.rmem_max` / `wmem_max`).
* Wire protocol unchanged. `KORG_LIBRARY_VERSION = '0.4.1'`.
  Backup before the change: `korg/backup/KorgNetworkLibrary-0.4.0-prima-udpbuf-20261204.tar.gz`.
* Tests: unit 51/51, integration 38/38, loopback 3 modes.

## v0.4.0 – 2026-11-21

### N9 – Announcements from the rendezvous
*Why:* Korg Remote must push the CA-signed revocation list and access policy
to every computer, including idle ones (a revoked operator would not bring
the new list himself).
* New command `kcAnnounce` (17): `TKorgAnnounceMsg` {Topic, Data}, data opaque.
* `TKorgRendezvousServer.Announce(Topic, Data)`: sent to registered clients and
  retained per topic (max 32 topics); clients registering later receive the
  last value of every topic right after REGISTER_ACK.
* Compatibility: the server records the version a client sends in HELLO and
  announces only to clients >= `KORG_ANNOUNCE_MIN_VERSION` ('0.4.0'); older
  clients, whose decoder would reject command 17, never receive it.
  `KorgCompareVersions`; `KorgDecodeHello` no longer raises on bad input.
* `TKorgClient.OnAnnouncement` (control reader thread; handler exceptions
  are caught). `ClientVersionOf`, `RegisteredIds` for status pages.
* `KORG_LIBRARY_VERSION = '0.4.0'`. Backup before the change:
  `korg/backup/KorgNetworkLibrary-0.3.0-N8-20261121.tar.gz`.
* Tests: version comparison, codec (every truncation), and in
  `Korg.V03.Integration.Test`: delivery, retention for late clients,
  replacement, a raw "0.3" client receives nothing and stays connected
  (unit 50/50, integration 38/38, loopback 3 modes).
* Phase 8 (tests only): `TestLossyLinkReliableOrdering`, sessions over a
  medium losing 10 %, duplicating 5 % and reordering frames (unit 51/51).

## v0.3.0 – 2026-11-21 (Korg Remote integration)

Minimal changes required by Korg Remote (see `korg/docs/ARCHITECTURE.md` §5).
Backup of v0.2 before any change: `korg/backup/KorgNetworkLibrary-20261121.tar.gz`.
The wire protocol version stays `1`: every change is backward compatible.

### N1 – Requested (stable) client ids
*Why:* the rendezvous assigned a new random id at every registration, so an
unattended computer could not be reached by a stable id.
* `TKorgRegisterMsg` gains `RequestedClientId` and `AuthData`, appended after
  `RequestedTcpPort` and written only when used: a v0.2 REGISTER is
  byte-for-byte unchanged, v0.2 servers ignore the trailing bytes.
* `KorgDecodeRegister` now returns `False` on truncated input instead of raising.
* `TKorgRendezvousServer.OnAuthorizeRegistration(RequestedId, AuthData, PeerIP, var Allow, var Reason)`:
  the application verifies the opaque proof (the library contains no
  cryptography). Without a handler a requested id is refused unless
  `AllowUnverifiedClientIds` (lab use only) is set. Refusal = `ERROR 403` + disconnect.
* `KorgIsValidClientId`: 1..64 characters `A-Z a-z 0-9 - _ .`.
* An authorized re-registration of an id replaces the previous record. Only
  the connection that currently owns an id can refresh or remove it (the
  old connection's disconnect no longer deletes the new owner).
* Removed client records are freed after a 30 s grace period
  (`FRetired`) instead of immediately, because another connection thread
  may still hold a pointer obtained under the lock (a lookup in progress).
* `TKorgClient.RequestedClientId` and `OnBuildRegistrationAuth` (called just
  before REGISTER, so the application can sign fresh data each time).

### N2 – Lookup authorization
*Why:* any registered client could obtain the endpoints of any other.
* `TKorgRendezvousServer.OnAuthorizeLookup(RequesterId, TargetId, var Allow, var Reason)`,
  evaluated before the target is even looked up (a denied requester cannot
  probe which ids are online). Refusal = `ERROR 403`.

### N3 – A failed reliable message ends the session
*Why (bug):* after `MaxRetries` the sender dropped the message, but the
receiver kept waiting for that sequence number forever: every later message
of the channel stayed in the reorder buffer and was never delivered.
`OnMessageFailed` also always reported channel 0.
* `OnMessageFailed` reports the real channel.
* The session then fails: `GetConnected = False`, every `Send*` is refused,
  a best-effort `CLOSE` tells the peer, `OnDisconnected` fires with
  `reliable delivery failed on channel N ...`. Semantics: ordered or disconnected.
* The transport is not disconnected from the sender thread (that could
  deadlock with an application calling `Close` from a reader callback);
  the application calls `Close` as after a heartbeat timeout.

### N4 – Oversize payloads and sender-thread exceptions
*Why (bug):* a payload over ~60 KiB on a UDP session made
`TKorgUdpTransport.SendFrame` raise inside the sender thread, which
terminated: the session stayed "connected" but silent.
* `KorgMaxDataPayload(Method)` and `KORG_DATA_OVERHEAD` (32 bytes): largest
  application payload per transport (UDP/unknown: 61 408 bytes; TCP/relay:
  4 MiB − 32).
* `SendReliable` / `SendUnreliable` refuse larger payloads (0 / False)
  **before** consuming a sequence number (no gap for the receiver).
* Every `SendFrame` in the sender thread is protected: a failing unreliable
  frame or file chunk is dropped and logged; a failing tracked reliable
  message makes the session fail (N3).

### N5b – Client: failed registration did not release its resources
*Why (bug, found by the new tests):* when `Register` failed (refused or
timed out) the control connection, its reader thread, the UDP socket and
the peer listener stayed open, and `Stop` returned immediately because the
state was already `Disconnected`. The next `Register` overwrote them and the
old reader thread woke the new attempt at the wrong moment, so it failed.
* New `ReleaseResources`, used by `Stop` (also in state `Disconnected`) and by
  a failed `Register`: the same client can register again.
* Note: with `RegisterAsync` alone a refusal leaves the state in
  `Connecting`; applications that need retries use `Register` (Korg Remote does).

### N6 – Relay bandwidth limit and statistics
*Why:* required by the Korg Remote specification (§14), absent in v0.2.
* `TKorgRelayServer.MaxBytesPerSecondPerPairing` (0 = unlimited, default):
  token bucket per direction per pairing (burst = 1 s), enforced by pausing
  the reading side so TCP flow control pushes back on the sender.
* `TKorgRelayServer.GetStatistics`: active/total pairings, bytes and frames
  forwarded, time spent throttled.

### N7 – Registration keepalive (found in phase 5)
*Why (bug, present since v0.2):* after registering, `TKorgClient` never sent
anything on its control connection, so the rendezvous removed every idle
client after `KORG_CLIENT_TTL_SECONDS` (120 s): a resident host lost its
registration every 2 minutes and came back with a NEW id (unreachable in the
meantime). Its UDP endpoint was also never refreshed (NAT mappings expire).
No test lasted 2 minutes. Found when the real Korg Remote host became
unreachable during the first end-to-end test.
* `TKorgClient` starts a keepalive thread once registered: every
  `KeepaliveIntervalMs` (default `KORG_DEFAULT_KEEPALIVE_INTERVAL_MS` = 30 s)
  a TCP `PING` (the rendezvous answers `PONG` and refreshes `LastSeen`) and a
  UDP `HELLO` (refreshes the public endpoint / NAT mapping). Stopped by
  `ReleaseResources` after the control reader, before the connection is freed.
* `TKorgRendezvousServer.ClientTtlSeconds` (default 120) and a cleanup sweep
  adapted to it, with short sleeps (Stop no longer waits up to 5 s).
* Test: `Korg.V03.Integration.Test` – TTL 3 s, a client with keepalive keeps
  its id after 8 s, a client without keepalive is dropped (30/30).
* Backup before the change: `korg/backup/KorgNetworkLibrary-0.3.0-20261121.tar.gz`.

### N8 – Queued reliable messages: use-after-free and leak (found in phase 6)
*Why (bugs, present since v0.2):* the retry watchdog re-queues a message for
retransmission; if the acknowledgement of the first copy arrived while a copy
was still queued or being written, `HandleReliableAck` freed the object and
the sender thread then read and wrote freed memory. The same happened when a
message was given up after `MaxRetries` while queued. Acks still queued when a
session closed were leaked. Found by the heaptrc run of the Korg Remote tests.
* `TKorgPendingReliable.InQueue / Sending / Dead`: an item acknowledged or
  given up while in use is only marked Dead; the last user frees it.
* The watchdog no longer re-queues an item that is already waiting to be sent
  (it only duplicated it and burned a retry).
* The destructor frees queued acks and dead items.
* Tests: `TestAckWhileSending` (ack delivered inside the send call) and
  `TestAckWhileQueuedStress` (random ack delays, retransmissions every 20 ms).
  With the previous `Korg.Network.Session.pas` the first one ends in an
  access violation; with N8 both pass, heaptrc reports no leak of the library.
* Backup before the change: `korg/backup/KorgNetworkLibrary-0.3.0-N7-20261121.tar.gz`.

### Other
* `KORG_LIBRARY_VERSION = '0.3.0'`.
* `tests/Korg.UnitTests.lpr` uses `cthreads` (the new tests start session threads).

### Tests
* `tests/Korg.Tests.V03.pas` (in `Korg.UnitTests`): REGISTER compatibility,
  round trip, truncation, id validation, `KorgMaxDataPayload`, oversize
  refusal without sequence gap, sender survives a transport exception,
  reliable failure is fatal with the right channel and `Close` does not hang.
* `tests/Korg.V03.Integration.Test` (real rendezvous/relay/clients): N1, N2,
  re-registration, N5b, N6 throttling (768 KiB at 256 KiB/s ≥ 2 s) and statistics.
* Verified 2026-11-21, 5 consecutive runs each: unit tests 46/46, v0.3
  integration 25/25 (30/30 with the N7 checks, 3 further runs), loopback "ALL CHECKS PASSED" in UDP, TCP-direct and relay.

### Note for applications
Reliable retransmission is time based (`RetryIntervalMs × MaxRetries`,
default 250 ms × 8). Over TCP/relay, or when a large backlog is queued,
acknowledgements can legitimately take longer: with N3 that ends the
session. Applications sending bulk data on reliable channels should raise
these options (`TKorgClient.SessionOptions`) and bound the data in flight.
