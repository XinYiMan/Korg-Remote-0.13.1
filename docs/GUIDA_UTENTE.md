# Korg Remote – Guida per gli utenti

Versione 0.13.1. Per l'installazione vedere [`INSTALL.md`](INSTALL.md) e
[`PROVISIONING.md`](PROVISIONING.md).

**Un solo programma, Korg Remote**, serve sia per ricevere assistenza (scheda
**Ricevi assistenza**) sia per darla (scheda **Dai assistenza**). Si riconosce
dal logo con la «K» dorata: è l'icona del programma, quella nell'area di
notifica e quella della schermata che compare per un attimo all'avvio (un clic
la chiude; all'avvio automatico non compare).

**Lingua.** Korg Remote parla italiano, inglese, francese, spagnolo e cinese
semplificato. Usa da solo la lingua del sistema (l'inglese, se non è tra
queste); si cambia nella scheda **Crediti → Lingua / Language** e vale dal
riavvio del programma, che viene proposto subito. La scelta è di ogni persona:
il tecnico e chi riceve assistenza possono usare lingue diverse.

## Primo avvio

Al primo avvio compare la finestra **Korg Remote – configurazione** con
l'elenco dei server Korg Remote trovati nella rete aziendale. Scegliere quello
dell'azienda (se non compare, scriverne l'indirizzo) e premere **Configura**:
tutto il resto si configura da solo. Il messaggio finale mostra l'**impronta
della CA**: se l'amministratore l'ha comunicata, deve essere la stessa.
Il server si può cambiare in seguito da **Ricevi assistenza → Configurazione →
Cambia server aziendale** o dal menu dell'icona.

## Per chi riceve assistenza

Korg Remote si avvia da solo all'accesso, se così è stato impostato: dall'utente
(**Configurazione → Avvia Korg Remote all'accesso dell'utente**) o dall'azienda; nel
secondo caso la casella è grigia. L'icona nell'area di notifica apre la
finestra **Korg Remote**, scheda **Ricevi assistenza**:

* In alto c'è l'**ID di questo computer** (`KR-ddd-ddd-ddd`), con il pulsante
  **Copia ID**: è il numero da comunicare al tecnico. Sotto c'è lo stato del
  collegamento al server e delle sessioni cifrate.
* Accanto all'ID c'è la **password**, da comunicare al tecnico insieme all'ID.
  È generata a caso a ogni avvio; **Nuova password** la cambia subito (quella
  vecchia non vale più). Chi preferisce una password fissa può impostare una
  **password personale** (almeno 6 caratteri) nella scheda **Configurazione**:
  da quel momento vale quella, al posto della casuale; **Usa password
  casuale** torna alla password casuale. La password serve solo per
  l'assistenza con approvazione: anche con la password giusta il tecnico deve
  comunque essere autorizzato con **Consenti**. Una password sbagliata viene
  rifiutata senza disturbare l'utente; dopo 5 tentativi sbagliati il tecnico
  deve aspettare un minuto.
* **Richiesta di accesso.** Quando un tecnico chiede di collegarsi in
  assistenza, compare una finestra con il suo nome, la sua identità verificata
  dall'azienda e i permessi richiesti (vedere lo schermo, usare il mouse, usare
  la tastiera, inviare e ricevere file). Si può togliere qualche permesso, poi scegliere **Consenti** o
  **Rifiuta**. Senza risposta, la richiesta scade (60 secondi, salvo diversa
  configurazione aziendale).
* **Durante la sessione**, nella scheda **Sessioni**:
  * **Sospendi controllo**: il tecnico continua a vedere ma non può più usare
    mouse e tastiera, finché non si sceglie **Riprendi controllo**;
  * **Solo visualizzazione**: toglie definitivamente il controllo;
  * **Interrompi sessione** / **Interrompi tutte**: chiude subito.
  Anche il menu dell'icona ha **Interrompi tutte le sessioni**.
* **Accesso non presidiato.** È possibile solo se l'azienda lo ha abilitato per
  quel computer e per quel tecnico. Il tecnico si collega senza chiedere
  conferma, e la sessione resta visibile nella scheda **Sessioni**, dove si
  può interrompere.
