# KorgInputLibrary – Formato binario v1.0

Riferimento normativo per chi implementa un trasporto o un decoder
alternativo. Implementazione: `src/core/KorgInputProtocol.pas` (costanti,
record), `src/core/KorgInputSerializer.pas` (codifica / decodifica).

## 1. Principi

* Ogni buffer è un **messaggio autocontenuto**: il trasporto lo consegna
  intatto (stessi byte, stessi confini).
* Interi **little-endian**, scritti byte per byte; con segno in complemento a
  due. Nessun record Pascal è trasmesso così com'è.
* Stringhe: `u16 lunghezza` + byte UTF-8 senza terminatore.
* Ogni sotto-record variabile porta la propria lunghezza: le versioni *minor*
  successive possono aggiungere campi in coda, un decoder legge quelli che
  conosce e salta il resto. Eventi di tipo sconosciuto vengono saltati.
* Versione **major** diversa da 1 → messaggio rifiutato.
* Stesse convenzioni di KorgScreenLibrary (envelope a 16 byte, CRC-32 IEEE).

## 2. Envelope (16 byte)

| Offset | Tipo | Campo | Note |
|---|---|---|---|
| 0 | 4×u8 | Magic | `4B 49 4E 50` ("KINP") |
| 4 | u8 | VersionMajor | 1 |
| 5 | u8 | VersionMinor | 0 |
| 6 | u8 | MessageType | 1 MonitorConfig, 2 Events, 3 StateSync, 4 Control |
| 7 | u8 | Flags | bit0 = CRC presente |
| 8 | u32 | PayloadLength | deve coincidere con i byte che seguono |
| 12 | u32 | PayloadCRC | CRC-32 IEEE (poly `EDB88320`) del payload; 0 se bit0 = 0 |

`KIPeekMessageSize` restituisce `16 + PayloadLength` leggendo solo l'envelope
(utile per trasporti a flusso di byte).

## 3. MonitorConfig (tipo 1, controllato → controllante)

```
u64  SessionID
u32  ConfigID        generazione del layout (incrementa a ogni cambio)
u16  Count
Count × {
  u16  RecLen        lunghezza del record che segue
  --- identico al record monitor di KorgScreenLibrary v1.0 ---
  u32  MonitorID     ≠ 0, univoco, stabile (stesso valore di KorgScreen)
  i32  X, i32 Y      posizione nel desktop virtuale fisico (anche negativa)
  u32  Width, Height pixel fisici (dopo la rotazione)
  u8   BitsPerPixel
  u8   Flags         bit0 = primario
  u8   Orientation   0=0°, 1=90°, 2=180°, 3=270°
  u8   Reserved
  u32  Scale×1000    0 = sconosciuto (1.0)
  u16  NameLen + NameLen byte UTF-8 (max 255)
  --- estensione KorgInput (16 byte) ---
  i32  LogicalX, i32 LogicalY
  u32  LogicalWidth, LogicalHeight   0 = sconosciuto (derivato da Scale)
  ...  campi futuri (ignorati)
}
```

Il record è leggibile dal parser di KorgScreen (verificato dal test
`TTestScreenBridge.TestMonitorRecordReadableByKorgScreen`).

## 4. Events (tipo 2, controllante → controllato)

```
u64  SessionID
u32  ConfigID        layout a cui si riferiscono le coordinate kcsVirtual (0 = qualsiasi)
u16  Count
Count × { u8 Kind; u16 BodyLen; BodyLen byte }
```

### 4.1 Mouse (Kind = 1, BodyLen ≥ 48)

```
u8   EventType   1 Move, 2 MoveRelative, 3 ButtonDown, 4 ButtonUp, 5 Wheel, 6 HWheel
u8   Button      0 none, 1 left, 2 right, 3 middle, 4 X1 (indietro), 5 X2 (avanti)
u8   CoordSpace  0 virtuale, 1 locale al monitor, 2 normalizzato 0..65535
u8   Buttons     bitmask dei pulsanti premuti (bit n-1 = pulsante n), informativo
u16  Modifiers   bitmask TKIModifier, informativo
u16  Reserved
u64  SequenceID
u64  Timestamp   µs dell'orologio monotono del mittente
i32  X, i32 Y
i32  DeltaX, i32 DeltaY      MoveRelative
i32  WheelDelta              120 = una tacca; positivo = su / destra
u32  MonitorID
```

