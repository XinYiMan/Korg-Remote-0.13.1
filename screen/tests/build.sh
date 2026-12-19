#!/bin/sh
# Builds and runs the test suite with plain fpc (no Lazarus needed).
#   tests/build.sh          build + run all tests
#   tests/build.sh -nr      build only
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/build/tests"
mkdir -p "$OUT/units"
fpc -O2 -gl -vewn -Sa \
  -Fi"$ROOT/src" -Fu"$ROOT/src/core" -Fu"$ROOT/src/utils" -Fu"$ROOT/src/codecs" \
  -Fu"$ROOT/src/platform" -Fu"$ROOT/src/platform/linux" -Fu"$ROOT/src/platform/windows" \
  -Fu"$ROOT/tests" -FU"$OUT/units" -o"$OUT/KorgScreenTests" "$ROOT/tests/KorgScreenTests.lpr"
if [ "$1" != "-nr" ]; then
  "$OUT/KorgScreenTests" --all --format=plain
fi
