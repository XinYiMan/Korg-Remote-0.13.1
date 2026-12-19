# Korg Remote – Manuale completo

Versione {{version}}. Questo manuale descrive tutto ciò che Korg Remote fa: per chi riceve assistenza, per chi la dà e per chi amministra il sistema. I nomi in **grassetto** di pulsanti, schede e messaggi sono quelli che il programma mostra in italiano.

Chi ha fretta: utenti §6, tecnici §7, amministratori §2 e §4.

## 1. Che cos'è Korg Remote

Korg Remote permette all'ufficio IT di vedere e comandare a distanza i computer dell'azienda. Tutto resta in casa: i server sono dell'azienda e nessun dato passa da servizi esterni.

### 1.1 Che cosa fa

* **Schermo remoto**: uno o tutti i monitor, con qualità e velocità regolabili, adattato alla finestra, a dimensione reale o a schermo intero.
* **Mouse e tastiera** del computer remoto, comprese combinazioni come Ctrl+Alt+Canc.
* **File e cartelle** nei due sensi, con ripresa dopo un'interruzione e verifica finale.
* **Chat** fra chi assiste e chi è assistito.
* **Assistenza con approvazione** (password e consenso dell'utente) oppure **accesso non presidiato** ai computer autorizzati.
* **Più sessioni insieme**, ognuna in una scheda.
* **Configurazione automatica**: un computer nuovo deve conoscere solo il server.
* **Sicurezza**: identità certificate dall'azienda, sessioni cifrate da un capo all'altro, regole di accesso firmate, revoche immediate, registro degli accessi.
* **Cinque lingue**: italiano, inglese, francese, spagnolo e cinese semplificato.

### 1.2 I programmi

| Programma | Dove | A che cosa serve |
|---|---|---|
| `KorgRemote` | ogni computer | ricevere e dare assistenza: è lo stesso programma |
| `KorgRemoteServerConfig` | server | prepara e avvia il server, approva le richieste, revoca i certificati |
| `KorgRemoteRendezvous` | server | registra i computer, li fa trovare fra loro, distribuisce configurazione, revoche e regole |
| `KorgRemoteRelay` | server | inoltra le sessioni quando il collegamento diretto non è possibile |
| `KorgRemoteAdmin` | computer dell'amministratore | autorità di certificazione, regole di accesso, stato dei server, registri |
| `KorgRemoteCA` | computer dell'amministratore | le stesse funzioni di certificazione, da riga di comando |
| `KorgRemoteSAS` | computer Windows assistiti, facoltativo | permette Ctrl+Alt+Canc a distanza |

### 1.3 Come funziona

1. Ogni computer si registra sul server (rendezvous) con il proprio ID, per esempio `KR-123-456-789`.
2. Il tecnico scrive l'ID. Il server mette in contatto i due computer.
3. I due computer si collegano **direttamente** (UDP o TCP). Se la rete non lo permette, la sessione passa dal relay, che vede solo dati cifrati.
4. I due computer verificano i rispettivi certificati e cifrano la sessione. Solo allora il computer assistito valuta la richiesta.

### 1.4 Sistemi supportati

| Sistema | Stato |
|---|---|
| Windows 10 e 11 (64 bit) | supportato; si compila dai sorgenti, non c'è un programma di installazione |
| Ubuntu 24.04+, Linux Mint 22+, Debian 13+ (amd64), sessione X11 | supportato, con pacchetti `.deb` |
| Linux con Wayland | non supportato: usare una sessione X11 |
| macOS | non supportato |

## 2. Avvio rapido

1. **Server**: aprire `KorgRemoteServerConfig`. In [[Autorità (CA)]] premere [[Crea la CA aziendale]] e spuntare [[Conserva la password della CA sul server (necessario per il rilascio automatico)]].
2. In [[Server]] indicare nome e indirizzo, premere [[Salva la configurazione]], poi [[Servizi]] → [[Avvia i servizi]].
3. **Ogni computer**: avviare `KorgRemote`, scegliere il server dall'elenco e premere [[Configura]].
4. **Tecnico**: in [[Dai assistenza]] premere [[Richiedi l'abilitazione a dare assistenza]]. L'amministratore approva nel configuratore, scheda [[Richieste]].
5. **Prima sessione**: il tecnico scrive l'ID e la password letti dall'utente e preme [[Connetti]]; l'utente preme [[Consenti]].

## 3. Installazione

### 3.1 Windows

1. Installare Lazarus a 64 bit e, dal suo gestore di pacchetti in linea, Indy 10.
2. Copiare i sorgenti in una cartella senza spazi nel nome, per esempio `C:\korg`, e compilare:

@@win-build

I programmi vengono creati in `server\build` e `remote\build`. Se Lazarus non è in `C:\lazarus`, indicare prima il percorso di `lazbuild.exe` nella variabile `LAZBUILD`.

Su ogni computer copiare `KorgRemote.exe` in `C:\Program Files\KorgRemote`, una cartella che gli utenti normali non possono modificare. Accanto si possono mettere:

* `config.ini`, esportato dal configuratore, per proporre subito il server giusto (§5.2);
* `KorgRemoteSAS.exe`, per Ctrl+Alt+Canc (§5.6);
* `libzstd.dll`, facoltativa: riduce i dati dello schermo. Metterla su **tutti** i computer, compresi quelli dei tecnici, o su nessuno.

Sul server copiare nella **stessa cartella** i tre programmi di `server\build`: il configuratore cerca gli altri due accanto a sé.

### 3.2 Linux

Verificare i pacchetti e installare quello dei computer:

@@deb-check

@@deb-client

| Pacchetto | Contenuto |
|---|---|
| `korgremote` | il programma per ricevere e dare assistenza; si avvia da solo all'accesso di ogni utente |
| `korgremote-admin` | `korgremote-admin`, `korgremote-server-config` e `korgremote-ca` |
| `korgremote-rendezvous` | server rendezvous, come servizio systemd |
| `korgremote-relay` | server relay, come servizio systemd |

I programmi sono in `/opt/korgremote`.

### 3.3 Porte e firewall

Sul **server** devono essere raggiungibili:

| Porta | Protocollo | Uso |
|---|---|---|
| 5900 | TCP | rendezvous |
| 5901 | UDP | rendezvous, per il collegamento diretto |
| 5902 | TCP | relay |
| 5903 | TCP | configurazione automatica e certificati |
| 5904 | UDP | ricerca del server nella rete |

Su Windows, da un prompt dei comandi come amministratore:

@@win-firewall

Sui computer non serve aprire porte fisse: se il collegamento diretto è bloccato, la sessione passa dal relay.

### 3.4 Cartella dei dati

Configurazione, chiavi, certificati e registri stanno in `C:\korgremote` su Windows e in `~/.config/korgremote` su Linux. Si può scegliere un'altra cartella, in ordine di precedenza, con `--datadir=`, con la variabile `KR_DATA_DIR` o con `DataDir` in `config.ini`.

| File | Contenuto |
|---|---|
| `host.ini` | impostazioni per ricevere assistenza |
| `client.ini` | impostazioni per dare assistenza, computer recenti e salvati |
| `ca.pub` | chiave pubblica dell'autorità aziendale |
| `device.key`, `device.pub`, `device.krc` | chiave privata, chiave pubblica e certificato del computer |
| `machine.secret` | segreto locale che protegge `device.key` |
| `operatore.key`, `operatore.krc` | chiave e certificato del tecnico |
| `audit-host`, `audit-client` | registri degli accessi |

> Non copiare mai `device.key` da un computer all'altro, nemmeno con un'immagine del disco: due computer avrebbero la stessa identità. Su Windows `C:\korgremote` è condivisa da tutti gli utenti del PC.

## 4. Il server

`KorgRemoteServerConfig` fa tutto da una finestra. La cartella del server predefinita è `C:\korgremote\server` su Windows e `~/korgremote-server` su Linux.

### 4.1 Creare l'autorità aziendale

L'autorità di certificazione (CA) è l'identità dell'azienda: firma i certificati dei computer e dei tecnici.

1. Scheda [[Autorità (CA)]] → [[Crea la CA aziendale]]. La password deve avere almeno 10 caratteri.
2. Annotare l'**impronta** mostrata e comunicarla agli utenti: serve a riconoscere il server vero.
3. Conservare in un luogo sicuro una copia della cartella `ca` e la password. Se si perdono, bisogna rifare tutti i certificati.

Nella stessa scheda si decide come rilasciare i certificati:

| Voce | Scelte | Consiglio |
|---|---|---|
| [[Computer (per ricevere assistenza):]] | [[automatico]], [[con approvazione nella scheda Richieste]], [[disattivato]] | automatico |
| [[Operatori (per dare assistenza):]] | le stesse | con approvazione |
| [[Validità dei certificati (giorni): computer]] | da 1 a 3650 | 365 |

> Il rilascio automatico richiede di conservare la password della CA nel file `ca.password` del server. Chi può leggere quel file può creare certificati: proteggere la cartella.

### 4.2 Scheda Server

| Voce | Significato |
|---|---|
| [[Nome del server (lo vedono i computer):]] | il nome che appare nell'elenco al primo avvio dei computer |
| [[Indirizzo del server per i computer:]] | automatico, oppure un indirizzo IP o un nome DNS |
| [[Rendezvous: porta TCP]] | porte TCP e UDP del rendezvous |
| [[Relay: indirizzo e porta TCP]] | vuoto = lo stesso indirizzo del server |
| [[Configurazione automatica: porta HTTP]] | porta HTTP e ricerca in rete |
| [[Collegamento dei computer:]] | automatico, solo TCP, oppure sempre tramite relay |
| [[Ricerche al minuto per operatore:]] | limite alle ricerche di computer di ogni tecnico |
| [[Scadenza della registrazione (s):]] | dopo quanto un computer che non risponde risulta scollegato |
| [[Conservazione dell'audit (giorni):]] | durata dei registri del server |

Dopo ogni modifica premere [[Salva la configurazione]].

### 4.3 Impostazioni per i computer

**Iniziali**: valgono quando un computer viene configurato. Sono [[Accettano richieste di assistenza (con approvazione dell'utente)]] e [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]].

**Immediate**: valgono entro pochi secondi anche per i computer già collegati:

* [[Avvia sempre Korg Remote all'accesso dell'utente (subito, anche sui computer già configurati)]]: vedere §5.5.
* [[Risoluzione dello schermo trasmesso (%):]]: 100 è la piena risoluzione. Un valore più basso riduce i dati sulle reti lente; i clic restano precisi.
* [[Combinazioni di tasti che gli operatori possono inviare]]: solo quelle spuntate compaiono nel menu [[Tasti]].

### 4.4 Richieste, certificati e revoca

* Scheda [[Richieste]]: computer e tecnici in attesa. [[Approva]] chiede ID, nome, ruolo e validità; [[Rifiuta]] chiede un motivo, che il richiedente vedrà.
* Scheda [[Certificati]]: tutti i certificati emessi. [[Revoca il certificato]] ha effetto subito: le sessioni di quel certificato si chiudono.

### 4.5 Avviare i servizi

Nella scheda [[Servizi]]:

* [[Avvia i servizi]] e [[Ferma i servizi]] comandano rendezvous e relay e ne mostrano i messaggi;
* [[Verifica la configurazione automatica]] controlla che i computer possano trovare il server;
* [[Esporta config.ini per i computer]] crea il file da mettere accanto a `KorgRemote` (§5.2).

> I servizi avviati da qui **si fermano quando si chiude il configuratore**.

Per tenerli sempre attivi su Windows, creare nell'Utilità di pianificazione due attività «all'avvio del computer» con questi comandi:

@@win-services

### 4.6 Servizi systemd su Linux

I pacchetti `korgremote-rendezvous` e `korgremote-relay` girano senza privilegi, con l'utente `korgremote`. Il rendezvous parte solo quando esiste `/etc/korgremote/ca.pub`.

@@deb-server

In `rendezvous.ini` indicare in `[Relay] Host` l'indirizzo del relay come lo vedono i computer. Per la configurazione automatica impostare `Enabled=1` in `[Provisioning]` (§11.3).

### 4.7 Senza finestre

Il configuratore funziona anche da script. Su Linux serve comunque una sessione grafica: su un server che non ce l'ha usare i servizi (§4.6) e `KorgRemoteCA` (§8.5).

@@srvcfg-init

## 5. I computer

### 5.1 Primo avvio

Al primo avvio compare [[Korg Remote - configurazione]] con i server trovati nella rete.

1. Scegliere il server dell'azienda. Se non compare, scriverne l'indirizzo.
2. Premere [[Configura]] e confrontare l'impronta con quella comunicata dall'amministratore.
3. Il computer crea la propria chiave, chiede il certificato e ottiene il suo ID. Con il rilascio automatico bastano pochi secondi.

Il certificato si rinnova da solo prima della scadenza. Per cambiare server: [[Configurazione]] → [[Cambia server aziendale]].

### 5.2 Preparare molti computer

Mettere `config.ini` accanto al programma:

@@config-ini

Con `CaFingerprint` il computer accetta **solo** il server con quella impronta. `Servers` aggiunge indirizzi all'elenco del primo avvio. Tutte le righe sono facoltative.

Per configurare senza domande si usa `--server=` con l'indirizzo, oppure `--server=auto` per il primo server trovato.

> Su Windows `--server=` può mostrare una finestra di messaggio: non usarlo negli script dei Criteri di gruppo, resterebbero bloccati.

### 5.3 Impostazioni del computer

Scheda [[Ricevi assistenza]] → [[Configurazione]]:

| Voce | Significato |
|---|---|
| [[Nome di questo computer:]] | il nome che vedono i tecnici |
| [[Accetta richieste di assistenza (con approvazione dell'utente)]] | assistenza presidiata |
| [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]] | vedere §5.4 |
| [[Permetti agli operatori di inviare e ricevere file]] | se è spento, nessun tecnico può copiare file |
| [[Avvia Korg Remote all'accesso dell'utente]] | vedere §5.5 |
| [[Password personale:]] | sostituisce la password casuale; almeno 6 caratteri |
| [[FPS massimi:]] | immagini al secondo, al massimo 60 |
| [[Timeout approvazione (s):]] | tempo per rispondere a una richiesta |
| [[Finestra di riconnessione (s):]] | tempo per riprendere una sessione dopo una caduta di rete |
| [[Cartella registro di audit:]] | dove scrivere i registri |
| [[Registro diagnostico dettagliato]] | messaggi tecnici in più, per cercare un problema |
| [[Modalità di sviluppo NON sicura (solo laboratorio)]] | toglie cifratura e identità: mai in azienda |

Premere [[Salva e riavvia il servizio]]: le sessioni aperte si chiudono.

### 5.4 Accesso non presidiato

Il tecnico si collega senza password e senza che nessuno confermi. Serve che:

* il computer lo permetta (§5.3);
* il certificato del tecnico abbia ruolo [[Operatore]] o [[Amministratore]];
* le regole di accesso, se esistono, lo prevedano (§8.2).

La sessione resta visibile sul computer, dove la si può interrompere.

### 5.5 Avvio automatico

Korg Remote parte **all'accesso dell'utente**, ridotto nell'area di notifica. Non parte alla schermata di login. Ci sono tre modi:

| Chi decide | Come | Per chi vale |
|---|---|---|
| l'utente | casella [[Avvia Korg Remote all'accesso dell'utente]] | solo quell'utente |
| il server | casella nel configuratore (§4.3) | ogni utente che ha già avviato Korg Remote almeno una volta; la casella diventa grigia: [[(deciso dal server aziendale)]] |
| l'amministratore del PC Windows | chiave di registro | tutti gli utenti del PC: [[(deciso dall'amministratore del computer)]] |

La chiave di registro si imposta come amministratore, o con i Criteri di gruppo:

@@win-run

Se il server toglie l'obbligo, l'avvio già attivato resta e la casella torna modificabile. Su Linux il pacchetto attiva già l'avvio per tutti.

### 5.6 Ctrl+Alt+Canc su Windows

Windows accetta Ctrl+Alt+Canc solo da un servizio di sistema. `KorgRemoteSAS` è quel servizio e non fa altro: non apre porte e non avvia Korg Remote. Si attiva una volta, come amministratore, con [[Attiva Ctrl+Alt+Canc]] oppure:

@@sas

### 5.7 Password personale da script

Il comando vale per l'utente corrente; con un valore vuoto torna la password casuale. Nel file resta solo una verifica cifrata, mai la password.

@@access-password

## 6. Ricevere assistenza

### 6.1 La scheda Ricevi assistenza

Un clic sull'icona nell'area di notifica apre Korg Remote. Chiudere la finestra la nasconde soltanto: per uscire davvero usare [[Esci]] nel menu dell'icona.

In alto ci sono le due cose da comunicare al tecnico:

* l'**ID del computer**; [[Copia ID]] lo copia;
* la **password**, casuale e nuova a ogni avvio. [[Nuova password]] la cambia subito. Se è impostata una password personale, vale quella.

La password da sola non basta: serve sempre anche il consenso.

### 6.2 Consentire o rifiutare

Quando un tecnico si collega compare [[Korg Remote - richiesta di accesso]], con il suo nome, la sua identità verificata e i permessi richiesti: [[Vedere lo schermo]], [[Usare il mouse]], [[Usare la tastiera]], [[Inviare e ricevere file]].

Si può togliere la spunta a qualche permesso, poi scegliere [[Consenti]] o [[Rifiuta]]. Senza risposta la richiesta scade, di solito dopo 60 secondi.

> Consentire solo a chi si aspetta. Con il permesso dei file il tecnico può leggere e scrivere tutto ciò che può l'utente collegato.

### 6.3 Durante la sessione

Nella scheda [[Sessioni]]:

* [[Sospendi controllo]] toglie mouse e tastiera al tecnico, che continua a vedere; [[Riprendi controllo]] glieli ridà;
* [[Solo visualizzazione]] toglie il controllo fino alla fine della sessione;
* [[Interrompi sessione]] e [[Interrompi tutte]] chiudono subito.

In basso si legge quali file vengono copiati. La scheda [[Chat]] serve a scrivere ai tecnici collegati: se sono più d'uno, tutti leggono tutto. La scheda [[Registro]] mostra gli accessi avvenuti.

Korg Remote non registra mai ciò che viene digitato.

## 7. Dare assistenza

### 7.1 Ottenere l'abilitazione

Si fa una volta sola. In [[Dai assistenza]] premere [[Richiedi l'abilitazione a dare assistenza]] e indicare nome, identificativo e una password di almeno 8 caratteri. La password protegge la chiave personale su quel computer e non viene mai inviata.

Dopo l'approvazione dell'amministratore l'abilitazione arriva da sola, lasciando aperto Korg Remote. Prima della scadenza compare [[Rinnova l'abilitazione]].

### 7.2 Collegarsi

1. Scrivere l'ID, oppure sceglierlo fra [[Recenti:]] e [[Computer salvati:]]. [[Salva ID]] dà un nome a un computer.
2. Scegliere [[Assistenza (l'utente approva)]] e scrivere la password mostrata sul computer, oppure [[Accesso non presidiato]].
3. Con [[Solo visualizzazione]] si guarda senza comandare.
4. Premere [[Connetti]]. La prima volta viene chiesta la password della propria chiave.

Dopo 5 password sbagliate bisogna aspettare un minuto. Un solo tecnico alla volta può comandare un computer; gli altri possono guardare.

### 7.3 La barra della sessione

| Comando | Effetto |
|---|---|
| scelta del monitor | un monitor oppure [[Tutti i monitor]] |
| [[Automatica]], [[Velocità]], [[Qualità]] | [[Velocità]] comprime di più foto e video; le altre non perdono dettagli |
| [[Adatta alla finestra]], [[Dimensione reale]] | la seconda è la migliore per i testi piccoli |
| [[Mouse]], [[Tastiera]] | attivano o spengono il proprio controllo |
| [[Pausa]] | sospende mouse e tastiera; l'immagine continua |
| [[Aggiorna]] | ridisegna tutto lo schermo |
| [[Schermo intero]] | anche con Ctrl+Alt+Invio |
| [[File]], [[Tasti]], [[Chat]] | vedere §7.4, §7.5 e §7.6 |
| [[Disconnetti]] | chiude la sessione |

Per uscire dallo schermo intero portare il mouse sul bordo superiore: compare una barra con il pulsante di uscita. Vale anche di nuovo Ctrl+Alt+Invio.

La riga di stato mostra il tipo di collegamento, il ritardo (RTT), le immagini al secondo, la quantità di dati e i permessi concessi.

### 7.4 File

Il modo più rapido è **trascinare** file e cartelle sull'immagine: arrivano sul desktop del computer remoto. Per scegliere le cartelle, o per ricevere, premere [[File]]: a sinistra c'è [[Questo computer]], a destra quello remoto.

1. Aprire le due cartelle. [[Risorse]] porta a desktop, documenti e dischi.
2. Selezionare uno o più file o cartelle.
3. Premere [[Invia]] oppure [[Ricevi]].

Se un nome esiste già si sceglie fra [[Mantieni entrambi]], [[Sostituisci]] e [[Salta]]: nulla viene sovrascritto senza chiederlo. Le copie continuano anche chiudendo la finestra e riprendono da sole dopo una breve caduta di rete. Un file compare con il suo nome solo quando è arrivato intero ed è stato verificato.

Se [[File]] è spento, manca il permesso in almeno uno di questi punti: certificato, regole, consenso dell'utente, impostazioni del computer. Oppure sull'altro computer c'è una versione precedente alla 0.13.0.

### 7.5 Combinazioni di tasti

[[Tasti]] invia al computer remoto combinazioni che il proprio computer terrebbe per sé: Ctrl+Alt+Canc, Ctrl+Maiusc+Esc, Alt+Tab, Win+R, Win+L, Stamp e altre. L'elenco lo decide il server e serve il permesso della tastiera.

> Su Windows la schermata di sicurezza (Ctrl+Alt+Canc) e quella di blocco (Win+L) **non si vedono** e non si comandano a distanza: deve continuare una persona davanti al computer. Per la Gestione attività usare Ctrl+Maiusc+Esc.

### 7.6 Chat

[[Chat]] apre il riquadro dei messaggi accanto all'immagine. Si apre da solo quando la persona assistita scrive.

### 7.7 Se la rete cade

La sessione prova a riprendere da sola, di solito per 60 secondi. Sul computer remoto nessun tasto resta premuto.

## 8. Amministrazione

### 8.1 La console KorgRemoteAdmin

Serve per ciò che il configuratore non fa, soprattutto le regole di accesso. Può aprire la stessa CA del configuratore: la cartella `ca` dentro quella del server.

| Scheda | Funzioni |
|---|---|
| [[Autorità]] | [[Apri (password)]], [[Crea nuova CA]] |
| [[Computer]] | elenco dei certificati, [[Certifica computer (device.pub)]], [[Revoca]] |
| [[Operatori]] | elenco, [[Genera chiave operatore]], [[Certifica operatore]], [[Revoca]] |
| [[Policy]] | regole di accesso (§8.2) |
| [[Pubblicazione]] | [[Genera lista di revoca]], [[Pubblica revoca e policy]] |
| [[Server]] | computer collegati, versioni, statistiche del relay, registro del server |
| [[Registri]] | [[Apri file di audit]] di uno o più computer, con filtro |

### 8.2 Regole di accesso

Senza regole decidono il certificato e le impostazioni del computer. Appena si pubblicano delle regole, **ciò che nessuna regola consente è vietato**.

Ogni regola dice: quale computer (ID, oppure `*` per tutti), quale tecnico (ID, `role:operator` per un ruolo, oppure `*`), quali permessi, e se vale per l'assistenza presidiata, non presidiata o entrambe.

1. Scheda [[Policy]] → [[Aggiungi regola]], compilare la riga, poi [[Firma la policy]].
2. Scheda [[Pubblicazione]]: indicare la cartella `publish` del server e premere [[Pubblica revoca e policy]].

I computer collegati la ricevono entro pochi secondi e la conservano.

> Regole scritte prima della 0.13.0 non contengono il permesso dei file e quindi lo negano: aggiungerlo, firmare e pubblicare di nuovo.

### 8.3 Ruoli

| Ruolo | Può |
|---|---|
| [[Visualizzatore]] | solo vedere, con approvazione |
| [[Operatore]] | vedere, comandare, copiare file, accedere senza approvazione dove consentito |
| [[Amministratore]] | come l'operatore; serve a distinguere le persone nelle regole |

### 8.4 Revocare

Dal configuratore basta [[Revoca il certificato]]. Dalla console: [[Revoca]], poi [[Genera lista di revoca]] e [[Pubblica revoca e policy]]. La validità in giorni che la console chiede è solo un promemoria: una lista pubblicata resta in vigore finché non ne arriva una più recente.

### 8.5 Riga di comando

Le password si leggono da `KR_CA_PASSWORD` e `KR_KEY_PASSWORD`, altrimenti vengono chieste.

@@ca-cli

Il file delle regole ha una riga per regola: computer, tecnico, permessi, modalità.

@@rules

## 9. Sicurezza

* **Identità**: ogni computer e ogni tecnico ha una chiave privata che non lascia mai il suo computer, e un certificato firmato dall'azienda. L'ID di un computer deriva dalla sua chiave: nessuno può usare l'ID di un altro.
* **Cifratura da un capo all'altro**: X25519 ed Ed25519 per chiavi e firme, AES-256 con HMAC-SHA256 per i dati. Chiavi nuove a ogni sessione. Server e relay non possono leggere schermo, tasti, file o chat.
* **Permessi**: vale solo ciò che è concesso insieme da certificato, ruolo, regole, impostazioni del computer e consenso dell'utente.
* **Revoca**: chiude le sessioni in corso entro pochi secondi.
* **Password**: protette con Argon2id, mai salvate in chiaro. Fa eccezione `ca.password`, se si sceglie il rilascio automatico.
* **Primo collegamento**: la configurazione iniziale viaggia senza cifratura. Confrontare l'impronta, o renderla obbligatoria con `CaFingerprint`.
* **Antivirus**: Korg Remote non controlla i file ricevuti; lo fa quello del sistema.
* Il codice crittografico non ha avuto una revisione esterna: è consigliata prima di un uso critico.

Da proteggere sempre: la cartella `ca`, la sua password e la cartella del server.

## 10. Registri (audit)

Ogni computer scrive un file al giorno, per esempio `audit-2026-12-17.jsonl`, in `audit-host` (assistenza ricevuta) e `audit-client` (assistenza data). Anche il rendezvous ha il suo, nella cartella `status`.

Contengono: chi, quando, da quale computer, permessi, esito e motivo, file copiati (percorso e dimensione), combinazioni inviate. **Non** contengono mai ciò che viene digitato, le immagini, il contenuto dei file o della chat.

Si leggono con [[Mostra registro di audit]], si esportano con [[Esporta audit (CSV)]] e si consultano insieme nella console, scheda [[Registri]]. Gli orari sono UTC e i testi in inglese, uguali per tutta l'azienda.

## 11. File di configurazione

Di solito non serve toccarli: li scrivono i programmi. I valori fra parentesi sono quelli ammessi.

### 11.1 host.ini e client.ini

| Voce | Predefinito | Significato |
|---|---|---|
| `[Server] RendezvousHost` | – | indirizzo del server |
| `[Server] RendezvousTcpPort` | 5900 | porta TCP |
| `[Server] RendezvousUdpPort` | 5901 | porta UDP |
| `[Server] Transport` | auto | collegamento (auto, tcp, relay) |
| `[Host] AllowAttended` | 1 | assistenza con approvazione |
| `[Host] AllowUnattended` | 0 | accesso non presidiato |
| `[Host] AllowFileTransfer` | 1 | copia di file |
| `[Session] ApprovalTimeoutSec` | 60 | tempo per rispondere (5–600) |
| `[Session] ReconnectWindowSec` | 60 | tempo per riconnettersi (0–3600) |
| `[Session] MaxSessions` | 8 | sessioni insieme (1–64) |
| `[Session] MaxControllingSessions` | 1 | tecnici che comandano insieme |
| `[Screen] QualityProfile` | auto | qualità (auto, speed, quality) |
| `[Screen] MaxFps` | 30 | immagini al secondo (1–60) |
| `[Security] CaPublicKey` | – | chiave pubblica della CA |
| `[Security] Certificate` | – | certificato del computer o del tecnico |
| `[Security] PrivateKey` | – | chiave del tecnico, solo `client.ini` |
| `[Security] RevocationList` | – | lista di revoca, facoltativa |
| `[Log] Directory` | cartella dei dati | cartella dei registri |
| `[Log] AuditRetentionDays` | 180 | giorni di conservazione (1–3650) |
| `[Log] Diagnostic` | 0 | messaggi tecnici dettagliati |

I percorsi relativi partono dalla cartella dei dati. Su Linux i file modello aziendali in `/etc/korgremote` vengono copiati al primo avvio di ogni utente.

### 11.2 config.ini

| Voce | Significato |
|---|---|
| `DataDir` | cartella dei dati; accetta variabili come `%LOCALAPPDATA%` |
| `Servers` | server da proporre al primo avvio |
| `CaFingerprint` | unica impronta accettata |

### 11.3 rendezvous.ini

| Voce | Predefinito | Significato |
|---|---|---|
| `[Rendezvous] TcpPort`, `UdpPort` | 5900, 5901 | porte |
| `[Relay] Host`, `Port` | –, 5902 | relay, come lo raggiungono i computer |
| `[Security] CaPublicKey` | – | chiave pubblica della CA |
| `[Security] PublishDirectory` | – | cartella di revoche e regole |
| `[Screen] ScalePercent` | 100 | risoluzione trasmessa (10–100) ★ |
| `[Keyboard] Shortcuts` | tutte | combinazioni ammesse; vuoto = nessuna ★ |
| `[Computers] Autostart` | 0 | avvio all'accesso obbligatorio ★ |
| `[Limits] MaxLookupsPerMinute` | 30 | ricerche per tecnico; 0 = senza limite |
| `[Limits] ClientTtlSeconds` | 120 | scadenza della registrazione (10–3600) |
| `[Status] Directory` | – | stato e registri |
| `[Status] AuditRetentionDays` | 365 | giorni di conservazione |
| `[Provisioning] Enabled` | 0 | configurazione automatica; il configuratore la attiva |
| `[Provisioning] ServerName`, `PublicHost` | – | nome e indirizzo mostrati ai computer |
| `[Provisioning] Port`, `DiscoveryPort` | 5903, 5904 | HTTP e ricerca; 0 = niente ricerca |
| `[Provisioning] Transport` | auto | collegamento dei computer |
| `[Provisioning] HostAllowAttended`, `HostAllowUnattended` | 1, 0 | impostazioni iniziali dei computer |
| `[Enrollment] Devices`, `Operators` | auto, manual | rilascio dei certificati (auto, manual, off) |
| `[Enrollment] CaDirectory`, `CaPasswordFile` | – | necessari per il rilascio automatico |
| `[Enrollment] DeviceDays`, `OperatorDays` | 365 | validità dei certificati |
| `[Enrollment] OperatorRole` | 1 | ruolo automatico (0 visualizzatore, 1 operatore, 2 amministratore) |
| `[Enrollment] MaxRequestsPerMinute` | 20 | richieste per indirizzo |

★ riletto mentre il server è in funzione; per le altre voci riavviare i servizi.

Nomi per `Shortcuts`, separati da virgole: `ctrl-alt-del`, `ctrl-shift-esc`, `ctrl-esc`, `alt-tab`, `alt-f4`, `alt-f2`, `win`, `win-d`, `win-e`, `win-r`, `win-l`, `win-tab`, `print-screen`, `alt-print-screen`.

### 11.4 relay.ini

| Voce | Predefinito | Significato |
|---|---|---|
| `[Relay] TcpPort` | 5902 | porta |
| `[Limits] MaxPairings` | 4096 | sessioni insieme |
| `[Limits] MaxBytesPerSecondPerPairing` | 0 | limite di banda per sessione e direzione; 0 = nessuno |
| `[Status] Directory` | – | cartella di `relay.json` |
| `[Status] StatsIntervalSec` | 60 | ogni quanto scrivere le statistiche |

## 12. Opzioni e variabili

### 12.1 KorgRemote

@@connect

| Opzione | Effetto |
|---|---|
| `--minimized` | parte nell'area di notifica, senza finestra |
| `--server=` | configura dal server indicato, o `auto` |
| `--connect=` | si collega subito a un ID |
| `--unattended`, `--viewonly` | con `--connect=`: senza approvazione, solo visione |
| `--no-host` | solo dare assistenza |
| `--no-setup`, `--no-splash` | senza configurazione iniziale, senza schermata di avvio |
| `--datadir=` | cartella dei dati |
| `--host-config=`, `--client-config=` | altri file di configurazione |
| `--set-access-password` | imposta la password personale (§5.7) |
| `--lang=` | lingua: `it`, `en`, `fr`, `es`, `zh` |

### 12.2 KorgRemoteServerConfig

| Opzione | Effetto |
|---|---|
| `--dir=` | cartella del server |
| `--init` | crea CA e configurazione |
| `--list`, `--approve-all` | mostra o approva le richieste in attesa |
| `--server-name=`, `--public-host=`, `--relay-host=` | nome e indirizzi |
| `--rdv-tcp=`, `--rdv-udp=`, `--relay-port=`, `--prov-port=`, `--disc-port=` | porte |
| `--devices=`, `--operators=` | rilascio: `auto`, `manual`, `off` |
| `--unattended=`, `--autostart=` | 0 oppure 1 |
| `--screen-scale=`, `--shortcuts=` | risoluzione trasmessa, combinazioni ammesse |
| `--store-password` | conserva la password della CA |

`KorgRemoteRendezvous` e `KorgRemoteRelay` accettano `--config=` e `--credits`.

### 12.3 Variabili d'ambiente

| Variabile | Uso |
|---|---|
| `KR_DATA_DIR` | cartella dei dati |
| `KR_LANG` | lingua |
| `KR_CA_PASSWORD` | password della CA, per gli script |
| `KR_KEY_PASSWORD` | password della chiave del tecnico |
| `KR_ACCESS_PASSWORD` | password di accesso |

### 12.4 Lingua

Korg Remote usa la lingua del sistema, o l'inglese se non è fra le cinque. Si cambia nella scheda [[Crediti]] e vale dal riavvio, proposto subito. La scelta è di ogni persona: tecnico e utente possono usare lingue diverse.

## 13. Risolvere i problemi

### 13.1 Messaggi di chiusura

| Messaggio | Che cosa fare |
|---|---|
| [[computer non in linea o ID errato]] | controllare l'ID; verificare che Korg Remote sia avviato sull'altro computer |
| [[password di accesso errata]] | farsi rileggere la password: cambia a ogni avvio; dopo 5 errori aspettare un minuto |
| [[rifiutata dall'utente]] | l'utente ha scelto di rifiutare |
| [[nessuna risposta alla richiesta]] | l'utente non ha risposto in tempo |
| [[non consentita dalle regole]] | le regole, il ruolo o le impostazioni del computer non permettono questo accesso |
| [[computer occupato]] | un altro tecnico sta già comandando, e si può solo guardare; oppure ci sono troppe sessioni aperte |
| [[interrotta dall'utente del computer]] | l'utente ha chiuso la sessione |
| [[credenziale revocata]], [[credenziale scaduta]] | chiedere un nuovo certificato all'amministratore |
| [[versione incompatibile]] | aggiornare il programma più vecchio |
| [[il computer remoto non risponde]] | computer spento, sospeso o scollegato dalla rete |
| [[errore di sicurezza]] | identità non verificabile: non insistere e avvisare l'amministratore |

### 13.2 Problemi frequenti

| Problema | Soluzione |
|---|---|
| nessun server nell'elenco del primo avvio | scrivere l'indirizzo a mano; controllare il firewall (UDP 5904, TCP 5903) e che i servizi siano avviati |
| tutto si ferma quando si chiude il configuratore | è previsto: vedere §4.5 |
| certificato in attesa | approvarlo in [[Richieste]], o attivare il rilascio automatico |
| schermo lento | scegliere [[Velocità]], ridurre la risoluzione trasmessa, su Windows mettere `libzstd.dll` su tutti i computer (§3.1) |
| testi poco leggibili | scegliere [[Dimensione reale]] e riportare la risoluzione a 100 |
| Ctrl+Alt+Canc non funziona | attivare il servizio sul computer assistito (§5.6) |
| finestre di amministrazione o schermata di blocco non visibili | limite di Windows: deve agire una persona sul posto (§15) |
| [[Korg Remote è già in esecuzione (icona nell'area di notifica).]] | aprirlo dall'icona |
| la configurazione non si salva su un PC condiviso | mancano i permessi su `C:\korgremote`: correggerli, o usare `%LOCALAPPDATA%` in `DataDir` |
| su Linux lo schermo non si vede | la sessione è Wayland: accedere con X11 |

## 14. Aggiornare, salvare, rimuovere

* **Aggiornare**: prima il server, poi i computer assistiti, infine i tecnici. Impostazioni, chiavi e certificati restano. Su Windows chiudere Korg Remote, sostituire i programmi e riavviare.
* **Salvare**: la cartella del server, con `ca` e la sua password. Degli altri computer non serve copia: possono chiedere un nuovo certificato, con un nuovo ID.
* **Rimuovere su Windows**: se è installato, `KorgRemoteSAS --uninstall`; togliere l'avvio automatico; cancellare i programmi e `C:\korgremote`.
* **Rimuovere su Linux**: `sudo apt remove korgremote`. Le cartelle dei dati restano e si cancellano a mano.

Se si ritira un computer o un tecnico lascia l'azienda, revocarne il certificato (§8.4).

## 15. Limiti

* Su Windows non si vedono e non si comandano la schermata di login, quella di blocco, quella di sicurezza e le finestre di conferma dell'amministratore (UAC).
* Non c'è un programma di installazione per Windows, né un servizio Windows per il server.
* Gli appunti (copia e incolla) non sono condivisi fra i due computer; l'audio non viene trasmesso.
* Wayland e macOS non sono supportati.
* Su Windows le chiavi sono protette dai permessi dei file, non dal sistema (DPAPI).
* Il collegamento dei computer al rendezvous non è cifrato: si possono osservare ID e indirizzi IP, mai il contenuto delle sessioni.

## 16. Crediti e licenza

Korg Remote è stato realizzato da **Sammarco Francesco** (francesco.sammarco@gmail.com). È software open source con licenza MIT (file `LICENSE`), fornito «così com'è», senza garanzie di alcun tipo: chi lo usa lo fa sotto la propria responsabilità.

Librerie di terze parti: CryptoLib4Pascal, HashLib4Pascal e SimpleBaseLib4Pascal (Ugochukwu Mmaduekwe, licenza MIT), Indy, Free Pascal e Lazarus.