* **Chat.** La scheda **Chat** permette di scrivere ai tecnici collegati (si
  scrive in basso e si preme **Invio**). Quando arriva un messaggio la scheda
  si apre da sola e compare un avviso; il nome del tecnico è quello verificato
  dall'azienda. Se i tecnici collegati sono più di uno, tutti leggono tutti i
  messaggi.
* **File.** Se lo si consente, il tecnico può copiare file da e verso questo
  computer. In basso nella scheda **Sessioni** si legge che cosa sta copiando e
  quanti file sono passati; ogni copia resta scritta nel **Registro**. Per non
  permetterlo mai: **Configurazione → Permetti agli operatori di inviare e
  ricevere file**.
* La scheda **Registro** mostra gli accessi avvenuti. Korg Remote non registra
  mai ciò che viene digitato.

## Per chi dà assistenza

Scheda **Dai assistenza** dello stesso programma.

**Abilitazione (una volta).** Serve un'abilitazione rilasciata
dall'amministratore. Nella scheda **Inizio**, **Richiedi l'abilitazione a dare
assistenza...**: nome e cognome, identificativo e una password scelta da sé
(almeno 8 caratteri; protegge la chiave personale su questo computer e non
viene inviata a nessuno). Dopo l'approvazione dell'amministratore l'abilitazione
arriva da sola (basta lasciare Korg Remote aperto).

Alla prima connessione Korg Remote chiede la password della chiave personale.
In alto compaiono il nome e il ruolo letti dal certificato.

1. Inserire l'ID del computer, oppure sceglierlo tra i recenti e i salvati
   (**Salva ID...** gli assegna un nome).
