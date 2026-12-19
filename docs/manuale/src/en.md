# Korg Remote – Complete manual

Version {{version}}. This manual describes everything Korg Remote does: for the people who get assistance, for those who give it and for those who administer the system. Names in **bold** of buttons, tabs and messages are the ones the program shows in English.

In a hurry: users §6, technicians §7, administrators §2 and §4.

## 1. What Korg Remote is

Korg Remote lets the IT department see and control the company's computers from a distance. Everything stays in house: the servers belong to the company and no data goes through outside services.

### 1.1 What it does

* **Remote screen**: one or all monitors, with adjustable quality and speed, fitted to the window, at real size or full screen.
* **Mouse and keyboard** of the remote computer, including combinations such as Ctrl+Alt+Del.
* **Files and folders** in both directions, resumed after an interruption and verified at the end.
* **Chat** between the person helping and the person being helped.
* **Assistance with approval** (password and consent of the user) or **unattended access** to authorized computers.
* **Several sessions at once**, each in its own tab.
* **Automatic configuration**: a new computer only needs to know the server.
* **Security**: identities certified by the company, end-to-end encrypted sessions, signed access rules, immediate revocation, access log.
* **Five languages**: Italian, English, French, Spanish and Simplified Chinese.

### 1.2 The programs

| Program | Where | What it is for |
|---|---|---|
| `KorgRemote` | every computer | getting and giving assistance: it is the same program |
| `KorgRemoteServerConfig` | server | prepares and starts the server, approves requests, revokes certificates |
| `KorgRemoteRendezvous` | server | registers the computers, lets them find each other, distributes configuration, revocations and rules |
| `KorgRemoteRelay` | server | forwards the sessions when a direct connection is not possible |
| `KorgRemoteAdmin` | administrator's computer | certification authority, access rules, server status, logs |
| `KorgRemoteCA` | administrator's computer | the same certification functions, from the command line |
| `KorgRemoteSAS` | assisted Windows computers, optional | allows Ctrl+Alt+Del from a distance |

### 1.3 How it works

1. Every computer registers on the server (rendezvous) with its own ID, for example `KR-123-456-789`.
2. The technician types the ID. The server puts the two computers in touch.
3. The two computers connect **directly** (UDP or TCP). If the network does not allow it, the session goes through the relay, which only sees encrypted data.
4. The two computers check each other's certificates and encrypt the session. Only then does the assisted computer consider the request.

### 1.4 Supported systems

| System | Status |
|---|---|
| Windows 10 and 11 (64 bit) | supported; compiled from the sources, there is no installer |
| Ubuntu 24.04+, Linux Mint 22+, Debian 13+ (amd64), X11 session | supported, with `.deb` packages |
| Linux with Wayland | not supported: use an X11 session |
| macOS | not supported |

## 2. Quick start

