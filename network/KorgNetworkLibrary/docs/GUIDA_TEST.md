# Guida ai test dell'infrastruttura Korg Network

Questa guida spiega come verificare che l'infrastruttura funzioni, dal test
più rapido (automatico, 1 minuto) fino alla prova reale tra due PC su
Internet. Conviene seguirla **in ordine**: ogni livello dà per scontato che
il precedente sia verde.

| Livello | Cosa verifica | Dove | Tempo |
|---|---|---|---|
| 1. Test automatici | protocollo, negoziazione, dati, file, heartbeat, disconnessione | 1 PC, nessuna interazione | ~1 min |
| 2. Prova manuale locale | lo stesso, a mano, con il client grafico | 1 PC, 2 finestre | ~10 min |
| 3. Fallback forzati | che TCP diretto e relay funzionino davvero | 1 PC | ~5 min |
| 4. Rete locale (LAN) | firewall, indirizzi reali, relay annunciato correttamente | 2–3 PC | ~15 min |
| 5. Internet / NAT | hole punching reale, NAT simmetrici, relay pubblico | server pubblico + 2 PC | ~30 min |
| 6. Robustezza | caduta di peer, server, rete | qualsiasi | ~10 min |

---

## 0. I pezzi dell'infrastruttura

```
              ┌─────────────────────────┐        ┌───────────────────────┐
              │  Korg.Rendezvous.Server │        │   Korg.Relay.Server   │
              │  TCP 5900  (controllo)  │        │   TCP 5902            │
              │  UDP 5901  (scoperta)   │        │   (fallback finale)   │
              └───────────▲─────────────┘        └──────────▲────────────┘
                          │ registrazione / ricerca peer     │ solo se UDP e
                          │                                  │ TCP diretto falliscono
        ┌─────────────────┴───┐                    ┌─────────┴───────────┐
        │  Korg.Client.GUI  A │◄──── sessione ────►│  Korg.Client.GUI  B │
        └─────────────────────┘  UDP diretto  →    └─────────────────────┘
                                 TCP diretto  →
                                 relay (ultima scelta)
```

- **Rendezvous server** – i client si registrano qui e ricevono un ID
  (`KORG-XXXXXX`); quando A chiede di B, il server comunica a entrambi gli
  indirizzi dell'altro e l'indirizzo del relay.
- **Relay server** – inoltra il traffico quando la connessione diretta è
  impossibile (NAT simmetrici, firewall).
- **Client** – `Korg.Client.GUI` (grafico, quello da usare per i test) e
  `Korg.Client.Demo` (versione testuale, utile solo su macchine senza
  desktop, es. via SSH).

Il client prova i metodi **in quest'ordine** e usa il primo che riesce:
UDP diretto → TCP diretto → relay. Il metodo scelto è mostrato in alto
nella finestra ("Metodo: UDP diretto / TCP diretto / Relay").

---

## Compilazione

Da `KorgNetworkLibrary/` (su questa macchina serve sempre
`--lazarusdir=/usr/lib/lazarus/3.0`):

```bash
L="lazbuild --lazarusdir=/usr/lib/lazarus/3.0"
$L KorgNetworkLibrary.lpk
$L examples/Korg.Rendezvous.Server.lpi
$L examples/Korg.Relay.Server.lpi
$L examples/Korg.Client.GUI.lpi
$L tests/Korg.UnitTests.lpi
$L tests/Korg.LocalLoopback.Test.lpi
```

Gli eseguibili finiscono accanto ai rispettivi `.lpi` (`examples/`,
`tests/`). Se in un altro ambiente `lazbuild` non trova il pacchetto
`indylaz`, registralo una volta con
`lazbuild --add-package-link /percorso/indylaz.lpk`.

---

## Livello 1 – Test automatici (fallo sempre per primo)

```bash
cd tests
./Korg.UnitTests --format=plain --all
./Korg.LocalLoopback.Test           # UDP diretto
./Korg.LocalLoopback.Test notcp     # forza TCP diretto
./Korg.LocalLoopback.Test relay     # forza il relay
```

**Atteso**

- `Korg.UnitTests`: `Number of failures: 0` e `Number of errors: 0`
  (36 test).
