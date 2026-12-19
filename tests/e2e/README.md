# Korg Remote – prove end-to-end

## Automatica, un computer (`run-e2e.sh`)

Requisiti: programmi compilati (`remote/build.sh`, `server/build.sh`,
`tools/KorgRemoteCA/build.sh`), pacchetti `xserver-xephyr`, `x11-utils`
(xev, xprop), `x11-apps` (xclock).

```sh
tests/e2e/run-e2e.sh [cartella-di-lavoro]     # codice di uscita 0 = tutto superato
```
Si aprono due finestre Xephyr (computer remoto e operatore): non usare
mouse e tastiera al loro interno durante la prova. Configurazioni, chiavi e
registri restano nella cartella di lavoro (temporanea se non indicata).

Lo stesso programma `KorgRemote` fa da computer assistito e (con `--selftest`,
che implica `--no-host`) da operatore. L'ultima parte prova la configurazione
automatica: cartella del server creata da `KorgRemoteServerConfig --init`,
computer nuovo avviato con solo `--server=`, richiesta di certificato approvata
con `KorgRemoteServerConfig --approve-all`, registrazione con l'ID certificato
e sessione verso quel computer. Dalla 0.13.0 prova anche le copie di file nei
due sensi e le combinazioni di tasti. Dalla 0.13.1 anche
l'avvio all'accesso deciso dal server. Risultato al 2026-12-17: 49/49.

Test d'integrazione della sola configurazione automatica, senza finestre:
`tests/provisioning/KRProvisioningTest` (compilato da `server/build.sh`), 48/48.

## Manuale, due computer reali

Serve: un server (o uno dei due PC) per rendezvous e relay, porte TCP 5900,
UDP 5901, TCP 5902 raggiungibili.

1. Server: `KorgRemoteServerConfig` (CA, porte, Salva, Avvia i servizi) –
   `docs/PROVISIONING.md`; in alternativa a mano come in `server/README.md`.
2. PC assistito e PC operatore: avviare `KorgRemote` e scegliere il server
   nella finestra di configurazione; sul PC operatore richiedere l'abilitazione
   (scheda Dai assistenza) e approvarla nel configuratore.
4. Verificare e annotare:
   * sessione presidiata: richiesta di approvazione, permessi ridotti;
   * sessione non presidiata (se consentita dalla policy);
   * mouse, tastiera (anche lettere accentate e scorciatoie), più monitor;
   * trasporto mostrato nella barra di stato (UDP diretto / TCP / relay),
     poi `Transport=relay` nel client: la sessione passa dal relay;
   * staccare il cavo di rete per 5 s: la sessione si riconnette, nessun
     tasto resta premuto sul PC assistito;
   * revoca dell'operatore pubblicata: la sessione si chiude entro pochi secondi;
   * registri di audit su entrambi i PC (nessun testo digitato).