1. **Server**: open `KorgRemoteServerConfig`. In [[Autorità (CA)]] press [[Crea la CA aziendale]] and tick [[Conserva la password della CA sul server (necessario per il rilascio automatico)]].
2. In [[Server]] enter name and address, press [[Salva la configurazione]], then [[Servizi]] → [[Avvia i servizi]].
3. **Every computer**: start `KorgRemote`, choose the server from the list and press [[Configura]].
4. **Technician**: in [[Dai assistenza]] press [[Richiedi l'abilitazione a dare assistenza]]. The administrator approves it in the configurator, [[Richieste]] tab.
5. **First session**: the technician types the ID and the password read out by the user and presses [[Connetti]]; the user presses [[Consenti]].

## 3. Installation

### 3.1 Windows

1. Install 64-bit Lazarus and, from its online package manager, Indy 10.
2. Copy the sources into a folder without spaces in its name, for example `C:\korg`, and compile:

@@win-build

The programs are created in `server\build` and `remote\build`. If Lazarus is not in `C:\lazarus`, first put the path of `lazbuild.exe` in the variable `LAZBUILD`.

On every computer copy `KorgRemote.exe` into `C:\Program Files\KorgRemote`, a folder normal users cannot change. Next to it you can put:

* `config.ini`, exported by the configurator, to offer the right server at once (§5.2);
* `KorgRemoteSAS.exe`, for Ctrl+Alt+Del (§5.6);
* `libzstd.dll`, optional: it reduces the screen data. Put it on **all** the computers, including the technicians', or on none.

On the server copy the three programs of `server\build` into the **same folder**: the configurator looks for the other two next to itself.

### 3.2 Linux

Check the packages and install the one for the computers:

@@deb-check

@@deb-client

| Package | Contents |
|---|---|
| `korgremote` | the program to get and give assistance; starts by itself when any user logs on |
| `korgremote-admin` | `korgremote-admin`, `korgremote-server-config` and `korgremote-ca` |
| `korgremote-rendezvous` | rendezvous server, as a systemd service |
| `korgremote-relay` | relay server, as a systemd service |

The programs are in `/opt/korgremote`.

### 3.3 Ports and firewall

These must be reachable on the **server**:

| Port | Protocol | Use |
|---|---|---|
| 5900 | TCP | rendezvous |
| 5901 | UDP | rendezvous, for the direct connection |
| 5902 | TCP | relay |
| 5903 | TCP | automatic configuration and certificates |
| 5904 | UDP | finding the server in the network |

On Windows, from a command prompt as administrator:

@@win-firewall

No fixed port has to be opened on the computers: if the direct connection is blocked, the session goes through the relay.

### 3.4 Data folder

Configuration, keys, certificates and logs are in `C:\korgremote` on Windows and in `~/.config/korgremote` on Linux. Another folder can be chosen, in order of precedence, with `--datadir=`, with the variable `KR_DATA_DIR` or with `DataDir` in `config.ini`.

| File | Contents |
|---|---|
| `host.ini` | settings for getting assistance |
| `client.ini` | settings for giving assistance, recent and saved computers |
| `ca.pub` | public key of the company authority |
| `device.key`, `device.pub`, `device.krc` | private key, public key and certificate of the computer |
| `machine.secret` | local secret that protects `device.key` |
| `operatore.key`, `operatore.krc` | key and certificate of the technician |
| `audit-host`, `audit-client` | access logs |

> Never copy `device.key` from one computer to another, not even inside a disk image: two computers would have the same identity. On Windows `C:\korgremote` is shared by all the users of the PC.

## 4. The server

`KorgRemoteServerConfig` does everything from one window. The default server folder is `C:\korgremote\server` on Windows and `~/korgremote-server` on Linux.

### 4.1 Creating the company authority

The certification authority (CA) is the identity of the company: it signs the certificates of computers and technicians.

1. [[Autorità (CA)]] tab → [[Crea la CA aziendale]]. The password must have at least 10 characters.
2. Write down the **fingerprint** shown and give it to the users: it lets them recognize the real server.
3. Keep a copy of the `ca` folder and the password in a safe place. If they are lost, every certificate has to be made again.

The same tab decides how certificates are issued:

| Item | Choices | Advice |
|---|---|---|
| [[Computer (per ricevere assistenza):]] | [[automatico]], [[con approvazione nella scheda Richieste]], [[disattivato]] | automatic |
| [[Operatori (per dare assistenza):]] | the same | with approval |
| [[Validità dei certificati (giorni): computer]] | from 1 to 3650 | 365 |

> Automatic issue requires the CA password to be kept in the file `ca.password` on the server. Whoever can read that file can create certificates: protect the folder.

### 4.2 Server tab

| Item | Meaning |
|---|---|
| [[Nome del server (lo vedono i computer):]] | the name in the list shown when a computer starts for the first time |
| [[Indirizzo del server per i computer:]] | automatic, or an IP address or a DNS name |
| [[Rendezvous: porta TCP]] | TCP and UDP ports of the rendezvous |
| [[Relay: indirizzo e porta TCP]] | empty = the same address as the server |
| [[Configurazione automatica: porta HTTP]] | HTTP port and discovery in the network |
| [[Collegamento dei computer:]] | automatic, TCP only, or always through the relay |
| [[Ricerche al minuto per operatore:]] | limit on each technician's computer lookups |
| [[Scadenza della registrazione (s):]] | after how long a computer that does not answer counts as disconnected |
| [[Conservazione dell'audit (giorni):]] | how long the server logs are kept |

After every change press [[Salva la configurazione]].

### 4.3 Settings for the computers

**Initial**: they apply when a computer is configured. They are [[Accettano richieste di assistenza (con approvazione dell'utente)]] and [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]].

**Immediate**: they apply within a few seconds, also to computers already connected:

* [[Avvia sempre Korg Remote all'accesso dell'utente (subito, anche sui computer già configurati)]]: see §5.5.
* [[Risoluzione dello schermo trasmesso (%):]]: 100 is full resolution. A lower value reduces the data on slow networks; clicks stay accurate.
* [[Combinazioni di tasti che gli operatori possono inviare]]: only the ticked ones appear in the [[Tasti]] menu.

### 4.4 Requests, certificates and revocation

* [[Richieste]] tab: computers and technicians waiting. [[Approva]] asks for ID, name, role and validity; [[Rifiuta]] asks for a reason, which the applicant will see.
* [[Certificati]] tab: all the certificates issued. [[Revoca il certificato]] takes effect at once: the sessions of that certificate are closed.

### 4.5 Starting the services

In the [[Servizi]] tab:

* [[Avvia i servizi]] and [[Ferma i servizi]] control rendezvous and relay and show their messages;
* [[Verifica la configurazione automatica]] checks that the computers can find the server;
* [[Esporta config.ini per i computer]] creates the file to put next to `KorgRemote` (§5.2).

> Services started from here **stop when the configurator is closed**.

To keep them always running on Windows, create two tasks in Task Scheduler, triggered “at startup”, with these commands:

@@win-services

### 4.6 systemd services on Linux

The packages `korgremote-rendezvous` and `korgremote-relay` run without privileges, as the user `korgremote`. The rendezvous only starts when `/etc/korgremote/ca.pub` exists.

@@deb-server

In `rendezvous.ini` set `[Relay] Host` to the address of the relay as the computers see it. For the automatic configuration set `Enabled=1` in `[Provisioning]` (§11.3).

### 4.7 Without windows

The configurator also works from scripts. On Linux it still needs a graphical session: on a server without one, use the services (§4.6) and `KorgRemoteCA` (§8.5).

@@srvcfg-init

## 5. The computers

### 5.1 First start

At the first start [[Korg Remote - configurazione]] appears, with the servers found in the network.

1. Choose the company's server. If it is not there, type its address.
2. Press [[Configura]] and compare the fingerprint with the one given by the administrator.
3. The computer creates its own key, asks for its certificate and gets its ID. With automatic issue this takes a few seconds.

The certificate renews itself before it expires. To change server: [[Configurazione]] → [[Cambia server aziendale]].

### 5.2 Preparing many computers

Put `config.ini` next to the program:

@@config-ini

With `CaFingerprint` the computer accepts **only** the server with that fingerprint. `Servers` adds addresses to the list of the first start. Every line is optional.

To configure without questions use `--server=` with the address, or `--server=auto` for the first server found.

> On Windows `--server=` may show a message window: do not use it in Group Policy scripts, they would hang.

### 5.3 Settings of the computer

[[Ricevi assistenza]] tab → [[Configurazione]]:

| Item | Meaning |
|---|---|
| [[Nome di questo computer:]] | the name the technicians see |
| [[Accetta richieste di assistenza (con approvazione dell'utente)]] | attended assistance |
| [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]] | see §5.4 |
| [[Permetti agli operatori di inviare e ricevere file]] | when off, no technician can copy files |
| [[Avvia Korg Remote all'accesso dell'utente]] | see §5.5 |
| [[Password personale:]] | replaces the random password; at least 6 characters |
| [[FPS massimi:]] | images per second, 60 at most |
| [[Timeout approvazione (s):]] | time to answer a request |
| [[Finestra di riconnessione (s):]] | time to resume a session after a network loss |
| [[Cartella registro di audit:]] | where the logs are written |
| [[Registro diagnostico dettagliato]] | more technical messages, to look into a problem |
| [[Modalità di sviluppo NON sicura (solo laboratorio)]] | removes encryption and identity: never in a company |

Press [[Salva e riavvia il servizio]]: the open sessions are closed.

### 5.4 Unattended access

The technician connects without a password and without anybody confirming. It requires that:

* the computer allows it (§5.3);
* the technician's certificate has the role [[Operatore]] or [[Amministratore]];
* the access rules, if there are any, allow it (§8.2).

The session stays visible on the computer, where it can be interrupted.

### 5.5 Automatic start

Korg Remote starts **when the user logs on**, minimized in the notification area. It does not start at the login screen. There are three ways:

| Who decides | How | For whom |
|---|---|---|
| the user | [[Avvia Korg Remote all'accesso dell'utente]] box | only that user |
| the server | box in the configurator (§4.3) | every user who has already started Korg Remote at least once; the box turns grey: [[(deciso dal server aziendale)]] |
| the administrator of the Windows PC | registry key | all the users of the PC: [[(deciso dall'amministratore del computer)]] |

The registry key is set as administrator, or with Group Policy:

@@win-run

If the server withdraws the obligation, a start already enabled stays and the box can be changed again. On Linux the package already enables the start for everybody.

### 5.6 Ctrl+Alt+Del on Windows

Windows accepts Ctrl+Alt+Del only from a system service. `KorgRemoteSAS` is that service and does nothing else: it opens no port and does not start Korg Remote. It is enabled once, as administrator, with [[Attiva Ctrl+Alt+Canc]] or:

@@sas

### 5.7 Personal password from a script

The command applies to the current user; with an empty value the random password comes back. Only an encrypted check value stays in the file, never the password.

@@access-password

## 6. Getting assistance

### 6.1 The Get assistance tab

A click on the icon in the notification area opens Korg Remote. Closing the window only hides it: to really leave, use [[Esci]] in the icon's menu.

At the top are the two things to tell the technician:

* the **ID of the computer**; [[Copia ID]] copies it;
* the **password**, random and new at every start. [[Nuova password]] changes it at once. If a personal password is set, that one applies.

The password alone is not enough: your consent is always needed too.

### 6.2 Allowing or refusing

When a technician connects, [[Korg Remote - richiesta di accesso]] appears, with their name, their verified identity and the permissions requested: [[Vedere lo schermo]], [[Usare il mouse]], [[Usare la tastiera]], [[Inviare e ricevere file]].

You can untick some permissions, then choose [[Consenti]] or [[Rifiuta]]. Without an answer the request expires, usually after 60 seconds.

> Allow only people you are expecting. With the file permission the technician can read and write everything the logged-on user can.

### 6.3 During the session

In the [[Sessioni]] tab:

* [[Sospendi controllo]] takes mouse and keyboard away from the technician, who still sees; [[Riprendi controllo]] gives them back;
* [[Solo visualizzazione]] removes control until the end of the session;
* [[Interrompi sessione]] and [[Interrompi tutte]] close at once.

The files being copied are shown at the bottom. The [[Chat]] tab is for writing to the connected technicians: if there are several, they all read everything. The [[Registro]] tab shows past accesses.

Korg Remote never records what is typed.

## 7. Giving assistance

### 7.1 Getting the authorization

This is done only once. In [[Dai assistenza]] press [[Richiedi l'abilitazione a dare assistenza]] and enter name, login and a password of at least 8 characters. The password protects your personal key on that computer and is never sent.

After the administrator's approval the authorization arrives by itself, as long as Korg Remote is left open. Before it expires [[Rinnova l'abilitazione]] appears.

### 7.2 Connecting

1. Type the ID, or choose it from [[Recenti:]] and [[Computer salvati:]]. [[Salva ID]] gives a computer a name.
2. Choose [[Assistenza (l'utente approva)]] and type the password shown on the computer, or [[Accesso non presidiato]].
3. With [[Solo visualizzazione]] you watch without controlling.
4. Press [[Connetti]]. The first time you are asked for the password of your key.

After 5 wrong passwords you have to wait a minute. Only one technician at a time can control a computer; the others can watch.

### 7.3 The session bar

| Command | Effect |
|---|---|
| choice of the monitor | one monitor or [[Tutti i monitor]] |
| [[Automatica]], [[Velocità]], [[Qualità]] | [[Velocità]] compresses photos and videos more; the others lose no detail |
| [[Adatta alla finestra]], [[Dimensione reale]] | the second is best for small text |
| [[Mouse]], [[Tastiera]] | turn your own control on or off |
| [[Pausa]] | suspends mouse and keyboard; the image goes on |
| [[Aggiorna]] | redraws the whole screen |
| [[Schermo intero]] | also with Ctrl+Alt+Enter |
| [[File]], [[Tasti]], [[Chat]] | see §7.4, §7.5 and §7.6 |
| [[Disconnetti]] | closes the session |

To leave full screen move the mouse to the top edge: a bar with the exit button appears. Ctrl+Alt+Enter again also works.

The status line shows the type of connection, the delay (RTT), the images per second, the amount of data and the permissions granted.

### 7.4 Files

The quickest way is to **drag** files and folders onto the image: they arrive on the desktop of the remote computer. To choose the folders, or to receive, press [[File]]: on the left is [[Questo computer]], on the right the remote one.

1. Open the two folders. [[Risorse]] leads to desktop, documents and drives.
2. Select one or more files or folders.
3. Press [[Invia]] or [[Ricevi]].

If a name already exists you choose between [[Mantieni entrambi]], [[Sostituisci]] and [[Salta]]: nothing is overwritten without asking. Copies go on even if the window is closed and resume by themselves after a short network loss. A file appears under its name only when it has arrived complete and has been verified.

If [[File]] is off, the permission is missing in at least one of these places: certificate, rules, consent of the user, settings of the computer. Or the other computer has a version older than 0.13.0.

### 7.5 Key combinations

[[Tasti]] sends the remote computer combinations your own computer would keep for itself: Ctrl+Alt+Del, Ctrl+Shift+Esc, Alt+Tab, Win+R, Win+L, Print Screen and others. The server decides the list, and the keyboard permission is needed.

> On Windows the security screen (Ctrl+Alt+Del) and the lock screen (Win+L) **cannot be seen** or controlled from a distance: a person in front of the computer has to continue. For Task Manager use Ctrl+Shift+Esc.

### 7.6 Chat

[[Chat]] opens the message pane next to the image. It opens by itself when the person being helped writes.

### 7.7 If the network drops

The session tries to resume by itself, usually for 60 seconds. No key stays pressed on the remote computer.

## 8. Administration

### 8.1 The KorgRemoteAdmin console

It is for what the configurator does not do, above all the access rules. It can open the same CA as the configurator: the `ca` folder inside the server's folder.

| Tab | Functions |
|---|---|
| [[Autorità]] | [[Apri (password)]], [[Crea nuova CA]] |
| [[Computer]] | list of the certificates, [[Certifica computer (device.pub)]], [[Revoca]] |
| [[Operatori]] | list, [[Genera chiave operatore]], [[Certifica operatore]], [[Revoca]] |
| [[Policy]] | access rules (§8.2) |
| [[Pubblicazione]] | [[Genera lista di revoca]], [[Pubblica revoca e policy]] |
| [[Server]] | connected computers, versions, relay statistics, server log |
| [[Registri]] | [[Apri file di audit]] of one or more computers, with a filter |

### 8.2 Access rules

Without rules, the certificate and the settings of the computer decide. As soon as rules are published, **whatever no rule allows is forbidden**.

Every rule says: which computer (ID, or `*` for all), which technician (ID, `role:operator` for a role, or `*`), which permissions, and whether it applies to attended assistance, unattended access or both.

1. [[Policy]] tab → [[Aggiungi regola]], fill in the row, then [[Firma la policy]].
2. [[Pubblicazione]] tab: enter the `publish` folder of the server and press [[Pubblica revoca e policy]].

The connected computers receive it within a few seconds and keep it.

> Rules written before 0.13.0 do not contain the file permission and therefore deny it: add it, sign and publish again.

### 8.3 Roles

| Role | Can |
|---|---|
| [[Visualizzatore]] | only watch, with approval |
| [[Operatore]] | watch, control, copy files, access without approval where allowed |
| [[Amministratore]] | the same as the operator; useful to tell people apart in the rules |

### 8.4 Revoking

From the configurator [[Revoca il certificato]] is enough. From the console: [[Revoca]], then [[Genera lista di revoca]] and [[Pubblica revoca e policy]]. The validity in days the console asks for is only a reminder: a published list stays in force until a newer one arrives.

### 8.5 Command line

Passwords are read from `KR_CA_PASSWORD` and `KR_KEY_PASSWORD`, otherwise they are asked for.

@@ca-cli

The file with the rules has one line per rule: computer, technician, permissions, modes.

@@rules

## 9. Security

* **Identity**: every computer and every technician has a private key that never leaves their computer, and a certificate signed by the company. The ID of a computer derives from its key: nobody can use another computer's ID.
* **End-to-end encryption**: X25519 and Ed25519 for keys and signatures, AES-256 with HMAC-SHA256 for the data. New keys at every session. Server and relay cannot read screen, keys, files or chat.
* **Permissions**: only what is granted by certificate, role, rules, settings of the computer and consent of the user together is allowed.
* **Revocation**: closes the sessions in progress within a few seconds.
* **Passwords**: protected with Argon2id, never stored in clear. The exception is `ca.password`, if automatic issue is chosen.
* **First connection**: the initial configuration travels unencrypted. Compare the fingerprint, or make it mandatory with `CaFingerprint`.
* **Antivirus**: Korg Remote does not check the files received; the system's own antivirus does.
* The cryptographic code has had no external review: one is recommended before critical use.

Always protect: the `ca` folder, its password and the server's folder.

## 10. Logs (audit)

Every computer writes one file a day, for example `audit-2026-12-17.jsonl`, in `audit-host` (assistance received) and `audit-client` (assistance given). The rendezvous has its own too, in the `status` folder.

They contain: who, when, from which computer, permissions, outcome and reason, files copied (path and size), combinations sent. They **never** contain what is typed, the images, or the contents of files and chat.

Read them with [[Mostra registro di audit]], export them with [[Esporta audit (CSV)]] and look at them together in the console, [[Registri]] tab. Times are UTC and texts are in English, the same for the whole company.

## 11. Configuration files

Usually there is no need to touch them: the programs write them. Values in brackets are the ones allowed.

### 11.1 host.ini and client.ini

| Item | Default | Meaning |
|---|---|---|
| `[Server] RendezvousHost` | – | address of the server |
| `[Server] RendezvousTcpPort` | 5900 | TCP port |
| `[Server] RendezvousUdpPort` | 5901 | UDP port |
| `[Server] Transport` | auto | connection (auto, tcp, relay) |
| `[Host] AllowAttended` | 1 | assistance with approval |
| `[Host] AllowUnattended` | 0 | unattended access |
| `[Host] AllowFileTransfer` | 1 | copying files |
| `[Session] ApprovalTimeoutSec` | 60 | time to answer (5–600) |
| `[Session] ReconnectWindowSec` | 60 | time to reconnect (0–3600) |
| `[Session] MaxSessions` | 8 | simultaneous sessions (1–64) |
| `[Session] MaxControllingSessions` | 1 | technicians controlling at the same time |
| `[Screen] QualityProfile` | auto | quality (auto, speed, quality) |
| `[Screen] MaxFps` | 30 | images per second (1–60) |
| `[Security] CaPublicKey` | – | public key of the CA |
| `[Security] Certificate` | – | certificate of the computer or of the technician |
| `[Security] PrivateKey` | – | technician's key, only `client.ini` |
| `[Security] RevocationList` | – | revocation list, optional |
| `[Log] Directory` | data folder | folder of the logs |
| `[Log] AuditRetentionDays` | 180 | days kept (1–3650) |
| `[Log] Diagnostic` | 0 | detailed technical messages |

Relative paths start from the data folder. On Linux the company's template files in `/etc/korgremote` are copied at each user's first start.

### 11.2 config.ini

| Item | Meaning |
|---|---|
| `DataDir` | data folder; accepts variables such as `%LOCALAPPDATA%` |
| `Servers` | servers to offer at the first start |
| `CaFingerprint` | the only fingerprint accepted |

### 11.3 rendezvous.ini

| Item | Default | Meaning |
|---|---|---|
| `[Rendezvous] TcpPort`, `UdpPort` | 5900, 5901 | ports |
| `[Relay] Host`, `Port` | –, 5902 | relay, as the computers reach it |
| `[Security] CaPublicKey` | – | public key of the CA |
| `[Security] PublishDirectory` | – | folder of revocations and rules |
| `[Screen] ScalePercent` | 100 | transmitted resolution (10–100) ★ |
| `[Keyboard] Shortcuts` | all | combinations allowed; empty = none ★ |
| `[Computers] Autostart` | 0 | mandatory start at logon ★ |
| `[Limits] MaxLookupsPerMinute` | 30 | lookups per technician; 0 = no limit |
| `[Limits] ClientTtlSeconds` | 120 | expiry of the registration (10–3600) |
| `[Status] Directory` | – | status and logs |
| `[Status] AuditRetentionDays` | 365 | days kept |
| `[Provisioning] Enabled` | 0 | automatic configuration; the configurator turns it on |
| `[Provisioning] ServerName`, `PublicHost` | – | name and address shown to the computers |
| `[Provisioning] Port`, `DiscoveryPort` | 5903, 5904 | HTTP and discovery; 0 = no discovery |
| `[Provisioning] Transport` | auto | connection of the computers |
| `[Provisioning] HostAllowAttended`, `HostAllowUnattended` | 1, 0 | initial settings of the computers |
| `[Enrollment] Devices`, `Operators` | auto, manual | issue of certificates (auto, manual, off) |
| `[Enrollment] CaDirectory`, `CaPasswordFile` | – | needed for automatic issue |
| `[Enrollment] DeviceDays`, `OperatorDays` | 365 | validity of the certificates |
| `[Enrollment] OperatorRole` | 1 | automatic role (0 viewer, 1 operator, 2 administrator) |
| `[Enrollment] MaxRequestsPerMinute` | 20 | requests per address |

★ read again while the server is running; for the other items restart the services.

Names for `Shortcuts`, separated by commas: `ctrl-alt-del`, `ctrl-shift-esc`, `ctrl-esc`, `alt-tab`, `alt-f4`, `alt-f2`, `win`, `win-d`, `win-e`, `win-r`, `win-l`, `win-tab`, `print-screen`, `alt-print-screen`.

### 11.4 relay.ini

| Item | Default | Meaning |
|---|---|---|
| `[Relay] TcpPort` | 5902 | port |
| `[Limits] MaxPairings` | 4096 | simultaneous sessions |
| `[Limits] MaxBytesPerSecondPerPairing` | 0 | bandwidth limit per session and direction; 0 = none |
| `[Status] Directory` | – | folder of `relay.json` |
| `[Status] StatsIntervalSec` | 60 | how often the statistics are written |

## 12. Options and variables

### 12.1 KorgRemote

@@connect

| Option | Effect |
|---|---|
| `--minimized` | starts in the notification area, without a window |
| `--server=` | configures from the given server, or `auto` |
| `--connect=` | connects at once to an ID |
| `--unattended`, `--viewonly` | with `--connect=`: without approval, view only |
| `--no-host` | only gives assistance |
| `--no-setup`, `--no-splash` | without initial configuration, without start screen |
| `--datadir=` | data folder |
| `--host-config=`, `--client-config=` | other configuration files |
| `--set-access-password` | sets the personal password (§5.7) |
| `--lang=` | language: `it`, `en`, `fr`, `es`, `zh` |

### 12.2 KorgRemoteServerConfig

| Option | Effect |
|---|---|
| `--dir=` | server folder |
| `--init` | creates CA and configuration |
| `--list`, `--approve-all` | shows or approves the pending requests |
| `--server-name=`, `--public-host=`, `--relay-host=` | name and addresses |
| `--rdv-tcp=`, `--rdv-udp=`, `--relay-port=`, `--prov-port=`, `--disc-port=` | ports |
| `--devices=`, `--operators=` | issue: `auto`, `manual`, `off` |
| `--unattended=`, `--autostart=` | 0 or 1 |
| `--screen-scale=`, `--shortcuts=` | transmitted resolution, combinations allowed |
| `--store-password` | keeps the CA password |

`KorgRemoteRendezvous` and `KorgRemoteRelay` accept `--config=` and `--credits`.

### 12.3 Environment variables

| Variable | Use |
|---|---|
| `KR_DATA_DIR` | data folder |
| `KR_LANG` | language |
| `KR_CA_PASSWORD` | CA password, for scripts |
| `KR_KEY_PASSWORD` | password of the technician's key |
| `KR_ACCESS_PASSWORD` | access password |

### 12.4 Language

Korg Remote uses the language of the system, or English if it is not one of the five. It is changed in the [[Crediti]] tab and applies from the restart, which is offered at once. The choice belongs to each person: technician and user can use different languages.

## 13. Solving problems

### 13.1 Closing messages

| Message | What to do |
|---|---|
| [[computer non in linea o ID errato]] | check the ID; make sure Korg Remote is running on the other computer |
| [[password di accesso errata]] | have the password read out again: it changes at every start; after 5 mistakes wait a minute |
| [[rifiutata dall'utente]] | the user chose to refuse |
| [[nessuna risposta alla richiesta]] | the user did not answer in time |
| [[non consentita dalle regole]] | the rules, the role or the settings of the computer do not allow this access |
| [[computer occupato]] | another technician is already in control and you can only watch; or too many sessions are open |
| [[interrotta dall'utente del computer]] | the user closed the session |
| [[credenziale revocata]], [[credenziale scaduta]] | ask the administrator for a new certificate |
| [[versione incompatibile]] | update the older program |
| [[il computer remoto non risponde]] | computer off, asleep or disconnected from the network |
| [[errore di sicurezza]] | identity cannot be verified: do not insist, tell the administrator |

### 13.2 Frequent problems

| Problem | Solution |
|---|---|
| no server in the list of the first start | type the address by hand; check the firewall (UDP 5904, TCP 5903) and that the services are running |
| everything stops when the configurator is closed | this is expected: see §4.5 |
| certificate pending | approve it in [[Richieste]], or turn on automatic issue |
| slow screen | choose [[Velocità]], lower the transmitted resolution, on Windows put `libzstd.dll` on all the computers (§3.1) |
| text hard to read | choose [[Dimensione reale]] and set the resolution back to 100 |
| Ctrl+Alt+Del does not work | enable the service on the assisted computer (§5.6) |
| administrator prompts or lock screen not visible | limit of Windows: a person on site has to act (§15) |
| [[Korg Remote è già in esecuzione (icona nell'area di notifica).]] | open it from the icon |
| the configuration is not saved on a shared PC | permissions are missing on `C:\korgremote`: fix them, or use `%LOCALAPPDATA%` in `DataDir` |
| on Linux the screen cannot be seen | the session is Wayland: log on with X11 |

## 14. Updating, backing up, removing

* **Updating**: the server first, then the assisted computers, finally the technicians. Settings, keys and certificates stay. On Windows close Korg Remote, replace the programs and start again.
* **Backing up**: the server's folder, with `ca` and its password. The other computers need no backup: they can ask for a new certificate, with a new ID.
* **Removing on Windows**: if installed, `KorgRemoteSAS --uninstall`; remove the automatic start; delete the programs and `C:\korgremote`.
* **Removing on Linux**: `sudo apt remove korgremote`. The data folders stay and are deleted by hand.

When a computer is retired or a technician leaves the company, revoke the certificate (§8.4).

## 15. Limits

* On Windows the login screen, the lock screen, the security screen and the administrator prompts (UAC) cannot be seen or controlled.
* There is no installer for Windows, nor a Windows service for the server.
* The clipboard (copy and paste) is not shared between the two computers; sound is not transmitted.
* Wayland and macOS are not supported.
* On Windows the keys are protected by file permissions, not by the system (DPAPI).
* The connection of the computers to the rendezvous is not encrypted: IDs and IP addresses can be observed, never the contents of the sessions.

## 16. Credits and license

Korg Remote was made by **Sammarco Francesco** (francesco.sammarco@gmail.com). It is open source software under the MIT license (file `LICENSE`), provided “as is”, without warranty of any kind: whoever uses it does so at their own risk.

Third-party libraries: CryptoLib4Pascal, HashLib4Pascal and SimpleBaseLib4Pascal (Ugochukwu Mmaduekwe, MIT license), Indy, Free Pascal and Lazarus.
