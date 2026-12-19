#!/bin/bash
# Korg Remote - end-to-end test with the real programs (phase 8).
#
# Everything runs inside two nested X servers (Xephyr): the user's desktop is
# never captured nor receives injected input; configurations, keys and logs
# live in a temporary directory (XDG_CONFIG_HOME).
#
#   :77  "remote computer": KorgRemote (receives assistance) + xev (records
#        the input received)
#   :78  operator display for KorgRemote giving assistance (no window in
#        self test)
#
# Chain verified: CA -> certificates -> rendezvous (registration proof) ->
# secure handshake -> screen capture X11 -> encoding -> transport ->
# decoding -> scripted input on the client -> injection XTest on the host ->
# events received by a real X application; then revocation published.
# Last part: automatic configuration. A server folder made by the server
# configurator (scripted mode), a new computer that only knows the server
# address configures itself, asks for its certificate, gets it after the
# approval in the configurator and receives a session.
#
# The computer and the operator are configured as in a company installation:
# company files in the system directory (copied at first start), relative
# certificate paths, device certificate dropped next to the user's config.
#
# Usage: tests/e2e/run-e2e.sh [work-dir]    (exit code 0 = all passed)
#   KR_INSTALL_ROOT=<dir>  use the programs and configuration files of the
#                          packages extracted in <dir> (dpkg-deb -x), instead
#                          of the build directories
#   KR_SERVERS_SYSTEMD=1   start rendezvous and relay as transient services of
#                          the user's systemd with the hardening of the
#                          package units (except the path settings, which need
#                          the installed directories)
set -u
K=$(cd "$(dirname "$0")/../.." && pwd)
W=${1:-$(mktemp -d /tmp/korg-e2e.XXXXXX)}
mkdir -p "$W"/srv/publish "$W"/srv/status "$W"/cfg/korgremote "$W"/etc-korgremote
C=$W/cfg/korgremote
if [ -n "${KR_INSTALL_ROOT:-}" ]; then
  R=$KR_INSTALL_ROOT
  CA=$R/opt/korgremote/KorgRemoteCA; RB=$R/opt/korgremote; SB=$R/opt/korgremote
  RDV_INI=$R/etc/korgremote/rendezvous.ini; RELAY_INI=$R/etc/korgremote/relay.ini
  HOST_EX=$R/usr/share/doc/korgremote/examples/host.ini
  CLIENT_EX=$R/usr/share/doc/korgremote/examples/client.ini
  CFG=$R/opt/korgremote/KorgRemoteServerConfig
  UNIT_DIR=$R/lib/systemd/system
  echo "== programs and configuration of the packages in $R"
else
  CA=$K/tools/KorgRemoteCA/build/KorgRemoteCA; RB=$K/remote/build; SB=$K/server/build
  CFG=$K/server/build/KorgRemoteServerConfig
  RDV_INI=$K/server/config/rendezvous.ini; RELAY_INI=$K/server/config/relay.ini
  HOST_EX=$K/packaging/debian/files/host.ini.example
  CLIENT_EX=$K/packaging/debian/files/client.ini.example
  UNIT_DIR=$K/server/systemd
fi
# the "/etc/korgremote" of this test
export KR_CA_PASSWORD='ca-password-e2e' XDG_CONFIG_HOME=$W/cfg KR_SYSTEM_CONFIG_DIR=$W/etc-korgremote
# no session bus: the desktop notifications of the host (notify-send) never
# reach the user's real desktop
# the texts searched in the logs are the Italian ones
export KR_LANG=it
# not the entry of a Korg Remote installed on this computer
export KR_SYSTEM_AUTOSTART_DIR=$W/xdg-autostart
export DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent/korg-e2e
PASS=0; FAIL=0
check() { if eval "$2"; then echo "  [PASS] $1"; PASS=$((PASS+1)); else echo "  [FAIL] $1"; FAIL=$((FAIL+1)); fi; }
PIDS=()
UNITS=()
cleanup() {
  for u in "${UNITS[@]}"; do systemctl --user stop "$u" 2>/dev/null; systemctl --user reset-failed "$u" 2>/dev/null; done
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done; sleep 1; for p in "${PIDS[@]}"; do kill -9 "$p" 2>/dev/null; done
}
# start_server <name> <unit file> <program> <args...>
start_server() {
  local name=$1 unit=$2; shift 2
  if [ "${KR_SERVERS_SYSTEMD:-0}" = 1 ]; then
    local props=() l
    while IFS= read -r l; do
      case "$l" in
        ""|\#*|\[*|ExecStart=*|User=*|Group=*|Type=*|Restart*|Description=*|After=*|Wants=*|WantedBy=*|\
        ReadWritePaths=*|ReadOnlyPaths=*|ProtectSystem=*|ProtectHome=*|PrivateTmp=*) ;;
        *) props+=(-p "$l") ;;
      esac
    done <"$unit"
    systemd-run --user --quiet --unit="kr-e2e-$name-$$" "${props[@]}" \
      -p StandardOutput="file:$W/$name.log" -p StandardError="file:$W/$name.log" "$@"
    UNITS+=("kr-e2e-$name-$$")
  else
    "$@" >"$W/$name.log" 2>&1 & PIDS+=($!)
  fi
}
trap cleanup EXIT
for f in "$CA" "$RB/KorgRemote" "$CFG" "$SB/KorgRemoteRendezvous" "$SB/KorgRemoteRelay"; do
  [ -x "$f" ] || { echo "missing $f (run the build scripts)"; exit 2; }
