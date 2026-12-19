# Korg Remote – Installazione e messa in servizio

Versione 0.13.1 – 2026-12-17. Guida per gli amministratori IT. Per l'uso
quotidiano vedere [`GUIDA_UTENTE.md`](GUIDA_UTENTE.md); per il modello di
sicurezza [`SECURITY.md`](SECURITY.md).

## 1. Componenti e pacchetti

| Pacchetto | Dove si installa | Contenuto |
|---|---|---|
| `korgremote-rendezvous` | server Linux aziendale | registrazione e ricerca dei computer, pubblicazione di revoche e policy; servizio systemd |
| `korgremote-relay` | server Linux (anche diverso dal rendezvous) | inoltro delle sessioni quando la connessione diretta non è possibile; servizio systemd |
| `korgremote-admin` | computer dell'amministratore | console di amministrazione, `korgremote-ca` (CA a riga di comando) |
| `korgremote` | ogni computer (assistito e/o operatore) | **un solo programma** per ricevere assistenza (residente, avviato all'accesso di ogni utente) e per darla; sostituisce `korgremote-host` e `korgremote-client` della 0.9 |

I programmi stanno in `/opt/korgremote/`, con collegamenti in `/usr/bin/`
(`korgremote`, `korgremote-admin`, `korgremote-server-config`, `korgremote-ca`).
I pacchetti con finestre installano anche l'icona del progetto (il logo) in
`/usr/share/icons/hicolor/` e `/usr/share/pixmaps/`; la stessa icona è dentro
gli eseguibili.

> **Dalla 0.10.0 la via consigliata è la configurazione automatica**
> ([`PROVISIONING.md`](PROVISIONING.md)): il server si prepara con il
> configuratore grafico `korgremote-server-config` (pacchetto
> `korgremote-admin`), i computer al primo avvio chiedono solo il server e
> ricevono da soli configurazione e certificato. I paragrafi seguenti
> descrivono la configurazione manuale, sempre possibile.

**Sistemi supportati:** Ubuntu 24.04 o successive, Linux Mint 22 o successive,
Debian 13 o successive (amd64). I computer assistiti e gli operatori devono usare
una sessione **X11**. Wayland e macOS non sono supportati; Windows è in prova
(senza installer): vedere il §9 e [`PROVA_WINDOWS.md`](PROVA_WINDOWS.md).

Costruzione dei pacchetti: `packaging/debian/build-debs.sh --rebuild`
(vedere `packaging/README.md`). Prima di distribuirli, verificare l'integrità
con `sha256sum -c SHA256SUMS`.

## 2. Rete

| Porta | Protocollo | Servizio | Chi si collega |
|---|---|---|---|
| 5900 | TCP | rendezvous | tutti i computer e gli operatori |
| 5901 | UDP | rendezvous | tutti (scoperta dell'indirizzo, connessione diretta) |
| 5902 | TCP | relay | tutti (solo quando la via diretta non è disponibile) |

Le sessioni dirette tra operatore e computer usano porte UDP/TCP effimere. Se
il firewall le blocca, la sessione passa dal relay automaticamente. In una rete
che blocca UDP si può impostare `Transport=tcp`, e per passare sempre dal relay
`Transport=relay` (sezione `[Server]` delle configurazioni).

## 3. Autorità di certificazione (una volta)

Sul computer dell'amministratore (`korgremote-admin`):

```sh
korgremote-ca init ~/korgremote-ca            # chiede la password della CA
```
oppure **KorgRemoteAdmin → Autorità → Crea nuova CA**.

* `ca.key` è la chiave privata della CA, cifrata con la password: **non deve
  lasciare questo computer**. Fare una copia di sicurezza offline della cartella
  (`ca.key`, `serial`, `issued/`, `issued.log`, `revoked`, sequenze). Se la
  chiave va persa bisogna rifare tutti i certificati; se viene sottratta,
  qualunque identità può essere falsificata.
* `ca.pub` è pubblica: va copiata sui server e su tutti i computer
  (`/etc/korgremote/ca.pub`).

## 4. Server

```sh
sudo apt install ./korgremote-rendezvous_0.13.1-1_amd64.deb ./korgremote-relay_0.13.1-1_amd64.deb
sudo install -m 644 ca.pub /etc/korgremote/ca.pub
sudoedit /etc/korgremote/rendezvous.ini     # [Relay] Host = indirizzo del relay come lo raggiungono i client
sudo systemctl restart korgremote-rendezvous
systemctl status korgremote-rendezvous korgremote-relay
journalctl -u korgremote-rendezvous -f
```

* L'installazione crea l'utente di sistema `korgremote` e le cartelle
  `/var/lib/korgremote/{publish,status}`. Il relay si avvia subito; il
  rendezvous parte solo quando `/etc/korgremote/ca.pub` esiste.
* I servizi girano senza privilegi e con le restrizioni di systemd
  (`systemd-analyze security korgremote-relay`: esposizione 1.7 "OK").
* Le configurazioni in `/etc/korgremote/` sono file di configurazione del
  pacchetto: sopravvivono agli aggiornamenti e alla rimozione.
* `status/online.json` contiene i computer collegati con la versione del
  protocollo di rete; `status/relay.json` le statistiche del relay;
  `status/audit-AAAA-MM-GG.jsonl` è l'audit del server. Con
  `apt purge` questi dati **non** vengono cancellati.

**Pubblicazione di revoche e policy.** L'amministratore copia
`revocation.krl` e `policy.krp` in `/var/lib/korgremote/publish/`. Il rendezvous
li verifica con `ca.pub`, li annuncia a tutti i computer collegati e a quelli
che si collegheranno, e li registra nell'audit. Per pubblicare dalla console:

* sul server stesso: `sudo adduser <amministratore> korgremote` (la cartella è
  scrivibile dal gruppo `korgremote`), poi nella console
  **Pubblicazione → cartella** `/var/lib/korgremote/publish`;
* da un altro computer: copiare i file con `scp` nella stessa cartella, oppure
  montarla in rete.

## 5. Computer assistiti

### 5.1 Configurazione aziendale

Prima o dopo l'installazione, distribuire (anche con il proprio strumento di
gestione: Ansible, script, immagine del sistema):

* `/etc/korgremote/ca.pub`
* `/etc/korgremote/host.ini`: partire da
  `/usr/share/doc/korgremote/examples/host.ini` e indicare il server
  (`RendezvousHost`), le modalità consentite (`AllowAttended`,
  `AllowUnattended`) e `Certificate=device.krc`.

Al primo avvio di ogni utente, `host.ini` viene copiato in
`~/.config/korgremote/host.ini`. Un file già presente non viene mai
sovrascritto: per cambiare la configurazione di utenti esistenti bisogna
aggiornare il loro file. I percorsi relativi sono relativi a quella cartella.

### 5.2 Installazione e certificato

```sh
sudo apt install ./korgremote_0.13.1-1_amd64.deb
```

Il programma si avvia all'accesso dell'utente
(`/etc/xdg/autostart/korgremote.desktop`) con l'icona nell'area di notifica.
L'utente può disattivare l'avvio automatico per sé nella scheda
**Configurazione**; per disattivarlo per tutti si rimuove quel file, che è un
file di configurazione del pacchetto. Per ogni utente gira una sola istanza.

Il primo avvio crea la chiave del computer, cifrata con un segreto locale:
`~/.config/korgremote/device.key` (privata, non si copia mai) e `device.pub`.
L'ID del computer (`KR-ddd-ddd-ddd`) deriva da questa chiave. Per certificarlo:

1. copiare `~/.config/korgremote/device.pub` sul computer dell'amministratore;
2. `korgremote-ca device ~/korgremote-ca device.pub "PC contabilità 3" 365`
   (oppure **Computer → Certifica computer**);
3. copiare il certificato `issued/KR-…krc` sul computer come
   `~/.config/korgremote/device.krc`;
4. riavviare Korg Remote: la finestra mostra "certificato … valido fino al …"
   e il server registra il computer con il suo ID.

L'identità appartiene all'**account utente**: su un computer usato da più
persone, ogni account ha la propria chiave e il proprio ID (vedere il §9).

**Password di accesso (dalla 0.11.0).** L'assistenza con approvazione richiede
anche la password che il computer mostra accanto all'ID: casuale (nuova a ogni
avvio) oppure personale, impostata dall'utente nella scheda **Configurazione**.
Per impostarla da script, per l'utente corrente:

