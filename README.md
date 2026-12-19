# Korg Remote

Controllo remoto aziendale (Free Pascal / Lazarus): gli operatori IT
autorizzati assistono e controllano i computer dell'azienda, con identità
certificate da una CA aziendale, sessioni cifrate, policy firmate, approvazione
dell'utente e audit.

Versione 0.13.1 – Linux (X11); Windows compilato, provato con i test automatici e
in assistenza reale fra due PC (prove dell'utente).
Stato delle fasi e verifiche: [`docs/STATUS.md`](docs/STATUS.md).

Schermo, mouse e tastiera, chat, **file nei due sensi**, combinazioni come
**Ctrl+Alt+Canc**; interfaccia in italiano, inglese, francese, spagnolo e
cinese semplificato.

Un solo programma, **KorgRemote**, per ricevere assistenza e per darla. Al primo
avvio chiede solo il server aziendale (trovato in rete) e si configura da solo;
il server si prepara con il configuratore grafico **KorgRemoteServerConfig**
([`docs/PROVISIONING.md`](docs/PROVISIONING.md)).

| Documento | Per chi |
|---|---|
| **Manuale completo**: [italiano](docs/manuale/korg-remote-it.md), [English](docs/manuale/korg-remote-en.md), [français](docs/manuale/korg-remote-fr.md), [español](docs/manuale/korg-remote-es.md), [简体中文](docs/manuale/korg-remote-zh.md) (anche `.html`, da aprire nel browser) | tutti: utenti, tecnici, amministratori |
| [`docs/PROVISIONING.md`](docs/PROVISIONING.md) | amministratori: configuratore del server, configurazione automatica dei computer |
| [`docs/INSTALL.md`](docs/INSTALL.md) | amministratori: pacchetti, server, CA, distribuzione, aggiornamenti |
| [`docs/PROVA_WINDOWS.md`](docs/PROVA_WINDOWS.md) | prova su Windows |
| [`docs/GUIDA_UTENTE.md`](docs/GUIDA_UTENTE.md) | utenti assistiti e operatori |
| [`docs/SECURITY.md`](docs/SECURITY.md) | modello di sicurezza e procedure |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md), [`docs/PROTOCOL.md`](docs/PROTOCOL.md) | sviluppatori |
| [`docs/PROJECT_ANALYSIS.md`](docs/PROJECT_ANALYSIS.md) | analisi delle tre librerie |

| Cartella | Contenuto |
|---|---|
| `input/`, `screen/`, `network/` | KorgInputLibrary, KorgScreenLibrary, KorgNetworkLibrary (indipendenti) |
| `common/` | KorgRemoteCommon: tipi, protocollo, configurazione, audit |
| `security/` | KorgRemoteSecurity: crittografia, certificati, chiavi, policy, CA |
| `remote/` | KorgRemoteManager, KorgRemote (ricevere e dare assistenza), KorgRemoteAdmin |
| `server/` | KorgRemoteRendezvous (con il provisioning), KorgRemoteRelay, KorgRemoteServerConfig, configurazioni, unità systemd |
| `tools/` | KorgRemoteCA (riga di comando) |
| `tests/e2e/` | prova end-to-end con i programmi reali |
| `tests/provisioning/` | test d'integrazione della configurazione automatica |
| `packaging/` | pacchetti Debian/Ubuntu |
| `thirdparty/` | librerie crittografiche di Xor-el (MIT) devi decomprimere la cartella |
| `branding/` | logo del progetto, icone (`.ico`, PNG 16…512 px) e lo script che le genera |

Compilazione: `remote/build.sh`, `server/build.sh`, `tools/KorgRemoteCA/build.sh`
(Lazarus 3.0, FPC 3.2.2, Indy 10); pacchetti: `packaging/debian/build-debs.sh --rebuild`.
Windows: `build-windows.bat` (e `build-windows.bat test`).

**Logo e icone.** Il logo (`branding/logo-originale.png`) è l'icona di
KorgRemote, KorgRemoteAdmin e KorgRemoteServerConfig (Windows: icona dell'`.exe`;
Linux: icona della finestra, dell'area di notifica e del menu) e compare nella
schermata di avvio e nella scheda **Crediti**. Dopo una modifica del logo:
`python3 branding/make-branding.py` e ricompilare.

## Crediti

Korg Remote è stato realizzato da **Sammarco Francesco**
(contatti: francesco.sammarco@gmail.com).

Korg Remote è software open source, distribuito con **licenza MIT**
(Copyright (c) 2026 Sammarco Francesco; testo completo nel file
[`LICENSE`](LICENSE)). È fornito "così com'è", senza garanzie di
alcun tipo. L'autore non si assume alcuna responsabilità per danni, diretti o
indiretti, derivanti dall'uso del software: chi lo usa lo fa sotto la propria
responsabilità.

Gli stessi crediti sono nella scheda **Crediti** di KorgRemote,
KorgRemoteAdmin e KorgRemoteServerConfig, e si stampano con `--credits`
(KorgRemoteRendezvous, KorgRemoteRelay) o `KorgRemoteCA credits`.
