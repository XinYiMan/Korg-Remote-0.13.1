#!/bin/sh
# Builds the shared library (libkorgscreen.so / korgscreen.dll / libkorgscreen.dylib)
# and, if a C compiler is available, the C ABI test.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/build/lib"
mkdir -p "$OUT/units"
fpc -O2 -vewn -Cg \
  -Fi"$ROOT/src" -Fu"$ROOT/src/core" -Fu"$ROOT/src/utils" -Fu"$ROOT/src/codecs" \
  -Fu"$ROOT/src/platform" -Fu"$ROOT/src/platform/linux" -Fu"$ROOT/src/platform/windows" \
  -FU"$OUT/units" -o"$OUT/libkorgscreen.so" "$ROOT/lib/korgscreen.lpr"
if command -v cc >/dev/null 2>&1; then
  cc -O2 -Wall -I"$ROOT/lib/include" -o "$OUT/ctest" "$ROOT/lib/test/ctest.c" -L"$OUT" -lkorgscreen -Wl,-rpath,"$OUT"
  "$OUT/ctest"
fi