done
command -v Xephyr >/dev/null || { echo "Xephyr not installed (package xserver-xephyr)"; exit 2; }

echo "== nested X servers"
Xephyr :77 -screen 1024x768 -nolisten tcp -ac -br -title "Korg e2e - computer remoto" >"$W/x77.log" 2>&1 & PIDS+=($!)
Xephyr :78 -screen 800x600 -nolisten tcp -ac -br -title "Korg e2e - operatore" >"$W/x78.log" 2>&1 & PIDS+=($!)
for i in $(seq 1 40); do [ -S /tmp/.X11-unix/X77 ] && [ -S /tmp/.X11-unix/X78 ] && break; sleep 0.25; done
sleep 1
check "Xephyr :77 and :78 running" "xprop -display :77 -root >/dev/null 2>&1 && xprop -display :78 -root >/dev/null 2>&1"
# the application of the remote computer that receives the input
xev -display :77 -geometry 600x400+100+100 -event keyboard -event button >"$W/xev.log" 2>&1 & PIDS+=($!)
# a clock that changes every second: a live desktop, so incremental frames flow
xclock -display :77 -digital -update 1 -geometry 200x40+800+20 >/dev/null 2>&1 & PIDS+=($!)
sleep 1

echo "== CA, servers"
"$CA" init "$W/ca" >/dev/null && cp "$W/ca/ca.pub" "$W/srv/"
sed -e "s#5900#31900#; s#5901#31901#; s#relay.azienda.local#127.0.0.1#; s#Port=5902#Port=31902#; s#/etc/korgremote/ca.pub#$W/srv/ca.pub#; s#/var/lib/korgremote/publish#$W/srv/publish#; s#/var/lib/korgremote/status#$W/srv/status#" \
  "$RDV_INI" >"$W/srv/rendezvous.ini"
sed -e "s#5902#31902#; s#/var/lib/korgremote/status#$W/srv/status#; s#StatsIntervalSec=60#StatsIntervalSec=5#" "$RELAY_INI" >"$W/srv/relay.ini"
start_server rdv "$UNIT_DIR/korgremote-rendezvous.service" "$SB/KorgRemoteRendezvous" --config="$W/srv/rendezvous.ini"
start_server relay "$UNIT_DIR/korgremote-relay.service" "$SB/KorgRemoteRelay" --config="$W/srv/relay.ini"
sleep 1
[ "${KR_SERVERS_SYSTEMD:-0}" = 1 ] && check "servers running as hardened services" \
  "systemctl --user is-active --quiet kr-e2e-rdv-$$ && systemctl --user is-active --quiet kr-e2e-relay-$$"
check "rendezvous listening" "grep -q 'listening' '$W/rdv.log'"
check "relay listening" "grep -q 'listening' '$W/relay.log'"

echo "== computer: company configuration, key generated by the host, certificate from the CA"
# company file = the example shipped in the package, adapted to this test
sed -e "s#rdv.azienda.local#127.0.0.1#; s#=5900#=31900#; s#=5901#=31901#; s#^AllowUnattended=0#AllowUnattended=1#; s#/etc/korgremote/ca.pub#$W/srv/ca.pub#; s#^\[Log\]#[Log]\nDirectory=$W/audit-host#" \
  "$HOST_EX" >"$W/etc-korgremote/host.ini"
