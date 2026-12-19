# Korg Remote – prova su Windows (versione 0.13.1)

**Novità 0.13.1 (2026-12-17)**: avvio all'accesso deciso dal server (punto 18
del §4); **corretta** la configurazione automatica con l'interfaccia in
francese, spagnolo o cinese (il server non veniva trovato). Parti Windows
compilate da Linux, mai eseguite.

**Novità 0.13.0 (2026-12-15)**: **file** nei due sensi, menu **Tasti** con
Ctrl+Alt+Canc, cinque **lingue**. Nuovo eseguibile `KorgRemoteSAS.exe` in
`remote\build\`: tenerlo **accanto a `KorgRemote.exe`** sul PC assistito.
Punti 15–17 del §4. Le parti per Windows sono state compilate da Linux, ma
**mai eseguite**: questa è la loro prima prova.

**Novità 0.12.1 (2026-12-14)**:

* **corretto**: dallo **schermo intero** non si riusciva a tornare alla finestra
  normale. L'unica via era `Ctrl+Alt+Invio`, poco nota e valida solo con il
  fuoco della tastiera nell'immagine; su Linux, inoltre, dopo un istante la
  LCL considerava la finestra «normale» e il comando di uscita non faceva
  nulla. Ora c'è una barra in alto al centro (**Esci da schermo intero**,
  **Disconnetti**) che compare all'ingresso e ogni volta che il mouse tocca il
  bordo superiore dello schermo; lo schermo intero non cambia più il bordo
  della finestra (che ricreava la finestra e poteva farle perdere il fuoco);
* **nuovo**: il **logo** del progetto è l'icona di `KorgRemote.exe`,
  `KorgRemoteAdmin.exe` e `KorgRemoteServerConfig.exe` (file `.ico` accanto a
  ogni `.lpi`, incluso da lazbuild nelle risorse) e compare nella schermata di
  avvio e nella scheda **Crediti** (`--no-splash` per non mostrarla).

**Novità 0.12.0 (2026-12-09)**: niente più chiusure «errore di sicurezza
(invalid record)», testi leggibili in «Adatta alla finestra», vista
**Dimensione reale**, riduzione dello schermo decisa dal server («Risoluzione
dello schermo trasmesso» nel configuratore), **chat** fra tecnico e utente
(dettagli in [`STATUS.md`](STATUS.md)).

**Novità 0.11.0 (2026-11-30)**, dopo la prima prova della 0.10.0:

* **corretto**: nell'assistenza con approvazione la finestra «Consenti /
  Rifiuta» non compariva sul computer assistito e l'operatore riceveva
  «nessuna risposta alla richiesta». Causa: il ponte fra i thread di rete e
  l'interfaccia usava `TThread.Queue`, e FPC cancella gli eventi accodati da un
  thread quando quel thread termina; l'evento «sessione aggiunta» si perdeva,
  quindi la richiesta veniva scartata. Ora il ponte ha una coda propria
  (`Application.QueueAsyncCall`). Valeva anche su Linux;
* **nuovo**: password di accesso per l'assistenza con approvazione. Il computer
  assistito mostra una password casuale accanto all'ID (pulsante **Nuova
  password**), oppure una **password personale** impostata in Ricevi
  assistenza → Configurazione. L'operatore la scrive nel campo «Password
  mostrata sul computer»; poi l'utente clicca comunque **Consenti**;
* protocollo 1.1: un KorgRemote 0.10 non può più chiedere assistenza
  presidiata a un 0.11 (aggiornare tutti i PC).

Stato al 2026-11-27. La versione 0.9 compilava su Windows e superava tutti i
test automatici (`build-windows.bat test`). La 0.10.0 cambia struttura:

* **un solo programma, `KorgRemote.exe`**, per ricevere e dare assistenza
  (sostituisce KorgRemoteHost.exe e KorgRemoteClient.exe);
* **configuratore del server, `KorgRemoteServerConfig.exe`**;
* i computer al primo avvio chiedono **solo il server** e si configurano da
  soli; cartella dei dati **`C:\korgremote\`** (modificabile con `config.ini`
  accanto all'eseguibile).

Il nuovo codice è stato compilato e provato su Linux; su Windows **non è ancora
stato compilato**: aspettarsi qualche errore di compilazione da riportare.
Procedura completa della configurazione automatica: [`PROVISIONING.md`](PROVISIONING.md).

Schema consigliato con due PC Windows 10/11 nella stessa rete:

| PC | Programmi |
|---|---|
| **PC-A** (server + assistito) | KorgRemoteServerConfig (avvia rendezvous e relay), KorgRemote |
| **PC-B** (operatore) | KorgRemote |

---

## 0. Preparazione

Come per la 0.9: Lazarus 64 bit, Indy10 da Online Package Manager, cartella
`korg` in un percorso senza spazi (es. `C:\korg`), prompt `cmd` normale.
Togliere le cartelle `lib\` vecchie se lazbuild si lamenta di unità non trovate.

## 1. Compilazione e test automatici

```bat
cd /d C:\korg
build-windows.bat test
```

Compila: test della rete e del Manager, **test della configurazione automatica**
(`tests\provisioning\KRProvisioningTest.exe`), rendezvous, relay,
**KorgRemoteServerConfig**, **KorgRemote**, KorgRemoteAdmin. Log in
`build-windows-log\`. Risultati attesi (Linux): rete 51/51, Manager 50/50,
provisioning 48/48, integrazione 104/104 e 131/131 (`secure`) in ogni modalità.
Windows Firewall può chiedere il permesso: consentire sulle reti **private**.

Eseguibili: `server\build\` (KorgRemoteRendezvous, KorgRemoteRelay,
KorgRemoteServerConfig) e `remote\build\` (KorgRemote, KorgRemoteAdmin). Per
il server copiare i tre `.exe` di `server\build\` nella **stessa cartella**
(il configuratore cerca i servizi accanto a sé).

## 2. Server (PC-A): KorgRemoteServerConfig

1. Avviare `server\build\KorgRemoteServerConfig.exe`. Cartella proposta:
   `C:\korgremote\server`.
2. **Autorità (CA) → Crea la CA aziendale...** (password di almeno 10
   caratteri). Annotare l'**impronta** mostrata.
   Lasciare: computer «automatico», operatori «con approvazione»; spuntare
   **Conserva la password della CA sul server** (serve al rilascio automatico).
3. **Server**: nome (es. «Prova Windows»), indirizzo del server per i computer:
   scegliere l'IP di PC-A nell'elenco (oppure «automatico»). Relay: lasciare
   vuoto (= indirizzo del server). Porte predefinite.
4. **Salva la configurazione** (chiede la password della CA da conservare).
5. **Servizi → Avvia i servizi**: nei due riquadri devono comparire
   `rendezvous server listening`, `provisioning: listening on HTTP 5903,
   discovery UDP 5904 ... (CA ready for automatic approval)` e `relay listening`.
6. **Verifica la configurazione automatica**: deve rispondere sia HTTP sia la
   ricerca in rete.
7. Firewall di PC-A (prompt **amministratore**), se Windows non lo chiede da sé:
   ```bat
   netsh advfirewall firewall add rule name="Korg TCP" dir=in action=allow protocol=TCP localport=5900,5902,5903
   netsh advfirewall firewall add rule name="Korg UDP" dir=in action=allow protocol=UDP localport=5901,5904
   ```
8. Facoltativo: **Esporta config.ini per i computer...** → un `config.ini` con
   l'impronta della CA (e l'indirizzo, se scelto) da mettere accanto a
   `KorgRemote.exe` sui PC: la configurazione viene accettata solo da questo server.

## 3. Computer assistito (PC-A) e operatore (PC-B): KorgRemote

Su ogni PC:

1. Avviare `remote\build\KorgRemote.exe`. Compare **«Korg Remote –
   configurazione»** con l'elenco dei server trovati in rete: deve esserci
   «Prova Windows» con l'impronta annotata. Selezionarlo → **Configura**
   (se non compare: scrivere l'IP di PC-A e Configura).
2. Entro pochi secondi la scheda **Ricevi assistenza** mostra l'ID
   `KR-ddd-ddd-ddd` e «Sessioni cifrate – certificato ... valido fino al ...».
   Nel configuratore, scheda Certificati, compare il computer.
3. Controllare `C:\korgremote\`: `host.ini`, `client.ini`, `ca.pub`,
   `device.key`, `device.pub`, `device.krc`, `machine.secret`.

Sul PC dell'operatore (PC-B):

4. Scheda **Dai assistenza → Richiedi l'abilitazione a dare assistenza...**:
   nome, identificativo, password (due volte).
5. Su PC-A, configuratore, scheda **Richieste**: compare la richiesta →
   **Approva** (ruolo Operatore). Entro ~20 s PC-B mostra un avviso e la
   richiesta sparisce dalla scheda Inizio.
6. Su PC-B: scrivere l'ID di PC-A e la **password** che PC-A mostra accanto
   all'ID, **Connetti**, inserire la password della chiave. Su PC-A compare la
   finestra «Korg Remote – richiesta di accesso» (in primo piano, anche con
   Korg Remote ridotto nell'area di notifica): **Consenti**.
7. Ripetere con una password sbagliata: PC-B riceve «password di accesso
   errata» e su PC-A **non** compare nessuna richiesta.

## 4. Cosa verificare e annotare

1. **Compilazione**: progetti che falliscono, con il log di `build-windows-log\`.
2. **Test automatici**: numeri ottenuti (in particolare `test-provisioning.log`).
3. **Configuratore**: CA creata, salvataggio, servizi avviati e fermati
   (anche chiudendo il configuratore), «Verifica la configurazione automatica».
4. **Ricerca in rete**: il server compare nell'elenco su PC-B? (Se no: firewall
   UDP 5904 di PC-A, oppure reti diverse.)
5. **Configurazione automatica** di PC-A e PC-B, certificato del computer.
6. **Abilitazione dell'operatore** e approvazione dal configuratore.
7. **Assistenza con approvazione**: password casuale, **Nuova password** (la
   vecchia non vale più), password personale (Configurazione → Imposta, poi
   «Usa password casuale»), finestra di approvazione con Korg Remote aperto e
   con la finestra chiusa nell'area di notifica, fumetto «… è collegato».
8. **Sessione**: immagine (colori, zoom 125–150 %), mouse, tastiera con
   accentate, `Ctrl+C`/`Ctrl+V`, più monitor. **Schermo intero** (0.12.1):
   entrare col pulsante; la barra in alto compare e poi sparisce; portare il
   mouse sul bordo superiore → barra → **Esci da schermo intero** → la finestra
   torna com'era (anche se prima era massimizzata). Ripetere con
   `Ctrl+Alt+Invio` per entrare e uscire, e provare **Disconnetti** dalla
   barra. Chat da entrambi i lati; vista «Dimensione reale».
9. **Stesso programma nei due ruoli**: su PC-B, mentre dà assistenza, la scheda
   «Ricevi assistenza» resta attiva (PC-A può collegarsi a PC-B se anche
   l'operatore di PC-A è abilitato).
10. **Revoca**: configuratore → Certificati → Revoca il certificato
   dell'operatore: la sessione si chiude entro pochi secondi.
11. **Avvio automatico**: Ricevi assistenza → Configurazione → «Avvia Korg Remote
    all'accesso dell'utente» (chiave `HKCU\...\Run`, valore `korgremote`);
    al nuovo accesso parte nell'area di notifica senza finestra.
12. **Seconda istanza**: avviare KorgRemote.exe due volte → messaggio «già in
    esecuzione».
13. **config.ini**: con `DataDir=D:\dati\korgremote` accanto a KorgRemote.exe i
    file vanno lì (scheda Informazioni).
14. **Logo** (0.12.1): icona dei tre `.exe` in Esplora file, nella barra delle
    applicazioni e nell'area di notifica; schermata di avvio con il logo
    (non compare all'avvio automatico); logo nella scheda Crediti. Se
    Esplora file mostra ancora l'icona vecchia, è la cache delle icone di
    Windows (copiare l'`.exe` in un'altra cartella per verificarlo).

15. **File** (0.13.0): trascinare un file e una cartella sulla sessione; finestra
    **File**: Invia, Ricevi, nome già esistente, **Annulla la copia**, un file
    grande (> 1 GB) mentre si usa il mouse, rete staccata per 10 s a metà copia
    (deve riprendere), dischi e nomi con accenti.
16. **Tasti** (0.13.0): Ctrl+Maiusc+Esc, Win+R, Alt+Tab, Win+D. Ctrl+Alt+Canc
    prima (deve dire che non è disponibile) e dopo **Ricevi assistenza →
    Configurazione → Attiva Ctrl+Alt+Canc...** (chiede l'amministratore):
    sul PC assistito deve comparire la schermata di sicurezza.
    `KorgRemoteSAS --status` dice se è attivo. Togliere una spunta nel
    configuratore del server: sparisce dal menu entro pochi secondi.
17. **Lingue** (0.13.0): Crediti → Lingua / Language, riavvio proposto; cinese
    leggibile; pulsanti e finestre senza testi tagliati.
18. **Avvio deciso dal server** (0.13.1): configuratore → Server → «Avvia sempre
    Korg Remote all'accesso dell'utente» → Salva. Entro pochi secondi, sul PC
    assistito, la casella in Configurazione è spuntata e grigia e c'è il valore
    `korgremote` in `HKCU\...\Run`; uscire e rientrare in Windows. Togliere la
    spunta sul server: la casella torna libera. Con il valore in `HKLM\...\Run`
    (PROVISIONING.md §5.5): «deciso dall'amministratore del computer».
19. **Computer nuovo in francese** (0.13.1): cartella dei dati vuota,
    `KorgRemote.exe --lang=fr`, scegliere il server: deve collegarsi.

## 5. Limiti noti (non sono errori della prova)

* Finestre elevate (UAC, Gestione attività) e schermata di blocco o di sicurezza:
  non si vedono e non si comandano (servirebbe un servizio di sistema completo).
  Ctrl+Alt+Canc la apre soltanto.
* `C:\korgremote` è condivisa fra gli utenti del PC: un secondo utente senza
  permessi di scrittura non può salvare la configurazione (usare
  `DataDir=%LOCALAPPDATA%\korgremote` in `config.ini`).
* Chiavi in chiaro come file (niente DPAPI); `ca.password` sul server permette
  di emettere certificati: proteggere `C:\korgremote\server`.
* I servizi del server girano finché il configuratore è aperto; un servizio
  Windows vero e proprio non è ancora fornito.
* Su Windows i servizi avviati dal configuratore vengono fermati con
  TerminateProcess (sul server l'audit non registra lo «stop»).
* Forma del cursore remoto: solo X11.

## 6. Da riportare

Per ogni punto del §4: OK / NON OK + messaggio. Inoltre versione di Windows,
Lazarus/FPC, zoom dello schermo, i log di `build-windows-log\`, i riquadri dei
servizi (salvati anche in `C:\korgremote\server\status\*.log`) e
`C:\korgremote\audit-*`.