- Ogni esecuzione di `Korg.LocalLoopback.Test` termina con
  `ALL CHECKS PASSED` e codice di uscita 0 (`echo $?`). Il test avvia in
  un unico processo rendezvous, relay e due client e controlla:
  registrazione, negoziazione, metodo atteso, dati nei due sensi, un file
  da 1 MiB confrontato byte per byte (con conferma anche al mittente), due
  file in coda di cui uno vuoto, sopravvivenza al heartbeat, rilevamento
  della disconnessione.

Il test usa le porte 25900–25902, quindi può girare anche mentre i server
"veri" sono attivi sulle porte standard. Se fallisce, **non** passare ai
livelli successivi: il problema è nella libreria, non nella rete. Le righe
`[A] ...` / `[B] ...` mostrano il log interno di ciascun lato.

> Suggerimento: per scovare problemi intermittenti ripetilo più volte:
> `for i in $(seq 10); do ./Korg.LocalLoopback.Test relay >/dev/null; echo -n "$? "; done`
> deve stampare solo `0`.

---

## Livello 2 – Prova manuale sulla stessa macchina

### 2.1 Avvia i server (due terminali)

```bash
cd examples
./Korg.Rendezvous.Server        # terminale 1
./Korg.Relay.Server             # terminale 2
```

Si fermano premendo **Invio** nel loro terminale. Il rendezvous stampa le
porte e il relay che annuncia (`advertised relay : 127.0.0.1:5902`).

### 2.2 Avvia due client grafici

```bash
./Korg.Client.GUI &
./Korg.Client.GUI &
```

In ciascuna finestra lascia `127.0.0.1`, `5900`, `5901` e premi
**Registra**.

**Atteso**: "Stato: **Registrato**" in verde e un ID grande in blu
(es. `KORG-E01EAC`), anche nel titolo della finestra. Il pulsante diventa
"Disconnetti".

### 2.3 Collega i due client

1. Nella finestra A premi **Copia ID**.
2. Nella finestra B incolla l'ID nel campo "ID del peer" e premi
   **Connetti** (o Invio).

**Atteso** in entrambe le finestre, entro pochi secondi:
"Metodo: **UDP diretto**" (in verde), nella chat la riga
`--- sessione aperta con KORG-... via UDP diretto ---`, la barra di stato
"Sessione attiva con ...".

Scorciatoia per ripetere la prova velocemente:

```bash
./Korg.Client.GUI --registra &                 # leggi l'ID nel titolo, es. KORG-E01EAC
./Korg.Client.GUI --connetti=KORG-E01EAC &     # si registra e si collega da solo
```

### 2.4 Cosa provare nelle schede

| Scheda | Azione | Risultato atteso |
|---|---|---|
| **Chat** | scrivi e premi Invio, da entrambe le parti | i messaggi compaiono nell'altra finestra, nell'ordine giusto |
| **File** | "Invia file..." e scegli un file (prova anche > 10 MB) | sul ricevente compare la riga "Ricevuto" con avanzamento fino a 100 % e stato "completato: <percorso>"; sul mittente "completato: <nome>". Il file è nella "Cartella ricezione" (pulsante **Apri**) |
| **Test → Ping (RTT)** | premilo alcune volte | "campioni N, min/medio/max ms"; in locale pochi ms |
| **Test → Invio unreliable** | invia 500 pacchetti (1 ogni ~10 ms) | sull'**altro** client "ricevuti dal peer" ≈ 500, "non ricevuti" ≈ 0 % in locale |
| **Test → Burst reliable** | invia 500 messaggi | sul mittente "confermati (ACK)" = inviati, "falliti" = 0; sull'altro "ricevuti" = 500 e "fuori ordine" = **0** |
| **Log** | osserva | ogni passaggio della negoziazione e degli errori, con orario al millisecondo |

Verifica di integrità del file trasferito:

```bash
md5sum file_originale  /tmp/KorgDownloads/file_originale
```

Le due somme devono coincidere (la libreria controlla comunque un CRC32 a
fine trasferimento e segnala "checksum mismatch" se non torna).

