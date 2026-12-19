#!/bin/bash
# Korg Remote - Debian / Ubuntu packages (amd64).
#
#   packaging/debian/build-debs.sh [--rebuild] [output-dir]
#
# Packages (all install the programs in /opt/korgremote, links in /usr/bin):
#   korgremote             one program to receive assistance (resident process
#                          at login, /etc/xdg/autostart) and to give it; replaces
#                          korgremote-host and korgremote-client (<= 0.9)
#   korgremote-admin       administration console, server configurator,
#                          KorgRemoteCA (command line)
#   korgremote-rendezvous  rendezvous server, systemd service (user korgremote)
#   korgremote-relay       relay server, systemd service (user korgremote)
#
# --rebuild  recompiles everything from scratch first (lazbuild -B).
# Output: <output-dir> (default packaging/out) with the .deb files and SHA256SUMS.
set -euo pipefail
umask 022
K=$(cd "$(dirname "$0")/../.." && pwd)
P=$K/packaging/debian
REBUILD=0
if [ "${1:-}" = "--rebuild" ]; then REBUILD=1; shift; fi
OUT=${1:-$K/packaging/out}
VERSION=$(grep -o "KR_PRODUCT_VERSION = '[^']*'" "$K/common/KorgRemoteCommon/src/KRTypes.pas" | cut -d"'" -f2)
DEBREV=1
ARCH=$(dpkg --print-architecture)
MAINTAINER=${KR_MAINTAINER:-"Sammarco Francesco <francesco.sammarco@gmail.com>"}
LAZ=${LAZBUILD_OPTS:---lazarusdir=/usr/lib/lazarus/3.0}

# libraries the programs open at run time (dlopen: not visible to dpkg-shlibdeps)
# (GTK2, X11, libc: computed by dpkg-shlibdeps; t64 names = Ubuntu 24.04+, Debian 13+)
DEP_X11_RUNTIME="libxtst6, libxfixes3, libxext6, libxrandr2, libxi6, libxkbcommon0, libzstd1"

if [ $REBUILD = 1 ]; then
  echo "== rebuild"
  for p in remote/KorgRemote/KorgRemote.lpi remote/KorgRemoteAdmin/KorgRemoteAdmin.lpi \
           server/KorgRemoteServerConfig/KorgRemoteServerConfig.lpi \
           server/KorgRemoteRendezvous/KorgRemoteRendezvous.lpi server/KorgRemoteRelay/KorgRemoteRelay.lpi; do
    lazbuild $LAZ -B "$K/$p" >/dev/null || { echo "build failed: $p"; exit 1; }
  done
  "$K/tools/KorgRemoteCA/build.sh" >/dev/null || { echo "build failed: KorgRemoteCA"; exit 1; }
fi
declare -A BIN=(
  [KorgRemote]=$K/remote/build/KorgRemote
  [KorgRemoteAdmin]=$K/remote/build/KorgRemoteAdmin
  [KorgRemoteServerConfig]=$K/server/build/KorgRemoteServerConfig
  [KorgRemoteCA]=$K/tools/KorgRemoteCA/build/KorgRemoteCA
  [KorgRemoteRendezvous]=$K/server/build/KorgRemoteRendezvous
  [KorgRemoteRelay]=$K/server/build/KorgRemoteRelay
)
for b in "${!BIN[@]}"; do [ -x "${BIN[$b]}" ] || { echo "missing ${BIN[$b]} (build first or use --rebuild)"; exit 1; }; done

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$OUT"
rm -f "$OUT"/korgremote*.deb "$OUT"/SHA256SUMS

# shared-library dependencies of a binary, as dpkg-shlibdeps computes them
shlibdeps() {
  local tmp; tmp=$(mktemp -d)
  mkdir -p "$tmp/debian"
  printf 'Source: korgremote\n\nPackage: x\nArchitecture: any\n' >"$tmp/debian/control"
  (cd "$tmp" && dpkg-shlibdeps -O "$@" 2>/dev/null | sed -n 's/^shlibs:Depends=//p')
  rm -rf "$tmp"
}

# new_pkg <name> <description-first-line> <depends> [recommends] [replaces]
new_pkg() {
  D=$STAGE/$1
  mkdir -p "$D/DEBIAN" "$D/opt/korgremote" "$D/usr/bin" "$D/usr/share/doc/$1"
  install -m 644 "$P/files/copyright" "$D/usr/share/doc/$1/copyright"
  PKG=$1; DESC=$2; DEPS=$3; RECS=${4:-}; REPL=${5:-}
}

