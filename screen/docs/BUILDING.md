# Compilazione

Requisiti: Free Pascal 3.2.2 (o successivo), Lazarus 3.0+ per package ed esempi
grafici. Nessuna libreria esterna obbligatoria (zstd opzionale).

## Script

| Comando | Risultato |
|---|---|
| `./build.sh` | test, libreria condivisa, benchmark, package ed esempi |
| `tests/build.sh` | compila ed esegue i test (`build/tests/KorgScreenTests`) |
| `tests/build.sh -nr` | solo compilazione dei test |
| `lib/build.sh` | `build/lib/libkorgscreen.so` + test C dell'ABI |

Gli script usano `lazbuild` con `LAZBUILD_OPTS` (es.
`LAZBUILD_OPTS="--lazarusdir=/usr/lib/lazarus/3.0" ./build.sh`).

## Linux (Debian / Ubuntu / Mint)

```sh
sudo apt install fpc lazarus libx11-dev libxext-dev libxrandr-dev libzstd1
./build.sh
build/tests/KorgScreenTests --all --format=plain
build/bench/ConsoleBench --frames=60            # desktop reale (X11)
build/bench/ConsoleBench --synthetic            # senza display
build/examples/CaptureDemo
```

Le librerie X11 sono caricate a runtime: i pacchetti `-dev` non sono
necessari per compilare, solo `libx11-6`, `libxext6`, `libxrandr2` per eseguire.

Test in modalità debug (range/overflow check, heaptrc):

```sh
fpc -O1 -g -gl -gh -Cr -Co -Ct -Sa -dKS_DEBUG -Fisrc -Fusrc/core -Fusrc/utils \
    -Fusrc/codecs -Fusrc/platform -Fusrc/platform/linux -Futests \
    -FUbuild/dbg -obuild/dbg/KorgScreenTests tests/KorgScreenTests.lpr
```

## Lazarus IDE

1. *Package → Open Package File* → `KorgScreenLibrary.lpk` → *Compile*.
2. (opzionale, per le applicazioni LCL) `KorgScreenLibraryLCL.lpk` → *Compile*.
3. Aprire `examples/*/*.lpi`.

I package sono di tipo *runtime*: non serve installarli nell'IDE.

## Windows 10/11

Con Lazarus per Windows: aprire i package e gli esempi come sopra. Per il
codec zstd copiare `libzstd.dll` accanto all'eseguibile (facoltativo).
Gli esempi includono il manifest *PerMonitorV2* (necessario per la cattura
corretta su monitor scalati).

Cross-compilazione da Linux (solo verifica, come fatto in questo progetto):
ricostruire la RTL Win64 dai sorgenti FPC (`fpc-source`) e compilare con
`ppcx64 -Twin64 -Fu<rtl-win64> -Fu<fpcsrc>/packages/{paszlib,fcl-image,pasjpeg,hash}/src ...`.

## macOS / Android

La libreria (core, codec, ABI C) è portabile; i backend di cattura nativi
non sono implementati (vedi `docs/PLATFORMS.md`):

```sh
# macOS (Xcode CLT richiesti)
fpc -Cg -Fisrc -Fusrc/core -Fusrc/utils -Fusrc/codecs -Fusrc/platform \
    -olibkorgscreen.dylib lib/korgscreen.lpr
# Android (FPC cross per aarch64-android + NDK)
ppcrossa64 -Tandroid -Cg -Fisrc -Fusrc/core -Fusrc/utils -Fusrc/codecs \
    -Fusrc/platform -olibkorgscreen.so lib/korgscreen.lpr
```

Questi comandi non sono stati verificati in questo ambiente (mancano i
cross-compilatori).
