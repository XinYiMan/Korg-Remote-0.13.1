# Compilazione

Requisiti: Free Pascal 3.2.2, Lazarus 3.x per package ed esempi grafici.

## Linux

```sh
./build.sh                                  # test, InputTest, verifica tipi macOS, package, esempi
LAZBUILD_OPTS="--lazarusdir=/usr/lib/lazarus/3.0" ./build.sh
tests/build.sh                              # solo test
KI_DEBUG=1 tests/build.sh                   # range/overflow check + heaptrc
```

Librerie usate a runtime (caricate con dlopen, nessuna dipendenza di link):
`libX11.so.6`, `libXtst.so.6`, `libXi.so.6`, `libXrandr.so.2`, opzionale
`libxkbcommon.so.0` (Debian/Ubuntu: `libx11-6 libxtst6 libxi6 libxrandr2
libxkbcommon0`).

I test di integrazione con KorgScreenLibrary vengono inclusi automaticamente
se la libreria si trova in `../screen` (o in `KORG_SCREEN_DIR`).

Strumento console: `build/InputTest --backends | --monitors | --keys |
--selftest | --live-pointer | --live-shift | --live-text | --capture N`.
Le opzioni `--live-*` iniettano input reale (innocuo) e si annullano se un
altro client tiene il grab della tastiera (schermo bloccato).

## Lazarus IDE

1. *Package → Open Package File* → `KorgInputLibrary.lpk` → *Compile*.
2. Per le applicazioni LCL: `KorgInputLibraryLCL.lpk` → *Compile*.
3. Aprire `examples/*/*.lpi`. I package sono *runtime*: non serve installarli.
4. `src/integration/KorgInputScreenBridge.pas` non è nel package (dipende da
   KorgScreenLibrary): aggiungerlo al progetto che usa entrambe le librerie.

## Windows 10/11

Con Lazarus per Windows: aprire package ed esempi come sopra. Gli esempi
includono il manifest *PerMonitorV2*.

Cross-compilazione da Linux (verifica di compilazione, come fatto qui):

```sh
WIN64_UNITS=/percorso/fpc/units/x86_64-win64 ./build.sh
# oppure
fpc -Twin64 -Px86_64 -Fu"$WIN64_UNITS/*" -Fisrc -Fusrc/core -Fusrc/utils \
    -Fusrc/platform -Fusrc/platform/windows -Fusrc/platform/external \
    examples/InputTest/InputTest.lpr
```

## macOS

```sh
fpc -Fisrc -Fusrc/core -Fusrc/utils -Fusrc/platform -Fusrc/platform/macos \
    -Fusrc/platform/external examples/InputTest/InputTest.lpr
```

Non verificato (manca la toolchain Darwin). Concedere all'eseguibile i
permessi Accessibilità e Monitoraggio input.

## Android

Unità portabili + `KorgInputAndroid` + `KorgInputExternal`, con cross-compilatore
`aarch64-android` e NDK. Non verificato in questo ambiente.