DISPLAY=:77 "$RB/KorgRemote" --minimized >"$W/host0.log" 2>&1 & HP=$!
for i in $(seq 1 40); do [ -f "$C/device.pub" ] && break; sleep 0.25; done
sleep 1; kill $HP 2>/dev/null; wait $HP 2>/dev/null
check "device key created by the host" "[ -f '$C/device.pub' ]"
check "company configuration copied at the first start" "grep -q 'RendezvousHost=127.0.0.1' '$C/host.ini' && grep -q 'Certificate=device.krc' '$C/host.ini'"
DEV=$("$CA" device "$W/ca" "$C/device.pub" "PC e2e" 30 | grep -o 'KR-[0-9-]*' | head -1)
check "device certificate issued ($DEV)" "[ -n '$DEV' ]"
# the administrator drops the certificate next to the configuration (Certificate=device.krc)
cp "$W/ca/issued/$DEV.krc" "$C/device.krc"
# personal access password of the attended sessions (otherwise random, on the screen)
KR_ACCESS_PASSWORD=accesso-e2e-7 DISPLAY=:77 "$RB/KorgRemote" --set-access-password >"$W/set-password.log" 2>&1
check "personal access password stored as an Argon2id verifier" "grep -q '^PersonalPassword=argon2id\\\$' '$C/host.ini' && ! grep -q 'accesso-e2e-7' '$C/host.ini'"
DISPLAY=:77 "$RB/KorgRemote" --minimized >"$W/host.log" 2>&1 & PIDS+=($!)
sleep 2
DISPLAY=:77 timeout 20 "$RB/KorgRemote" --minimized >"$W/host-second.log" 2>&1
check "a second host start for the same user exits at once (single instance)" "[ \$? -eq 0 ]"

echo "== operator"
KR_KEY_PASSWORD=operatore-e2e-1 "$CA" keygen "$W/op.key" "$W/op.pub" >/dev/null
"$CA" operator "$W/ca" "$W/op.pub" luca.bianchi "Luca Bianchi" operator 30 >/dev/null
sed -e "s#rdv.azienda.local#127.0.0.1#; s#=5900#=31900#; s#=5901#=31901#; s#/etc/korgremote/ca.pub#$W/srv/ca.pub#" \
  "$CLIENT_EX" >"$W/etc-korgremote/client.ini"
printf '[Log]\nDirectory=%s\n' "$W/audit-client" >>"$W/etc-korgremote/client.ini"
# operator files next to the configuration (relative paths of the example)
cp "$W/ca/issued/luca.bianchi.krc" "$C/operatore.krc"
cp "$W/op.key" "$C/operatore.key"
for i in $(seq 1 40); do grep -q "\"registered\".*$DEV" "$W"/srv/status/audit-*.jsonl 2>/dev/null && break; sleep 0.25; done
check "host registered with its certified id" "grep -q '\"registered\".*$DEV' '$W'/srv/status/audit-*.jsonl"

echo "== session: screen + real input"
# xev window at 100,100 of the remote desktop: click inside it and type.
# The id is given in lower case, as people type it (0.11.1: the rendezvous
# lookup is case-sensitive, the application normalizes the id)
DEVLC=$(printf '%s' "$DEV" | tr 'A-Z' 'a-z')
KR_KEY_PASSWORD=operatore-e2e-1 DISPLAY=:78 timeout 120 "$RB/KorgRemote" --connect="$DEVLC" --unattended \
  --selftest="$W/remote.png" --selftest-input=400,300,korg8 >"$W/client.log" 2>&1
