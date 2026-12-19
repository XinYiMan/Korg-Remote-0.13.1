# Korg Remote – Architettura (FASE 2)

Versione del documento: 1.6 – 2026-11-21 (1.6: fase 9 – pacchetti, configurazione aziendale in /etc/korgremote, versione del software nell'audit; vedere INSTALL.md).
Versione 1.5 – 2026-11-21 (1.5: fase 7 – annunci N9 per revoche e
policy, policy firmata, KRAudit in Common, servizi in `server/`, console
`remote/KorgRemoteAdmin`; l'audit delle sessioni resta sui computer).
Versione precedente 1.4 – 2026-11-21 (1.4: fase 6 – handshake e record
layer nel Manager, Security limitato a primitive, certificati, revoca, chiavi;
dettagli in `SECURITY.md`).
Versione precedente 1.3 – 2026-11-21 (1.3: fase 5, cursore XFixes,
`ManualRelease`, keepalive N7 della rete).
Versione precedente 1.2 – 2026-11-21 (1.2: fase 4 realizzata, heartbeat
richiesta/risposta, modalità di sviluppo non sicura, vedi `docs/STATUS.md`).
Versione precedente 1.1 – 2026-11-21 (1.1: messaggio `HostAuth`, correzione N5b,
formato dei messaggi in [`PROTOCOL.md`](PROTOCOL.md); modifiche alla rete realizzate,
vedi `network/KorgNetworkLibrary/CHANGES.md`).
Prerequisito: [`PROJECT_ANALYSIS.md`](PROJECT_ANALYSIS.md) (stato reale delle tre librerie).

Decisioni del committente recepite:
* le correzioni minime necessarie alla rete si fanno **dentro KorgNetworkLibrary**
  (backup preventivo, motivazione documentata, nessuna riscrittura);
* la crittografia usa le librerie di **Xor-el**: CryptoLib4Pascal,
  HashLib4Pascal, SimpleBaseLib4Pascal (già impiegate in altri progetti del
  committente, es. Lumina).

---

## 1. Principi

1. Le tre librerie restano autonome; si integrano solo tramite `TBytes` e le
   loro API pubbliche. I formati binari KSCR (screen) e KINP (input) **non
   cambiano**: viaggiano intatti, cifrati, dentro il protocollo Korg Remote.
2. Il core applicativo (Common, Security, Manager) non usa la LCL.
3. Ogni funzione dichiarata deve essere verificabile da un test; ciò che una
   piattaforma non consente è documentato come non disponibile.
4. Sicurezza end-to-end tra operatore e postazione: rendezvous e relay non
   leggono né modificano il contenuto delle sessioni.

## 2. Struttura delle directory

```
korg/
  input/                         KorgInputLibrary        (invariata)
  screen/                        KorgScreenLibrary       (invariata)
  network/KorgNetworkLibrary/    KorgNetworkLibrary      (correzioni minime, §5)
  thirdparty/                    copie delle librerie Xor-el (§7.1)
    CryptoLib4Pascal/  HashLib4Pascal/  SimpleBaseLib4Pascal/
  common/KorgRemoteCommon/       KorgRemoteCommon.lpk    tipi condivisi, codec messaggi
  security/KorgRemoteSecurity/   KorgRemoteSecurity.lpk  identità, certificati, handshake, cifratura
  remote/
    KorgRemoteManager/           KorgRemoteManager.lpk   motore applicativo (no LCL)
    KorgRemoteClient/            applicazione operatore (LCL)
    KorgRemoteHost/              applicazione residente (LCL + modalità senza finestra)
    KorgRemoteAdmin/             console amministrativa (LCL)
  server/
    KorgRemoteRendezvous/        demone rendezvous + directory
    KorgRemoteRelay/             demone relay
  tests/                         test unitari, di integrazione, fault injection
  docs/
  backup/                        archivi datati prima di ogni modifica alle librerie
```

Le cartelle reali `input/` e `screen/` non vengono rinominate né spostate
(la specifica ipotizzava `input/KorgInputLibrary/`: si adotta la struttura esistente).

## 3. Dipendenze

```
                    KorgRemoteClient  KorgRemoteHost  KorgRemoteAdmin      (LCL)
                           \               |              /
                            +------ KorgRemoteManager ---+   KorgRemoteRendezvous / Relay (console)
                            |     |       |       |                 |
             KorgInputLibrary  KorgScreenLibrary  KorgNetworkLibrary |
                            \                     |                  |
                             +---- KorgRemoteSecurity --------------+
                                          |
                                   KorgRemoteCommon       CryptoLib4Pascal → HashLib4Pascal, SimpleBaseLib4Pascal
```

Regole:
* Input, Screen, Network non dipendono l'una dall'altra né da alcun pacchetto Korg Remote.
* `KorgRemoteCommon` dipende solo da RTL/FCL.
* `KorgRemoteSecurity` dipende da Common e dalle librerie Xor-el, non dalle tre librerie.
* `KorgRemoteManager` è l'unico punto che conosce tutte e tre le librerie.
* `KorgInputScreenBridge.pas` (oggi in `input/src/integration`, viola
  "Input non dipende da Screen") **non viene cancellato**: il Manager usa una
  propria unit `KRScreenInputBridge` con la stessa conversione
  `TKSMonitorInfo ↔ TKIMonitorInfo`; il file originale resta come esempio della libreria.
* Il relay dipende solo da Network (non vede chiavi né certificati).

## 4. Componenti

### 4.1 KorgRemoteCommon

Solo definizioni condivise, nessuna logica di rete o crittografia:

| Unit | Contenuto |
|---|---|
| `KRTypes` | `TKRDeviceId`, `TKROperatorId`, `TKRSessionId` (128 bit casuali), ruoli (`krrAdministrator`, `krrOperator`, `krrViewer`), permessi (`TKRPermission`: ViewScreen, ControlMouse, ControlKeyboard, Unattended, ManageConfig, FileTransfer), stati sessione (§8), modalità (Attended / Unattended / ViewOnly), codici di errore e motivi di chiusura |
| `KRGeometry` | monitor e desktop virtuale in forma neutra (`TKRMonitorInfo`), conversioni da/verso le librerie fatte nel Manager |
| `KRProtocol` | costanti, versioni e codec binari dei messaggi di controllo (§6) |
| `KRConfig` | configurazione (server, porte, timeout, qualità, policy locali) in file INI/JSON |
| `KRBinary` | reader/writer little-endian con limiti, come nelle librerie esistenti |

### 4.2 KorgRemoteSecurity

| Unit | Contenuto |
|---|---|
| `KRCrypto` | wrapper sottili su CryptoLib4Pascal: X25519, Ed25519, HKDF-SHA256, HMAC-SHA256, AES-256-CTR, SHA-256, Argon2id, generatore casuale (`TSecureRandom`), confronto a tempo costante, azzeramento della memoria delle chiavi |
| `KRCertificates` | certificati Korg Remote firmati dalla CA aziendale (§7.3) |
| `KRRevocation` | lista di revoca firmata e versionata |
| `KRHandshake` | handshake autenticato (§7.4), macchina a stati pura, testabile senza rete |
| `KRRecordLayer` | cifratura e autenticazione dei messaggi, anti-replay (§7.5) |
| `KRKeyStore` | archiviazione protetta delle chiavi private (§7.6) |

### 4.3 KorgRemoteManager

Coordina sessioni, flussi e politiche. Non duplica funzioni delle librerie: le
istanzia e le collega.

| Unit | Responsabilità |
|---|---|
| `KRSessionManager` | elenco sessioni, creazione/chiusura, limiti, eventi verso la UI |
| `KRSession` | una sessione: stato, permessi, statistiche, risorse proprie |
| `KRStateMachine` | macchina a stati esplicita (§8), funzione pura di transizione |
| `KRConnector` | uso di `TKorgClient`: registrazione, `ConnectToPeerAsync`, sessioni in ingresso |
| `KRSecureChannel` | handshake + record layer sopra `IKorgPeerSession`; instradamento per canale e tipo |
| `KRHostSession` | lato controllato: `TKorgScreenManager`, `TKorgInputReceiver`, approvazione, policy |
| `KRClientSession` | lato controllante: `TKorgScreenReceiver`, `TKorgInputSender`, vista |
| `KRScreenStream` | pompa video con controllo di flusso e adattamento qualità (§9) |
| `KRInputStream` | pompa input, RELEASE_ALL, StateSync, abilitazione mouse/tastiera |
| `KRCursor` | posizione e forma del cursore remoto (manca nelle librerie, §9.4) |
| `KRPolicy` | valutazione autorizzazioni: certificato, ruolo, revoca, policy dispositivo |
| `KRAudit` | log di audit (§12) |
| `KRStats` | statistiche in tempo reale (§10) |
| `KRScreenInputBridge` | conversioni monitor Screen ↔ Input |

Tutti gli eventi verso la UI partono da thread di lavoro: le applicazioni LCL
li ricevono tramite `TKRUIBridge` (coda propria + `Application.QueueAsyncCall`;
fino alla 0.10 era `TThread.Queue`, i cui eventi FPC cancella quando il thread
che li ha accodati termina).

### 4.4 Applicazioni

Dalla 0.10 le due applicazioni sotto sono **un solo programma, KorgRemote**
(schede «Dai assistenza» = ex KorgRemoteClient, «Ricevi assistenza» = ex
KorgRemoteHost; `remote/README.md`).

* **Dai assistenza** (ex KorgRemoteClient): schede (una `TKRClientSession` per
  scheda), ID, recenti, dispositivi autorizzati, monitor, schermo intero,
  adattamento / dimensione reale, qualità, interruttori mouse/tastiera, chat,
  statistiche. Usa `TKorgInputLCLAdapter` e `KorgScreenLCL` per disegno e
  coordinate (`TKISurfaceView` è lo stesso calcolo per immagine e click).
  Schermo intero (0.12.1): solo `WindowState := wsFullScreen`, senza cambiare
  `BorderStyle` (che ricrea la finestra); all'uscita lo stato viene prima
  risincronizzato, perché la LCL GTK2 riporta a `wsNormal` una finestra che il
  window manager ha messo a schermo intero. Barra di uscita a scomparsa in
  alto al centro (timer che segue il puntatore sul bordo superiore).
* **Ricevi assistenza** (ex KorgRemoteHost): ID, stato, richiesta di
  approvazione, operatore connesso, pulsante di interruzione (chiude e invia
  RELEASE_ALL), pausa locale (`Receiver.Pause`), configurazione accesso non
  presidiato (solo con permesso ManageConfig o profilo amministrativo), log.
  Avvio automatico (§11).
* **Logo** (0.12.1): icona degli eseguibili dalle risorse (`MAINICON`, `.ico`
  accanto a ogni `.lpi`), logo PNG incorporato (`KRUILogo`) per la schermata di
  avvio e la scheda Crediti; sorgente e generatore in `branding/`.
* **KorgRemoteAdmin**: detiene (offline) la chiave della CA aziendale, emette
  certificati di operatori e dispositivi, pubblica revoche e policy sul
  rendezvous, consulta sessioni e audit.

### 4.5 Server

* **KorgRemoteRendezvous**: `TKorgRendezvousServer` + validazione della
  registrazione (firma del dispositivo), autorizzazione delle ricerche, directory
  (dispositivi, policy, lista di revoca, audit ricevuti) su SQLite (`sqldb` di FPC).
* **KorgRemoteRelay**: `TKorgRelayServer` + limiti di banda per coppia,
  statistiche, configurazione. Demone Linux (systemd), nessuna chiave di sessione.

## 5. Modifiche minime a KorgNetworkLibrary

Procedura: archivio `backup/KorgNetworkLibrary-AAAAMMGG.tar.gz` prima di
toccare qualsiasi file; ogni modifica annotata in `network/KorgNetworkLibrary/CHANGES.md`
con motivazione e test di regressione; versione libreria `0.3.0`; i 36 unit
test e il loopback nelle tre modalità devono restare verdi.

| # | Modifica | Motivazione | Compatibilità |
|---|---|---|---|
| N1 | **ID cliente richiesto**: `TKorgRegisterMsg` riceve in coda `RequestedClientId: string` e `AuthData: TBytes`; il rendezvous chiama un nuovo evento `OnAuthorizeRegistration(ClientId, AuthData, PeerIP, out Reason): Boolean`. Senza ID richiesto il comportamento resta quello attuale (ID casuale). Se l'ID è già registrato e l'autorizzazione riesce, la vecchia registrazione viene sostituita (riconnessione del dispositivo). `TKorgClient` espone `RequestedClientId` e `RegistrationAuthData`. | Accesso non presidiato: l'ID deve essere stabile e non usurpabile. La libreria resta priva di crittografia: la verifica la fa l'applicazione nell'evento. | Il decoder attuale ignora i byte in coda: nessun cambio di `KORG_PROTOCOL_VERSION`. |
| N2 | **Autorizzazione delle ricerche**: evento `OnAuthorizeLookup(RequesterId, TargetId, out Reason): Boolean` sul rendezvous. | Un client non autorizzato non deve ottenere gli endpoint di una postazione. | Solo lato server. |
| N3 | **Fallimento reliable = errore fatale di sessione**: quando un messaggio supera `MaxRetries`, oltre a `OnMessageFailed` (ora con il canale corretto invece di 0) la sessione viene chiusa con motivo `reliable delivery failed`. | Oggi il ricevitore resta bloccato per sempre in attesa della sequenza mancante (bug verificato). Chiudere ripristina la semantica "ordinato o disconnesso" che Screen e Input richiedono; la riconnessione la gestisce il Manager. | Comportamento più rigoroso, stesso protocollo. |
| N4 | **Sender thread protetto**: `try/except` intorno a ogni `SendFrame`; un frame troppo grande per il trasporto fa fallire quel messaggio (`OnMessageFailed`) senza terminare il thread. Nuova funzione `KorgMaxDataPayload(Method)` che indica la dimensione utile massima per `SendReliable`/`SendUnreliable`. | Oggi un payload > 60 KiB su UDP termina il thread e lascia la sessione "connessa" ma muta (bug verificato). | Nessun cambio di protocollo. |
| N5 | **Opzioni reliable per sessione**: `MaxRetries`/`RetryIntervalMs` già in `TKorgSessionOptions`, nessuna modifica; il Manager li imposta. | – | – |
| N5b | **Client: rilascio delle risorse dopo una registrazione fallita** (bug trovato dai nuovi test): `Register` rifiutato o scaduto lasciava aperti connessione di controllo, thread, socket UDP e listener; `Stop` usciva subito e il tentativo successivo falliva. Nuovo `ReleaseResources` usato da `Stop` e da `Register` fallito. | Il Manager deve poter ripetere la registrazione (perdita del rendezvous, rifiuto temporaneo). | Nessun cambio di protocollo. |
| N6 | **Limite di banda del relay**: token bucket per coppia (`MaxBytesPerSecondPerPairing`, 0 = illimitato) e contatori per coppia esposti per le statistiche. | Requisito §14 della specifica, assente oggi. | Solo lato server. |

Non si aggiunge TLS alla libreria: la riservatezza è garantita end-to-end dal
livello Security (§7), che protegge anche il percorso via relay. Il canale di
controllo verso il rendezvous resta in chiaro: transitano ID, indirizzi IP e
blob firmati (registrazione, revoche), non contenuti di sessione. Questo limite
è dichiarato; un'evoluzione possibile è il trasporto TLS di Indy verso il rendezvous.

## 6. Protocollo applicativo Korg Remote (KRMP)

### 6.1 Canali della sessione di rete

| Canale (`Korg.Network.Types`) | Uso | Consegna | Priorità rete |
|---|---|---|---|
| 0 `korgChannelControl` | handshake, controllo sessione, permessi, heartbeat applicativo, cursore, ack video | reliable | High |
| 3 `korgChannelInput` | messaggi KINP controllante → controllato e risposte (MonitorConfig, Pause) | reliable | High |
| 4 `korgChannelScreen` | messaggi KSCR | reliable + finestra applicativa (§9) | Normal |
| 5 `korgChannelTelemetry` | statistiche periodiche | unreliable (perdibile, ultima vince) | Low |
| 6 `korgChannelFile` | trasferimento file cifrato (§13) | reliable | Bulk |

Input e controllo sono quindi sempre schedulati prima del video: il traffico
grafico non può bloccare mouse e tastiera.

### 6.2 Formato

Ogni payload di rete, dopo l'handshake, è un **record cifrato** (§7.5). Il
testo in chiaro del record è:

```
u8   MsgType      (tabella 6.3; per i canali 3 e 4: 0x80 = blob di libreria)
u8   Flags
u16  Reserved
...  corpo (little-endian, stringhe u16+UTF-8, sotto-record con lunghezza propria
     come in KSCR/KINP: i campi nuovi si aggiungono in coda)
```

Sui canali 3 e 4 il corpo è il messaggio KINP/KSCR **byte per byte invariato**.

### 6.3 Messaggi di controllo (canale 0)

| Codice | Messaggio | Direzione | Contenuto principale |
|---|---|---|---|
| 1 | `ClientHello` | C→H | versioni supportate (min/max), suite crittografiche, chiave effimera X25519, nonce (in chiaro, §7.4) |
| 2 | `HostHello` | H→C | versione e suite scelte, chiave effimera, nonce |
| 19 | `HostAuth` | H→C | certificato del dispositivo e firma del transcript (cifrati con le chiavi di handshake) |
| 3 | `ClientAuth` | C→H | certificato operatore, firma, modalità richiesta, permessi richiesti, eventuale `ResumeToken` |
| 4 | `Accept` | H→C | `SessionId`, permessi concessi, capacità del host, `ResumeToken` |
| 5 | `Reject` | H→C | motivo (negato dall'utente, policy, revocato, scaduto, occupato…) |
| 6 | `WaitingApproval` | H→C | in attesa dell'utente locale, timeout |
| 7 | `Capabilities` | ↔ | maschera di funzioni (schermo, input, multi-monitor, cursore, file, appunti), codec KSCR disponibili, FPS massimo |
| 8 | `PermissionsChanged` | H→C | nuovi permessi (revoca immediata di mouse/tastiera, sola visualizzazione) |
| 9 | `SessionControl` | ↔ | Pause, Resume, StartScreen, StopScreen, EnableInput, DisableInput |
| 10 | `MonitorSelect` | C→H | monitor da trasmettere (0 = tutti) |
| 11 | `QualityRequest` | C→H | profilo (auto / velocità / qualità), FPS massimo, codec preferito |
| 12 | `KeyFrameRequest` | C→H | dopo `OnSyncLost` del ricevitore → `ForceFullFrame` |
| 13 | `ScreenAck` | C→H | ultimo FrameID completato, byte ricevuti (controllo di flusso, §9.2) |
| 14 | `CursorUpdate` | H→C | posizione nel desktop virtuale, visibilità, ID forma; forma BGRA32 solo se nuova |
| 15 | `Heartbeat` | ↔ | timestamp di invio e ultimo timestamp ricevuto (RTT applicativo) |
| 16 | `Disconnect` | ↔ | motivo di chiusura |
| 17 | `Error` | ↔ | codice, dettaglio |
| 18 | `Stats` | ↔ (canale 5) | statistiche riassuntive per la UI dell'altra parte |
| 32–47 | riservati al trasferimento file (§13) | | |

### 6.4 Versioni e negoziazione

* `KR_PROTOCOL_MAJOR = 1`, `KR_PROTOCOL_MINOR = 0`. Major diverso → `Reject(IncompatibleVersion)`.
* `ClientHello` porta l'intervallo di versioni; il host sceglie la più alta
  comune. Le funzioni opzionali passano da `Capabilities`: un client nuovo con
  un host vecchio usa solo le funzioni comuni.
* I messaggi sconosciuti sul canale 0 vengono ignorati (non chiudono la sessione);
  i campi in coda sconosciuti vengono saltati.
* Le versioni delle librerie (KSCR 1.x, KINP 1.x) sono negoziate dai rispettivi formati.

### 6.5 Instradamento

`KRSecureChannel` riceve `OnData(Channel, Kind, Data)` dalla sessione di rete,
verifica e decifra il record, poi consegna a una coda per canale:
canale 0 → macchina a stati della sessione; 3 → `KRInputStream`; 4 → `KRScreenStream`;
5 → `KRStats`. Nessuna elaborazione pesante avviene nel thread di lettura della rete.

## 7. Sicurezza

### 7.1 Librerie

Copie in `thirdparty/` delle versioni già usate dal committente
(CryptoLib4Pascal 3.1, HashLib4Pascal 4.1, SimpleBaseLib4Pascal 2.5, licenza MIT),
referenziate dai package Lazarus. Nessuna modifica ai loro sorgenti.

Primitive disponibili e usate: **X25519** (RFC 7748), **Ed25519** (RFC 8032),
**HKDF-SHA256** (RFC 5869), **HMAC-SHA256** (RFC 2104/4231), **AES-256** in
modalità **CTR** (`TSicBlockCipher`, NIST SP 800-38A), **Argon2id** (RFC 9106),
SHA-256, `TSecureRandom`.

La versione locale di CryptoLib4Pascal **non offre cifrari AEAD** (né GCM né
ChaCha20-Poly1305). Si adotta quindi la costruzione standard
**Encrypt-then-MAC** (AES-256-CTR + HMAC-SHA256 con chiavi indipendenti), la
stessa usata da IPsec ESP e dal modo `etm` di SSH. La suite è identificata da
un numero negoziato: se una versione futura della libreria offrirà AES-GCM o
ChaCha20-Poly1305, si aggiungerà una suite nuova senza cambiare il resto.

Suite 1: `X25519 / Ed25519 / HKDF-SHA256 / AES-256-CTR / HMAC-SHA256`.

Prima dell'uso la Fase 6 verifica le primitive con i vettori di test delle RFC
(test automatici): non si fa affidamento su librerie non verificate.

### 7.2 Identità

* **CA aziendale**: coppia Ed25519 generata da KorgRemoteAdmin; la chiave privata
  resta sulla postazione amministrativa (cifrata, §7.6). La chiave pubblica viene
  installata su ogni host e client e sul rendezvous.
* **Dispositivo**: coppia Ed25519 generata all'installazione. `DeviceId` =
  derivato da SHA-256 della chiave pubblica (formato leggibile, es. `KR-123-456-789`),
  quindi stabile e non usurpabile senza la chiave privata.
* **Operatore**: coppia Ed25519 personale, protetta da password (Argon2id).
* Ruoli Administrator / Operator / Viewer e permessi sono **nel certificato**
  emesso dalla CA, non dichiarati dal client.

### 7.3 Certificati e revoca

Formato binario proprio, documentato (non X.509, per non introdurre un parser
ASN.1 completo nella superficie d'attacco):

```
Certificato = { Version, Serial (u64), Kind (Device|Operator|Server),
                SubjectId, DisplayName, PublicKey Ed25519 (32 B),
                Role, Permissions, NotBefore, NotAfter (UTC),
                Extensions (TLV, opzionali) }  +  firma Ed25519 della CA
Revoca      = { Version, Sequence (u64, crescente), IssuedAt, NextUpdate,
                Serial revocati[] }  +  firma Ed25519 della CA
```

Le policy di accesso non presidiato (quali operatori/gruppi su quali dispositivi,
fasce orarie, necessità di approvazione) sono un documento firmato dalla CA
distribuito allo stesso modo. Host e client accettano una lista/policy solo se
firmata e con `Sequence` maggiore di quella posseduta. Scadenza delle
autorizzazioni = `NotAfter` del certificato e scadenza delle voci di policy.

### 7.4 Handshake (schema SIGMA-I, come TLS 1.3 / IKEv2)

```
C → H  ClientHello  { versioni, suite, eC = X25519 effimera, nC }
H → C  HostHello    { versione, suite, eH, nH }
       chiavi di handshake = HKDF(X25519(eC,eH), salt = SHA-256(transcript))
H → C  [cifrato] { CertDevice, SigH = Ed25519(transcript) }
C → H  [cifrato] { CertOperator, SigC = Ed25519(transcript), modalità, permessi richiesti }
       chiavi di sessione = HKDF(segreto, transcript completo) – 4 chiavi:
       enc C→H, mac C→H, enc H→C, mac H→C
H      verifica: catena CA, validità temporale, revoca, DeviceId del certificato =
       ID raggiunto, ruolo e policy → Accept / WaitingApproval / Reject
```

* Proprietà: autenticazione reciproca, segretezza in avanti (chiavi effimere),
  protezione contro il replay dell'handshake (nonce e chiavi effimere nuove a ogni
  connessione), identità protette dalla cifratura.
* Il client verifica che il certificato del host corrisponda all'ID digitato:
  un rendezvous compromesso non può dirottare la connessione.
* Timeout di handshake configurabile; qualsiasi errore → chiusura senza dettagli
  utili a un attaccante, evento di audit sul host.

### 7.5 Record layer

```
record = u64 Seq | ciphertext | tag (HMAC-SHA256, 32 B)
IV CTR = Canale (u16) | Seq (u64) | contatore di blocco (u48 = 0)
tag    = HMAC(macKey_dir, Canale | Seq | len | ciphertext)
```

* Contatore `Seq` separato per direzione e canale; mai riutilizzato con la stessa chiave.
* Verifica del tag a tempo costante **prima** di decifrare (Encrypt-then-MAC).
* Anti-replay: sui canali reliable `Seq` deve essere esattamente il successivo;
  sul canale unreliable finestra scorrevole di 64 posizioni (come IPsec/DTLS).
* Un record non valido chiude la sessione (canali reliable) o viene scartato (canale 5).
* Nuovo handshake (nuove chiavi) a ogni connessione e riconnessione; rinnovo
  delle chiavi dopo 2³² record o 24 ore.
* Overhead per record: 40 byte + 4 byte di intestazione KRMP.

Il relay vede soltanto frame di rete con payload cifrati: canale, dimensione e
temporizzazione dei messaggi restano osservabili (metadati), non il contenuto.

### 7.6 Archiviazione delle chiavi

* Chiave privata cifrata con AES-256-CTR + HMAC-SHA256, chiave derivata da
  Argon2id (password dell'operatore) o da un segreto di macchina.
* Windows: segreto di macchina protetto con DPAPI (`CryptProtectData`,
  ambito macchina per il servizio). Linux: file `0600` di proprietà dell'utente
  di servizio in `/var/lib/korgremote`. macOS: Keychain (fase successiva).
* Le chiavi in memoria vengono azzerate dopo l'uso; nessuna chiave nei log.

### 7.7 Autorizzazione sul host

Permessi effettivi = intersezione di: permessi del certificato ∩ permessi
richiesti ∩ policy del dispositivo ∩ scelta dell'utente locale (in modalità
presidiata). Traduzione verso KorgInput: `TKISecurityPolicy`
(`SetViewOnly`, `SetMouseOnly`, `SetFullControl`, permessi per categoria).
`OpenSession` del receiver avviene **solo** dopo `Accept`. La revoca (utente,
amministratore, scadenza del certificato durante la sessione) applica subito la
nuova policy, chiama `ReleaseAll` e invia `PermissionsChanged`.

## 8. Gestione delle sessioni

### 8.1 Stati e transizioni

```
Disconnected → Connecting → Authenticating → WaitingForApproval → Connected → Active ⇄ Paused
     ^              |              |                 |                |          |
     |              +--------------+-----------------+----------------+----------+--→ Error
     |                                                                |          |
     +------------------- Closed ← Closing ←--------------------------+----------+
                                                   Reconnecting ←------ (perdita rete da Connected/Active/Paused)
                                                   Reconnecting → Authenticating | Closed
```

* `Connecting`: ricerca sul rendezvous e negoziazione UDP/TCP/relay.
* `Authenticating`: handshake §7.4.
* `WaitingForApproval`: solo in modalità presidiata.
* `Connected`: autorizzata, flussi non ancora attivi; `Active`: schermo e/o
  input attivi; `Paused`: input sospeso (dall'operatore o dall'utente locale).
* Transizioni definite in una funzione pura `KRIsValidTransition`, testata come
  `KorgIsValidStateTransition` nella libreria di rete; ogni transizione è registrata.

### 8.2 Oggetto sessione

`SessionId`, `DeviceId`, `OperatorId`, apertura/chiusura (UTC), stato,
modalità, metodo di connessione (UDP/TCP/relay), permessi concessi, qualità,
statistiche. Ogni sessione possiede: canale sicuro, code per canale, thread
propri, istanze proprie di `TKorgScreenManager`/`TKorgInputReceiver` (host) o
`TKorgScreenReceiver`/`TKorgInputSender` (client). Nessuno stato condiviso fra
sessioni salvo il `TKorgClient` (registrazione) e il log di audit (thread-safe).

### 8.3 Sessioni multiple

* Client: N sessioni contemporanee (una per scheda).
* Host: più osservatori ammessi; **al massimo una sessione con controllo**
  (configurabile), le altre in sola visualizzazione, per evitare input concorrenti.

## 9. Flusso grafico

### 9.1 Host

`TKorgScreenManager` (backend migliore, `kbpCoalesce`) → `GetNextUpdate` →
record cifrato → `SendReliable(canale 4)`. Impostazioni derivate dalla sessione
di rete: `MaxMessageSize` = `KorgMaxDataPayload(metodo)` − 44 byte
(≈ 60 KiB su UDP, fino a 4 MiB su TCP/relay; sotto i 4096 byte del minimo della
libreria non si scende mai). Su nuova sessione o riconnessione:
`ResendConfiguration` (configurazione + key frame).

### 9.2 Controllo di flusso

La rete non ha controllo di congestione: il Manager limita i dati in volo.
`KRScreenStream` estrae un nuovo pacchetto solo se
`byte inviati − byte confermati < Finestra` e `frame non confermati < 2`.
Il client invia `ScreenAck` a ogni `OnFrameCompleted`. Con `kbpCoalesce` le
modifiche si accumulano nella sorgente mentre si attende: nessuna perdita, latenza
limitata. La finestra iniziale (512 KiB) si adatta a RTT e throughput misurati.

### 9.3 Client e adattamento qualità

Dati canale 4 → coda → thread di decodifica → `TKorgScreenReceiver.ApplyUpdate`.
`OnSyncLost` → `KeyFrameRequest`. La UI legge l'immagine con un timer
(`Lock`/`SurfaceUnlocked` per evitare copie). Adattamento automatico in base a
RTT, throughput e coda: FPS (60 → 30 → 15 → 5), codec (Zstd/Zlib senza perdita;
JPEG con qualità variabile per regioni fotografiche via `TKSCodecPolicy`),
dimensione tile. Il profilo scelto dall'operatore limita l'adattamento.

### 9.4 Cursore

(Realizzato in fase 5 per X11 con `XFixesGetCursorImage`; Windows da fare.)
La cattura X11 non include il cursore. `KRCursor` sul host legge posizione e
forma (X11: estensione XFixes caricata dinamicamente; Windows: `GetCursorInfo`/
`GetIconInfo`), invia `CursorUpdate` sul canale 0 solo quando cambia; il client
disegna il cursore sopra l'immagine. Se la piattaforma non lo consente, il
client mostra il proprio cursore locale (dichiarato nella UI).

### 9.5 Multi-monitor

Monitor e `ConfigID` arrivano da KSCR (`OnMonitorConfigChanged`) e da KINP
(MonitorConfig): gli ID sono identici per progetto delle librerie. Il client
seleziona un monitor (`MonitorSelect` → `SetMonitor`) o l'intero desktop; la
vista (`TKISurfaceView`) usa la stessa geometria per immagine e click.

## 10. Flusso input

* Client: `TKorgInputLCLAdapter` → `TKorgInputSender` (`OnPacket` accoda
  soltanto) → record cifrato → `SendReliable(canale 3)`. Timer 5–10 ms per `Tick`.
  Mouse e tastiera abilitabili separatamente (`Enabled` + filtro nel Manager in
  base ai permessi concessi, che il host comunque impone).
* Host: canale 3 → coda → **thread di input della sessione** →
  `TKorgInputReceiver.ProcessMessage`; `Tick` ogni 100 ms (watchdog tasti bloccati).
  Le risposte del receiver (`OnPacket`: MonitorConfig, Pause/Resume) tornano sul canale 3.
* **RELEASE_ALL_INPUTS**: sul host `Receiver.ReleaseAll`/`CloseSession` locale,
  sempre eseguibile anche senza rete; sul client `Sender.ReleaseAll` + invio se
  la rete è viva. Eseguito su: disconnessione, errore di record, revoca o
  riduzione dei permessi, pausa, chiusura sessione, uscita dell'applicazione.
* La sequenza anti-replay di KorgInput è soddisfatta perché il canale 3 è
  ordinato; dopo una riconnessione si usa un nuovo SessionID di KorgInput
  (`NewSession` / `OpenSession`), così nessuno stato precedente resta attivo.

## 11. Disconnessione e riconnessione

Su `OnDisconnected` della sessione di rete, errore di record o fallimento reliable (N3):

1. Client: `Sender.Enabled := False` e stato locale azzerato; nessun input
   accodato verrà inviato in seguito.
2. Host: `Receiver.ReleaseAll` + `CloseSession` immediati (locali); cattura in pausa.
3. Stato input invalidato su entrambi i lati.
4. Sessione in `Reconnecting` per un intervallo configurabile (predefinito 60 s);
   permessi conservati solo come riferimento, non attivi.
5. Il client ripete ricerca, negoziazione e **handshake completo** (nuove chiavi),
   presentando il `ResumeToken` (32 byte casuali, legato a sessione, operatore e dispositivo).
6. Il host valuta di nuovo certificato, revoca e policy; in modalità presidiata
   salta l'approvazione solo se token valido, stesso operatore e intervallo non scaduto.
7. `ResendConfiguration` + key frame; nuovo SessionID di KorgInput; controllo
   riattivato solo dopo `Accept`.

Cambio di rete del client o del host = stesso percorso (nuova negoziazione:
UDP, TCP o relay). La libreria di rete non riprende le sessioni, quindi la ripresa è applicativa.

## 12. Log e audit

* `KRAudit`: righe JSON (una per evento) in file locale con rotazione e
  conservazione configurabili; esportazione JSON/CSV; invio facoltativo al
  rendezvous (firmato dal dispositivo) per la consultazione in KorgRemoteAdmin.
* Eventi: connessione, disconnessione (motivo), autenticazione riuscita/fallita,
  approvazione, rifiuto, modifica permessi, attivazione/disattivazione controllo,
  pausa, interruzione, errori di rete e di sicurezza, cambi di configurazione, revoche applicate.
* Mai registrati: password, chiavi, contenuti digitati, testo inviato, contenuto
  dello schermo. Per l'input solo contatori.
* Log diagnostici (`OnLog` delle librerie) separati dall'audit e disattivabili.

## 13. Trasferimento file (0.13.0)

Non si usa `SendFile` della libreria di rete: i file passerebbero in chiaro e il
relay li leggerebbe. Le copie sono messaggi applicativi cifrati dal record
layer, sul canale 6 (priorità Bulk, sotto input e video). Protocollo:
[`PROTOCOL.md`](PROTOCOL.md) §6.

* `KRFileProtocol` (common): messaggi 32–43.
* `KRFileStore` (Manager): elenchi delle cartelle, lettura a blocchi, scrittura
  in `<nome>.<chiave>.krpart`, rinominato solo dopo la verifica SHA-256. I nomi
  ricevuti sono controllati componente per componente: non si può uscire dalla
  cartella scelta.
* `KRFileTransfer` (Manager): `TKRFileServer` (assistito, risponde soltanto) e
  `TKRFileClient` (operatore: coda, una copia alla volta, ripresa dopo una
  caduta di rete). La finestra di byte non confermati si adatta al ritardo
  misurato, per non rallentare schermo e input sulle linee lente.
* `uFiles` (KorgRemote): finestra a due riquadri e coda.

Per copiare servono tutti: permesso nel certificato e nella policy, casella
**File** dell'approvazione (sessioni presidiate), `[Host] AllowFileTransfer` del
computer.

## 13b. Combinazioni di tasti (0.13.0)

Il controllante chiede una combinazione per numero, non tasti liberi. Il
controllato accetta solo quelle abilitate dal server (`kr.settings`, riga
`Shortcuts=`) e con il permesso della tastiera, poi usa
`TKorgInputReceiver.InjectShortcut`. Ctrl+Alt+Canc su Windows passa da
`KRSecureAttention` al servizio `KorgRemoteSAS` (evento
`Global\KorgRemoteSAS`, `SendSAS`).

## 13c. Lingue (0.13.0)

`KRLang` (common): `_('testo italiano')` restituisce il testo nella lingua
scelta; tabella in `KRLangData.inc` (italiano, inglese, francese, spagnolo,
cinese semplificato). `KRUILang` sceglie la lingua (`--lang=`, `KR_LANG`,
scelta salvata, sistema, inglese) e allarga i comandi con testi più lunghi.
`TestKRLang` fallisce se un testo dei sorgenti non è tradotto o se una
traduzione cambia i segnaposto. I messaggi fra computer e i registri non sono
tradotti da chi li invia ma da chi li mostra; audit e log restano in inglese.

## 14. Thread

| Thread | Proprietario | Compito |
|---|---|---|
| lettura rete, sender, heartbeat | KorgNetworkLibrary | trasporto; i callback solo verificano e accodano |
| controllo sessione | `KRSession` | macchina a stati, handshake, timeout, riconnessione |
| pompa video (host) | `KRScreenStream` | `GetNextUpdate` → cifratura → invio con finestra |
| cattura/elaborazione/worker | KorgScreenLibrary | invariati |
| decodifica video (client) | `KRScreenStream` | `ApplyUpdate` |
| input (host) | `KRInputStream` | `ProcessMessage`, `Tick` |
| tick input (client) | `KRInputStream` | `Tick` del sender, StateSync |
| UI | applicazioni | solo visualizzazione, eventi via `TThread.Queue` |

Regole: nessun lock tenuto durante chiamate di rete o di iniezione; code
limitate per canale (backpressure, nessuna crescita illimitata); chiusura
ordinata: stato → `Closing` → stop flussi → RELEASE_ALL → `Disconnect` →
attesa thread → liberazione. I test girano con heaptrc (0 leak), come quelli delle librerie.

## 15. Gestione degli errori

* Eccezioni delle librerie catturate ai confini dei thread del Manager e
  convertite in codici `TKRError` + evento di audit; nessun thread termina per
  un'eccezione non gestita.
* Errori di sicurezza → chiusura sessione; errori di decodifica video →
  `KeyFrameRequest`; errori di input → evento rifiutato (la libreria non solleva eccezioni).
* Ogni chiusura porta un motivo (`TKRCloseReason`) mostrato all'utente e registrato.

## 16. Piattaforme (stato dichiarato onestamente)

| Piattaforma | Schermo | Input | Host residente | Note |
|---|---|---|---|---|
| Linux X11 | sì (testato) | sì (testato) | processo utente con autostart XDG / systemd --user | primo obiettivo |
| Linux Wayland | **no** | **no** | – | richiede portal ScreenCast/RemoteDesktop (fase futura, backend push/external) |
| Windows 10/11 | GDI (mai eseguito) | SendInput (mai eseguito) | processo utente all'accesso | da validare su macchine reali; desktop sicuro/UAC/schermata di blocco non raggiungibili senza architettura servizio + agente di sessione |
| macOS | **no** | non compilato per Darwin | – | permessi Screen Recording / Accessibility; fase futura |
| Android | **no** (MediaProjection in Java/Kotlin) | solo controllante | – | controllato solo con AccessibilityService: limitato |

Prima versione: **Linux X11** completo; Windows dopo la validazione su hardware
reale. L'accesso non presidiato alla schermata di accesso di Windows richiede la
separazione servizio (sessione 0: rete, sicurezza, policy) / agente nella
sessione utente (cattura, iniezione) con IPC locale: il Manager isola il lato
host dietro un'interfaccia (`IKRHostMedia`) per poterla spostare in un processo
separato senza cambiare il resto.

## 17. Strategia di test

1. Unit test Common: codec dei messaggi (golden bytes, troncamenti, fuzzing).
2. Unit test Security: vettori RFC (X25519 7748, Ed25519 8032, HKDF 5869,
   HMAC 4231, AES-CTR SP 800-38A, Argon2 9106); handshake completo in memoria;
   manomissione, replay, riordino, certificati scaduti/revocati/firmati da altra CA.
3. Macchina a stati: tutte le transizioni valide e non valide.
4. Regressioni rete per N1–N6 (aggiunte ai test esistenti).
5. Integrazione in-process senza display: rendezvous + relay + host + client con
   backend screen `image`/`push` e backend input `recording`; verifica pixel per
   pixel della ricostruzione e degli eventi applicati, in UDP, TCP e relay.
6. Fault injection: perdita, disconnessione improvvisa, riconnessione, revoca a
   metà sessione, RELEASE_ALL verificato sul backend `recording`.
7. Carico: più sessioni simultanee, client con 4 schede, host con 3 osservatori.
8. Compatibilità di versione: client 1.x ↔ host 1.y con funzioni diverse.
9. End-to-end manuale su due computer reali (guida in `docs/`), poi LAN e Internet/NAT.

## 18. Piano delle fasi successive

| Fase | Contenuto | Criterio di completamento |
|---|---|---|
| 3 | KorgRemoteCommon + copia `thirdparty/` + correzioni N1–N6 alla rete (con backup) | test Common verdi; 36+ unit test rete e loopback nelle 3 modalità verdi |
| 4 | Manager: sessioni, canale (inizialmente senza cifratura dietro interfaccia), schermo, input | integrazione in-process (§17.5) verde |
| 5 | Client e Host LCL | prova manuale su un PC e su due PC Linux |
| 6 | Security completa e attivata | test §17.2 verdi; nessun flusso in chiaro |
| 7 | Rendezvous/Relay applicativi, Admin | registrazione firmata, revoca end-to-end |
| 8 | Test completi §17 | tutti verdi |
| 9 | Installer (Debian `.deb` + unità systemd, Windows dopo validazione) e documentazione | installazione pulita verificata |
