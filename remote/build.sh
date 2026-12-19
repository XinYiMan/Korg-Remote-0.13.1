#!/bin/sh
# Builds the Korg Remote applications (Manager package + tests, KorgRemote,
# KorgRemoteAdmin).
#   ./build.sh            build + Manager tests
#   SKIP_TESTS=1 ./build.sh
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
LAZ=${LAZBUILD_OPTS:---lazarusdir=/usr/lib/lazarus/3.0}
cd "$ROOT"
if [ -z "$SKIP_TESTS" ]; then
  KorgRemoteManager/build.sh
else
  lazbuild $LAZ KorgRemoteManager/KorgRemoteManager.lpk >/dev/null
fi
echo "== applications"
lazbuild $LAZ KorgRemote/KorgRemote.lpi >/dev/null
lazbuild $LAZ KorgRemoteAdmin/KorgRemoteAdmin.lpi >/dev/null
ls -la build/KorgRemote build/KorgRemoteAdmin