```sh
KR_ACCESS_PASSWORD='…' korgremote --set-access-password   # vuota = torna alla casuale
```

Nel file resta solo un verificatore Argon2id (`[Access] PersonalPassword` di
`host.ini`), mai la password. L'accesso non presidiato non usa password.

## 6. Operatori

```sh
sudo apt install ./korgremote_0.13.1-1_amd64.deb   # lo stesso pacchetto dei computer
```
1. Chiave dell'operatore: `korgremote-ca keygen operatore.key operatore.pub`
   (la password la sceglie l'operatore), oppure nella console **Operatori →
   Genera chiave operatore**.
2. Certificato: `korgremote-ca operator ~/korgremote-ca operatore.pub mario.rossi "Mario Rossi" operator 365`.
   I ruoli sono `viewer` (solo visione), `operator` e `administrator`.
3. Sul computer dell'operatore, in `~/.config/korgremote/`: `operatore.key`,
   `operatore.krc`, e `client.ini` (o `/etc/korgremote/client.ini`, partendo
   da `/usr/share/doc/korgremote/examples/client.ini`).

## 7. Policy, revoche, controllo

* **Policy** (KorgRemoteAdmin → Policy, oppure `korgremote-ca policy <ca-dir> regole.txt`):
  regole del tipo "quali operatori o ruoli, su quali computer, con quali
  permessi, assistenza presidiata o non presidiata". Va firmata e pubblicata.
  Con una policy in vigore, ciò che nessuna regola consente è negato.
* **Revoca** di un computer o di un operatore (console → Revoca, oppure
  `korgremote-ca revoke` e poi `crl`), seguita dalla pubblicazione. Le sessioni
  in corso del certificato revocato si chiudono entro pochi secondi.
  Rigenerare la lista di revoca prima che scada (validità predefinita 30 giorni).
* **Stato** (console → Server): computer collegati, versioni, statistiche del
  relay, audit del server.
* **Registri**: ogni computer scrive l'audit delle sessioni (chi, quando,
  permessi, esito, versione del software dell'altra parte; mai ciò che viene
  digitato) in `~/.config/korgremote/audit-host/` (operatori:
  `audit-client/`) o nella cartella `[Log] Directory`.
  Si consultano nella console → Registri.