RC=$?
grep SELFTEST "$W/client.log"
check "client session ok (exit $RC)" "[ $RC -eq 0 ]"
check "remote desktop received at 1024x768" "grep -q 'SELFTEST OK: desktop 1024x768' '$W/client.log'"
check "remote image saved" "[ -s '$W/remote.png' ]"
sleep 1
check "xev on the remote computer received the click" "grep -q 'ButtonPress' '$W/xev.log' && grep -q 'ButtonRelease' '$W/xev.log'"
check "left click at exactly 400,300 of the remote desktop" "grep -A2 'ButtonPress' '$W/xev.log' | grep -q 'root:(400,300)' && grep -A2 'ButtonPress' '$W/xev.log' | grep -q 'button 1,'"
TYPED=$(grep -A4 '^KeyPress' "$W/xev.log" | grep -o 'keysym 0x[0-9a-f]*, [A-Za-z0-9_]*' | awk '{print $3}' | tr -d '\n')
echo "     typed on the remote computer: '$TYPED'"
check "text typed on the remote computer is 'korg8'" "[ '$TYPED' = 'korg8' ]"
check "no key left pressed" "[ \$(grep -c '^KeyPress' '$W/xev.log') -eq \$(grep -c '^KeyRelease' '$W/xev.log') ]"
check "host audit: session connected, control enabled, closed" "grep -q 'session-connected' '$W'/audit-host/*.jsonl && grep -q 'control-enabled' '$W'/audit-host/*.jsonl && grep -q 'session-closed' '$W'/audit-host/*.jsonl"
V=$(grep -o "KR_PRODUCT_VERSION = '[^']*'" "$K/common/KorgRemoteCommon/src/KRTypes.pas" | cut -d"'" -f2)
check "host audit records the operator's software version ($V)" "grep -q 'peer software: KorgRemote $V' '$W'/audit-host/*.jsonl"
check "operator audit records the computer's software version" "grep -q 'peer software: KorgRemote $V' '$W'/audit-client/*.jsonl"
check "audit does not contain the typed text" "! grep -q 'korg8' '$W'/audit-host/*.jsonl '$W'/audit-client/*.jsonl '$W'/srv/status/*.jsonl"

echo "== files in both directions, key combinations"
mkdir -p "$W/files/in" "$W/files/out"
head -c 5000000 /dev/urandom >"$W/files/to remote àè.bin"
head -c 3000000 /dev/urandom >"$W/files/from-remote.bin"
KR_KEY_PASSWORD=operatore-e2e-1 DISPLAY=:78 timeout 120 "$RB/KorgRemote" --connect="$DEV" --unattended \
  --selftest="$W/files.png" "--selftest-send=$W/files/to remote àè.bin,$W/files/in" \
  "--selftest-receive=$W/files/from-remote.bin,$W/files/out" --selftest-keys=ctrl-alt-del >"$W/client-files.log" 2>&1
RC=$?
grep SELFTEST "$W/client-files.log"
check "session with files ok (exit $RC)" "[ $RC -eq 0 ]"
check "file sent to the remote computer, identical" "cmp -s '$W/files/to remote àè.bin' '$W/files/in/to remote àè.bin'"
check "file received from the remote computer, identical" "cmp -s '$W/files/from-remote.bin' '$W/files/out/from-remote.bin'"
check "no partial file left" "! ls -a '$W/files/in' '$W/files/out' | grep -q krpart"
check "host audit: both files recorded" "grep -q 'file-received' '$W'/audit-host/*.jsonl && grep -q 'file-sent' '$W'/audit-host/*.jsonl"
check "Ctrl+Alt+Del received by the remote desktop" "grep -A4 '^KeyPress' '$W/xev.log' | grep -q 'keysym 0xffff, Delete'"
check "host audit: combination recorded" "grep -q 'ctrl-alt-del' '$W'/audit-host/*.jsonl"
cp "$W/srv/rendezvous.ini" "$W/srv/rendezvous.bak"
sed -i '/^;Shortcuts=/d; s/^\[Keyboard\]/[Keyboard]\nShortcuts=alt-tab/' "$W/srv/rendezvous.ini"
for i in $(seq 1 40); do grep -q 'key combinations: alt-tab$' "$W/rdv.log" && break; sleep 0.5; done
sleep 2
KR_KEY_PASSWORD=operatore-e2e-1 DISPLAY=:78 timeout 120 "$RB/KorgRemote" --connect="$DEV" --unattended \
  --selftest="$W/keys.png" --selftest-keys=ctrl-alt-del >"$W/client-keys.log" 2>&1
check "combination disabled on the server: not offered to the operator" "grep -q 'ctrl-alt-del not enabled' '$W/client-keys.log'"
cp "$W/srv/rendezvous.bak" "$W/srv/rendezvous.ini"
XEV_LINES=$(wc -l <"$W/xev.log")

echo "== second session forced through the relay ([Server] Transport=relay)"
sed -i 's#^Transport=auto#Transport=relay#' "$C/client.ini"
KR_KEY_PASSWORD=operatore-e2e-1 DISPLAY=:78 timeout 120 "$RB/KorgRemote" --connect="$DEV" --unattended \
  --selftest="$W/relay.png" --selftest-input=500,350,relay >"$W/client-relay.log" 2>&1
