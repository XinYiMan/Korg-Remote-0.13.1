# Korg Remote – Manuel complet

Version {{version}}. Ce manuel décrit tout ce que fait Korg Remote : pour les personnes qui reçoivent de l'aide, pour celles qui en donnent et pour celles qui administrent le système. Les noms en **gras** des boutons, onglets et messages sont ceux que le programme affiche en français.

Pour aller vite : utilisateurs §6, techniciens §7, administrateurs §2 et §4.

## 1. Qu'est-ce que Korg Remote

Korg Remote permet au service informatique de voir et de commander à distance les ordinateurs de l'entreprise. Tout reste en interne : les serveurs appartiennent à l'entreprise et aucune donnée ne passe par des services extérieurs.

### 1.1 Ce qu'il fait

* **Écran distant** : un ou tous les moniteurs, avec qualité et vitesse réglables, adapté à la fenêtre, en taille réelle ou en plein écran.
* **Souris et clavier** de l'ordinateur distant, y compris des combinaisons comme Ctrl+Alt+Suppr.
* **Fichiers et dossiers** dans les deux sens, avec reprise après une interruption et vérification finale.
* **Chat** entre la personne qui aide et celle qui est aidée.
* **Assistance avec approbation** (mot de passe et accord de l'utilisateur) ou **accès sans surveillance** aux ordinateurs autorisés.
* **Plusieurs sessions à la fois**, chacune dans un onglet.
* **Configuration automatique** : un nouvel ordinateur n'a besoin de connaître que le serveur.
* **Sécurité** : identités certifiées par l'entreprise, sessions chiffrées de bout en bout, règles d'accès signées, révocation immédiate, journal des accès.
* **Cinq langues** : italien, anglais, français, espagnol et chinois simplifié.

### 1.2 Les programmes

| Programme | Où | À quoi il sert |
|---|---|---|
| `KorgRemote` | chaque ordinateur | recevoir et donner de l'aide : c'est le même programme |
| `KorgRemoteServerConfig` | serveur | prépare et démarre le serveur, approuve les demandes, révoque les certificats |
| `KorgRemoteRendezvous` | serveur | enregistre les ordinateurs, les met en relation, distribue configuration, révocations et règles |
| `KorgRemoteRelay` | serveur | relaie les sessions quand la connexion directe est impossible |
| `KorgRemoteAdmin` | ordinateur de l'administrateur | autorité de certification, règles d'accès, état du serveur, journaux |
| `KorgRemoteCA` | ordinateur de l'administrateur | les mêmes fonctions de certification, en ligne de commande |
| `KorgRemoteSAS` | ordinateurs Windows assistés, facultatif | permet Ctrl+Alt+Suppr à distance |

### 1.3 Comment ça marche

1. Chaque ordinateur s'enregistre sur le serveur (rendezvous) avec son ID, par exemple `KR-123-456-789`.
2. Le technicien saisit l'ID. Le serveur met les deux ordinateurs en contact.
3. Les deux ordinateurs se connectent **directement** (UDP ou TCP). Si le réseau ne le permet pas, la session passe par le relay, qui ne voit que des données chiffrées.
4. Les deux ordinateurs vérifient leurs certificats et chiffrent la session. C'est seulement alors que l'ordinateur assisté examine la demande.

### 1.4 Systèmes pris en charge

| Système | État |
|---|---|
| Windows 10 et 11 (64 bits) | pris en charge ; se compile depuis les sources, il n'y a pas de programme d'installation |
| Ubuntu 24.04+, Linux Mint 22+, Debian 13+ (amd64), session X11 | pris en charge, avec des paquets `.deb` |
| Linux avec Wayland | non pris en charge : utiliser une session X11 |
| macOS | non pris en charge |

## 2. Démarrage rapide

1. **Serveur** : ouvrir `KorgRemoteServerConfig`. Dans [[Autorità (CA)]], cliquer sur [[Crea la CA aziendale]] et cocher [[Conserva la password della CA sul server (necessario per il rilascio automatico)]].
2. Dans [[Server]], indiquer le nom et l'adresse, cliquer sur [[Salva la configurazione]], puis [[Servizi]] → [[Avvia i servizi]].
3. **Chaque ordinateur** : démarrer `KorgRemote`, choisir le serveur dans la liste et cliquer sur [[Configura]].
4. **Technicien** : dans [[Dai assistenza]], cliquer sur [[Richiedi l'abilitazione a dare assistenza]]. L'administrateur approuve dans le configurateur, onglet [[Richieste]].
5. **Première session** : le technicien saisit l'ID et le mot de passe lus par l'utilisateur et clique sur [[Connetti]] ; l'utilisateur clique sur [[Consenti]].

## 3. Installation

### 3.1 Windows

1. Installer Lazarus 64 bits puis, depuis son gestionnaire de paquets en ligne, Indy 10.
2. Copier les sources dans un dossier dont le nom ne contient pas d'espaces, par exemple `C:\korg`, et compiler :

@@win-build

Les programmes sont créés dans `server\build` et `remote\build`. Si Lazarus n'est pas dans `C:\lazarus`, indiquer d'abord le chemin de `lazbuild.exe` dans la variable `LAZBUILD`.

Sur chaque ordinateur, copier `KorgRemote.exe` dans `C:\Program Files\KorgRemote`, un dossier que les utilisateurs ordinaires ne peuvent pas modifier. À côté, on peut placer :

* `config.ini`, exporté par le configurateur, pour proposer tout de suite le bon serveur (§5.2) ;
* `KorgRemoteSAS.exe`, pour Ctrl+Alt+Suppr (§5.6) ;
* `libzstd.dll`, facultative : elle réduit les données de l'écran. La placer sur **tous** les ordinateurs, y compris ceux des techniciens, ou sur aucun.

Sur le serveur, copier les trois programmes de `server\build` dans le **même dossier** : le configurateur cherche les deux autres à côté de lui.

### 3.2 Linux

Vérifier les paquets et installer celui des ordinateurs :

@@deb-check

@@deb-client

| Paquet | Contenu |
|---|---|
| `korgremote` | le programme pour recevoir et donner de l'aide ; démarre tout seul à l'ouverture de session de chaque utilisateur |
| `korgremote-admin` | `korgremote-admin`, `korgremote-server-config` et `korgremote-ca` |
| `korgremote-rendezvous` | serveur rendezvous, comme service systemd |
| `korgremote-relay` | serveur relay, comme service systemd |

Les programmes sont dans `/opt/korgremote`.

### 3.3 Ports et pare-feu

Sur le **serveur**, doivent être accessibles :

| Port | Protocole | Usage |
|---|---|---|
| 5900 | TCP | rendezvous |
| 5901 | UDP | rendezvous, pour la connexion directe |
| 5902 | TCP | relay |
| 5903 | TCP | configuration automatique et certificats |
| 5904 | UDP | recherche du serveur sur le réseau |

Sous Windows, dans une invite de commandes en tant qu'administrateur :

@@win-firewall

Aucun port fixe n'est à ouvrir sur les ordinateurs : si la connexion directe est bloquée, la session passe par le relay.

### 3.4 Dossier des données

Configuration, clés, certificats et journaux se trouvent dans `C:\korgremote` sous Windows et dans `~/.config/korgremote` sous Linux. On peut choisir un autre dossier, par ordre de priorité, avec `--datadir=`, avec la variable `KR_DATA_DIR` ou avec `DataDir` dans `config.ini`.

| Fichier | Contenu |
|---|---|
| `host.ini` | réglages pour recevoir de l'aide |
| `client.ini` | réglages pour donner de l'aide, ordinateurs récents et enregistrés |
| `ca.pub` | clé publique de l'autorité de l'entreprise |
| `device.key`, `device.pub`, `device.krc` | clé privée, clé publique et certificat de l'ordinateur |
| `machine.secret` | secret local qui protège `device.key` |
| `operatore.key`, `operatore.krc` | clé et certificat du technicien |
| `audit-host`, `audit-client` | journaux des accès |

> Ne jamais copier `device.key` d'un ordinateur à l'autre, même dans une image disque : deux ordinateurs auraient la même identité. Sous Windows, `C:\korgremote` est partagé par tous les utilisateurs du PC.

## 4. Le serveur

`KorgRemoteServerConfig` fait tout depuis une seule fenêtre. Le dossier du serveur par défaut est `C:\korgremote\server` sous Windows et `~/korgremote-server` sous Linux.

### 4.1 Créer l'autorité de l'entreprise

L'autorité de certification (CA) est l'identité de l'entreprise : elle signe les certificats des ordinateurs et des techniciens.

1. Onglet [[Autorità (CA)]] → [[Crea la CA aziendale]]. Le mot de passe doit avoir au moins 10 caractères.
2. Noter l'**empreinte** affichée et la communiquer aux utilisateurs : elle permet de reconnaître le vrai serveur.
3. Conserver en lieu sûr une copie du dossier `ca` et le mot de passe. S'ils sont perdus, tous les certificats sont à refaire.

Le même onglet décide comment délivrer les certificats :

| Rubrique | Choix | Conseil |
|---|---|---|
| [[Computer (per ricevere assistenza):]] | [[automatico]], [[con approvazione nella scheda Richieste]], [[disattivato]] | automatique |
| [[Operatori (per dare assistenza):]] | les mêmes | avec approbation |
| [[Validità dei certificati (giorni): computer]] | de 1 à 3650 | 365 |

> La délivrance automatique exige de conserver le mot de passe de la CA dans le fichier `ca.password` du serveur. Quiconque peut lire ce fichier peut créer des certificats : protéger le dossier.

### 4.2 Onglet Serveur

| Rubrique | Signification |
|---|---|
| [[Nome del server (lo vedono i computer):]] | le nom affiché dans la liste au premier démarrage des ordinateurs |
| [[Indirizzo del server per i computer:]] | automatique, ou une adresse IP ou un nom DNS |
| [[Rendezvous: porta TCP]] | ports TCP et UDP du rendezvous |
| [[Relay: indirizzo e porta TCP]] | vide = la même adresse que le serveur |
| [[Configurazione automatica: porta HTTP]] | port HTTP et recherche sur le réseau |
| [[Collegamento dei computer:]] | automatique, TCP seulement, ou toujours par le relay |
| [[Ricerche al minuto per operatore:]] | limite des recherches d'ordinateurs de chaque technicien |
| [[Scadenza della registrazione (s):]] | délai après lequel un ordinateur qui ne répond pas est considéré comme déconnecté |
| [[Conservazione dell'audit (giorni):]] | durée de conservation des journaux du serveur |

Après chaque modification, cliquer sur [[Salva la configurazione]].

### 4.3 Réglages pour les ordinateurs

**Initiaux** : ils s'appliquent quand un ordinateur est configuré. Ce sont [[Accettano richieste di assistenza (con approvazione dell'utente)]] et [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]].

**Immédiats** : ils s'appliquent en quelques secondes, même aux ordinateurs déjà connectés :

* [[Avvia sempre Korg Remote all'accesso dell'utente (subito, anche sui computer già configurati)]] : voir §5.5.
* [[Risoluzione dello schermo trasmesso (%):]] : 100 est la pleine résolution. Une valeur plus basse réduit les données sur les réseaux lents ; les clics restent précis.
* [[Combinazioni di tasti che gli operatori possono inviare]] : seules les combinaisons cochées apparaissent dans le menu [[Tasti]].

### 4.4 Demandes, certificats et révocation

* Onglet [[Richieste]] : ordinateurs et techniciens en attente. [[Approva]] demande l'ID, le nom, le rôle et la validité ; [[Rifiuta]] demande un motif, que le demandeur verra.
* Onglet [[Certificati]] : tous les certificats délivrés. [[Revoca il certificato]] agit tout de suite : les sessions de ce certificat sont fermées.

### 4.5 Démarrer les services

Dans l'onglet [[Servizi]] :

* [[Avvia i servizi]] et [[Ferma i servizi]] commandent le rendezvous et le relay et affichent leurs messages ;
* [[Verifica la configurazione automatica]] contrôle que les ordinateurs peuvent trouver le serveur ;
* [[Esporta config.ini per i computer]] crée le fichier à placer à côté de `KorgRemote` (§5.2).

> Les services démarrés ici **s'arrêtent quand on ferme le configurateur**.

Pour les garder toujours actifs sous Windows, créer dans le Planificateur de tâches deux tâches « au démarrage de l'ordinateur » avec ces commandes :

@@win-services

### 4.6 Services systemd sous Linux

Les paquets `korgremote-rendezvous` et `korgremote-relay` tournent sans privilèges, avec l'utilisateur `korgremote`. Le rendezvous ne démarre que si `/etc/korgremote/ca.pub` existe.

@@deb-server

Dans `rendezvous.ini`, indiquer dans `[Relay] Host` l'adresse du relay telle que la voient les ordinateurs. Pour la configuration automatique, mettre `Enabled=1` dans `[Provisioning]` (§11.3).

### 4.7 Sans fenêtres

Le configurateur fonctionne aussi depuis un script. Sous Linux, il a quand même besoin d'une session graphique : sur un serveur qui n'en a pas, utiliser les services (§4.6) et `KorgRemoteCA` (§8.5).

@@srvcfg-init

## 5. Les ordinateurs

### 5.1 Premier démarrage

Au premier démarrage apparaît [[Korg Remote - configurazione]], avec les serveurs trouvés sur le réseau.

1. Choisir le serveur de l'entreprise. S'il n'apparaît pas, saisir son adresse.
2. Cliquer sur [[Configura]] et comparer l'empreinte avec celle communiquée par l'administrateur.
3. L'ordinateur crée sa clé, demande son certificat et obtient son ID. Avec la délivrance automatique, quelques secondes suffisent.

Le certificat se renouvelle tout seul avant l'échéance. Pour changer de serveur : [[Configurazione]] → [[Cambia server aziendale]].

### 5.2 Préparer de nombreux ordinateurs

Placer `config.ini` à côté du programme :

@@config-ini

Avec `CaFingerprint`, l'ordinateur n'accepte **que** le serveur ayant cette empreinte. `Servers` ajoute des adresses à la liste du premier démarrage. Toutes les lignes sont facultatives.

Pour configurer sans questions, utiliser `--server=` avec l'adresse, ou `--server=auto` pour le premier serveur trouvé.

> Sous Windows, `--server=` peut afficher une fenêtre de message : ne pas l'utiliser dans les scripts de stratégie de groupe, ils resteraient bloqués.

### 5.3 Réglages de l'ordinateur

Onglet [[Ricevi assistenza]] → [[Configurazione]] :

| Rubrique | Signification |
|---|---|
| [[Nome di questo computer:]] | le nom que voient les techniciens |
| [[Accetta richieste di assistenza (con approvazione dell'utente)]] | assistance avec approbation |
| [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]] | voir §5.4 |
| [[Permetti agli operatori di inviare e ricevere file]] | si la case est décochée, aucun technicien ne peut copier de fichiers |
| [[Avvia Korg Remote all'accesso dell'utente]] | voir §5.5 |
| [[Password personale:]] | remplace le mot de passe aléatoire ; au moins 6 caractères |
| [[FPS massimi:]] | images par seconde, 60 au maximum |
| [[Timeout approvazione (s):]] | temps pour répondre à une demande |
| [[Finestra di riconnessione (s):]] | temps pour reprendre une session après une coupure du réseau |
| [[Cartella registro di audit:]] | où écrire les journaux |
| [[Registro diagnostico dettagliato]] | messages techniques supplémentaires, pour chercher un problème |
| [[Modalità di sviluppo NON sicura (solo laboratorio)]] | supprime chiffrement et identité : jamais en entreprise |

Cliquer sur [[Salva e riavvia il servizio]] : les sessions ouvertes sont fermées.

### 5.4 Accès sans surveillance

Le technicien se connecte sans mot de passe et sans que personne confirme. Il faut que :

* l'ordinateur le permette (§5.3) ;
* le certificat du technicien ait le rôle [[Operatore]] ou [[Amministratore]] ;
* les règles d'accès, s'il y en a, le prévoient (§8.2).

La session reste visible sur l'ordinateur, où l'on peut l'interrompre.

### 5.5 Démarrage automatique

Korg Remote démarre **à l'ouverture de session de l'utilisateur**, réduit dans la zone de notification. Il ne démarre pas sur l'écran de connexion. Il y a trois façons :

| Qui décide | Comment | Pour qui |
|---|---|---|
| l'utilisateur | case [[Avvia Korg Remote all'accesso dell'utente]] | seulement cet utilisateur |
| le serveur | case du configurateur (§4.3) | chaque utilisateur qui a déjà démarré Korg Remote au moins une fois ; la case devient grise : [[(deciso dal server aziendale)]] |
| l'administrateur du PC Windows | clé de registre | tous les utilisateurs du PC : [[(deciso dall'amministratore del computer)]] |

