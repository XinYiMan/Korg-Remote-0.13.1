# KorgScreenLibrary – Architettura (Fase 1)

Documento delle scelte architetturali. Riferimento per il formato dati:
[`PROTOCOL.md`](PROTOCOL.md). Limitazioni per piattaforma:
[`PLATFORMS.md`](PLATFORMS.md). API pubblica: [`API.md`](API.md).

## 1. Ambiente di sviluppo rilevato

| Componente | Versione |
|---|---|
| Free Pascal | 3.2.2 (x86_64-linux) |
| Lazarus | 3.0 (`lazbuild` disponibile) |
| Sessione grafica | X11 (`DISPLAY=:0`) |
| Librerie di sistema | libX11, libXext (MIT-SHM), libXrandr, libzstd 1.5.5, libpipewire 0.3 |
| Cross-compilatori | nessuno installato (RTL Win64 ricostruibile dai sorgenti FPC per la sola verifica di compilazione) |

Conseguenze: su questa macchina possono essere **compilati ed eseguiti** il core,
i test, il backend X11 e gli esempi Lazarus. Il backend Windows GDI può essere
solo compilato contro una RTL Win64 locale, non eseguito. macOS e Android non
possono essere né compilati né eseguiti: per questi sistemi la libreria espone
un'interfaccia per backend nativi esterni (vedi §6).

## 2. Pipeline

```
SORGENTE
 Backend di cattura ─► TKSCapturedFrame ─► TKSDiffEngine ─► TKSRegionBuilder
   (X11/GDI/Push/Image)   (immagini BGRA32    (hash per tile,   (tile / run /
                           + dirty hint)       verifica pixel)   rettangoli fusi)
                                                                     │
           TKSPacket (TBytes) ◄── TKSFrameEncoder ◄── codec registry ◄┘
           (messaggi binari     (serializzazione,     (Raw, Zlib, Zstd,
            autocontenuti)       suddivisione MTU)     PNG, JPEG, …)

TRASPORTO ESTERNO (non fa parte della libreria): trasporta i TBytes.

DESTINATARIO
 TBytes ─► TKSFrameDecoder ─► TKSDecodedMessage ─► TKSReconstructor ─► TKSImage
           (validazione,        (rettangoli già     (stato di sync,     per monitor /
            limiti, CRC,         decodificati)       superfici)          desktop virtuale)
            decompressione)
```

Le classi di alto livello `TKorgScreenManager` (sorgente) e
`TKorgScreenReceiver` (destinatario) incapsulano la pipeline. Ogni stadio è
utilizzabile anche singolarmente e in modo sincrono (indispensabile per i test).

## 3. Moduli

```
src/
  KorgScreen.inc            modalità di compilazione comuni
  core/
    KorgScreenTypes         tipi base, enum, eccezioni, limiti
    KorgScreenBuffer        TKSImage (superficie BGRA32), TKSByteBuffer
    KorgScreenMonitor       TKSMonitorLayout, confronto configurazioni
    KorgScreenTiles         TKSTileGrid, gestione bordi
    KorgScreenDiff          TKSDiffEngine (hash + verifica)
    KorgScreenRegions       raggruppamento tile -> rettangoli (strategie)
    KorgScreenCodec         interfaccia codec + registry
    KorgScreenProtocol      formato binario, reader/writer little-endian
    KorgScreenEncoder       TKSFrameEncoder (EncodeFrame / SerializeUpdate)
    KorgScreenDecoder       TKSFrameDecoder (DecodeFrame / DeserializeUpdate)
    KorgScreenReconstructor superfici, macchina a stati della sincronizzazione
    KorgScreenCapture       interfaccia backend + registry + backend Image/Push
    KorgScreenProcessor     pipeline sincrona sorgente (diff+region+encode)
    KorgScreenParallel      pool di worker (ParallelFor)
    KorgScreenManager       TKorgScreenManager (thread, coda, backpressure)
    KorgScreenReceiver      TKorgScreenReceiver
    KorgScreenImageIO       caricamento/salvataggio immagini (fcl-image, no LCL)
  codecs/
    KorgScreenCodecRaw      Raw BGRA32 / BGR24
    KorgScreenCodecZlib     Deflate (paszlib, puro Pascal: sempre disponibile)
    KorgScreenCodecZstd     Zstandard (libzstd caricata dinamicamente, opzionale)
    KorgScreenCodecImage    PNG (debug/compatibilità) e JPEG (lossy) via fcl-image
  utils/
    KorgScreenCRC           CRC32 (slicing-by-8) e hash 64 bit per tile
    KorgScreenMemory        allocazioni allineate, pool di buffer
    KorgScreenStatistics    statistiche, contatori FPS, orologio µs
  platform/
    KorgScreenPlatform      registra i backend disponibili sul SO corrente
    linux/                  binding X11 dinamici + backend X11 (SHM/XGetImage)
    windows/                backend GDI
    external/               documentazione bridge nativi (macOS, Android)
  lcl/
    KorgScreenLCL           conversione TKSImage <-> TBitmap (package separato)
lib/
  korgscreen.lpr            libreria condivisa con ABI C
  include/korgscreen.h      header C
```

