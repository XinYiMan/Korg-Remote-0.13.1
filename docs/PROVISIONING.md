# Korg Remote – configurazione automatica dei computer

Stato al 2026-11-27 (versione 0.10.0).

Obiettivo: chi installa Korg Remote su un computer deve rispondere a **una sola
domanda**, «qual è il server dell'azienda?». Tutto il resto (indirizzi, porte,
chiave della CA, certificato del computer, abilitazione a dare assistenza)
arriva dal server.

## 1. Le parti

| Parte | Dove | Cosa fa |
|---|---|---|
| **KorgRemote** | ogni computer | un solo programma per **ricevere** assistenza (scheda «Ricevi assistenza», residente nell'area di notifica) e per **darla** (scheda «Dai assistenza») |
| **KorgRemoteServerConfig** | server | configuratore grafico: cartella del server, porte, CA aziendale, richieste dei computer, certificati, avvio dei servizi |
| **servizio di provisioning** | dentro KorgRemoteRendezvous | ricerca in rete (UDP 5904) e configurazione/certificati via HTTP (TCP 5903) |

## 2. Cartella dei dati del computer

Configurazioni (`host.ini`, `client.ini`), chiavi, certificati e audit stanno
nella **cartella dei dati**, scelta in quest'ordine:

1. opzione `--datadir=<cartella>`;
2. variabile d'ambiente `KR_DATA_DIR`;
3. `DataDir` nella sezione `[KorgRemote]` del file **`config.ini` nella stessa
   cartella dell'eseguibile** (percorso relativo = relativo al programma;
   `%VARIABILI%` espanse);