La clé de registre se règle en tant qu'administrateur, ou par stratégie de groupe :

@@win-run

Si le serveur retire l'obligation, le démarrage déjà activé reste et la case redevient modifiable. Sous Linux, le paquet active déjà le démarrage pour tous.

### 5.6 Ctrl+Alt+Suppr sous Windows

Windows n'accepte Ctrl+Alt+Suppr que d'un service du système. `KorgRemoteSAS` est ce service et ne fait rien d'autre : il n'ouvre aucun port et ne démarre pas Korg Remote. On l'active une fois, en tant qu'administrateur, avec [[Attiva Ctrl+Alt+Canc]] ou :

@@sas

### 5.7 Mot de passe personnel par script

La commande vaut pour l'utilisateur courant ; avec une valeur vide, le mot de passe aléatoire revient. Le fichier ne garde qu'une vérification chiffrée, jamais le mot de passe.

@@access-password

## 6. Recevoir de l'aide

### 6.1 L'onglet Recevoir de l'aide

Un clic sur l'icône de la zone de notification ouvre Korg Remote. Fermer la fenêtre la cache seulement : pour quitter vraiment, utiliser [[Esci]] dans le menu de l'icône.

En haut se trouvent les deux choses à communiquer au technicien :

* l'**ID de l'ordinateur** ; [[Copia ID]] le copie ;
* le **mot de passe**, aléatoire et nouveau à chaque démarrage. [[Nuova password]] le change tout de suite. Si un mot de passe personnel est défini, c'est lui qui vaut.

