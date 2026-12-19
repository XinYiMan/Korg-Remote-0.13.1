# KorgRemoteManager

Motore applicativo di Korg Remote (fase 4). Coordina KorgNetworkLibrary,
KorgScreenLibrary e KorgInputLibrary; nessuna dipendenza LCL. Architettura:
[`docs/ARCHITECTURE.md`](../../docs/ARCHITECTURE.md), protocollo:
[`docs/PROTOCOL.md`](../../docs/PROTOCOL.md).

> **Sicurezza – stato attuale.** Questa versione contiene solo la modalità di
> sviluppo **non sicura** (suite 0): nessuna cifratura, identità dichiarate e
> non verificate. È disattivata per default (`[Security] AllowInsecureDevelopment=0`):
> con la configurazione predefinita ogni sessione viene rifiutata con
> `SecurityError`. La fase 6 aggiunge handshake e cifratura reali senza
> cambiare l'API del Manager. Non usare fuori da un laboratorio.

## Unit

| Unit | Contenuto |
|---|---|
| `KRManager` | `TKRManager`: registrazione, instradamento delle sessioni di rete, politica locale, token di ripresa, slot di controllo, supervisione |
| `KRSession` | `TKRSession`, `TKRHostSession` (cattura + pompa video con conferme, ricevitore input, approvazione, permessi, RELEASE_ALL), `TKRClientSession` (ricostruzione, sender input, riconnessione) |
| `KRHandshake` | handshake astratto + `TKRInsecureHandshake` (sviluppo) |
| `KRLink` | collegamento di rete della sessione, `IKRRecordProtection` + `TKRInsecureProtection` |
| `KRWorker` | thread con coda limitata e tick |
| `KRAudit` | audit JSON-lines giornaliero, conservazione, esportazione CSV |
| `KRBridge` | conversioni monitor Screen ↔ Input ↔ Common, verifiche a compilazione |
| `KRRandom` | byte casuali dal sistema operativo (provvisorio, fase 6: CryptoLib4Pascal) |

## Uso

```pascal
uses KRTypes, KRConfig, KRHandshake, KRSession, KRManager;

{ computer controllato }
O := KRDefaultManagerOptions;
O.Config := KRLoadConfig('korgremote.ini', nil);
O.Identity.Id := 'KR-123-456-789';  O.Identity.IsDevice := True;
O.EnableHost := True;  O.EnableClient := False;
Host := TKRManager.Create(O);
Host.OnApprovalRequest := @AskUser;   // chiamare S.Approve(perm) o S.Reject
Host.Start;

{ computer dell'operatore }
O.Identity.Id := 'mario.rossi';  O.Identity.IsDevice := False;
O.Identity.Role := krrOperator;
O.EnableHost := False;  O.EnableClient := True;
Client := TKRManager.Create(O);
Client.Start;
S := Client.Connect(IdHost, ksmAttended, [krpViewScreen, krpControlMouse, krpControlKeyboard]);
// quando S.State = kssActive:
S.ScreenReceiver.GetVirtualDesktopImage(Img);   // desktop ricostruito
S.InputSender...                                // o TKorgInputLCLAdapter
S.SetInputEnabled(True, True);
S.SelectMonitors([IdMonitor]);  S.SetQuality(kqpSpeed, 15);
S.Close;
```

Gli eventi (`OnSessionAdded`, `OnSessionState`, `OnApprovalRequest`,
`OnFrame`, `OnMonitorsChanged`, `OnSessionRemoved`, `OnLog`) arrivano da thread
di lavoro: un'applicazione LCL li passa al thread principale con
`TThread.Queue`. Un puntatore di sessione resta valido fino a `OnSessionRemoved`.

## Comportamenti verificati dai test

`tests/KRIntegrationTest` (rendezvous, relay, 2 host e 3 operatori reali
in-process; backend schermo `image` con due monitor di cui uno a coordinate
negative, backend input `recording`), 58 controlli in ciascuna modalità UDP /
TCP diretto / relay:

* registrazione; sessione presidiata con approvazione e permessi ridotti
  dall'utente locale; identità di sviluppo segnalata come non verificata;
* ricostruzione pixel per pixel dei due monitor, aggiornamenti incrementali;
* input: movimento a coordinate negative, pulsante, tasto rifiutato senza permesso;
* revoca: rilascio immediato del pulsante premuto, client avvisato, input rifiutato;
* RTT, frame, byte, trasporto;
* chiusura dell'operatore senza riconnessione;
* sessione non presidiata senza approvazione; tasto tenuto premuto rilasciato
  sull'host alla caduta di rete; riconnessione automatica con token di ripresa;
  risincronizzazione dello schermo;
* due operatori contemporanei, un solo controllo per volta;
* rifiuto dell'utente; modalità non sicura rifiutata dall'host e dal client;
* audit (eventi, nessun contenuto digitato).

`tests/KRManagerUnitTests`: 15 test (worker, audit, handshake di sviluppo,
protezione, casuali). `KR_DEBUG=1 ./build.sh`: range/overflow check + heaptrc,
nessuna perdita del codice Korg Remote (3 blocchi interni di Indy `IdThread`).

## Limiti noti (fase 4)

* Solo modalità di sviluppo non sicura (vedi sopra).
* Cursore remoto: solo la posizione (dal backend input, `GetCursorPos`);
  la forma non è fornita da nessuna delle librerie: arriverà con XFixes /
  `GetCursorInfo` nella fase 5.
* Se la connessione al rendezvous cade mentre ci sono sessioni aperte, la
  nuova registrazione avviene solo quando le sessioni finiscono (la libreria
  di rete non può ricrearsi mentre le sue sessioni UDP usano il socket).
* Un'istanza di cattura per ogni sessione host: più osservatori dello stesso
  computer moltiplicano il lavoro di cattura.
* Verificato solo in-process con backend di test: cattura X11 e iniezione
  reali con le applicazioni della fase 5.
* Windows: nessuna separazione servizio / agente di sessione (fase successiva).
