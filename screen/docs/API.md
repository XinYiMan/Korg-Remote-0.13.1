# API pubblica

Due classi coprono l'uso normale: `TKorgScreenManager` (sorgente) e
`TKorgScreenReceiver` (destinatario). Gli stadi interni sono utilizzabili
singolarmente per casi avanzati (vedi in fondo). ABI C: `lib/include/korgscreen.h`.

## Esempio completo (sorgente e destinatario nello stesso processo)

```pascal
uses
  KorgScreenTypes, KorgScreenBuffer, KorgScreenManager, KorgScreenReceiver,
  KorgScreenPlatform;   // registra i backend nativi del SO

var
  Mgr: TKorgScreenManager;
  Recv: TKorgScreenReceiver;
  P: TKSPacket;
  Img: TKSImage;
begin
  Mgr := TKorgScreenManager.Create;
  Recv := TKorgScreenReceiver.Create;
  Img := TKSImage.Create;
  try
    if not Mgr.Initialize then             // miglior backend disponibile
      raise Exception.Create(Mgr.LastError);
    Mgr.SetFrameRate(30);
    Mgr.SetTileSize(64);
    Mgr.StartCapture;                      // thread di cattura ed elaborazione
    Recv.Initialize;
    while Running do
      if Mgr.GetNextUpdate(P, 100) then    // attende fino a 100 ms
      begin
        { --- qui il trasporto esterno spedisce P.Data[0..P.Size-1] --- }
        Recv.ApplyUpdate(P.Memory, P.Size);
        Mgr.ReleasePacket(P);
        Recv.GetVirtualDesktopImage(Img);  // desktop ricostruito
      end;
    Mgr.StopCapture;
  finally
    Img.Free; Recv.Free; Mgr.Free;
  end;
end;
```

## TKorgScreenManager (`KorgScreenManager`)

| Metodo | Descrizione |
|---|---|
| `Initialize(BackendName = '')` | apre il backend indicato (`'x11'`, `'gdi'`, `'image'`, `'push'`) o il migliore disponibile; accoda il messaggio di configurazione. `False` + `LastError` se fallisce |
| `Initialize(Backend, AOwns)` | usa un backend creato dall'applicazione (es. `TKSImageCaptureBackend`, `TKSPushCaptureBackend`) |
| `StartCapture` / `StopCapture` | avvia/ferma i thread |
| `PauseCapture` / `ResumeCapture` | sospende la cattura (i thread restano vivi) |
| `CaptureOnce` | un passo sincrono (cattura + elaborazione) senza thread |
| `SetFrameRate(fps)` | 0,1 … 240 |
| `SetTileSize(n)` / `SetTileSize(w, h)` | 16/32/64/128 o personalizzata (8 … 1024); forza un key frame |
| `SetCaptureQuality(q)` | 1 … 100, codec lossy |
| `SetCompression(codec, level)` | codec predefinito (`KS_CODEC_*`) e livello |
| `SetCodecPolicy(policy)` | politica completa (`TKSCodecPolicy`) |
| `SetRegionStrategy(s)` | `krsTiles`, `krsTileRuns`, `krsMergedRects` |
| `SetDiffMode(m)` | `kdmHashOnly`, `kdmHashVerify` (predefinito), `kdmDirectCompare` |
| `SetOptions(o)` / `GetOptions` | tutte le opzioni (`TKSProcessorOptions`) |
| `SetMonitor(id)` / `SetMonitors(ids)` | monitor trasmessi (0 / vuoto = tutti) |
| `GetMonitors` | monitor del backend (`TKSMonitorInfoArray`) |
| `GetTransmittedMonitors` | monitor nella configurazione trasmessa |
| `GetNextUpdate(out P, timeoutMs)` | prossimo messaggio per il trasporto |
| `ReleasePacket(P)` | restituisce il pacchetto al pool (riuso della memoria) |
| `ForceFullFrame` | il prossimo frame è un key frame (`kfkSync`) |
| `ResendConfiguration` | riemette configurazione + key frame (nuovo destinatario) |
| `CaptureRegion(R, Dst)` | cattura sincrona di un rettangolo del desktop virtuale |
| `GetStatistics` | `TKSSourceStatistics` |
| `LastFrameID` | ultimo FrameID emesso |
| `Shutdown` | ferma tutto e chiude il backend (chiamato anche dal distruttore) |

Proprietà (da impostare prima di `Initialize` dove indicato): `EncoderThreads`
(-1 = automatico; prima di Initialize), `MaxQueuedPackets` (64),
`Backpressure` (`kbpCoalesce` | `kbpDropAndResync`), `LayoutCheckIntervalMs`
(1000), `EventMode` (`kemWorkerThread` | `kemMainThread`).

Eventi: `OnUpdateAvailable`, `OnMonitorConfigChanged`, `OnCaptureError`.
Con `kemWorkerThread` sono chiamati dai thread della libreria; con
`kemMainThread` sono accodati con `TThread.Queue` (applicazioni LCL: arrivano
nel thread principale).

## TKorgScreenReceiver (`KorgScreenReceiver`)