Le mot de passe seul ne suffit pas : votre accord est toujours nécessaire.

### 6.2 Autoriser ou refuser

Quand un technicien se connecte apparaît [[Korg Remote - richiesta di accesso]], avec son nom, son identité vérifiée et les autorisations demandées : [[Vedere lo schermo]], [[Usare il mouse]], [[Usare la tastiera]], [[Inviare e ricevere file]].

On peut décocher certaines autorisations, puis choisir [[Consenti]] ou [[Rifiuta]]. Sans réponse, la demande expire, en général après 60 secondes.

> N'autoriser que les personnes attendues. Avec l'autorisation des fichiers, le technicien peut lire et écrire tout ce que peut l'utilisateur connecté.

### 6.3 Pendant la session

Dans l'onglet [[Sessioni]] :

* [[Sospendi controllo]] retire souris et clavier au technicien, qui continue à voir ; [[Riprendi controllo]] les lui rend ;
* [[Solo visualizzazione]] retire le contrôle jusqu'à la fin de la session ;
* [[Interrompi sessione]] et [[Interrompi tutte]] ferment tout de suite.

En bas, on lit quels fichiers sont copiés. L'onglet [[Chat]] sert à écrire aux techniciens connectés : s'ils sont plusieurs, tous lisent tout. L'onglet [[Registro]] montre les accès passés.