4. predefinita: **`C:\korgremote\`** su Windows, `~/.config/korgremote/` su Linux.

`config.ini` (facoltativo, esempio in `packaging/debian/files/config.ini.example`):

```ini
[KorgRemote]
DataDir=C:\korgremote
; server proposti al primo avvio, oltre a quelli trovati in rete
Servers=server.azienda.local:5903
; la configurazione viene accettata solo da un server con questa CA
CaFingerprint=1A2B-3C4D-5E6F-7A8B-9C0D
```

Il configuratore del server lo genera già compilato: scheda **Servizi →
Esporta config.ini per i computer**.

Nota Windows: `C:\korgremote` è condivisa da tutti gli utenti del computer (una
sola chiave del dispositivo, un solo «Ricevi assistenza» alla volta: il blocco
di istanza singola è globale). Gli utenti che non l'hanno creata possono non
avere i permessi di scrittura: in quel caso l'installazione deve creare la
cartella con i permessi giusti, oppure usare `DataDir=%LOCALAPPDATA%\korgremote`.

## 3. Primo avvio di un computer

1. KorgRemote non trova un server configurato e apre la finestra
   **«Korg Remote – configurazione»**: elenco dei server trovati nella rete
   (broadcast UDP sulla porta 5904, più gli indirizzi di `config.ini`), con
   nome, indirizzo e impronta della CA; in alternativa si scrive l'indirizzo.
2. **Configura**: KorgRemote scarica `GET /kr/v1/config` e scrive
   `host.ini`, `client.ini` e `ca.pub` nella cartella dei dati (sezioni
   `[Server]`, `[Host]`, `[Security]`, `[Provisioning]`; gli altri valori
   restano). Se `config.ini` contiene `CaFingerprint`, una CA diversa viene
   rifiutata e non viene scritto nulla.
3. La scheda «Ricevi assistenza» crea la chiave del computer (se manca) e
   chiede il certificato (`POST /kr/v1/enroll`). Con l'approvazione
   automatica arriva subito; altrimenti la richiesta compare nel configuratore
   e KorgRemote riprova ogni 30 s. Ricevuto il certificato, il servizio si
   riavvia da solo e il computer si registra con il suo ID certificato
   `KR-ddd-ddd-ddd`.
4. Il certificato viene rinnovato da solo nell'ultimo terzo della validità
   (al massimo 30 giorni prima), e sostituito se viene revocato.

Senza interfaccia (script di installazione, test): `KorgRemote --server=<indirizzo[:porta]>`
oppure `--server=auto` (primo server trovato in rete). La finestra di
configurazione si riapre da **Configurazione → Cambia server aziendale** o dal
menu dell'icona.

## 4. Abilitazione a dare assistenza

Nella scheda «Dai assistenza», chi non ha un certificato di operatore vede
**«Richiedi l'abilitazione a dare assistenza»**: nome, identificativo (login) e
una password scelta dalla persona. La chiave dell'operatore viene creata sul
computer (`operatore.key`, protetta dalla password con Argon2id) e **la
password non lascia mai il computer**. La richiesta firmata va al server;
l'amministratore la approva nel configuratore scegliendo ID e ruolo; KorgRemote
controlla ogni 20 s (senza chiedere di nuovo la password: usa la richiesta
salvata in `operatore.req`, che contiene solo dati pubblici) e salva
`operatore.krc`. Il servizio operatore parte solo quando serve (prima
connessione) e chiede allora la password.

## 5. Server

### 5.1 Configuratore (KorgRemoteServerConfig)

Cartella del server predefinita: `C:\korgremote\server` (Windows),
`~/korgremote-server` (Linux). Contenuto:

```
rendezvous.ini, relay.ini   configurazione dei due servizi
ca\                         CA aziendale (ca.key cifrata con la password)
ca.pub                      chiave pubblica della CA
ca.password                 solo con il rilascio automatico
enroll\                     richieste: pending\, issued\, rejected\
publish\                    revocation.krl / policy.krp (annunciati dal rendezvous)
status\                     online.json, relay.json, audit, log dei servizi
```

Schede:

* **Server**: nome mostrato ai computer, indirizzo del server per i computer
  (automatico = l'indirizzo con cui il computer ha raggiunto il server, oppure
  un IP/nome DNS), porte del rendezvous, indirizzo e porta del relay, porta
  HTTP e porta UDP di ricerca, tipo di collegamento, impostazioni iniziali dei
  computer (assistenza presidiata / non presidiata), limiti e audit.
* **Autorità (CA)**: crea la CA, mostra l'**impronta** da comunicare agli
  utenti; rilascio dei certificati ai computer (automatico / con approvazione
  / disattivato) e agli operatori (predefinito: con approvazione), ruolo degli
  operatori approvati automaticamente, validità, «Conserva la password della
  CA sul server» (necessario per il rilascio automatico).
* **Richieste**: richieste in attesa (tipo, nome, ID, computer, utente,
  indirizzo, data); **Approva** (ID, nome, ruolo, validità) o **Rifiuta** (con
  motivo, visibile al richiedente). Aggiornamento automatico ogni 5 s.
* **Certificati**: certificati emessi; **Revoca** crea e pubblica subito la
  lista di revoca: le sessioni del certificato revocato si chiudono.
* **Servizi**: avvia / ferma rendezvous e relay (con il loro registro, salvato
  anche in `status\`), **Verifica la configurazione automatica** (prova HTTP e
  ricerca in rete), **Esporta config.ini per i computer**.

Senza finestra (installazioni da script, test automatici):

```sh
KR_CA_PASSWORD=... KorgRemoteServerConfig --dir=<cartella> --init \
  --server-name="Sede di Torino" --public-host=192.168.1.10 \
  [--relay-host= --rdv-tcp= --rdv-udp= --relay-port= --prov-port= --disc-port=]
  [--devices=auto|manual|off] [--operators=auto|manual|off] [--unattended=0|1] [--autostart=0|1] [--store-password]
  [--screen-scale=10..100] [--shortcuts=ctrl-alt-del,alt-tab,...]   # vuoto = nessuna
KorgRemoteServerConfig --dir=<cartella> --list
KR_CA_PASSWORD=... KorgRemoteServerConfig --dir=<cartella> --approve-all
```

I servizi avviati dal configuratore si fermano quando lo si chiude. In
produzione: su Linux le unità systemd dei pacchetti; su Windows un servizio di
sistema non è ancora fornito (si possono avviare `KorgRemoteRendezvous.exe
--config=...\rendezvous.ini` e `KorgRemoteRelay.exe --config=...\relay.ini`
con l'Utilità di pianificazione all'avvio).

**Firewall** del server: TCP 5900, 5902, 5903; UDP 5901, 5904.

### 5.2 rendezvous.ini

```ini
[Screen]
ScalePercent=100       ; 0.12.0: risoluzione dello schermo trasmesso (10..100 %)

