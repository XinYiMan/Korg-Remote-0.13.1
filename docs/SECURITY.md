# Korg Remote – Sicurezza

Versione 1.0 – 2026-11-21 (fase 6). Complementare a [`ARCHITECTURE.md`](ARCHITECTURE.md) §7
e [`PROTOCOL.md`](PROTOCOL.md).

## 1. Obiettivi e modello di minaccia

Protetti: contenuto delle sessioni (schermo, input, controllo), identità di
operatori e computer, autorizzazioni.

L'attaccante può: osservare, modificare, ritardare, ripetere o iniettare
traffico sulla rete (Internet, LAN, rendezvous e relay compresi); controllare
un rendezvous o un relay; registrarsi come client qualsiasi; possedere un
certificato valido di **altri** ruoli o un certificato revocato o scaduto.

Fuori ambito: computer dell'operatore o assistito già compromessi (malware
locale), furto della chiave della CA, attacchi fisici.

## 2. Primitive (KorgRemoteSecurity, CryptoLib4Pascal 3.1)

| Uso | Primitiva | Verifica |
|---|---|---|
| scambio di chiavi effimero | X25519 (RFC 7748) | vettori RFC 7748 §6.1 |
| firme | Ed25519 (RFC 8032) | vettori RFC 8032 TEST 1-2 |
| derivazione chiavi | HKDF-SHA256 (RFC 5869) | vettori A.1, A.3 |
| integrità | HMAC-SHA256 (RFC 4231) | casi 1-2 |
| cifratura | AES-256-CTR (SP 800-38A) | F.5.5 |
| protezione chiavi | Argon2id v1.3 (RFC 9106) | §5.3 |
| casualità | `TSecureRandom` | |

Nessun algoritmo proprio: Korg Remote compone primitive standard con
costruzioni standard (SIGMA-I, Encrypt-then-MAC, HKDF).

## 3. Identità e certificati

* **CA aziendale**: coppia Ed25519; la chiave privata (`ca.key`, cifrata con
  Argon2id + AES-256-CTR + HMAC) resta sul computer di amministrazione.
* **Computer**: genera da sé la propria chiave al primo avvio
  (`device.key`, cifrata con il *segreto di macchina* `machine.secret`, file
  `0600`), esporta `device.pub`. L'ID `KR-ddd-ddd-ddd` deriva da SHA-256 della
  chiave pubblica: un certificato di computer è valido solo se l'ID coincide.
* **Operatore**: chiave generata con `KorgRemoteCA keygen`, protetta da password.
* **Certificato** (`.krc`): tipo, seriale, ID, nome, chiave, ruolo, permessi,
  validità, emittente; firma Ed25519 della CA con etichetta di dominio.
  Formato binario documentato in `KRCertificates.pas` (non X.509: nessun
  parser ASN.1 esposto ai dati in ingresso).
* **Revoca** (`.krl`): lista firmata con numero di sequenza; si accetta solo
  una lista più recente della corrente.

## 4. Registrazione sul rendezvous (ID stabile)

Il computer chiede di registrarsi con il proprio ID e allega una prova:
certificato + firma del dispositivo su (ID, ora in ms, nonce casuale). Il
rendezvous verifica certificato, corrispondenza dell'ID, finestra di 5 minuti e
nonce non ancora visto (anti-replay). Un computer non può occupare l'ID di un
altro (verificato dai test).

## 5. Handshake (SIGMA-I) e record layer

Descritti in `ARCHITECTURE.md` §7.4–7.5 e nei commenti di
`KRSecureHandshake.pas` / `KRRecordLayer.pas`. Proprietà verificate dai test:

* autenticazione reciproca con i certificati aziendali; rifiuto di CA
  estranea, certificato scaduto, revocato, di tipo sbagliato;
