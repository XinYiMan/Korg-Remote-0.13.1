#!/bin/sh
# Builds and runs KRUISharedTest in a temporary directory.
set -e
cd "$(dirname "$0")"
lazbuild ${LAZBUILD_OPTS:---lazarusdir=/usr/lib/lazarus/3.0} KRUISharedTest.lpi >/dev/null
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
XDG_CONFIG_HOME="$T/home" KR_SYSTEM_CONFIG_DIR="$T/etc" KR_SYSTEM_AUTOSTART_DIR="$T/xdg-autostart" \
  ../../build/KRUISharedTest