## 8. Aggiornamenti e versioni

* Si aggiorna con `apt install ./korgremote-*_<nuova>.deb`. Le configurazioni,
  le chiavi e i certificati restano.
* Ordine consigliato: **prima i server**, poi i computer assistiti, infine gli
  operatori. Le versioni compatibili negoziano il protocollo; una versione
  incompatibile viene rifiutata con un motivo esplicito ("versione
  incompatibile"), mai con un malfunzionamento silenzioso.
* La 0.11.0 (protocollo 1.1) richiede la password di accesso nelle sessioni
  presidiate: un operatore 0.10 verso un computer 0.11 riceve "password di
  accesso errata". Aggiornare anche gli operatori.
* La 0.13.0 aggiunge file e combinazioni di tasti: servono entrambe le parti
  aggiornate (altrimenti i pulsanti restano spenti) e il server aggiornato per
  scegliere le combinazioni. **Se si usa una policy firmata**, le regole
  esistenti non contengono il permesso «file» e quindi lo negano: aggiungerlo in
  KorgRemoteAdmin → Policy (colonna **File**), firmare e pubblicare di nuovo.
* L'avvio all'accesso deciso dal server ([`PROVISIONING.md`](PROVISIONING.md) §5.5) richiede la 0.13.1 sul
  server e sui computer; i computer più vecchi lo ignorano.
* Le versioni installate si vedono in `online.json` / console → Server (versione
  del protocollo di rete di ogni computer collegato) e nell'audit di ogni
  sessione ("peer software: KorgRemote 0.13.0").

Rimozione: `sudo apt remove korgremote` (le configurazioni restano),
`sudo apt purge …` (rimuove anche quelle in `/etc`). Chiavi e certificati
degli utenti in `~/.config/korgremote/` e i dati dei server in
`/var/lib/korgremote/` non vengono mai cancellati automaticamente.

## 9. Limiti di questa versione

* **Windows 10/11**: i programmi si compilano con `build-windows.bat` e
  funzionano (prove dell'utente fra due PC, dalla 0.11), con l'icona del
  progetto negli `.exe`. Mancano ancora: un installer, il servizio di sistema
  per la schermata di accesso e le finestre elevate (UAC), la protezione delle
  chiavi con DPAPI, un servizio Windows per rendezvous e relay (oggi li avvia
  il configuratore). Procedura: [`PROVA_WINDOWS.md`](PROVA_WINDOWS.md).
* **macOS**: la cattura dello schermo non è implementata e l'input è solo
  verificato in compilazione. Nessun pacchetto.
* **Wayland**: non supportato (cattura e input richiedono X11).
* L'identità del computer è per account utente, e non c'è assistenza alla
  schermata di accesso: il componente residente gira nella sessione dell'utente.
* Pacchetti verificati con: simulazione apt (`apt-get -s install`), contenuto e
  permessi dei file, sintassi degli script, prova end-to-end con i programmi e
  le configurazioni estratti dai pacchetti, server avviati con le restrizioni
  delle unità systemd. **L'installazione reale con `sudo apt install` e
  l'avvio sotto systemd come utente `korgremote` vanno verificati sul primo
  server e computer di prova** (`docs/STATUS.md`, fase 9).
