# Sicurezza e autorizzazioni

Implementazione: `src/core/KorgInputSecurity.pas`, `TKorgInputReceiver`,
`src/core/KorgInputSerializer.pas`, `src/utils/KorgInputValidation.pas`.

## 1. Confine di responsabilità

* **Trasporto** (libreria di comunicazione): autenticazione del peer,
  cifratura, integrità crittografica. KorgInput non implementa crittografia.
* **KorgInput**: tratta ogni messaggio come non fidato e limita ciò che il
  peer autenticato può fare sul computer controllato.

Il `SessionID` (64 bit, generato da `KINewSessionID`) **non è un segreto**: è un
identificatore di sessione. L'applicazione apre la sessione sul receiver
(`OpenSession`) solo dopo che il trasporto ha autenticato e autorizzato il
peer. `AutoOpenSession` (comodo per le demo) va usato solo se ogni byte che
arriva al receiver proviene già da un canale autenticato.

## 2. Catena di controlli del receiver

1. **Decodifica difensiva**: lunghezze verificate, enumerazioni verificate
   prima del cast, limiti (`TKIDecodeLimits`), CRC opzionale o obbligatorio
   (`RequireCRC`). Fuzzing nei test.
2. **Sessione**: solo il `SessionID` aperto; dopo `SessionEnd` / `CloseSession`
   ogni messaggio è rifiutato.
3. **Anti-replay**: `SequenceID` strettamente crescente per sessione
   (`Policy.ReplayProtection`). Eventi riordinati dal trasporto vengono
   scartati: un trasporto non ordinato è comunque sicuro, StateSync ripara i
   rilasci persi.
4. **Validazione semantica**: pulsante presente, rotella entro limiti,
   coordinate in range, UTF-8 valido, nessun carattere di controllo nel testo
   (blocca sequenze come `ESC [ 2 J` inviate come testo).
5. **Pausa locale**: `Receiver.Pause` rilascia tutto e rifiuta le pressioni
   finché `Resume`; il controllante riceve `kccPause` / `kccResume`.
6. **Rate limit**: token bucket (`MaxEventsPerSecond`, `Burst`; predefinito
   2000/s, burst 4000).
7. **Permessi per categoria** (`TKIPermission`): movimento, pulsanti, rotella,
   tasti, testo, tasti di sistema (Win/Command, Stamp, Power, tasti
   multimediali). Preset: `SetFullControl`, `SetViewOnly`, `SetMouseOnly`.
8. **Scorciatoie bloccate**: confrontate con i modificatori che il **receiver**
   sa essere premuti dalla sessione (non con il campo informativo dell'evento),
   e con modificatori extra inclusi (Ctrl+Alt+Shift+F1 contiene Ctrl+Alt+F1).
   Predefinite: Ctrl+Alt+Backspace (termina il server X), Ctrl+Alt+F1…F12
   (cambio console virtuale). `BlockShortcut` / `ClearBlockedShortcuts`.
9. **Monitor consentiti**: `SetAllowedMonitors`; il puntatore viene
   confinato sui monitor consentiti (`ClampToAllowedMonitors`) o l'evento
   rifiutato.

## 3. Garanzie contro i tasti bloccati

I **rilasci** di tasti e pulsanti premuti dalla sessione non sono mai bloccati
da permessi, rate limit o pausa. Inoltre tutto ciò che è premuto viene
rilasciato:

* su `kccReleaseAll`, `kccSessionEnd`, `CloseSession`, `OpenSession` di una nuova
  sessione, cambio di modalità tastiera, `Pause`, distruzione del receiver;
* quando uno StateSync non elenca più il tasto (key-up perso);
* dal watchdog (`Tick`) se nessun messaggio arriva per `StuckTimeoutMs`
  (predefinito 3 s; il sender invia uno StateSync al secondo).

Il receiver ricorda quale tasto **locale** ha premuto per ogni tasto remoto
(in modalità testo può essere diverso), e rilascia esattamente quello.

## 4. Limiti delle piattaforme rilevanti per la sicurezza

* Windows: UIPI impedisce di iniettare in finestre con integrità superiore;
  desktop sicuro (UAC, schermata di blocco, Ctrl+Alt+Canc) non raggiungibile da
  SendInput.
* macOS: richiede i permessi Accessibilità (iniezione) e Monitoraggio input
  (cattura), concessi dall'utente.
* X11: qualunque client può iniettare con XTest; se un altro client tiene un
  grab della tastiera (es. screensaver) gli eventi vanno a lui. Gli strumenti
  di test (`InputTest --live-*`) si rifiutano di iniettare in questo caso
  (`KIX11KeyboardGrabbedByOther`).
* Android: nessuna iniezione senza AccessibilityService / IME abilitati
  dall'utente.