Korg Remote n'enregistre jamais ce qui est tapé.

## 7. Donner de l'aide

### 7.1 Obtenir l'habilitation

On le fait une seule fois. Dans [[Dai assistenza]], cliquer sur [[Richiedi l'abilitazione a dare assistenza]] et indiquer le nom, l'identifiant et un mot de passe d'au moins 8 caractères. Le mot de passe protège la clé personnelle sur cet ordinateur et n'est jamais envoyé.

Après l'approbation de l'administrateur, l'habilitation arrive toute seule, en laissant Korg Remote ouvert. Avant l'échéance apparaît [[Rinnova l'abilitazione]].

### 7.2 Se connecter

1. Saisir l'ID, ou le choisir dans [[Recenti:]] et [[Computer salvati:]]. [[Salva ID]] donne un nom à un ordinateur.
2. Choisir [[Assistenza (l'utente approva)]] et saisir le mot de passe affiché sur l'ordinateur, ou [[Accesso non presidiato]].
3. Avec [[Solo visualizzazione]], on regarde sans commander.
4. Cliquer sur [[Connetti]]. La première fois, le mot de passe de votre clé est demandé.

Après 5 mots de passe erronés, il faut attendre une minute. Un seul technicien à la fois peut commander un ordinateur ; les autres peuvent regarder.

### 7.3 La barre de la session

| Commande | Effet |
|---|---|
| choix du moniteur | un moniteur ou [[Tutti i monitor]] |
| [[Automatica]], [[Velocità]], [[Qualità]] | [[Velocità]] comprime davantage photos et vidéos ; les autres ne perdent aucun détail |
| [[Adatta alla finestra]], [[Dimensione reale]] | la seconde est la meilleure pour les petits textes |
| [[Mouse]], [[Tastiera]] | activent ou coupent votre contrôle |
| [[Pausa]] | suspend souris et clavier ; l'image continue |
| [[Aggiorna]] | redessine tout l'écran |
| [[Schermo intero]] | aussi avec Ctrl+Alt+Entrée |
| [[File]], [[Tasti]], [[Chat]] | voir §7.4, §7.5 et §7.6 |
| [[Disconnetti]] | ferme la session |

Pour quitter le plein écran, amener la souris sur le bord supérieur : une barre avec le bouton de sortie apparaît. Ctrl+Alt+Entrée fonctionne aussi.

La ligne d'état indique le type de connexion, le délai (RTT), les images par seconde, la quantité de données et les autorisations accordées.

### 7.4 Fichiers

Le plus rapide est de **faire glisser** fichiers et dossiers sur l'image : ils arrivent sur le bureau de l'ordinateur distant. Pour choisir les dossiers, ou pour recevoir, cliquer sur [[File]] : à gauche se trouve [[Questo computer]], à droite l'ordinateur distant.

1. Ouvrir les deux dossiers. [[Risorse]] mène au bureau, aux documents et aux disques.
2. Sélectionner un ou plusieurs fichiers ou dossiers.
3. Cliquer sur [[Invia]] ou [[Ricevi]].

Si un nom existe déjà, on choisit entre [[Mantieni entrambi]], [[Sostituisci]] et [[Salta]] : rien n'est écrasé sans demander. Les copies continuent même si l'on ferme la fenêtre et reprennent toutes seules après une brève coupure. Un fichier n'apparaît sous son nom que lorsqu'il est arrivé en entier et a été vérifié.

Si [[File]] est désactivé, l'autorisation manque dans au moins un de ces endroits : certificat, règles, accord de l'utilisateur, réglages de l'ordinateur. Ou bien l'autre ordinateur a une version antérieure à la 0.13.0.

### 7.5 Combinaisons de touches

[[Tasti]] envoie à l'ordinateur distant des combinaisons que votre ordinateur garderait pour lui : Ctrl+Alt+Suppr, Ctrl+Maj+Échap, Alt+Tab, Win+R, Win+L, Impr. écran et d'autres. La liste est décidée par le serveur et l'autorisation du clavier est nécessaire.

> Sous Windows, l'écran de sécurité (Ctrl+Alt+Suppr) et l'écran de verrouillage (Win+L) **ne se voient pas** et ne se commandent pas à distance : une personne devant l'ordinateur doit continuer. Pour le Gestionnaire des tâches, utiliser Ctrl+Maj+Échap.

### 7.6 Chat

[[Chat]] ouvre le volet des messages à côté de l'image. Il s'ouvre tout seul quand la personne assistée écrit.

### 7.7 Si le réseau est coupé

La session essaie de reprendre toute seule, en général pendant 60 secondes. Sur l'ordinateur distant, aucune touche ne reste enfoncée.

## 8. Administration

### 8.1 La console KorgRemoteAdmin

Elle sert à ce que le configurateur ne fait pas, surtout aux règles d'accès. Elle peut ouvrir la même CA que le configurateur : le dossier `ca` dans celui du serveur.

| Onglet | Fonctions |
|---|---|
| [[Autorità]] | [[Apri (password)]], [[Crea nuova CA]] |
| [[Computer]] | liste des certificats, [[Certifica computer (device.pub)]], [[Revoca]] |
| [[Operatori]] | liste, [[Genera chiave operatore]], [[Certifica operatore]], [[Revoca]] |
| [[Policy]] | règles d'accès (§8.2) |
| [[Pubblicazione]] | [[Genera lista di revoca]], [[Pubblica revoca e policy]] |
| [[Server]] | ordinateurs connectés, versions, statistiques du relay, journal du serveur |
| [[Registri]] | [[Apri file di audit]] d'un ou de plusieurs ordinateurs, avec filtre |

### 8.2 Règles d'accès

Sans règles, ce sont le certificat et les réglages de l'ordinateur qui décident. Dès que des règles sont publiées, **ce qu'aucune règle n'autorise est interdit**.

Chaque règle indique : quel ordinateur (ID, ou `*` pour tous), quel technicien (ID, `role:operator` pour un rôle, ou `*`), quelles autorisations, et si elle vaut pour l'assistance avec approbation, l'accès sans surveillance ou les deux.

1. Onglet [[Policy]] → [[Aggiungi regola]], remplir la ligne, puis [[Firma la policy]].
2. Onglet [[Pubblicazione]] : indiquer le dossier `publish` du serveur et cliquer sur [[Pubblica revoca e policy]].

Les ordinateurs connectés la reçoivent en quelques secondes et la conservent.

> Les règles écrites avant la 0.13.0 ne contiennent pas l'autorisation des fichiers et la refusent donc : l'ajouter, signer et publier à nouveau.

### 8.3 Rôles

| Rôle | Peut |
|---|---|
| [[Visualizzatore]] | seulement voir, avec approbation |
| [[Operatore]] | voir, commander, copier des fichiers, accéder sans approbation là où c'est permis |
| [[Amministratore]] | comme l'opérateur ; sert à distinguer les personnes dans les règles |

### 8.4 Révoquer

Depuis le configurateur, [[Revoca il certificato]] suffit. Depuis la console : [[Revoca]], puis [[Genera lista di revoca]] et [[Pubblica revoca e policy]]. La validité en jours que demande la console n'est qu'un rappel : une liste publiée reste en vigueur jusqu'à l'arrivée d'une plus récente.

### 8.5 Ligne de commande

Les mots de passe sont lus dans `KR_CA_PASSWORD` et `KR_KEY_PASSWORD`, sinon ils sont demandés.

@@ca-cli

Le fichier des règles a une ligne par règle : ordinateur, technicien, autorisations, modes.

@@rules

## 9. Sécurité

* **Identité** : chaque ordinateur et chaque technicien a une clé privée qui ne quitte jamais son ordinateur, et un certificat signé par l'entreprise. L'ID d'un ordinateur dérive de sa clé : personne ne peut utiliser l'ID d'un autre.
* **Chiffrement de bout en bout** : X25519 et Ed25519 pour les clés et les signatures, AES-256 avec HMAC-SHA256 pour les données. Nouvelles clés à chaque session. Le serveur et le relay ne peuvent lire ni l'écran, ni les touches, ni les fichiers, ni le chat.
* **Autorisations** : ne vaut que ce qui est accordé à la fois par le certificat, le rôle, les règles, les réglages de l'ordinateur et l'accord de l'utilisateur.
* **Révocation** : ferme les sessions en cours en quelques secondes.
* **Mots de passe** : protégés avec Argon2id, jamais enregistrés en clair. Exception : `ca.password`, si l'on choisit la délivrance automatique.
* **Première connexion** : la configuration initiale circule sans chiffrement. Comparer l'empreinte, ou la rendre obligatoire avec `CaFingerprint`.
* **Antivirus** : Korg Remote ne contrôle pas les fichiers reçus ; celui du système s'en charge.
* Le code cryptographique n'a pas eu de révision externe : elle est conseillée avant un usage critique.

À protéger toujours : le dossier `ca`, son mot de passe et le dossier du serveur.

## 10. Journaux (audit)

Chaque ordinateur écrit un fichier par jour, par exemple `audit-2026-12-17.jsonl`, dans `audit-host` (aide reçue) et `audit-client` (aide donnée). Le rendezvous a aussi le sien, dans le dossier `status`.

Ils contiennent : qui, quand, depuis quel ordinateur, autorisations, résultat et motif, fichiers copiés (chemin et taille), combinaisons envoyées. Ils ne contiennent **jamais** ce qui est tapé, les images, le contenu des fichiers ou du chat.

On les lit avec [[Mostra registro di audit]], on les exporte avec [[Esporta audit (CSV)]] et on les consulte ensemble dans la console, onglet [[Registri]]. Les heures sont en UTC et les textes en anglais, identiques pour toute l'entreprise.

## 11. Fichiers de configuration

En général, il n'est pas nécessaire d'y toucher : les programmes les écrivent. Les valeurs entre parenthèses sont celles admises.

### 11.1 host.ini et client.ini

| Rubrique | Par défaut | Signification |
|---|---|---|
| `[Server] RendezvousHost` | – | adresse du serveur |
| `[Server] RendezvousTcpPort` | 5900 | port TCP |
| `[Server] RendezvousUdpPort` | 5901 | port UDP |
| `[Server] Transport` | auto | connexion (auto, tcp, relay) |
| `[Host] AllowAttended` | 1 | assistance avec approbation |
| `[Host] AllowUnattended` | 0 | accès sans surveillance |
| `[Host] AllowFileTransfer` | 1 | copie de fichiers |
| `[Session] ApprovalTimeoutSec` | 60 | temps pour répondre (5–600) |
| `[Session] ReconnectWindowSec` | 60 | temps pour se reconnecter (0–3600) |
| `[Session] MaxSessions` | 8 | sessions simultanées (1–64) |
| `[Session] MaxControllingSessions` | 1 | techniciens qui commandent en même temps |
| `[Screen] QualityProfile` | auto | qualité (auto, speed, quality) |
| `[Screen] MaxFps` | 30 | images par seconde (1–60) |
| `[Security] CaPublicKey` | – | clé publique de la CA |
| `[Security] Certificate` | – | certificat de l'ordinateur ou du technicien |
| `[Security] PrivateKey` | – | clé du technicien, seulement `client.ini` |
| `[Security] RevocationList` | – | liste de révocation, facultative |
| `[Log] Directory` | dossier des données | dossier des journaux |
| `[Log] AuditRetentionDays` | 180 | jours de conservation (1–3650) |
| `[Log] Diagnostic` | 0 | messages techniques détaillés |

Les chemins relatifs partent du dossier des données. Sous Linux, les fichiers modèles de l'entreprise dans `/etc/korgremote` sont copiés au premier démarrage de chaque utilisateur.

### 11.2 config.ini

| Rubrique | Signification |
|---|---|
| `DataDir` | dossier des données ; accepte des variables comme `%LOCALAPPDATA%` |
| `Servers` | serveurs à proposer au premier démarrage |
| `CaFingerprint` | seule empreinte acceptée |

### 11.3 rendezvous.ini

| Rubrique | Par défaut | Signification |
|---|---|---|
| `[Rendezvous] TcpPort`, `UdpPort` | 5900, 5901 | ports |
| `[Relay] Host`, `Port` | –, 5902 | relay, tel que l'atteignent les ordinateurs |
| `[Security] CaPublicKey` | – | clé publique de la CA |
| `[Security] PublishDirectory` | – | dossier des révocations et des règles |
| `[Screen] ScalePercent` | 100 | résolution transmise (10–100) ★ |
| `[Keyboard] Shortcuts` | toutes | combinaisons admises ; vide = aucune ★ |
| `[Computers] Autostart` | 0 | démarrage obligatoire à l'ouverture de session ★ |
| `[Limits] MaxLookupsPerMinute` | 30 | recherches par technicien ; 0 = sans limite |
| `[Limits] ClientTtlSeconds` | 120 | expiration de l'enregistrement (10–3600) |
| `[Status] Directory` | – | état et journaux |
| `[Status] AuditRetentionDays` | 365 | jours de conservation |
| `[Provisioning] Enabled` | 0 | configuration automatique ; le configurateur l'active |
| `[Provisioning] ServerName`, `PublicHost` | – | nom et adresse montrés aux ordinateurs |
| `[Provisioning] Port`, `DiscoveryPort` | 5903, 5904 | HTTP et recherche ; 0 = pas de recherche |
| `[Provisioning] Transport` | auto | connexion des ordinateurs |
| `[Provisioning] HostAllowAttended`, `HostAllowUnattended` | 1, 0 | réglages initiaux des ordinateurs |
| `[Enrollment] Devices`, `Operators` | auto, manual | délivrance des certificats (auto, manual, off) |
| `[Enrollment] CaDirectory`, `CaPasswordFile` | – | nécessaires pour la délivrance automatique |
| `[Enrollment] DeviceDays`, `OperatorDays` | 365 | validité des certificats |
| `[Enrollment] OperatorRole` | 1 | rôle automatique (0 observateur, 1 opérateur, 2 administrateur) |
| `[Enrollment] MaxRequestsPerMinute` | 20 | demandes par adresse |

★ relu pendant que le serveur fonctionne ; pour les autres rubriques, redémarrer les services.

Noms pour `Shortcuts`, séparés par des virgules : `ctrl-alt-del`, `ctrl-shift-esc`, `ctrl-esc`, `alt-tab`, `alt-f4`, `alt-f2`, `win`, `win-d`, `win-e`, `win-r`, `win-l`, `win-tab`, `print-screen`, `alt-print-screen`.

### 11.4 relay.ini

| Rubrique | Par défaut | Signification |
|---|---|---|
| `[Relay] TcpPort` | 5902 | port |
| `[Limits] MaxPairings` | 4096 | sessions simultanées |
| `[Limits] MaxBytesPerSecondPerPairing` | 0 | limite de débit par session et par sens ; 0 = aucune |
| `[Status] Directory` | – | dossier de `relay.json` |
| `[Status] StatsIntervalSec` | 60 | intervalle d'écriture des statistiques |

## 12. Options et variables

### 12.1 KorgRemote

@@connect

| Option | Effet |
|---|---|
| `--minimized` | démarre dans la zone de notification, sans fenêtre |
| `--server=` | configure depuis le serveur indiqué, ou `auto` |
| `--connect=` | se connecte tout de suite à un ID |
| `--unattended`, `--viewonly` | avec `--connect=` : sans approbation, affichage seul |
| `--no-host` | seulement donner de l'aide |
| `--no-setup`, `--no-splash` | sans configuration initiale, sans écran de démarrage |
| `--datadir=` | dossier des données |
| `--host-config=`, `--client-config=` | autres fichiers de configuration |
| `--set-access-password` | définit le mot de passe personnel (§5.7) |
| `--lang=` | langue : `it`, `en`, `fr`, `es`, `zh` |

### 12.2 KorgRemoteServerConfig

| Option | Effet |
|---|---|
| `--dir=` | dossier du serveur |
| `--init` | crée la CA et la configuration |
| `--list`, `--approve-all` | affiche ou approuve les demandes en attente |
| `--server-name=`, `--public-host=`, `--relay-host=` | nom et adresses |
| `--rdv-tcp=`, `--rdv-udp=`, `--relay-port=`, `--prov-port=`, `--disc-port=` | ports |
| `--devices=`, `--operators=` | délivrance : `auto`, `manual`, `off` |
| `--unattended=`, `--autostart=` | 0 ou 1 |
| `--screen-scale=`, `--shortcuts=` | résolution transmise, combinaisons admises |
| `--store-password` | conserve le mot de passe de la CA |

`KorgRemoteRendezvous` et `KorgRemoteRelay` acceptent `--config=` et `--credits`.

### 12.3 Variables d'environnement

| Variable | Usage |
|---|---|
| `KR_DATA_DIR` | dossier des données |
| `KR_LANG` | langue |
| `KR_CA_PASSWORD` | mot de passe de la CA, pour les scripts |
| `KR_KEY_PASSWORD` | mot de passe de la clé du technicien |
| `KR_ACCESS_PASSWORD` | mot de passe d'accès |

### 12.4 Langue

Korg Remote utilise la langue du système, ou l'anglais si elle n'est pas parmi les cinq. On la change dans l'onglet [[Crediti]] et elle s'applique au redémarrage, proposé tout de suite. Le choix appartient à chaque personne : technicien et utilisateur peuvent utiliser des langues différentes.

## 13. Résoudre les problèmes

### 13.1 Messages de fermeture

| Message | Que faire |
|---|---|
| [[computer non in linea o ID errato]] | contrôler l'ID ; vérifier que Korg Remote est démarré sur l'autre ordinateur |
| [[password di accesso errata]] | se faire relire le mot de passe : il change à chaque démarrage ; après 5 erreurs, attendre une minute |
| [[rifiutata dall'utente]] | l'utilisateur a choisi de refuser |
| [[nessuna risposta alla richiesta]] | l'utilisateur n'a pas répondu à temps |
| [[non consentita dalle regole]] | les règles, le rôle ou les réglages de l'ordinateur ne permettent pas cet accès |
| [[computer occupato]] | un autre technicien commande déjà et l'on peut seulement regarder ; ou trop de sessions sont ouvertes |
| [[interrotta dall'utente del computer]] | l'utilisateur a fermé la session |
| [[credenziale revocata]], [[credenziale scaduta]] | demander un nouveau certificat à l'administrateur |
| [[versione incompatibile]] | mettre à jour le programme le plus ancien |
| [[il computer remoto non risponde]] | ordinateur éteint, en veille ou déconnecté du réseau |
| [[errore di sicurezza]] | identité non vérifiable : ne pas insister et prévenir l'administrateur |

### 13.2 Problèmes fréquents

| Problème | Solution |
|---|---|
| aucun serveur dans la liste du premier démarrage | saisir l'adresse à la main ; contrôler le pare-feu (UDP 5904, TCP 5903) et que les services sont démarrés |
| tout s'arrête quand on ferme le configurateur | c'est prévu : voir §4.5 |
| certificat en attente | l'approuver dans [[Richieste]], ou activer la délivrance automatique |
| écran lent | choisir [[Velocità]], réduire la résolution transmise, sous Windows placer `libzstd.dll` sur tous les ordinateurs (§3.1) |
| textes peu lisibles | choisir [[Dimensione reale]] et remettre la résolution à 100 |
| Ctrl+Alt+Suppr ne fonctionne pas | activer le service sur l'ordinateur assisté (§5.6) |
| fenêtres d'administration ou écran de verrouillage invisibles | limite de Windows : une personne sur place doit agir (§15) |
| [[Korg Remote è già in esecuzione (icona nell'area di notifica).]] | l'ouvrir depuis l'icône |
| la configuration ne s'enregistre pas sur un PC partagé | il manque des droits sur `C:\korgremote` : les corriger, ou utiliser `%LOCALAPPDATA%` dans `DataDir` |
| sous Linux, l'écran ne se voit pas | la session est Wayland : se connecter avec X11 |

## 14. Mettre à jour, sauvegarder, supprimer

* **Mettre à jour** : d'abord le serveur, puis les ordinateurs assistés, enfin les techniciens. Réglages, clés et certificats restent. Sous Windows, fermer Korg Remote, remplacer les programmes et redémarrer.
* **Sauvegarder** : le dossier du serveur, avec `ca` et son mot de passe. Les autres ordinateurs n'ont pas besoin de copie : ils peuvent demander un nouveau certificat, avec un nouvel ID.
* **Supprimer sous Windows** : s'il est installé, `KorgRemoteSAS --uninstall` ; retirer le démarrage automatique ; effacer les programmes et `C:\korgremote`.
* **Supprimer sous Linux** : `sudo apt remove korgremote`. Les dossiers des données restent et s'effacent à la main.

Quand un ordinateur est retiré ou qu'un technicien quitte l'entreprise, révoquer son certificat (§8.4).

## 15. Limites

* Sous Windows, on ne voit ni ne commande l'écran de connexion, l'écran de verrouillage, l'écran de sécurité et les demandes de l'administrateur (UAC).
* Il n'y a pas de programme d'installation pour Windows, ni de service Windows pour le serveur.
* Le presse-papiers (copier-coller) n'est pas partagé entre les deux ordinateurs ; le son n'est pas transmis.
* Wayland et macOS ne sont pas pris en charge.
* Sous Windows, les clés sont protégées par les droits des fichiers, pas par le système (DPAPI).
* La connexion des ordinateurs au rendezvous n'est pas chiffrée : on peut observer les ID et les adresses IP, jamais le contenu des sessions.

## 16. Crédits et licence

Korg Remote a été réalisé par **Sammarco Francesco** (francesco.sammarco@gmail.com). C'est un logiciel open source sous licence MIT (fichier `LICENSE`), fourni « tel quel », sans garantie d'aucune sorte : chacun l'utilise sous sa propre responsabilité.

Bibliothèques tierces : CryptoLib4Pascal, HashLib4Pascal et SimpleBaseLib4Pascal (Ugochukwu Mmaduekwe, licence MIT), Indy, Free Pascal et Lazarus.