RC=$?
grep SELFTEST "$W/client-relay.log"
check "session through the relay ok (exit $RC)" "[ $RC -eq 0 ] && grep -q 'SELFTEST OK: desktop 1024x768.*relay' '$W/client-relay.log'"
sleep 6   # relay statistics interval
check "the relay forwarded the session (relay.json)" "grep -q '\"totalPairings\": [1-9]' '$W/srv/status/relay.json'"
TYPED2=korg8$(tail -n +$((XEV_LINES + 1)) "$W/xev.log" | grep -A4 '^KeyPress' | grep -o 'keysym 0x[0-9a-f]*, [A-Za-z0-9_]*' | awk '{print $3}' | tr -d '\n')
check "input through the relay typed 'relay' (all: '$TYPED2')" "[ '$TYPED2' = 'korg8relay' ]"
sed -i 's#^Transport=relay#Transport=auto#' "$C/client.ini"

echo "== attended session: access password, then the approval window clicked by the 'user'"
APPROVALS=$(grep -c 'approval-requested' "$W"/audit-host/*.jsonl)
KR_KEY_PASSWORD=operatore-e2e-1 DISPLAY=:78 timeout 60 "$RB/KorgRemote" --connect="$DEV" \
  --selftest="$W/att-nopwd.png" >"$W/client-att-nopwd.log" 2>&1
RC=$?
check "attended session without the password refused (exit $RC)" "[ $RC -ne 0 ] && grep -q 'SELFTEST FAILED: Sessione chiusa: password di accesso errata' '$W/client-att-nopwd.log'"
KR_ACCESS_PASSWORD=sbagliata KR_KEY_PASSWORD=operatore-e2e-1 DISPLAY=:78 timeout 60 "$RB/KorgRemote" --connect="$DEV" \
  --selftest="$W/att-wrong.png" >"$W/client-att-wrong.log" 2>&1
RC=$?
check "attended session with a wrong password refused (exit $RC)" "[ $RC -ne 0 ] && grep -q 'password di accesso errata' '$W/client-att-wrong.log'"
check "a wrong password does not show the request to the user" "[ \$(grep -c 'approval-requested' '$W'/audit-host/*.jsonl) -eq $APPROVALS ]"
if python3 -c 'import Xlib' 2>/dev/null; then
  KR_ACCESS_PASSWORD=accesso-e2e-7 KR_KEY_PASSWORD=operatore-e2e-1 DISPLAY=:78 timeout 120 "$RB/KorgRemote" \
    --connect="$DEV" --selftest="$W/attended.png" >"$W/client-att.log" 2>&1 & CP=$!
  python3 -I "$K/tests/e2e/approve-window.py" :77 allow 30 "$W/approval-window.png" >"$W/approve.log" 2>&1
  check "approval window shown on the assisted computer ($(cat "$W/approve.log"))" "grep -q 'found, clicked allow' '$W/approve.log'"
  wait $CP; RC=$?
  grep SELFTEST "$W/client-att.log"
  check "attended session approved by the user (exit $RC)" "[ $RC -eq 0 ] && grep -q 'SELFTEST OK: desktop 1024x768' '$W/client-att.log'"
  check "host audit: approval requested and approved" "grep -q 'approval-requested' '$W'/audit-host/*.jsonl && grep -q '\"approved\"' '$W'/audit-host/*.jsonl"
else
  echo "  [SKIP] approval window click (python3-xlib not installed)"
fi

echo "== revocation of the operator published"
"$CA" revoke "$W/ca" 2 >/dev/null && "$CA" crl "$W/ca" 30 >/dev/null && cp "$W/ca/revocation.krl" "$W/srv/publish/"
for i in $(seq 1 40); do grep -q 'revocation list 1 published' "$W/rdv.log" && break; sleep 0.25; done
sleep 1
KR_KEY_PASSWORD=operatore-e2e-1 DISPLAY=:78 timeout 120 "$RB/KorgRemote" --connect="$DEV" --unattended \
  --selftest="$W/revoked.png" >"$W/client2.log" 2>&1
RC=$?
grep SELFTEST "$W/client2.log"
check "revoked operator refused" "[ $RC -ne 0 ] && grep -q 'revoc' '$W/client2.log'"
check "the host keeps the list (cache)" "[ -f '$C/security/revocation.krl' ]"

echo "== automatic configuration: server made by the configurator, computer configured by itself"
A=$W/auto
KR_CA_PASSWORD=ca-password-e2e "$CFG" --dir="$A/srv" --init "--server-name=Server e2e àè" --public-host=127.0.0.1 \
  --rdv-tcp=31910 --rdv-udp=31911 --relay-port=31902 --relay-host=127.0.0.1 --prov-port=31913 --disc-port=31914 \
  --devices=manual --operators=manual --unattended=1 --autostart=1 >"$W/config-init.log" 2>&1
check "server folder written by the configurator" "[ -f '$A/srv/rendezvous.ini' ] && [ -f '$A/srv/ca/ca.key' ] && grep -q 'Enabled=1' '$A/srv/rendezvous.ini'"
start_server rdv2 "$UNIT_DIR/korgremote-rendezvous.service" "$SB/KorgRemoteRendezvous" --config="$A/srv/rendezvous.ini"
for i in $(seq 1 40); do grep -q 'provisioning: listening' "$W/rdv2.log" 2>/dev/null && break; sleep 0.25; done
check "provisioning service listening" "grep -q 'provisioning: listening on HTTP 31913' '$W/rdv2.log'"
AUTOSTART=$XDG_CONFIG_HOME/autostart/korgremote.desktop
check "start at logon not touched while the server leaves it to the user" "[ ! -e '$AUTOSTART' ]"
# the new computer knows only the server address (= the user's choice in the wizard)
DISPLAY=:77 "$RB/KorgRemote" --datadir="$A/pc" --server=127.0.0.1:31913 --minimized >"$W/auto-pc.log" 2>&1 & PIDS+=($!)
for i in $(seq 1 60); do "$CFG" --dir="$A/srv" --list 2>/dev/null | grep -q 'pending.*Computer' && break; sleep 0.5; done
check "the computer configured itself" "grep -q 'RendezvousHost=127.0.0.1' '$A/pc/host.ini' && grep -q 'RendezvousTcpPort=31910' '$A/pc/host.ini' && [ -f '$A/pc/ca.pub' ]"
check "its certificate request waits in the configurator" "'$CFG' --dir='$A/srv' --list | grep -q 'pending.*Computer'"
KR_CA_PASSWORD=ca-password-e2e "$CFG" --dir="$A/srv" --approve-all >"$W/config-approve.log" 2>&1
DEV2=$(grep -o 'KR-[0-9-]*' "$W/config-approve.log" | head -1)
check "approved in the configurator ($DEV2)" "[ -n '$DEV2' ]"
for i in $(seq 1 90); do grep -q "registered $DEV2" "$W/rdv2.log" && break; sleep 0.5; done
check "certificate received by the computer" "[ -f '$A/pc/device.krc' ]"
check "computer registered with its certified id" "grep -q 'registered $DEV2' '$W/rdv2.log'"
for i in $(seq 1 20); do [ -f "$AUTOSTART" ] && break; sleep 0.5; done
check "start at logon turned on by the server" "grep -q 'KorgRemote\" --minimized' '$AUTOSTART' && ! grep -q 'Hidden=true' '$AUTOSTART'"
# operator of this server: key and certificate of its CA, server address only
mkdir -p "$A/op"
KR_KEY_PASSWORD=operatore-e2e-2 "$CA" keygen "$A/op/operatore.key" "$A/op.pub" >/dev/null
KR_CA_PASSWORD=ca-password-e2e "$CA" operator "$A/srv/ca" "$A/op.pub" anna.verdi "Anna Verdi" operator 30 >/dev/null
cp "$A/srv/ca/issued/anna.verdi.krc" "$A/op/operatore.krc"
KR_KEY_PASSWORD=operatore-e2e-2 DISPLAY=:78 timeout 120 "$RB/KorgRemote" --datadir="$A/op" --server=127.0.0.1:31913 \
  --connect="$DEV2" --unattended --selftest="$W/auto.png" >"$W/auto-client.log" 2>&1
RC=$?
grep SELFTEST "$W/auto-client.log"
check "session with the automatically configured computer (exit $RC)" "[ $RC -eq 0 ] && grep -q 'SELFTEST OK: desktop 1024x768' '$W/auto-client.log'"

echo "== result: passed $PASS, failed $FAIL   (logs in $W)"
[ $FAIL -eq 0 ]
