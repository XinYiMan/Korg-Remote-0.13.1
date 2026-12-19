#!/bin/sh
# Builds the Korg Remote servers and the server configurator
# (build/KorgRemoteRendezvous, build/KorgRemoteRelay, build/KorgRemoteServerConfig)
# and runs the integration test of the automatic configuration.
#   SKIP_TESTS=1 ./build.sh
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
LAZ=${LAZBUILD_OPTS:---lazarusdir=/usr/lib/lazarus/3.0}
cd "$ROOT"
lazbuild $LAZ KorgRemoteRendezvous/KorgRemoteRendezvous.lpi >/dev/null
lazbuild $LAZ KorgRemoteRelay/KorgRemoteRelay.lpi >/dev/null
lazbuild $LAZ KorgRemoteServerConfig/KorgRemoteServerConfig.lpi >/dev/null
ls -la build/
if [ -z "$SKIP_TESTS" ]; then
  echo "== provisioning integration test"
  lazbuild $LAZ ../tests/provisioning/KRProvisioningTest.lpi >/dev/null
  ../tests/provisioning/KRProvisioningTest >../tests/provisioning/last-run.log 2>&1 || {
    grep FAIL ../tests/provisioning/last-run.log; tail -1 ../tests/provisioning/last-run.log; exit 1; }
  tail -1 ../tests/provisioning/last-run.log
fi
