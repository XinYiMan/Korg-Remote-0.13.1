# KorgInputLibrary

Motore di input per desktop remoto in **Free Pascal / Lazarus**: acquisisce
mouse e tastiera sul computer controllante, li rappresenta in forma
indipendente dal sistema operativo, li serializza in messaggi binari
indipendenti dal trasporto e li riproduce sul computer controllato tramite le
API native. Insieme a KorgScreenLibrary (desktop) e alla libreria di
comunicazione forma il nucleo di *Korg Remote*.

La libreria **non contiene codice di rete**: produce e consuma buffer di byte
che una libreria di comunicazione esterna trasporta.

```
CONTROLLANTE  viewer LCL / cattura globale → TKorgInputSender → eventi standard
              → coalescenza, SequenceID, timestamp → messaggi (TBytes)
TRASPORTO     messaggi → libreria di comunicazione esterna → messaggi
CONTROLLATO   TKorgInputReceiver → decodifica (dati non fidati) → sessione / replay
              → validazione → policy di sicurezza → coordinate → stato tasti
              → backend nativo (XTest, SendInput, Quartz, bridge esterno)
              ← MonitorConfig / Control verso il controllante
```

## Stato

| Componente | Stato |
|---|---|
| Core: tipi, tastiera (HID), mouse, coordinate multi-monitor, protocollo, serializzazione, stato, sicurezza, sender, receiver | completo, testato |
| Backend Linux X11: iniezione XTest + cattura XInput2 + monitor RandR | **implementato ed eseguito** su X11 reale (vedi sotto) |
| Backend Windows 10/11: SendInput + hook low-level | implementato, **compilato e linkato per Win64, mai eseguito** |
| Backend macOS: Quartz CGEvent + event tap | implementato, **solo verifica dei tipi** (compilato su Linux con `-dKI_CHECK_MACOS`), mai compilato per Darwin né eseguito |
| Android | controllante: helper KeyEvent/MotionEvent (testati); controllato: **nessuna iniezione nativa** possibile, bridge `external` per AccessibilityService/IME |
| Linux Wayland | **non implementato** (bridge `external` pronto per portal RemoteDesktop / libei) |
| Adattatore LCL per il viewer (`KorgInputLCL`) | compilato |
| Integrazione KorgScreenLibrary (`KorgInputScreenBridge`) | testata (ID, formato monitor, record MonitorConfig leggibile da KorgScreen) |
| Package Lazarus | compilati con lazbuild 3.0 |
| Esempi: InputSenderDemo, InputReceiverDemo, InputTest | compilati; InputTest eseguito; SenderDemo avviato |
| Test automatici | 100 test, tutti superati (anche con range/overflow check e heaptrc: 0 leak) |

Verifiche reali su Linux/X11 (Cinnamon, layout italiano): enumerazione monitor
RandR, spostamento assoluto e relativo del puntatore con verifica della
posizione, pressione/rilascio di Shift rilevata dalla cattura XInput2,
associazione di un keysym Unicode (😀) a un keycode di riserva. La ricezione
dei caratteri in una finestra di test **non è stata verificata** perché la
sessione era bloccata (lo screensaver tiene il grab della tastiera). Dettagli e
limiti: [docs/PLATFORMS.md](docs/PLATFORMS.md).

## Uso rapido

```pascal
uses KorgInputTypes, KorgInputKeyboard, KorgInputSender, KorgInputReceiver,
     KorgInputPlatform;

{ --- computer CONTROLLATO --- }
Recv := TKorgInputReceiver.Create;            // miglior backend nativo
Recv.Initialize;                              // apre il backend, legge i monitor
Recv.OnPacket := @SendToController;           // MonitorConfig / Control
Recv.OpenSession(SessionIDAutorizzata);       // decisa da autenticazione/trasporto
MyTransport.Send(Recv.BuildMonitorConfigMessage);
...
Recv.ProcessMessage(BytesRicevuti);           // mai eccezioni su input non valido
Recv.Tick;                                    // watchdog (ogni ~100 ms)

{ --- computer CONTROLLANTE --- }
Send := TKorgInputSender.Create;
Send.OnPacket := @SendToControlled;           // oppure Send.PopPacket(...)
Send.ApplyMonitorConfig(BytesMonitorConfig);  // layout remoto
Send.View := TKISurfaceView.Make(Send.Coordinates.VirtualBounds,
  Viewer.ClientWidth, Viewer.ClientHeight, ksfFit);
Send.MouseMoveSurface(X, Y);                  // coordinate del controllo viewer
Send.MouseButtonSurface(X, Y, kmbLeft, True);
Send.KeyboardMode := kkmText;                 // oppure kkmPhysical
Send.KeyDown(KIK_A, Ord('a'));
Send.SendText('€ 😀 è');
Send.Tick;                                    // timer 5–10 ms
```

