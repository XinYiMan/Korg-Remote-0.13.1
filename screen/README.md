# KorgScreenLibrary

Motore grafico per desktop remoto in **Free Pascal / Lazarus**: acquisisce uno
o più monitor, li divide in tile, rileva le sole porzioni modificate, le
codifica in messaggi binari indipendenti dal trasporto e ricostruisce il
desktop dal lato destinatario. Sarà il motore grafico di *Korg Remote*.

La libreria **non contiene codice di rete**: produce e consuma buffer di byte
che una libreria di comunicazione esterna trasporta.

```
SORGENTE      Desktop → Cattura → Tile → Diff → Regioni → Encoder → messaggi (TBytes)
TRASPORTO     messaggi → libreria di comunicazione esterna → messaggi
DESTINATARIO  messaggi → Decoder (validazione) → Ricostruzione → monitor / desktop virtuale
```

## Stato

| Componente | Stato |
|---|---|
| Core: tipi, monitor, tile, diff, regioni, protocollo, encoder/decoder, ricostruzione | completo, testato |
| Multithreading (cattura, elaborazione, worker pool), buffer riutilizzabili, backpressure | completo, testato |
| Codec: Raw, Zlib (puro Pascal), Zstd (opzionale, dinamico), PNG, JPEG | completo, testato |
| Backend Linux X11 (MIT-SHM + RandR) | completo, testato su X11 reale |
| Backend Windows GDI | implementato, **compilato per Win64 ma non eseguito** |
| Windows DXGI, Linux Wayland, macOS, Android | **non implementati**: interfaccia `push` + ABI C pronta per bridge nativi |
| Package Lazarus (`KorgScreenLibrary.lpk`, `KorgScreenLibraryLCL.lpk`) | compilati con lazbuild 3.0 |
| Libreria condivisa con ABI C (`lib/`) | compilata (Linux, Win64), testata da C |
| Esempi: CaptureDemo, ReceiverDemo, MultiMonitorDemo, ConsoleBench | compilati ed eseguiti su Linux/X11 |
| Test automatici | 87 test, tutti superati (anche con range/overflow check e heaptrc: 0 leak) |

Dettagli e limitazioni per piattaforma: [docs/PLATFORMS.md](docs/PLATFORMS.md).

## Uso rapido

```pascal
uses KorgScreenTypes, KorgScreenManager, KorgScreenReceiver, KorgScreenPlatform;

Mgr := TKorgScreenManager.Create;
Mgr.Initialize;                     // miglior backend del SO (x11, gdi, ...)
Mgr.StartCapture;
...
if Mgr.GetNextUpdate(Packet, 100) then
begin
  MyTransport.Send(Packet.Data, Packet.Size);   // libreria esterna
  Mgr.ReleasePacket(Packet);
end;

// destinatario
Recv := TKorgScreenReceiver.Create;
Recv.Initialize;
Recv.OnSyncLost := @AskSourceForKeyFrame;       // → Mgr.ForceFullFrame dall'altra parte
Recv.ApplyUpdate(ReceivedBytes);
Recv.GetVirtualDesktopImage(Img);               // TKSImage BGRA32
```

API completa: [docs/API.md](docs/API.md) · formato binario:
[docs/PROTOCOL.md](docs/PROTOCOL.md) · architettura:
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · compilazione:
[docs/BUILDING.md](docs/BUILDING.md).

## Compilazione

```sh
./build.sh                       # test + libreria + esempi (Linux)
tests/build.sh                   # solo test automatici
```

In Lazarus: aprire e compilare `KorgScreenLibrary.lpk` (e
`KorgScreenLibraryLCL.lpk` per le applicazioni LCL), poi gli `.lpi` in
`examples/`.

## Struttura

```
src/KorgScreen.inc          opzioni comuni di compilazione
src/core/                   motore (nessuna dipendenza LCL)
src/codecs/                 Raw, Zlib, Zstd, PNG/JPEG
src/utils/                  CRC/hash, memoria, statistiche
src/platform/               selezione backend + linux/ (X11), windows/ (GDI), external/ (bridge)
src/lcl/                    conversione TKSImage <-> TBitmap (package separato)
lib/                        libreria condivisa, header C, test C
examples/                   CaptureDemo, ReceiverDemo, MultiMonitorDemo, ConsoleBench, common/
tests/                      test fpcunit
docs/                       documentazione tecnica
```

## Esempi

* **CaptureDemo** – cattura locale, elenco monitor, scelta monitor / dimensione
  tile / FPS / codec / strategia, regioni modificate evidenziate, statistiche.
  `--autostart` avvia subito la cattura.
* **ReceiverDemo** – destinatario alimentato da un trasporto simulato
  (in memoria con perdita configurabile, oppure file `.ksrs` registrato);
  verifica pixel per pixel della ricostruzione con la sorgente sintetica;
  richiesta automatica di key frame dopo una perdita di sincronizzazione.
  `--selftest` esegue 150 frame con il 10 % di perdite e stampa il risultato
  (ultima esecuzione: 123 frame verificati identici, 0 differenze, 14 risincronizzazioni).
* **MultiMonitorDemo** – disposizione geometrica dei monitor (coordinate
  negative, monitor verticale), superficie virtuale ricostruita, monitor
  modificati evidenziati. `--synthetic` usa un layout a 3 monitor.
* **ConsoleBench** – benchmark senza interfaccia sul desktop reale o sintetico.

## Prestazioni misurate

Linux x86_64, 4 core, iGPU, monitor 2304×1440 (13,3 MB per frame BGRA),
tile 64×64, zstd livello 1, `kdmHashVerify`:

| Fase | Tempo medio |
|---|---|
| Cattura X11 (MIT-SHM) | ≈ 8,5 ms |
| Diff (hash + verifica pixel, 828 tile, 4 thread) | ≈ 7–8 ms (incl. key frame) |
| Codifica | ≈ 6 ms (media che include i key frame) |
| Decodifica + applicazione | ≈ 3 ms |
| Key frame del desktop reale | ≈ 260 KB (rapporto ≈ 47:1) |

La pipeline sincrona (`CaptureOnce`) gira a ≈ 50 fps; con i thread,
cattura ed elaborazione si sovrappongono. L'obiettivo di 30 fps è raggiunto,
60 fps dipende dalla risoluzione e dal backend.

## Sicurezza

Tutti i dati in ingresso al destinatario sono trattati come non attendibili:
limiti configurabili (`TKSDecodeLimits`), aritmetica a 64 bit, CRC-32,
dimensione decompressa nota a priori, decodifica in buffer separati e
applicazione atomica. I test includono messaggi troncati a ogni lunghezza,
3000 corruzioni casuali senza CRC, dati spazzatura e rettangoli fuori dai limiti.
La libreria non gestisce né memorizza credenziali o dati di connessione.

## Licenza

MIT – Copyright (c) 2026 Sammarco Francesco. Testo completo in [`LICENSE`](LICENSE).
