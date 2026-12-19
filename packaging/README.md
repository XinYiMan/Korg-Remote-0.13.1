# Korg Remote – pacchetti

## Debian / Ubuntu (`debian/build-debs.sh`)

```sh
packaging/debian/build-debs.sh --rebuild          # ricompila tutto, poi crea i pacchetti
packaging/debian/build-debs.sh [cartella]         # usa i programmi già compilati
```
Il risultato va in `packaging/out/`: quattro `.deb` e `SHA256SUMS`. La versione
viene da `KR_PRODUCT_VERSION` (`common/KorgRemoteCommon/src/KRTypes.pas`); il
manutentore è Sammarco Francesco <francesco.sammarco@gmail.com> (si può cambiare
con `KR_MAINTAINER="Nome <email>"`).

Le dipendenze verso le librerie collegate (GTK2, X11, libc) le calcola
`dpkg-shlibdeps`, con i nomi "t64" di Ubuntu 24.04+ e Debian 13+. Quelle
aperte a run-time (XTest, XFixes, XRandR, XInput, Xext, xkbcommon, zstd) sono
elencate nello script.

| File in `debian/files/` | Uso |
|---|---|
| `korgremote-*.desktop` | voci di menu |
| `korgremote-host-autostart.desktop` | `/etc/xdg/autostart`: componente residente |
| `host.ini.example`, `client.ini.example` | esempi di configurazione aziendale (`/usr/share/doc/…/examples`) |
| `copyright` | licenze (Korg Remote: **MIT**) |

Icona (0.12.1): il logo del progetto in 16…512 px, da `branding/png/korgremote-<N>.png`
(generati da `branding/make-branding.py`), installato in
`/usr/share/icons/hicolor/<N>x<N>/apps/korgremote.png` e `/usr/share/pixmaps/`;
sostituisce l'icona SVG provvisoria (copiata in `backup/`).

Unità systemd e configurazioni dei server: `server/systemd/`, `server/config/`.

## Verifica dei pacchetti

```sh
apt-get install -s packaging/out/*.deb             # risoluzione delle dipendenze (simulazione)
R=$(mktemp -d); for f in packaging/out/*.deb; do dpkg-deb -x "$f" "$R"; done
KR_INSTALL_ROOT=$R KR_SERVERS_SYSTEMD=1 tests/e2e/run-e2e.sh
```
L'ultima riga esegue la prova end-to-end con i programmi e le configurazioni
**estratti dai pacchetti**. I server girano come servizi systemd dell'utente
con le restrizioni delle unità dei pacchetti (escluse quelle sui percorsi, che
richiedono le cartelle installate). Risultato al 2026-11-21: 25/25, due esecuzioni.

## Windows, macOS

Non realizzati: vedere `docs/INSTALL.md` §9 per ciò che manca.
