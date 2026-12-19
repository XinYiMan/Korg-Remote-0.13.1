# Korg Remote – Protocollo applicativo KRMP 1.1

Riferimento normativo dei messaggi di controllo. Implementazione:
`common/KorgRemoteCommon/src/KRProtocol.pas` (codec) e `KRBinary.pas`
(convenzioni). Contesto architetturale: [`ARCHITECTURE.md`](ARCHITECTURE.md) §6–§7.

## 1. Convenzioni

* Interi **little-endian**, scritti byte per byte (come KSCR e KINP).
* `str` = `u16` lunghezza + byte UTF-8; `bytes` = `u32` lunghezza + byte.
* `bool` = `u8` 0/1 (altri valori: messaggio non valido).
* `perm` = `u32` bitmask di `TKRPermission` (bit 0 ViewScreen, 1 ControlMouse,
  2 ControlKeyboard, 3 Unattended, 4 ManageConfig, 5 FileTransfer); i bit
  sconosciuti vengono ignorati.
* `caps` = `u32` bitmask di `TKRCapability` (bit 0 Screen, 1 Input,
  2 MultiMonitor, 3 Cursor, 4 FileTransfer, 5 Clipboard).
* `reason` = `u8` `TKRCloseReason` (tabella §5); un valore sconosciuto è letto
  come `ProtocolError` (il rifiuto resta valido).
* Versione = `u16` (`major << 8 | minor`).

Dopo l'handshake ogni messaggio è il testo in chiaro di un record cifrato
(ARCHITECTURE §7.5). `ClientHello` e `HostHello` viaggiano in chiaro (contengono
solo chiavi effimere e nonce).

## 2. Intestazione (4 byte)

| Offset | Tipo | Campo |
|---|---|---|
| 0 | u8 | MsgType |
| 1 | u8 | Flags (0) |
| 2 | u16 | Reserved (0) |

Compatibilità in avanti: il decoder legge i campi noti e ignora i byte in coda;
un `MsgType` sconosciuto viene ignorato dal destinatario. Dimensione massima di
un messaggio di controllo: 1 MiB; di un blob di libreria: 4 MiB.

## 3. Messaggi