Le dipendenze vanno in una sola direzione: `utils` ← `core` ← `codecs` ←
`platform` ← `Manager/Receiver`. Il core non usa la LCL; usa soltanto RTL, FCL
(`Classes`, `SyncObjs`, `fcl-image`) e `paszlib`, presenti su tutte le
piattaforme supportate da FPC.

## 4. Decisioni principali

### 4.1 Formato pixel interno
Ogni superficie interna è **BGRA32** (byte in memoria B,G,R,A, alpha = 255).
È il formato nativo di X11 (ZPixmap 24/32), GDI (DIB 32 bit) e DXGI
(`DXGI_FORMAT_B8G8R8A8_UNORM`). Android (`RGBA_8888`) e i formati alternativi
vengono convertiti dal backend. Sul canale, i codec possono usare BGR24 per
risparmiare il 25%.

### 4.2 Rilevamento modifiche (modello "pull" con riferimento all'ultimo inviato)
Il diff engine confronta il frame acquisito con **l'ultimo stato trasmesso**, non con
l'ultimo frame acquisito. Gli hash di riferimento vengono aggiornati
(`Commit`) solo quando un frame viene effettivamente emesso. Conseguenze:

* se il consumatore è lento, i frame catturati nel frattempo vengono scartati,
  e il frame successivo contiene **tutte** le modifiche accumulate: la catena
  incrementale non si rompe e non serve un frame completo;
* non esiste uno scenario in cui la sorgente "dimentica" una modifica.

Modalità di confronto (`TKSDiffMode`):

| Modalità | Memoria extra | Collisioni |
|---|---|---|
| `kdmHashOnly` | solo hash (8 byte/tile) | probabilità ~2⁻⁶⁴ per tile, accettata |
| `kdmHashVerify` (predefinita) | copia del frame di riferimento | hash uguali verificati con confronto completo dei pixel, zero falsi negativi |
| `kdmDirectCompare` | copia del frame | solo confronto dei pixel |

In `kdmHashVerify` un hash diverso implica sicuramente un tile modificato (nessun
confronto necessario). Un hash uguale viene verificato con `CompareByte`: il
confronto completo avviene quindi solo dove serve. Gli *hint* di dirty region
forniti dai backend (DXGI, XDamage, push) limitano l'analisi ai tile interessati.
Ogni `FullScanInterval` frame gli hint vengono ignorati per sicurezza.

### 4.3 Regioni
`krsTiles` (A), `krsTileRuns` (B: run orizzontali fusi verticalmente),
`krsMergedRects` (C: fusione greedy guidata da un modello di costo
`costo = overhead_per_rettangolo + area × byte_per_pixel`). In più, oltre
`MaxRectsPerMonitor` si passa al bounding box. I rettangoli molto grandi vengono
divisi in bande (`MaxRectPixels`) per parallelizzare la codifica e restare sotto
la dimensione massima del messaggio.

### 4.4 Codec
Registry di classi (`TKSCodecClass`) identificate da un `CodecID` a 8 bit.
Encoder e decoder istanziano i codec **per worker e per monitor**, quindi anche
codec con stato (H.264/H.265/AV1, in futuro) possono essere aggiunti senza
modificare cattura e diff (`IsStateful` = codifica sequenziale per monitor).
La politica di selezione (`TKSCodecPolicy`) sceglie il codec per rettangolo:
predefinito, per piccole regioni, per contenuto "fotografico" (euristica sul
numero di colori) oppure tramite callback dell'applicazione.