> **Perché l'invio unreliable è cadenzato?** Il canale unreliable è pensato
> per dati "in tempo reale" (schermo, telemetria): se il mittente produce
> più in fretta di quanto riesce a spedire, la libreria tiene **solo il
> pacchetto più recente** per canale (*coalescing*, vedi ARCHITECTURE.md
> §6). Un invio a raffica senza pause misurerebbe questo comportamento, non
> le perdite della rete. La percentuale "non ricevuti" include quindi sia
> perdite reali sia pacchetti volutamente scartati; l'ultimo pacchetto deve
> però arrivare sempre ("seq. max ricevuta" = inviati − 1).

### 2.5 Chiusura

- **Chiudi sessione** su un lato → l'altro mostra
  `--- sessione chiusa: peer closed the session ---`.
- **Disconnetti** → stato "Disconnesso", l'ID sparisce; si può
  ri-registrare (si ottiene un ID nuovo).
- Chiudere la finestra con una sessione attiva la chiude in modo pulito
  (il processo deve terminare: `pgrep -a Korg.Client` non lo mostra più).

---

## Livello 3 – Forzare i metodi di fallback

In locale l'UDP diretto riesce sempre, quindi TCP diretto e relay vanno
forzati con le caselle **prima di premere "Registra"** (oppure con le
opzioni da riga di comando):

| Caselle / opzione | Metodo atteso |
|---|---|
| nessuna | UDP diretto |
| "Disabilita UDP" / `--no-udp` | TCP diretto |
| "Disabilita UDP" + "Disabilita TCP diretto" / `--relay` | Relay |