| Tipo | Nome | Corpo |
|---|---|---|
| 1 | ClientHello | u16 VersionMin, u16 VersionMax (Min ≤ Max), bytes Suites (1..16 id), bytes EphemeralKey (32, X25519), bytes Nonce (32), str Product (≤255) |
| 2 | HostHello | u16 Version, u8 Suite, bytes EphemeralKey (32), bytes Nonce (32), str Product |
| 19 | HostAuth | bytes Certificate (1..8192), bytes Signature (64, Ed25519) |
| 3 | ClientAuth | bytes Certificate, bytes Signature (64), u8 Mode (0 presidiata, 1 non presidiata), perm RequestedPermissions, bytes ResumeToken (0 o 32), **1.1:** str AccessPassword (max 128 byte; campo finale facoltativo: assente nei messaggi 1.0, letto come vuoto) |
| 4 | Accept | 16 byte SessionId (≠ 0), perm Granted, caps HostCapabilities, bytes ResumeToken (32), u32 ResumeWindowSec |
| 5 | Reject | reason, str Detail (≤1024) |
| 6 | WaitingApproval | u32 TimeoutSec |
| 7 | Capabilities | caps, bytes ScreenCodecs (id codec KSCR, ≤64), u8 MaxFps |
| 8 | PermissionsChanged | perm Permissions, reason, str Detail |
| 9 | SessionControl | u8 Command (1 Pause, 2 Resume, 3 StartScreen, 4 StopScreen, 5 EnableInput, 6 DisableInput), u32 Arg |
| 10 | MonitorSelect | u16 Count (≤16), Count × u32 MonitorID (≠ 0); Count = 0: tutti i monitor |
| 11 | QualityRequest | u8 Profile (0 auto, 1 velocità, 2 qualità), u8 MaxFps (1..60), u8 PreferredCodec (255 = nessuno) |
| 12 | KeyFrameRequest | (vuoto) |
| 13 | ScreenAck | u64 FrameId (ultimo frame KSCR completato), u64 BytesReceived |
| 14 | CursorUpdate | i32 X, i32 Y, bool Visible, u32 ShapeId, bool HasShape; se HasShape: u16 HotX, u16 HotY, u16 Width, u16 Height (1..256, Hot < dimensione), bytes Pixels (BGRA32, Width×Height×4) |
| 15 | Heartbeat | u64 SendTimeUs, u64 EchoTimeUs. EchoTimeUs = 0: richiesta (inviata ogni secondo); il destinatario risponde **subito** con EchoTimeUs = SendTimeUs della richiesta; RTT = ora − EchoTimeUs alla ricezione della risposta |
| 16 | Disconnect | reason, str Detail |
| 17 | Error | u16 Code, str Detail |
| 18 | Stats | u32 FpsX100, u32 RttMs, u32 KbpsIn, u32 KbpsOut, u32 FramesCompleted, u32 Resyncs, u32 InputEvents, u32 QueueDepth |
| 20 | ScreenScale (0.12.0) | u8 Percent (10..100): il controllato trasmette lo schermo ridotto a questa percentuale (dimensioni e posizioni dei monitor nella configurazione KSCR già ridotte); il controllante riporta posizioni del mouse e cursore alle coordinate reali. Inviato solo a chi dichiara `kcapScreenScale` |
| 21 | Chat (0.12.0) | str From (≤255 byte), str Text (1..2000 caratteri UTF-8; caratteri di controllo tolti, a capo = LF). Sul controllato `From` è sostituito dal nome verificato dal certificato dell'operatore; la riga è inoltrata agli altri operatori collegati allo stesso computer. Al massimo 5 righe al secondo per operatore |
| 22 | Shortcut (0.13.0) | u8 combinazione (0 Ctrl+Alt+Del, 1 Ctrl+Shift+Esc, 2 Ctrl+Esc, 3 Alt+Tab, 4 Alt+F4, 5 Alt+F2, 6 Win, 7 Win+D, 8 Win+E, 9 Win+R, 10 Win+L, 11 Win+Tab, 12 Print Screen, 13 Alt+Print Screen). Controllante → controllato |
| 23 | ShortcutList (0.13.0) | u32 combinazioni abilitate (un bit per valore), bool SecureDesktop (la schermata di sicurezza non è visibile al controllante). Controllato → controllante, all'inizio e a ogni cambio |
| 24 | ShortcutResult (0.13.0) | u8 combinazione, u8 esito (0 inviata, 1 non permessa, 2 disabilitata dal server, 3 non disponibile, 4 non riuscita) |
| 32–43 | file (0.13.0) | vedere §6 |
| 44–47 | riservati | trasferimento file |
| 0x80 | LibraryBlob | messaggio KSCR o KINP invariato (≥1 byte) |

### Esempi verificati dai test

Heartbeat (SendTimeUs = 0x0102030405060708, EchoTimeUs = 16):

```
0F 00 00 00  08 07 06 05 04 03 02 01  10 00 00 00 00 00 00 00
```

Reject (Busy, "AB"):

```
05 00 00 00  0E  02 00 41 42
```

## 4. Canali e direzioni

| Canale | Messaggi |
|---|---|
| 0 controllo | 1–17, 19–24 |
| 3 input | LibraryBlob con KINP (controllante → controllato: Events, StateSync, Control; controllato → controllante: MonitorConfig, Control) |
| 4 schermo | LibraryBlob con KSCR (controllato → controllante) |
| 5 telemetria | Stats (unreliable) |
| 6 file | 32–43 |

Sequenza normale: `ClientHello` → `HostHello` → `HostAuth` → `ClientAuth` →
(`WaitingApproval`) → `Accept` | `Reject` → `Capabilities` (entrambi) →
`SessionControl(StartScreen / EnableInput)` → flussi.

Capacità aggiunte nella 0.12.0 (bit di `caps`, compatibili: le versioni
precedenti ignorano i bit e i tipi di messaggio sconosciuti): bit 6
`kcapScreenScale` (il controllante converte le coordinate di un'immagine
ridotta; un controllante senza questo bit riceve sempre lo schermo al 100 %),
bit 7 `kcapChat`. Nella 0.13.0: bit 8 `kcapShortcuts` e, ora usato, bit 4
`kcapFileTransfer` (dichiarati da entrambi solo se la funzione è disponibile).

