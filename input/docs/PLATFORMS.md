# Piattaforme, backend e limitazioni

Stato **reale** di ogni backend in questa versione. Una piattaforma non è
dichiarata supportata se le sue API native non sono implementate.

| Piattaforma | Iniezione | Cattura globale | Verifica effettuata |
|---|---|---|---|
| Linux / X11 (Debian, Ubuntu, Mint) | `x11` (XTest) | `x11` (XInput2 raw) | **compilato ed eseguito** su X11 reale (Cinnamon/Muffin, layout `it`) |
| Linux / Wayland | — | — | **non implementato**; bridge `external` |
| Windows 10/11 | `sendinput` | `lowlevelhook` | **compilato e linkato per Win64** (FPC 3.2.2), layout delle strutture verificato in compilazione; **mai eseguito** |
| macOS | `quartz` (CGEvent) | `quartz` (event tap) | **solo verifica dei tipi** su Linux (`-dKI_CHECK_MACOS`); mai compilato per Darwin, mai eseguito |
| Android (controllante) | — | helper `KorgInputAndroid` | test automatici |
| Android (controllato) | `external` (bridge) | — | nessuna iniezione nativa possibile (vedi sotto) |
| Tutte | `recording` | — | test automatici |
| Tutte | `external` (callback) | — | test automatici |

Il core (tipi, tastiera, coordinate, protocollo, sicurezza, sender, receiver) è
Object Pascal portabile senza dipendenze dal sistema operativo.

## Linux – X11 (`KorgInputX11`)

* Librerie caricate a runtime (`libX11`, `libXtst`, `libXi`, `libXrandr`,
  opzionale `libxkbcommon`): il programma parte anche senza X11.
* Iniezione: `XTestFakeMotionEvent` (coordinate root = desktop virtuale RandR),
  `XTestFakeRelativeMotionEvent`, pulsanti 1/2/3 e laterali 8/9, rotella
  4/5 e 6/7 (delta frazionari accumulati in tacche), tasti con keycode =
  evdev + 8, testo Unicode con keycode di riserva.
* Cattura: XInput 2 raw events di tutti i dispositivi slave sulla root window,
  senza grab (le altre applicazioni continuano a funzionare); filtro dei
  dispositivi *XTEST* (`IgnoreInjected`); posizione assoluta da
  `XQueryPointer`; aggiornamento della lista dispositivi su
  `XI_HierarchyChanged`.
* Monitor: RandR 1.5 con gli stessi ID di KorgScreenLibrary.
* Verificato sul sistema reale: enumerazione monitor (eDP-1 2304×1440),
  spostamento assoluto e relativo con verifica della posizione e ripristino,
  Shift premuto/rilasciato via XTest e rilevato dalla cattura XInput2
  (con `IgnoreInjected = False`), binding di U+1F600 su un keycode di
  riserva.
* **Non verificato**: la ricezione dei caratteri iniettati in una finestra.
  Durante le prove la sessione era bloccata e `cinnamon-screensaver` teneva il
  grab della tastiera (gli eventi vanno al client che ha il grab). `InputTest
  --live-text` esegue questa verifica su una sessione sbloccata.