### 4.5 Formato binario
Messaggi autocontenuti, little-endian, serializzati campo per campo (nessun
record Pascal trasmesso come blob), con magic, versione major/minor, lunghezza,
CRC32 del payload e lunghezze esplicite per ogni sotto-record (estensibilità
in avanti). Vedi `PROTOCOL.md`.

### 4.6 Sincronizzazione
Ogni frame ha `FrameID` progressivo, `BaseFrameID` (frame su cui si applica),
`ConfigID` (configurazione monitor), `StreamID` (istanza della sorgente),
`PartIndex/PartCount` (un frame può essere diviso in più messaggi).
Il ricevitore è una macchina a stati: `NoConfig → WaitingKeyFrame →
ReceivingKeyFrame → Synchronized ⇄ Desynchronized`. Qualunque discontinuità
(gap, StreamID/ConfigID diverso, dato non valido) porta in `Desynchronized` e
genera `OnSyncLost`: l'applicazione deve chiedere alla sorgente un
`ForceFullFrame` attraverso il proprio canale.

**Garanzie richieste al trasporto**: consegna dei messaggi integri e con i
confini preservati; per lo streaming incrementale anche **ordinata e affidabile**
(come TCP/QUIC stream). Su trasporti non affidabili la libreria rileva perdite,
duplicati e disordine e chiede la risincronizzazione, ma non li corregge.

### 4.7 Thread e backpressure
* Thread di cattura: cadenza a `FrameRate`, scrive nello *slot dell'ultimo frame*
  (doppio buffer). Se lo slot non è stato consumato viene sovrascritto e gli hint
  vengono uniti.
* Thread di elaborazione: diff, regioni, codifica (parallelizzata con
  `TKSWorkerPool` su `EncoderThreads` worker) e accodamento.
* Coda di uscita limitata (`MaxQueuedPackets`). `kbpCoalesce` (predefinito):
  se la coda è piena l'elaborazione aspetta e le modifiche si accumulano.
  `kbpDropAndResync`: la coda viene svuotata e viene prodotto un frame completo.
* I buffer (`TKSImage`, `TKSByteBuffer`, pacchetti) vengono riutilizzati.

### 4.8 Sicurezza del decoder
Tutto ciò che arriva dal canale è considerato non attendibile: limiti
configurabili (`TKSDecodeLimits`), aritmetica a 64 bit per area/offset, verifica
di ogni rettangolo rispetto al monitor, dimensione decompressa nota a priori,
CRC32, decodifica in buffer temporanei e applicazione atomica del messaggio.

## 5. API native per piattaforma

| SO | API primaria | Fallback | Stato in questa versione |
|---|---|---|---|
| Windows 10/11 | DXGI Desktop Duplication (`IDXGIOutputDuplication`) | GDI `BitBlt`+`GetDIBits`, `EnumDisplayMonitors` | GDI implementato (compilazione verificata, non eseguito). DXGI: non implementato |
| Linux X11 | MIT-SHM `XShmGetImage`, RandR 1.5 `XRRGetMonitors` | `XGetImage` | Implementato e testato |
| Linux Wayland | xdg-desktop-portal ScreenCast + PipeWire | – | Non implementato; usare il backend Push con un bridge nativo |
| macOS | ScreenCaptureKit (12.3+) | `CGDisplayCreateImage` (deprecato in 14) | Non implementato in Pascal; interfaccia Push + ABI C |
| Android | MediaProjection + ImageReader (Java/Kotlin) | – | Non implementato; interfaccia Push + ABI C/JNI |

## 6. Limitazioni FPC individuate
* FPC 3.2.2 non fornisce header Direct3D11/DXGI: vanno dichiarate a mano le
  interfacce COM. Senza una macchina Windows per l'esecuzione la loro
  realizzazione non può essere verificata ed è stata rimandata.
* ScreenCaptureKit è un'API Swift/Objective-C asincrona basata su block:
  FPC supporta Objective-C (`{$modeswitch objectivec2}`) ma non i block in modo
  completo; è più robusto un piccolo bridge Swift che chiama l'ABI C della libreria.
* MediaProjection richiede un'Activity, il consenso dell'utente e un servizio
  in foreground: va gestito dal codice Java/Kotlin, che passa i frame via JNI.
* Wayland non consente la cattura senza portale: serve D-Bus + PipeWire;
  il backend Push permette di integrare un'implementazione esterna.