Livello dei record (0.12.0): cifratura e consegna alla rete di un record
avvengono sotto un blocco per canale (`TKRSession.SealAndSend`). Prima due
thread che scrivevano sullo stesso canale (sul controllato heartbeat e
posizione del cursore; sul controllante heartbeat e conferme dello schermo)
potevano numerare N e N+1 e consegnarli scambiati: l'altro lato chiudeva la
sessione con «errore di sicurezza (invalid record)».

Negoziazione della versione: il host sceglie la versione più alta compresa in
entrambi gli intervalli (`KRNegotiateVersion`); nessuna sovrapposizione →
`Reject(IncompatibleVersion)`.

## 5. Motivi di chiusura (`reason`)

| Valore | Nome | Valore | Nome |
|---|---|---|---|
| 0 | None | 10 | Timeout |
| 1 | LocalClose | 11 | NetworkLost |
| 2 | RemoteClose | 12 | ProtocolError |
| 3 | UserRejected | 13 | SecurityError |
| 4 | ApprovalTimeout | 14 | Busy |
| 5 | PolicyDenied | 15 | AdminRevoked |
| 6 | AuthenticationFailed | 16 | ReconnectExpired |
| 7 | CertificateRevoked | 17 | Shutdown |
| 8 | CertificateExpired | 18 | UserInterrupted |
| 9 | IncompatibleVersion | 19 | WrongPassword (1.1) |

I valori sono parte del protocollo: si aggiungono in coda, non si rinumerano.

### Password di accesso (1.1)

Le sessioni presidiate richiedono la password che il computer assistito mostra
(casuale, nuova a ogni avvio, oppure una password personale impostata
dall'utente). Viaggia solo dentro il record cifrato di `ClientAuth`. L'host la
confronta con un verificatore Argon2id (t=2, 8 MiB, sale casuale): la password
personale non è mai salvata in chiaro (`host.ini`, `[Access] PersonalPassword`).
Password assente o errata → `Reject(WrongPassword)` **prima** di mostrare la
richiesta all'utente; dopo 5 errori dello stesso operatore le richieste
presidiate di quell'operatore sono rifiutate per 60 s. Le sessioni non
presidiate (certificato + policy) e le riconnessioni con `ResumeToken` non
usano la password. Un client 1.0 (senza campo) verso un host 1.1 riceve
`WrongPassword`.

## 6. Trasferimento file (0.13.0)

Solo sul canale 6, dentro i record cifrati, fra lati che dichiarano entrambi
`kcapFileTransfer` e con il permesso «file» concesso. Definizione esatta dei
corpi: `common/KorgRemoteCommon/src/KRFileProtocol.pas`.

| Tipo | Nome | Contenuto |
|---|---|---|
| 32 | ListReq | id richiesta, prima voce voluta, percorso (vuoto = risorse: Desktop, Documenti, dischi...) |
| 33 | List | stato, percorso e cartella superiore, totale, voci (tipo, collegamento, nascosto, nome, dimensione, data); una pagina per messaggio |
| 34 | Put | id, conflitto (0 mantieni entrambi, 1 sostituisci, 2 salta), cartella di destinazione, percorso relativo (sempre con `/`; finale `/` = solo cartella), dimensione, data, chiave del file parziale, ripresa |
| 35 | Get | id, percorso, byte già ricevuti, dimensione e data attese |
| 36 | Start | id, stato, dimensione, data, posizione da cui partire |
| 37 | Data | id, posizione, dati (≤ 256 KiB) |
| 38 | Ack | id, byte ricevuti |
| 39 | End | id, SHA-256 di tutto il file |
| 40 | Result | id, stato, nome finale |
| 41 | Cancel | come Result; in entrambe le direzioni |
| 42 | MkDir | id richiesta, cartella, nome |
| 43 | OpResult | come Result |

```
invio:     PUT → ← START   DATA… → ← ACK…   END → ← RESULT
ricezione: GET → ← START   ← DATA… ACK… →   ← END   RESULT →
```

Guida sempre il controllante; il controllato risponde soltanto. Un messaggio
malformato chiude la sessione (`ProtocolError`).