| Metodo | Descrizione |
|---|---|
| `Initialize(threads = -1)` | crea il decoder (thread di decodifica paralleli) |
| `SetMonitorConfiguration(monitors)` | configurazione locale (se trasportata altrimenti) |
| `ApplyUpdate(data, size)` / `ApplyUpdate(bytes)` | applica un messaggio → `TKSApplyResult` |
| `ApplyFrame(array of TBytes)` | applica in ordine più messaggi |
| `GetMonitorImage(id, Dst)` | copia di un monitor |
| `GetVirtualDesktopImage(Dst[, out OX, OY])` | tutti i monitor nelle posizioni originali; OX/OY = coordinate virtuali dell'angolo (0,0) di Dst |
| `GetMonitors` | configurazione corrente |
| `MonitorChanged(id)`, `LastFrameRects(id)` | modifiche dell'ultimo frame completato |
| `Reset` | pulisce le superfici e attende un key frame |
| `Lock` / `SurfaceUnlocked(id)` / `Unlock` | accesso diretto senza copia |
| `GetStatistics` | `TKSReceiverStatistics` |
| `State`, `NeedKeyFrame`, `Limits`, `LastError` | stato di sincronizzazione e limiti |

`TKSApplyResult`: `karApplied`, `karFrameCompleted`, `karConfigApplied`,
`karDuplicate`, `karIgnored`, `karNeedKeyFrame`, `karInvalid`.

Eventi (chiamati in modo sincrono dal thread che invoca `ApplyUpdate`, fuori
dal lock interno): `OnMonitorConfigChanged`, `OnFrameCompleted`,
`OnSyncLost` (chiedere alla sorgente `ForceFullFrame`), `OnDecodeError`.

## Immagini (`TKSImage`, `KorgScreenBuffer`)

BGRA32 (byte B,G,R,A, alpha 255), righe a `Stride` byte (allineate a 64).
`Width`, `Height`, `Stride`, `Data`, `ScanLine(y)`, `PixelPtr(x, y)`,
`GetPixel/SetPixel` ($AARRGGBB indipendente dall'endianness),
`CopyRectFrom`, `FillRect`, `SameContent`, `FirstDifference`.

Lazarus: il package opzionale `KorgScreenLibraryLCL` fornisce
`KSImageToBitmap`, `KSImageRectToBitmap`, `KSBitmapToImage`, `KSDrawImage`.

File: `KorgScreenImageIO` – `KSLoadImageFile` (PNG/BMP/JPEG/PPM/TGA),
`KSSaveImageFile` (PNG/BMP).

## Monitor (`TKSMonitorInfo`)

`MonitorID` (stabile, ≠ 0), `Name`, `Width`, `Height`, `PositionX/Y` (anche
negative), `BitsPerPixel`, `Primary`, `Orientation`, `ScaleFactor`.
`TKSMonitorLayout` calcola `VirtualBounds`; `KSCompareLayouts` riporta i
cambiamenti (aggiunta, rimozione, risoluzione, posizione, orientamento...).

## Livelli inferiori

| Unit | Classe / funzione | Uso |
|---|---|---|
| `KorgScreenProcessor` | `TKSFrameProcessor`, `TKSCapturedFrame` | pipeline sorgente sincrona (diff + regioni + encoder) senza thread né backend |
| `KorgScreenEncoder` | `TKSFrameEncoder.EncodeFrame`, `EncodeMonitorConfig`, `TKSCodecPolicy` | serializzazione di regioni arbitrarie |
| `KorgScreenDecoder` | `TKSFrameDecoder.DecodeMessage` | parsing + validazione + decompressione |
| `KorgScreenReconstructor` | `TKSReconstructor` | superfici e macchina a stati |
| `KorgScreenProtocol` | `KSSerializeUpdate`, `KSDeserializeUpdate`, `KSSerializeFrameHeader`, `KSReadEnvelope`, `KSPeekMessageSize` | formato binario |
| `KorgScreenDiff` | `TKSDiffEngine` | rilevamento modifiche per tile |
| `KorgScreenRegions` | `KSBuildRegions`, `KSSplitLargeRects` | strategie A/B/C |
| `KorgScreenTiles` | `TKSTileGrid`, `TKSTileID` | griglia e bordi |
| `KorgScreenCodec` | `TKSCodec`, `KSRegisterCodec` | aggiunta di nuovi codec |
| `KorgScreenCapture` | `TKSCaptureBackend`, `KSRegisterBackend` | aggiunta di nuovi backend |

### Aggiungere un codec

```pascal
type
  TMyCodec = class(TKSCodec)
    class function CodecID: TKSCodecID; override;   // 128..254 per codec privati
    class function CodecName: string; override;
    function Encode(Src: TKSImage; const R: TKSRect; Output: TKSByteBuffer;
      out Format: TKSPixelFormat): Boolean; override;
    procedure Decode(Data: PByte; DataSize: PtrInt; Format: TKSPixelFormat;
      Dst: TKSImage); override;   // deve validare tutto e sollevare EKSInvalidData
  end;
initialization
  KSRegisterCodec(TMyCodec);
```

### Aggiungere un backend

Derivare `TKSCaptureBackend`, implementare `BackendName`, `IsSupported`,
`GetMonitors`, `CaptureMonitor` (immagine completa BGRA32 con alpha 255;
hint opzionali) e registrarlo con `KSRegisterBackend(Classe, Priorità)`.
