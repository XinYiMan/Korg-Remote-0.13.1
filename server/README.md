# Korg Remote – server

| Programma | Ruolo |
|---|---|
| `KorgRemoteRendezvous` | registrazione dei computer (ID certificato con prova firmata), ricerca dei computer con limite per richiedente, pubblicazione di revoche e policy (annunci N9), stato `online.json`, audit |
| `KorgRemoteRelay` | inoltro quando la connessione diretta non è possibile; limite di banda per sessione; statistiche `relay.json`. Vede solo record cifrati |
| `KorgRemoteServerConfig` | configuratore grafico: cartella del server, porte, CA, richieste di certificato dei computer e degli operatori, revoche, avvio dei servizi (anche senza finestra: `--init`, `--list`, `--approve-all`; `--no-splash` senza schermata di avvio) |

Il rendezvous comprende il **servizio di configurazione automatica**
(`common/KRProvisioningService.pas`, sezioni `[Provisioning]` ed `[Enrollment]`
di `rendezvous.ini`): ricerca in rete UDP 5904, configurazione e certificati via
HTTP TCP 5903. Procedura completa: `docs/PROVISIONING.md`.

Compilazione: `./build.sh` → `build/` (compila ed esegue anche
`tests/provisioning/KRProvisioningTest`). Configurazioni di esempio in `config/`,
unità systemd in `systemd/` (utente `korgremote`, `/opt/korgremote`,
`/etc/korgremote`, `/var/lib/korgremote`). Entrambi si fermano in ordine con
SIGTERM e scrivono il log sullo standard output (journald).

La logica è in unità testabili (`KorgRemoteRendezvous/src/KRRendezvousService.pas`,
`KorgRemoteRelay/src/KRRelayService.pas`): il test d'integrazione del Manager in
modalità sicura usa il vero servizio rendezvous.

Installazione: pacchetti `korgremote-rendezvous` e `korgremote-relay`
(`packaging/debian/build-debs.sh`), procedura in `docs/INSTALL.md` §4. Le unità
systemd fanno girare i servizi senza privilegi e con le restrizioni di sistema
(`systemd-analyze security`: esposizione 1.7).
Porte: TCP 5900 e UDP 5901 (rendezvous), TCP 5902 (relay), TCP 5903 e UDP 5904
(configurazione automatica, se attivata).
