# Backend nativi esterni (macOS, Android, Wayland)

Dove la cattura non è realizzabile in Free Pascal, il codice nativo della
piattaforma cattura i frame e li consegna alla libreria tramite il backend
**push** (`TKSPushCaptureBackend`), direttamente in Pascal oppure attraverso
l'ABI C della libreria condivisa (`lib/include/korgscreen.h`).

> **Stato:** l'interfaccia push e l'ABI C sono implementate e testate
> (`lib/test/ctest.c`). I bridge descritti qui sotto **non sono implementati**:
> gli schemi indicano il punto di aggancio, non codice verificato.

## Contratto

1. Creare la sorgente con i monitor conosciuti:
   `ks_source_create("push", monitors, count, &src)`.
2. Per ogni frame ricevuto dal sistema:
   `ks_source_push_frame(src, monitor_id, data, width, height, stride, format)`.
   La funzione copia i dati (il buffer può essere restituito al sistema subito
   dopo) ed è thread-safe. Se la dimensione cambia, la libreria emette una
   nuova configurazione e un key frame.
3. Avviare l'elaborazione con `ks_source_start(src)` (thread interni) oppure
   chiamare `ks_source_capture_once(src)` dopo ogni push.
4. Leggere i messaggi con `ks_source_next_update` e consegnarli al trasporto.

## Android (MediaProjection) – schema

```kotlin
// Activity: consenso dell'utente
startActivityForResult(projectionManager.createScreenCaptureIntent(), REQ)
// Foreground service (type="mediaProjection"):
val reader = ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 2)
projection.createVirtualDisplay("korg", w, h, dpi, 0, reader.surface, null, null)
reader.setOnImageAvailableListener({ r ->
    r.acquireLatestImage()?.use { img ->
        val p = img.planes[0]
        KorgNative.push(monitorId, p.buffer, img.width, img.height, p.rowStride)
    }
}, handler)
```

```c
// JNI (C) -> ABI della libreria
JNIEXPORT void JNICALL Java_KorgNative_push(JNIEnv *env, jclass c, jint id,
        jobject buf, jint w, jint h, jint stride) {
    void *data = (*env)->GetDirectBufferAddress(env, buf);
    ks_source_push_frame(g_source, (uint32_t)id, data, w, h, stride, KS_PIXEL_RGBA32);
}
```

Attenzione: `pixelStride` deve essere 4; `rowStride` può superare `4*width`.

## macOS (ScreenCaptureKit) – schema

```swift
let cfg = SCStreamConfiguration()
cfg.pixelFormat = kCVPixelFormatType_32BGRA
cfg.width = display.width; cfg.height = display.height
let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []),
                      configuration: cfg, delegate: nil)
try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)
// SCStreamOutput:
func stream(_ s: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of t: SCStreamOutputType) {
    guard let px = sb.imageBuffer else { return }
    CVPixelBufferLockBaseAddress(px, .readOnly)
    ks_source_push_frame(source, displayID, CVPixelBufferGetBaseAddress(px),
        Int32(CVPixelBufferGetWidth(px)), Int32(CVPixelBufferGetHeight(px)),
        Int32(CVPixelBufferGetBytesPerRow(px)), KS_PIXEL_BGRA32)
    CVPixelBufferUnlockBaseAddress(px, .readOnly)
}
```

ID monitor consigliato: `CGDirectDisplayID` (stabile finché il monitor resta
collegato) oppure l'UUID di `CGDisplayCreateUUIDFromDisplayID` passato a un hash.

## Wayland (xdg-desktop-portal + PipeWire) – schema

1. D-Bus `org.freedesktop.portal.ScreenCast`: `CreateSession`,
   `SelectSources` (types = MONITOR, multiple = true), `Start` → l'utente
   autorizza; si ottengono i nodi PipeWire e le loro posizioni/dimensioni.
2. `OpenPipeWireRemote` → file descriptor; `pw_stream` con formato
   `SPA_VIDEO_FORMAT_BGRx`.
3. Nel callback `process`: `ks_source_push_frame(..., KS_PIXEL_BGRA32)` con lo
   stride del `spa_buffer`. I metadati `SPA_META_VideoDamage` possono diventare
   hint di modifica (estensione futura del backend push).
