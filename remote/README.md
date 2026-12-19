# Korg Remote – applicazioni

| Cartella | Contenuto |
|---|---|
| `KorgRemoteManager/` | motore applicativo (package, nessuna LCL) – vedi il suo README |
| `KorgRemoteUI/` | codice comune alle applicazioni LCL (ponte eventi → thread principale, `KRUILang` (lingua dell'interfaccia, 0.13.0), cartella dei dati, avvio automatico, segnali), `KRUICredits` (scheda Crediti), `KRUILogo` (logo incorporato e schermata di avvio, 0.12.1) e `KRProvisionClient` (configurazione automatica, senza LCL) |
| `KorgRemote/` | **l'applicazione unica**: ricevere assistenza e darla (fino alla 0.9 erano KorgRemoteHost e KorgRemoteClient) |
| `KorgRemoteSAS/` | solo Windows (0.13.0): piccolo servizio che apre la schermata di Ctrl+Alt+Canc; `--install`, `--uninstall`, `--status` |
| `KorgRemoteAdmin/` | console di amministrazione: CA, computer, operatori, policy, pubblicazione, stato dei server, registri |
| `build/` | eseguibili |

Compilazione: `./build.sh` (Manager + test + applicazioni). Le finestre sono
costruite via codice con componenti LCL standard (nessun `.lfm`).

> **Sicurezza** (fase 6): con i certificati aziendali le sessioni sono cifrate
> e autenticate (procedure in `docs/SECURITY.md`). La modalità di sviluppo NON
> sicura resta solo se attivata esplicitamente su entrambi i lati.

## KorgRemote

Un solo eseguibile, tre schede:

* **Ricevi assistenza** (`uHostPanel`, ex KorgRemoteHost): ID del computer
  (copiabile), stato del server, sessioni con **Sospendi / Riprendi
  controllo**, **Solo visualizzazione**, **Interrompi**, **Interrompi tutte**;
  finestra di approvazione (`uHostApproval`); configurazione, registro e audit.
  Con il server configurato in automatico chiede da solo il certificato del
  computer, aspetta l'approvazione se serve, si riavvia quando arriva e lo
  rinnova. Residente nell'area di notifica: chiudere la finestra la nasconde.
* **Dai assistenza** (`uClientPanel`, ex KorgRemoteClient): ID da assistere,
  modalità, recenti e salvati, una scheda per sessione con il visualizzatore
  (`uViewer`). Il servizio operatore parte alla prima connessione (la password
  della chiave si chiede allora, non a ogni avvio). Senza abilitazione:
  **Richiedi l'abilitazione a dare assistenza** (`uOperatorRequest`).
  Schermo intero (pulsante o Ctrl+Alt+Invio): dalla 0.12.1 una piccola barra
  in alto al centro, visibile per qualche secondo all'ingresso e ogni volta
  che il mouse tocca il bordo superiore, con **Esci da schermo intero** e
  **Disconnetti**. Corretto anche il ritorno alla finestra normale su Linux
  (vedi `docs/STATUS.md`, 0.12.1).
* **Informazioni**: versione, cartella dei dati, file di configurazione.

Al primo avvio, se nessun server è configurato, `uSetupWizard` chiede solo il
server aziendale (elenco dei server trovati nella rete). Le operazioni di rete
della configurazione automatica girano in un thread (`uJobs`).

Cartella dei dati: `--datadir`, `KR_DATA_DIR`, `DataDir` in `config.ini`
accanto all'eseguibile, altrimenti `C:\korgremote\` (Windows) o
`~/.config/korgremote/` (Linux). Dettagli: `docs/PROVISIONING.md`.

Un solo processo per computer e cartella dei dati riceve assistenza; un secondo
avvio mostra un messaggio (o, con `--connect`, apre solo «Dai assistenza»).

Opzioni: `--minimized`, `--datadir=`, `--host-config=`, `--client-config=`,
`--server=<indirizzo[:porta]>|auto` (configurazione senza domande), `--no-host`,
`--no-setup`, `--no-splash` (niente schermata di avvio; non compare mai con
`--minimized` né in `--selftest`), `--connect=<ID> [--unattended] [--viewonly]`,
`--selftest=<png> [--selftest-input=<x>,<y>,<testo>]` (prove automatiche,
implica `--no-host`).

## Logo e icone (0.12.1)

* Icona degli eseguibili: `KorgRemote.ico` accanto a `KorgRemote.lpi` (e
  così per KorgRemoteAdmin e KorgRemoteServerConfig), voce `<Icon Value="0"/>`
  nel `.lpi`: lazbuild la mette nel `.res` come `MAINICON`, che la LCL usa
  come `Application.Icon` su Windows e su Linux (finestre, area di notifica).
  Le voci dell'`.ico` sono BMP: la LCL 3.0 non legge le voci PNG.
* Logo nei programmi: `KorgRemoteUI/KRUILogo.inc` (PNG 256 px incorporato,
  nessun file da distribuire). `KRUISplashShow` / `KRUISplashDone` attorno a
  `Application.CreateForm` mostrano la schermata di avvio per almeno 1,5 s
  (un clic la chiude); `KRUILogoImage` è usata dalla scheda Crediti.
* Tutto si rigenera da `branding/logo-originale.png` con
  `python3 branding/make-branding.py`.

## Prova rapida in laboratorio (un computer o due in LAN)

1. Server (da `network/KorgNetworkLibrary/examples`, ricompilati in fase 5):
   `./Korg.Rendezvous.Server 5900 5901 <IP-del-relay> 5902` e `./Korg.Relay.Server 5902`.
2. Computer assistito: `build/KorgRemote`, scheda Ricevi assistenza → Configurazione:
   server, *Modalità di sviluppo NON sicura*, eventualmente *Accesso non
   presidiato*; **Salva e riavvia**. Annotare l'ID mostrato in alto.
3. Computer dell'operatore: in `~/.config/korgremote/client.ini`
   ```ini
   [Server]
   RendezvousHost=<IP del server>
   ; Transport=auto (predefinito) | tcp (senza UDP) | relay (sempre tramite relay)
   [Security]
   AllowInsecureDevelopment=1
   ```
   poi `build/KorgRemote --no-host`, scheda Dai assistenza, inserire l'ID e **Connetti**. In modalità
   assistenza il computer assistito mostra la richiesta di approvazione.

## Verifiche eseguite (2026-11-21, Linux X11, un computer)

* `KorgRemoteClient --selftest` contro `KorgRemoteHost` reale con cattura X11
  vera: desktop 2304×1440 ricostruito, forma del cursore ricevuta (XFixes),
  RTT 1 ms, UDP diretto. Confronto con una cattura diretta immediata: zone
  invariate identiche al pixel; le differenze sono righe intere di testo che
  stava scorrendo (finestra di terminale attiva), nessun artefatto di codifica.
* L'host resta registrato con lo stesso ID oltre i 120 s del server (dopo la
  correzione N7 della libreria di rete).
* Chiusura con SIGTERM: sessioni chiuse e `service-stop` nell'audit.
* **Non verificato**: iniezione reale di mouse e tastiera attraverso le
  applicazioni (non è stata eseguita sul desktop in uso durante lo sviluppo;
  coperta dai test in-process con il backend `recording` e dai test della
  libreria input) – da provare manualmente, idealmente fra due computer (fase 8).
* Windows / macOS: non compilate né provate in questa fase.

## Limiti noti

* L'ID dell'host è assegnato dal server a ogni avvio (casuale): un ID stabile
  richiede l'autorizzazione delle registrazioni (KorgNetworkLibrary N1),
  realizzata lato server nella fase 7.
* Il visualizzatore riceve i tasti tramite gli eventi LCL: alcune
  combinazioni gestite dal sistema o dal window manager locale (Alt+Tab,
  Ctrl+Alt+Canc, tasti multimediali globali) non arrivano al computer remoto.
* Elenco "computer salvati" locale (file INI): l'elenco aziendale dei
  dispositivi autorizzati arriverà dal server nella fase 7.
* Sorgente del cursore solo X11; Windows (GetCursorInfo) da realizzare.
