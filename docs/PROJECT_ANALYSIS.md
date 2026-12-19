# Korg Remote – Analisi dei progetti esistenti (FASE 1)

Stato: **COMPLETATA** – 2026-11-21. Nessun file delle tre librerie è stato modificato.

Esaminati: documentazione completa delle tre librerie; interfacce pubbliche di
tutte le classi usate dall'integrazione (`TKorgClient`, `IKorgPeerSession`,
`IKorgTransport`, `TKorgRendezvousServer`, `TKorgRelayServer`,
`TKorgInputSender`, `TKorgInputReceiver`, `TKorgScreenManager`,
`TKorgScreenReceiver`, `TKSProcessorOptions`); implementazione dei percorsi
critici per l'integrazione (scheduler, reliable/unreliable, trasporto UDP,
registrazione sul rendezvous). L'implementazione interna dei backend nativi
(X11/GDI/SendInput/Quartz) e dei codec non è stata riletta riga per riga: il
loro stato è quello dichiarato dalla documentazione e confermato dai test.

## Verifica eseguita (binari esistenti, più recenti di tutti i sorgenti)

| Suite | Risultato |
|---|---|
| `input/build/tests/KorgInputTests` | 100 test, 0 errori, 0 fallimenti, 0 blocchi di memoria non liberati (heaptrc) |
| `screen/build/tests/KorgScreenTests` | 87 test, 0 errori, 0 fallimenti |
| `network/.../tests/Korg.UnitTests` | 36 test, 0 errori, 0 fallimenti |
| `network/.../tests/Korg.LocalLoopback.Test` | ALL CHECKS PASSED in modalità UDP diretto, TCP diretto (`notcp`), relay |

Indy 10 è installato (`~/.lazarus/onlinepackagemanager/packages/Indy10/indylaz.lpk`).
Tutti i test sono locali (un solo PC, Linux/X11): nessuna prova LAN, Internet/NAT, Windows o macOS.

## 0. Struttura reale (diversa dal documento di specifica)

```
korg/
  input/                     ← la libreria è direttamente qui (NON input/KorgInputLibrary/)
    KorgInputLibrary.lpk, KorgInputLibraryLCL.lpk, src/, tests/, examples/, docs/, build/
  network/KorgNetworkLibrary/ ← unico caso con sottocartella
    KorgNetworkLibrary.lpk, src/, tests/, examples/, docs/
  screen/                    ← la libreria è direttamente qui
    KorgScreenLibrary.lpk, KorgScreenLibraryLCL.lpk, src/, lib/ (ABI C), tests/, examples/, docs/
```
Toolchain presente: FPC 3.2.2, lazbuild (Lazarus 3.0). Linux x86_64, X11.
Non c'è repository git: prima di qualsiasi modifica serve un backup.

## 1. KorgNetworkLibrary v0.2

- 7 unit (`Korg.Network.*`), dipende da **Indy 10 (`indylaz`)** + FCL. Nessuna dipendenza dalle altre librerie ✔.
- API: `TKorgClient` (Configure, Register/RegisterAsync, ConnectToPeer[Async], Stop,
  OnConnected/OnError/OnConnectionStateChanged) → `IKorgPeerSession`
  (SendUnreliable, SendReliable → MessageId, SendFile, Close, OnData(Channel, Kind, Data),
  OnDisconnected, OnMessageDelivered/Failed, eventi file).