Con LCL: `TKorgInputLCLAdapter` collega direttamente gli eventi del controllo
viewer al sender (vedi `examples/InputSenderDemo`).

Documentazione: [architettura](docs/ARCHITECTURE.md) ·
[protocollo binario](docs/PROTOCOL.md) · [coordinate e multi-monitor](docs/COORDINATES.md) ·
[tastiera e layout](docs/KEYBOARD.md) · [sicurezza](docs/SECURITY.md) ·
[piattaforme e limitazioni](docs/PLATFORMS.md) · [API](docs/API.md) ·
[compilazione](docs/BUILDING.md).

## Compilazione

```sh
./build.sh                                     # test + InputTest + package + esempi
LAZBUILD_OPTS="--lazarusdir=/usr/lib/lazarus/3.0" ./build.sh
tests/build.sh                                 # solo test (KI_DEBUG=1: range check + heaptrc)
```

In Lazarus: aprire e compilare `KorgInputLibrary.lpk` (e
`KorgInputLibraryLCL.lpk` per le applicazioni LCL), poi gli `.lpi` in `examples/`.

## Struttura

```
src/KorgInput.inc               opzioni comuni di compilazione
src/core/                       motore (nessuna dipendenza LCL)
  KorgInputTypes                tipi standard: TKIMouseEvent (TMouseEvent), TKIKeyboardEvent (TKeyboardEvent), monitor
  KorgInputKeyboard             identità fisica (HID USB) ↔ scancode / evdev / kVK / Android / VK, tasti logici
  KorgInputMouse                click / doppio click come sequenze, accumulatore rotella
  KorgInputEvents               costruttori, descrizione, coda thread-safe
  KorgInputCoordinates          TKorgInputCoordinates: virtuale / monitor / normalizzato / logico / superficie
  KorgInputProtocol             costanti e record dei messaggi, envelope
  KorgInputSerializer           codifica / decodifica (input non fidato)
  KorgInputState                stato tasti e pulsanti (rilascio garantito)
  KorgInputSecurity             permessi, scorciatoie bloccate, rate limit, anti-replay, pausa
  KorgInputManager              backend astratti, registro, backend 'recording'
  KorgInputSender               TKorgInputSender
  KorgInputReceiver             TKorgInputReceiver
src/utils/                      Unicode, CRC-32, validazione, statistiche
src/platform/                   KorgInputPlatform (selezione backend)
  linux/                        X11: XTest + XInput2 + RandR (dlopen)
  windows/                      SendInput + WH_KEYBOARD_LL / WH_MOUSE_LL
  macos/                        Quartz Event Services (dlopen)
  android/                      helper KeyEvent / MotionEvent + README bridge
  external/                     backend a callback (Android, Wayland, test)
src/lcl/                        adattatore viewer LCL (package separato)
src/integration/                ponte KorgScreenLibrary (fuori dal package)
examples/                       InputSenderDemo, InputReceiverDemo, InputTest, common/
tests/                          test fpcunit
docs/                           documentazione tecnica
```

## Esempi

* **InputSenderDemo** – viewer del desktop remoto con la geometria reale
  (monitor a coordinate negative, verticali, scale diverse); mouse, rotella e
  tastiera sul viewer diventano messaggi; modalità tastiera fisica / testo;
  trasporto in loopback (receiver in-process su backend `recording`, con
  l'elenco delle azioni che verrebbero eseguite) oppure canale su file verso
  InputReceiverDemo; cattura globale opzionale.
* **InputReceiverDemo** – legge il canale su file, applica gli eventi in
  *dry run* (predefinito) o con iniezione reale (conferma esplicita), policy
  modificabile al volo, pausa / ripresa del controllo, statistiche.
* **InputTest** – diagnostica console: backend, monitor, tabella tasti,
  `--selftest` (catena completa su backend `recording`), test reali innocui
  (`--live-pointer`, `--live-shift`, `--live-text`, annullati se lo schermo è
  bloccato), `--capture N`.

## Nota sulla specifica

La specifica ricevuta si interrompe alla sezione 7 (layout della tastiera).
Sicurezza e autorizzazioni, citate nelle sezioni 1–2, sono state progettate
come descritto in [docs/SECURITY.md](docs/SECURITY.md); eventuali requisiti
delle sezioni successive non sono noti e non sono stati implementati.

## Licenza

MIT – Copyright (c) 2026 Sammarco Francesco. Testo completo in [`LICENSE`](LICENSE).