2. Per **Assistenza (l'utente approva)** scrivere la **password** che la
   persona legge nella sua scheda **Ricevi assistenza**; poi la persona deve
   ancora cliccare **Consenti**. L'**Accesso non presidiato**, se la policy lo
   consente, non chiede password. Con **Solo visualizzazione** il tecnico vede
   soltanto.
3. **Connetti**. Ogni sessione si apre in una scheda; se ne possono tenere
   aperte più di una contemporaneamente.

Nella scheda della sessione:
* **monitor**: uno specifico o tutti;
* **qualità**: Automatica, Velocità o Qualità;
* **vista**: **Adatta alla finestra** (l'immagine viene rimpicciolita con un
  filtro che mantiene leggibili i testi) oppure **Dimensione reale** (un
  pixel del computer remoto per ogni pixel, con le barre di scorrimento: la
  scelta migliore per leggere testi piccoli);
* **Mouse** / **Tastiera**: attivano o disattivano il proprio controllo;
* **Pausa**, **Aggiorna** (ridisegna lo schermo);
* **Schermo intero** (pulsante, oppure **Ctrl+Alt+Invio** nell'immagine):
  il computer remoto occupa tutto lo schermo. Per tornare alla finestra
  normale portare il mouse sul **bordo superiore dello schermo**: compare una
  piccola barra con **Esci da schermo intero**, **File**, **Tasti** e **Disconnetti** (la barra si
  vede anche per qualche secondo appena si entra). In alternativa premere di
  nuovo **Ctrl+Alt+Invio** dopo aver cliccato nell'immagine;
* **File**: invia e riceve file (vedi sotto);
* **Tasti**: invia combinazioni come **Ctrl+Alt+Canc** (vedi sotto);
* **Chat**: apre il riquadro dei messaggi con la persona assistita (si apre
  da solo quando arriva un messaggio);
* **Disconnetti**.

### Inviare e ricevere file

Il modo più rapido: **trascinare** file e cartelle sulla finestra della
sessione. Altrimenti **File** apre una finestra con due riquadri: a sinistra
*questo computer*, a destra il *computer remoto*, aperti sui rispettivi
Desktop.

1. Scegliere a sinistra e a destra le cartelle (doppio clic per entrare, **↑**
   per risalire, **Risorse** per Desktop, Documenti, Scaricati e dischi).
2. Selezionare file o cartelle intere (anche più di uno, con Ctrl o Maiusc).
3. **Invia →** copia verso il computer remoto, **← Ricevi** verso il proprio.

Se un nome esiste già viene chiesto che cosa fare: **Mantieni entrambi** (la
copia diventa «nome (2)»), **Sostituisci** o **Salta**; nulla viene sovrascritto
senza chiederlo. In basso c'è l'elenco delle copie con l'avanzamento; le copie
continuano anche chiudendo la finestra e, se la rete cade per poco, riprendono
da dove erano. Un file compare col suo nome solo quando è arrivato per intero
ed è stato verificato.

Se **File** è spento: la persona assistita non ha dato il permesso, oppure la
policy aziendale o il computer non lo consentono, oppure sull'altro computer
c'è una versione precedente alla 0.13.0.

### Combinazioni di tasti

**Tasti** elenca le combinazioni che il proprio computer terrebbe per sé
(Ctrl+Alt+Canc, Alt+Tab, Win+R, Stamp...) e le preme sul computer remoto. Serve
il permesso della tastiera. L'elenco è deciso dall'amministratore sul server.

**Ctrl+Alt+Canc su Windows** funziona solo se sul computer assistito è stato
attivato una volta da un amministratore (**Ricevi assistenza → Configurazione →
Attiva Ctrl+Alt+Canc...**). Attenzione: la schermata di sicurezza e quella di
blocco di Windows **non si vedono** da Korg Remote e non si possono comandare:
deve proseguire la persona davanti al computer. Per la Gestione attività
conviene **Ctrl+Maiusc+Esc**.

La barra di stato indica il tipo di collegamento (UDP diretto, TCP o relay),
il ritardo e la quantità di dati, e se l'immagine è ridotta per decisione
dell'amministratore (vedi «Risoluzione dello schermo trasmesso» nel
configuratore del server).

Se la connessione si interrompe brevemente, la sessione si riconnette da sola.
Sul computer assistito nessun tasto resta premuto: alla disconnessione vengono
rilasciati tutti.

**Messaggi di chiusura frequenti**

| Messaggio | Significato |
|---|---|
| rifiutata dall'utente | l'utente ha scelto **Rifiuta** |
| nessuna risposta alla richiesta | l'utente non ha risposto in tempo |
| non consentita dalle regole | la policy aziendale non permette questo accesso (ruolo, computer, modalità) |
| credenziale revocata / credenziale scaduta | il proprio certificato o quello del computer non è più valido: rivolgersi all'amministratore |
| errore di sicurezza | l'identità non è verificabile; tra parentesi c'è il dettaglio (ad esempio: il computer raggiunto non è quello indicato dall'ID, e la connessione viene bloccata) |
| computer occupato | un altro tecnico ha già il controllo: si può solo vedere |
| interrotta dall'utente del computer | l'utente ha chiuso la sessione |
| versione incompatibile | uno dei due programmi va aggiornato |
| il computer remoto non risponde | computer spento, scollegato o Korg Remote non avviato |
| password di accesso errata | la password non è quella mostrata ora sul computer assistito (forse è stata cambiata con **Nuova password**), oppure troppi tentativi sbagliati: riprovare dopo un minuto |

## Crediti

Korg Remote è stato realizzato da **Sammarco Francesco**
(contatti: francesco.sammarco@gmail.com).

Korg Remote è software open source, distribuito con **licenza MIT**
(Copyright (c) 2026 Sammarco Francesco; testo completo nel file
`LICENSE` dei sorgenti). È fornito "così com'è", senza garanzie di
alcun tipo. L'autore non si assume alcuna responsabilità per danni, diretti o
indiretti, derivanti dall'uso del software: chi lo usa lo fa sotto la propria
responsabilità.

Gli stessi crediti sono nella scheda **Crediti** di KorgRemote,
KorgRemoteAdmin e KorgRemoteServerConfig, e si stampano con `--credits`
(KorgRemoteRendezvous, KorgRemoteRelay) o `KorgRemoteCA credits`.
