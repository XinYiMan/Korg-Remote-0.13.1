# KorgScreenLibrary – Formato binario v1.0

Riferimento normativo per chi implementa un trasporto o un decoder
alternativo. Implementazione: `src/core/KorgScreenProtocol.pas`
(serializzazione), `KorgScreenEncoder.pas`, `KorgScreenDecoder.pas`.

## 1. Principi

* Ogni buffer prodotto dalla sorgente è un **messaggio autocontenuto**.
  Il trasporto lo consegna intatto (stessi byte, stessi confini).
* Tutti gli interi sono **little-endian**, scritti byte per byte. Nessun record
  Pascal viene trasmesso così com'è (niente padding, niente dipendenza da
  architettura o compilatore).
* Interi con segno: complemento a due.
* Stringhe: `u16 lunghezza` + byte UTF-8 (senza terminatore).
* Ogni sotto-record variabile inizia con la propria lunghezza, così le versioni
  *minor* successive possono aggiungere campi in coda: un decoder legge i campi
  che conosce e salta il resto.
* Versione **major** diversa da 1 = messaggio rifiutato.

## 2. Envelope (16 byte, ogni messaggio)

| Offset | Tipo | Campo | Note |
|---|---|---|---|
| 0 | 4×u8 | Magic | `4B 53 43 52` ("KSCR") |
| 4 | u8 | VersionMajor | 1 |
| 5 | u8 | VersionMinor | 0 |
| 6 | u8 | MessageType | 1 = MonitorConfig, 2 = Frame |
| 7 | u8 | Flags | bit0 = CRC presente |
| 8 | u32 | PayloadLength | deve coincidere esattamente con i byte che seguono |
| 12 | u32 | PayloadCRC | CRC-32 IEEE (poly `EDB88320`, come zlib/PNG) del payload; 0 se bit0 = 0 |

`KSPeekMessageSize` permette al trasporto di conoscere la lunghezza totale
(`16 + PayloadLength`) leggendo solo l'envelope, utile su stream di byte.

## 3. MonitorConfig (MessageType = 1)

```
u32  StreamID        identificativo casuale dell'istanza della sorgente (≠ 0)
u32  ConfigID        generazione della configurazione (incrementa ad ogni cambio)
u16  Count           numero di monitor
Count × {
  u16  RecLen        lunghezza del record che segue (v1.0: 28 + 2 + len(Name))
  u32  MonitorID     ≠ 0, univoco, stabile
  i32  X             posizione nel desktop virtuale (può essere negativa)
  i32  Y
  u32  Width         pixel
  u32  Height
  u8   BitsPerPixel  profondità colore della sorgente (informativa)
  u8   Flags         bit0 = primario
  u8   Orientation   0=0°, 1=90°, 2=180°, 3=270°
  u8   Reserved      0
  u32  Scale×1000    es. 1500 = 150 %; 0 = sconosciuto (1.0)
  u16  NameLen + NameLen byte UTF-8 (max 255)
  ...  campi futuri (ignorati)
}
```

## 4. Frame (MessageType = 2)

Un frame può essere diviso in più messaggi (*parti*) per rispettare
`MaxMessageSize`. Ogni parte contiene un header completo e un sottoinsieme
dei blocchi.

### 4.1 Header del frame

```
u16  HdrLen          v1.0: 42
u32  StreamID        uguale a quello della MonitorConfig
u32  ConfigID        configurazione a cui il frame si riferisce
u64  FrameID         ≥ 1, cresce di 1 per ogni frame emesso
u64  BaseFrameID     frame su cui si applica (0 per i key frame)
u8   Kind            1 = Full, 2 = Incremental, 3 = Sync (key frame su richiesta)
u8   Flags           bit0 = ultima parte (informativo)
u16  PartIndex       0 .. PartCount-1
u16  PartCount       ≥ 1
u64  Timestamp       µs, orologio monotono della sorgente
u32  UpdateCount     blocchi in questa parte
...  campi futuri (ignorati)
```

### 4.2 Blocco di aggiornamento (ripetuto UpdateCount volte)