[Computers]
Autostart=0            ; 0.13.1: 1 = avvio a ogni accesso su tutti i computer

[Keyboard]
;Shortcuts=ctrl-alt-del,ctrl-shift-esc   ; 0.13.0: assente = tutte, vuoto = nessuna

[Provisioning]
Enabled=1
ServerName=Sede di Torino
PublicHost=            ; vuoto = l'indirizzo usato dal computer
Port=5903              ; HTTP
DiscoveryPort=5904     ; UDP, 0 = nessuna ricerca in rete
Transport=auto         ; auto | tcp | relay
HostAllowAttended=1
HostAllowUnattended=0

[Enrollment]
Directory=...\enroll
Devices=auto           ; auto | manual | off
Operators=manual
CaDirectory=...\ca     ; per il rilascio automatico
CaPasswordFile=...\ca.password
DeviceDays=365
OperatorDays=365
OperatorRole=1         ; 0 visualizzatore, 1 operatore, 2 amministratore
MaxRequestsPerMinute=20
```

### 5.3 Risoluzione dello schermo trasmesso (0.12.0)

Nella scheda **Server** del configuratore, **Risoluzione dello schermo
trasmesso (%)** (`[Screen] ScalePercent` di `rendezvous.ini`): 100 = piena
risoluzione (predefinito, la migliore leggibilità); valori più bassi riducono
i dati da trasmettere su reti lente. Il rendezvous la annuncia a tutti i
computer collegati (annuncio `kr.settings`, riga `ScreenScalePercent=N`) e la
rilegge quando `rendezvous.ini` cambia: entro pochi secondi vale anche per le
sessioni già aperte, senza riavviare i servizi. Il computer assistito riduce
l'immagine prima di trasmetterla (media per area, i testi restano leggibili) e
comunica la percentuale al tecnico, il cui programma riporta clic e cursore
alle coordinate reali. Un programma del tecnico precedente alla 0.12.0 riceve
sempre lo schermo intero. L'annuncio non è firmato dalla CA: per questo porta
solo impostazioni che non toccano la sicurezza.

### 5.4 Combinazioni di tasti (0.13.0)

Nella scheda **Server**, **Combinazioni di tasti che gli operatori possono
inviare**: solo quelle spuntate compaiono nel menu **Tasti** e sono accettate
dai computer assistiti. Come la risoluzione, il cambio vale entro pochi secondi
anche per le sessioni aperte. Nomi per `[Keyboard] Shortcuts=`: `ctrl-alt-del`,
`ctrl-shift-esc`, `ctrl-esc`, `alt-tab`, `alt-f4`, `alt-f2`, `win`, `win-d`,
`win-e`, `win-r`, `win-l`, `win-tab`, `print-screen`, `alt-print-screen`.

L'elenco riguarda solo il menu: chi ha il permesso della tastiera può comunque
digitare le combinazioni che il proprio sistema non trattiene. Per impedirlo
davvero si toglie il permesso della tastiera.

### 5.5 Avvio all'accesso dell'utente (0.13.1)

Nella scheda **Server**, **Avvia sempre Korg Remote all'accesso dell'utente**
(`[Computers] Autostart` di `rendezvous.ini`). Viaggia in `kr.settings` (riga
`Autostart=1`) e vale entro pochi secondi anche per i computer già collegati:

* Korg Remote attiva l'avvio per l'utente collegato (Windows: chiave
  `HKCU\...\Run`; Linux: `~/.config/autostart`) e blocca la casella nella
  scheda Configurazione, con la scritta «(deciso dal server aziendale)»;
* togliendo la spunta sul server, la casella torna libera ma l'avvio già
  attivato **resta**: decide di nuovo l'utente.

Limiti: Korg Remote deve essere già installato e avviato almeno una volta da
ogni utente; parte all'accesso, non alla schermata di login.

Per coprire subito **tutti gli utenti di un PC Windows**, da amministratore (o
con i Criteri di gruppo), con il programma in `C:\Program Files\KorgRemote`:

```bat
reg add "HKLM\Software\Microsoft\Windows\CurrentVersion\Run" /v korgremote /t REG_SZ /d "\"C:\Program Files\KorgRemote\KorgRemote.exe\" --minimized" /f
```

Dalla 0.13.1 la scheda Configurazione riconosce questa chiave («deciso
dall'amministratore del computer»).

## 6. Protocollo

* Ricerca: richiesta UDP `KR-DISCOVER 1`; risposta `KR-SERVER 1` e righe
  `Name=`, `Host=`, `Port=`, `Fingerprint=`.
* `GET /kr/v1/config`: testo INI (`[KorgRemote]` Format=1, ServerName,
  Fingerprint; `[Server]`; `[Host]`; `[Security]` CaPublicKey in esadecimale;
  `[Enrollment]` Devices/Operators).
* `POST /kr/v1/enroll`: richiesta firmata (formato in
  `security/KorgRemoteSecurity/src/KRProvisioning.pas`): `Kind`, `PublicKey`,
  `Name`, `RequestedId`, `Computer`, `User`, `Time`, `Signature` =
  Ed25519 della chiave da certificare su `"KR-ENROLL-V1" || campi`. Risposta:
  `Status=issued|pending|rejected|disabled|invalid`, `Certificate=` (hex),
  `Message=`. Chiedere di nuovo con la stessa chiave è il modo di controllare lo
  stato; una richiesta più vecchia di un giorno può solo leggere lo stato, non
  crearne una nuova.
* `GET /kr/v1/revocation.krl`: ultima lista di revoca.

## 7. Sicurezza

* La configurazione è pubblica (nessun segreto); viaggia in HTTP. Un attaccante
  nella stessa rete al primo avvio potrebbe presentare una CA falsa (fiducia al
  primo uso). Difese: l'**impronta della CA** mostrata dal configuratore e
  dalla finestra di configurazione del computer; `CaFingerprint` in
  `config.ini` la rende obbligatoria.
* Ogni richiesta di certificato è firmata con la chiave da certificare (prova
  di possesso); il certificato ricevuto viene salvato solo se è della CA
  configurata e della propria chiave.
* Il rilascio automatico richiede la CA in linea e la sua password in
  `ca.password`: chi legge quel file può emettere certificati. Per questo il
  predefinito è automatico solo per i **computer** (che con il certificato
  possono solo ricevere assistenza) e con approvazione per gli **operatori**.
* L'ID di un computer è sempre derivato dalla sua chiave (non può rivendicare
  l'ID di un altro); l'ID di un operatore lo decide l'amministratore
  all'approvazione.
* Limite di richieste per indirizzo (`MaxRequestsPerMinute`); la CA è usata da
  un processo alla volta (`ca\.lock`), così servizio e configuratore non
  emettono numeri di serie duplicati.

## 8. Verifiche (2026-11-27, Linux)

| Verifica | Risultato |
|---|---|
| `KorgRemoteSecurity` (+ 8 test del provisioning: firma, testo, approvazione automatica e manuale, rifiuto, rinnovo dopo revoca, impronta, blocco della CA) | 36/36 |
| `tests/provisioning/KRProvisioningTest` (servizio vero su porte locali + funzioni del computer: ricerca, configurazione, impronta, certificato automatico, operatore approvato con l'archivio del configuratore, richieste manomesse o vecchie, revoca, limite di richieste) | 43/43 |
| `tests/e2e/run-e2e.sh` (anche con i programmi estratti dai pacchetti): sezione «automatic configuration» – cartella del server creata dal configuratore, computer nuovo con solo `--server=`, richiesta approvata con `--approve-all`, registrazione con ID certificato, sessione con l'operatore | 32/32 |
| prova grafica in Xephyr: finestra di configurazione con il server trovato in rete, finestra principale con ID certificato dopo ~4 s, scheda «Dai assistenza», configuratore | ok (schermate) |

Non verificato: Windows (codice compilato solo su Linux in questa fase),
interazione manuale con i pulsanti delle finestre (le operazioni sottostanti
sono coperte dai test).