* il client verifica che il computer raggiunto sia **esattamente** l'ID
  digitato: un rendezvous compromesso che dirotta la connessione viene
  rilevato (test d'integrazione "compromised rendezvous");
* segretezza in avanti (chiavi effimere cancellate a fine handshake);
* manomissione di qualsiasi byte, replay, riordino, riflessione e
  spostamento di un record su un altro canale: rifiutati;
* il rifiuto dopo la lettura del certificato dell'operatore arriva cifrato e
  autenticato (motivo vero, non falsificabile).

Permessi effettivi = permessi del certificato ∩ ruolo ∩ richiesta ∩ policy
locale ∩ scelta dell'utente (presidiata). Una sessione termina entro ~2 s se
il certificato del peer viene revocato (`TKRManager.UpdateRevocationList`) o scade.

## 6. Procedure (laboratorio)

```sh
CA=tools/KorgRemoteCA/build/KorgRemoteCA          # tools/KorgRemoteCA/build.sh
$CA init /percorso/sicuro/ca                       # password della CA
# computer: avviare una volta KorgRemote -> <cartella dati>/device.pub
$CA device /percorso/sicuro/ca device.pub "PC contabilità" 365
# operatore
$CA keygen mario.key mario.pub                     # password dell'operatore
$CA operator /percorso/sicuro/ca mario.pub mario.rossi "Mario Rossi" operator 365
# revoca
$CA revoke /percorso/sicuro/ca 7 && $CA crl /percorso/sicuro/ca 30
```

Configurazione (`[Security]` di `host.ini` / `client.ini`): `CaPublicKey`,
`Certificate`, `RevocationList`, e per l'operatore `PrivateKey`. La password
dell'operatore è chiesta all'avvio del client (o `KR_KEY_PASSWORD`).
La modalità di sviluppo non sicura resta disponibile solo con
`AllowInsecureDevelopment=1` su entrambi i lati, ed è segnalata ovunque.

## 6b. Fase 7: server, policy e pubblicazione

* Il rendezvous (`server/KorgRemoteRendezvous`) richiede `ca.pub` e accetta un
  ID stabile solo con la prova firmata dal computer; i computer revocati non
  si registrano.
* **Policy** (`KorgRemoteCA policy` o KorgRemoteAdmin): regole firmate
  "computer (ID o *) / operatore (ID, `role:...` o *) / permessi / modalità".
  Con una policy presente, un accesso non coperto da alcuna regola è negato.
* **Pubblicazione**: `revocation.krl` e `policy.krp` copiati nella
  `PublishDirectory` del rendezvous, che li verifica e li annuncia a tutti i
  computer (e a quelli che si registrano dopo). I computer li accettano solo
  se firmati dalla CA e più recenti, e li conservano su disco.

## 6c. Configurazione automatica (0.10.0)

Dettagli in [`PROVISIONING.md`](PROVISIONING.md) §7. In sintesi:

* la configurazione scaricata dai computer è pubblica e viaggia in HTTP: il
  primo contatto è «fiducia al primo uso». L'impronta della CA è mostrata dal
  configuratore e dal computer; `CaFingerprint` in `config.ini` accanto
  all'eseguibile la rende obbligatoria (configurazione rifiutata se diversa);
* le richieste di certificato sono firmate con la chiave da certificare; il
  computer salva solo un certificato della CA configurata e della propria chiave;
* il rilascio automatico tiene la CA in linea con la password in `ca.password`:
  predefinito automatico solo per i computer, con approvazione per gli operatori;
* la password della chiave dell'operatore resta sul computer (Argon2id);
* limite di richieste per indirizzo; CA usata da un processo alla volta.

## 6d. File e combinazioni di tasti (0.13.0)

* I file viaggiano solo nei record cifrati: il relay non vede nomi né contenuti.
* Il permesso «file» deve esserci in certificato, policy, approvazione e
  impostazioni del computer. Con esso l'operatore legge e scrive **tutto ciò che
  può l'utente collegato**, non una sola cartella: concederlo di conseguenza.
* Ogni copia è nell'audit del computer assistito (`file-received`, `file-sent`,
  `file-refused`: percorso, dimensione, esito), come le combinazioni inviate
  (`shortcut`). Mai i contenuti.
* Nessun antivirus integrato: i file ricevuti sono controllati da quello del
  sistema, come qualsiasi altro file.
* L'annuncio `kr.settings` non è firmato: un rendezvous compromesso può solo
  ridurre lo schermo trasmesso, cambiare quali combinazioni del menu sono
  ammesse o attivare l'avvio di Korg Remote all'accesso (0.13.1), mai concedere
  permessi né aprire sessioni.
* `KorgRemoteSAS` (Windows, facoltativo, installato da un amministratore) gira
  come SYSTEM ma sa fare una sola cosa, aprire la schermata di Ctrl+Alt+Canc:
  nessuna porta, nessun file, nessun parametro. L'installazione lo copia in
  `%ProgramFiles%\KorgRemote` e abilita il criterio `SoftwareSASGeneration` per
  i servizi; `KorgRemoteSAS --uninstall` rimuove il servizio.

## 7. Limiti noti

* Il canale di controllo verso il rendezvous non è cifrato: transitano ID,
  indirizzi IP e prove firmate (non riutilizzabili), mai contenuti di sessione.
  Il relay vede dimensioni e tempi dei messaggi cifrati (metadati).
* Windows: il segreto di macchina è un file nel profilo; protezione DPAPI e
  servizio di sistema da realizzare; macOS Keychain non realizzato.
* Nessun rinnovo delle chiavi a metà sessione (le sessioni si rinegoziano a
  ogni connessione e riconnessione); il contatore a 64 bit non può esaurirsi.
* CryptoLib4Pascal 3.1 non offre AEAD: si usa Encrypt-then-MAC (suite 1);
  una suite AES-GCM / ChaCha20-Poly1305 potrà essere aggiunta e negoziata.
* Nessuna revisione esterna del codice crittografico: consigliata prima
  della messa in produzione.
