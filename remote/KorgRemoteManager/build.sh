#!/bin/sh
# KorgRemoteManager: package, unit tests, integration tests in the three
# network modes. Debug build (range/overflow checks + heaptrc, every unit
# recompiled from source into a temporary directory):  KR_DEBUG=1 ./build.sh
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
KORG=$(cd "$ROOT/../.." && pwd)
LAZ=${LAZBUILD_OPTS:---lazarusdir=/usr/lib/lazarus/3.0}
cd "$ROOT"
echo "== package"
lazbuild $LAZ KorgRemoteManager.lpk >/dev/null
echo "== unit tests"
lazbuild $LAZ tests/KRManagerUnitTests.lpi >/dev/null
build/KRManagerUnitTests --all --format=plain | grep -E "Number of"
if [ -n "$KR_DEBUG" ]; then
  INDY=${INDY_DIR:-$HOME/.lazarus/onlinepackagemanager/packages/Indy10}
  OUT=$(mktemp -d)
  TPPATHS=""
  for D in $(find "$KORG/thirdparty/CryptoLib4Pascal/CryptoLib/src" "$KORG/thirdparty/HashLib4Pascal/HashLib/src" \
               "$KORG/thirdparty/SimpleBaseLib4Pascal/SimpleBaseLib/src" \( -name '*.pas' -o -name '*.inc' \) \
               -not -path '*/Packages/*' -printf '%h\n' | sort -u); do
    TPPATHS="$TPPATHS -Fu$D -Fi$D"
  done
  echo "== debug build in $OUT"
  cd "$KORG"
  fpc -g -gl -gh -Cr -Co -Ct -vewn -Sh \
    -Fu$INDY/Core -Fu$INDY/System -Fu$INDY/Protocols -Fi$INDY/Core -Fi$INDY/System -Fi$INDY/Protocols -Fi$INDY/Inc \
    -Funetwork/KorgNetworkLibrary/src \
    -Fiinput/src -Fuinput/src/core -Fuinput/src/utils -Fuinput/src/platform -Fuinput/src/platform/linux \
    -Fuinput/src/platform/windows -Fuinput/src/platform/macos -Fuinput/src/platform/android -Fuinput/src/platform/external \
    -Fiscreen/src -Fuscreen/src/core -Fuscreen/src/utils -Fuscreen/src/codecs -Fuscreen/src/platform \
    -Fuscreen/src/platform/linux -Fuscreen/src/platform/windows \
    -Fucommon/KorgRemoteCommon/src -Furemote/KorgRemoteManager/src -Fusecurity/KorgRemoteSecurity/src -Fuserver/KorgRemoteRendezvous/src -Fuserver/common \
    $TPPATHS \
    -FU$OUT -o$OUT/KRIntegrationTest remote/KorgRemoteManager/tests/KRIntegrationTest.lpr >/dev/null
  BIN=$OUT/KRIntegrationTest
else
  echo "== integration test"
  lazbuild $LAZ tests/KRIntegrationTest.lpi >/dev/null
  BIN=$ROOT/build/KRIntegrationTest
fi
for SEC in "" secure; do
  for MODE in udp notcp relay; do
    LOG="$ROOT/build/integration-$MODE${SEC:+-$SEC}.log"
    $BIN $MODE $SEC > "$LOG" 2>&1 || { tail -30 "$LOG"; exit 1; }
    grep -E "passed|unfreed" "$LOG"
  done
done
echo "done"
