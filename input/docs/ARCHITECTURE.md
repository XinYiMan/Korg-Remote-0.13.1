# Architettura

## 1. Separazione dei livelli

| Livello | Unità | Dipendenze |
|---|---|---|
| Tipi e modello | `KorgInputTypes`, `KorgInputKeyboard`, `KorgInputMouse`, `KorgInputEvents`, `KorgInputCoordinates` | solo RTL |
| Serializzazione | `KorgInputProtocol`, `KorgInputSerializer`, `KorgInputCRC` | modello |
| Gestione eventi e stato | `KorgInputState`, `KorgInputEvents` (coda) | modello |
| Sicurezza | `KorgInputSecurity`, `KorgInputValidation` | modello |
| Backend astratti e registro | `KorgInputManager` | modello |
| Componenti | `KorgInputSender`, `KorgInputReceiver` | tutto il core |
| Backend di acquisizione / riproduzione | `src/platform/*` | core + API native (dlopen o import diretti) |
| Interfaccia utente | `src/lcl/KorgInputLCL` (package separato) | LCL |
| Integrazione | `src/integration/KorgInputScreenBridge` | KorgScreenLibrary |

Il core non dipende dalla LCL né dal trasporto: produce e consuma `TBytes`.

## 2. Componenti

### TKorgInputSender (controllante)

Fonti di input:
* **viewer**: l'applicazione inoltra gli eventi del controllo che mostra il
  desktop remoto (`MouseMoveSurface`, `KeyDown`, `SendText`…), di solito via
  `TKorgInputLCLAdapter`;
* **cattura globale**: `StartCapture` con un `TKICaptureBackend` (utile per
  scenari KVM; mappatura proporzionale normalizzata o relativa).

Funzioni: conversione superficie → coordinate virtuali remote, numerazione
(`SequenceID`), timestamp, associazione alla sessione, classificazione
testo/tasto in modalità testuale, coalescenza degli spostamenti
(`MoveCoalesceUs`, predefinito 8 ms; tasti e pulsanti svuotano subito la coda
mantenendo l'ordine), StateSync periodico (`Tick`), uscita tramite `OnPacket`
o coda (`PopPacket`).

### TKorgInputReceiver (controllato)

Pipeline per messaggio: decodifica → sessione → per evento: anti-replay →
validazione → pausa / rate limit (non per i rilasci) → permessi e scorciatoie →
coordinate (spazio, ConfigID, monitor consentiti, lacune) → stato →
backend. Risponde con MonitorConfig e Control tramite `OnPacket`. Callback
`OnEventApplied`, `OnEventRejected`, `OnMessageRejected`, `OnSessionChanged`,
statistiche (`TKIStatistics`).

### Backend

`TKIInjectBackend` (riproduzione) e `TKICaptureBackend` (acquisizione)
lavorano sempre in coordinate virtuali fisiche e con tasti HID; ogni backend
converte verso la propria API. Si registrano con una priorità;
`KICreateInjectBackend` / `KICreateCaptureBackend` scelgono il migliore
supportato a runtime. `recording` (test, dry run) ed `external` (callback)
sono disponibili ovunque.

## 3. Thread

* Sender: tutti i metodi pubblici sono thread-safe (lock interno ricorsivo);
  `OnPacket` è chiamato dal thread che ha generato l'evento (UI o thread di
  cattura) con il lock acquisito: deve solo consegnare/accodare.
* Receiver: chiamate serializzate da un lock; l'iniezione avviene nel thread
  chiamante, in ordine. Le callback sono chiamate con il lock acquisito.
* Backend di cattura: un thread proprio (X11: connessione Display dedicata;
  Windows: thread con message loop per gli hook LL; macOS: thread con
  CFRunLoop).

## 4. Scelte progettuali

* **HID USB come identità fisica**: indipendente da OS e layout, copre anche i
  tasti multimediali (pagina Consumer), ha tabelle pubbliche verso tutti i
  codici nativi.
* **Tasto logico = carattere base**: permette di riprodurre le scorciatoie per
  significato (Ctrl+Z) fra layout diversi senza conoscere il layout del
  mittente.
* **Doppio click come sequenza**: nessun evento speciale; il sistema
  controllato lo riconosce con i propri tempi (macOS: click count calcolato dal
  backend, come richiesto da Quartz).
* **Pulsanti senza posizione sul receiver**: il sender invia sempre uno
  spostamento prima di un click se la posizione è cambiata; il receiver preme
  il pulsante dove si trova il puntatore. Evita click in posizioni obsolete.
* **Rilascio garantito**: lo stato dei tasti premuti dalla sessione è tenuto
  dal receiver; nessun percorso (permessi, pausa, rate limit, errori) può
  impedire un rilascio. StateSync + watchdog coprono la perdita di messaggi.
* **Dati non fidati**: nessun cast di enumerazione senza controllo, limiti su
  tutte le dimensioni, fuzzing nei test.
