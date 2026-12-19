# Piattaforme, backend e limitazioni

Questa tabella descrive lo stato **reale** di ogni backend in questa versione.
Una piattaforma non è dichiarata supportata se il backend non esiste.

| Piattaforma | Backend | Stato | Verifica effettuata |
|---|---|---|---|
| Linux / X11 (Debian, Ubuntu, Mint) | `x11` (MIT-SHM + RandR 1.5, fallback XGetImage) | **Implementato** | compilato, eseguito e testato su Linux x86_64, sessione X11 (monitor 2304×1440) |
| Linux / Wayland | — | **Non implementato** | — |
| Windows 10/11 | `gdi` (EnumDisplayMonitors + BitBlt/DIB) | **Implementato, non eseguito** | compilato e linkato per Win64 con FPC 3.2.2 (RTL Win64 ricostruita dai sorgenti); nessuna esecuzione su Windows |
| Windows 10/11 | DXGI Desktop Duplication | **Non implementato** (pianificato) | — |
| macOS | — (ScreenCaptureKit via bridge esterno) | **Non implementato**: disponibile l'interfaccia `push` + ABI C | — |
| Android | — (MediaProjection via bridge JNI) | **Non implementato**: disponibile l'interfaccia `push` + ABI C | — |
| Tutte | `image` (immagini fornite dall'applicazione / file) | Implementato | test automatici |
| Tutte | `push` (frame forniti da codice nativo esterno) | Implementato | test automatici + test C dell'ABI |

Il core (tile, diff, protocollo, codec, ricostruzione, thread) è codice Object
Pascal portabile senza dipendenze dal sistema operativo; è compilato ed
eseguito su Linux x86_64 e compilato per Win64.

## Linux – X11 (`KorgScreenCaptureX11`)

* Librerie caricate dinamicamente (`libX11.so.6`, `libXext.so.6`,
  `libXrandr.so.2`): il programma parte anche senza X11 e il backend risulta
  non disponibile.
* Monitor: RandR 1.5 `XRRGetMonitors` (monitor logici, primario, posizione);
  orientamento dalla CRTC della prima uscita. Senza RandR: un monitor = root window.
* ID stabile: hash FNV-1a del nome RandR (`x11:eDP-1`), invariato fra riavvii.
* Pixel: `XShmGetImage` con un segmento SHM per monitor (marcato `IPC_RMID`
  subito dopo l'attach: nessun segmento orfano in caso di crash);
  `XGetImage` per display remoti. Visual 32 bpp (qualunque maschera) e 16 bpp.
* Cambi di configurazione: polling di `XRRGetMonitors` ogni
  `LayoutCheckIntervalMs` (predefinito 1 s) e alla prima cattura fallita.
* Prestazioni misurate (2304×1440, iGPU): cattura ≈ 8,5 ms.

Limitazioni:
* **Wayland**: con Xwayland si vedono solo le finestre X11; il desktop di
  GNOME/KDE in Wayland non è catturabile da X11. Serve un backend
  xdg-desktop-portal ScreenCast + PipeWire (richiede autorizzazione
  dell'utente tramite il portale). Non è implementato: le librerie PipeWire
  sono presenti sul sistema ma l'integrazione D-Bus/PipeWire non è stata
  realizzata né verificata. Il backend `push` permette di integrarla esternamente.
* Il cursore del mouse non è incluso (XFixes `XFixesGetCursorImage` è il passo
  successivo).
* Nessun hint di modifica: ogni frame viene sottoposto ad hash completo
  (XDamage potrebbe fornire gli hint).
* Il gestore errori X è globale al processo e viene sostituito solo durante le
  chiamate di cattura.

## Windows – GDI (`KorgScreenCaptureGDI`)

* Monitor: `EnumDisplayMonitors`/`GetMonitorInfoW`; risoluzione fisica,
  posizione, profondità e orientamento da `EnumDisplaySettingsW`; scala da
  `GetDpiForMonitor` (shcore.dll, caricata dinamicamente).
* ID stabile: hash del nome d'interfaccia del monitor
  (`EnumDisplayDevicesW` + `EDD_GET_DEVICE_INTERFACE_NAME`).
* Pixel: `BitBlt(SRCCOPY|CAPTUREBLT)` in una DIB section 32 bpp top-down.

Limitazioni / requisiti:
* Il processo deve essere **per-monitor DPI aware** (manifest
  `PerMonitorV2`, già impostato negli esempi Lazarus, oppure
  `KSEnableDpiAwareness` prima di creare finestre).
* GDI non cattura il desktop sicuro (UAC, schermata di blocco) →
  `kcrAccessLost`; overlay hardware e contenuti DRM possono risultare neri.
* Per un servizio di desktop remoto serve anche l'esecuzione nella sessione
  dell'utente (non in session 0).
* **Non eseguito**: la compilazione è verificata, il comportamento a runtime
  no. Da validare su Windows 10 e 11 prima dell'uso.

### DXGI Desktop Duplication (non implementato)
Vantaggi: dirty/move rectangles forniti dal sistema (hint per il diff), copia
GPU, cursore separato. FPC 3.2.2 non include le intestazioni D3D11/DXGI: vanno
dichiarate le interfacce COM `ID3D11Device`, `IDXGIOutput1`,
`IDXGIOutputDuplication`. Il backend si aggiunge registrandolo con priorità
maggiore di `gdi`; l'interfaccia `TKSCaptureBackend` (hint di modifica inclusi)
è già pronta.

## macOS (non implementato)

API: **ScreenCaptureKit** (macOS 12.3+), `SCStream` con
`SCStreamConfiguration.pixelFormat = kCVPixelFormatType_32BGRA`.
Richiede il permesso "Registrazione schermo" (TCC) concesso dall'utente.
`CGDisplayCreateImage` è deprecato da macOS 14.

Perché non in Pascal: ScreenCaptureKit è asincrono e basato su block/Swift
concurrency; FPC supporta Objective-C (`objectivec2`) ma non i block in modo
completo. Soluzione prevista: un piccolo bridge Swift che riceve i
`CMSampleBuffer` e chiama `ks_source_push_frame(..., KS_PIXEL_BGRA32)` della
libreria condivisa. Vedi `src/platform/external/README.md`.

Compilazione: FPC supporta `x86_64-darwin` e `aarch64-darwin`; richiede Xcode
command line tools. Non verificato in questo ambiente.

## Android (non implementato)

API: **MediaProjection** + `ImageReader` (`PixelFormat.RGBA_8888`).
Richiede `MediaProjectionManager.createScreenCaptureIntent()` (consenso
esplicito dell'utente ad ogni sessione) e, da Android 10, un foreground
service di tipo `mediaProjection`.

Perché non in Pascal: il flusso di consenso e il servizio sono codice Java/Kotlin.
Soluzione prevista: il codice Java riceve le `Image`, passa
`plane.getBuffer()` (DirectByteBuffer) via JNI a una funzione nativa che chiama
`ks_source_push_frame(..., KS_PIXEL_RGBA32)` (stride = `rowStride`).
La libreria si compila come `.so` per `aarch64-android`/`arm-android` con FPC
e l'NDK. Non verificato in questo ambiente.

## Codec e dipendenze opzionali

| Codec | Dipendenza | Disponibilità |
|---|---|---|
| Raw | nessuna | sempre |
| Zlib | paszlib (puro Pascal, incluso in FPC) | sempre |
| Zstd | `libzstd` caricata dinamicamente | se la libreria è presente (`IsAvailable`) |
| PNG, JPEG | fcl-image (puro Pascal, incluso in FPC) | sempre |
| WebP, AVIF, H.264, H.265, AV1 | — | ID riservati, non implementati |

Se `libzstd` manca, la politica predefinita usa Zlib. Un ricevitore senza
zstd rifiuta i blocchi zstd (`karInvalid`): sorgente e destinatario devono
concordare i codec (la negoziazione spetta al protocollo di sessione).
