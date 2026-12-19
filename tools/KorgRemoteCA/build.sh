#!/bin/sh
# Builds KorgRemoteCA (plain fpc, third-party sources included).
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
KORG=$(cd "$ROOT/../.." && pwd)
cd "$ROOT"
PATHS=""
for D in $(find "$KORG/thirdparty/CryptoLib4Pascal/CryptoLib/src" "$KORG/thirdparty/HashLib4Pascal/HashLib/src" \
             "$KORG/thirdparty/SimpleBaseLib4Pascal/SimpleBaseLib/src" \( -name '*.pas' -o -name '*.inc' \) \
             -not -path '*/Packages/*' -printf '%h\n' | sort -u); do
  PATHS="$PATHS -Fu$D -Fi$D"
done
mkdir -p build/units
fpc -O2 -vewn $PATHS -Fu"$KORG/security/KorgRemoteSecurity/src" -Fu"$KORG/common/KorgRemoteCommon/src" \
  -FUbuild/units -obuild/KorgRemoteCA KorgRemoteCA.lpr > build/compile.log 2>&1 \
  || { grep -E "Error|Fatal" build/compile.log | head -20; exit 1; }
echo "build/KorgRemoteCA"