add_bin() { # add_bin <program> [link-name]
  install -m 755 "${BIN[$1]}" "$D/opt/korgremote/$1"
  strip --strip-all "$D/opt/korgremote/$1"
  [ -n "${2:-}" ] && ln -s "/opt/korgremote/$1" "$D/usr/bin/$2"
  return 0
}

# 0.12.1: logo of the project (branding/, made by branding/make-branding.py)
# in the sizes of the hicolor theme, in place of the provisional SVG
add_icon() {
  local n
  for n in 16 22 24 32 48 64 128 256 512; do
    install -D -m 644 "$K/branding/png/korgremote-$n.png" \
      "$D/usr/share/icons/hicolor/${n}x${n}/apps/korgremote.png"
  done
  install -D -m 644 "$K/branding/png/korgremote-256.png" "$D/usr/share/pixmaps/korgremote.png"
}

finish_pkg() { # finish_pkg <long description lines...>
  local size
  size=$(du -sk --exclude=DEBIAN "$D" | cut -f1)
  {
    echo "Package: $PKG"
    echo "Version: $VERSION-$DEBREV"
    echo "Architecture: $ARCH"
    echo "Maintainer: $MAINTAINER"
    echo "Installed-Size: $size"
    echo "Depends: $DEPS"
    [ -n "$RECS" ] && echo "Recommends: $RECS"
    if [ -n "$REPL" ]; then
      echo "Provides: $REPL"
      echo "Replaces: $REPL"
      echo "Conflicts: $REPL"
    fi
    echo "Section: net"
    echo "Priority: optional"
    echo "Homepage: https://azienda.local/korgremote"
    echo "Description: $DESC"
    for l in "$@"; do echo " $l"; done
  } >"$D/DEBIAN/control"
  # every file under /etc is a configuration file (kept on upgrade / remove)
  if [ -d "$D/etc" ]; then
    (cd "$D" && find etc -type f | sed 's#^#/#' | sort) >"$D/DEBIAN/conffiles"
  fi
  for s in postinst prerm postrm; do
    [ -f "$D/DEBIAN/$s" ] && chmod 755 "$D/DEBIAN/$s"
  done
  dpkg-deb --root-owner-group -Zxz --build "$D" "$OUT/${PKG}_${VERSION}-${DEBREV}_${ARCH}.deb" >/dev/null
  echo "  $(basename "$OUT/${PKG}_${VERSION}-${DEBREV}_${ARCH}.deb")"
}

LIBC_GUI=$(shlibdeps "${BIN[KorgRemote]}")
LIBC_CON=$(shlibdeps "${BIN[KorgRemoteRelay]}")

echo "== packages $VERSION-$DEBREV ($ARCH) -> $OUT"

# ---------------------------------------------------------------- korgremote
new_pkg korgremote "Korg Remote - assistenza remota (ricevere e dare)" \
  "$LIBC_GUI, $DEP_X11_RUNTIME" "libayatana-appindicator3-1" "korgremote-host, korgremote-client"
add_bin KorgRemote korgremote
add_icon
install -D -m 644 "$P/files/korgremote.desktop" "$D/usr/share/applications/korgremote.desktop"
install -D -m 644 "$P/files/korgremote-autostart.desktop" "$D/etc/xdg/autostart/korgremote.desktop"
install -D -m 644 "$P/files/host.ini.example" "$D/usr/share/doc/$PKG/examples/host.ini"
install -D -m 644 "$P/files/client.ini.example" "$D/usr/share/doc/$PKG/examples/client.ini"
install -D -m 644 "$P/files/config.ini.example" "$D/usr/share/doc/$PKG/examples/config.ini"
finish_pkg \
  "Un solo programma per ricevere assistenza dagli operatori IT autorizzati" \
  "(ID del computer, approvazione dell'utente, sessioni cifrate, audit) e per" \
  "darla ad altri computer (visualizzazione, mouse, tastiera, più monitor)." \
  "Al primo avvio chiede solo il server aziendale (trovato in rete) e si" \
  "configura da solo; si avvia all'accesso di ogni utente (sessione X11)."

# ---------------------------------------------------------------- admin
new_pkg korgremote-admin "Korg Remote - console di amministrazione e CA" \
  "$LIBC_GUI"
