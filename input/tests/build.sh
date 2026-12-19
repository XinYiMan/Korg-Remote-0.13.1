#!/bin/sh
# Builds and runs the test suite with plain fpc (no Lazarus needed).
#   tests/build.sh          build + run all tests
#   tests/build.sh -nr      build only
#   KI_DEBUG=1 tests/build.sh   range/overflow checks + heaptrc
# When KorgScreenLibrary is found next to this library (../screen), the
# integration tests (TestScreenBridge) are included.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/build/tests"
mkdir -p "$OUT/units"
SCREEN="${KORG_SCREEN_DIR:-$ROOT/../screen}"
EXTRA=""
if [ -f "$SCREEN/src/core/KorgScreenTypes.pas" ]; then
  EXTRA="-dKI_WITH_SCREEN -Fi$SCREEN/src -Fu$SCREEN/src/core -Fu$SCREEN/src/utils -Fu$SCREEN/src/codecs -Fu$ROOT/src/integration"
  echo "KorgScreenLibrary found in $SCREEN: integration tests enabled"
fi
DBG=""
if [ -n "$KI_DEBUG" ]; then
  DBG="-dKI_DEBUG -Cr -Co -gh"
fi
fpc -O2 -gl -vewn -Sa $DBG \
  -Fi"$ROOT/src" -Fu"$ROOT/src/core" -Fu"$ROOT/src/utils" -Fu"$ROOT/src/platform" \
  -Fu"$ROOT/src/platform/linux" -Fu"$ROOT/src/platform/windows" -Fu"$ROOT/src/platform/macos" \
  -Fu"$ROOT/src/platform/android" -Fu"$ROOT/src/platform/external" \
  $EXTRA -Fu"$ROOT/tests" -FU"$OUT/units" -o"$OUT/KorgInputTests" "$ROOT/tests/KorgInputTests.lpr"
if [ "$1" != "-nr" ]; then
  "$OUT/KorgInputTests" --all --format=plain
fi
