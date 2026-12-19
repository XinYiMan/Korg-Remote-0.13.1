{ Texts of the interface, see KRLang.pas. UTF-8.

  TEXTS: the key is the Italian text as written in the sources with _().
  TEXTS_EN: texts born in English (reasons that arrive from another computer
  or from the server, buttons of the LCL, key combinations).

  Same %d, %s... in every language; another order is written with the
  position: %1:s is the second one. The test TestKRLang checks the marks and
  that no text of the sources is missing. }

const
  TEXTS: array[0..604] of TEntry = (
    (K: 'avvio all''accesso attivato dal server aziendale';
     En: 'start at logon turned on by the company server';
     Fr: 'démarrage à l''ouverture de session activé par le serveur de l''entreprise';
     Es: 'inicio al iniciar sesión activado por el servidor de la empresa';
     Zh: '公司服务器已启用登录时启动'),
    (K: '(deciso dal server aziendale)';
     En: '(decided by the company server)';
     Fr: '(décidé par le serveur de l''entreprise)';
     Es: '(decidido por el servidor de la empresa)';
     Zh: '（由公司服务器决定）'),
    (K: '(deciso dall''amministratore del computer)';
     En: '(decided by the administrator of the computer)';
     Fr: '(décidé par l''administrateur de l''ordinateur)';
     Es: '(decidido por el administrador del equipo)';
     Zh: '（由计算机管理员决定）'),
    (K: 'Avvia sempre Korg Remote all''accesso dell''utente (subito, anche sui computer già configurati)';
     En: 'Always start Korg Remote when the user logs on (at once, also on computers already configured)';
     Fr: 'Toujours démarrer Korg Remote à l''ouverture de session (aussitôt, même sur les ordinateurs déjà configurés)';
     Es: 'Iniciar siempre Korg Remote al iniciar sesión (de inmediato, también en los equipos ya configurados)';
     Zh: '用户登录时始终启动 Korg Remote（立即生效，包括已配置的计算机）'),
    (K: 'la risposta non è una configurazione di Korg Remote';
     En: 'the answer is not a Korg Remote configuration';
     Fr: 'la réponse n''est pas une configuration de Korg Remote';
     Es: 'la respuesta no es una configuración de Korg Remote';
     Zh: '响应不是 Korg Remote 配置'),
    (K: 'server %s:%d non raggiungibile (%s)';
     En: 'server %s:%d not reachable (%s)';
     Fr: 'serveur %s:%d injoignable (%s)';
     Es: 'servidor %s:%d no accesible (%s)';
     Zh: '无法连接服务器 %s:%d（%s）'),
    (K: 'server occupato (';
     En: 'server busy (';
     Fr: 'serveur occupé (';
     Es: 'servidor ocupado (';
     Zh: '服务器忙 ('),
    (K: 'formato della configurazione non supportato';
     En: 'configuration format not supported';
     Fr: 'format de configuration non pris en charge';
     Es: 'formato de configuración no admitido';
     Zh: '不支持的配置格式'),
    (K: 'chiave della CA mancante o non valida';
     En: 'CA key missing or not valid';
     Fr: 'clé de la CA absente ou non valide';
     Es: 'clave de la CA ausente o no válida';
     Zh: 'CA 密钥缺失或无效'),
    (K: 'l''impronta della CA del server (%s) non corrisponde a quella attesa (%s): configurazione rifiutata';
     En: 'the fingerprint of the server''s CA (%s) does not match the expected one (%s): configuration refused';
     Fr: 'l''empreinte de la CA du serveur (%s) ne correspond pas à celle attendue (%s) : configuration refusée';
     Es: 'la huella de la CA del servidor (%s) no coincide con la esperada (%s): configuración rechazada';
     Zh: '服务器 CA 指纹（%s）与预期指纹（%s）不一致：已拒绝配置'),
    (K: 'Server';
     En: 'Server';
     Fr: 'Serveur';
     Es: 'Servidor';
     Zh: '服务器'),
    (K: 'certificato ricevuto non valido: ';
     En: 'the certificate received is not valid: ';
     Fr: 'certificat reçu non valide : ';
     Es: 'el certificado recibido no es válido: ';
     Zh: '收到的证书无效： '),
    (K: 'password della chiave errata';
     En: 'wrong key password';
     Fr: 'mot de passe de la clé erroné';
     Es: 'contraseña de la clave incorrecta';
     Zh: '密钥密码错误'),
    (K: 'nessuna richiesta inviata';
     En: 'no request sent';
     Fr: 'aucune demande envoyée';
     Es: 'ninguna solicitud enviada';
     Zh: '未发送任何申请'),
    (K: 'Crediti';
     En: 'Credits';
     Fr: 'Crédits';
     Es: 'Créditos';
     Zh: '致谢'),
    (K: 'La nuova lingua si vede dal prossimo avvio. Riavviare adesso?';
     En: 'The new language is used from the next start. Restart now?';
     Fr: 'La nouvelle langue sera utilisée au prochain démarrage. Redémarrer maintenant ?';
     Es: 'El nuevo idioma se usará en el próximo inicio. ¿Reiniciar ahora?';
     Zh: '新语言将在下次启动时生效。现在重新启动吗？'),
    (K: 'Lingua';
     En: 'Language';
     Fr: 'Langue';
     Es: 'Idioma';
     Zh: '语言'),
    (K: 'Versione ';
     En: 'Version ';
     Fr: 'Version ';
     Es: 'Versión ';
     Zh: '版本 '),
    (K: 'Avvio in corso...';
     En: 'Starting...';
     Fr: 'Démarrage...';
     Es: 'Iniciando...';
     Zh: '正在启动...'),
    (K: 'errore interno dell''interfaccia: ';
     En: 'internal error of the interface: ';
     Fr: 'erreur interne de l''interface : ';
     Es: 'error interno de la interfaz: ';
     Zh: '界面内部错误： '),
    (K: 'nessun certificato aziendale configurato';
     En: 'no company certificate configured';
     Fr: 'aucun certificat d''entreprise configuré';
     Es: 'ningún certificado de empresa configurado';
     Zh: '未配置企业证书'),
    (K: 'file di sicurezza non leggibili: ';
     En: 'security files not readable: ';
     Fr: 'fichiers de sécurité illisibles : ';
     Es: 'archivos de seguridad ilegibles: ';
     Zh: '无法读取安全文件： '),
    (K: 'chiave del dispositivo non disponibile: ';
     En: 'device key not available: ';
     Fr: 'clé de l''appareil non disponible : ';
     Es: 'clave del dispositivo no disponible: ';
     Zh: '设备密钥不可用： '),
    (K: 'certificato %s valido fino al %s';
     En: 'certificate %s valid until %s';
     Fr: 'certificat %s valable jusqu''au %s';
     Es: 'certificado %s válido hasta el %s';
     Zh: '证书 %s 有效期至 %s'),
    (K: 'certificato non utilizzabile: ';
     En: 'certificate not usable: ';
     Fr: 'certificat inutilisable : ';
     Es: 'certificado no utilizable: ';
     Zh: '证书无法使用： '),
    (K: 'chiave privata non configurata';
     En: 'private key not configured';
     Fr: 'clé privée non configurée';
     Es: 'clave privada no configurada';
     Zh: '未配置私钥'),
    (K: '%s (%s) - certificato valido fino al %s';
     En: '%s (%s) - certificate valid until %s';
     Fr: '%s (%s) - certificat valable jusqu''au %s';
     Es: '%s (%s) - certificado válido hasta el %s';
     Zh: '%s（%s）- 证书有效期至 %s'),
    (K: 'credenziali non utilizzabili: ';
     En: 'credentials not usable: ';
     Fr: 'identifiants inutilisables : ';
     Es: 'credenciales no utilizables: ';
     Zh: '凭据无法使用： '),
    (K: 'Non connesso';
     En: 'Not connected';
     Fr: 'Non connecté';
     Es: 'No conectado';
     Zh: '未连接'),
    (K: 'Connessione in corso';
     En: 'Connecting';
     Fr: 'Connexion en cours';
     Es: 'Conectando';
     Zh: '正在连接'),
    (K: 'Autenticazione';
     En: 'Authentication';
     Fr: 'Authentification';
     Es: 'Autenticación';
     Zh: '正在验证身份'),
    (K: 'In attesa di approvazione';
     En: 'Waiting for approval';
     Fr: 'En attente d''approbation';
     Es: 'En espera de aprobación';
     Zh: '等待批准'),
    (K: 'Connesso';
     En: 'Connected';
     Fr: 'Connecté';
     Es: 'Conectado';
     Zh: '已连接'),
    (K: 'Attiva';
     En: 'Active';
     Fr: 'Active';
     Es: 'Activa';
     Zh: '活动'),
    (K: 'In pausa';
     En: 'Paused';
     Fr: 'En pause';
     Es: 'En pausa';
     Zh: '已暂停'),
    (K: 'Riconnessione in corso';
     En: 'Reconnecting';
     Fr: 'Reconnexion en cours';
     Es: 'Reconectando';
     Zh: '正在重新连接'),
    (K: 'Chiusura';
     En: 'Closing';
     Fr: 'Fermeture';
     Es: 'Cerrando';
     Zh: '正在关闭'),
    (K: 'Chiusa';
     En: 'Closed';
     Fr: 'Fermée';
     Es: 'Cerrada';
     Zh: '已关闭'),
    (K: 'Errore';
     En: 'Error';
     Fr: 'Erreur';
     Es: 'Error';
     Zh: '错误'),
    (K: 'visualizzazione';
     En: 'view';
     Fr: 'affichage';
     Es: 'visualización';
     Zh: '查看'),
    (K: 'mouse';
     En: 'mouse';
     Fr: 'souris';
     Es: 'ratón';
     Zh: '鼠标'),
    (K: 'tastiera';
     En: 'keyboard';
     Fr: 'clavier';
     Es: 'teclado';
     Zh: '键盘'),
    (K: 'non presidiato';
     En: 'unattended';
     Fr: 'sans surveillance';
     Es: 'desatendido';
     Zh: '无人值守'),
    (K: 'configurazione';
     En: 'configuration';
     Fr: 'configuration';
     Es: 'configuración';
     Zh: '配置'),
    (K: 'file';
     En: 'files';
     Fr: 'fichiers';
     Es: 'archivos';
     Zh: '文件'),
    (K: 'nessuno';
     En: 'none';
     Fr: 'aucune';
     Es: 'ninguno';
     Zh: '无'),
    (K: 'chiusa da questo computer';
     En: 'closed by this computer';
     Fr: 'fermée par cet ordinateur';
     Es: 'cerrada por este equipo';
     Zh: '由本机关闭'),
    (K: 'chiusa dall''altro computer';
     En: 'closed by the other computer';
     Fr: 'fermée par l''autre ordinateur';
     Es: 'cerrada por el otro equipo';
     Zh: '由对方计算机关闭'),
    (K: 'rifiutata dall''utente';
     En: 'refused by the user';
     Fr: 'refusée par l''utilisateur';
     Es: 'rechazada por el usuario';
     Zh: '被用户拒绝'),
    (K: 'nessuna risposta alla richiesta';
     En: 'no answer to the request';
     Fr: 'aucune réponse à la demande';
     Es: 'sin respuesta a la solicitud';
     Zh: '请求无人应答'),
    (K: 'non consentita dalle regole';
     En: 'not allowed by the rules';
     Fr: 'non autorisée par les règles';
     Es: 'no permitida por las reglas';
     Zh: '规则不允许'),
    (K: 'autenticazione fallita';
     En: 'authentication failed';
     Fr: 'échec de l''authentification';
     Es: 'autenticación fallida';
     Zh: '身份验证失败'),
    (K: 'credenziale revocata';
     En: 'credential revoked';
     Fr: 'certificat révoqué';
     Es: 'credencial revocada';
     Zh: '凭据已吊销'),
    (K: 'credenziale scaduta';
     En: 'credential expired';
     Fr: 'certificat expiré';
     Es: 'credencial caducada';
     Zh: '凭据已过期'),
    (K: 'versione incompatibile';
     En: 'incompatible version';
     Fr: 'version incompatible';
     Es: 'versión incompatible';
     Zh: '版本不兼容'),
    (K: 'il computer remoto non risponde';
     En: 'the remote computer does not answer';
     Fr: 'l''ordinateur distant ne répond pas';
     Es: 'el equipo remoto no responde';
     Zh: '远程计算机没有响应'),
    (K: 'connessione di rete persa';
     En: 'network connection lost';
     Fr: 'connexion réseau perdue';
     Es: 'conexión de red perdida';
     Zh: '网络连接中断'),
    (K: 'errore di protocollo';
     En: 'protocol error';
     Fr: 'erreur de protocole';
     Es: 'error de protocolo';
     Zh: '协议错误'),
    (K: 'errore di sicurezza';
     En: 'security error';
     Fr: 'erreur de sécurité';
     Es: 'error de seguridad';
     Zh: '安全错误'),
    (K: 'computer occupato';
     En: 'computer busy';
     Fr: 'ordinateur occupé';
     Es: 'equipo ocupado';
     Zh: '计算机忙'),
    (K: 'accesso revocato dall''amministratore';
     En: 'access revoked by the administrator';
     Fr: 'accès révoqué par l''administrateur';
     Es: 'acceso revocado por el administrador';
     Zh: '访问权限已被管理员撤销'),
    (K: 'riconnessione non riuscita in tempo';
     En: 'could not reconnect in time';
     Fr: 'reconnexion impossible dans le délai prévu';
     Es: 'no se pudo reconectar a tiempo';
     Zh: '未能及时重新连接'),
    (K: 'applicazione chiusa';
     En: 'application closed';
     Fr: 'application fermée';
     Es: 'aplicación cerrada';
     Zh: '程序已关闭'),
    (K: 'interrotta dall''utente del computer';
     En: 'interrupted by the user of the computer';
     Fr: 'interrompue par l''utilisateur de l''ordinateur';
     Es: 'interrumpida por el usuario del equipo';
     Zh: '被该计算机的用户中断'),
    (K: 'password di accesso errata';
     En: 'wrong access password';
     Fr: 'mot de passe d''accès erroné';
     Es: 'contraseña de acceso incorrecta';
     Zh: '访问密码错误'),
    (K: 'UDP diretto';
     En: 'direct UDP';
     Fr: 'UDP direct';
     Es: 'UDP directo';
     Zh: 'UDP 直连'),
    (K: 'TCP diretto';
     En: 'direct TCP';
     Fr: 'TCP direct';
     Es: 'TCP directo';
     Zh: 'TCP 直连'),
    (K: 'non presidiata';
     En: 'unattended';
     Fr: 'sans surveillance';
     Es: 'desatendida';
     Zh: '无人值守'),
    (K: 'presidiata';
     En: 'attended';
     Fr: 'avec approbation';
     Es: 'atendida';
     Zh: '有人值守'),
    (K: 'Visualizzatore';
     En: 'Viewer';
     Fr: 'Observateur';
     Es: 'Observador';
     Zh: '查看者'),
    (K: 'Operatore';
     En: 'Operator';
     Fr: 'Opérateur';
     Es: 'Operador';
     Zh: '操作员'),
    (K: 'Amministratore';
     En: 'Administrator';
     Fr: 'Administrateur';
     Es: 'Administrador';
     Zh: '管理员'),
    (K: 'Servizio operatore non avviato';
     En: 'Operator service not started';
     Fr: 'Service opérateur non démarré';
     Es: 'Servicio de operador no iniciado';
     Zh: '操作员服务未启动'),
    (K: 'ID del computer da assistere:';
     En: 'ID of the computer to assist:';
     Fr: 'ID de l''ordinateur à assister :';
     Es: 'ID del equipo que se va a asistir:';
     Zh: '被协助计算机的 ID：'),
    (K: 'Password mostrata sul computer:';
     En: 'Password shown on that computer:';
     Fr: 'Mot de passe affiché sur l''ordinateur :';
     Es: 'Contraseña mostrada en el equipo:';
     Zh: '该计算机上显示的密码：'),
    (K: 'La password che il computer da assistere mostra nella scheda "Ricevi assistenza"';
     En: 'The password that the computer to assist shows in the "Get assistance" tab';
     Fr: 'Le mot de passe que l''ordinateur à assister affiche dans l''onglet « Recevoir de l''aide »';
     Es: 'La contraseña que el equipo que se va a asistir muestra en la pestaña «Recibir asistencia»';
     Zh: '被协助计算机在“接受协助”选项卡中显示的密码'),
    (K: 'Assistenza (l''utente approva)';
     En: 'Assistance (the user approves)';
     Fr: 'Assistance (avec approbation)';
     Es: 'Asistencia (el usuario aprueba)';
     Zh: '协助（需用户批准）'),
    (K: 'Accesso non presidiato';
     En: 'Unattended access';
     Fr: 'Accès sans surveillance';
     Es: 'Acceso desatendido';
     Zh: '无人值守访问'),
    (K: 'Solo visualizzazione';
     En: 'View only';
     Fr: 'Affichage seul';
     Es: 'Solo visualización';
     Zh: '仅查看'),
    (K: 'Connetti';
     En: 'Connect';
     Fr: 'Se connecter';
     Es: 'Conectar';
     Zh: '连接'),
    (K: 'Recenti:';
     En: 'Recent:';
     Fr: 'Récents :';
     Es: 'Recientes:';
     Zh: '最近：'),
    (K: 'Computer salvati:';
     En: 'Saved computers:';
     Fr: 'Ordinateurs enregistrés :';
     Es: 'Equipos guardados:';
     Zh: '已保存的计算机：'),
    (K: 'Salva ID...';
     En: 'Save ID...';
     Fr: 'Enregistrer l''ID...';
     Es: 'Guardar ID...';
     Zh: '保存 ID...'),
    (K: 'Rimuovi';
     En: 'Remove';
     Fr: 'Supprimer';
     Es: 'Quitar';
     Zh: '删除'),
    (K: 'MODALITÀ DI SVILUPPO';
     En: 'DEVELOPMENT MODE';
     Fr: 'MODE DE DÉVELOPPEMENT';
     Es: 'MODO DE DESARROLLO';
     Zh: '开发模式'),
    (K: 'NON SICURA';
     En: 'NOT SECURE';
     Fr: 'NON SÉCURISÉ';
     Es: 'NO SEGURO';
     Zh: '不安全'),
    (K: 'Inizio';
     En: 'Home';
     Fr: 'Accueil';
     Es: 'Inicio';
     Zh: '主页'),
    (K: 'Richiedi l''abilitazione a dare assistenza...';
     En: 'Ask for permission to give assistance...';
     Fr: 'Demander l''habilitation à aider...';
     Es: 'Solicitar la habilitación para asistir...';
     Zh: '申请提供协助的权限...'),
    (K: 'Esci da schermo intero (Ctrl+Alt+Invio)';
     En: 'Exit full screen (Ctrl+Alt+Enter)';
     Fr: 'Quitter le plein écran (Ctrl+Alt+Entrée)';
     Es: 'Salir de pantalla completa (Ctrl+Alt+Intro)';
     Zh: '退出全屏 (Ctrl+Alt+Enter)'),
    (K: 'File';
     En: 'Files';
     Fr: 'Fichiers';
     Es: 'Archivos';
     Zh: '文件'),
    (K: 'Tasti';
     En: 'Keys';
     Fr: 'Touches';
     Es: 'Teclas';
     Zh: '按键'),
    (K: 'Disconnetti';
     En: 'Disconnect';
     Fr: 'Déconnecter';
     Es: 'Desconectar';
     Zh: '断开'),
    (K: 'Il certificato di operatore è scaduto o sta per scadere: richiedine il rinnovo.';
     En: 'The operator certificate has expired or is about to expire: ask for its renewal.';
     Fr: 'Le certificat d''opérateur a expiré ou va expirer : demandez son renouvellement.';
     Es: 'El certificado de operador ha caducado o está a punto de caducar: solicite su renovación.';
     Zh: '操作员证书已过期或即将过期：请申请续期。'),
    (K: 'Rinnova l''abilitazione...';
     En: 'Renew the permission...';
     Fr: 'Renouveler l''habilitation...';
     Es: 'Renovar la habilitación...';
     Zh: '续期权限...'),
    (K: 'Richiesta di abilitazione inviata al server %s: in attesa dell''approvazione dell''amministratore. Il ' +
      'certificato arriverà da solo; puoi lasciare Korg Remote aperto.';
     En: 'Request sent to the server %s: waiting for the approval of the administrator. The certificate will arrive by ' +
      'itself; you can leave Korg Remote open.';
     Fr: 'Demande envoyée au serveur %s : en attente de l''approbation de l''administrateur. Le certificat arrivera ' +
      'tout seul ; vous pouvez laisser Korg Remote ouvert.';
     Es: 'Solicitud enviada al servidor %s: en espera de la aprobación del administrador. El certificado llegará ' +
      'solo; puede dejar Korg Remote abierto.';
     Zh: '申请已发送到服务器 %s：等待管理员批准。证书会自动送达，您可以让 Korg Remote ' +
      '保持打开。'),
    (K: 'Invia di nuovo la richiesta...';
     En: 'Send the request again...';
     Fr: 'Renvoyer la demande...';
     Es: 'Enviar de nuevo la solicitud...';
     Zh: '重新发送申请...'),
    (K: 'Per dare assistenza ad altri computer serve un''abilitazione rilasciata dall''amministratore di Korg Remote. ' +
      'La chiave viene creata su questo computer e protetta da una password scelta da te.';
     En: 'To assist other computers you need a permission issued by the administrator of Korg Remote. The key is ' +
      'created on this computer and protected by a password that you choose.';
     Fr: 'Pour aider d''autres ordinateurs, il faut une habilitation délivrée par l''administrateur de Korg Remote. ' +
      'La clé est créée sur cet ordinateur et protégée par un mot de passe choisi par vous.';
     Es: 'Para asistir a otros equipos se necesita una habilitación emitida por el administrador de Korg Remote. La ' +
      'clave se crea en este equipo y se protege con una contraseña elegida por usted.';
     Zh: '要协助其他计算机，需要由 Korg Remote 管理员签发权限。' +
      '密钥在本机上生成，并由您选择的密码保护。'),
    (K: 'Password della chiave dell''operatore:';
     En: 'Password of the operator key:';
     Fr: 'Mot de passe de la clé d''opérateur :';
     Es: 'Contraseña de la clave del operador:';
     Zh: '操作员密钥的密码：'),
    (K: 'nessun certificato di operatore';
     En: 'no operator certificate';
     Fr: 'aucun certificat d''opérateur';
     Es: 'ningún certificado de operador';
     Zh: '没有操作员证书'),
    (K: ' (non abilitato)';
     En: ' (not enabled)';
     Fr: ' (non habilité)';
     Es: ' (no habilitado)';
     Zh: ' （未获授权）'),
    (K: 'Password errata.';
     En: 'Wrong password.';
     Fr: 'Mot de passe erroné.';
     Es: 'Contraseña incorrecta.';
     Zh: '密码错误。'),
    (K: 'Nessun server configurato';
     En: 'No server configured';
     Fr: 'Aucun serveur configuré';
     Es: 'Ningún servidor configurado';
     Zh: '未配置服务器'),
    (K: 'Errore: ';
     En: 'Error: ';
     Fr: 'Erreur : ';
     Es: 'Error: ';
     Zh: '错误： '),
    (K: 'Invio della richiesta al server ';
     En: 'Sending the request to the server ';
     Fr: 'Envoi de la demande au serveur ';
     Es: 'Enviando la solicitud al servidor ';
     Zh: '正在将申请发送到服务器 '),
    (K: 'Abilitazione a dare assistenza concessa';
     En: 'Permission to give assistance granted';
     Fr: 'Habilitation à aider accordée';
     Es: 'Habilitación para asistir concedida';
     Zh: '已获得提供协助的权限'),
    (K: 'Certificato ricevuto.';
     En: 'Certificate received.';
     Fr: 'Certificat reçu.';
     Es: 'Certificado recibido.';
     Zh: '已收到证书。'),
    (K: 'Richiesta non accettata: ';
     En: 'Request not accepted: ';
     Fr: 'Demande refusée : ';
     Es: 'Solicitud no aceptada: ';
     Zh: '申请未被接受： '),
    (K: 'Tutti i monitor';
     En: 'All monitors';
     Fr: 'Tous les écrans';
     Es: 'Todos los monitores';
     Zh: '所有显示器'),
    (K: 'Automatica';
     En: 'Automatic';
     Fr: 'Automatique';
     Es: 'Automática';
     Zh: '自动'),
    (K: 'Velocità';
     En: 'Speed';
     Fr: 'Vitesse';
     Es: 'Velocidad';
     Zh: '速度优先'),
    (K: 'Qualità';
     En: 'Quality';
     Fr: 'Qualité';
     Es: 'Calidad';
     Zh: '画质优先'),
    (K: 'Mouse';
     En: 'Mouse';
     Fr: 'Souris';
     Es: 'Ratón';
     Zh: '鼠标'),
    (K: 'Tastiera';
     En: 'Keyboard';
     Fr: 'Clavier';
     Es: 'Teclado';
     Zh: '键盘'),
    (K: 'Adatta alla finestra';
     En: 'Fit to the window';
     Fr: 'Adapter à la fenêtre';
     Es: 'Ajustar a la ventana';
     Zh: '适应窗口'),
    (K: 'Dimensione reale';
     En: 'Actual size';
     Fr: 'Taille réelle';
     Es: 'Tamaño real';
     Zh: '实际大小'),
    (K: 'Dimensione reale: un pixel remoto per pixel, con le barre di scorrimento';
     En: 'Actual size: one remote pixel per pixel, with scroll bars';
     Fr: 'Taille réelle : un pixel distant par pixel, avec les barres de défilement';
     Es: 'Tamaño real: un píxel remoto por píxel, con barras de desplazamiento';
     Zh: '实际大小：远程像素一比一显示，带滚动条'),
    (K: 'Pausa';
     En: 'Pause';
     Fr: 'Pause';
     Es: 'Pausa';
     Zh: '暂停'),
    (K: 'Schermo intero';
     En: 'Full screen';
     Fr: 'Plein écran';
     Es: 'Pantalla completa';
     Zh: '全屏'),
    (K: 'Invia e ricevi file e cartelle. Puoi anche trascinare i file sull''immagine: arrivano sul desktop del ' +
      'computer remoto.';
     En: 'Send and receive files and folders. You can also drag the files onto the image: they arrive on the desktop of ' +
      'the remote computer.';
     Fr: 'Envoyer et recevoir des fichiers et des dossiers. Vous pouvez aussi glisser les fichiers sur l''image : ils ' +
      'arrivent sur le bureau de l''ordinateur distant.';
     Es: 'Enviar y recibir archivos y carpetas. También puede arrastrar los archivos sobre la imagen: llegan al ' +
      'escritorio del equipo remoto.';
     Zh: '发送和接收文件及文件夹。' +
      '也可以将文件拖到画面上：文件会保存到远程计算机的桌面。'),
    (K: 'Invia una combinazione di tasti, per esempio Ctrl+Alt+Canc';
     En: 'Send a key combination, for example Ctrl+Alt+Del';
     Fr: 'Envoyer une combinaison de touches, par exemple Ctrl+Alt+Suppr';
     Es: 'Enviar una combinación de teclas, por ejemplo Ctrl+Alt+Supr';
     Zh: '发送组合键，例如 Ctrl+Alt+Del'),
    (K: 'Aggiorna';
     En: 'Refresh';
     Fr: 'Actualiser';
     Es: 'Actualizar';
     Zh: '刷新'),
    (K: 'Chat';
     En: 'Chat';
     Fr: 'Chat';
     Es: 'Chat';
     Zh: '聊天'),
    (K: 'Chat della sessione';
     En: 'Session chat';
     Fr: 'Chat de la session';
     Es: 'Chat de la sesión';
     Zh: '会话聊天'),
    (K: 'Invia';
     En: 'Send';
     Fr: 'Envoyer';
     Es: 'Enviar';
     Zh: '发送'),
    (K: 'Scrivi un messaggio e premi Invio';
     En: 'Write a message and press Enter';
     Fr: 'Écrivez un message et appuyez sur Entrée';
     Es: 'Escriba un mensaje y pulse Intro';
     Zh: '输入消息后按 Enter'),
    (K: ' (principale)';
     En: ' (main)';
     Fr: ' (principal)';
     Es: ' (principal)';
     Zh: ' （主显示器）'),
    (K: '   identità verificata';
     En: '   identity verified';
     Fr: '   identité vérifiée';
     Es: '   identidad verificada';
     Zh: '   身份已验证'),
    (K: '   identità NON verificata';
     En: '   identity NOT verified';
     Fr: '   identité NON vérifiée';
     Es: '   identidad NO verificada';
     Zh: '   身份未验证'),
    (K: '   %s   RTT %s   %.0f fps   %.0f kbit/s   permessi: %s';
     En: '   %s   RTT %s   %.0f fps   %.0f kbit/s   permissions: %s';
     Fr: '   %s   RTT %s   %.0f fps   %.0f kbit/s   autorisations : %s';
     Es: '   %s   RTT %s   %.0f fps   %.0f kbit/s   permisos: %s';
     Zh: '   %s   RTT %s   %.0f fps   %.0f kbit/s   权限：%s'),
    (K: '   immagine ridotta al %d%% dal server';
     En: '   image reduced to %d%% by the server';
     Fr: '   image réduite à %d%% par le serveur';
     Es: '   imagen reducida al %d%% por el servidor';
     Zh: '   画面已由服务器缩小至 %d%%'),
    (K: '   NON CIFRATA';
     En: '   NOT ENCRYPTED';
     Fr: '   NON CHIFFRÉE';
     Es: '   SIN CIFRAR';
     Zh: '   未加密'),
    (K: 'In attesa che l''utente del computer remoto approvi la richiesta...';
     En: 'Waiting for the user of the remote computer to approve the request...';
     Fr: 'En attente de l''approbation de l''utilisateur de l''ordinateur distant...';
     Es: 'Esperando a que el usuario del equipo remoto apruebe la solicitud...';
     Zh: '正在等待远程计算机的用户批准请求...'),
    (K: 'Connessione persa: riconnessione in corso...';
     En: 'Connection lost: reconnecting...';
     Fr: 'Connexion perdue : reconnexion en cours...';
     Es: 'Conexión perdida: reconectando...';
     Zh: '连接中断：正在重新连接...'),
    (K: 'Connessione in corso...';
     En: 'Connecting...';
     Fr: 'Connexion en cours...';
     Es: 'Conectando...';
     Zh: '正在连接...'),
    (K: 'Per dare assistenza serve l''abilitazione dell''amministratore: usa il pulsante "Richiedi l''abilitazione" ' +
      'nella scheda Inizio.';
     En: 'To give assistance you need the permission of the administrator: use the "Ask for permission" button in the ' +
      'Home tab.';
     Fr: 'Pour aider, il faut l''habilitation de l''administrateur : utilisez le bouton « Demander l''habilitation » ' +
      'dans l''onglet Accueil.';
     Es: 'Para asistir se necesita la habilitación del administrador: use el botón «Solicitar la habilitación» de ' +
      'la pestaña Inicio.';
     Zh: '提供协助需要管理员授权：请使用“主页”选项卡中的“申请提供协助的权限”按钮。' +
      ''),
    (K: 'Per dare assistenza servono il certificato e la chiave di operatore (chiedili all''amministratore di Korg ' +
      'Remote).';
     En: 'To give assistance you need the operator certificate and key (ask the administrator of Korg Remote).';
     Fr: 'Pour aider, il faut le certificat et la clé d''opérateur (demandez-les à l''administrateur de Korg Remote).';
     Es: 'Para asistir se necesitan el certificado y la clave de operador (pídalos al administrador de Korg Remote).';
     Zh: '提供协助需要操作员证书和密钥（请向 Korg Remote 管理员索取）。'),
    (K: 'Connessione al server in corso: la sessione partirà appena possibile';
     En: 'Connecting to the server: the session will start as soon as possible';
     Fr: 'Connexion au serveur en cours : la session démarrera dès que possible';
     Es: 'Conectando con el servidor: la sesión empezará en cuanto sea posible';
     Zh: '正在连接服务器：会话将尽快开始'),
    (K: 'Scrivi la password che il computer da assistere mostra nella scheda "Ricevi assistenza".';
     En: 'Enter the password that the computer to assist shows in the "Get assistance" tab.';
     Fr: 'Saisissez le mot de passe que l''ordinateur à assister affiche dans l''onglet « Recevoir de l''aide ».';
     Es: 'Escriba la contraseña que el equipo que se va a asistir muestra en la pestaña «Recibir asistencia».';
     Zh: '请输入被协助计算机在“接受协助”选项卡中显示的密码。'),
    (K: 'Sessione chiusa: ';
     En: 'Session closed: ';
     Fr: 'Session fermée : ';
     Es: 'Sesión cerrada: ';
     Zh: '会话已关闭： '),
    (K: 'Chiudi scheda';
     En: 'Close tab';
     Fr: 'Fermer l''onglet';
     Es: 'Cerrar pestaña';
     Zh: '关闭选项卡'),
    (K: 'Password di accesso errata';
     En: 'Wrong access password';
     Fr: 'Mot de passe d''accès erroné';
     Es: 'Contraseña de acceso incorrecta';
     Zh: '访问密码错误'),
    (K: 'Connesso al server (';
     En: 'Connected to the server (';
     Fr: 'Connecté au serveur (';
     Es: 'Conectado al servidor (';
     Zh: '已连接到服务器 ('),
    (K: 'Connessione al server in corso...';
     En: 'Connecting to the server...';
     Fr: 'Connexion au serveur en cours...';
     Es: 'Conectando con el servidor...';
     Zh: '正在连接服务器...'),
    (K: 'Salva computer';
     En: 'Save computer';
     Fr: 'Enregistrer l''ordinateur';
     Es: 'Guardar equipo';
     Zh: '保存计算机'),
    (K: 'Nome per ';
     En: 'Name for ';
     Fr: 'Nom pour ';
     Es: 'Nombre para ';
     Zh: '名称： '),
    (K: 'Riprendi';
     En: 'Resume';
     Fr: 'Reprendre';
     Es: 'Reanudar';
     Zh: '继续'),
    (K: '(messaggio non inviato: il computer remoto non è collegato o non ha la chat)';
     En: '(message not sent: the remote computer is not connected or has no chat)';
     Fr: '(message non envoyé : l''ordinateur distant n''est pas connecté ou n''a pas le chat)';
     Es: '(mensaje no enviado: el equipo remoto no está conectado o no tiene chat)';
     Zh: '（消息未发送：远程计算机未连接或不支持聊天）'),
    (K: 'io';
     En: 'me';
     Fr: 'moi';
     Es: 'yo';
     Zh: '我'),
    (K: 'Messaggio da ';
     En: 'Message from ';
     Fr: 'Message de ';
     Es: 'Mensaje de ';
     Zh: '消息来自 '),
    (K: 'Il computer remoto non permette la copia di file in questa sessione.';
     En: 'The remote computer does not allow copying files in this session.';
     Fr: 'L''ordinateur distant n''autorise pas la copie de fichiers dans cette session.';
     Es: 'El equipo remoto no permite copiar archivos en esta sesión.';
     Zh: '远程计算机不允许在此会话中复制文件。'),
    (K: 'Invio di %d elementi sul desktop del computer remoto...';
     En: 'Sending %d items to the desktop of the remote computer...';
     Fr: 'Envoi de %d éléments sur le bureau de l''ordinateur distant...';
     Es: 'Enviando %d elementos al escritorio del equipo remoto...';
     Zh: '正在将 %d 个项目发送到远程计算机的桌面...'),
    (K: 'schermata di sicurezza';
     En: 'security screen';
     Fr: 'écran de sécurité';
     Es: 'pantalla de seguridad';
     Zh: '安全屏幕'),
    (K: 'Gestione attività';
     En: 'Task Manager';
     Fr: 'Gestionnaire des tâches';
     Es: 'Administrador de tareas';
     Zh: '任务管理器'),
    (K: 'menu Start';
     En: 'Start menu';
     Fr: 'menu Démarrer';
     Es: 'menú Inicio';
     Zh: '开始菜单'),
    (K: 'cambia finestra';
     En: 'switch window';
     Fr: 'changer de fenêtre';
     Es: 'cambiar de ventana';
     Zh: '切换窗口'),
    (K: 'chiudi la finestra';
     En: 'close the window';
     Fr: 'fermer la fenêtre';
     Es: 'cerrar la ventana';
     Zh: '关闭窗口'),
    (K: 'esegui un comando';
     En: 'run a command';
     Fr: 'exécuter une commande';
     Es: 'ejecutar un comando';
     Zh: '运行命令'),
    (K: 'mostra il desktop';
     En: 'show the desktop';
     Fr: 'afficher le bureau';
     Es: 'mostrar el escritorio';
     Zh: '显示桌面'),
    (K: 'esplora i file';
     En: 'browse the files';
     Fr: 'parcourir les fichiers';
     Es: 'explorar los archivos';
     Zh: '浏览文件'),
    (K: 'blocca il computer';
     En: 'lock the computer';
     Fr: 'verrouiller l''ordinateur';
     Es: 'bloquear el equipo';
     Zh: '锁定计算机'),
    (K: 'attività aperte';
     En: 'open tasks';
     Fr: 'activités ouvertes';
     Es: 'tareas abiertas';
     Zh: '任务视图'),
    (K: 'copia lo schermo';
     En: 'copy the screen';
     Fr: 'copier l''écran';
     Es: 'copiar la pantalla';
     Zh: '复制屏幕'),
    (K: 'copia la finestra';
     En: 'copy the window';
     Fr: 'copier la fenêtre';
     Es: 'copiar la ventana';
     Zh: '复制窗口'),
    (K: 'Nessuna combinazione abilitata';
     En: 'No combination enabled';
     Fr: 'Aucune combinaison activée';
     Es: 'Ninguna combinación habilitada';
     Zh: '没有启用的组合键'),
    (K: 'Sul computer remoto si aprirà la schermata di sicurezza di Windows: da qui non si vede e non si può usare, ' +
      'quindi serve una persona davanti a quel computer.';
     En: 'The Windows security screen will open on the remote computer: it cannot be seen or used from here, so someone ' +
      'must be at that computer.';
     Fr: 'L''écran de sécurité de Windows s''ouvrira sur l''ordinateur distant : d''ici, on ne peut ni le voir ni ' +
      'l''utiliser, il faut donc quelqu''un devant cet ordinateur.';
     Es: 'En el equipo remoto se abrirá la pantalla de seguridad de Windows: desde aquí no se ve ni se puede usar, ' +
      'así que debe haber una persona delante de ese equipo.';
     Zh: '远程计算机将打开 Windows ' +
      '安全屏幕：从这里既看不到也无法操作，因此需要有人在那台计算机前。'),
    (K: 'Per aprire Gestione attività usa invece Ctrl+Shift+Esc.';
     En: 'To open Task Manager use Ctrl+Shift+Esc instead.';
     Fr: 'Pour ouvrir le Gestionnaire des tâches, utilisez plutôt Ctrl+Maj+Échap.';
     Es: 'Para abrir el Administrador de tareas use Ctrl+Mayús+Esc.';
     Zh: '要打开任务管理器，请改用 Ctrl+Shift+Esc。'),
    (K: 'Inviare comunque?';
     En: 'Send anyway?';
     Fr: 'Envoyer quand même ?';
     Es: '¿Enviar de todos modos?';
     Zh: '仍要发送吗？'),
    (K: 'Il computer remoto verrà bloccato: per sbloccarlo una persona dovrà scrivere la password davanti a quel ' +
      'computer.';
     En: 'The remote computer will be locked: to unlock it someone will have to type the password at that computer.';
     Fr: 'L''ordinateur distant sera verrouillé : pour le déverrouiller, quelqu''un devra saisir le mot de passe ' +
      'devant cet ordinateur.';
     Es: 'El equipo remoto se bloqueará: para desbloquearlo, una persona tendrá que escribir la contraseña delante ' +
      'de ese equipo.';
     Zh: '远程计算机将被锁定：要解锁，必须有人在那台计算机前输入密码。'),
    (K: 'Combinazione non inviata: il controllo della tastiera non è attivo.';
     En: 'Combination not sent: keyboard control is not active.';
     Fr: 'Combinaison non envoyée : le contrôle du clavier n''est pas actif.';
     Es: 'Combinación no enviada: el control del teclado no está activo.';
     Zh: '组合键未发送：键盘控制未启用。'),
    (K: 'inviato';
     En: 'sent';
     Fr: 'envoyée';
     Es: 'enviada';
     Zh: '已发送'),
    (K: 'non permesso in questa sessione';
     En: 'not allowed in this session';
     Fr: 'non autorisée dans cette session';
     Es: 'no permitida en esta sesión';
     Zh: '此会话中不允许'),
    (K: 'disabilitato dall''amministratore';
     En: 'disabled by the administrator';
     Fr: 'désactivée par l''administrateur';
     Es: 'deshabilitada por el administrador';
     Zh: '已被管理员禁用'),
    (K: 'su quel computer manca il servizio di Korg Remote per Ctrl+Alt+Canc (scheda Configurazione, «Attiva ' +
      'Ctrl+Alt+Canc»)';
     En: 'that computer lacks the Korg Remote service for Ctrl+Alt+Del (Configuration tab, "Enable Ctrl+Alt+Del")';
     Fr: 'il manque sur cet ordinateur le service Korg Remote pour Ctrl+Alt+Suppr (onglet Configuration, « Activer ' +
      'Ctrl+Alt+Suppr »)';
     Es: 'en ese equipo falta el servicio de Korg Remote para Ctrl+Alt+Supr (pestaña Configuración, «Activar ' +
      'Ctrl+Alt+Supr»)';
     Zh: '那台计算机缺少用于 Ctrl+Alt+Del 的 Korg Remote 服务（“配置”选项卡中的“启用 ' +
      'Ctrl+Alt+Del”）'),
    (K: 'non riuscito';
     En: 'failed';
     Fr: 'échec';
     Es: 'no realizado';
     Zh: '失败'),
    (K: 'il computer remoto non permette la copia di file';
     En: 'the remote computer does not allow copying files';
     Fr: 'l''ordinateur distant n''autorise pas la copie de fichiers';
     Es: 'el equipo remoto no permite copiar archivos';
     Zh: '远程计算机不允许复制文件'),
    (K: 'file o cartella non trovati';
     En: 'file or folder not found';
     Fr: 'fichier ou dossier introuvable';
     Es: 'archivo o carpeta no encontrados';
     Zh: '找不到文件或文件夹'),
    (K: 'accesso negato';
     En: 'access denied';
     Fr: 'accès refusé';
     Es: 'acceso denegado';
     Zh: '拒绝访问'),
    (K: 'esiste già';
     En: 'already exists';
     Fr: 'existe déjà';
     Es: 'ya existe';
     Zh: '已存在'),
    (K: 'spazio su disco esaurito';
     En: 'disk full';
     Fr: 'espace disque insuffisant';
     Es: 'espacio en disco agotado';
     Zh: '磁盘空间不足'),
    (K: 'errore di lettura o scrittura';
     En: 'read or write error';
     Fr: 'erreur de lecture ou d''écriture';
     Es: 'error de lectura o escritura';
     Zh: '读写错误'),
    (K: 'nome non valido';
     En: 'name not valid';
     Fr: 'nom non valide';
     Es: 'nombre no válido';
     Zh: '名称无效'),
    (K: 'il file arrivato è danneggiato';
     En: 'the file that arrived is damaged';
     Fr: 'le fichier arrivé est endommagé';
     Es: 'el archivo recibido está dañado';
     Zh: '收到的文件已损坏'),
    (K: 'annullato';
     En: 'cancelled';
     Fr: 'annulé';
     Es: 'cancelado';
     Zh: '已取消'),
    (K: 'troppe copie insieme';
     En: 'too many copies at once';
     Fr: 'trop de copies à la fois';
     Es: 'demasiadas copias a la vez';
     Zh: '同时进行的复制过多'),
    (K: 'non è un file normale';
     En: 'not a normal file';
     Fr: 'ce n''est pas un fichier normal';
     Es: 'no es un archivo normal';
     Zh: '不是普通文件'),
    (K: 'il file è cambiato durante la copia';
     En: 'the file changed during the copy';
     Fr: 'le fichier a changé pendant la copie';
     Es: 'el archivo cambió durante la copia';
     Zh: '文件在复制过程中发生了变化'),
    (K: 'in attesa';
     En: 'waiting';
     Fr: 'en attente';
     Es: 'en espera';
     Zh: '等待中'),
    (K: 'lettura delle cartelle...';
     En: 'reading the folders...';
     Fr: 'lecture des dossiers...';
     Es: 'leyendo las carpetas...';
     Zh: '正在读取文件夹...'),
    (K: 'ancora %d min';
     En: '%d min left';
     Fr: 'encore %d min';
     Es: 'quedan %d min';
     Zh: '剩余 %d 分钟'),
    (K: 'ancora %d s';
     En: '%d s left';
     Fr: 'encore %d s';
     Es: 'quedan %d s';
     Zh: '剩余 %d 秒'),
    (K: 'completato';
     En: 'completed';
     Fr: 'terminé';
     Es: 'completado';
     Zh: '已完成'),
    (K: 'completato in parte: %d file non copiati';
     En: 'partly completed: %d files not copied';
     Fr: 'terminé en partie : %d fichiers non copiés';
     Es: 'completado en parte: %d archivos no copiados';
     Zh: '部分完成：%d 个文件未复制'),
    (K: 'saltato: esiste già';
     En: 'skipped: already exists';
     Fr: 'ignoré : existe déjà';
     Es: 'omitido: ya existe';
     Zh: '已跳过：已存在'),
    (K: 'Invio di %s';
     En: 'Sending %s';
     Fr: 'Envoi de %s';
     Es: 'Envío de %s';
     Zh: '发送 %s'),
    (K: 'Ricezione di %s';
     En: 'Receiving %s';
     Fr: 'Réception de %s';
     Es: 'Recepción de %s';
     Zh: '接收 %s'),
    (K: 'Cartella superiore';
     En: 'Parent folder';
     Fr: 'Dossier parent';
     Es: 'Carpeta superior';
     Zh: '上级文件夹'),
    (K: 'Risorse';
     En: 'Places';
     Fr: 'Emplacements';
     Es: 'Ubicaciones';
     Zh: '位置'),
    (K: 'Desktop, documenti, dischi...';
     En: 'Desktop, documents, disks...';
     Fr: 'Bureau, documents, disques...';
     Es: 'Escritorio, documentos, discos...';
     Zh: '桌面、文档、磁盘...'),
    (K: 'Nuova cartella';
     En: 'New folder';
     Fr: 'Nouveau dossier';
     Es: 'Nueva carpeta';
     Zh: '新建文件夹'),
    (K: 'Cartella personale';
     En: 'Home folder';
     Fr: 'Dossier personnel';
     Es: 'Carpeta personal';
     Zh: '个人文件夹'),
    (K: 'Documenti';
     En: 'Documents';
     Fr: 'Documents';
     Es: 'Documentos';
     Zh: '文档'),
    (K: 'Scaricati';
     En: 'Downloads';
     Fr: 'Téléchargements';
     Es: 'Descargas';
     Zh: '下载'),
    (K: '%d elementi';
     En: '%d items';
     Fr: '%d éléments';
     Es: '%d elementos';
     Zh: '%d 个项目'),
    (K: '(cartella troppo grande: elenco incompleto)';
     En: '(folder too large: incomplete list)';
     Fr: '(dossier trop grand : liste incomplète)';
     Es: '(carpeta demasiado grande: lista incompleta)';
     Zh: '（文件夹过大：列表不完整）'),
    (K: 'lettura...';
     En: 'reading...';
     Fr: 'lecture...';
     Es: 'leyendo...';
     Zh: '正在读取...'),
    (K: 'File - %s';
     En: 'Files - %s';
     Fr: 'Fichiers - %s';
     Es: 'Archivos - %s';
     Zh: '文件 - %s'),
    (K: 'Annulla la copia';
     En: 'Cancel the copy';
     Fr: 'Annuler la copie';
     Es: 'Cancelar la copia';
     Zh: '取消复制'),
    (K: 'Apri la cartella';
     En: 'Open the folder';
     Fr: 'Ouvrir le dossier';
     Es: 'Abrir la carpeta';
     Zh: '打开文件夹'),
    (K: 'Togli le copie finite';
     En: 'Clear finished copies';
     Fr: 'Retirer les copies terminées';
     Es: 'Quitar las copias terminadas';
     Zh: '清除已完成的复制'),
    (K: 'Mostra i file nascosti';
     En: 'Show hidden files';
     Fr: 'Afficher les fichiers cachés';
     Es: 'Mostrar los archivos ocultos';
     Zh: '显示隐藏文件'),
    (K: 'Le copie continuano anche se chiudi questa finestra. Puoi trascinare qui i file da inviare.';
     En: 'The copies go on even if you close this window. You can drag here the files to send.';
     Fr: 'Les copies continuent même si vous fermez cette fenêtre. Vous pouvez glisser ici les fichiers à envoyer.';
     Es: 'Las copias continúan aunque cierre esta ventana. Puede arrastrar aquí los archivos que quiera enviar.';
     Zh: '关闭此窗口后复制仍会继续。可以将要发送的文件拖到这里。'),
    (K: 'Questo computer';
     En: 'This computer';
     Fr: 'Cet ordinateur';
     Es: 'Este equipo';
     Zh: '本机'),
    (K: 'Copia i file scelti a sinistra nella cartella del computer remoto';
     En: 'Copies the files selected on the left to the folder of the remote computer';
     Fr: 'Copie les fichiers choisis à gauche dans le dossier de l''ordinateur distant';
     Es: 'Copia los archivos elegidos a la izquierda en la carpeta del equipo remoto';
     Zh: '将左侧选中的文件复制到远程计算机的文件夹'),
    (K: 'Ricevi';
     En: 'Receive';
     Fr: 'Recevoir';
     Es: 'Recibir';
     Zh: '接收'),
    (K: 'Copia i file scelti a destra nella cartella di questo computer';
     En: 'Copies the files selected on the right to the folder of this computer';
     Fr: 'Copie les fichiers choisis à droite dans le dossier de cet ordinateur';
     Es: 'Copia los archivos elegidos a la derecha en la carpeta de este equipo';
     Zh: '将右侧选中的文件复制到本机的文件夹'),
    (K: 'Computer remoto: %s';
     En: 'Remote computer: %s';
     Fr: 'Ordinateur distant : %s';
     Es: 'Equipo remoto: %s';
     Zh: '远程计算机：%s'),
    (K: 'La sessione è finita.';
     En: 'The session is over.';
     Fr: 'La session est terminée.';
     Es: 'La sesión ha terminado.';
     Zh: '会话已结束。'),
    (K: 'Nome:';
     En: 'Name:';
     Fr: 'Nom :';
     Es: 'Nombre:';
     Zh: '名称：'),
    (K: '"%s" esiste già nella cartella di destinazione.';
     En: '"%s" already exists in the destination folder.';
     Fr: '« %s » existe déjà dans le dossier de destination.';
     Es: '«%s» ya existe en la carpeta de destino.';
     Zh: '目标文件夹中已存在“%s”。'),
    (K: '%d elementi esistono già nella cartella di destinazione:';
     En: '%d items already exist in the destination folder:';
     Fr: '%d éléments existent déjà dans le dossier de destination :';
     Es: '%d elementos ya existen en la carpeta de destino:';
     Zh: '目标文件夹中已存在 %d 个项目：'),
    (K: 'Esiste già';
     En: 'Already exists';
     Fr: 'Existe déjà';
     Es: 'Ya existe';
     Zh: '已存在'),
    (K: 'Sostituisci';
     En: 'Replace';
     Fr: 'Remplacer';
     Es: 'Reemplazar';
     Zh: '替换'),
    (K: 'Mantieni entrambi';
     En: 'Keep both';
     Fr: 'Garder les deux';
     Es: 'Conservar ambos';
     Zh: '两者都保留'),
    (K: 'Salta';
     En: 'Skip';
     Fr: 'Ignorer';
     Es: 'Omitir';
     Zh: '跳过'),
    (K: 'Annulla';
     En: 'Cancel';
     Fr: 'Annuler';
     Es: 'Cancelar';
     Zh: '取消'),
    (K: 'Scegli a sinistra i file o le cartelle da inviare.';
     En: 'Select on the left the files or folders to send.';
     Fr: 'Choisissez à gauche les fichiers ou dossiers à envoyer.';
     Es: 'Elija a la izquierda los archivos o carpetas que quiera enviar.';
     Zh: '请在左侧选择要发送的文件或文件夹。'),
    (K: 'Scegli a destra i file o le cartelle da ricevere.';
     En: 'Select on the right the files or folders to receive.';
     Fr: 'Choisissez à droite les fichiers ou dossiers à recevoir.';
     Es: 'Elija a la derecha los archivos o carpetas que quiera recibir.';
     Zh: '请在右侧选择要接收的文件或文件夹。'),
    (K: 'Korg Remote - richiesta di accesso';
     En: 'Korg Remote - access request';
     Fr: 'Korg Remote - demande d''accès';
     Es: 'Korg Remote - solicitud de acceso';
     Zh: 'Korg Remote - 访问请求'),
    (K: 'chiede di collegarsi a questo computer.';
     En: 'asks to connect to this computer.';
     Fr: 'demande à se connecter à cet ordinateur.';
     Es: 'solicita conectarse a este equipo.';
     Zh: '请求连接到本机。'),
    (K: 'Identità verificata dalla credenziale aziendale.';
     En: 'Identity verified by the company credential.';
     Fr: 'Identité vérifiée par le certificat de l''entreprise.';
     Es: 'Identidad verificada por la credencial de la empresa.';
     Zh: '身份已通过企业凭据验证。'),
    (K: 'ATTENZIONE: identità NON verificata (modalità di sviluppo).';
     En: 'WARNING: identity NOT verified (development mode).';
     Fr: 'ATTENTION : identité NON vérifiée (mode de développement).';
     Es: 'ATENCIÓN: identidad NO verificada (modo de desarrollo).';
     Zh: '警告：身份未验证（开发模式）。'),
    (K: 'Ruolo: ';
     En: 'Role: ';
     Fr: 'Rôle : ';
     Es: 'Rol: ';
     Zh: '角色： '),
    (K: '   -   permessi da concedere:';
     En: '   -   permissions to grant:';
     Fr: '   -   autorisations à accorder :';
     Es: '   -   permisos que conceder:';
     Zh: '   -   要授予的权限：'),
    (K: 'Vedere lo schermo';
     En: 'See the screen';
     Fr: 'Voir l''écran';
     Es: 'Ver la pantalla';
     Zh: '查看屏幕'),
    (K: 'Usare il mouse';
     En: 'Use the mouse';
     Fr: 'Utiliser la souris';
     Es: 'Usar el ratón';
     Zh: '使用鼠标'),
    (K: 'Usare la tastiera';
     En: 'Use the keyboard';
     Fr: 'Utiliser le clavier';
     Es: 'Usar el teclado';
     Zh: '使用键盘'),
    (K: 'Inviare e ricevere file';
     En: 'Send and receive files';
     Fr: 'Envoyer et recevoir des fichiers';
     Es: 'Enviar y recibir archivos';
     Zh: '发送和接收文件'),
    (K: 'Consenti';
     En: 'Allow';
     Fr: 'Autoriser';
     Es: 'Permitir';
     Zh: '允许'),
    (K: 'Rifiuta';
     En: 'Refuse';
     Fr: 'Refuser';
     Es: 'Rechazar';
     Zh: '拒绝'),
    (K: 'La richiesta scade tra %d secondi.';
     En: 'The request expires in %d seconds.';
     Fr: 'La demande expire dans %d secondes.';
     Es: 'La solicitud caduca en %d segundos.';
     Zh: '请求将在 %d 秒后过期。'),
    (K: 'Ricezione dell''assistenza non attiva in questo processo (Korg Remote è già in esecuzione su questo ' +
      'computer)';
     En: 'This window cannot receive assistance (Korg Remote is already running on this computer)';
     Fr: 'Cette fenêtre ne peut pas recevoir d''aide (Korg Remote est déjà en cours d''exécution sur cet ordinateur)';
     Es: 'Esta ventana no puede recibir asistencia (Korg Remote ya se está ejecutando en este equipo)';
     Zh: '此窗口无法接受协助（Korg Remote 已在本机运行）'),
    (K: 'ID di questo computer (comunicalo a chi ti assiste):';
     En: 'ID of this computer (tell it to who assists you):';
     Fr: 'ID de cet ordinateur (à donner à qui vous aide) :';
     Es: 'ID de este equipo (dígaselo a quien le asiste):';
     Zh: '本机 ID（请告诉协助您的人）：'),
    (K: 'Copia ID';
     En: 'Copy ID';
     Fr: 'Copier l''ID';
     Es: 'Copiar ID';
     Zh: '复制 ID'),
    (K: 'Password:';
     En: 'Password:';
     Fr: 'Mot de passe :';
     Es: 'Contraseña:';
     Zh: '密码：'),
    (K: 'Nuova password';
     En: 'New password';
     Fr: 'Nouveau mot de passe';
     Es: 'Nueva contraseña';
     Zh: '新密码'),
    (K: 'Sessioni';
     En: 'Sessions';
     Fr: 'Sessions';
     Es: 'Sesiones';
     Zh: '会话'),
    (K: 'Configurazione';
     En: 'Configuration';
     Fr: 'Configuration';
     Es: 'Configuración';
     Zh: '配置'),
    (K: 'Registro';
     En: 'Log';
     Fr: 'Journal';
     Es: 'Registro';
     Zh: '日志'),
    (K: 'Sospendi controllo';
     En: 'Suspend control';
     Fr: 'Suspendre le contrôle';
     Es: 'Suspender el control';
     Zh: '暂停控制'),
    (K: 'Interrompi sessione';
     En: 'Interrupt session';
     Fr: 'Interrompre la session';
     Es: 'Interrumpir sesión';
     Zh: '中断会话'),
    (K: 'Interrompi tutte';
     En: 'Interrupt all';
     Fr: 'Tout interrompre';
     Es: 'Interrumpir todas';
     Zh: '全部中断'),
    (K: 'Identità';
     En: 'Identity';
     Fr: 'Identité';
     Es: 'Identidad';
     Zh: '身份'),
    (K: 'Modalità';
     En: 'Mode';
     Fr: 'Mode';
     Es: 'Modo';
     Zh: '模式'),
    (K: 'Stato';
     En: 'State';
     Fr: 'État';
     Es: 'Estado';
     Zh: '状态'),
    (K: 'Permessi';
     En: 'Permissions';
     Fr: 'Autorisations';
     Es: 'Permisos';
     Zh: '权限'),
    (K: 'Rete';
     En: 'Network';
     Fr: 'Réseau';
     Es: 'Red';
     Zh: '网络'),
    (K: 'Scrivi un messaggio agli operatori collegati e premi Invio';
     En: 'Write a message to the connected operators and press Enter';
     Fr: 'Écrivez un message aux opérateurs connectés et appuyez sur Entrée';
     Es: 'Escriba un mensaje a los operadores conectados y pulse Intro';
     Zh: '给已连接的操作员输入消息后按 Enter'),
    (K: 'Cambia server aziendale...';
     En: 'Change company server...';
     Fr: 'Changer de serveur...';
     Es: 'Cambiar de servidor...';
     Zh: '更换企业服务器...'),
    (K: 'Server rendezvous:';
     En: 'Rendezvous server:';
     Fr: 'Serveur rendezvous :';
     Es: 'Servidor rendezvous:';
     Zh: 'Rendezvous 服务器：'),
    (K: 'Nome di questo computer:';
     En: 'Name of this computer:';
     Fr: 'Nom de cet ordinateur :';
     Es: 'Nombre de este equipo:';
     Zh: '本机名称：'),
    (K: 'Accetta richieste di assistenza (con approvazione dell''utente)';
     En: 'Accept assistance requests (with the approval of the user)';
     Fr: 'Accepter les demandes d''assistance (avec l''approbation de l''utilisateur)';
     Es: 'Aceptar solicitudes de asistencia (con la aprobación del usuario)';
     Zh: '接受协助请求（需用户批准）'),
    (K: 'Accesso non presidiato (senza approvazione, solo operatori autorizzati)';
     En: 'Unattended access (without approval, only authorized operators)';
     Fr: 'Accès sans surveillance (sans approbation, opérateurs autorisés seulement)';
     Es: 'Acceso desatendido (sin aprobación, solo operadores autorizados)';
     Zh: '无人值守访问（无需批准，仅限授权操作员）'),
    (K: 'Permetti agli operatori di inviare e ricevere file';
     En: 'Let the operators send and receive files';
     Fr: 'Permettre aux opérateurs d''envoyer et de recevoir des fichiers';
     Es: 'Permitir a los operadores enviar y recibir archivos';
     Zh: '允许操作员发送和接收文件'),
    (K: 'Modalità di sviluppo NON sicura (solo laboratorio)';
     En: 'Development mode, NOT secure (laboratory only)';
     Fr: 'Mode de développement NON sécurisé (laboratoire seulement)';
     Es: 'Modo de desarrollo NO seguro (solo laboratorio)';
     Zh: '开发模式，不安全（仅供实验室使用）'),
    (K: 'Avvia Korg Remote all''accesso dell''utente';
     En: 'Start Korg Remote when the user logs in';
     Fr: 'Démarrer Korg Remote à l''ouverture de session';
     Es: 'Iniciar Korg Remote al iniciar sesión el usuario';
     Zh: '用户登录时启动 Korg Remote'),
    (K: 'Registro diagnostico dettagliato';
     En: 'Detailed diagnostic log';
     Fr: 'Journal de diagnostic détaillé';
     Es: 'Registro de diagnóstico detallado';
     Zh: '详细诊断日志'),
    (K: 'Attiva Ctrl+Alt+Canc...';
     En: 'Enable Ctrl+Alt+Del...';
     Fr: 'Activer Ctrl+Alt+Suppr...';
     Es: 'Activar Ctrl+Alt+Supr...';
     Zh: '启用 Ctrl+Alt+Del...'),
    (K: 'Password personale:';
     En: 'Personal password:';
     Fr: 'Mot de passe personnel :';
     Es: 'Contraseña personal:';
     Zh: '个人密码：'),
    (K: 'ripeti:';
     En: 'repeat:';
     Fr: 'répéter :';
     Es: 'repetir:';
     Zh: '重复：'),
    (K: 'Imposta';
     En: 'Set';
     Fr: 'Définir';
     Es: 'Establecer';
     Zh: '设置'),
    (K: 'Usa password casuale';
     En: 'Use random password';
     Fr: 'Mot de passe aléatoire';
     Es: 'Usar contraseña aleatoria';
     Zh: '使用随机密码'),
    (K: 'FPS massimi:';
     En: 'Maximum FPS:';
     Fr: 'FPS maximum :';
     Es: 'FPS máximos:';
     Zh: '最大 FPS：'),
    (K: 'Timeout approvazione (s):';
     En: 'Approval timeout (s):';
     Fr: 'Délai d''approbation (s) :';
     Es: 'Tiempo de aprobación (s):';
     Zh: '批准超时（秒）：'),
    (K: 'Finestra di riconnessione (s):';
     En: 'Reconnection window (s):';
     Fr: 'Délai de reconnexion (s) :';
     Es: 'Plazo de reconexión (s):';
     Zh: '重连时限（秒）：'),
    (K: 'Cartella registro di audit:';
     En: 'Audit log folder:';
     Fr: 'Dossier du journal d''audit :';
     Es: 'Carpeta del registro de auditoría:';
     Zh: '审计日志文件夹：'),
    (K: 'Chiave pubblica della CA:';
     En: 'Public key of the CA:';
     Fr: 'Clé publique de la CA :';
     Es: 'Clave pública de la CA:';
     Zh: 'CA 公钥：'),
    (K: 'Certificato del computer:';
     En: 'Certificate of the computer:';
     Fr: 'Certificat de l''ordinateur :';
     Es: 'Certificado del equipo:';
     Zh: '计算机证书：'),
    (K: 'Lista di revoca:';
     En: 'Revocation list:';
     Fr: 'Liste de révocation :';
     Es: 'Lista de revocación:';
     Zh: '吊销列表：'),
    (K: 'Salva e riavvia il servizio';
     En: 'Save and restart the service';
     Fr: 'Enregistrer et redémarrer le service';
     Es: 'Guardar y reiniciar el servicio';
     Zh: '保存并重启服务'),
    (K: 'File: ';
     En: 'File: ';
     Fr: 'Fichier : ';
     Es: 'Archivo: ';
     Zh: '文件： '),
    (K: 'Mostra registro di audit';
     En: 'Show the audit log';
     Fr: 'Afficher le journal d''audit';
     Es: 'Mostrar registro de auditoría';
     Zh: '显示审计日志'),
    (K: 'Esporta audit (CSV)...';
     En: 'Export audit (CSV)...';
     Fr: 'Exporter l''audit (CSV)...';
     Es: 'Exportar auditoría (CSV)...';
     Zh: '导出审计 (CSV)...'),
    (K: 'Server aziendale: %s (%s:%d)';
     En: 'Company server: %s (%s:%d)';
     Fr: 'Serveur de l''entreprise : %s (%s:%d)';
     Es: 'Servidor de la empresa: %s (%s:%d)';
     Zh: '企业服务器：%s (%s:%d)'),
    (K: 'Server aziendale: non configurato automaticamente';
     En: 'Company server: not configured automatically';
     Fr: 'Serveur de l''entreprise : non configuré automatiquement';
     Es: 'Servidor de la empresa: no configurado automáticamente';
     Zh: '企业服务器：未自动配置'),
    (K: 'Configurazione non valida: ';
     En: 'Configuration not valid: ';
     Fr: 'Configuration non valide : ';
     Es: 'Configuración no válida: ';
     Zh: '配置无效： '),
    (K: 'impossibile modificare l''avvio automatico';
     En: 'the automatic start could not be changed';
     Fr: 'impossible de modifier le démarrage automatique';
     Es: 'no se puede modificar el inicio automático';
     Zh: '无法更改自动启动设置'),
    (K: 'nessun server configurato';
     En: 'no server configured';
     Fr: 'aucun serveur configuré';
     Es: 'ningún servidor configurado';
     Zh: '未配置服务器'),
    (K: 'Nessun server configurato: usa "Cambia server aziendale" nella scheda Configurazione';
     En: 'No server configured: use "Change company server" in the Configuration tab';
     Fr: 'Aucun serveur configuré : utilisez « Changer de serveur » dans l''onglet Configuration';
     Es: 'Ningún servidor configurado: use «Cambiar de servidor» en la pestaña Configuración';
     Zh: '未配置服务器：请使用“配置”选项卡中的“更换企业服务器”'),
    (K: 'sicurezza: ';
     En: 'security: ';
     Fr: 'sécurité : ';
     Es: 'seguridad: ';
     Zh: '安全： '),
    (K: 'avvio non riuscito: ';
     En: 'start failed: ';
     Fr: 'échec du démarrage : ';
     Es: 'inicio fallido: ';
     Zh: '启动失败： '),
    (K: 'Sessioni cifrate - ';
     En: 'Encrypted sessions - ';
     Fr: 'Sessions chiffrées - ';
     Es: 'Sesiones cifradas - ';
     Zh: '会话已加密 - '),
    (K: 'Sessioni sicure NON disponibili: ';
     En: 'Secure sessions NOT available: ';
     Fr: 'Sessions sécurisées NON disponibles : ';
     Es: 'Sesiones seguras NO disponibles: ';
     Zh: '安全会话不可用： '),
    (K: 'ID del dispositivo: ';
     En: 'Device ID: ';
     Fr: 'ID de l''appareil : ';
     Es: 'ID del dispositivo: ';
     Zh: '设备 ID： '),
    (K: '   chiave pubblica: ';
     En: '   public key: ';
     Fr: '   clé publique : ';
     Es: '   clave pública: ';
     Zh: '   公钥： '),
    (K: 'certificato del computer ricevuto dal server aziendale';
     En: 'computer certificate received from the company server';
     Fr: 'certificat de l''ordinateur reçu du serveur de l''entreprise';
     Es: 'certificado del equipo recibido del servidor de la empresa';
     Zh: '已从企业服务器收到计算机证书'),
    (K: 'Korg Remote è configurato e pronto';
     En: 'Korg Remote is configured and ready';
     Fr: 'Korg Remote est configuré et prêt';
     Es: 'Korg Remote está configurado y listo';
     Zh: 'Korg Remote 已配置完毕，可以使用'),
    (K: 'Certificato del computer richiesto: in attesa dell''approvazione dell''amministratore';
     En: 'Computer certificate requested: waiting for the approval of the administrator';
     Fr: 'Certificat de l''ordinateur demandé : en attente de l''approbation de l''administrateur';
     Es: 'Certificado del equipo solicitado: en espera de la aprobación del administrador';
     Zh: '已申请计算机证书：等待管理员批准'),
    (K: 'Certificato del computer non rilasciato dal server: ';
     En: 'Computer certificate not issued by the server: ';
     Fr: 'Certificat de l''ordinateur non délivré par le serveur : ';
     Es: 'Certificado del equipo no emitido por el servidor: ';
     Zh: '服务器未签发计算机证书： '),
    (K: 'Richiesta del certificato non riuscita: ';
     En: 'Certificate request failed: ';
     Fr: 'Échec de la demande de certificat : ';
     Es: 'La solicitud del certificado ha fallado: ';
     Zh: '证书申请失败： '),
    (K: 'Le richieste di assistenza sono disattivate su questo computer';
     En: 'Assistance requests are disabled on this computer';
     Fr: 'Les demandes d''assistance sont désactivées sur cet ordinateur';
     Es: 'Las solicitudes de asistencia están desactivadas en este equipo';
     Zh: '本机已禁用协助请求'),
    (K: 'Impostata nella scheda Configurazione';
     En: 'Set in the Configuration tab';
     Fr: 'Défini dans l''onglet Configuration';
     Es: 'Establecida en la pestaña Configuración';
     Zh: '在“配置”选项卡中设置'),
    (K: 'Password (comunicala insieme all''ID):';
     En: 'Password (tell it together with the ID):';
     Fr: 'Mot de passe (à donner avec l''ID) :';
     Es: 'Contraseña (dígala junto con el ID):';
     Zh: '密码（请与 ID 一起告知）：'),
    (K: 'Generata a caso a ogni avvio; "Nuova password" la cambia subito';
     En: 'Random at each start; "New password" changes it at once';
     Fr: 'Aléatoire à chaque démarrage ; « Nouveau mot de passe » le change aussitôt';
     Es: 'Aleatoria en cada inicio; «Nueva contraseña» la cambia al momento';
     Zh: '每次启动时随机生成；“新密码”可立即更换'),
    (K: 'Accesso con approvazione: è impostata una password personale (al posto di quella casuale)';
     En: 'Access with approval: a personal password is set (instead of the random one)';
     Fr: 'Accès avec approbation : un mot de passe personnel est défini (à la place de l''aléatoire)';
     Es: 'Acceso con aprobación: hay una contraseña personal (en lugar de la aleatoria)';
     Zh: '需批准的访问：已设置个人密码（代替随机密码）'),
    (K: 'Accesso con approvazione: password casuale mostrata in alto (oppure imposta una password personale)';
     En: 'Access with approval: random password shown above (or set a personal password)';
     Fr: 'Accès avec approbation : mot de passe aléatoire affiché en haut (ou définissez un mot de passe personnel)';
     Es: 'Acceso con aprobación: contraseña aleatoria mostrada arriba (o establezca una contraseña personal)';
     Zh: '需批准的访问：使用上方显示的随机密码（也可设置个人密码）'),
    (K: 'nuova password casuale generata';
     En: 'new random password generated';
     Fr: 'nouveau mot de passe aléatoire généré';
     Es: 'nueva contraseña aleatoria generada';
     Zh: '已生成新的随机密码'),
    (K: 'La password personale deve avere almeno %d caratteri.';
     En: 'The personal password must have at least %d characters.';
     Fr: 'Le mot de passe personnel doit avoir au moins %d caractères.';
     Es: 'La contraseña personal debe tener al menos %d caracteres.';
     Zh: '个人密码至少需要 %d 个字符。'),
    (K: 'Le due password non coincidono.';
     En: 'The two passwords are different.';
     Fr: 'Les deux mots de passe sont différents.';
     Es: 'Las dos contraseñas no coinciden.';
     Zh: '两次输入的密码不一致。'),
    (K: 'Impossibile salvare la password: ';
     En: 'The password could not be saved: ';
     Fr: 'Impossible d''enregistrer le mot de passe : ';
     Es: 'No se puede guardar la contraseña: ';
     Zh: '无法保存密码： '),
    (K: 'password personale impostata';
     En: 'personal password set';
     Fr: 'mot de passe personnel défini';
     Es: 'contraseña personal establecida';
     Zh: '已设置个人密码'),
    (K: 'Password personale impostata: vale da subito per le nuove richieste di assistenza.';
     En: 'Personal password set: it applies at once to the new assistance requests.';
     Fr: 'Mot de passe personnel défini : il s''applique dès maintenant aux nouvelles demandes d''assistance.';
     Es: 'Contraseña personal establecida: vale desde ahora para las nuevas solicitudes de asistencia.';
     Zh: '个人密码已设置：立即对新的协助请求生效。'),
    (K: 'Rimuovere la password personale e usare quella casuale?';
     En: 'Remove the personal password and use the random one?';
     Fr: 'Supprimer le mot de passe personnel et utiliser l''aléatoire ?';
     Es: '¿Quitar la contraseña personal y usar la aleatoria?';
     Zh: '删除个人密码并使用随机密码吗？'),
    (K: 'password personale rimossa: password casuale';
     En: 'personal password removed: random password';
     Fr: 'mot de passe personnel supprimé : mot de passe aléatoire';
     Es: 'contraseña personal quitada: contraseña aleatoria';
     Zh: '已删除个人密码：使用随机密码'),
    (K: 'Servizio non avviato';
     En: 'Service not started';
     Fr: 'Service non démarré';
     Es: 'Servicio no iniciado';
     Zh: '服务未启动'),
    (K: 'Pronto - server ';
     En: 'Ready - server ';
     Fr: 'Prêt - serveur ';
     Es: 'Listo - servidor ';
     Zh: '就绪 - 服务器 '),
    (K: 'Connessione al server ';
     En: 'Connection to the server ';
     Fr: 'Connexion au serveur ';
     Es: 'Conexión con el servidor ';
     Zh: '连接服务器 '),
    (K: ' in corso';
     En: ' in progress';
     Fr: ' en cours';
     Es: ' en curso';
     Zh: ' 正在进行'),
    (K: 'verificata';
     En: 'verified';
     Fr: 'vérifiée';
     Es: 'verificada';
     Zh: '已验证'),
    (K: 'NON verificata';
     En: 'NOT verified';
     Fr: 'NON vérifiée';
     Es: 'NO verificada';
     Zh: '未验证'),
    (K: ' - controllo';
     En: ' - control';
     Fr: ' - contrôle';
     Es: ' - control';
     Zh: ' - 控制中'),
    (K: ' è collegato a questo computer';
     En: ' is connected to this computer';
     Fr: ' est connecté à cet ordinateur';
     Es: ' está conectado a este equipo';
     Zh: ' 已连接到本机'),
    (K: 'sessione con %s chiusa: %s';
     En: 'session with %s closed: %s';
     Fr: 'session avec %s fermée : %s';
     Es: 'sesión con %s cerrada: %s';
     Zh: '与 %s 的会话已关闭：%s'),
    (K: 'Riprendi controllo';
     En: 'Resume control';
     Fr: 'Reprendre le contrôle';
     Es: 'Reanudar el control';
     Zh: '恢复控制'),
    (K: 'Il riavvio chiude le sessioni aperte. Continuare?';
     En: 'The restart closes the open sessions. Continue?';
     Fr: 'Le redémarrage ferme les sessions ouvertes. Continuer ?';
     Es: 'El reinicio cierra las sesiones abiertas. ¿Continuar?';
     Zh: '重启会关闭已打开的会话。继续吗？'),
    (K: 'configurazione salvata, servizio riavviato';
     En: 'configuration saved, service restarted';
     Fr: 'configuration enregistrée, service redémarré';
     Es: 'configuración guardada, servicio reiniciado';
     Zh: '配置已保存，服务已重启'),
    (K: '%d eventi esportati in %s';
     En: '%d events exported to %s';
     Fr: '%d événements exportés dans %s';
     Es: '%d eventos exportados a %s';
     Zh: '已将 %d 个事件导出到 %s'),
    (K: 'L''operatore sta copiando da questo computer: %s';
     En: 'The operator is copying from this computer: %s';
     Fr: 'L''opérateur copie depuis cet ordinateur : %s';
     Es: 'El operador está copiando desde este equipo: %s';
     Zh: '操作员正在从本机复制：%s'),
    (K: 'L''operatore sta inviando a questo computer: %s';
     En: 'The operator is sending to this computer: %s';
     Fr: 'L''opérateur envoie vers cet ordinateur : %s';
     Es: 'El operador está enviando a este equipo: %s';
     Zh: '操作员正在向本机发送：%s'),
    (K: 'File in questa sessione: %d ricevuti, %d inviati all''operatore';
     En: 'Files in this session: %d received, %d sent to the operator';
     Fr: 'Fichiers dans cette session : %d reçus, %d envoyés à l''opérateur';
     Es: 'Archivos en esta sesión: %d recibidos, %d enviados al operador';
     Zh: '此会话中的文件：已接收 %d 个，已发送给操作员 %d 个'),
    (K: 'Ctrl+Alt+Canc a distanza: attivo';
     En: 'Remote Ctrl+Alt+Del: enabled';
     Fr: 'Ctrl+Alt+Suppr à distance : activé';
     Es: 'Ctrl+Alt+Supr a distancia: activado';
     Zh: '远程 Ctrl+Alt+Del：已启用'),
    (K: 'Ctrl+Alt+Canc a distanza: non attivo (serve un amministratore di Windows)';
     En: 'Remote Ctrl+Alt+Del: not enabled (a Windows administrator is needed)';
     Fr: 'Ctrl+Alt+Suppr à distance : non activé (il faut un administrateur de Windows)';
     Es: 'Ctrl+Alt+Supr a distancia: no activado (se necesita un administrador de Windows)';
     Zh: '远程 Ctrl+Alt+Del：未启用（需要 Windows 管理员）'),
    (K: 'Manca il file %s.';
     En: 'The file %s is missing.';
     Fr: 'Le fichier %s est absent.';
     Es: 'Falta el archivo %s.';
     Zh: '缺少文件 %s。'),
    (K: 'Attivazione non riuscita o annullata.';
     En: 'Not enabled: it failed or was cancelled.';
     Fr: 'Activation échouée ou annulée.';
     Es: 'Activación fallida o cancelada.';
     Zh: '启用失败或已取消。'),
    (K: '(messaggio non inviato: nessun operatore è collegato a questo computer)';
     En: '(message not sent: no operator is connected to this computer)';
     Fr: '(message non envoyé : aucun opérateur n''est connecté à cet ordinateur)';
     Es: '(mensaje no enviado: ningún operador está conectado a este equipo)';
     Zh: '（消息未发送：没有操作员连接到本机）'),
    (K: 'Ricevi assistenza';
     En: 'Get assistance';
     Fr: 'Recevoir de l''aide';
     Es: 'Recibir asistencia';
     Zh: '接受协助'),
    (K: 'Dai assistenza';
     En: 'Give assistance';
     Fr: 'Aider';
     Es: 'Dar asistencia';
     Zh: '提供协助'),
    (K: 'Informazioni';
     En: 'About';
     Fr: 'Informations';
     Es: 'Información';
     Zh: '关于'),
    (K: 'protocollo';
     En: 'protocol';
     Fr: 'protocole';
     Es: 'protocolo';
     Zh: '协议'),
    (K: 'Lo stesso programma serve per ricevere assistenza (scheda "Ricevi assistenza": comunica l''ID a chi ti aiuta; ' +
      'puoi sospendere o interrompere una sessione in qualsiasi momento) e per darla (scheda "Dai assistenza", se ' +
      'l''amministratore ti ha abilitato).';
     En: 'The same program is used to get assistance ("Get assistance" tab: tell your ID to who helps you; you can ' +
      'suspend or interrupt a session at any time) and to give it ("Give assistance" tab, if the administrator has ' +
      'enabled you).';
     Fr: 'Le même programme sert à recevoir de l''aide (onglet « Recevoir de l''aide » : donnez l''ID à qui vous ' +
      'aide ; vous pouvez suspendre ou interrompre une session à tout moment) et à en donner (onglet « Aider », ' +
      'si l''administrateur vous a habilité).';
     Es: 'El mismo programa sirve para recibir asistencia (pestaña «Recibir asistencia»: diga el ID a quien le ' +
      'ayuda; puede suspender o interrumpir una sesión en cualquier momento) y para darla (pestaña «Dar ' +
      'asistencia», si el administrador le ha habilitado).';
     Zh: '同一个程序既可用于接受协助（“接受协助”选项卡：将 ID ' +
      '告诉帮助您的人；您可以随时暂停或中断会话），也可用于提供协助（“提供协助”选项卡，需要管理员授权）。' +
      ''),
    (K: 'Cartella dei dati:     ';
     En: 'Data folder:     ';
     Fr: 'Dossier des données :     ';
     Es: 'Carpeta de datos:     ';
     Zh: '数据文件夹：     '),
    (K: 'Configurazione host:   ';
     En: 'Host configuration:   ';
     Fr: 'Configuration de l''hôte :   ';
     Es: 'Configuración del host:   ';
     Zh: '主机配置：   '),
    (K: 'Configurazione client: ';
     En: 'Client configuration: ';
     Fr: 'Configuration du client : ';
     Es: 'Configuración del cliente: ';
     Zh: '客户端配置： '),
    (K: 'Impostazioni locali:   ';
     En: 'Local settings:   ';
     Fr: 'Réglages locaux :   ';
     Es: 'Ajustes locales:   ';
     Zh: '本地设置：   '),
    (K: 'Impostazioni locali:   nessun config.ini accanto al programma (';
     En: 'Local settings:   no config.ini next to the program (';
     Fr: 'Réglages locaux :   aucun config.ini à côté du programme (';
     Es: 'Ajustes locales:   ningún config.ini junto al programa (';
     Zh: '本地设置：   程序旁没有 config.ini ('),
    (K: 'Korg Remote è già in esecuzione su questo computer: questa finestra serve solo a dare assistenza.';
     En: 'Korg Remote is already running on this computer: this window is only for giving assistance.';
     Fr: 'Korg Remote est déjà en cours d''exécution sur cet ordinateur : cette fenêtre sert seulement à aider.';
     Es: 'Korg Remote ya se está ejecutando en este equipo: esta ventana solo sirve para dar asistencia.';
     Zh: 'Korg Remote 已在本机运行：此窗口仅用于提供协助。'),
    (K: 'Mostra';
     En: 'Show';
     Fr: 'Afficher';
     Es: 'Mostrar';
     Zh: '显示'),
    (K: 'Interrompi le sessioni ricevute';
     En: 'Interrupt the sessions received';
     Fr: 'Interrompre les sessions reçues';
     Es: 'Interrumpir las sesiones recibidas';
     Zh: '中断收到的会话'),
    (K: 'Configura server aziendale...';
     En: 'Configure company server...';
     Fr: 'Configurer le serveur de l''entreprise...';
     Es: 'Configurar servidor de la empresa...';
     Zh: '配置企业服务器...'),
    (K: 'Esci';
     En: 'Quit';
     Fr: 'Quitter';
     Es: 'Salir';
     Zh: '退出'),
    (K: 'Configurato per il server ';
     En: 'Configured for the server ';
     Fr: 'Configuré pour le serveur ';
     Es: 'Configurado para el servidor ';
     Zh: '已配置服务器 '),
    (K: 'Cambiare server chiude le sessioni aperte. Continuare?';
     En: 'Changing server closes the open sessions. Continue?';
     Fr: 'Changer de serveur ferme les sessions ouvertes. Continuer ?';
     Es: 'Cambiar de servidor cierra las sesiones abiertas. ¿Continuar?';
     Zh: '更换服务器会关闭已打开的会话。继续吗？'),
    (K: 'Il riavvio chiude le sessioni aperte.';
     En: 'The restart closes the open sessions.';
     Fr: 'Le redémarrage ferme les sessions ouvertes.';
     Es: 'El reinicio cierra las sesiones abiertas.';
     Zh: '重启会关闭已打开的会话。'),
    (K: 'Korg Remote - abilitazione a dare assistenza';
     En: 'Korg Remote - permission to give assistance';
     Fr: 'Korg Remote - habilitation à aider';
     Es: 'Korg Remote - habilitación para asistir';
     Zh: 'Korg Remote - 提供协助的权限'),
    (K: 'La richiesta viene inviata al server aziendale e approvata dall''amministratore. La password protegge la tua ' +
      'chiave su questo computer e ti verrà chiesta quando darai assistenza: non viene inviata al server.';
     En: 'The request is sent to the company server and approved by the administrator. The password protects your key ' +
      'on this computer and you will be asked for it when you give assistance: it is not sent to the server.';
     Fr: 'La demande est envoyée au serveur de l''entreprise et approuvée par l''administrateur. Le mot de passe ' +
      'protège votre clé sur cet ordinateur et vous sera demandé lorsque vous aiderez : il n''est pas envoyé au ' +
      'serveur.';
     Es: 'La solicitud se envía al servidor de la empresa y la aprueba el administrador. La contraseña protege su ' +
      'clave en este equipo y se le pedirá cuando dé asistencia: no se envía al servidor.';
     Zh: '申请将发送到企业服务器并由管理员批准。' +
      '密码用于保护本机上的密钥，提供协助时需要输入：密码不会发送到服务器。'),
    (K: 'Nome e cognome:';
     En: 'Name and surname:';
     Fr: 'Nom et prénom :';
     Es: 'Nombre y apellidos:';
     Zh: '姓名：'),
    (K: 'Identificativo (login):';
     En: 'Identifier (login):';
     Fr: 'Identifiant (login) :';
     Es: 'Identificador (login):';
     Zh: '标识（登录名）：'),
    (K: 'Password della tua chiave:';
     En: 'Password of your key:';
     Fr: 'Mot de passe de votre clé :';
     Es: 'Contraseña de su clave:';
     Zh: '您的密钥密码：'),
    (K: 'Nuova password (min. ';
     En: 'New password (min. ';
     Fr: 'Nouveau mot de passe (min. ';
     Es: 'Nueva contraseña (mín. ';
     Zh: '新密码 (至少 '),
    (K: 'Ripeti la password:';
     En: 'Repeat the password:';
     Fr: 'Répétez le mot de passe :';
     Es: 'Repita la contraseña:';
     Zh: '重复密码：'),
    (K: 'Invia la richiesta';
     En: 'Send the request';
     Fr: 'Envoyer la demande';
     Es: 'Enviar la solicitud';
     Zh: '发送申请'),
    (K: 'Inserisci il nome.';
     En: 'Enter the name.';
     Fr: 'Saisissez le nom.';
     Es: 'Escriba el nombre.';
     Zh: '请输入姓名。'),
    (K: 'Inserisci l''identificativo (lettere, numeri, punto).';
     En: 'Enter the identifier (letters, digits, dot).';
     Fr: 'Saisissez l''identifiant (lettres, chiffres, point).';
     Es: 'Escriba el identificador (letras, números, punto).';
     Zh: '请输入标识（字母、数字、点）。'),
    (K: 'La password deve avere almeno %d caratteri.';
     En: 'The password must have at least %d characters.';
     Fr: 'Le mot de passe doit avoir au moins %d caractères.';
     Es: 'La contraseña debe tener al menos %d caracteres.';
     Zh: '密码至少需要 %d 个字符。'),
    (K: 'Inserisci la password.';
     En: 'Enter the password.';
     Fr: 'Saisissez le mot de passe.';
     Es: 'Escriba la contraseña.';
     Zh: '请输入密码。'),
    (K: 'Korg Remote - configurazione';
     En: 'Korg Remote - configuration';
     Fr: 'Korg Remote - configuration';
     Es: 'Korg Remote - configuración';
     Zh: 'Korg Remote - 配置'),
    (K: 'Scegli il server di Korg Remote della tua azienda: tutto il resto viene configurato automaticamente.';
     En: 'Choose the Korg Remote server of your company: everything else is configured automatically.';
     Fr: 'Choisissez le serveur Korg Remote de votre entreprise : tout le reste est configuré automatiquement.';
     Es: 'Elija el servidor de Korg Remote de su empresa: todo lo demás se configura automáticamente.';
     Zh: '请选择贵公司的 Korg Remote 服务器：其余内容将自动配置。'),
    (K: 'Cartella dei dati: ';
     En: 'Data folder: ';
     Fr: 'Dossier des données : ';
     Es: 'Carpeta de datos: ';
     Zh: '数据文件夹： '),
    (K: 'Indirizzo';
     En: 'Address';
     Fr: 'Adresse';
     Es: 'Dirección';
     Zh: '地址'),
    (K: 'Impronta della CA';
     En: 'CA fingerprint';
     Fr: 'Empreinte de la CA';
     Es: 'Huella de la CA';
     Zh: 'CA 指纹'),
    (K: 'Se il server non compare, scrivi il suo indirizzo:';
     En: 'If the server is not in the list, write its address:';
     Fr: 'Si le serveur n''apparaît pas, saisissez son adresse :';
     Es: 'Si el servidor no aparece, escriba su dirección:';
     Zh: '如果列表中没有服务器，请输入其地址：'),
    (K: 'es. 192.168.1.10 oppure server.azienda.local';
     En: 'e.g. 192.168.1.10 or server.company.local';
     Fr: 'ex. 192.168.1.10 ou serveur.entreprise.local';
     Es: 'p. ej. 192.168.1.10 o servidor.empresa.local';
     Zh: '例如 192.168.1.10 或 server.company.local'),
    (K: 'Cerca di nuovo';
     En: 'Search again';
     Fr: 'Rechercher à nouveau';
     Es: 'Buscar de nuevo';
     Zh: '重新搜索'),
    (K: 'Configura';
     En: 'Configure';
     Fr: 'Configurer';
     Es: 'Configurar';
     Zh: '配置'),
    (K: 'Più tardi';
     En: 'Later';
     Fr: 'Plus tard';
     Es: 'Más tarde';
     Zh: '以后再说'),
    (K: 'Ricerca dei server nella rete...';
     En: 'Searching for servers in the network...';
     Fr: 'Recherche des serveurs sur le réseau...';
     Es: 'Buscando servidores en la red...';
     Zh: '正在网络中搜索服务器...'),
    (K: 'Configurazione dal server ';
     En: 'Configuration from the server ';
     Fr: 'Configuration depuis le serveur ';
     Es: 'Configuración desde el servidor ';
     Zh: '正在从服务器获取配置 '),
    (K: 'Scegli un server dall''elenco o scrivi il suo indirizzo.';
     En: 'Choose a server from the list or write its address.';
     Fr: 'Choisissez un serveur dans la liste ou saisissez son adresse.';
     Es: 'Elija un servidor de la lista o escriba su dirección.';
     Zh: '请从列表中选择服务器或输入其地址。'),
    (K: 'Nessun server trovato nella rete: scrivi l''indirizzo del server.';
     En: 'No server found in the network: write the address of the server.';
     Fr: 'Aucun serveur trouvé sur le réseau : saisissez l''adresse du serveur.';
     Es: 'Ningún servidor encontrado en la red: escriba la dirección del servidor.';
     Zh: '网络中未找到服务器：请输入服务器地址。'),
    (K: '%d server trovati.';
     En: '%d servers found.';
     Fr: '%d serveurs trouvés.';
     Es: '%d servidores encontrados.';
     Zh: '找到 %d 个服务器。'),
    (K: 'Configurazione non riuscita: ';
     En: 'Configuration failed: ';
     Fr: 'Échec de la configuration : ';
     Es: 'Configuración fallida: ';
     Zh: '配置失败： '),
    (K: 'Configurato.';
     En: 'Configured.';
     Fr: 'Configuré.';
     Es: 'Configurado.';
     Zh: '配置完成。'),
    (K: 'Korg Remote è configurato per il server "%s".';
     En: 'Korg Remote is configured for the server "%s".';
     Fr: 'Korg Remote est configuré pour le serveur « %s ».';
     Es: 'Korg Remote está configurado para el servidor «%s».';
     Zh: 'Korg Remote 已配置为使用服务器“%s”。'),
    (K: 'Impronta della CA aziendale: %s';
     En: 'Fingerprint of the company CA: %s';
     Fr: 'Empreinte de la CA de l''entreprise : %s';
     Es: 'Huella de la CA de la empresa: %s';
     Zh: '企业 CA 指纹：%s'),
    (K: 'Se l''amministratore te l''ha comunicata, verifica che sia la stessa.';
     En: 'If the administrator gave it to you, check that it is the same.';
     Fr: 'Si l''administrateur vous l''a communiquée, vérifiez que c''est la même.';
     Es: 'Si el administrador se la ha comunicado, compruebe que es la misma.';
     Zh: '如果管理员已告知您指纹，请核对是否一致。'),
    (K: 'Il certificato del computer viene richiesto automaticamente%s.';
     En: 'The certificate of the computer is requested automatically%s.';
     Fr: 'Le certificat de l''ordinateur est demandé automatiquement%s.';
     Es: 'El certificado del equipo se solicita automáticamente%s.';
     Zh: '计算机证书将自动申请%s。'),
    (K: ' (serve l''approvazione dell''amministratore)';
     En: ' (the approval of the administrator is needed)';
     Fr: ' (l''approbation de l''administrateur est nécessaire)';
     Es: ' (se necesita la aprobación del administrador)';
     Zh: ' （需要管理员批准）'),
    (K: 'Korg Remote è già in esecuzione (icona nell''area di notifica).';
     En: 'Korg Remote is already running (icon in the notification area).';
     Fr: 'Korg Remote est déjà en cours d''exécution (icône dans la zone de notification).';
     Es: 'Korg Remote ya se está ejecutando (icono en el área de notificación).';
     Zh: 'Korg Remote 已在运行（图标位于通知区域）。'),
    (K: 'Korg Remote - Amministrazione';
     En: 'Korg Remote - Administration';
     Fr: 'Korg Remote - Administration';
     Es: 'Korg Remote - Administración';
     Zh: 'Korg Remote - 管理'),
    (K: 'Autorità';
     En: 'Authority';
     Fr: 'Autorité';
     Es: 'Autoridad';
     Zh: '颁发机构'),
    (K: 'Cartella della CA:';
     En: 'Folder of the CA:';
     Fr: 'Dossier de la CA :';
     Es: 'Carpeta de la CA:';
     Zh: 'CA 文件夹：'),
    (K: 'Apri (password)';
     En: 'Open (password)';
     Fr: 'Ouvrir (mot de passe)';
     Es: 'Abrir (contraseña)';
     Zh: '打开（密码）'),
    (K: 'Crea nuova CA...';
     En: 'Create new CA...';
     Fr: 'Créer une CA...';
     Es: 'Crear nueva CA...';
     Zh: '创建新 CA...'),
    (K: 'CA non aperta';
     En: 'CA not open';
     Fr: 'CA non ouverte';
     Es: 'CA no abierta';
     Zh: 'CA 未打开'),
    (K: 'Computer';
     En: 'Computer';
     Fr: 'Ordinateur';
     Es: 'Equipo';
     Zh: '计算机'),
    (K: 'Certifica computer (device.pub)...';
     En: 'Certify computer (device.pub)...';
     Fr: 'Certifier un ordinateur (device.pub)...';
     Es: 'Certificar equipo (device.pub)...';
     Zh: '为计算机签发证书 (device.pub)...'),
    (K: 'Revoca';
     En: 'Revoke';
     Fr: 'Révoquer';
     Es: 'Revocar';
     Zh: '吊销'),
    (K: 'Seriale';
     En: 'Serial';
     Fr: 'Série';
     Es: 'Serie';
     Zh: '序列号'),
    (K: 'Nome';
     En: 'Name';
     Fr: 'Nom';
     Es: 'Nombre';
     Zh: '名称'),
    (K: 'Scadenza';
     En: 'Expiry';
     Fr: 'Expiration';
     Es: 'Caducidad';
     Zh: '到期日'),
    (K: 'Operatori';
     En: 'Operators';
     Fr: 'Opérateurs';
     Es: 'Operadores';
     Zh: '操作员'),
    (K: 'Genera chiave operatore...';
     En: 'Generate operator key...';
     Fr: 'Générer une clé d''opérateur...';
     Es: 'Generar clave de operador...';
     Zh: '生成操作员密钥...'),
    (K: 'Certifica operatore...';
     En: 'Certify operator...';
     Fr: 'Certifier un opérateur...';
     Es: 'Certificar operador...';
     Zh: '为操作员签发证书...'),
    (K: 'Ruolo';
     En: 'Role';
     Fr: 'Rôle';
     Es: 'Rol';
     Zh: '角色'),
    (K: 'Policy';
     En: 'Policy';
     Fr: 'Politique';
     Es: 'Política';
     Zh: '策略'),
    (K: 'Aggiungi regola';
     En: 'Add rule';
     Fr: 'Ajouter une règle';
     Es: 'Añadir regla';
     Zh: '添加规则'),
    (K: 'Rimuovi regola';
     En: 'Remove rule';
     Fr: 'Supprimer la règle';
     Es: 'Quitar regla';
     Zh: '删除规则'),
    (K: 'Firma la policy';
     En: 'Sign the policy';
     Fr: 'Signer la politique';
     Es: 'Firmar la política';
     Zh: '签署策略'),
    (K: 'Nessuna regola che consenta l''accesso = accesso negato (se la policy esiste).';
     En: 'No rule that allows the access = access denied (if the policy exists).';
     Fr: 'Aucune règle autorisant l''accès = accès refusé (si la politique existe).';
     Es: 'Ninguna regla que permita el acceso = acceso denegado (si la política existe).';
     Zh: '没有允许访问的规则 = 拒绝访问（如果存在策略）。'),
    (K: 'Pubblicazione';
     En: 'Publication';
     Fr: 'Publication';
     Es: 'Publicación';
     Zh: '发布'),
    (K: 'Cartella osservata dal rendezvous:';
     En: 'Folder watched by the rendezvous:';
     Fr: 'Dossier surveillé par le rendezvous :';
     Es: 'Carpeta vigilada por el rendezvous:';
     Zh: 'Rendezvous 监视的文件夹：'),
    (K: 'Genera lista di revoca';
     En: 'Generate revocation list';
     Fr: 'Générer la liste de révocation';
     Es: 'Generar lista de revocación';
     Zh: '生成吊销列表'),
    (K: 'Pubblica revoca e policy';
     En: 'Publish revocation and policy';
     Fr: 'Publier révocation et politique';
     Es: 'Publicar revocación y política';
     Zh: '发布吊销列表和策略'),
    (K: 'Cartella di stato dei server:';
     En: 'Status folder of the servers:';
     Fr: 'Dossier d''état des serveurs :';
     Es: 'Carpeta de estado de los servidores:';
     Zh: '服务器状态文件夹：'),
    (K: 'Versione';
     En: 'Version';
     Fr: 'Version';
     Es: 'Versión';
     Zh: '版本'),
    (K: 'Certificato';
     En: 'Certificate';
     Fr: 'Certificat';
     Es: 'Certificado';
     Zh: '证书'),
    (K: 'Registri';
     En: 'Logs';
     Fr: 'Journaux';
     Es: 'Registros';
     Zh: '日志'),
    (K: 'Apri file di audit...';
     En: 'Open audit file...';
     Fr: 'Ouvrir un fichier d''audit...';
     Es: 'Abrir archivo de auditoría...';
     Zh: '打开审计文件...'),
    (K: 'Filtro:';
     En: 'Filter:';
     Fr: 'Filtre :';
     Es: 'Filtro:';
     Zh: '筛选：'),
    (K: 'Ora (UTC)';
     En: 'Time (UTC)';
     Fr: 'Heure (UTC)';
     Es: 'Hora (UTC)';
     Zh: '时间 (UTC)'),
    (K: 'Evento';
     En: 'Event';
     Fr: 'Événement';
     Es: 'Evento';
     Zh: '事件'),
    (K: 'Sessione';
     En: 'Session';
     Fr: 'Session';
     Es: 'Sesión';
     Zh: '会话'),
    (K: 'Peer';
     En: 'Peer';
     Fr: 'Pair';
     Es: 'Interlocutor';
     Zh: '对端'),
    (K: 'Motivo';
     En: 'Reason';
     Fr: 'Motif';
     Es: 'Motivo';
     Zh: '原因'),
    (K: 'Dettaglio';
     En: 'Detail';
     Fr: 'Détail';
     Es: 'Detalle';
     Zh: '详情'),
    (K: 'La password deve avere almeno 8 caratteri.';
     En: 'The password must have at least 8 characters.';
     Fr: 'Le mot de passe doit avoir au moins 8 caractères.';
     Es: 'La contraseña debe tener al menos 8 caracteres.';
     Zh: '密码至少需要 8 个字符。'),
    (K: 'Ripetere la password:';
     En: 'Repeat the password:';
     Fr: 'Répétez le mot de passe :';
     Es: 'Repita la contraseña:';
     Zh: '重复密码：'),
    (K: 'Le password non coincidono.';
     En: 'The passwords are different.';
     Fr: 'Les mots de passe sont différents.';
     Es: 'Las contraseñas no coinciden.';
     Zh: '两次输入的密码不一致。'),
    (K: 'Aprire prima la CA (scheda Autorità).';
     En: 'Open the CA first (Authority tab).';
     Fr: 'Ouvrez d''abord la CA (onglet Autorité).';
     Es: 'Abra primero la CA (pestaña Autoridad).';
     Zh: '请先打开 CA（“颁发机构”选项卡）。'),
    (K: 'Nessuna CA in questa cartella.';
     En: 'No CA in this folder.';
     Fr: 'Aucune CA dans ce dossier.';
     Es: 'Ninguna CA en esta carpeta.';
     Zh: '此文件夹中没有 CA。'),
    (K: 'Password della CA:';
     En: 'Password of the CA:';
     Fr: 'Mot de passe de la CA :';
     Es: 'Contraseña de la CA:';
     Zh: 'CA 密码：'),
    (K: 'Password errata o file danneggiato.';
     En: 'Wrong password or damaged file.';
     Fr: 'Mot de passe erroné ou fichier endommagé.';
     Es: 'Contraseña incorrecta o archivo dañado.';
     Zh: '密码错误或文件已损坏。'),
    (K: 'CA aperta: ';
     En: 'CA open: ';
     Fr: 'CA ouverte : ';
     Es: 'CA abierta: ';
     Zh: 'CA 已打开： '),
    (K: '   impronta ';
     En: '   fingerprint ';
     Fr: '   empreinte ';
     Es: '   huella ';
     Zh: '   指纹 '),
    (K: 'Esiste già una CA in questa cartella.';
     En: 'There is already a CA in this folder.';
     Fr: 'Il y a déjà une CA dans ce dossier.';
     Es: 'Ya existe una CA en esta carpeta.';
     Zh: '此文件夹中已有 CA。'),
    (K: 'Nuova password della CA:';
     En: 'New password of the CA:';
     Fr: 'Nouveau mot de passe de la CA :';
     Es: 'Nueva contraseña de la CA:';
     Zh: 'CA 的新密码：'),
    (K: 'CA creata e aperta: ';
     En: 'CA created and open: ';
     Fr: 'CA créée et ouverte : ';
     Es: 'CA creada y abierta: ';
     Zh: 'CA 已创建并打开： '),
    (K: 'scaduto';
     En: 'expired';
     Fr: 'expiré';
     Es: 'caducado';
     Zh: '已过期'),
    (K: 'valido';
     En: 'valid';
     Fr: 'valide';
     Es: 'válido';
     Zh: '有效'),
    (K: 'Chiave pubblica del computer (device.pub)';
     En: 'Public key of the computer (device.pub)';
     Fr: 'Clé publique de l''ordinateur (device.pub)';
     Es: 'Clave pública del equipo (device.pub)';
     Zh: '计算机公钥 (device.pub)'),
    (K: 'Chiave pubblica|*.pub|Tutti i file|*';
     En: 'Public key|*.pub|All files|*';
     Fr: 'Clé publique|*.pub|Tous les fichiers|*';
     Es: 'Clave pública|*.pub|Todos los archivos|*';
     Zh: '公钥|*.pub|所有文件|*'),
    (K: 'Certifica computer';
     En: 'Certify computer';
     Fr: 'Certifier un ordinateur';
     Es: 'Certificar equipo';
     Zh: '为计算机签发证书'),
    (K: 'Nome del computer:';
     En: 'Name of the computer:';
     Fr: 'Nom de l''ordinateur :';
     Es: 'Nombre del equipo:';
     Zh: '计算机名称：'),
    (K: 'Validità (giorni):';
     En: 'Validity (days):';
     Fr: 'Validité (jours) :';
     Es: 'Validez (días):';
     Zh: '有效期（天）：'),
    (K: 'Certificato %d emesso per %s.';
     En: 'Certificate %d issued for %s.';
     Fr: 'Certificat %d émis pour %s.';
     Es: 'Certificado %d emitido para %s.';
     Zh: '已为 %1:s 签发证书 %0:d。'),
    (K: 'Copiare sul computer:';
     En: 'Copy to the computer:';
     Fr: 'À copier sur l''ordinateur :';
     Es: 'Copiar en el equipo:';
     Zh: '复制到该计算机：'),
    (K: 'e indicarli in host.ini (sezione [Security]) nella cartella dei dati di KorgRemote.';
     En: 'and write them in host.ini (section [Security]) in the data folder of KorgRemote.';
     Fr: 'et les indiquer dans host.ini (section [Security]) dans le dossier des données de KorgRemote.';
     Es: 'e indicarlos en host.ini (sección [Security]) en la carpeta de datos de KorgRemote.';
     Zh: '并在 KorgRemote 数据文件夹的 host.ini（[Security] 部分）中指定它们。'),
    (K: 'File della chiave privata dell''operatore';
     En: 'File of the private key of the operator';
     Fr: 'Fichier de la clé privée de l''opérateur';
     Es: 'Archivo de la clave privada del operador';
     Zh: '操作员私钥文件'),
    (K: 'Chiave|*.key';
     En: 'Key|*.key';
     Fr: 'Clé|*.key';
     Es: 'Clave|*.key';
     Zh: '密钥|*.key'),
    (K: 'Password della chiave (la sceglie l''operatore):';
     En: 'Password of the key (the operator chooses it):';
     Fr: 'Mot de passe de la clé (choisi par l''opérateur) :';
     Es: 'Contraseña de la clave (la elige el operador):';
     Zh: '密钥密码（由操作员选择）：'),
    (K: 'Chiave creata: ';
     En: 'Key created: ';
     Fr: 'Clé créée : ';
     Es: 'Clave creada: ';
     Zh: '密钥已创建： '),
    (K: 'Chiave pubblica: ';
     En: 'Public key: ';
     Fr: 'Clé publique : ';
     Es: 'Clave pública: ';
     Zh: '公钥： '),
    (K: 'Chiave pubblica dell''operatore';
     En: 'Public key of the operator';
     Fr: 'Clé publique de l''opérateur';
     Es: 'Clave pública del operador';
     Zh: '操作员公钥'),
    (K: 'Certifica operatore';
     En: 'Certify operator';
     Fr: 'Certifier un opérateur';
     Es: 'Certificar operador';
     Zh: '为操作员签发证书'),
    (K: 'ID (es. mario.rossi):';
     En: 'ID (e.g. john.smith):';
     Fr: 'ID (ex. jean.dupont) :';
     Es: 'ID (p. ej. juan.garcia):';
     Zh: 'ID（例如 zhang.wei）：'),
    (K: 'Ruolo (viewer, operator, administrator):';
     En: 'Role (viewer, operator, administrator):';
     Fr: 'Rôle (viewer, operator, administrator) :';
     Es: 'Rol (viewer, operator, administrator):';
     Zh: '角色 (viewer, operator, administrator)：'),
    (K: 'Ruolo non valido.';
     En: 'Role not valid.';
     Fr: 'Rôle non valide.';
     Es: 'Rol no válido.';
     Zh: '角色无效。'),
    (K: 'Certificato %d emesso per %s: %s';
     En: 'Certificate %d issued for %s: %s';
     Fr: 'Certificat %d émis pour %s : %s';
     Es: 'Certificado %d emitido para %s: %s';
     Zh: '证书 %d 已签发给 %s：%s'),
    (K: 'Revocare il certificato %d? Le sessioni in corso si chiuderanno quando la lista di revoca sarà pubblicata.';
     En: 'Revoke the certificate %d? The sessions in progress will close when the revocation list is published.';
     Fr: 'Révoquer le certificat %d ? Les sessions en cours se fermeront lorsque la liste de révocation sera publiée.';
     Es: '¿Revocar el certificado %d? Las sesiones en curso se cerrarán cuando se publique la lista de revocación.';
     Zh: '吊销证书 %d 吗？发布吊销列表后，进行中的会话将关闭。'),
    (K: 'Revoca registrata: generare e pubblicare la lista di revoca.';
     En: 'Revocation recorded: generate and publish the revocation list.';
     Fr: 'Révocation enregistrée : générer et publier la liste de révocation.';
     Es: 'Revocación registrada: genere y publique la lista de revocación.';
     Zh: '吊销已记录：请生成并发布吊销列表。'),
    (K: 'Regola %d: computer e operatore sono obbligatori (usare * per tutti).';
     En: 'Rule %d: computer and operator are required (use * for all).';
     Fr: 'Règle %d : ordinateur et opérateur sont obligatoires (utiliser * pour tous).';
     Es: 'Regla %d: equipo y operador son obligatorios (use * para todos).';
     Zh: '规则 %d：必须填写计算机和操作员（* 表示全部）。'),
    (K: 'Regola %d: "%s" non è un ID di computer (KR-ddd-ddd-ddd).';
     En: 'Rule %d: "%s" is not a computer ID (KR-ddd-ddd-ddd).';
     Fr: 'Règle %d : « %s » n''est pas un ID d''ordinateur (KR-ddd-ddd-ddd).';
     Es: 'Regla %d: «%s» no es un ID de equipo (KR-ddd-ddd-ddd).';
     Zh: '规则 %d：“%s”不是计算机 ID (KR-ddd-ddd-ddd)。'),
    (K: 'Policy firmata (%d regole): pubblicarla.';
     En: 'Policy signed (%d rules): publish it.';
     Fr: 'Politique signée (%d règles) : à publier.';
     Es: 'Política firmada (%d reglas): publíquela.';
     Zh: '策略已签署（%d 条规则）：请发布。'),
    (K: 'Lista di revoca';
     En: 'Revocation list';
     Fr: 'Liste de révocation';
     Es: 'Lista de revocación';
     Zh: '吊销列表'),
    (K: 'Lista di revoca generata (%d certificati revocati): pubblicarla.';
     En: 'Revocation list generated (%d certificates revoked): publish it.';
     Fr: 'Liste de révocation générée (%d certificats révoqués) : à publier.';
     Es: 'Lista de revocación generada (%d certificados revocados): publíquela.';
     Zh: '已生成吊销列表（%d 个证书已吊销）：请发布。'),
    (K: 'Indicare la cartella osservata dal rendezvous (PublishDirectory).';
     En: 'Enter the folder watched by the rendezvous (PublishDirectory).';
     Fr: 'Indiquez le dossier surveillé par le rendezvous (PublishDirectory).';
     Es: 'Indique la carpeta vigilada por el rendezvous (PublishDirectory).';
     Zh: '请指定 rendezvous 监视的文件夹 (PublishDirectory)。'),
    (K: 'Niente da pubblicare: generare la lista di revoca o firmare una policy.';
     En: 'Nothing to publish: generate the revocation list or sign a policy.';
     Fr: 'Rien à publier : générez la liste de révocation ou signez une politique.';
     Es: 'Nada que publicar: genere la lista de revocación o firme una política.';
     Zh: '没有可发布的内容：请生成吊销列表或签署策略。'),
    (K: 'Pubblicati:';
     En: 'Published:';
     Fr: 'Publiés :';
     Es: 'Publicados:';
     Zh: '已发布：'),
    (K: ' (il rendezvous li verifica e li annuncia ai computer).';
     En: ' (the rendezvous checks them and announces them to the computers).';
     Fr: ' (le rendezvous les vérifie et les annonce aux ordinateurs).';
     Es: ' (el rendezvous los comprueba y los anuncia a los equipos).';
     Zh: ' （rendezvous 会验证并通知各计算机）。'),
    (K: '(precedente alla 0.4)';
     En: '(before 0.4)';
     Fr: '(antérieure à 0.4)';
     Es: '(anterior a la 0.4)';
     Zh: '（早于 0.4）'),
    (K: 'sì';
     En: 'yes';
     Fr: 'oui';
     Es: 'sí';
     Zh: '是'),
    (K: 'no';
     En: 'no';
     Fr: 'non';
     Es: 'no';
     Zh: '否'),
    (K: 'client collegati: %d';
     En: 'connected clients: %d';
     Fr: 'clients connectés : %d';
     Es: 'clientes conectados: %d';
     Zh: '已连接的客户端：%d'),
    (K: 'versione';
     En: 'version';
     Fr: 'version';
     Es: 'versión';
     Zh: '版本'),
    (K: 'online.json non trovato in ';
     En: 'online.json not found in ';
     Fr: 'online.json introuvable dans ';
     Es: 'online.json no encontrado en ';
     Zh: '找不到 online.json： '),
    (K: '--- audit del server (ultime righe) ---';
     En: '--- server audit (last lines) ---';
     Fr: '--- audit du serveur (dernières lignes) ---';
     Es: '--- auditoría del servidor (últimas líneas) ---';
     Zh: '--- 服务器审计（最后几行）---'),
    (K: 'Audit Korg Remote|*.jsonl|Tutti i file|*';
     En: 'Korg Remote audit|*.jsonl|All files|*';
     Fr: 'Audit Korg Remote|*.jsonl|Tous les fichiers|*';
     Es: 'Auditoría Korg Remote|*.jsonl|Todos los archivos|*';
     Zh: 'Korg Remote 审计|*.jsonl|所有文件|*'),
    (K: 'Amministrazione';
     En: 'Administration';
     Fr: 'Administration';
     Es: 'Administración';
     Zh: '管理'),
    (K: 'Korg Remote - Configuratore del server';
     En: 'Korg Remote - Server configurator';
     Fr: 'Korg Remote - Configurateur du serveur';
     Es: 'Korg Remote - Configurador del servidor';
     Zh: 'Korg Remote - 服务器配置工具'),
    (K: 'Cartella del server:';
     En: 'Server folder:';
     Fr: 'Dossier du serveur :';
     Es: 'Carpeta del servidor:';
     Zh: '服务器文件夹：'),
    (K: 'Sfoglia...';
     En: 'Browse...';
     Fr: 'Parcourir...';
     Es: 'Examinar...';
     Zh: '浏览...'),
    (K: 'Carica';
     En: 'Load';
     Fr: 'Charger';
     Es: 'Cargar';
     Zh: '加载'),
    (K: 'Salva la configurazione';
     En: 'Save the configuration';
     Fr: 'Enregistrer la configuration';
     Es: 'Guardar la configuración';
     Zh: '保存配置'),
    (K: 'Autorità (CA)';
     En: 'Authority (CA)';
     Fr: 'Autorité (CA)';
     Es: 'Autoridad (CA)';
     Zh: '颁发机构 (CA)'),
    (K: 'Richieste';
     En: 'Requests';
     Fr: 'Demandes';
     Es: 'Solicitudes';
     Zh: '申请'),
    (K: 'Certificati';
     En: 'Certificates';
     Fr: 'Certificats';
     Es: 'Certificados';
     Zh: '证书'),
    (K: 'Servizi';
     En: 'Services';
     Fr: 'Services';
     Es: 'Servicios';
     Zh: '服务'),
    (K: 'Nome del server (lo vedono i computer):';
     En: 'Name of the server (the computers see it):';
     Fr: 'Nom du serveur (visible des ordinateurs) :';
     Es: 'Nombre del servidor (lo ven los equipos):';
     Zh: '服务器名称（各计算机可见）：'),
    (K: 'Indirizzo del server per i computer:';
     En: 'Address of the server for the computers:';
     Fr: 'Adresse du serveur pour les ordinateurs :';
     Es: 'Dirección del servidor para los equipos:';
     Zh: '供计算机使用的服务器地址：'),
    (K: '(automatico: l''indirizzo usato dal computer)';
     En: '(automatic: the address used by the computer)';
     Fr: '(automatique : l''adresse utilisée par l''ordinateur)';
     Es: '(automático: la dirección usada por el equipo)';
     Zh: '（自动：计算机所使用的地址）'),
    (K: 'oppure un nome DNS';
     En: 'or a DNS name';
     Fr: 'ou un nom DNS';
     Es: 'o un nombre DNS';
     Zh: '或 DNS 名称'),
    (K: 'Rendezvous: porta TCP';
     En: 'Rendezvous: TCP port';
     Fr: 'Rendezvous : port TCP';
     Es: 'Rendezvous: puerto TCP';
     Zh: 'Rendezvous：TCP 端口'),
    (K: 'Relay: indirizzo e porta TCP';
     En: 'Relay: address and TCP port';
     Fr: 'Relais : adresse et port TCP';
     Es: 'Relay: dirección y puerto TCP';
     Zh: '中继：地址和 TCP 端口'),
    (K: 'vuoto = indirizzo del server';
     En: 'empty = address of the server';
     Fr: 'vide = adresse du serveur';
     Es: 'vacío = dirección del servidor';
     Zh: '空 = 服务器地址'),
    (K: 'Configurazione automatica: porta HTTP';
     En: 'Automatic configuration: HTTP port';
     Fr: 'Configuration automatique : port HTTP';
     Es: 'Configuración automática: puerto HTTP';
     Zh: '自动配置：HTTP 端口'),
    (K: 'Ricerca in rete (UDP)';
     En: 'Search in the network (UDP)';
     Fr: 'Recherche réseau (UDP)';
     Es: 'Búsqueda en red (UDP)';
     Zh: '网络搜索 (UDP)'),
    (K: 'Collegamento dei computer:';
     En: 'Connection of the computers:';
     Fr: 'Connexion des ordinateurs :';
     Es: 'Conexión de los equipos:';
     Zh: '计算机的连接方式：'),
    (K: 'automatico (UDP, TCP, relay)';
     En: 'automatic (UDP, TCP, relay)';
     Fr: 'automatique (UDP, TCP, relais)';
     Es: 'automático (UDP, TCP, relay)';
     Zh: '自动（UDP、TCP、中继）'),
    (K: 'solo TCP (reti senza UDP)';
     En: 'TCP only (networks without UDP)';
     Fr: 'TCP seulement (réseaux sans UDP)';
     Es: 'solo TCP (redes sin UDP)';
     Zh: '仅 TCP（无 UDP 的网络）'),
    (K: 'sempre tramite relay';
     En: 'always through the relay';
     Fr: 'toujours par le relais';
     Es: 'siempre a través del relay';
     Zh: '始终通过中继'),
    (K: 'Impostazioni iniziali dei computer';
     En: 'Initial settings of the computers';
     Fr: 'Réglages initiaux des ordinateurs';
     Es: 'Ajustes iniciales de los equipos';
     Zh: '计算机的初始设置'),
    (K: 'Accettano richieste di assistenza (con approvazione dell''utente)';
     En: 'They accept assistance requests (with the approval of the user)';
     Fr: 'Ils acceptent les demandes d''assistance (avec l''approbation de l''utilisateur)';
     Es: 'Aceptan solicitudes de asistencia (con la aprobación del usuario)';
     Zh: '接受协助请求（需用户批准）'),
    (K: 'Risoluzione dello schermo trasmesso (%):';
     En: 'Resolution of the transmitted screen (%):';
     Fr: 'Résolution de l''écran transmis (%) :';
     Es: 'Resolución de la pantalla transmitida (%):';
     Zh: '传输屏幕的分辨率 (%)：'),
    (K: '100 = piena risoluzione; meno = meno dati su reti lente (subito, anche alle sessioni aperte)';
     En: '100 = full resolution; less = less data on slow networks (at once, also for open sessions)';
     Fr: '100 = pleine résolution ; moins = moins de données sur les réseaux lents (aussitôt, même pour les ' +
      'sessions ouvertes)';
     Es: '100 = resolución completa; menos = menos datos en redes lentas (al momento, también en las sesiones ' +
      'abiertas)';
     Zh: '100 = 全分辨率；越小 = 慢速网络上数据越少（立即生效，包括已打开的会话）'),
    (K: 'Limiti e registri';
     En: 'Limits and logs';
     Fr: 'Limites et journaux';
     Es: 'Límites y registros';
     Zh: '限制与日志'),
    (K: 'Ricerche al minuto per operatore:';
     En: 'Lookups per minute per operator:';
     Fr: 'Recherches par minute et par opérateur :';
     Es: 'Búsquedas por minuto y operador:';
     Zh: '每位操作员每分钟查询次数：'),
    (K: 'Scadenza della registrazione (s):';
     En: 'Expiry of the registration (s):';
     Fr: 'Expiration de l''enregistrement (s) :';
     Es: 'Caducidad del registro (s):';
     Zh: '注册过期时间（秒）：'),
    (K: 'Conservazione dell''audit (giorni):';
     En: 'Audit kept for (days):';
     Fr: 'Conservation de l''audit (jours) :';
     Es: 'Conservación de la auditoría (días):';
     Zh: '审计保留天数：'),
    (K: 'Combinazioni di tasti che gli operatori possono inviare';
     En: 'Key combinations the operators may send';
     Fr: 'Combinaisons de touches que les opérateurs peuvent envoyer';
     Es: 'Combinaciones de teclas que los operadores pueden enviar';
     Zh: '操作员可以发送的组合键'),
    (K: 'Impronta della CA (da comunicare agli utenti, per verifica):';
     En: 'Fingerprint of the CA (give it to the users, for checking):';
     Fr: 'Empreinte de la CA (à communiquer aux utilisateurs, pour vérification) :';
     Es: 'Huella de la CA (para comunicarla a los usuarios, como comprobación):';
     Zh: 'CA 指纹（请告知用户以便核对）：'),
    (K: 'Crea la CA aziendale...';
     En: 'Create the company CA...';
     Fr: 'Créer la CA de l''entreprise...';
     Es: 'Crear la CA de la empresa...';
     Zh: '创建企业 CA...'),
    (K: 'Sblocca con la password...';
     En: 'Unlock with the password...';
     Fr: 'Déverrouiller (mot de passe)...';
     Es: 'Desbloquear con la contraseña...';
     Zh: '用密码解锁...'),
    (K: 'Rilascio dei certificati ai computer che lo chiedono';
     En: 'Issue of the certificates to the computers that ask for them';
     Fr: 'Délivrance des certificats aux ordinateurs qui les demandent';
     Es: 'Emisión de certificados a los equipos que los solicitan';
     Zh: '向申请证书的计算机签发证书'),
    (K: 'Computer (per ricevere assistenza):';
     En: 'Computers (to get assistance):';
     Fr: 'Ordinateurs (pour recevoir de l''aide) :';
     Es: 'Equipos (para recibir asistencia):';
     Zh: '计算机（接受协助）：'),
    (K: 'automatico';
     En: 'automatic';
     Fr: 'automatique';
     Es: 'automático';
     Zh: '自动'),
    (K: 'con approvazione nella scheda Richieste';
     En: 'with approval in the Requests tab';
     Fr: 'avec approbation dans l''onglet Demandes';
     Es: 'con aprobación en la pestaña Solicitudes';
     Zh: '在“申请”选项卡中批准'),
    (K: 'disattivato';
     En: 'disabled';
     Fr: 'désactivé';
     Es: 'desactivado';
     Zh: '已禁用'),
    (K: 'Operatori (per dare assistenza):';
     En: 'Operators (to give assistance):';
     Fr: 'Opérateurs (pour aider) :';
     Es: 'Operadores (para dar asistencia):';
     Zh: '操作员（提供协助）：'),
    (K: 'automatico (sconsigliato)';
     En: 'automatic (not recommended)';
     Fr: 'automatique (déconseillé)';
     Es: 'automático (no recomendado)';
     Zh: '自动（不推荐）'),
    (K: 'Ruolo degli operatori approvati automaticamente:';
     En: 'Role of the operators approved automatically:';
     Fr: 'Rôle des opérateurs approuvés automatiquement :';
     Es: 'Rol de los operadores aprobados automáticamente:';
     Zh: '自动批准的操作员的角色：'),
    (K: 'Validità dei certificati (giorni): computer';
     En: 'Validity of the certificates (days): computers';
     Fr: 'Validité des certificats (jours) : ordinateurs';
     Es: 'Validez de los certificados (días): equipos';
     Zh: '证书有效期（天）：计算机'),
    (K: 'operatori';
     En: 'operators';
     Fr: 'opérateurs';
     Es: 'operadores';
     Zh: '操作员'),
    (K: 'Conserva la password della CA sul server (necessario per il rilascio automatico)';
     En: 'Keep the CA password on the server (needed for the automatic issue)';
     Fr: 'Conserver le mot de passe de la CA sur le serveur (nécessaire pour la délivrance automatique)';
     Es: 'Guardar la contraseña de la CA en el servidor (necesario para la emisión automática)';
     Zh: '在服务器上保存 CA 密码（自动签发时需要）'),
    (K: 'Attenzione: chi può leggere il file ca.password può emettere certificati. Proteggere la cartella del server.';
     En: 'Warning: who can read the file ca.password can issue certificates. Protect the folder of the server.';
     Fr: 'Attention : qui peut lire le fichier ca.password peut émettre des certificats. Protégez le dossier du ' +
      'serveur.';
     Es: 'Atención: quien pueda leer el archivo ca.password puede emitir certificados. Proteja la carpeta del servidor.';
     Zh: '警告：能读取 ca.password 文件的人可以签发证书。请保护好服务器文件夹。'),
    (K: 'Approva...';
     En: 'Approve...';
     Fr: 'Approuver...';
     Es: 'Aprobar...';
     Zh: '批准...'),
    (K: 'Rifiuta...';
     En: 'Reject...';
     Fr: 'Refuser...';
     Es: 'Rechazar...';
     Zh: '拒绝...'),
    (K: 'Tipo';
     En: 'Type';
     Fr: 'Type';
     Es: 'Tipo';
     Zh: '类型'),
    (K: 'ID richiesto';
     En: 'Requested ID';
     Fr: 'ID demandé';
     Es: 'ID solicitado';
     Zh: '申请的 ID'),
    (K: 'Utente';
     En: 'User';
     Fr: 'Utilisateur';
     Es: 'Usuario';
     Zh: '用户'),
    (K: 'Ricevuta';
     En: 'Received';
     Fr: 'Reçue';
     Es: 'Recibida';
     Zh: '收到时间'),
    (K: 'Revoca il certificato...';
     En: 'Revoke the certificate...';
     Fr: 'Révoquer le certificat...';
     Es: 'Revocar el certificado...';
     Zh: '吊销证书...'),
    (K: 'La revoca viene pubblicata subito ai computer collegati.';
     En: 'The revocation is published at once to the connected computers.';
     Fr: 'La révocation est publiée aussitôt aux ordinateurs connectés.';
     Es: 'La revocación se publica al momento en los equipos conectados.';
     Zh: '吊销会立即发布到已连接的计算机。'),
    (K: 'Avvia i servizi';
     En: 'Start the services';
     Fr: 'Démarrer les services';
     Es: 'Iniciar los servicios';
     Zh: '启动服务'),
    (K: 'Ferma i servizi';
     En: 'Stop the services';
     Fr: 'Arrêter les services';
     Es: 'Detener los servicios';
     Zh: '停止服务'),
    (K: 'Verifica la configurazione automatica';
     En: 'Check the automatic configuration';
     Fr: 'Vérifier la configuration automatique';
     Es: 'Comprobar la configuración automática';
     Zh: '检查自动配置'),
    (K: 'Esporta config.ini per i computer...';
     En: 'Export config.ini for the computers...';
     Fr: 'Exporter config.ini pour les ordinateurs...';
     Es: 'Exportar config.ini para los equipos...';
     Zh: '为计算机导出 config.ini...'),
    (K: 'Indicare l''indirizzo del relay o l''indirizzo del server: i computer devono poter raggiungere il relay.';
     En: 'Enter the address of the relay or the address of the server: the computers must be able to reach the relay.';
     Fr: 'Indiquez l''adresse du relais ou l''adresse du serveur : les ordinateurs doivent pouvoir joindre le relais.';
     Es: 'Indique la dirección del relay o la dirección del servidor: los equipos deben poder acceder al relay.';
     Zh: '请填写中继地址或服务器地址：各计算机必须能够连接到中继。'),
    (K: 'Creare prima la CA aziendale (scheda Autorità).';
     En: 'Create the company CA first (Authority tab).';
     Fr: 'Créez d''abord la CA de l''entreprise (onglet Autorité).';
     Es: 'Cree primero la CA de la empresa (pestaña Autoridad).';
     Zh: '请先创建企业 CA（“颁发机构”选项卡）。'),
    (K: 'Password della CA da conservare sul server:';
     En: 'CA password to keep on the server:';
     Fr: 'Mot de passe de la CA à conserver sur le serveur :';
     Es: 'Contraseña de la CA que se guardará en el servidor:';
     Zh: '要保存在服务器上的 CA 密码：'),
    (K: 'Password della CA errata: non conservata.';
     En: 'Wrong CA password: not kept.';
     Fr: 'Mot de passe de la CA erroné : non conservé.';
     Es: 'Contraseña de la CA incorrecta: no guardada.';
     Zh: 'CA 密码错误：未保存。'),
    (K: 'CA aziendale presente (sbloccata in questa finestra): ';
     En: 'Company CA present (unlocked in this window): ';
     Fr: 'CA de l''entreprise présente (déverrouillée dans cette fenêtre) : ';
     Es: 'CA de la empresa presente (desbloqueada en esta ventana): ';
     Zh: '已有企业 CA（在此窗口中已解锁）： '),
    (K: 'CA aziendale presente: ';
     En: 'Company CA present: ';
     Fr: 'CA de l''entreprise présente : ';
     Es: 'CA de la empresa presente: ';
     Zh: '已有企业 CA： '),
    (K: 'Nessuna CA in ';
     En: 'No CA in ';
     Fr: 'Aucune CA dans ';
     Es: 'Ninguna CA en ';
     Zh: '没有 CA： '),
    (K: ': crearla per iniziare.';
     En: ': create it to begin.';
     Fr: ': créez-la pour commencer.';
     Es: ': créela para empezar.';
     Zh: '：请先创建。'),
    (K: 'Nessuna CA aziendale in questa cartella.';
     En: 'No company CA in this folder.';
     Fr: 'Aucune CA d''entreprise dans ce dossier.';
     Es: 'Ninguna CA de empresa en esta carpeta.';
     Zh: '此文件夹中没有企业 CA。'),
    (K: 'Password della CA aziendale:';
     En: 'Password of the company CA:';
     Fr: 'Mot de passe de la CA de l''entreprise :';
     Es: 'Contraseña de la CA de la empresa:';
     Zh: '企业 CA 的密码：'),
    (K: 'Nuova CA aziendale';
     En: 'New company CA';
     Fr: 'Nouvelle CA de l''entreprise';
     Es: 'Nueva CA de la empresa';
     Zh: '新建企业 CA'),
    (K: 'Password della CA (almeno 10 caratteri, da custodire):';
     En: 'Password of the CA (at least 10 characters, keep it safe):';
     Fr: 'Mot de passe de la CA (au moins 10 caractères, à garder en lieu sûr) :';
     Es: 'Contraseña de la CA (al menos 10 caracteres, guárdela bien):';
     Zh: 'CA 密码（至少 10 个字符，请妥善保管）：'),
    (K: 'La password deve avere almeno 10 caratteri.';
     En: 'The password must have at least 10 characters.';
     Fr: 'Le mot de passe doit avoir au moins 10 caractères.';
     Es: 'La contraseña debe tener al menos 10 caracteres.';
     Zh: '密码至少需要 10 个字符。'),
    (K: 'CA non creata: ';
     En: 'CA not created: ';
     Fr: 'CA non créée : ';
     Es: 'CA no creada: ';
     Zh: 'CA 未创建： '),
    (K: 'CA creata. Impronta: ';
     En: 'CA created. Fingerprint: ';
     Fr: 'CA créée. Empreinte : ';
     Es: 'CA creada. Huella: ';
     Zh: 'CA 已创建。指纹： '),
    (K: 'Conservare una copia della cartella "ca" e la password in un luogo sicuro.';
     En: 'Keep a copy of the folder "ca" and the password in a safe place.';
     Fr: 'Conservez une copie du dossier « ca » et le mot de passe en lieu sûr.';
     Es: 'Guarde una copia de la carpeta «ca» y la contraseña en un lugar seguro.';
     Zh: '请将“ca”文件夹的副本和密码保存在安全的地方。'),
    (K: 'Richieste (%d)';
     En: 'Requests (%d)';
     Fr: 'Demandes (%d)';
     Es: 'Solicitudes (%d)';
     Zh: '申请 (%d)'),
    (K: '%d richieste in attesa';
     En: '%d requests waiting';
     Fr: '%d demandes en attente';
     Es: '%d solicitudes pendientes';
     Zh: '%d 个待处理申请'),
    (K: 'Approva la richiesta';
     En: 'Approve the request';
     Fr: 'Approuver la demande';
     Es: 'Aprobar la solicitud';
     Zh: '批准申请'),
    (K: 'Ruolo:';
     En: 'Role:';
     Fr: 'Rôle :';
     Es: 'Rol:';
     Zh: '角色：'),
    (K: 'Approva';
     En: 'Approve';
     Fr: 'Approuver';
     Es: 'Aprobar';
     Zh: '批准'),
    (K: 'Selezionare una richiesta.';
     En: 'Select a request.';
     Fr: 'Sélectionnez une demande.';
     Es: 'Seleccione una solicitud.';
     Zh: '请选择一个申请。'),
    (K: 'Certificato %s rilasciato a "%s" fino al %s. Il computer lo riceverà automaticamente entro pochi secondi.';
     En: 'Certificate %s issued to "%s" until %s. The computer will receive it automatically within a few seconds.';
     Fr: 'Certificat %s délivré à « %s » jusqu''au %s. L''ordinateur le recevra automatiquement dans quelques ' +
      'secondes.';
     Es: 'Certificado %s emitido a «%s» hasta el %s. El equipo lo recibirá automáticamente en pocos segundos.';
     Zh: '证书 %s 已签发给“%s”，有效期至 %s。该计算机将在几秒钟内自动收到。'),
    (K: 'Approvazione non riuscita: ';
     En: 'Approval failed: ';
     Fr: 'Échec de l''approbation : ';
     Es: 'Aprobación fallida: ';
     Zh: '批准失败： '),
    (K: 'richiesta non autorizzata';
     En: 'request not authorized';
     Fr: 'demande non autorisée';
     Es: 'solicitud no autorizada';
     Zh: '申请未获授权'),
    (K: 'Rifiuta la richiesta';
     En: 'Reject the request';
     Fr: 'Refuser la demande';
     Es: 'Rechazar la solicitud';
     Zh: '拒绝申请'),
    (K: 'Motivo (lo vede chi ha fatto la richiesta):';
     En: 'Reason (shown to who made the request):';
     Fr: 'Motif (visible par l''auteur de la demande) :';
     Es: 'Motivo (lo ve quien hizo la solicitud):';
     Zh: '原因（申请人可见）：'),
    (K: 'CA occupata, riprovare';
     En: 'CA busy, retry';
     Fr: 'CA occupée, réessayez';
     Es: 'CA ocupada, reinténtelo';
     Zh: 'CA 忙，请重试'),
    (K: 'Revocare il certificato %s di "%s"? Le sue sessioni vengono chiuse e il computer non potrà più usarlo.';
     En: 'Revoke the certificate %s of "%s"? Its sessions are closed and the computer will not be able to use it any ' +
      'more.';
     Fr: 'Révoquer le certificat %s de « %s » ? Ses sessions sont fermées et l''ordinateur ne pourra plus ' +
      'l''utiliser.';
     Es: '¿Revocar el certificado %s de «%s»? Sus sesiones se cierran y el equipo ya no podrá usarlo.';
     Zh: '吊销“%1:s”的证书 %0:s 吗？其会话将关闭，该计算机将无法再使用此证书。'),
    (K: 'Certificato revocato e lista di revoca pubblicata.';
     En: 'Certificate revoked and revocation list published.';
     Fr: 'Certificat révoqué et liste de révocation publiée.';
     Es: 'Certificado revocado y lista de revocación publicada.';
     Zh: '证书已吊销，吊销列表已发布。'),
    (K: 'Revoca non riuscita: ';
     En: 'Revocation failed: ';
     Fr: 'Échec de la révocation : ';
     Es: 'Revocación fallida: ';
     Zh: '吊销失败： '),
    (K: ' non trovato accanto al configuratore.';
     En: ' not found next to the configurator.';
     Fr: ' introuvable à côté du configurateur.';
     Es: ' no encontrado junto al configurador.';
     Zh: ' 在配置工具旁未找到。'),
    (K: 'Salvare prima la configurazione.';
     En: 'Save the configuration first.';
     Fr: 'Enregistrez d''abord la configuration.';
     Es: 'Guarde primero la configuración.';
     Zh: '请先保存配置。'),
    (K: 'Configurazione automatica attiva sulla porta ';
     En: 'Automatic configuration active on port ';
     Fr: 'Configuration automatique active sur le port ';
     Es: 'Configuración automática activa en el puerto ';
     Zh: '自动配置已启用，端口 '),
    (K: '. Ricerca in rete: ';
     En: '. Search in the network: ';
     Fr: '. Recherche sur le réseau : ';
     Es: '. Búsqueda en red: ';
     Zh: '。网络搜索： '),
    (K: 'nessuna risposta';
     En: 'no answer';
     Fr: 'aucune réponse';
     Es: 'sin respuesta';
     Zh: '无响应'),
    (K: 'Configurazione automatica NON raggiungibile: ';
     En: 'Automatic configuration NOT reachable: ';
     Fr: 'Configuration automatique NON joignable : ';
     Es: 'Configuración automática NO accesible: ';
     Zh: '无法访问自动配置： '),
    (K: ': in esecuzione';
     En: ': running';
     Fr: ': en cours d''exécution';
     Es: ': en ejecución';
     Zh: '：正在运行'),
    (K: ': fermo';
     En: ': stopped';
     Fr: ': arrêté';
     Es: ': detenido';
     Zh: '：已停止'),
    (K: ' - NUOVE RICHIESTE';
     En: ' - NEW REQUESTS';
     Fr: ' - NOUVELLES DEMANDES';
     Es: ' - NUEVAS SOLICITUDES';
     Zh: ' - 有新申请'),
    (K: 'Configurazione salvata. Riavviare i servizi per applicarla?';
     En: 'Configuration saved. Restart the services to apply it?';
     Fr: 'Configuration enregistrée. Redémarrer les services pour l''appliquer ?';
     Es: 'Configuración guardada. ¿Reiniciar los servicios para aplicarla?';
     Zh: '配置已保存。重启服务以使其生效吗？'),
    (K: 'Configurazione salvata in ';
     En: 'Configuration saved in ';
     Fr: 'Configuration enregistrée dans ';
     Es: 'Configuración guardada en ';
     Zh: '配置已保存到 '),
    (K: 'Avviare i servizi dalla scheda Servizi. Su Windows consentire i programmi nel firewall (TCP ';
     En: 'Start the services from the Services tab. On Windows allow the programs in the firewall (TCP ';
     Fr: 'Démarrez les services depuis l''onglet Services. Sous Windows, autorisez les programmes dans le pare-feu ' +
      '(TCP ';
     Es: 'Inicie los servicios desde la pestaña Servicios. En Windows permita los programas en el firewall (TCP ';
     Zh: '请从“服务”选项卡启动服务。在 Windows 上，请在防火墙中允许这些程序 (TCP '),
    (K: 'Chiudendo il configuratore i servizi avviati da qui vengono fermati. Continuare?';
     En: 'Closing the configurator stops the services started from here. Continue?';
     Fr: 'Fermer le configurateur arrête les services démarrés ici. Continuer ?';
     Es: 'Al cerrar el configurador se detienen los servicios iniciados desde aquí. ¿Continuar?';
     Zh: '关闭配置工具将停止从这里启动的服务。继续吗？'),
    (K: 'Configuratore del server';
     En: 'Server configurator';
     Fr: 'Configurateur du serveur';
     Es: 'Configurador del servidor';
     Zh: '服务器配置工具'),
    (K: 'CREDITI';
     En: 'CREDITS';
     Fr: 'CRÉDITS';
     Es: 'CRÉDITOS';
     Zh: '致谢'),
    (K: 'Korg Remote è stato realizzato da %s.';
     En: 'Korg Remote was made by %s.';
     Fr: 'Korg Remote a été réalisé par %s.';
     Es: 'Korg Remote ha sido realizado por %s.';
     Zh: 'Korg Remote 由 %s 开发。'),
    (K: 'Contatti:';
     En: 'Contact:';
     Fr: 'Contact :';
     Es: 'Contacto:';
     Zh: '联系方式：'),
    (K: 'Korg Remote è software open source, distribuito con licenza MIT (Copyright (c) 2026 %s, file LICENSE). È ' +
      'fornito "così com''è", senza garanzie di alcun tipo. L''autore non si assume alcuna responsabilità per ' +
      'danni, diretti o indiretti, derivanti dall''uso del software: chi lo usa lo fa sotto la propria ' +
      'responsabilità.';
     En: 'Korg Remote is open source software, distributed under the MIT license (Copyright (c) 2026 %s, file LICENSE). ' +
      'It is provided "as is", without warranty of any kind. The author accepts no liability for damages, direct or ' +
      'indirect, arising from the use of the software: who uses it does so under their own responsibility.';
     Fr: 'Korg Remote est un logiciel open source, distribué sous licence MIT (Copyright (c) 2026 %s, fichier ' +
      'LICENSE). Il est fourni « tel quel », sans garantie d''aucune sorte. L''auteur décline toute ' +
      'responsabilité pour les dommages, directs ou indirects, résultant de l''utilisation du logiciel : qui ' +
      'l''utilise le fait sous sa propre responsabilité.';
     Es: 'Korg Remote es software de código abierto, distribuido con licencia MIT (Copyright (c) 2026 %s, archivo ' +
      'LICENSE). Se proporciona «tal cual», sin garantías de ningún tipo. El autor no asume ninguna ' +
      'responsabilidad por daños, directos o indirectos, derivados del uso del software: quien lo usa lo hace bajo ' +
      'su propia responsabilidad.';
     Zh: 'Korg Remote 是开源软件，依据 MIT 许可证发布（Copyright (c) 2026 %s，见 LICENSE 文件）。' +
      '软件按“原样”提供，不附带任何形式的担保。' +
      '对于因使用本软件而造成的任何直接或间接损失，作者概不负责：使用者自行承担责任。' +
      ''),
    (K: 'Librerie di terze parti: CryptoLib4Pascal, HashLib4Pascal e SimpleBaseLib4Pascal (Ugochukwu Mmaduekwe, ' +
      'licenza MIT), Indy (Indy Pit Crew), Free Pascal e Lazarus.';
     En: 'Third-party libraries: CryptoLib4Pascal, HashLib4Pascal and SimpleBaseLib4Pascal (Ugochukwu Mmaduekwe, MIT ' +
      'license), Indy (Indy Pit Crew), Free Pascal and Lazarus.';
     Fr: 'Bibliothèques tierces : CryptoLib4Pascal, HashLib4Pascal et SimpleBaseLib4Pascal (Ugochukwu Mmaduekwe, ' +
      'licence MIT), Indy (Indy Pit Crew), Free Pascal et Lazarus.';
     Es: 'Bibliotecas de terceros: CryptoLib4Pascal, HashLib4Pascal y SimpleBaseLib4Pascal (Ugochukwu Mmaduekwe, ' +
      'licencia MIT), Indy (Indy Pit Crew), Free Pascal y Lazarus.';
     Zh: '第三方库：CryptoLib4Pascal、HashLib4Pascal 和 SimpleBaseLib4Pascal（Ugochukwu Mmaduekwe，MIT ' +
      '许可证）、Indy (Indy Pit Crew)、Free Pascal 和 Lazarus。'),
    (K: 'Schermo intero: pulsante nella barra della sessione oppure Ctrl+Alt+Invio nel visualizzatore. Per tornare ' +
      'alla finestra normale porta il mouse sul bordo superiore dello schermo e premi «Esci da schermo intero» ' +
      '(oppure di nuovo Ctrl+Alt+Invio).';
     En: 'Full screen: button in the session bar or Ctrl+Alt+Enter in the viewer. To go back to the normal window move ' +
      'the mouse to the top edge of the screen and press "Exit full screen" (or Ctrl+Alt+Enter again).';
     Fr: 'Plein écran : bouton dans la barre de la session ou Ctrl+Alt+Entrée dans la vue. Pour revenir à la ' +
      'fenêtre normale, amenez la souris sur le bord supérieur de l''écran et cliquez sur « Quitter le plein ' +
      'écran » (ou de nouveau Ctrl+Alt+Entrée).';
     Es: 'Pantalla completa: botón en la barra de la sesión o Ctrl+Alt+Intro en el visor. Para volver a la ventana ' +
      'normal lleve el ratón al borde superior de la pantalla y pulse «Salir de pantalla completa» (o de nuevo ' +
      'Ctrl+Alt+Intro).';
     Zh: '全屏：点击会话工具栏中的按钮，或在画面中按 Ctrl+Alt+Enter。' +
      '要返回普通窗口，请将鼠标移到屏幕上边缘并点击“退出全屏”（或再次按 ' +
      'Ctrl+Alt+Enter）。'),
    (K: 'Inserisci l''ID del computer da assistere e premi Connetti.';
     En: 'Enter the ID of the computer to assist and press Connect.';
     Fr: 'Saisissez l''ID de l''ordinateur à assister et cliquez sur Se connecter.';
     Es: 'Escriba el ID del equipo que se va a asistir y pulse Conectar.';
     Zh: '输入被协助计算机的 ID，然后点击“连接”。'),
    (K: 'Ogni sessione si apre in una scheda; puoi aprirne più di una.';
     En: 'Each session opens in a tab; you can open more than one.';
     Fr: 'Chaque session s''ouvre dans un onglet ; vous pouvez en ouvrir plusieurs.';
     Es: 'Cada sesión se abre en una pestaña; puede abrir más de una.';
     Zh: '每个会话在一个选项卡中打开，可以同时打开多个。'),
    (K: 'File: trascinali sull''immagine del computer remoto, oppure premi il pulsante «File» per scegliere le ' +
      'cartelle e per riceverne.';
     En: 'Files: drag them onto the image of the remote computer, or press the "Files" button to choose the folders and ' +
      'to receive files.';
     Fr: 'Fichiers : glissez-les sur l''image de l''ordinateur distant, ou cliquez sur « Fichiers » pour choisir les ' +
      'dossiers et pour en recevoir.';
     Es: 'Archivos: arrástrelos sobre la imagen del equipo remoto, o pulse el botón «Archivos» para elegir las ' +
      'carpetas y para recibirlos.';
     Zh: '文件：将文件拖到远程计算机的画面上，或点击“文件”按钮选择文件夹以及接收文件。' +
      ''),
    (K: 'La chiave privata della CA (ca.key, cifrata con la password) deve restare su questo computer, con una copia ' +
      'di sicurezza offline. ca.pub va distribuita a computer, operatori e server rendezvous.';
     En: 'The private key of the CA (ca.key, encrypted with the password) must stay on this computer, with an offline ' +
      'backup. ca.pub is to be distributed to computers, operators and rendezvous servers.';
     Fr: 'La clé privée de la CA (ca.key, chiffrée avec le mot de passe) doit rester sur cet ordinateur, avec une ' +
      'sauvegarde hors ligne. ca.pub doit être distribuée aux ordinateurs, aux opérateurs et aux serveurs ' +
      'rendezvous.';
     Es: 'La clave privada de la CA (ca.key, cifrada con la contraseña) debe quedarse en este equipo, con una copia de ' +
      'seguridad sin conexión. ca.pub se distribuye a equipos, operadores y servidores rendezvous.';
     Zh: 'CA 私钥（ca.key，已用密码加密）必须保留在本机，并做好离线备份。ca.pub ' +
      '需分发给计算机、操作员和 rendezvous 服务器。'),
    (K: 'Procedura: con la configurazione automatica (KorgRemoteServerConfig) i computer chiedono da soli il ' +
      'certificato. Altrimenti: i computer creano la propria chiave al primo avvio di KorgRemote (device.pub nella ' +
      'cartella dei dati: C:\korgremote su Windows, ~/.config/korgremote su Linux); gli operatori con "Genera chiave ' +
      'operatore". Qui si certificano solo le chiavi PUBBLICHE: le chiavi private non lasciano mai il computer o ' +
      'l''operatore che le possiede.';
     En: 'Procedure: with the automatic configuration (KorgRemoteServerConfig) the computers ask for the certificate by ' +
      'themselves. Otherwise: the computers create their own key at the first start of KorgRemote (device.pub in the ' +
      'data folder: C:\korgremote on Windows, ~/.config/korgremote on Linux); the operators with "Generate operator ' +
      'key". Only PUBLIC keys are certified here: the private keys never leave the computer or the operator that ' +
      'owns them.';
     Fr: 'Procédure : avec la configuration automatique (KorgRemoteServerConfig), les ordinateurs demandent eux-mêmes ' +
      'le certificat. Sinon : les ordinateurs créent leur propre clé au premier démarrage de KorgRemote ' +
      '(device.pub dans le dossier des données : C:\korgremote sous Windows, ~/.config/korgremote sous Linux) ; les ' +
      'opérateurs avec « Générer une clé d''opérateur ». Ici, on certifie seulement les clés PUBLIQUES : les ' +
      'clés privées ne quittent jamais l''ordinateur ou l''opérateur qui les possède.';
     Es: 'Procedimiento: con la configuración automática (KorgRemoteServerConfig) los equipos solicitan por sí solos ' +
      'el certificado. Si no: los equipos crean su propia clave en el primer inicio de KorgRemote (device.pub en la ' +
      'carpeta de datos: C:\korgremote en Windows, ~/.config/korgremote en Linux); los operadores con «Generar ' +
      'clave de operador». Aquí solo se certifican las claves PÚBLICAS: las claves privadas nunca salen del ' +
      'equipo o del operador que las posee.';
     Zh: '步骤：使用自动配置 (KorgRemoteServerConfig) 时，计算机会自行申请证书。' +
      '否则：计算机在首次启动 KorgRemote 时生成自己的密钥（device.pub ' +
      '位于数据文件夹：Windows 为 C:\korgremote，Linux 为 ' +
      '~/.config/korgremote）；操作员使用“生成操作员密钥”。' +
      '此处只为公钥签发证书：私钥绝不会离开所属的计算机或操作员。'),
    (K: 'MODALITÀ DI SVILUPPO NON SICURA: nessuna cifratura, identità non verificate';
     En: 'INSECURE DEVELOPMENT MODE: no encryption, identities not verified';
     Fr: 'MODE DE DÉVELOPPEMENT NON SÉCURISÉ : aucun chiffrement, identités non vérifiées';
     Es: 'MODO DE DESARROLLO NO SEGURO: sin cifrado, identidades no verificadas';
     Zh: '不安全的开发模式：无加密，身份未验证'),
    (K: 'nessun permesso concesso';
     En: 'no permission granted';
     Fr: 'aucune autorisation accordée';
     Es: 'ningún permiso concedido';
     Zh: '未授予任何权限'),
    (K: 'finestra chiusa senza risposta';
     En: 'window closed without an answer';
     Fr: 'fenêtre fermée sans réponse';
     Es: 'ventana cerrada sin respuesta';
     Zh: '窗口已关闭，未作答复'),
    (K: 'computer non in linea o ID errato';
     En: 'computer offline or wrong ID';
     Fr: 'ordinateur hors ligne ou ID erroné';
     Es: 'equipo sin conexión o ID incorrecto';
     Zh: '计算机不在线或 ID 错误'),
    (K: 'Computer (ID o *)';
     En: 'Computer (ID or *)';
     Fr: 'Ordinateur (ID ou *)';
     Es: 'Equipo (ID o *)';
     Zh: '计算机（ID 或 *）'),
    (K: 'Operatore (ID, role:..., *)';
     En: 'Operator (ID, role:..., *)';
     Fr: 'Opérateur (ID, role:..., *)';
     Es: 'Operador (ID, role:..., *)';
     Zh: '操作员（ID、role:...、*）'),
    (K: 'Vedere';
     En: 'View';
     Fr: 'Voir';
     Es: 'Ver';
     Zh: '查看'),
    (K: 'Presidiata';
     En: 'Attended';
     Fr: 'Avec approbation';
     Es: 'Atendida';
     Zh: '有人值守'),
    (K: 'Non presidiata';
     En: 'Unattended';
     Fr: 'Sans surveillance';
     Es: 'Desatendida';
     Zh: '无人值守'),
    (K: 'Dimensione';
     En: 'Size';
     Fr: 'Taille';
     Es: 'Tamaño';
     Zh: '大小'),
    (K: 'Modificato';
     En: 'Modified';
     Fr: 'Modifié';
     Es: 'Modificado';
     Zh: '修改时间'),
    (K: 'Copia';
     En: 'Copy';
     Fr: 'Copie';
     Es: 'Copia';
     Zh: '复制'),
    (K: 'Destinazione';
     En: 'Destination';
     Fr: 'Destination';
     Es: 'Destino';
     Zh: '目标位置'),
    (K: 'Desktop';
     En: 'Desktop';
     Fr: 'Bureau';
     Es: 'Escritorio';
     Zh: '桌面'));

  TEXTS_EN: array[0..54] of TEntryEn = (
    (K: 'Ctrl+Alt+Del';
     It: 'Ctrl+Alt+Canc';
     Fr: 'Ctrl+Alt+Suppr';
     Es: 'Ctrl+Alt+Supr';
     Zh: 'Ctrl+Alt+Del'),
    (K: 'Ctrl+Shift+Esc';
     It: 'Ctrl+Shift+Esc';
     Fr: 'Ctrl+Maj+Échap';
     Es: 'Ctrl+Mayús+Esc';
     Zh: 'Ctrl+Shift+Esc'),
    (K: 'Ctrl+Esc';
     It: 'Ctrl+Esc';
     Fr: 'Ctrl+Échap';
     Es: 'Ctrl+Esc';
     Zh: 'Ctrl+Esc'),
    (K: 'Print Screen';
     It: 'Stamp';
     Fr: 'Impr. écran';
     Es: 'Impr Pant';
     Zh: 'Print Screen'),
    (K: 'Alt+Print Screen';
     It: 'Alt+Stamp';
     Fr: 'Alt+Impr. écran';
     Es: 'Alt+Impr Pant';
     Zh: 'Alt+Print Screen'),
    (K: '&Yes';
     It: '&Sì';
     Fr: '&Oui';
     Es: '&Sí';
     Zh: '是(&Y)'),
    (K: '&No';
     It: '&No';
     Fr: '&Non';
     Es: '&No';
     Zh: '否(&N)'),
    (K: '&OK';
     It: '&OK';
     Fr: '&OK';
     Es: '&Aceptar';
     Zh: '确定(&O)'),
    (K: 'Cancel';
     It: 'Annulla';
     Fr: 'Annuler';
     Es: 'Cancelar';
     Zh: '取消'),
    (K: '&Cancel';
     It: '&Annulla';
     Fr: '&Annuler';
     Es: '&Cancelar';
     Zh: '取消(&C)'),
    (K: '&Close';
     It: '&Chiudi';
     Fr: '&Fermer';
     Es: '&Cerrar';
     Zh: '关闭(&C)'),
    (K: '&Retry';
     It: '&Riprova';
     Fr: '&Réessayer';
     Es: '&Reintentar';
     Zh: '重试(&R)'),
    (K: 'Warning';
     It: 'Attenzione';
     Fr: 'Attention';
     Es: 'Atención';
     Zh: '警告'),
    (K: 'Error';
     It: 'Errore';
     Fr: 'Erreur';
     Es: 'Error';
     Zh: '错误'),
    (K: 'Information';
     It: 'Informazione';
     Fr: 'Information';
     Es: 'Información';
     Zh: '信息'),
    (K: 'Confirmation';
     It: 'Conferma';
     Fr: 'Confirmation';
     Es: 'Confirmación';
     Zh: '确认'),
    (K: 'the client role is disabled';
     It: 'il ruolo di operatore è disattivato';
     Fr: 'le rôle d''opérateur est désactivé';
     Es: 'el rol de operador está desactivado';
     Zh: '操作员角色已禁用'),
    (K: 'the manager is not running';
     It: 'il servizio non è attivo';
     Fr: 'le service n''est pas actif';
     Es: 'el servicio no está activo';
     Zh: '服务未运行'),
    (K: 'empty device id';
     It: 'manca l''ID del computer';
     Fr: 'l''ID de l''ordinateur manque';
     Es: 'falta el ID del equipo';
     Zh: '缺少计算机 ID'),
    (K: 'a session to this computer is already open';
     It: 'c''è già una sessione aperta con questo computer';
     Fr: 'une session est déjà ouverte avec cet ordinateur';
     Es: 'ya hay una sesión abierta con este equipo';
     Zh: '与该计算机的会话已打开'),
    (K: 'too many open sessions';
     It: 'troppe sessioni aperte';
     Fr: 'trop de sessions ouvertes';
     Es: 'demasiadas sesiones abiertas';
     Zh: '打开的会话过多'),
    (K: 'too many lookups, retry later';
     It: 'troppe ricerche, riprovare più tardi';
     Fr: 'trop de recherches, réessayez plus tard';
     Es: 'demasiadas búsquedas, inténtelo más tarde';
     Zh: '查询次数过多，请稍后重试'),
    (K: 'no company credentials';
     It: 'nessuna credenziale aziendale';
     Fr: 'aucun certificat d''entreprise';
     Es: 'sin credenciales de la empresa';
     Zh: '没有企业凭据'),
    (K: 'this computer does not accept remote sessions';
     It: 'questo computer non accetta sessioni remote';
     Fr: 'cet ordinateur n''accepte pas les sessions à distance';
     Es: 'este equipo no acepta sesiones remotas';
     Zh: '该计算机不接受远程会话'),
    (K: 'operator identity not verified';
     It: 'identità dell''operatore non verificata';
     Fr: 'identité de l''opérateur non vérifiée';
     Es: 'identidad del operador no verificada';
     Zh: '操作员身份未验证'),
    (K: 'too many sessions on this computer';
     It: 'troppe sessioni su questo computer';
     Fr: 'trop de sessions sur cet ordinateur';
     Es: 'demasiadas sesiones en este equipo';
     Zh: '该计算机上的会话过多'),
    (K: 'unattended access is not enabled on this computer';
     It: 'l''accesso non presidiato non è abilitato su quel computer';
     Fr: 'l''accès sans surveillance n''est pas activé sur cet ordinateur';
     Es: 'el acceso desatendido no está habilitado en ese equipo';
     Zh: '该计算机未启用无人值守访问'),
    (K: 'the operator is not authorized for unattended access';
     It: 'l''operatore non è autorizzato all''accesso non presidiato';
     Fr: 'l''opérateur n''est pas autorisé à l''accès sans surveillance';
     Es: 'el operador no está autorizado para el acceso desatendido';
     Zh: '操作员无权进行无人值守访问'),
    (K: 'attended sessions are disabled on this computer';
     It: 'le sessioni con approvazione sono disattivate su quel computer';
     Fr: 'les sessions avec approbation sont désactivées sur cet ordinateur';
     Es: 'las sesiones con aprobación están desactivadas en ese equipo';
     Zh: '该计算机已禁用需批准的会话'),
    (K: 'no permission can be granted';
     It: 'nessun permesso può essere concesso';
     Fr: 'aucune autorisation ne peut être accordée';
     Es: 'no se puede conceder ningún permiso';
     Zh: '无法授予任何权限'),
    (K: 'wrong access password';
     It: 'password di accesso errata';
     Fr: 'mot de passe d''accès erroné';
     Es: 'contraseña de acceso incorrecta';
     Zh: '访问密码错误'),
    (K: 'another session is controlling this computer';
     It: 'un''altra sessione sta controllando quel computer';
     Fr: 'une autre session contrôle cet ordinateur';
     Es: 'otra sesión está controlando ese equipo';
     Zh: '另一个会话正在控制该计算机'),
    (K: 'handshake timeout';
     It: 'nessuna risposta durante il collegamento';
     Fr: 'aucune réponse pendant la connexion';
     Es: 'sin respuesta durante la conexión';
     Zh: '连接握手超时'),
    (K: 'certificate revoked';
     It: 'certificato revocato';
     Fr: 'certificat révoqué';
     Es: 'certificado revocado';
     Zh: '证书已吊销'),
    (K: 'certificate expired';
     It: 'certificato scaduto';
     Fr: 'certificat expiré';
     Es: 'certificado caducado';
     Zh: '证书已过期'),
    (K: 'certificate not yet valid';
     It: 'certificato non ancora valido (controllare l''ora del computer)';
     Fr: 'certificat pas encore valable (vérifiez l''heure de l''ordinateur)';
     Es: 'certificado aún no válido (compruebe la hora del equipo)';
     Zh: '证书尚未生效（请检查计算机时间）'),
    (K: 'certificate issued by another authority';
     It: 'certificato emesso da un''altra autorità';
     Fr: 'certificat émis par une autre autorité';
     Es: 'certificado emitido por otra autoridad';
     Zh: '证书由其他机构签发'),
    (K: 'registration proof too old or clock skew';
     It: 'ora del computer diversa da quella del server';
     Fr: 'heure de l''ordinateur différente de celle du serveur';
     Es: 'hora del equipo distinta de la del servidor';
     Zh: '计算机时间与服务器时间不一致'),
    (K: 'interrupted by the local user';
     It: 'interrotta da chi usa il computer';
     Fr: 'interrompue par l''utilisateur de l''ordinateur';
     Es: 'interrumpida por quien usa el equipo';
     Zh: '被本地用户中断'),
    (K: 'nobody answered the request';
     It: 'nessuno ha risposto alla richiesta';
     Fr: 'personne n''a répondu à la demande';
     Es: 'nadie respondió a la solicitud';
     Zh: '无人响应请求'),
    (K: 'the remote computer did not answer';
     It: 'il computer remoto non ha risposto';
     Fr: 'l''ordinateur distant n''a pas répondu';
     Es: 'el equipo remoto no respondió';
     Zh: '远程计算机没有响应'),
    (K: 'application shutting down';
     It: 'programma in chiusura';
     Fr: 'fermeture du programme';
     Es: 'el programa se está cerrando';
     Zh: '程序正在关闭'),
    (K: 'screen data could not be sent';
     It: 'non è stato possibile inviare l''immagine dello schermo';
     Fr: 'impossible d''envoyer l''image de l''écran';
     Es: 'no se pudo enviar la imagen de la pantalla';
     Zh: '无法发送屏幕画面'),
    (K: 'certificate not readable';
     It: 'certificato non leggibile';
     Fr: 'certificat illisible';
     Es: 'certificado ilegible';
     Zh: '无法读取证书'),
    (K: 'automatic registration disabled on this server';
     It: 'rilascio dei certificati disattivato su questo server';
     Fr: 'délivrance des certificats désactivée sur ce serveur';
     Es: 'emisión de certificados desactivada en este servidor';
     Zh: '此服务器已禁用证书签发'),
    (K: 'request received, waiting for the approval of the administrator';
     It: 'richiesta ricevuta, in attesa dell''approvazione dell''amministratore';
     Fr: 'demande reçue, en attente de l''approbation de l''administrateur';
     Es: 'solicitud recibida, en espera de la aprobación del administrador';
     Zh: '已收到申请，等待管理员批准'),
    (K: 'request expired: send it again';
     It: 'richiesta scaduta: inviarla di nuovo';
     Fr: 'demande expirée : renvoyez-la';
     Es: 'solicitud caducada: envíela de nuevo';
     Zh: '申请已过期：请重新发送'),
    (K: 'certificate issued automatically';
     It: 'certificato rilasciato automaticamente';
     Fr: 'certificat délivré automatiquement';
     Es: 'certificado emitido automáticamente';
     Zh: '证书已自动签发'),
    (K: 'the certification authority is busy, retry';
     It: 'l''autorità di certificazione è occupata, riprovare';
     Fr: 'l''autorité de certification est occupée, réessayez';
     Es: 'la autoridad de certificación está ocupada, reinténtelo';
     Zh: '证书颁发机构忙，请重试'),
    (K: 'request not found';
     It: 'richiesta non trovata';
     Fr: 'demande introuvable';
     Es: 'solicitud no encontrada';
     Zh: '未找到申请'),
    (K: 'the operator id is required';
     It: 'l''ID dell''operatore è obbligatorio';
     Fr: 'l''ID de l''opérateur est obligatoire';
     Es: 'el ID del operador es obligatorio';
     Zh: '必须填写操作员 ID'),
    (K: 'the CA is locked';
     It: 'la CA è bloccata: aprirla con la password';
     Fr: 'la CA est verrouillée : ouvrez-la avec le mot de passe';
     Es: 'la CA está bloqueada: ábrala con la contraseña';
     Zh: 'CA 已锁定：请用密码打开'),
    (K: 'invalid public key';
     It: 'chiave pubblica non valida';
     Fr: 'clé publique non valide';
     Es: 'clave pública no válida';
     Zh: '公钥无效'),
    (K: 'validity must be 1..3650 days';
     It: 'la validità deve essere da 1 a 3650 giorni';
     Fr: 'la validité doit être de 1 à 3650 jours';
     Es: 'la validez debe ser de 1 a 3650 días';
     Zh: '有效期必须为 1 到 3650 天'),
    (K: 'invalid id';
     It: 'ID non valido';
     Fr: 'ID non valide';
     Es: 'ID no válido';
     Zh: 'ID 无效'));