Basta impostarle su **uno** dei due client (l'altro può restare normale):

```bash
./Korg.Client.GUI --registra --relay &
./Korg.Client.GUI --connetti=KORG-XXXXXX &
```

Per **ciascuno** dei tre metodi ripeti la tabella del punto 2.4 (chat, un
file, ping, burst reliable). Col relay il ping sarà leggermente più alto:
il traffico passa dal server.

Prova anche: con `--relay` attivo **ferma il Relay.Server** e collega i
client → dopo ~15 s la negoziazione fallisce con un errore
"all connection methods ... failed" nella barra di stato e nel Log. È il
comportamento corretto: senza relay non c'è più nessuna strada.

---

## Livello 4 – Rete locale (più PC)

Esempio: server su `192.168.1.10`, client su due altri PC (o uno sul
server stesso).

### 4.1 Server

```bash
./Korg.Relay.Server
./Korg.Rendezvous.Server 5900 5901 192.168.1.10 5902
```

**Importante**: il 3° parametro del rendezvous è l'indirizzo del relay
**come lo vedono i client**. Il default è `127.0.0.1`, che va bene solo se
tutto gira sulla stessa macchina: con client remoti il relay non sarebbe
raggiungibile e il fallback relay fallirebbe (mentre UDP/TCP diretto
funzionerebbero lo stesso, nascondendo il problema). Controlla la riga
`advertised relay` all'avvio.

### 4.2 Firewall

Sul server (esempio con `ufw`):

```bash
sudo ufw allow 5900/tcp
sudo ufw allow 5901/udp
sudo ufw allow 5902/tcp
```

Sui client: l'UDP diretto usa una porta UDP casuale e il TCP diretto
una porta TCP in ascolto casuale. Se il firewall dei client blocca le
connessioni in ingresso vedrai il fallback scendere fino al relay: non è
un errore, ma è un buon test per verificare che il fallback funzioni
davvero. Per verificare il TCP diretto in LAN occorre permettere il
traffico in ingresso dall'altro PC.

### 4.3 Client

```bash
./Korg.Client.GUI 192.168.1.10 &
```

(i parametri precompilano i campi). Ripeti i livelli 2 e 3. **Atteso**:
UDP diretto senza caselle, TCP diretto con "Disabilita UDP", relay con
entrambe. Trasferisci un file grande (centinaia di MB): sulla LAN la
velocità deve essere costante e la chat deve restare reattiva **durante**
il trasferimento (i file hanno la priorità più bassa e non devono mai
bloccare chat e controllo).

---

## Livello 5 – Internet e NAT

Serve un server con IP pubblico (VPS) e due client in reti **diverse**
(es. casa e hotspot del telefono).

```bash
# sul VPS (IP pubblico 203.0.113.5)
./Korg.Relay.Server
./Korg.Rendezvous.Server 5900 5901 203.0.113.5 5902
```

Apri 5900/tcp, 5901/udp, 5902/tcp nel firewall del VPS **e** nel
pannello del provider (security group). Nei client indica
`203.0.113.5` come rendezvous.

| Situazione di rete | Metodo atteso |
|---|---|
| NAT "normali" (la maggior parte dei router domestici) | UDP diretto (hole punching) |
| uno dei due dietro NAT simmetrico / CGNAT di operatore mobile | TCP diretto o, più spesso, Relay |
| rete aziendale che blocca l'UDP | TCP diretto o Relay |

Annota per ogni coppia di reti il metodo ottenuto, il ping medio e la
velocità di un file da ~50 MB: sono i dati che servono per dimensionare
il relay.

> **Sicurezza**: la v0.2 **non cifra** il traffico e non ha
> autenticazione forte (vedi README e ARCHITECTURE.md). Per le prove su
> Internet usa solo dati di test e spegni i server quando hai finito.

---

## Livello 6 – Robustezza

| Prova | Come | Atteso |
|---|---|---|
| Peer che sparisce | `kill -9` di un client durante la sessione | l'altro mostra "sessione chiusa": subito su TCP/relay, entro ~12 s (timeout heartbeat) su UDP |
| Peer sconosciuto | Connetti a un ID inventato (`KORG-000000`) | errore nel Log / barra di stato, nessun blocco della finestra |
| Rendezvous spento | Registra senza rendezvous avviato | "Registrazione fallita: il Rendezvous server è avviato...?" in pochi secondi |
| Rendezvous che cade | ferma il rendezvous con sessione attiva | la **sessione già aperta continua** (chat e file funzionano): il rendezvous serve solo a trovarsi |
| Relay che cade | ferma il relay con una sessione via relay | entrambi vedono la sessione chiusa |
| Chiusura durante un file | Chiudi sessione a metà di un file grande | il trasferimento risulta fallito/interrotto, nessun crash, si può riconnettere |
| File vuoto | invia un file di 0 byte (`touch vuoto.txt`) | "completato" su entrambi i lati |
| Più file in coda | invia 3 file uno dopo l'altro | partono uno alla volta e completano tutti |
| Riconnessione | Chiudi sessione e poi Connetti di nuovo | nuova sessione, stesso o altro metodo |

---

## Checklist riassuntiva

- [ ] `Korg.UnitTests`: 0 failures, 0 errors
- [ ] `Korg.LocalLoopback.Test` (normale, `notcp`, `relay`): ALL CHECKS PASSED
- [ ] GUI locale: registrazione, connessione, metodo UDP diretto
- [ ] Chat nei due sensi
- [ ] File grande: md5 identico, "completato" su mittente e ricevente
- [ ] Ping, invio unreliable, burst reliable (fuori ordine = 0)
- [ ] TCP diretto forzato: tutto come sopra
- [ ] Relay forzato: tutto come sopra
- [ ] LAN: relay annunciato con IP reale, tre metodi verificati
- [ ] Internet: metodo ottenuto per ogni coppia di reti annotato
- [ ] Robustezza: tabella del livello 6

---

## Risoluzione problemi

| Sintomo | Causa probabile |
|---|---|
| "Registrazione fallita" | rendezvous non avviato, host/porta errati, 5900/tcp bloccata |
| Registrato ma "Connetti" va sempre in relay | firewall dei client o NAT simmetrico (normale su Internet); in locale controlla di non aver lasciato spuntate le caselle |
| Il relay fallisce solo con PC remoti | rendezvous avviato senza il 3° parametro: annuncia `127.0.0.1` come relay |
| "address already in use" all'avvio di un server | un'altra istanza è ancora attiva: `pgrep -a Korg` |
| Unreliable con molte perdite in locale | stai inviando troppo in fretta (coalescing): usa il pulsante cadenzato |
| Nessun file ricevuto | guarda la "Cartella ricezione" (default `/tmp/KorgDownloads`) o cambiala con **Cambia...** |

Per diagnosi più fini, la scheda **Log** con "Mostra log interno della
libreria" attiva mostra ogni passaggio (stati del client, endpoint
pubblici scoperti, tentativi di negoziazione, errori).
