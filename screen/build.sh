#!/bin/sh
# Builds everything: tests (and runs them), shared library + C test,
# console benchmark, Lazarus packages and examples.
# Extra lazbuild options: LAZBUILD_OPTS="--lazarusdir=/usr/lib/lazarus/3.0" ./build.sh
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"
echo "== tests"
tests/build.sh
echo "== shared library"
lib/build.sh
echo "== console benchmark"
mkdir -p build/bench
fpc -O2 -vewn -Fisrc -Fusrc/core -Fusrc/utils -Fusrc/codecs -Fusrc/platform \
  -Fusrc/platform/linux -Fusrc/platform/windows -FUbuild/bench \
  -obuild/bench/ConsoleBench examples/ConsoleBench/ConsoleBench.lpr
if command -v lazbuild >/dev/null 2>&1; then
  echo "== Lazarus packages and examples"
  lazbuild $LAZBUILD_OPTS KorgScreenLibrary.lpk
  lazbuild $LAZBUILD_OPTS KorgScreenLibraryLCL.lpk
  for P in CaptureDemo ReceiverDemo MultiMonitorDemo; do
    lazbuild $LAZBUILD_OPTS examples/$P/$P.lpi
  done
else
  echo "lazbuild not found: packages and GUI examples skipped"
fi
echo "done: binaries in build/"