Limitazioni:
* **Wayland**: XTest raggiunge solo i client X11 via Xwayland; il backend
  risulta non supportato in una sessione Wayland (forzabile con
  `KORG_INPUT_FORCE_X11=1`). Percorsi possibili: xdg-desktop-portal
  *RemoteDesktop* (D-Bus, autorizzazione dell'utente), libei, uinput
  (`/dev/uinput`, richiede permessi). Integrabili ora tramite il backend
  `external`.
* Stato di Scroll Lock non letto (nessun modificatore XKB standard); Num Lock
  assunto su Mod2 (standard).
* Il server X ripete da solo i tasti tenuti premuti: le ripetizioni remote
  vengono scartate.
* Il binding temporaneo dei keycode genera `MappingNotify` verso tutti i
  client; applicazioni che leggono la mappa in ritardo potrebbero vedere un
  carattere sbagliato su raffiche molto rapide (stesso limite di `xdotool`;
  mitigato con 4 keycode a rotazione e `XSync`).

## Windows 10/11 (`KorgInputWindows`)

* Iniezione: `SendInput` (puntatore assoluto sul desktop virtuale con
  normalizzazione esatta, XBUTTON1/2, `WHEEL`/`HWHEEL` ad alta risoluzione,
  scancode set-1 con `EXTENDEDKEY`; Pause, NumLock e tasti multimediali via
  VK; testo `KEYEVENTF_UNICODE` per cluster grafemico in una chiamata).
* Tasti logici: `VkKeyScanExW` + `MapVirtualKeyExW` nel layout della finestra
  in primo piano.
* Cattura: `WH_KEYBOARD_LL` / `WH_MOUSE_LL` su un thread dedicato con message
  loop; eventi iniettati riconosciuti da `LLKHF_INJECTED`/`LLMHF_INJECTED`;
  carattere da `ToUnicodeEx` (flag 4).
* Monitor: identico al backend GDI di KorgScreenLibrary (stessi ID).
* Requisiti: processo *per-monitor DPI aware* (`KIEnableDpiAwareness` è
  chiamata da `Open`, ma va fatto prima di creare finestre: usare il manifest
  PerMonitorV2, già negli esempi).
* Limitazioni: UIPI (nessuna iniezione verso processi elevati senza essere
  elevati o `uiAccess`), desktop sicuro / UAC / schermata di blocco,
  Ctrl+Alt+Canc solo con `SendSAS` da un servizio, sessione 0 dei servizi
  (serve un processo nella sessione dell'utente). Gli hook LL hanno un timeout
  di sistema: la callback di cattura deve essere veloce (il sender si limita a
  serializzare; `OnPacket` dovrebbe solo accodare).
* **Da validare su Windows 10 e 11 prima dell'uso**: compilazione verificata,
  comportamento a runtime no (Wine non disponibile nell'ambiente).

## macOS (`KorgInputMacOS`)

* Framework caricati a runtime (ApplicationServices, CoreFoundation, Carbon).
* Iniezione: `CGEventCreateMouseEvent` / `CGEventPost`, eventi *Dragged*
  quando un pulsante è premuto, `kCGMouseEventClickState` calcolato per doppio
  e triplo click, `CGEventCreateScrollWheelEvent2` in pixel, tasti per `kVK_*`,
  modificatori come `kCGEventFlagsChanged` con flag accumulati, testo con
  `CGEventKeyboardSetUnicodeString`, tasti logici da `UCKeyTranslate`.
* Cattura: `CGEventTapCreate` listen-only su un thread con CFRunLoop; eventi
  propri marcati in `kCGEventSourceUserData`.
* Permessi: Accessibilità (iniezione, verificato con `AXIsProcessTrusted`),
  Monitoraggio input (cattura).
* Coordinate: vedi docs/COORDINATES.md §4. Gli ID monitor (`cg:` vendor,
  modello, seriale, unità) andranno adottati anche dal futuro backend macOS di
  KorgScreen.
* **Mai compilato per Darwin né eseguito**: richiede validazione completa su
  macOS (ABI dei record CGPoint/CGRect, chiamate TIS sul thread principale).

## Android

* **Come controllante** (implementato): `KIAndroidKeyEvent`,
  `KIAndroidMetaToModifiers`, `KIAndroidButtons`, `KIAndroidScrollToWheel`
  convertono i valori di `KeyEvent` / `MotionEvent` ricevuti via JNI in eventi
  standard per `TKorgInputSender`.
* **Come controllato** (non implementabile in codice nativo): un'app normale
  non può iniettare input in altre app (`INJECT_EVENTS` è un permesso di
  firma). Percorsi supportati, da scrivere in Java/Kotlin e collegare al
  backend `external`: AccessibilityService (`dispatchGesture` per tocchi e
  trascinamenti, `performGlobalAction`, `ACTION_SET_TEXT`) o InputMethodService
  (`sendKeyEvent`, `commitText`). Vedi `src/platform/android/README.md`.
* Cross-compilazione Android non verificata (manca il cross-compilatore).

## Backend `external`

Callback `cdecl` con puntatore utente (`TKIExternalCallbacks`): spostamento,
pulsanti, rotella, tasti (HID + codice nativo Android o evdev), testo UTF-8,
monitor, posizione del puntatore. Le capacità mancanti risultano non
supportate e gli eventi relativi vengono rifiutati (`krrBackendError` /
`krrUnsupported`). Registrato con priorità inferiore ai backend nativi.
