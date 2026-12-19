#!/bin/sh
# Builds and runs the KorgRemoteCommon tests.
#   tests/build.sh            optimized build
#   KR_DEBUG=1 tests/build.sh range/overflow checks + heaptrc (leak report)
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
mkdir -p build/tests/units
OPTS="-O2"
if [ -n "$KR_DEBUG" ]; then OPTS="-g -gl -gh -Cr -Co -Ct -Ci"; fi
fpc $OPTS -vewn -Sh -Fusrc -Futests -FUbuild/tests/units -obuild/tests/KorgRemoteCommonTests \
  tests/KorgRemoteCommonTests.lpr
build/tests/KorgRemoteCommonTests --all --format=plain
