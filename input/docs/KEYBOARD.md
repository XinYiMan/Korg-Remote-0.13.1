# Tastiera, layout e Unicode

Implementazione: `src/core/KorgInputKeyboard.pas`, `KorgInputSender`,
`KorgInputReceiver`, backend di piattaforma.

## 1. Tre identità distinte

Ogni `TKIKeyboardEvent` trasporta tre informazioni indipendenti:

| Campo | Significato | Dipende dal layout? |
|---|---|---|
| `KeyCode` | **identità fisica**: usage HID USB (`pagina shl 16 or usage`), es. `$00070004` = il tasto che su una tastiera US riporta "A" | no |
| `VirtualKeyCode` | **tasto logico** nel layout del mittente: per i tasti che producono un carattere, il code point del carattere *senza modificatori* (minuscolo per le lettere); per gli altri `KI_LOGICAL_NAMED or usage` (Invio, frecce, F5…) | sì |
| `UnicodeCodePoint` | **carattere prodotto** con i modificatori correnti (0 = nessuno, tasti morti inclusi) | sì |

Inoltre: `ScanCode` (set-1 in notazione Windows, `$E0xx` = esteso, derivato da
`KeyCode`), `IsExtended`, `IsRepeat`, `Modifiers`, `NativeCode` e
`SourcePlatform` (informativi).

Esempio, tastiera **francese AZERTY**, tasto in alto a sinistra della riga
delle lettere: `KeyCode = KeyQ`, `VirtualKeyCode = 'a'`, `UnicodeCodePoint = 'a'`
(o `'A'` con Shift).

## 2. Tabella dei tasti fisici

Una tabella unica (146 tasti: alfanumerici, F1–F24, frecce, blocco
editing, tastierino numerico, modificatori sinistro/destro, Win/Command, tasti
ISO/JIS, multimediali e browser della pagina HID *Consumer*) collega ogni
usage HID a:

* nome W3C (`KeyA`, `Digit1`, `ShiftLeft`, `NumpadEnter`, `MediaPlayPause`…);
* scancode set-1 (Windows: `KEYEVENTF_SCANCODE`, hook LL);
* codice evdev Linux (X11 keycode = evdev + 8, Wayland, uinput);
* virtual keycode macOS (`kVK_*`);
* `KEYCODE_*` Android;
* VK Windows, solo per i tasti in cui non dipende dal layout.

Le conversioni inverse sono indicizzate all'avvio; la coerenza (ordinamento,
unicità, andata e ritorno per ogni piattaforma) è verificata dai test.
`InputTest --keys` stampa la tabella. Casi noti: `IntlHash` (tasto ISO a
sinistra di Invio) condivide scancode/evdev con `Backslash` su PC; Pause e
NumLock seguono la notazione Windows (`$45` e `$E045`).

## 3. Modalità di riproduzione

Configurabile su entrambi i lati; il sender comunica la propria al receiver
(`kccKeyboardMode`, accettato se `Receiver.AcceptModeFromSender`). Al cambio di
modalità il receiver rilascia prima tutti i tasti premuti.

### Modalità fisica (`kkmPhysical`)

Il receiver preme lo stesso tasto **fisico** (`KeyCode`); il layout del
computer controllato decide il carattere. Mantiene la posizione dei tasti:
giochi, scorciatoie posizionali, terminali, chi conosce il layout remoto.

### Modalità testuale (`kkmText`)

* Un tasto che produce un carattere stampabile **senza** modificatori di
  scorciatoia (Ctrl, Alt sinistro, Meta) diventa un **evento testo**; il suo
  rilascio viene soppresso. Shift e AltGr servono a comporre il carattere sul
  lato controllante: AltGr non viene inoltrato (configurabile con
  `ForwardAltGr`).
* Gli altri tasti (frecce, F-key, Invio, Backspace, Ctrl+C…) restano eventi
  tasto e il receiver li risolve per **tasto logico** nel proprio layout:
  Ctrl+Z da QWERTY verso AZERTY preme il tasto che su AZERTY scrive "z"
  (`KeyW`). Se il carattere non esiste nel layout remoto si usa il tasto
  fisico.
* Il testo viene inserito con le API Unicode native, indipendentemente dal
  layout remoto.

## 4. Unicode complesso

Il testo viaggia in UTF-8 e può contenere qualsiasi sequenza: caratteri fuori
dal BMP (coppie surrogate UTF-16 su Windows/macOS), segni combinanti
(`e` + U+0301), sequenze emoji con ZWJ (👨‍👩‍👧), modificatori di carnagione,
bandiere (coppie di indicatori regionali), selettori di variante.

* `KISplitGraphemes` divide il testo in cluster grafemici (approssimazione
  conservativa) così che un cluster non venga mai spezzato fra due iniezioni.
* Windows: tutti i key-down `KEYEVENTF_UNICODE` del cluster, poi tutti i
  key-up, in **una sola** chiamata SendInput (atomica rispetto ad altro input).
* macOS: `CGEventKeyboardSetUnicodeString` a blocchi di ≤ 20 unità UTF-16
  senza spezzare i cluster.
* X11: un code point alla volta; il keysym viene associato temporaneamente a
  un keycode libero (`XChangeKeyboardMapping`, a rotazione su 4 keycode,
  ripristinati alla chiusura) quando non è già presente nel gruppo corrente.
* Testi lunghi sono divisi dal sender in blocchi ≤ 1024 byte su confini UTF-8.
* I caratteri di controllo nei testi sono rifiutati (eccetto Tab e a capo, che
  vengono riprodotti come tasti): Esc, Backspace ecc. devono viaggiare come
  tasti.

## 5. Tasti morti e metodi di input

* Con il **viewer LCL** (caso tipico di desktop remoto) il toolkit risolve
  tasti morti e IME: `TKorgInputLCLAdapter` invia il carattere composto
  ricevuto in `UTF8KeyPress`. È la combinazione consigliata: modalità testo +
  adattatore LCL.
* Con la **cattura globale** il carattere del singolo tasto è calcolato dal
  backend (X11: keysym al livello di Shift/Caps/AltGr; Windows: `ToUnicodeEx`
  con flag 4 per non alterare lo stato dei tasti morti; macOS:
  `CGEventKeyboardGetUnicodeString`). I tasti morti producono
  `UnicodeCodePoint = 0`; la composizione completa e gli IME (CJK) non sono
  ricostruiti dalla cattura globale: per questi usare il viewer.
* LCL riporta tasti virtuali, non scancode: in modalità fisica l'adattatore
  deriva il tasto fisico dalla posizione US del VK (`KIKeyFromVirtualKeyUS`),
  esatto per i tasti con nome, approssimato per i tasti carattere di layout non
  US. Per un'identità fisica esatta usare la cattura globale.

## 6. Ripetizione automatica

`IsRepeat` è riportato dal mittente (o dedotto dallo stato). Il receiver
riproduce le ripetizioni come ulteriori key-down, tranne con backend che
ripetono da soli (X11 ripete i tasti tenuti via XTest:
`NativeAutoRepeat = True`), dove vengono scartate.