### 4.2 Tastiera (Kind = 2, BodyLen ≥ 44)

```
u8   EventType   1 KeyDown, 2 KeyUp
u8   Flags       bit0 IsExtended, bit1 IsRepeat
u16  Modifiers   bitmask (vedi §7)
u8   SourcePlatform  0 unknown, 1 windows, 2 x11, 3 wayland, 4 macos, 5 android, 6 application
u8×3 Reserved
u64  SequenceID
u64  Timestamp
u32  KeyCode           tasto FISICO: usage HID USB (pagina<<16 | usage)
u32  ScanCode          set-1 PC/AT in notazione Windows ($E0xx = esteso)
u32  VirtualKeyCode    tasto LOGICO (vedi docs/KEYBOARD.md)
u32  UnicodeCodePoint  carattere prodotto, 0 = nessuno
u32  NativeCode        codice nativo del mittente (informativo)
```

### 4.3 Testo (Kind = 3, BodyLen ≥ 20)

```
u8   Flags, u8 Reserved
u64  SequenceID
u64  Timestamp
u16  Len + Len byte UTF-8 (qualsiasi sequenza Unicode; max MaxTextBytes)
```

## 5. StateSync (tipo 3, controllante → controllato)

```
u64  SessionID
u64  SequenceID
u64  Timestamp
u8   Buttons      pulsanti premuti
u8   Reserved
u16  Modifiers    inclusi i lock (Caps/Num/Scroll)
u16  Count
Count × u32 KeyCode   tasti fisici premuti
```

Il destinatario rilascia ogni tasto / pulsante che risulta premuto da lui ma
non elencato (tasti bloccati per key-up persi).

## 6. Control (tipo 4, entrambe le direzioni)

```
u64 SessionID, u64 SequenceID, u64 Timestamp
u8  Command   1 ReleaseAll, 2 SessionEnd, 3 KeyboardMode (Arg 0 fisica / 1 testo),
              4 KeepAlive, 5 RequestMonitorConfig, 6 Pause, 7 Resume
u8×3 Reserved
u32 Arg
```

`Pause` / `Resume` sono inviati dal controllato quando l'utente locale
sospende / riprende il controllo remoto.

## 7. Bitmask Modifiers (u16)

| bit | | bit | |
|---|---|---|---|
| 0 | ShiftLeft | 6 | MetaLeft (Win / Command / Super) |
| 1 | ShiftRight | 7 | MetaRight |
| 2 | CtrlLeft | 8 | CapsLock attivo |
| 3 | CtrlRight | 9 | NumLock attivo |
| 4 | AltLeft | 10 | ScrollLock attivo |
| 5 | AltRight (AltGr) | 11 | Fn |

## 8. Esempio (Events, un ButtonDown, senza CRC)

```
4B 49 4E 50 01 00 02 00   magic, v1.0, Events, flags 0
41 00 00 00 00 00 00 00   payload 65 byte, CRC 0
08 07 06 05 04 03 02 01   SessionID 0x0102030405060708
02 00 00 00               ConfigID 2
01 00                     1 evento
01 30 00                  Kind mouse, BodyLen 48
03 01 00 01 00 00 00 00   ButtonDown, left, virtuale, buttons=left, mods 0, reserved
2A 00 00 00 00 00 00 00   SequenceID 42
E8 03 00 00 00 00 00 00   Timestamp 1000
9C FF FF FF C8 00 00 00   X = -100, Y = 200
00 00 00 00 00 00 00 00   DeltaX, DeltaY
00 00 00 00 01 00 00 00   Wheel 0, MonitorID 1
```

Verificato da `TTestProtocol.TestGoldenMouseMessage`.

## 9. Limiti di decodifica (`TKIDecodeLimits.Default`)

| Limite | Valore |
|---|---|
| MaxMessageSize | 256 KiB |
| MaxEventsPerMessage | 1024 |
| MaxTextBytes | 4096 |
| MaxPressedKeys | 256 |
| MaxMonitors | 16 |
| MaxNameLength | 255 |
| MaxMonitorSize | 65536 |
| RequireCRC | False |

Ogni violazione solleva `EKIInvalidData` / `EKILimitExceeded`;
`TKorgInputReceiver.ProcessMessage` non solleva mai eccezioni e restituisce il
motivo del rifiuto. Il decoder è sottoposto a fuzzing (dati casuali, troncamenti
a ogni lunghezza, modifiche casuali dei byte) anche con range/overflow check.
