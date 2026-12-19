# API

Riferimento rapido; i commenti nelle unità sono la documentazione completa.

## Tipi principali (`KorgInputTypes`)

| Tipo | Descrizione |
|---|---|
| `TKIMouseEvent` (= `TMouseEvent`) | `EventType`, `X`, `Y`, `DeltaX`, `DeltaY`, `Button`, `WheelDelta`, `MonitorID`, `CoordSpace`, `Buttons`, `Modifiers`, `Timestamp`, `SequenceID` |
| `TKIKeyboardEvent` (= `TKeyboardEvent`) | `EventType`, `KeyCode` (HID), `ScanCode`, `VirtualKeyCode` (logico), `UnicodeCodePoint`, `Modifiers`, `IsExtended`, `IsRepeat`, `NativeCode`, `SourcePlatform`, `Timestamp`, `SequenceID` |
| `TKITextEvent` | `Text` (UTF-8), `Timestamp`, `SequenceID` |
| `TKIInputEvent` | `Kind` + i tre record |
| `TKIMonitorInfo` | come `TKSMonitorInfo` + rettangolo logico |
| `TKIKeyboardMode` | `kkmPhysical`, `kkmText` |
| `TKICoordSpace` | `kcsVirtual`, `kcsMonitor`, `kcsNormalized` |

Costruttori: `KIMouseEvent`, `KIKeyEvent` (KorgInputKeyboard),
`KIMouseInputEvent`, `KIKeyInputEvent`, `KITextInputEvent` (KorgInputEvents),
`KIClickSequence`, `KIWheelEvent` (KorgInputMouse), `KIMonitor`.

## TKorgInputSender

| Metodo / proprietà | |
|---|---|
| `NewSession([ID])`, `SessionID` | nuova sessione (ID casuale), sequenze azzerate |
| `ApplyMonitorConfig(Bytes)`, `SetRemoteMonitors`, `ProcessMessage(Bytes)` | layout remoto / messaggi dal receiver |
| `Coordinates`, `View` | layout remoto, geometria del viewer (`TKISurfaceView`) |
| `MouseMoveSurface`, `MouseButtonSurface` | input del viewer |
| `MouseMoveTo`, `MouseMoveOnMonitor`, `MouseMoveRelative`, `MouseButton`, `MouseWheel`, `Click` | coordinate remote |
| `KeyDown`, `KeyUp`, `SendKey`, `SendText`, `SendShortcut` | tastiera |
| `KeyboardMode`, `ForwardAltGr` | modalità |
| `SendEvent`, `ReleaseAll`, `EndSession`, `RequestMonitorConfig`, `SendStateSync`, `Flush`, `Tick` | controllo |
| `StartCapture`, `StopCapture`, `CaptureMapping`, `LocalCoordinates` | cattura globale |
| `OnPacket` / `PopPacket`, `QueuedPackets`, `MaxQueuedPackets` | uscita |
| `MoveCoalesceUs`, `MaxBatch`, `StateSyncIntervalMs`, `WithCRC`, `Enabled`, `Statistics` | opzioni |

## TKorgInputReceiver

| Metodo / proprietà | |
|---|---|
| `Create(Backend = nil, OwnsBackend)`, `Initialize` | backend nativo migliore se nil |
| `RefreshMonitors`, `SetMonitors`, `BuildMonitorConfigMessage`, `Coordinates` | layout locale |
| `OpenSession`, `CloseSession`, `SessionOpen`, `CurrentSession`, `AutoOpenSession` | sessioni |
| `ProcessMessage(Bytes)` → `TKIProcessResult` | applica un messaggio, mai eccezioni |
| `ReleaseAll`, `Pause`, `Resume`, `Paused`, `Tick` | stato e watchdog |
| `Policy` (`TKISecurityPolicy`) | permessi, scorciatoie, monitor, rate, replay |
| `KeyboardMode`, `AcceptModeFromSender`, `StuckTimeoutMs`, `IdleTimeoutMs`, `SyncLocks`, `ClampToDesktop`, `RejectStaleCoordinates`, `DecodeLimits`, `ValidationLimits` | opzioni |
| `OnPacket`, `OnEventApplied`, `OnEventRejected`, `OnMessageRejected`, `OnSessionChanged`, `Statistics`, `State`, `Backend` | osservazione |

`InjectShortcut(Modifiers, KeyCode): Boolean` (aggiunta per Korg Remote 0.13.0)
preme e rilascia una combinazione su richiesta dell'applicazione, non di un
messaggio del mittente. Vale lo stesso permesso della tastiera; prima rilascia
ciò che l'utente remoto tiene premuto. `False` se ora non è permesso o se il
sistema rifiuta.

## TKorgInputCoordinates

`SetMonitors`, `VirtualBounds`, `LogicalVirtualBounds`, `MonitorAt`,
`NearestMonitor`, `ClampToDesktop`, `VirtualToMonitor`, `MonitorToVirtual`,
`NormalizedToVirtual`, `VirtualToNormalized`, `ResolveToVirtual`,
`PhysicalToLogical`, `LogicalToPhysical`, `SurfaceToVirtual`,
`VirtualToSurface`; funzioni `KIRotateToDesktop`, `KIRotateToNative`,
`KIRotateDelta`, `KIValidateMonitors`, `KIMakeIDsUnique`.

## Tastiera (`KorgInputKeyboard`)

Costanti `KIK_*` (HID), `KIFindKey`, `KIKeyName`, `KIKeyFromName`,
`KIKeyTo/FromScanCode`, `KIKeyTo/FromEvdev`, `KIKeyTo/FromMacVK`,
`KIKeyTo/FromAndroid`, `KIKeyTo/FromWinVK`, `KIKeyFromVirtualKeyUS`,
`KIModifierOfKey`, `KIKeyOfModifier`, `KIHasShortcutModifier`,
`KILogicalNamed`, `KILogicalIsChar`, `KIDefaultLogicalKey`, `KIUSKeyForChar`.

## Backend (`KorgInputManager`, `KorgInputPlatform`, `KorgInputExternal`)

`KICreateInjectBackend([nome])`, `KICreateCaptureBackend([nome])`,
`TKorgInputManager.RegisterInject/RegisterCapture/InjectBackends/CaptureBackends`,
`KIDescribeBackends`, `KICurrentPlatform`, `TKIRecordingInjectBackend`,
`KISetExternalCallbacks`, `TKIExternalInjectBackend`.
Nomi: `x11`, `sendinput`, `lowlevelhook`, `quartz`, `external`, `recording`.

## LCL (`KorgInputLCL`)

`TKorgInputLCLAdapter.Create(Sender, Control)`: `UpdateView`, `SetSource`,
`MouseMove`, `MouseDown`, `MouseUp`, `MouseWheel`, `KeyDown`, `KeyUp`,
`UTF8KeyPress`, `FocusLost`, `ConsumeKeys`, `Fit`.
