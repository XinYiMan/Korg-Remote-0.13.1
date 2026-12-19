# Korg Remote – Stato delle fasi

| Fase | Stato | Documenti / risultati |
|---|---|---|
| 1 Analisi | **completata** 2026-11-21 | [`PROJECT_ANALYSIS.md`](PROJECT_ANALYSIS.md) |
| 2 Architettura | **completata** 2026-11-21 | [`ARCHITECTURE.md`](ARCHITECTURE.md), [`PROTOCOL.md`](PROTOCOL.md) |
| 3 Common + correzioni rete | **completata** 2026-11-21 | vedi sotto |
| 4 Manager | **completata** 2026-11-21 | vedi sotto, `remote/KorgRemoteManager/README.md` |
| 5 Client e Host | **completata** 2026-11-21 | vedi sotto, `remote/README.md` |
| 6 Sicurezza | **completata** 2026-11-21 | vedi sotto, [`SECURITY.md`](SECURITY.md) |
| 7 Server | **completata** 2026-11-21 | vedi sotto, `server/README.md` |
| 8 Test end-to-end | **completata su un computer** 2026-11-21 | vedi sotto, `tests/e2e/`; prova tra due computer fisici da eseguire |
| 9 Distribuzione | **completata per Linux** 2026-11-21 | vedi sotto, [`INSTALL.md`](INSTALL.md), [`GUIDA_UTENTE.md`](GUIDA_UTENTE.md); installazione reale con `sudo` da verificare; macOS non realizzato |
| Windows | **compila e supera i test automatici** (0.9, prova dell'utente, 2026-11-26) | [`PROVA_WINDOWS.md`](PROVA_WINDOWS.md) |
| 10 Programma unico + configurazione automatica | **completata su Linux** 2026-11-27 | vedi sotto, [`PROVISIONING.md`](PROVISIONING.md); da compilare e provare su Windows |
| 0.11 Correzione approvazione + password di accesso | **completata su Linux** 2026-11-30 | vedi sotto; da provare su Windows |
| 0.12 invalid record, leggibilità, riduzione dal server, chat | **completata su Linux** 2026-12-09 | vedi sotto; da provare su Windows |
| 0.12.1 uscita dallo schermo intero, logo e icone, documentazione | **completata su Linux** 2026-12-14 | vedi sotto; da provare su Windows |
| 0.13 file nei due sensi, combinazioni di tasti, cinque lingue | **completata su Linux** 2026-12-15 | vedi sotto; parti Windows solo compilate, da provare |

## Manuale in cinque lingue (2026-12-17)

`docs/manuale/korg-remote-<it|en|fr|es|zh>.md` e `.html`: tutto ciò che fa la
0.13.1. Si modificano i testi in `docs/manuale/src/`, poi:

    python3 docs/manuale/make-manual.py

(serve `python3-markdown`). `[[testo italiano]]` prende l'etichetta tradotta da
`KRLangData.inc`; `@@nome` inserisce un blocco di `src/code.txt`. Lo script si
ferma se un testo non esiste nel programma o se una lingua non corrisponde
all'italiano. Le traduzioni non sono state riviste da madrelingua.

## Versione 0.13.1 (2026-12-17) – avvio deciso dal server, errore delle lingue

* **Avvio all'accesso** deciso dal server: casella nel configuratore,
  `[Computers] Autostart`, riga `Autostart=` di `kr.settings`, opzione
  `--autostart=0|1` (PROVISIONING §5.5). Su Windows la scheda Configurazione
  riconosce anche la chiave `HKLM\...\Run`.
* **Corretto**: `KRApplyServerConfig` passava alla traduzione i nomi `Server`
  scritti in `host.ini`/`client.ini`; in francese, spagnolo e cinese il
  computer nuovo non trovava il server. Nuovo test in ognuna delle 5 lingue
  (prima della correzione: 3 falliti).

Test su Linux: common 45, Manager 50, integrazione 104 / 131 (`secure`) in ogni
modalità, KRUIShared 25, provisioning 48, e2e 49: nessun fallimento. Finestre
guardate in Xephyr (configuratore in italiano, computer in francese). Windows:
compilato da Linux senza errori, **mai eseguito**.
Backup precedente: `backup/korg-prima-autostart-server-20261217.tar.gz`.

## Versione 0.13.0 (2026-12-15) – file, combinazioni di tasti, lingue

L'utente ha confermato che la chat funziona e ha chiesto tre funzioni.

**1. File nei due sensi** per chi dà assistenza: trascinamento sulla sessione o
finestra **File** a due riquadri, cartelle intere, coda con avanzamento, scelta
sui nomi esistenti, ripresa dopo una caduta di rete, verifica SHA-256
(ARCHITECTURE §13, PROTOCOL §6). Permesso in certificato, policy, approvazione
e configurazione del computer.

**2. Combinazioni di tasti**: menu **Tasti**, elenco deciso dal server
(PROVISIONING §5.4). Ctrl+Alt+Canc su Windows richiede il servizio
`KorgRemoteSAS`, attivato una volta da un amministratore.

**3. Lingue**: inglese, italiano, francese, spagnolo, cinese semplificato in
tutti i programmi con finestre (ARCHITECTURE §13c). Le traduzioni non sono
state riviste da madrelingua.

Corretti durante le prove: le caselle **Mouse**/**Tastiera** restavano vuote
pur col controllo attivo; su Linux un programma avviato da Korg Remote
ereditava il blocco «già in esecuzione» e impediva il riavvio.

Test su Linux: common 45, sicurezza 36, input 100, rete 51, Manager 50,
KRUIShared 25, integrazione 101 (in chiaro) e 128 (`secure`) in ognuna delle 3
modalità, provisioning 43, e2e 47: nessun fallimento. Finestre guardate in
Xephyr: operatore in italiano, francese, spagnolo e cinese; le altre in
francese; l'inglese non è stato guardato a schermo.
Windows: KorgRemote, Admin, ServerConfig e KorgRemoteSAS compilati da Linux
senza errori, **mai eseguiti**.

Limite noto: se la rete cade nell'istante in cui una copia «Mantieni entrambi»
si conclude, può restare un doppione «(2)».
Pacchetti 0.13.0 in `packaging/out/`. Backup precedente:
`backup/korg-prima-0.13.0-20261215.tar.gz`.

## Versione 0.12.1 (2026-12-14) – schermo intero, logo, documentazione

Richieste dell'utente: (1) dallo schermo intero non si riesce a tornare alla
finestra normale; (2) usare il nuovo logo come schermata di avvio e come icona
degli eseguibili; (3) aggiornare tutta la documentazione.

**1. Schermo intero.** Due cause:
* l'unico modo per uscire era `Ctrl+Alt+Invio`, scritto solo nella scheda
  «Inizio» e valido solo con il fuoco della tastiera nell'immagine;
* difetto vero, riprodotto in Xephyr con metacity: la LCL GTK2 (3.0), quando
  il window manager conferma lo schermo intero, riporta `WindowState` a
  `wsNormal` (la sua callback degli stati non conosce `SIZE_FULLSCREEN`);
  poi `WindowState := wsNormal` non fa nulla e la finestra resta a schermo
  intero. In più il cambio di `BorderStyle` ricreava la finestra (senza
  window manager restava di 1×1 pixel).
Correzioni (`remote/KorgRemote/uMain.pas`, `uClientPanel.pas`): solo
`WindowState` (niente `BorderStyle`); all'uscita lo stato viene risincronizzato
(`wsFullScreen`, poi `wsNormal`/`wsMaximized`, che chiamano
`gtk_window_unfullscreen` sullo stato reale); **barra di uscita** in alto al
centro con **Esci da schermo intero (Ctrl+Alt+Invio)** e **Disconnetti**,
visibile 4 s all'ingresso e ogni volta che il puntatore tocca il bordo
superiore; il fuoco torna al visualizzatore anche dopo la ricreazione della
finestra (Windows). Testo della scheda «Inizio» aggiornato.
Verificato in Xephyr + metacity con una sessione vera: normale → schermo
intero (6 s) → pulsante Esci → normale; stesso giro con `Ctrl+Alt+Invio`;
massimizzata → schermo intero → Esci → di nuovo massimizzata; Disconnetti
dalla barra chiude la sessione e ripristina la finestra.

**2. Logo e icone.** Cartella nuova `branding/`: `logo-originale.png` (il logo
dell'utente), `make-branding.py` (Python 3 + Pillow) che toglie lo sfondo nero
attorno all'emblema e genera `korgremote-trasparente.png`, `png/korgremote-<N>.png`
(16…512), `korgremote.ico` e l'`.ico` accanto a ogni `.lpi` (voci BMP: la LCL
3.0 non legge le voci PNG, errore «Bitmap with unknown compression») e
`remote/KorgRemoteUI/KRUILogo.inc` (PNG 256 px incorporato).
* icona degli eseguibili: `<Icon Value="0"/>` nei `.lpi` di KorgRemote,
  KorgRemoteAdmin, KorgRemoteServerConfig → `MAINICON` nel `.res` →
  `Application.Icon` (finestre, area di notifica) su Windows e Linux;
* nuova unità `KRUILogo`: schermata di avvio (`KRUISplashShow`/`KRUISplashDone`,
  almeno 1,5 s, un clic la chiude; mai con `--minimized`, `--selftest`,
  `--check`, modalità senza finestra del configuratore; `--no-splash`) e logo
  nella scheda **Crediti** (`KRUICredits`);
* pacchetti Debian: icone PNG in `/usr/share/icons/hicolor/<N>x<N>/apps/` e
  `/usr/share/pixmaps/` al posto dell'SVG provvisorio
  (`backup/korgremote-provvisoria-0.12.0.svg`).

**3. Documentazione** aggiornata alla 0.12.1: README, `remote/README.md`,
`server/README.md`, `packaging/README.md`, GUIDA_UTENTE (schermo intero,
logo), INSTALL (versioni dei pacchetti, icone, stato di Windows),
PROVA_WINDOWS (novità 0.12.0/0.12.1, punti 8 e 14), ARCHITECTURE (§4.4 col
programma unico), questo file.

Test: common, Manager (unità + integrazione 6 modalità 83/110), provisioning
43/43, e2e 39/39, pacchetti 0.12.1 in `packaging/out/`.
Backup prima delle modifiche: `backup/korg-prima-logo-fullscreen-20261214.tar.gz`.

## Versione 0.12.0 (2026-12-09) – «invalid record», leggibilità, chat

Prova su Windows della 0.11.3: lo schermo è più fluido, ma (1) i testi sono
difficili da leggere, (2) la sessione si chiude spesso con «errore di
sicurezza (invalid record)», (3) richiesta di una chat tra i partecipanti.

**1. «invalid record» (instabilità).** Causa trovata nel codice: il livello
dei record numera i record di ogni canale al momento della cifratura e chi
riceve li accetta solo nell'ordine esatto; ma cifratura e consegna alla rete
non erano un passo unico. Due thread che scrivono sul canale di controllo
(sul computer assistito: heartbeat del thread di controllo e posizione del
cursore del thread di input, decine di volte al secondo quando si muove il
mouse; sul tecnico: heartbeat e conferme dello schermo) potevano cifrare N e
N+1 e consegnarli scambiati → l'altro lato chiudeva la sessione.
Correzioni:
* `TKRSession.SealAndSend` (KRSession.pas): cifratura e consegna sotto un
  blocco per canale; se la coda della rete è piena il record (già numerato)
  viene riproposto fino a 3 s invece di essere perso; se proprio non parte la
  sessione si chiude come «connessione persa» (con riconnessione), non più
  come errore di sicurezza.
* Libreria di rete 0.4.2 (N11, vedi `network/KorgNetworkLibrary/CHANGES.md`):
  `SendReliable` consumava il numero di sequenza anche quando la coda piena
  rifiutava il messaggio, e il canale restava bloccato per sempre.
Backup: `backup/korg-prima-0.12.0-20261209.tar.gz`,
`backup/KorgNetworkLibrary-0.4.1-prima-seqgap-20261209.tar.gz`.

**2. Leggibilità.** L'host non riduceva l'immagine: arrivava a piena
risoluzione, ma il visualizzatore la rimpiccioliva alla finestra con
`StretchDraw`, che su Windows (StretchBlt in modalità COLORONCOLOR) scarta
intere righe e colonne di pixel. Correzioni:
* nuova unità `KorgScreenScale` (libreria schermo): riduzione con media per
  area, separabile, a interi; aggiornamento solo delle zone cambiate;
* visualizzatore (`uViewer.pas`): riduzione di qualità quando l'immagine è
  più grande della finestra (solo i blocchi 64×64 cambiati rispetto al
  fotogramma precedente); nuova vista **Dimensione reale** con barre di
  scorrimento;
* come chiesto, **percentuale di riduzione configurabile sul server**:
  `[Screen] ScalePercent` in `rendezvous.ini` (configuratore: «Risoluzione
  dello schermo trasmesso», `--screen-scale=`), predefinita 100. Il
  rendezvous la annuncia (`kr.settings`) e la rilegge quando il file cambia;
  il computer assistito riduce prima della differenza tra fotogrammi
  (`TKorgScreenManager.SetScalePercent`) e la comunica al tecnico
  (messaggio 20 `ScreenScale`), che riporta clic e cursore alle coordinate
  reali. Tecnici con versioni precedenti ricevono sempre il 100 %.

**3. Chat.** Messaggio 21 `Chat` sul canale di controllo. Tecnico: pulsante
**Chat** nella scheda della sessione (riquadro a destra, si apre da solo
all'arrivo di un messaggio). Computer assistito: scheda **Chat** in
«Ricevi assistenza» (si porta in primo piano senza prendere il fuoco della
tastiera, più un avviso); il nome mostrato è quello del certificato
dell'operatore; con più operatori collegati ciascuno vede i messaggi degli
altri (inoltro dal computer assistito). Limite 2000 caratteri, 5 righe al
secondo per operatore.

Test: common 37/37 (nuovo `TestScreenScaleAndChat`), libreria schermo 89/89
(nuovi `TestScaledTransmission`, `TestScalerIncremental`), Manager 34/34,
integrazione con nuove sezioni «chat» e «screen reduced by the server»
(83/110 controlli per modalità). Da provare su Windows: chat, vista
Dimensione reale, leggibilità in «Adatta alla finestra», assenza di
«invalid record» muovendo a lungo il mouse; percentuale dal configuratore.

## Versione 0.11.3 (2026-12-07) – fotogrammi grandi bloccati 3 s

Prova su Windows della 0.11.2 (due PC sullo stesso switch, UDP diretto,
RTT 0 ms): lo schermo restava lento, circa 1 fps a 27 Mbit/s, cioè circa
3 MB per fotogramma (1920×1080, qualità Automatica = senza perdita; sfondo
fotografico; su Windows manca libzstd.dll, quindi si usa zlib).
Causa trovata e riprodotta: la pompa dello schermo (`TKRScreenPump`,
KRSession.pas) ammette al massimo 2 MiB in volo (`PUMP_INITIAL_WINDOW`), ma
il client conferma solo i fotogrammi **completi**. Un fotogramma più grande
di 2 MiB si fermava a metà in attesa di una conferma che non poteva
arrivare, finché dopo `PUMP_ACK_TIMEOUT_MS` (3 s) la pompa ripartiva e
chiedeva perfino un nuovo fotogramma completo. Il collegamento di rete
non c'entrava. Correzione: la finestra si controlla solo prima che inizi
un nuovo fotogramma, mai fra le sue parti (`FMidFrame`). Funziona anche con
client vecchi: cambia solo il lato host.
Test: nuovo caso «large frame» nell'integrazione del Manager (monitor
finto principale ora 1024×768, ~3 MB di rumore incomprimibile): prima
3180 ms, ora 130–680 ms nelle 6 modalità; Manager 34/34 + integrazione
6 modalità (69/96 controlli), e2e 39/39. Backup:
`backup/KorgRemoteManager-prima-fix-pompa-20261207.tar.gz`.
Misure locali del fotogramma intero 1920×1080 con sfondo fotografico:
zlib 1,5–2,5 MB in 150–230 ms, zstd 1,6–3,5 MB in 35–60 ms.
Mettere `libzstd.dll` (64 bit) accanto a KorgRemote.exe sul PC assistito
rende la compressione circa 4 volte più veloce.

## Versione 0.11.2 (2026-12-04) – schermo lento su Windows

Prova su Windows della 0.11.1: tutto funziona, ma l'immagine del computer
assistito si aggiornava circa ogni 10 s, mentre mouse e tastiera agivano
subito. Causa probabile (non riprodotta su Linux): sul collegamento UDP
diretto i dati viaggiano in datagrammi fino a 60 KiB
(`KORG_MAX_UDP_DATAGRAM`) e la pompa dello schermo ne invia fino a 2 MiB in
raffica; il buffer di ricezione UDP predefinito di Windows è 64 KiB (circa
un datagramma), quindi quasi tutta la raffica veniva scartata e recuperata
solo con le ritrasmissioni (250 ms ciascuna, poi la ripartenza della pompa
dopo 3 s senza conferme). I comandi di input sono pacchetti piccoli e non ne
risentono. Correzione nella libreria di rete (0.4.1, vedi
`network/KorgNetworkLibrary/CHANGES.md`): il socket UDP del client chiede al
sistema 8 MiB di buffer di ricezione e di invio (`KORG_UDP_SOCKET_BUFFER`).
Test verdi su Linux: rete unit 51/51, integrazione 38/38, loopback; Manager
34/34 + integrazione 6 modalità. Backup:
`backup/KorgNetworkLibrary-0.4.0-prima-udpbuf-20261204.tar.gz`.
Da verificare su Windows. Se resta lento: annotare il tipo di collegamento
mostrato (UDP / TCP / relay) e le statistiche della sessione. Su Linux il
kernel limita il buffer a `net.core.rmem_max` (212992 byte predefiniti).

## Versione 0.11.1 (2026-12-03) – ID digitato in minuscolo

Prova su Windows della 0.11.0: con l'ID scritto a mano in minuscolo
(`kr-560-805-644`) la sessione presidiata non arrivava al computer da
assistere e quella non presidiata restava su «Connessione in corso».
Causa: il rendezvous cerca gli ID distinguendo maiuscole e minuscole
(`TObjectDictionary<string,…>` in Korg.Network.Rendezvous) → «peer not
found», e l'app non normalizzava l'ID (`KRNormalizeDeviceId` esisteva ma
non era usata). Correzioni: normalizzazione in `TKRManager.Connect` e in
`TClientPanel.DoConnect` (la casella mostra `KR-560-805-644`); se il server
risponde «peer not found» il primo tentativo si chiude subito («il computer
remoto non risponde (computer non in linea o ID errato)») invece di
aspettare 30 s; le riconnessioni continuano a provare. L'e2e ora avvia la
prima sessione con l'ID in minuscolo: 39/39; Manager 34/34 + integrazione
6 modalità. Backup: `backup/korg-prima-fix-id-minuscolo-20261203.tar.gz`.
Non verificato con un test automatico: la chiusura immediata su «peer not
found».

## Ripresa del lavoro (stato al 2026-12-17, versione 0.13.1)

**Prossimo passo**: prova su Windows (`PROVA_WINDOWS.md`, punti 18 e 19).

## Ripresa precedente (stato al 2026-12-15, versione 0.13.0)

**Prossimo passo**: prova su Windows (`PROVA_WINDOWS.md`, punti 15–17 per le
novità; 8 e 14 se non ancora riportati). Istantanea:
`backup/korg-completo-0.13.0-20261215.tar.gz` (+ `.sha256`).

## Ripresa precedente (stato al 2026-12-14, versione 0.12.1)

0.12.1 completata su Linux (vedi sopra). **Prossimo passo**: prova su Windows
della 0.12.1 insieme a quella, non ancora riportata, della 0.12.0
(`PROVA_WINDOWS.md`, punti 8 e 14 per le novità): uscita dallo schermo intero
con la barra e con `Ctrl+Alt+Invio`, icona degli `.exe`, schermata di avvio.
Pacchetti 0.12.1 rigenerati in `packaging/out/` il 2026-12-14
(`build-debs.sh --rebuild`, `SHA256SUMS` verificato).
Istantanea completa a fine 0.12.1 (2026-12-14, tutti i test verdi su Linux):
`backup/korg-completo-0.12.1-20261214.tar.gz` (+ `.sha256`, verificato).

## Ripresa precedente (stato al 2026-12-09, versione 0.12.0)

Istantanea completa a fine 0.12.0 (2026-12-09, tutti i test verdi su Linux:
common 37/37, libreria schermo 89/89, rete 51/51 + integrazione 38/38 +
loopback, Manager 34/34 + integrazione 6 modalità (83/110 controlli),
provisioning 43/43, e2e 39/39):
`backup/korg-completo-0.12.0-20261209.tar.gz` (+ `.sha256`, verificato).

**Prossimo passo**: prova su Windows della 0.12.0 (`build-windows.bat test`,
poi due PC): leggibilità in «Adatta alla finestra» e «Dimensione reale»;
nessun «invalid record» muovendo a lungo il mouse sul PC assistito; chat da
entrambi i lati (anche con due tecnici); cambio di «Risoluzione dello schermo
trasmesso» nel configuratore a sessione aperta. Nota: la nuova unità
`screen/src/core/KorgScreenScale.pas` è nel pacchetto `KorgScreenLibrary.lpk`.
Le nuove finestre (chat, vista, campo del configuratore) non sono state
verificate a schermo, solo compilate e provate dai test automatici.

## Ripresa precedente (stato al 2026-11-30, versione 0.11.0)

Prima prova reale su Windows della 0.10.0 (2026-11-30): tutto compila; la
sessione presidiata falliva con «nessuna risposta alla richiesta» perché la
finestra di approvazione non compariva sul PC assistito. Corretto nella
0.11.0 (dettaglio sotto), insieme alla password di accesso chiesta
dall'utente. Backup prima delle modifiche:
`backup/korg-prima-fix-approvazione-20261130.tar.gz`.

Istantanea completa a fine 0.11.0 (2026-11-30, tutti i test verdi su Linux:
common 36/36, sicurezza 36/36, Manager 34/34 + integrazione 6 modalità,
KRUIShared 25/25, provisioning 43/43, e2e 39/39):
`backup/korg-completo-0.11.0-20261130.tar.gz` (+ `.sha256`).
Comprende anche: crediti in tutti i programmi, licenza MIT (`LICENSE`),
manutentore dei pacchetti Sammarco Francesco, pacchetti 0.11.0 in
`packaging/out/`.

**Prossimo passo**: `build-windows.bat test` e la prova di
[`PROVA_WINDOWS.md`](PROVA_WINDOWS.md) con la 0.11.0 (punti 6–7 della §3 e 7
della §4).

## Versione 0.11.0 – dettaglio (2026-11-30)

* **Difetto corretto (finestra di approvazione mai mostrata)**. `TKRUIBridge`
  (remote/KorgRemoteUI/KRUIShared.pas) passava gli eventi del Manager al thread
  dell'interfaccia con `TThread.Queue(nil, …)`. In FPC 3.2 la distruzione di un
  `TThread` chiama `RemoveQueuedEvents(Self)`, che toglie dalla coda **ogni**
  evento accodato da quel thread (confronta il ThreadID anche per
  `Queue(nil, …)`). L'evento «sessione aggiunta» parte da un thread di rete di
  breve durata: si perdeva, il pannello non conosceva la sessione e
  `UiApproval` scartava la richiesta → l'operatore riceveva
  `ApprovalTimeout`. Ora il bridge ha una coda propria protetta da lock,
  svuotata sul thread principale con `Application.QueueAsyncCall`;
  `DropSessionEvents` sostituisce `CheckSynchronize` dopo l'arresto del
  Manager. Il percorso presidiato non era coperto dall'e2e (solo non
  presidiato): ora sì.
* **Effetto collaterale corretto**: con gli eventi che arrivano davvero, il
  fumetto «… è collegato» (TTrayIcon.ShowBalloonHint) su GTK2 è un form LCL
  che prendeva il **focus della tastiera del desktop assistito** (i tasti
  dell'operatore finivano lì). Su Linux ora si usa `notify-send` se presente
  (nessun focus); su Windows resta il fumetto nativo.
* **Password di accesso (sessioni presidiate)**, protocollo 1.1: campo
  facoltativo `AccessPassword` in `ClientAuth` (cifrato), motivo
  `WrongPassword` (19). Host: password casuale di 8 caratteri (alfabeto senza
  0/o/1/l/i) mostrata accanto all'ID, **Nuova password**; password personale
  (≥ 6 caratteri) in Configurazione, salvata come verificatore Argon2id in
  `host.ini [Access] PersonalPassword`; anche
  `KR_ACCESS_PASSWORD=… KorgRemote --set-access-password` (installazioni da
  script; variabile vuota = rimuove). Verifica nel Manager
  (`TKRManager.SetAccessPassword`, `OwnerAuthorize`) prima della richiesta
  all'utente; 5 errori dello stesso operatore → 60 s di blocco. Operatore:
  campo «Password mostrata sul computer» (per `--connect`: variabile
  `KR_ACCESS_PASSWORD`, mai sulla riga di comando). Non presidiato e
  riconnessioni: invariati. Difetto trovato dai test e corretto:
  `TKRHostHandshakeSelector.CopyResults` non copiava la password.
* **Crediti** (richiesta dell'utente, 2026-11-30): testo unico in
  `KRCreditsText`/`KRCreditsLine` (KRTypes): autore Sammarco Francesco,
  contatto, software open source senza garanzie né responsabilità
  dell'autore, librerie di terze parti. Scheda **Crediti** in KorgRemote,
  KorgRemoteAdmin, KorgRemoteServerConfig (`remote/KorgRemoteUI/KRUICredits.pas`);
  `--credits` in Rendezvous e Relay (che scrivono anche una riga di crediti
  all'avvio nel log), `KorgRemoteCA credits`. Il relay ora include
  `common/KorgRemoteCommon/src` fra i percorsi (solo per KRTypes).
* Scheda Configurazione dell'host scorrevole (il pulsante di salvataggio era
  tagliato con finestre basse).
* Test: common 36/36 (round-trip e compatibilità 1.0 della password), Manager
  unitari 34/34 (verificatore, password casuale) + integrazione 6 modalità,
  KRUIShared 25/25, sicurezza 36/36, provisioning 43/43, **e2e 39/39** con
  la nuova sezione presidiata (senza password, password errata → nessuna
  richiesta all'utente, password giusta → finestra cliccata da
  `tests/e2e/approve-window.py` in Xephyr → sessione).

## Ripresa precedente (stato al 2026-11-27, fine fase 10)

Istantanea completa a fine fase 10 (0.10.0, tutti i test verdi su Linux):
`backup/korg-completo-fase10-20261127.tar.gz` (+ `.sha256`).
Istantanea prima della fase 10: `backup/korg-prima-unificazione-20261126.tar.gz`
(+ `.sha256`; contiene ancora KorgRemoteHost e KorgRemoteClient).

**Prossimi passi**
1. Windows: `build-windows.bat test` con la 0.10.0, poi la prova di
   [`PROVA_WINDOWS.md`](PROVA_WINDOWS.md) (configuratore su PC-A, KorgRemote
   su PC-A e PC-B). Annotare qui i risultati e correggere i difetti.
2. Prove reali su Linux con due PC (procedura in `tests/e2e/README.md`) e
   `sudo apt install` dei pacchetti 0.10.0.
3. Decisioni dell'utente prese il 2026-11-30: licenza MIT (file `LICENSE`);
   manutentore dei pacchetti Sammarco Francesco <francesco.sammarco@gmail.com>
   (predefinito in `packaging/debian/build-debs.sh`).
4. Possibili evoluzioni: servizio Windows per i server e per l'assistenza alla
   schermata di accesso / finestre elevate, installer Windows (che crei
   `C:\korgremote` con i permessi per tutti gli utenti), DPAPI, HTTPS o firma
   della configurazione per il primo contatto, suite AEAD, Wayland.

**Comandi di verifica completa**
```sh
common/KorgRemoteCommon/tests/build.sh
security/KorgRemoteSecurity/build.sh
(cd network/KorgNetworkLibrary/tests && ./Korg.UnitTests --all --format=plain)
remote/KorgRemoteManager/build.sh          # sviluppo + sicura × 3 trasporti
remote/KorgRemoteUI/tests/run.sh
remote/build.sh && server/build.sh && tools/KorgRemoteCA/build.sh   # server/build.sh esegue anche il test di provisioning
tests/e2e/run-e2e.sh                       # apre due finestre Xephyr
packaging/debian/build-debs.sh --rebuild
```

## Fase 10 – dettaglio (2026-11-27)

Richiesta dell'utente (2026-11-26): stesso eseguibile per ricevere e dare
assistenza; configuratore visuale del server; i computer all'avvio chiedono
solo il server e si configurano da soli; cartella `C:\korgremote\`
predefinita, modificabile con `config.ini` accanto all'eseguibile.

* **remote/KorgRemote** (sostituisce KorgRemoteHost e KorgRemoteClient, rimossi):
  schede Ricevi assistenza / Dai assistenza / Informazioni; due Manager nello
  stesso processo (computer con la chiave del dispositivo, operatore con la
  propria chiave, avviato solo alla prima connessione); procedura guidata del
  primo avvio; richiesta di abilitazione dell'operatore; istanza singola per
  computer e cartella dei dati (mutex `Global\` su Windows). Versione 0.10.0.
* **Cartella dei dati** (KRUIShared): `--datadir`, `KR_DATA_DIR`, `config.ini`
  (`DataDir`, `Servers`, `CaFingerprint`), poi `C:\korgremote\` o XDG.
* **KorgRemoteSecurity/KRProvisioning**: richieste di certificato firmate,
  archivio delle richieste (pending / issued / rejected), impronta della CA,
  blocco della CA fra processi, rinnovo nell'ultimo terzo della validità.
* **server/common/KRProvisioningService** nel rendezvous: ricerca UDP 5904,
  HTTP 5903 (`/kr/v1/config`, `/kr/v1/enroll`, `/kr/v1/revocation.krl`),
  approvazione automatica (CA + `ca.password`) o manuale, limite di richieste.
* **remote/KorgRemoteUI/KRProvisionClient**: ricerca, configurazione,
  richieste dei certificati (senza LCL, testabile da console).
* **server/KorgRemoteServerConfig**: configuratore grafico (Server, Autorità,
  Richieste, Certificati, Servizi) e modalità senza finestra per script e test.
* Pacchetti: `korgremote` (sostituisce `korgremote-host` e
  `korgremote-client`), configuratore in `korgremote-admin`.
* `build-windows.bat`: compila anche KorgRemote, il configuratore e il test di
  provisioning, ed esegue quest'ultimo con `test`.

| Verifica | Risultato |
|---|---|
| KorgRemoteCommon | 36/36 |
| KorgRemoteSecurity (+8 provisioning) | 36/36 |
| rete | 51/51 |
| Manager: unit / integrazione sviluppo e sicura (vero rendezvous, ora con il provisioning compilato dentro) | 33/33; 66/66 e 93/93 in UDP, TCP, relay |
| KRUIShared (+5 cartella dei dati: predefinita, `config.ini` relativo, variabili, `KR_DATA_DIR`, `--datadir`) | 25/25 |
| `tests/provisioning/KRProvisioningTest` | 43/43 |
| e2e dalle cartelle di compilazione e dai pacchetti estratti (+ sezione configurazione automatica) | 32/32 e 32/32 |
| `apt-get -s install` dei 4 pacchetti 0.10.0 | nessun errore |
| prova grafica in Xephyr (procedura guidata con server trovato in rete, finestra principale con ID certificato ~4 s dopo il primo avvio, Dai assistenza, configuratore) | ok |

Difetti trovati e corretti durante la fase: soglia di rinnovo che rendeva
subito «da rinnovare» un certificato di 30 giorni; `--name` consumato da GTK
(opzione del configuratore rinominata `--server-name`); SIGTERM ignorato a
procedura guidata aperta; doppioni nella ricerca quando un server risponde da
più indirizzi; connessione tentata senza abilitazione (ora indirizza alla
richiesta).

Non verificato: compilazione ed esecuzione su Windows della 0.10.0; clic reali
sui pulsanti del configuratore (le operazioni sono coperte dai test e dalla
modalità senza finestra).

## Fase 3 – dettaglio

**Backup**: `backup/KorgNetworkLibrary-20261121.tar.gz` (v0.2 completa, prima di ogni modifica).

**KorgNetworkLibrary 0.3.0** – modifiche N1–N6 + N5b, descritte in
`network/KorgNetworkLibrary/CHANGES.md`. Risultati (5 esecuzioni consecutive):

| Test | Risultato |
|---|---|
| `tests/Korg.UnitTests` (36 originali + 10 nuovi) | 46/46 |
| `tests/Korg.V03.Integration.Test` (nuovo) | 25/25 |
| `tests/Korg.LocalLoopback.Test` UDP / `notcp` / `relay` | ALL CHECKS PASSED |
| package + 4 esempi + 3 programmi di test | compilati senza errori |

**thirdparty/** – CryptoLib4Pascal 3.1, HashLib4Pascal 4.1, SimpleBaseLib4Pascal 2.5
(sorgenti, MIT). Non ancora compilate dentro Korg Remote: lo saranno con
KorgRemoteSecurity (fase 6), insieme ai test con i vettori delle RFC.

**common/KorgRemoteCommon 0.1** – `KRBinary`, `KRTypes`, `KRGeometry`,
`KRConfig`, `KRProtocol` (package `KorgRemoteCommon.lpk`, solo RTL/FCL).

| Test | Risultato |
|---|---|
| `tests/build.sh` (36 test: binario, tipi, macchina a stati, geometria, configurazione, tutti i messaggi, byte di riferimento, troncamenti, 5000 messaggi corrotti/casuali, negoziazione versione) | 36/36 |
| `KR_DEBUG=1 tests/build.sh` (range/overflow check + heaptrc) | 36/36, 0 blocchi non liberati |
| `lazbuild KorgRemoteCommon.lpk` | compilato senza errori né avvisi |

**Librerie input e screen**: non modificate.

## Fase 4 – dettaglio

**remote/KorgRemoteManager 0.1** – `KRManager`, `KRSession`, `KRHandshake`,
`KRLink`, `KRWorker`, `KRAudit`, `KRBridge`, `KRRandom`.

| Test | Risultato |
|---|---|
| `tests/KRManagerUnitTests` | 15/15 |
| `tests/KRIntegrationTest` UDP / `notcp` / `relay` | 58/58 in ogni modalità, 5 esecuzioni consecutive per modalità |
| build di debug (range/overflow check + heaptrc, tutto ricompilato dai sorgenti) | 58/58 nelle tre modalità, nessun errore di range, nessuna perdita del codice Korg Remote (3 blocchi di Indy `IdThread`) |
| KorgRemoteCommon dopo l'aggiunta di `AllowInsecureDevelopment` | 36/36, 0 perdite |

Problemi trovati e corretti durante la fase:
* ordine fra thread: i dati di schermo/input possono arrivare prima che il
  destinatario abbia elaborato `Accept` → code e ricevitori creati prima;
* il primo messaggio di una sessione può andare perso perché la libreria di
  rete avvia la sessione prima che l'altra parte abbia agganciato i gestori →
  ritrasmissione di `ClientHello` e tolleranza ai duplicati;
* misura dell'RTT errata (includeva l'attesa del heartbeat successivo) →
  heartbeat richiesta / risposta immediata (PROTOCOL.md).

**Sicurezza**: solo modalità di sviluppo non sicura, disattivata per default.
Limiti noti: `remote/KorgRemoteManager/README.md`.

## Fase 5 – dettaglio

**remote/KorgRemoteHost**, **remote/KorgRemoteClient** (LCL), **remote/KorgRemoteUI**
(codice comune), `remote/build.sh`. Funzioni e limiti: `remote/README.md`.

Aggiunte al Manager: `KRCursor` (forma del cursore X11 via XFixes, caricata a
runtime), modalità `ManualRelease` (puntatori di sessione validi per il thread
principale finché l'interfaccia chiama `ReleaseSession`), evento
`OnSessionFinished`, audit `authorized-unattended` distinto da `approved`.

Correzione alla libreria di rete **N7** (keepalive della registrazione): bug
della v0.2 trovato nella prova reale – ogni client inattivo veniva scartato dal
rendezvous dopo 120 s e tornava con un ID diverso. Dettagli in
`network/KorgNetworkLibrary/CHANGES.md`; backup della 0.3.0 in `backup/`.

| Verifica | Risultato |
|---|---|
| libreria di rete dopo N7: unit / integrazione v0.3 / loopback UDP-TCP-relay | 46/46, 30/30, tutti superati (3 esecuzioni) |
| Manager: unit / integrazione nelle 3 modalità | 15/15, 58/58 |
| prova reale X11 (host e client veri, cattura vera, `--selftest`) | desktop 2304×1440 ricostruito, cursore con forma, RTT 1 ms; zone invariate identiche al pixel rispetto a una cattura diretta |
| registrazione stabile oltre 160 s | stesso ID, nessuna perdita |
| SIGTERM all'host | chiusura ordinata, `service-stop` nell'audit |

Non verificato in questa fase: iniezione reale di mouse e tastiera tramite le
applicazioni (non eseguita sul desktop in uso; coperta dai test con backend
`recording`), Windows/macOS.

## Fase 6 – dettaglio

* **security/KorgRemoteSecurity** (package; dipende solo da Common e dalle
  librerie Xor-el in `thirdparty/`): `KRCrypto` (primitive), `KRCertificates`
  (certificati, revoca, prova di registrazione, anti-replay), `KRKeyStore`
  (chiavi protette Argon2id, segreto di macchina, chiave del dispositivo, credenziali).
* **Manager**: `KRRecordLayer` (AES-256-CTR + HMAC-SHA256, anti-replay),
  `KRSecureHandshake` (SIGMA-I, selettore della suite lato host), credenziali
  nelle opzioni, registrazione con ID certificato e prova, lista di revoca,
  chiusura delle sessioni revocate o scadute. Handshake e record layer sono
  nel Manager e non in Security (eviterebbe una dipendenza Security → Manager).
* **tools/KorgRemoteCA**: CA aziendale a riga di comando.
* **Applicazioni**: chiave del dispositivo generata al primo avvio, credenziali
  dell'operatore con password, stato della sicurezza visibile.
* Correzione alla libreria di rete **N8** (uso di memoria liberata e perdita
  nelle code dei messaggi affidabili), bug della v0.2 trovato con heaptrc.

| Verifica | Risultato |
|---|---|
| KorgRemoteSecurity (vettori RFC/NIST, certificati, revoca, registrazione, archivio chiavi) | 24/24, debug: 0 perdite |
| Manager unit (record layer, handshake sicuro: CA estranea, scadenza, revoca, ID diverso, manomissioni, selezione suite) | 33/33 |
| integrazione: sviluppo / sicura, ciascuna in UDP-TCP-relay | 59/59 e 78/78, 3 esecuzioni; debug con range check: nessun errore, solo i 3 blocchi di Indy |
| rete dopo N8 | 48/48, integrazione v0.3 30/30, loopback 3 modalità (3 esecuzioni) |
| prova reale con le applicazioni (CA, chiave di dispositivo generata, certificati, server con verifica delle registrazioni, cattura X11) | sessione cifrata e autenticata, ID stabile KR-…, password errata rifiutata |

## Fase 7 – dettaglio

* **server/KorgRemoteRendezvous**: registrazioni verificate (prova firmata,
  revoca, anti-replay), limite di ricerche per richiedente, pubblicazione di
  `revocation.krl` / `policy.krp` (verificati e annunciati), `online.json`, audit.
* **server/KorgRemoteRelay**: configurazione, limite di banda, `relay.json`, statistiche.
  Unità systemd e configurazioni di esempio.
* **Libreria di rete N9** (annunci dal rendezvous, versione 0.4.0).
* **KorgRemoteSecurity**: `KRPolicy` (policy firmata: computer, operatore o
  ruolo, permessi, presidiata / non presidiata), `KRAuthority` (CA su disco,
  usata da `KorgRemoteCA` e da `KorgRemoteAdmin`: nessuna duplicazione).
* **Manager**: applica revoche e policy annunciate, le conserva
  (`SecurityCacheDir`), valuta la policy nell'autorizzazione.
  `KRAudit` spostato in KorgRemoteCommon (usato anche dai server).
* **remote/KorgRemoteAdmin**: CA, computer, operatori (anche generazione della
  chiave), editor delle policy, pubblicazione, stato dei server e versioni
  installate, consultazione dei registri; `--check` per le verifiche automatiche.

| Verifica | Risultato |
|---|---|
| KorgRemoteSecurity (+ policy, autorità) | 28/28, debug 0 perdite |
| rete 0.4.0 | 50/50, integrazione 38/38, loopback 3 modalità (2 esecuzioni) |
| Manager: integrazione sviluppo / sicura (con il vero servizio rendezvous, revoca e policy pubblicate) | 59/59 e 85/85 in UDP, TCP, relay |
| prova reale con gli eseguibili (rendezvous, relay, host certificato, client, CA) | policy "solo presidiata" → accesso non presidiato negato; nuova policy → consentito; revoca pubblicata → operatore rifiutato; cache sull'host; `online.json` con versione; `KorgRemoteAdmin --check`; arresto con SIGTERM in ordine |

Limiti: la console di amministrazione non è stata provata interattivamente
(solo compilazione e `--check`; le sue operazioni sono `TKRAuthority`,
coperta dai test). L'audit delle sessioni resta sui computer (esportazione e
consultazione nella console), non viene raccolto dal server. La pubblicazione
avviene copiando i file nella cartella osservata dal rendezvous (stesso
server o cartella condivisa).

## Fase 9 – dettaglio

* **Pacchetti Debian/Ubuntu** (`packaging/debian/build-debs.sh`, versione
  0.9.0-1, amd64): `korgremote-host` (componente residente,
  `/etc/xdg/autostart`), `korgremote-client`, `korgremote-admin` (console +
  `korgremote-ca`), `korgremote-rendezvous` e `korgremote-relay` (servizi systemd,
  utente `korgremote`, configurazioni in `/etc/korgremote` come conffile,
  dati conservati alla rimozione). `SHA256SUMS`.
* **Unità systemd con restrizioni** (nessuna capability, filtro delle chiamate
  di sistema, memoria W^X, famiglie di indirizzi, ...): esposizione 8.3 → 1.7.
* **Distribuzione aziendale** (KRUIShared): `/etc/korgremote/<app>.ini` copiato al
  primo avvio di ogni utente; percorsi relativi in `[Security]`
  (`Certificate=device.krc`); una sola istanza dell'host per utente; avvio
  automatico di sistema disattivabile dal singolo utente (`Hidden=true`, XDG).
* **Versioni**: `KR_PRODUCT_VERSION` 0.9.0; l'audit di ogni sessione registra il
  software dell'altra parte ("peer software: KorgRemote 0.9.0"); `online.json`
  la versione del protocollo di rete.
* **Documentazione**: `docs/INSTALL.md` (amministratori), `docs/GUIDA_UTENTE.md`,
  `packaging/README.md`, `README.md` principale.

| Verifica | Risultato |
|---|---|
| funzioni di installazione (`remote/KorgRemoteUI/tests/run.sh`) | 19/19 |
| `apt-get -s install` dei 5 pacchetti | nessun errore, dipendenze risolte |
| contenuto e permessi, script di installazione (`sh -n`), `systemd-analyze verify` | ok (unico avviso: binario non installato in `/opt`) |
| e2e con programmi e configurazioni **estratti dai pacchetti**, server come servizi systemd con le restrizioni delle unità | 25/25 × 2 |
| e2e dalle cartelle di compilazione (configurazione aziendale + singola istanza) | 24/24 |
| regressione: Common 36, Security 28, rete 51, Manager 66/93 × 3 trasporti | tutto superato |

**Da verificare con privilegi (non eseguibile qui senza password sudo):**
`sudo apt install` reale, creazione dell'utente `korgremote`, avvio dei servizi
sotto systemd di sistema con `ProtectSystem`/`ReadWritePaths`, voce di menu
e avvio automatico in una sessione desktop reale.

**Non realizzati, con ciò che manca:**
* Windows 10/11: RTL e compilatore incrociato win64 di FPC non installati
  (`/usr/lib/x86_64-linux-gnu/fpc/3.2.2/units` contiene solo `x86_64-linux`),
  nessun Inno Setup/NSIS; backend Windows delle librerie compilati ma mai
  eseguiti; servizio di sistema e protezione DPAPI non scritti.
* macOS: cattura dello schermo non implementata nella KorgScreenLibrary.
* Wayland: non supportato dalle librerie di cattura e input.
* Licenza: MIT, decisa dall'utente il 2026-11-30 (`LICENSE`, file `copyright` dei pacchetti).

## Fase 8 – dettaglio

* **`tests/e2e/run-e2e.sh`**: prova end-to-end con i programmi reali in due
  server X annidati (Xephyr :77 computer remoto, :78 operatore). Il desktop
  dell'utente non viene né catturato né usato per l'input. Catena: CA →
  certificati (la chiave del computer è creata da KorgRemoteHost) → rendezvous
  con prova di registrazione → handshake sicuro → cattura X11 → codifica →
  trasporto → decodifica → input scritto sul client (`--selftest-input`) →
  iniezione XTest → eventi ricevuti da un'applicazione X reale (xev); poi la
  stessa sessione forzata attraverso il relay; infine revoca pubblicata.
  **20/20, tre esecuzioni.** Verifiche puntuali: clic sinistro esattamente a
  (400,300) del desktop remoto, testo "korg8" e "relay" ricevuto carattere per
  carattere, nessun tasto rimasto premuto, testo digitato assente da tutti i
  registri di audit, immagine ricevuta identica alla disposizione delle
  finestre remote.
* **Libreria di rete**: test con un mezzo che perde il 10 %, duplica il 5 % e
  riordina i pacchetti: 400 messaggi affidabili per direzione consegnati
  tutti, in ordine, una sola volta; sul canale non affidabile mai un
  pacchetto più vecchio dopo uno più recente (51/51).
* **Manager**: nuovo scenario "rendezvous fermato e riavviato": la sessione
  aperta continua senza il server, tutti i computer e operatori si
  registrano di nuovo, l'ID certificato resta lo stesso, nuove sessioni
  funzionano (66/66 sviluppo, 93/93 sicura, in UDP, TCP e relay).
* **Configurazione** `[Server] Transport = auto | tcp | relay` (reti che
  bloccano UDP o il traffico diretto; usata dalla prova e2e per il relay).
* Client: `--selftest-input=x,y,testo`.

| Suite | Risultato |
|---|---|
| KorgRemoteCommon | 0 errori |
| KorgRemoteSecurity | 28/28 |
| rete 0.4.0 | 51/51, integrazione 38/38, loopback 3 modalità |
| Manager integrazione | 66/66 e 93/93 × 3 trasporti |
| end-to-end reale (Xephyr) | 20/20 × 3 |

Non ancora verificato: **due computer fisici in rete** (NAT, firewall,
latenza reale), sessione presidiata con il dialogo di approvazione cliccato
da una persona (coperta solo dai test d'integrazione), Windows, Wayland.
Procedura per la prova tra due computer: `tests/e2e/README.md`.

## Note per la fase 5 (storiche)
* Gli eventi del Manager arrivano da thread di lavoro: usare `TThread.Queue`.
* Disegno del desktop e coordinate del mouse con lo stesso `TKISurfaceView`
  (`TKorgInputLCLAdapter` + `KorgScreenLCL`).
* Forma del cursore: XFixes (X11) / `GetCursorInfo` (Windows) da aggiungere.
* Prima prova reale di cattura X11 e iniezione XTest attraverso il Manager.

## Note della fase 4 (storiche)
* La libreria di rete ritrasmette i messaggi affidabili con un budget di tempo
  (`RetryIntervalMs × MaxRetries`): con N3 un ritardo oltre il budget chiude la
  sessione. Il Manager deve alzare questi valori per le sessioni TCP/relay e
  limitare i dati in volo (finestra del flusso video, ARCHITECTURE §9.2).
* `TKorgClient.Register` (sincrono) va usato per i tentativi ripetuti; con il solo
  `RegisterAsync` un rifiuto lascia lo stato `Connecting`.
* lazbuild su questa macchina richiede `--lazarusdir=/usr/lib/lazarus/3.0`
  (la configurazione IDE punta a una directory 4.4.0 inesistente).