```
u16  HdrLen          v1.0: 36
u32  MonitorID
u32  X, u32 Y        coordinate nel monitor (≥ 0)
u32  Width, Height   ≥ 1; X+Width ≤ larghezza monitor, Y+Height ≤ altezza
u8   PixelFormat     formato dei pixel decodificati: 1 BGRA32, 2 RGBA32, 3 BGR24, 4 RGB24
u8   Codec           0 Raw, 1 Zlib, 2 Zstd, 3 PNG, 4 JPEG (5-6, 16-18 riservati; 128-254 applicazione)
u16  Flags           bit0 = PixelCRC presente
u32  RawSize         = Width × Height × BPP(PixelFormat) (verificato)
u32  DataSize        byte che seguono
u32  PixelCRC        CRC-32 delle righe BGRA32 decodificate (se Flags bit0)
...  campi futuri (ignorati)
DataSize byte        dati codificati
```

Dopo l'ultimo blocco non devono esserci altri byte.

### 4.3 Payload per codec

| Codec | Contenuto |
|---|---|
| Raw (0) | righe consecutive senza padding nel `PixelFormat` indicato |
| Zlib (1) | stream zlib (RFC 1950) dei dati Raw |
| Zstd (2) | frame Zstandard dei dati Raw (content size incluso) |
| PNG (3) | file PNG completo, dimensioni = Width×Height |
| JPEG (4) | file JPEG baseline completo, dimensioni = Width×Height (lossy) |

## 5. Regole di sequenza

1. La sorgente invia una `MonitorConfig` all'avvio e ad ogni cambio di
   configurazione, seguita da un key frame.
2. Il primo frame dopo una configurazione è sempre un key frame (`Full`), che
   copre ogni monitor per intero.
3. Un frame `Incremental` si applica solo se `BaseFrameID` è l'ultimo frame
   completato dal ricevitore e le sue parti arrivano in ordine.
4. Un frame senza modifiche non viene emesso e non consuma un FrameID.
5. `FrameID ≤ ultimo completato` = duplicato, ignorato.
6. Un `StreamID` diverso indica una nuova istanza della sorgente: serve una
   nuova configurazione.

## 6. Garanzie richieste al trasporto

| Requisito | Necessario per |
|---|---|
| Integrità e confini dei messaggi | sempre (in alternativa il CRC rileva la corruzione) |
| Ordine | streaming incrementale |
| Affidabilità (nessuna perdita) | streaming incrementale senza risincronizzazioni |
| Canale di ritorno | richiedere un key frame (`ForceFullFrame`) dopo `OnSyncLost` |

Su trasporti non affidabili (UDP) la libreria rileva perdite, duplicati e
disordine, segnala `karNeedKeyFrame` / `OnSyncLost` e si risincronizza con il
key frame successivo, ma non ritrasmette nulla.

## 7. Limiti del decoder (`TKSDecodeLimits`, configurabili)

| Limite | Predefinito |
|---|---|
| MaxMessageSize | 64 MiB |
| MaxMonitors | 16 |
| MaxMonitorWidth / Height | 16384 |
| MaxTotalPixels | 16384² |
| MaxUpdatesPerMessage | 65536 |
| MaxNameLength | 255 |
| MaxFrameParts | 65535 |

Ogni violazione produce `EKSInvalidData` / `karInvalid` e il messaggio non
modifica lo stato (applicazione atomica: tutti i blocchi vengono decodificati e
validati prima di toccare le superfici).

## 8. Esempio (MonitorConfig, un monitor, senza CRC)

```
4B 53 43 52 01 00 01 00  2B 00 00 00 00 00 00 00   envelope, payload 43 byte
04 03 02 01              StreamID 0x01020304
01 00 00 00              ConfigID 1
01 00                    Count 1
1F 00                    RecLen 31
DD CC BB AA              MonitorID 0xAABBCCDD
FF FF FF FF              X = -1
02 00 00 00              Y = 2
80 02 00 00 E0 01 00 00  640 x 480
20 01 00 00              32 bpp, primario, 0°, reserved
E8 03 00 00              scale 1000
01 00 41                 name "A"
```

Questo esempio è verificato da `TTestSerialization.TestGoldenMessageLayout`.
