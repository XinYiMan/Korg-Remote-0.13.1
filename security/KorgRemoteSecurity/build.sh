#!/bin/sh
# KorgRemoteSecurity: builds and runs the tests with plain fpc (all units,
# third-party included, compiled from source into build/).
#   KR_DEBUG=1 ./build.sh   range/overflow checks + heaptrc
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
KORG=$(cd "$ROOT/../.." && pwd)
cd "$ROOT"
TP="$KORG/thirdparty"
PATHS=""
for D in $(find "$TP/CryptoLib4Pascal/CryptoLib/src" "$TP/HashLib4Pascal/HashLib/src" \
             "$TP/SimpleBaseLib4Pascal/SimpleBaseLib/src" \( -name '*.pas' -o -name '*.inc' \) \
             -not -path '*/Packages/*' -printf '%h\n' | sort -u); do
  PATHS="$PATHS -Fu$D -Fi$D"
done
mkdir -p build/units
OPTS="-O2"
if [ -n "$KR_DEBUG" ]; then OPTS="-g -gl -gh -Cr -Co -Ct"; fi
fpc $OPTS -vewn -Sh $PATHS -Fusrc -Futests -Fu"$KORG/common/KorgRemoteCommon/src" \
  -FUbuild/units -obuild/KorgRemoteSecurityTests tests/KorgRemoteSecurityTests.lpr > build/compile.log 2>&1 \
  || { grep -E "Error|Fatal" build/compile.log | head -20; exit 1; }
build/KorgRemoteSecurityTests --all --format=plain
