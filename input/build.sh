#!/bin/sh
# Builds everything on Linux: tests (and runs them), console tool, type
# check of the macOS backend, Lazarus packages and GUI examples.
#   ./build.sh
#   LAZBUILD_OPTS="--lazarusdir=/usr/lib/lazarus/3.0" ./build.sh
#   WIN64_UNITS=/path/to/fpc/units/x86_64-win64 ./build.sh   (+ Win64 cross build)
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"
SRC="-Fisrc -Fusrc/core -Fusrc/utils -Fusrc/platform -Fusrc/platform/linux -Fusrc/platform/windows -Fusrc/platform/macos -Fusrc/platform/android -Fusrc/platform/external"

echo "== tests"
tests/build.sh

echo "== InputTest (console)"
mkdir -p build/units/InputTest
fpc -O2 -vewn $SRC -FUbuild/units/InputTest -obuild/InputTest examples/InputTest/InputTest.lpr

echo "== macOS backend type check (-dKI_CHECK_MACOS, not linkable here)"
mkdir -p build/units/maccheck
fpc -vewn -dKI_CHECK_MACOS $SRC -FUbuild/units/maccheck src/platform/macos/KorgInputMacOS.pas

if [ -n "$WIN64_UNITS" ]; then
  echo "== Win64 cross build of InputTest"
  mkdir -p build/win64/units
  fpc -Twin64 -Px86_64 -O2 -vewn -Fu"$WIN64_UNITS/*" $SRC -FUbuild/win64/units \
    -obuild/win64/InputTest.exe examples/InputTest/InputTest.lpr
fi

if command -v lazbuild >/dev/null 2>&1; then
  echo "== Lazarus packages and examples"
  lazbuild $LAZBUILD_OPTS KorgInputLibrary.lpk
  lazbuild $LAZBUILD_OPTS KorgInputLibraryLCL.lpk
  for P in InputSenderDemo InputReceiverDemo InputTest; do
    lazbuild $LAZBUILD_OPTS examples/$P/$P.lpi
  done
else
  echo "lazbuild not found: packages and GUI examples skipped"
fi
echo "done: binaries in build/"