add_bin KorgRemoteAdmin korgremote-admin
add_bin KorgRemoteServerConfig korgremote-server-config
add_bin KorgRemoteCA korgremote-ca
add_icon
install -D -m 644 "$P/files/korgremote-admin.desktop" "$D/usr/share/applications/korgremote-admin.desktop"
install -D -m 644 "$P/files/korgremote-server-config.desktop" "$D/usr/share/applications/korgremote-server-config.desktop"
finish_pkg \
  "Autorità di certificazione aziendale, certificati di computer e operatori," \
  "revoche, policy di accesso, pubblicazione sul rendezvous, stato dei server" \
  "e consultazione dei registri. Configuratore grafico del server con le" \
  "richieste di certificato dei computer. Comprende lo strumento korgremote-ca."

# ---------------------------------------------------------------- servers
server_scripts() { # server_scripts <unit> <start-condition-file or ''>
  local unit=$1 need=$2
  cat >"$D/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = "configure" ]; then
  if ! getent passwd korgremote >/dev/null; then
    adduser --system --group --home /var/lib/korgremote --no-create-home \\
      --gecos "Korg Remote servers" korgremote >/dev/null
  fi
  install -d -o korgremote -g korgremote -m 750 /var/lib/korgremote /var/lib/korgremote/status
  install -d -o korgremote -g korgremote -m 770 /var/lib/korgremote/publish
  install -d -o korgremote -g korgremote -m 770 /var/lib/korgremote/enroll
  if [ -d /run/systemd/system ]; then
    systemctl daemon-reload >/dev/null || true
    systemctl enable $unit >/dev/null 2>&1 || true
    if [ -z "$need" ] || [ -f "$need" ]; then
      systemctl restart $unit || true
    else
      echo "korgremote: copiare la chiave pubblica della CA in $need, poi: systemctl start $unit"
    fi
  fi
fi
exit 0
EOF
  cat >"$D/DEBIAN/prerm" <<EOF
#!/bin/sh
set -e
if [ -d /run/systemd/system ] && [ "\$1" = "remove" ]; then
  systemctl stop $unit >/dev/null 2>&1 || true
  systemctl disable $unit >/dev/null 2>&1 || true
fi
exit 0
EOF
  cat >"$D/DEBIAN/postrm" <<EOF
#!/bin/sh
set -e
if [ -d /run/systemd/system ]; then
  systemctl daemon-reload >/dev/null 2>&1 || true
fi
if [ "\$1" = "purge" ]; then
  # audit and status are company records: never deleted automatically
  echo "korgremote: dati e registri conservati in /var/lib/korgremote (utente korgremote)"
fi
exit 0
EOF
}

new_pkg korgremote-rendezvous "Korg Remote - server rendezvous" "$LIBC_CON, adduser, systemd"
add_bin KorgRemoteRendezvous
install -D -m 644 "$K/server/config/rendezvous.ini" "$D/etc/korgremote/rendezvous.ini"
install -D -m 644 "$K/server/systemd/korgremote-rendezvous.service" "$D/lib/systemd/system/korgremote-rendezvous.service"
install -D -m 644 "$K/server/README.md" "$D/usr/share/doc/$PKG/README.md"
server_scripts korgremote-rendezvous /etc/korgremote/ca.pub
finish_pkg \
  "Registrazione dei computer con identità certificata, ricerca dei computer," \
  "pubblicazione di revoche e policy firmate dalla CA, stato e audit." \
  "Configurazione automatica dei computer (TCP 5903, ricerca UDP 5904)." \
  "Porte: TCP 5900, UDP 5901. Richiede /etc/korgremote/ca.pub."

new_pkg korgremote-relay "Korg Remote - server relay" "$LIBC_CON, adduser, systemd"
add_bin KorgRemoteRelay
install -D -m 644 "$K/server/config/relay.ini" "$D/etc/korgremote/relay.ini"
install -D -m 644 "$K/server/systemd/korgremote-relay.service" "$D/lib/systemd/system/korgremote-relay.service"
install -D -m 644 "$K/server/README.md" "$D/usr/share/doc/$PKG/README.md"
server_scripts korgremote-relay ''
finish_pkg \
  "Inoltra le sessioni quando la connessione diretta non è possibile." \
  "Vede solo dati cifrati. Porta TCP 5902. Componente indipendente."

(cd "$OUT" && sha256sum korgremote*.deb >SHA256SUMS)
echo "== done: $(ls "$OUT"/*.deb | wc -l) packages, SHA256SUMS"
