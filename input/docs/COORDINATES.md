# Coordinate e multi-monitor

Implementazione: `TKorgInputCoordinates` (`src/core/KorgInputCoordinates.pas`).

## 1. Modello condiviso con KorgScreenLibrary

Le due librerie usano **lo stesso modello e lo stesso formato dati**, senza
duplicare la gestione dei monitor:

* `TKIMonitorInfo` ha gli stessi campi di `TKSMonitorInfo` (ID, nome,
  posizione, dimensione, profondità, primario, orientamento, scala) più un
  rettangolo *logico* opzionale.
* Gli ID dei monitor sono calcolati con lo stesso algoritmo (FNV-1a di
  `'x11:' + nome RandR`, `'gdi:' + nome interfaccia`, poi
  `KIMakeIDsUnique` ≡ `KSMakeIDsUnique`): un evento con `MonitorID` si
  riferisce allo stesso monitor delle immagini di KorgScreen.
* `ConfigID` ha lo stesso significato (generazione del layout).
* Il record monitor del messaggio MonitorConfig è identico byte per byte a
  quello di KorgScreen v1.0, con un'estensione in coda.
* `KorgInputScreenBridge` (src/integration, fuori dal package) converte
  `TKSMonitorInfo`/`TKSMonitorLayout` ↔ `TKIMonitorInfo`/`TKorgInputCoordinates`.

Un'applicazione che riceve già il MonitorConfig di KorgScreen può quindi
configurare il sender con `KIAssignLayout(Sender.Coordinates, Layout)` oppure
`Sender.SetRemoteMonitors(KIFromKSMonitors(...), ConfigID)`.

## 2. Spazi di coordinate

| Spazio | Descrizione | Uso |
|---|---|---|
| **Virtuale** (`kcsVirtual`) | pixel fisici del desktop virtuale del computer controllato; origine dell'OS, coordinate negative ammesse | predefinito degli eventi, spazio delle immagini KorgScreen |
| **Locale al monitor** (`kcsMonitor`) | pixel fisici dall'angolo del monitor `MonitorID` | resiste allo spostamento dei monitor |
| **Normalizzato** (`kcsNormalized`) | 0..65535 sul monitor (o sull'intero desktop con `MonitorID = 0`) | resiste anche ai cambi di risoluzione; cattura globale |
| **Logico** | punti / DIP dell'OS, per monitor | API che lavorano in punti (macOS Quartz, Android dp) |
| **Superficie** | pixel del controllo che mostra il desktop remoto | click sul viewer |

Nessuna ipotesi su: risoluzioni uguali, primario in (0,0), disposizione
orizzontale, numero di monitor uguale sui due computer. Le lacune fra monitor
(layout non rettangolari) sono gestite: un punto nel vuoto viene portato sul
bordo del monitor più vicino (`ClampToDesktop`), o rifiutato se
`Receiver.ClampToDesktop = False`.

## 3. Dal click sul viewer al pixel remoto

```
evento LCL (X, Y nel controllo)
  → × InputScale (punti → pixel del controllo, es. Retina)
  → DestRect di TKISurfaceView (fit con letterbox / stretch / zoom+scroll)
  → Source (rettangolo del desktop remoto disegnato: intero desktop o un monitor)
  → coordinate VIRTUALI remote (pixel fisici)
```

* `TKISurfaceView.Make(Source, ViewW, ViewH, ksfFit)` descrive come il
  viewer disegna il desktop remoto; è lo stesso calcolo da usare per disegnare
  l'immagine di KorgScreen, così click e immagine coincidono al pixel.
* I click nelle bande nere (letterbox) sono ignorati; un rilascio di pulsante
  viene inviato comunque (un trascinamento che termina fuori dall'immagine non
  lascia il pulsante premuto).
* `VirtualToSurface` fa il calcolo inverso (cursore remoto, evidenziazioni).

## 4. DPI e scale factor

Le coordinate trasportate sono sempre **fisiche**. Ogni backend converte verso
ciò che la sua API richiede:

* **Windows**: processo *per-monitor DPI aware* (manifest PerMonitorV2 negli
  esempi, oppure `KIEnableDpiAwareness`): le coordinate di SendInput e degli
  hook sono fisiche. `SendInput` assoluto usa la normalizzazione esatta del
  desktop virtuale (nessun errore di un pixel).
* **X11**: le coordinate root sono fisiche e coincidono con quelle RandR.
* **macOS**: Quartz usa punti. Il backend espone un desktop fisico in cui ogni
  monitor sta in `Position = OrigineLogica × ScalaMassima` (nessuna
  sovrapposizione con scale miste) e trasmette il rettangolo logico, così
  `PhysicalToLogical` / `LogicalToPhysical` sono esatti.
* Monitor con scale diverse: la conversione fisico ↔ logico è per monitor.

## 5. Orientamento

Larghezza e altezza dei monitor sono già *dopo* la rotazione (come in
KorgScreen) e tutte le API di iniezione lavorano nello spazio ruotato: per mouse
e tastiera l'orientamento non richiede conversioni. Per dispositivi che
riportano coordinate del pannello non ruotato (digitizer touch, alcuni tablet)
sono disponibili `KIRotateToDesktop`, `KIRotateToNative`, `KIRotateDelta`.

## 6. Cambi di configurazione

1. Il controllato rileva il cambio (`Receiver.RefreshMonitors`, da chiamare
   periodicamente) → `ConfigID + 1` → invia un MonitorConfig.
2. Gli spostamenti `kcsVirtual` che arrivano con un `ConfigID` vecchio sono
   rifiutati (`krrStaleConfig`) e provocano l'invio del nuovo MonitorConfig
   (una sola volta per configurazione).
3. Gli eventi `kcsMonitor` / `kcsNormalized` vengono comunque risolti con il
   layout corrente.
4. Il controllante può chiedere il layout in qualsiasi momento
   (`Sender.RequestMonitorConfig`).