- Server: `TKorgRendezvousServer` (TCP 5900/UDP 5901), `TKorgRelayServer` (TCP 5902) con esempi console.
- Negoziazione: UDP hole punching → TCP diretto (dial deterministico) → relay.
- Frame: "KORG", versione 1, big-endian, max 4 MiB; datagramma UDP max 60 KiB.
- Scheduler 4 priorità: High (canali 0 control, 1 chat, 2 clipboard, 3 input + ack) > Normal > Low (unreliable, **coalescing: solo l'ultimo frame per canale**) > Bulk (file).
- Heartbeat 3 s / timeout 12 s. Reliable: retry 250 ms × 8.
- Test dichiarati: 36/36 unit, loopback 12/12 in UDP/TCP/relay (non rieseguiti qui).

### Problemi rilevanti per Korg Remote (verificati nel codice)
1. **Nessuna cifratura né autenticazione** (dichiarato in ARCHITECTURE.md §19). Il relay vede tutto.
2. **ClientId non stabile**: generato casualmente dal rendezvous a ogni registrazione
   (`Korg.Network.Rendezvous.pas:390`, `TKorgRegisterMsg` contiene solo la porta TCP).
   Incompatibile con l'accesso non presidiato → serve un ID dispositivo persistente (modifica minima al protocollo REGISTER).
3. **Nessun controllo sulle connessioni in ingresso**: chiunque conosca l'ID ottiene una
   sessione (`TKorgClient.DoConnected`); l'approvazione deve stare nel livello applicativo (handshake proprio prima di qualunque flusso).
4. **Canale reliable bloccato per sempre dopo un fallimento**: se un messaggio supera
   `MaxRetries` viene scartato dal mittente (`RetryWatchdogTick`), ma il ricevitore
   attende `NextExpectedSeq` indefinitamente (`HandleReliableMessage`): tutti i messaggi
   successivi del canale restano nel buffer di riordino e non vengono mai consegnati.
   Inoltre `OnMessageFailed` riporta sempre Channel = 0. Va trattato come
   disconnessione/reset di sessione dal Manager, oppure corretto nella libreria (modifica minima documentata).
5. **Frame UDP > 60 KiB**: `TKorgUdpTransport.SendFrame` solleva un'eccezione, chiamata
   dal sender thread senza try/except → il thread del mittente termina e la sessione resta
   "connessa" ma muta. Il Manager deve frammentare i messaggi (encoder screen con
   MaxMessageSize ≤ ~56 KiB) e/o la libreria va protetta.
6. **Unreliable non adatto agli aggiornamenti incrementali dello schermo**: il coalescing
   scarta messaggi intermedi; KorgScreen richiede consegna ordinata e affidabile per i
   frame incrementali (o resync a ogni perdita). Il video deve usare `SendReliable` su un
   canale dedicato (priorità Normal, sotto l'input High) con controllo di flusso
   applicativo (ack di frame / finestra), perché la libreria non ha controllo di congestione.
7. Nessuna ripresa di sessione dopo disconnessione (una nuova negoziazione = nuova sessione).
8. Verificata solo su Linux; `KORG_LIBRARY_VERSION` = '0.2.0'.

## 2. KorgInputLibrary v1.0

- Package `KorgInputLibrary.lpk` (solo FCL) + `KorgInputLibraryLCL.lpk` (adattatore viewer).
- Nessun codice di rete: produce/consuma `TBytes` ✔.
- `TKorgInputSender` (controllante): eventi viewer/cattura → messaggi, coalescenza
  movimenti 8 ms, StateSync periodico, `ReleaseAll`, `EndSession`, uscita `OnPacket`.
- `TKorgInputReceiver` (controllato): decodifica difensiva, sessione (`OpenSession`),
  anti-replay su SequenceID, policy permessi (`SetFullControl/SetViewOnly/SetMouseOnly`),
  scorciatoie bloccate, rate limit, Pause/Resume, watchdog tasti bloccati (3 s),
  `ReleaseAll` garantito → **RELEASE_ALL_INPUTS è già implementato** (`kccReleaseAll`).
- Protocollo "KINP" v1.0 little-endian, envelope 16 byte, max 256 KiB.
- Stato backend: X11 eseguito; Windows compilato **mai eseguito**; macOS solo type-check;
  Wayland e Android controllato non implementati (bridge `external`).
- 100 test dichiarati superati, 0 leak.

### Problemi
1. `src/integration/KorgInputScreenBridge.pas` usa unit di KorgScreen: viola la regola
   "Input non dipende da Screen". È fuori dal package: andrà spostato/duplicato nel livello
   applicativo (KorgRemoteManager), non cancellato.
2. Anti-replay con SequenceID strettamente crescente: richiede trasporto ordinato
   (reliable, canale 3 – già High priority nella rete).
3. Il SessionID non è un segreto: l'autorizzazione deve avvenire prima di `OpenSession`.

## 3. KorgScreenLibrary v1.0

- Package `KorgScreenLibrary.lpk` (FCL, paszlib; zstd dinamico opzionale) + LCL; libreria condivisa con ABI C in `lib/`.
- Nessuna dipendenza dalla rete ✔.
- `TKorgScreenManager` (Initialize, StartCapture, GetNextUpdate/ReleasePacket, ForceFullFrame);
  `TKorgScreenReceiver` (ApplyUpdate, OnSyncLost, GetVirtualDesktopImage).
- Pipeline: cattura → tile → diff (hash+verifica) → regioni → codec (Raw/Zlib/Zstd/PNG/JPEG) → messaggi "KSCR" v1.0.
- Multi-monitor con MonitorID stabili condivisi con KorgInput; ConfigID/StreamID/FrameID/BaseFrameID; frame divisibili in parti.
- Richiede trasporto **affidabile e ordinato** per lo streaming incrementale; su perdita → `OnSyncLost` → il Manager deve chiedere `ForceFullFrame`.
- Backend: X11 testato; GDI compilato **mai eseguito**; DXGI, Wayland, macOS, Android non implementati (interfaccia Push).
- Prestazioni dichiarate ≈ 50 fps a 2304×1440; key frame ≈ 260 KB (→ va frammentato per UDP, vedi §1.5).
- 87 test superati (verificato).

### Problemi
1. `TKSProcessorOptions.MaxMessageSize` vale 1 MiB per default: su sessioni UDP
   va impostato dal Manager a ≤ ~56 KiB (limite datagramma 60 KiB meno header
   rete e reliable), altrimenti scatta il problema §1.5. Su TCP/relay il limite è 4 MiB per frame.
2. **Il cursore del mouse non è incluso** nell'immagine X11
   (`KorgScreenCaptureX11.pas:16`). Il client dovrà disegnare un cursore locale
   o il protocollo Korg Remote dovrà trasportare la posizione/forma del cursore
   remoto: nessuna delle tre librerie lo fornisce oggi.
3. Backpressure: con `kbpCoalesce` il Manager di Korg Remote deve consumare
   `GetNextUpdate` solo quanto la rete smaltisce (finestra di frame in volo),
   così la catena incrementale non si spezza e la latenza resta limitata.
4. Il receiver chiama gli eventi nel thread di `ApplyUpdate` (thread di rete):
   la UI deve usare `TThread.Queue`.

## 4. Conclusioni preliminari per la FASE 2

- Le tre librerie sono indipendenti e componibili tramite `TBytes`; il formato dati non va toccato.
- Mappatura canali proposta: 0 controllo/protocollo Korg Remote (reliable), 3 input (reliable, High), 4 schermo (reliable con finestra applicativa), 5 statistiche (unreliable), 6 file.
- Modifiche minime necessarie alla rete (da approvare): ID dispositivo persistente; gestione
  fallimento reliable (reset canale o evento di errore fatale con canale corretto);
  protezione del sender thread dall'eccezione UDP; cifratura end-to-end (TLS/DTLS o
  libsodium/OpenSSL sul payload a livello applicativo, così il relay resta cieco).
- Piattaforme realmente utilizzabili oggi: solo **Linux X11**. Windows richiede test reali.

- Il rendezvous comunica a tutti un solo relay (`RelayHost`, default
  `127.0.0.1`): va configurato con l'indirizzo reale. Relay e rendezvous non
  autenticano i client; il relay ha solo un limite di coppie (`MaxPairings`
  4096), **nessun limite di banda** (richiesto dalla specifica §14).

## 5. Tabella riassuntiva: requisiti della specifica vs. stato reale

| Requisito | Stato | Dove intervenire |
|---|---|---|
| Cattura/diff/codifica/ricostruzione desktop, multi-monitor | presente (X11; GDI non eseguito) | – |
| Iniezione input, RELEASE_ALL, permessi, pausa | presente (X11; Windows non eseguito) | – |
| UDP punching, TCP diretto, relay, heartbeat | presente | – |
| Priorità input > video > file | presente (canale 3 High, altri Normal/Low/Bulk) | uso corretto dei canali nel Manager |
| ID dispositivo stabile | **assente** | modifica minima a REGISTER (rete) |
| Autenticazione, cifratura E2E, anti-replay crittografico | **assente** | livello applicativo + libreria standard (OpenSSL/libsodium) |
| Approvazione della connessione | **assente** | protocollo Korg Remote |
| Riconnessione/ripresa sessione | **assente** | Manager (nuova sessione rete + key frame + StateSync) |
| Cursore remoto | **assente** | protocollo Korg Remote |
| Limiti di banda relay | **assente** | relay server |
| Wayland, macOS, Android, DXGI | **non implementati** | fasi successive, bridge esterni |
| Trasferimento file | presente nella rete (senza ripresa tra sessioni) | predisposizione |
