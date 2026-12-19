# Korg Remote – Manual completo

Versión {{version}}. Este manual describe todo lo que hace Korg Remote: para quien recibe asistencia, para quien la da y para quien administra el sistema. Los nombres en **negrita** de botones, pestañas y mensajes son los que el programa muestra en español.

Con prisa: usuarios §6, técnicos §7, administradores §2 y §4.

## 1. Qué es Korg Remote

Korg Remote permite al departamento de informática ver y controlar a distancia los equipos de la empresa. Todo queda en casa: los servidores son de la empresa y ningún dato pasa por servicios externos.

### 1.1 Qué hace

* **Pantalla remota**: uno o todos los monitores, con calidad y velocidad ajustables, adaptada a la ventana, a tamaño real o a pantalla completa.
* **Ratón y teclado** del equipo remoto, incluidas combinaciones como Ctrl+Alt+Supr.
* **Archivos y carpetas** en los dos sentidos, con reanudación tras una interrupción y verificación final.
* **Chat** entre quien asiste y quien es asistido.
* **Asistencia con aprobación** (contraseña y consentimiento del usuario) o **acceso desatendido** a los equipos autorizados.
* **Varias sesiones a la vez**, cada una en una pestaña.
* **Configuración automática**: un equipo nuevo solo necesita conocer el servidor.
* **Seguridad**: identidades certificadas por la empresa, sesiones cifradas de extremo a extremo, reglas de acceso firmadas, revocación inmediata, registro de los accesos.
* **Cinco idiomas**: italiano, inglés, francés, español y chino simplificado.

### 1.2 Los programas

| Programa | Dónde | Para qué sirve |
|---|---|---|
| `KorgRemote` | cada equipo | recibir y dar asistencia: es el mismo programa |
| `KorgRemoteServerConfig` | servidor | prepara e inicia el servidor, aprueba las solicitudes, revoca los certificados |
| `KorgRemoteRendezvous` | servidor | registra los equipos, hace que se encuentren, distribuye configuración, revocaciones y reglas |
| `KorgRemoteRelay` | servidor | reenvía las sesiones cuando la conexión directa no es posible |
| `KorgRemoteAdmin` | equipo del administrador | autoridad de certificación, reglas de acceso, estado del servidor, registros |
| `KorgRemoteCA` | equipo del administrador | las mismas funciones de certificación, desde la línea de comandos |
| `KorgRemoteSAS` | equipos Windows asistidos, opcional | permite Ctrl+Alt+Supr a distancia |

### 1.3 Cómo funciona

1. Cada equipo se registra en el servidor (rendezvous) con su ID, por ejemplo `KR-123-456-789`.
2. El técnico escribe el ID. El servidor pone en contacto los dos equipos.
3. Los dos equipos se conectan **directamente** (UDP o TCP). Si la red no lo permite, la sesión pasa por el relay, que solo ve datos cifrados.
4. Los dos equipos verifican sus certificados y cifran la sesión. Solo entonces el equipo asistido examina la solicitud.

### 1.4 Sistemas compatibles

| Sistema | Estado |
|---|---|
| Windows 10 y 11 (64 bits) | compatible; se compila desde el código fuente, no hay programa de instalación |
| Ubuntu 24.04+, Linux Mint 22+, Debian 13+ (amd64), sesión X11 | compatible, con paquetes `.deb` |
| Linux con Wayland | no compatible: usar una sesión X11 |
| macOS | no compatible |

## 2. Inicio rápido

1. **Servidor**: abrir `KorgRemoteServerConfig`. En [[Autorità (CA)]] pulsar [[Crea la CA aziendale]] y marcar [[Conserva la password della CA sul server (necessario per il rilascio automatico)]].
2. En [[Server]] indicar nombre y dirección, pulsar [[Salva la configurazione]] y luego [[Servizi]] → [[Avvia i servizi]].
3. **Cada equipo**: iniciar `KorgRemote`, elegir el servidor de la lista y pulsar [[Configura]].
4. **Técnico**: en [[Dai assistenza]] pulsar [[Richiedi l'abilitazione a dare assistenza]]. El administrador aprueba en el configurador, pestaña [[Richieste]].
5. **Primera sesión**: el técnico escribe el ID y la contraseña que le lee el usuario y pulsa [[Connetti]]; el usuario pulsa [[Consenti]].

## 3. Instalación

### 3.1 Windows

1. Instalar Lazarus de 64 bits y, desde su gestor de paquetes en línea, Indy 10.
2. Copiar el código fuente en una carpeta sin espacios en el nombre, por ejemplo `C:\korg`, y compilar:

@@win-build

Los programas se crean en `server\build` y `remote\build`. Si Lazarus no está en `C:\lazarus`, indicar antes la ruta de `lazbuild.exe` en la variable `LAZBUILD`.

En cada equipo copiar `KorgRemote.exe` en `C:\Program Files\KorgRemote`, una carpeta que los usuarios normales no pueden modificar. Al lado se pueden poner:

* `config.ini`, exportado por el configurador, para proponer enseguida el servidor correcto (§5.2);
* `KorgRemoteSAS.exe`, para Ctrl+Alt+Supr (§5.6);
* `libzstd.dll`, opcional: reduce los datos de la pantalla. Ponerla en **todos** los equipos, incluidos los de los técnicos, o en ninguno.

En el servidor copiar los tres programas de `server\build` en la **misma carpeta**: el configurador busca los otros dos a su lado.

### 3.2 Linux

Comprobar los paquetes e instalar el de los equipos:

@@deb-check

@@deb-client

| Paquete | Contenido |
|---|---|
| `korgremote` | el programa para recibir y dar asistencia; se inicia solo cuando cada usuario inicia sesión |
| `korgremote-admin` | `korgremote-admin`, `korgremote-server-config` y `korgremote-ca` |
| `korgremote-rendezvous` | servidor rendezvous, como servicio systemd |
| `korgremote-relay` | servidor relay, como servicio systemd |

Los programas están en `/opt/korgremote`.

### 3.3 Puertos y cortafuegos

En el **servidor** deben ser accesibles:

| Puerto | Protocolo | Uso |
|---|---|---|
| 5900 | TCP | rendezvous |
| 5901 | UDP | rendezvous, para la conexión directa |
| 5902 | TCP | relay |
| 5903 | TCP | configuración automática y certificados |
| 5904 | UDP | búsqueda del servidor en la red |

En Windows, desde un símbolo del sistema como administrador:

@@win-firewall

En los equipos no hace falta abrir puertos fijos: si la conexión directa está bloqueada, la sesión pasa por el relay.

### 3.4 Carpeta de datos

Configuración, claves, certificados y registros están en `C:\korgremote` en Windows y en `~/.config/korgremote` en Linux. Se puede elegir otra carpeta, por orden de prioridad, con `--datadir=`, con la variable `KR_DATA_DIR` o con `DataDir` en `config.ini`.

| Archivo | Contenido |
|---|---|
| `host.ini` | ajustes para recibir asistencia |
| `client.ini` | ajustes para dar asistencia, equipos recientes y guardados |
| `ca.pub` | clave pública de la autoridad de la empresa |
| `device.key`, `device.pub`, `device.krc` | clave privada, clave pública y certificado del equipo |
| `machine.secret` | secreto local que protege `device.key` |
| `operatore.key`, `operatore.krc` | clave y certificado del técnico |
| `audit-host`, `audit-client` | registros de los accesos |

> No copiar nunca `device.key` de un equipo a otro, ni siquiera dentro de una imagen de disco: dos equipos tendrían la misma identidad. En Windows `C:\korgremote` la comparten todos los usuarios del PC.

## 4. El servidor

`KorgRemoteServerConfig` lo hace todo desde una ventana. La carpeta del servidor predeterminada es `C:\korgremote\server` en Windows y `~/korgremote-server` en Linux.

### 4.1 Crear la autoridad de la empresa

La autoridad de certificación (CA) es la identidad de la empresa: firma los certificados de los equipos y de los técnicos.

1. Pestaña [[Autorità (CA)]] → [[Crea la CA aziendale]]. La contraseña debe tener al menos 10 caracteres.
2. Anotar la **huella** mostrada y comunicarla a los usuarios: sirve para reconocer el servidor verdadero.
3. Guardar en un lugar seguro una copia de la carpeta `ca` y la contraseña. Si se pierden, hay que rehacer todos los certificados.

En la misma pestaña se decide cómo emitir los certificados:

| Opción | Valores | Consejo |
|---|---|---|
| [[Computer (per ricevere assistenza):]] | [[automatico]], [[con approvazione nella scheda Richieste]], [[disattivato]] | automático |
| [[Operatori (per dare assistenza):]] | los mismos | con aprobación |
| [[Validità dei certificati (giorni): computer]] | de 1 a 3650 | 365 |

> La emisión automática exige conservar la contraseña de la CA en el archivo `ca.password` del servidor. Quien pueda leer ese archivo puede crear certificados: proteger la carpeta.

### 4.2 Pestaña Servidor

| Opción | Significado |
|---|---|
| [[Nome del server (lo vedono i computer):]] | el nombre que aparece en la lista en el primer inicio de los equipos |
| [[Indirizzo del server per i computer:]] | automática, o una dirección IP o un nombre DNS |
| [[Rendezvous: porta TCP]] | puertos TCP y UDP del rendezvous |
| [[Relay: indirizzo e porta TCP]] | vacío = la misma dirección del servidor |
| [[Configurazione automatica: porta HTTP]] | puerto HTTP y búsqueda en la red |
| [[Collegamento dei computer:]] | automática, solo TCP, o siempre a través del relay |
| [[Ricerche al minuto per operatore:]] | límite de búsquedas de equipos de cada técnico |
| [[Scadenza della registrazione (s):]] | tiempo tras el cual un equipo que no responde figura como desconectado |
| [[Conservazione dell'audit (giorni):]] | duración de los registros del servidor |

Después de cada cambio pulsar [[Salva la configurazione]].

### 4.3 Ajustes para los equipos

**Iniciales**: se aplican cuando se configura un equipo. Son [[Accettano richieste di assistenza (con approvazione dell'utente)]] y [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]].

**Inmediatos**: se aplican en pocos segundos, también a los equipos ya conectados:

* [[Avvia sempre Korg Remote all'accesso dell'utente (subito, anche sui computer già configurati)]]: ver §5.5.
* [[Risoluzione dello schermo trasmesso (%):]]: 100 es la resolución completa. Un valor menor reduce los datos en las redes lentas; los clics siguen siendo precisos.
* [[Combinazioni di tasti che gli operatori possono inviare]]: solo las marcadas aparecen en el menú [[Tasti]].

### 4.4 Solicitudes, certificados y revocación

* Pestaña [[Richieste]]: equipos y técnicos en espera. [[Approva]] pide ID, nombre, rol y validez; [[Rifiuta]] pide un motivo, que verá el solicitante.
* Pestaña [[Certificati]]: todos los certificados emitidos. [[Revoca il certificato]] tiene efecto inmediato: se cierran las sesiones de ese certificado.

### 4.5 Iniciar los servicios

En la pestaña [[Servizi]]:

* [[Avvia i servizi]] y [[Ferma i servizi]] controlan rendezvous y relay y muestran sus mensajes;
* [[Verifica la configurazione automatica]] comprueba que los equipos puedan encontrar el servidor;
* [[Esporta config.ini per i computer]] crea el archivo que se pone al lado de `KorgRemote` (§5.2).

> Los servicios iniciados desde aquí **se detienen al cerrar el configurador**.

Para tenerlos siempre activos en Windows, crear en el Programador de tareas dos tareas «al iniciar el equipo» con estos comandos:

@@win-services

### 4.6 Servicios systemd en Linux

Los paquetes `korgremote-rendezvous` y `korgremote-relay` funcionan sin privilegios, con el usuario `korgremote`. El rendezvous solo arranca cuando existe `/etc/korgremote/ca.pub`.

@@deb-server

En `rendezvous.ini` indicar en `[Relay] Host` la dirección del relay tal como la ven los equipos. Para la configuración automática poner `Enabled=1` en `[Provisioning]` (§11.3).

### 4.7 Sin ventanas

El configurador funciona también desde scripts. En Linux necesita igualmente una sesión gráfica: en un servidor que no la tenga, usar los servicios (§4.6) y `KorgRemoteCA` (§8.5).

@@srvcfg-init

## 5. Los equipos

### 5.1 Primer inicio

En el primer inicio aparece [[Korg Remote - configurazione]] con los servidores encontrados en la red.

1. Elegir el servidor de la empresa. Si no aparece, escribir su dirección.
2. Pulsar [[Configura]] y comparar la huella con la comunicada por el administrador.
3. El equipo crea su propia clave, pide el certificado y obtiene su ID. Con la emisión automática bastan unos segundos.

El certificado se renueva solo antes de caducar. Para cambiar de servidor: [[Configurazione]] → [[Cambia server aziendale]].

### 5.2 Preparar muchos equipos

Poner `config.ini` al lado del programa:

@@config-ini

Con `CaFingerprint` el equipo acepta **solo** el servidor con esa huella. `Servers` añade direcciones a la lista del primer inicio. Todas las líneas son opcionales.

Para configurar sin preguntas se usa `--server=` con la dirección, o `--server=auto` para el primer servidor encontrado.

> En Windows `--server=` puede mostrar una ventana de mensaje: no usarlo en scripts de directiva de grupo, se quedarían bloqueados.

### 5.3 Ajustes del equipo

Pestaña [[Ricevi assistenza]] → [[Configurazione]]:

| Opción | Significado |
|---|---|
| [[Nome di questo computer:]] | el nombre que ven los técnicos |
| [[Accetta richieste di assistenza (con approvazione dell'utente)]] | asistencia atendida |
| [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]] | ver §5.4 |
| [[Permetti agli operatori di inviare e ricevere file]] | si está desactivado, ningún técnico puede copiar archivos |
| [[Avvia Korg Remote all'accesso dell'utente]] | ver §5.5 |
| [[Password personale:]] | sustituye a la contraseña aleatoria; al menos 6 caracteres |
| [[FPS massimi:]] | imágenes por segundo, 60 como máximo |
| [[Timeout approvazione (s):]] | tiempo para responder a una solicitud |
| [[Finestra di riconnessione (s):]] | tiempo para reanudar una sesión tras una caída de la red |
| [[Cartella registro di audit:]] | dónde escribir los registros |
| [[Registro diagnostico dettagliato]] | más mensajes técnicos, para buscar un problema |
| [[Modalità di sviluppo NON sicura (solo laboratorio)]] | quita cifrado e identidad: nunca en la empresa |

Pulsar [[Salva e riavvia il servizio]]: las sesiones abiertas se cierran.

### 5.4 Acceso desatendido

El técnico se conecta sin contraseña y sin que nadie confirme. Hace falta que:

* el equipo lo permita (§5.3);
* el certificado del técnico tenga el rol [[Operatore]] o [[Amministratore]];
* las reglas de acceso, si existen, lo prevean (§8.2).

La sesión sigue visible en el equipo, donde se puede interrumpir.

### 5.5 Inicio automático

Korg Remote se inicia **cuando el usuario inicia sesión**, minimizado en el área de notificación. No se inicia en la pantalla de inicio de sesión. Hay tres maneras:

| Quién decide | Cómo | Para quién |
|---|---|---|
| el usuario | casilla [[Avvia Korg Remote all'accesso dell'utente]] | solo ese usuario |
| el servidor | casilla del configurador (§4.3) | cada usuario que ya haya iniciado Korg Remote al menos una vez; la casilla se vuelve gris: [[(deciso dal server aziendale)]] |
| el administrador del PC Windows | clave del Registro | todos los usuarios del PC: [[(deciso dall'amministratore del computer)]] |

La clave del Registro se crea como administrador, o con la directiva de grupo:

@@win-run

Si el servidor quita la obligación, el inicio ya activado se mantiene y la casilla vuelve a ser modificable. En Linux el paquete ya activa el inicio para todos.

### 5.6 Ctrl+Alt+Supr en Windows

Windows solo acepta Ctrl+Alt+Supr de un servicio del sistema. `KorgRemoteSAS` es ese servicio y no hace nada más: no abre puertos y no inicia Korg Remote. Se activa una vez, como administrador, con [[Attiva Ctrl+Alt+Canc]] o con:

@@sas

### 5.7 Contraseña personal desde un script

El comando vale para el usuario actual; con un valor vacío vuelve la contraseña aleatoria. En el archivo solo queda una verificación cifrada, nunca la contraseña.

@@access-password

## 6. Recibir asistencia

### 6.1 La pestaña Recibir asistencia

Un clic en el icono del área de notificación abre Korg Remote. Cerrar la ventana solo la oculta: para salir de verdad usar [[Esci]] en el menú del icono.

Arriba están las dos cosas que hay que comunicar al técnico:

* el **ID del equipo**; [[Copia ID]] lo copia;
* la **contraseña**, aleatoria y nueva en cada inicio. [[Nuova password]] la cambia enseguida. Si hay una contraseña personal, vale esa.

La contraseña sola no basta: siempre hace falta también su consentimiento.

### 6.2 Permitir o rechazar

Cuando un técnico se conecta aparece [[Korg Remote - richiesta di accesso]], con su nombre, su identidad verificada y los permisos pedidos: [[Vedere lo schermo]], [[Usare il mouse]], [[Usare la tastiera]], [[Inviare e ricevere file]].

Se puede desmarcar algún permiso y luego elegir [[Consenti]] o [[Rifiuta]]. Sin respuesta la solicitud caduca, normalmente a los 60 segundos.

> Permitir solo a quien se espera. Con el permiso de archivos el técnico puede leer y escribir todo lo que puede el usuario conectado.

### 6.3 Durante la sesión

En la pestaña [[Sessioni]]:

* [[Sospendi controllo]] quita ratón y teclado al técnico, que sigue viendo; [[Riprendi controllo]] se los devuelve;
* [[Solo visualizzazione]] quita el control hasta el final de la sesión;
* [[Interrompi sessione]] y [[Interrompi tutte]] cierran enseguida.

Abajo se lee qué archivos se están copiando. La pestaña [[Chat]] sirve para escribir a los técnicos conectados: si hay varios, todos lo leen todo. La pestaña [[Registro]] muestra los accesos realizados.

Korg Remote no registra nunca lo que se teclea.

## 7. Dar asistencia

### 7.1 Obtener la habilitación

Se hace una sola vez. En [[Dai assistenza]] pulsar [[Richiedi l'abilitazione a dare assistenza]] e indicar nombre, identificador y una contraseña de al menos 8 caracteres. La contraseña protege la clave personal en ese equipo y no se envía nunca.

Tras la aprobación del administrador la habilitación llega sola, dejando abierto Korg Remote. Antes de que caduque aparece [[Rinnova l'abilitazione]].

### 7.2 Conectarse

1. Escribir el ID, o elegirlo entre [[Recenti:]] y [[Computer salvati:]]. [[Salva ID]] da un nombre a un equipo.
2. Elegir [[Assistenza (l'utente approva)]] y escribir la contraseña mostrada en el equipo, o [[Accesso non presidiato]].
3. Con [[Solo visualizzazione]] se mira sin controlar.
4. Pulsar [[Connetti]]. La primera vez se pide la contraseña de la propia clave.

Tras 5 contraseñas incorrectas hay que esperar un minuto. Solo un técnico a la vez puede controlar un equipo; los demás pueden mirar.

### 7.3 La barra de la sesión

| Comando | Efecto |
|---|---|
| elección del monitor | un monitor o [[Tutti i monitor]] |
| [[Automatica]], [[Velocità]], [[Qualità]] | [[Velocità]] comprime más las fotos y los vídeos; las otras no pierden detalle |
| [[Adatta alla finestra]], [[Dimensione reale]] | la segunda es la mejor para textos pequeños |
| [[Mouse]], [[Tastiera]] | activan o desactivan el propio control |
| [[Pausa]] | suspende ratón y teclado; la imagen continúa |
| [[Aggiorna]] | vuelve a dibujar toda la pantalla |
| [[Schermo intero]] | también con Ctrl+Alt+Intro |
| [[File]], [[Tasti]], [[Chat]] | ver §7.4, §7.5 y §7.6 |
| [[Disconnetti]] | cierra la sesión |

Para salir de la pantalla completa llevar el ratón al borde superior: aparece una barra con el botón de salida. También vale de nuevo Ctrl+Alt+Intro.

La línea de estado muestra el tipo de conexión, el retardo (RTT), las imágenes por segundo, la cantidad de datos y los permisos concedidos.

### 7.4 Archivos

La forma más rápida es **arrastrar** archivos y carpetas sobre la imagen: llegan al escritorio del equipo remoto. Para elegir las carpetas, o para recibir, pulsar [[File]]: a la izquierda está [[Questo computer]], a la derecha el remoto.

1. Abrir las dos carpetas. [[Risorse]] lleva al escritorio, a los documentos y a los discos.
2. Seleccionar uno o más archivos o carpetas.
3. Pulsar [[Invia]] o [[Ricevi]].

Si un nombre ya existe se elige entre [[Mantieni entrambi]], [[Sostituisci]] y [[Salta]]: nada se sobrescribe sin preguntar. Las copias continúan aunque se cierre la ventana y se reanudan solas tras una breve caída de la red. Un archivo aparece con su nombre solo cuando ha llegado entero y se ha verificado.

Si [[File]] está desactivado, falta el permiso en al menos uno de estos puntos: certificado, reglas, consentimiento del usuario, ajustes del equipo. O bien en el otro equipo hay una versión anterior a la 0.13.0.

### 7.5 Combinaciones de teclas

[[Tasti]] envía al equipo remoto combinaciones que el propio equipo se quedaría: Ctrl+Alt+Supr, Ctrl+Mayús+Esc, Alt+Tab, Win+R, Win+L, Impr Pant y otras. La lista la decide el servidor y hace falta el permiso del teclado.

> En Windows la pantalla de seguridad (Ctrl+Alt+Supr) y la de bloqueo (Win+L) **no se ven** ni se controlan a distancia: debe continuar una persona delante del equipo. Para el Administrador de tareas usar Ctrl+Mayús+Esc.

### 7.6 Chat

[[Chat]] abre el panel de mensajes junto a la imagen. Se abre solo cuando la persona asistida escribe.

### 7.7 Si la red se cae

La sesión intenta reanudarse sola, normalmente durante 60 segundos. En el equipo remoto ninguna tecla queda pulsada.

## 8. Administración

### 8.1 La consola KorgRemoteAdmin

Sirve para lo que el configurador no hace, sobre todo las reglas de acceso. Puede abrir la misma CA que el configurador: la carpeta `ca` dentro de la del servidor.

| Pestaña | Funciones |
|---|---|
| [[Autorità]] | [[Apri (password)]], [[Crea nuova CA]] |
| [[Computer]] | lista de los certificados, [[Certifica computer (device.pub)]], [[Revoca]] |
| [[Operatori]] | lista, [[Genera chiave operatore]], [[Certifica operatore]], [[Revoca]] |
| [[Policy]] | reglas de acceso (§8.2) |
| [[Pubblicazione]] | [[Genera lista di revoca]], [[Pubblica revoca e policy]] |
| [[Server]] | equipos conectados, versiones, estadísticas del relay, registro del servidor |
| [[Registri]] | [[Apri file di audit]] de uno o varios equipos, con filtro |

### 8.2 Reglas de acceso

Sin reglas deciden el certificado y los ajustes del equipo. En cuanto se publican reglas, **lo que ninguna regla permite está prohibido**.

Cada regla dice: qué equipo (ID, o `*` para todos), qué técnico (ID, `role:operator` para un rol, o `*`), qué permisos, y si vale para la asistencia atendida, para el acceso desatendido o para ambos.

1. Pestaña [[Policy]] → [[Aggiungi regola]], rellenar la fila y luego [[Firma la policy]].
2. Pestaña [[Pubblicazione]]: indicar la carpeta `publish` del servidor y pulsar [[Pubblica revoca e policy]].

Los equipos conectados la reciben en pocos segundos y la conservan.

> Las reglas escritas antes de la 0.13.0 no contienen el permiso de archivos y por tanto lo niegan: añadirlo, firmar y publicar de nuevo.

### 8.3 Roles

| Rol | Puede |
|---|---|
| [[Visualizzatore]] | solo ver, con aprobación |
| [[Operatore]] | ver, controlar, copiar archivos, acceder sin aprobación donde esté permitido |
| [[Amministratore]] | lo mismo que el operador; sirve para distinguir a las personas en las reglas |

### 8.4 Revocar

Desde el configurador basta [[Revoca il certificato]]. Desde la consola: [[Revoca]], luego [[Genera lista di revoca]] y [[Pubblica revoca e policy]]. La validez en días que pide la consola es solo un recordatorio: una lista publicada sigue en vigor hasta que llega otra más reciente.

### 8.5 Línea de comandos

Las contraseñas se leen de `KR_CA_PASSWORD` y `KR_KEY_PASSWORD`; si no, se piden.

@@ca-cli

El archivo de reglas tiene una línea por regla: equipo, técnico, permisos, modos.

@@rules

## 9. Seguridad

* **Identidad**: cada equipo y cada técnico tiene una clave privada que no sale nunca de su equipo, y un certificado firmado por la empresa. El ID de un equipo deriva de su clave: nadie puede usar el ID de otro.
* **Cifrado de extremo a extremo**: X25519 y Ed25519 para claves y firmas, AES-256 con HMAC-SHA256 para los datos. Claves nuevas en cada sesión. Servidor y relay no pueden leer pantalla, teclas, archivos ni chat.
* **Permisos**: solo vale lo que conceden a la vez certificado, rol, reglas, ajustes del equipo y consentimiento del usuario.
* **Revocación**: cierra las sesiones en curso en pocos segundos.
* **Contraseñas**: protegidas con Argon2id, nunca guardadas en claro. La excepción es `ca.password`, si se elige la emisión automática.
* **Primera conexión**: la configuración inicial viaja sin cifrar. Comparar la huella, o hacerla obligatoria con `CaFingerprint`.
* **Antivirus**: Korg Remote no analiza los archivos recibidos; lo hace el del sistema.
* El código criptográfico no ha tenido una revisión externa: se aconseja antes de un uso crítico.

Hay que proteger siempre: la carpeta `ca`, su contraseña y la carpeta del servidor.

## 10. Registros (auditoría)

Cada equipo escribe un archivo al día, por ejemplo `audit-2026-12-17.jsonl`, en `audit-host` (asistencia recibida) y `audit-client` (asistencia dada). También el rendezvous tiene el suyo, en la carpeta `status`.

Contienen: quién, cuándo, desde qué equipo, permisos, resultado y motivo, archivos copiados (ruta y tamaño), combinaciones enviadas. **Nunca** contienen lo que se teclea, las imágenes ni el contenido de los archivos o del chat.

Se leen con [[Mostra registro di audit]], se exportan con [[Esporta audit (CSV)]] y se consultan juntos en la consola, pestaña [[Registri]]. Las horas son UTC y los textos están en inglés, iguales para toda la empresa.

## 11. Archivos de configuración

Normalmente no hace falta tocarlos: los escriben los programas. Los valores entre paréntesis son los admitidos.

### 11.1 host.ini y client.ini

| Opción | Predeterminado | Significado |
|---|---|---|
| `[Server] RendezvousHost` | – | dirección del servidor |
| `[Server] RendezvousTcpPort` | 5900 | puerto TCP |
| `[Server] RendezvousUdpPort` | 5901 | puerto UDP |
| `[Server] Transport` | auto | conexión (auto, tcp, relay) |
| `[Host] AllowAttended` | 1 | asistencia con aprobación |
| `[Host] AllowUnattended` | 0 | acceso desatendido |
| `[Host] AllowFileTransfer` | 1 | copia de archivos |
| `[Session] ApprovalTimeoutSec` | 60 | tiempo para responder (5–600) |
| `[Session] ReconnectWindowSec` | 60 | tiempo para reconectarse (0–3600) |
| `[Session] MaxSessions` | 8 | sesiones a la vez (1–64) |
| `[Session] MaxControllingSessions` | 1 | técnicos que controlan a la vez |
| `[Screen] QualityProfile` | auto | calidad (auto, speed, quality) |
| `[Screen] MaxFps` | 30 | imágenes por segundo (1–60) |
| `[Security] CaPublicKey` | – | clave pública de la CA |
| `[Security] Certificate` | – | certificado del equipo o del técnico |
| `[Security] PrivateKey` | – | clave del técnico, solo `client.ini` |
| `[Security] RevocationList` | – | lista de revocación, opcional |
| `[Log] Directory` | carpeta de datos | carpeta de los registros |
| `[Log] AuditRetentionDays` | 180 | días de conservación (1–3650) |
| `[Log] Diagnostic` | 0 | mensajes técnicos detallados |

Las rutas relativas parten de la carpeta de datos. En Linux los archivos modelo de la empresa en `/etc/korgremote` se copian en el primer inicio de cada usuario.

### 11.2 config.ini

| Opción | Significado |
|---|---|
| `DataDir` | carpeta de datos; admite variables como `%LOCALAPPDATA%` |
| `Servers` | servidores que proponer en el primer inicio |
| `CaFingerprint` | única huella aceptada |

### 11.3 rendezvous.ini

| Opción | Predeterminado | Significado |
|---|---|---|
| `[Rendezvous] TcpPort`, `UdpPort` | 5900, 5901 | puertos |
| `[Relay] Host`, `Port` | –, 5902 | relay, tal como lo alcanzan los equipos |
| `[Security] CaPublicKey` | – | clave pública de la CA |
| `[Security] PublishDirectory` | – | carpeta de revocaciones y reglas |
| `[Screen] ScalePercent` | 100 | resolución transmitida (10–100) ★ |
| `[Keyboard] Shortcuts` | todas | combinaciones admitidas; vacío = ninguna ★ |
| `[Computers] Autostart` | 0 | inicio obligatorio al iniciar sesión ★ |
| `[Limits] MaxLookupsPerMinute` | 30 | búsquedas por técnico; 0 = sin límite |
| `[Limits] ClientTtlSeconds` | 120 | caducidad del registro del equipo (10–3600) |
| `[Status] Directory` | – | estado y registros |
| `[Status] AuditRetentionDays` | 365 | días de conservación |
| `[Provisioning] Enabled` | 0 | configuración automática; el configurador la activa |
| `[Provisioning] ServerName`, `PublicHost` | – | nombre y dirección mostrados a los equipos |
| `[Provisioning] Port`, `DiscoveryPort` | 5903, 5904 | HTTP y búsqueda; 0 = sin búsqueda |
| `[Provisioning] Transport` | auto | conexión de los equipos |
| `[Provisioning] HostAllowAttended`, `HostAllowUnattended` | 1, 0 | ajustes iniciales de los equipos |
| `[Enrollment] Devices`, `Operators` | auto, manual | emisión de certificados (auto, manual, off) |
| `[Enrollment] CaDirectory`, `CaPasswordFile` | – | necesarios para la emisión automática |
| `[Enrollment] DeviceDays`, `OperatorDays` | 365 | validez de los certificados |
| `[Enrollment] OperatorRole` | 1 | rol automático (0 observador, 1 operador, 2 administrador) |
| `[Enrollment] MaxRequestsPerMinute` | 20 | solicitudes por dirección |

★ se vuelve a leer con el servidor en marcha; para las demás opciones reiniciar los servicios.

Nombres para `Shortcuts`, separados por comas: `ctrl-alt-del`, `ctrl-shift-esc`, `ctrl-esc`, `alt-tab`, `alt-f4`, `alt-f2`, `win`, `win-d`, `win-e`, `win-r`, `win-l`, `win-tab`, `print-screen`, `alt-print-screen`.

### 11.4 relay.ini

| Opción | Predeterminado | Significado |
|---|---|---|
| `[Relay] TcpPort` | 5902 | puerto |
| `[Limits] MaxPairings` | 4096 | sesiones a la vez |
| `[Limits] MaxBytesPerSecondPerPairing` | 0 | límite de ancho de banda por sesión y sentido; 0 = ninguno |
| `[Status] Directory` | – | carpeta de `relay.json` |
| `[Status] StatsIntervalSec` | 60 | cada cuánto se escriben las estadísticas |

## 12. Opciones y variables

### 12.1 KorgRemote

@@connect

| Opción | Efecto |
|---|---|
| `--minimized` | se inicia en el área de notificación, sin ventana |
| `--server=` | configura desde el servidor indicado, o `auto` |
| `--connect=` | se conecta enseguida a un ID |
| `--unattended`, `--viewonly` | con `--connect=`: sin aprobación, solo ver |
| `--no-host` | solo dar asistencia |
| `--no-setup`, `--no-splash` | sin configuración inicial, sin pantalla de inicio |
| `--datadir=` | carpeta de datos |
| `--host-config=`, `--client-config=` | otros archivos de configuración |
| `--set-access-password` | establece la contraseña personal (§5.7) |
| `--lang=` | idioma: `it`, `en`, `fr`, `es`, `zh` |

### 12.2 KorgRemoteServerConfig

| Opción | Efecto |
|---|---|
| `--dir=` | carpeta del servidor |
| `--init` | crea la CA y la configuración |
| `--list`, `--approve-all` | muestra o aprueba las solicitudes en espera |
| `--server-name=`, `--public-host=`, `--relay-host=` | nombre y direcciones |
| `--rdv-tcp=`, `--rdv-udp=`, `--relay-port=`, `--prov-port=`, `--disc-port=` | puertos |
| `--devices=`, `--operators=` | emisión: `auto`, `manual`, `off` |
| `--unattended=`, `--autostart=` | 0 o 1 |
| `--screen-scale=`, `--shortcuts=` | resolución transmitida, combinaciones admitidas |
| `--store-password` | conserva la contraseña de la CA |

`KorgRemoteRendezvous` y `KorgRemoteRelay` aceptan `--config=` y `--credits`.

### 12.3 Variables de entorno

| Variable | Uso |
|---|---|
| `KR_DATA_DIR` | carpeta de datos |
| `KR_LANG` | idioma |
| `KR_CA_PASSWORD` | contraseña de la CA, para los scripts |
| `KR_KEY_PASSWORD` | contraseña de la clave del técnico |
| `KR_ACCESS_PASSWORD` | contraseña de acceso |

### 12.4 Idioma

Korg Remote usa el idioma del sistema, o el inglés si no es uno de los cinco. Se cambia en la pestaña [[Crediti]] y vale desde el reinicio, que se propone enseguida. La elección es de cada persona: técnico y usuario pueden usar idiomas distintos.

## 13. Resolver problemas

### 13.1 Mensajes de cierre

| Mensaje | Qué hacer |
|---|---|
| [[computer non in linea o ID errato]] | comprobar el ID; verificar que Korg Remote esté iniciado en el otro equipo |
| [[password di accesso errata]] | pedir que lean de nuevo la contraseña: cambia en cada inicio; tras 5 errores esperar un minuto |
| [[rifiutata dall'utente]] | el usuario ha elegido rechazar |
| [[nessuna risposta alla richiesta]] | el usuario no ha respondido a tiempo |
| [[non consentita dalle regole]] | las reglas, el rol o los ajustes del equipo no permiten este acceso |
| [[computer occupato]] | otro técnico ya está controlando y solo se puede mirar; o hay demasiadas sesiones abiertas |
| [[interrotta dall'utente del computer]] | el usuario ha cerrado la sesión |
| [[credenziale revocata]], [[credenziale scaduta]] | pedir un nuevo certificado al administrador |
| [[versione incompatibile]] | actualizar el programa más antiguo |
| [[il computer remoto non risponde]] | equipo apagado, suspendido o desconectado de la red |
| [[errore di sicurezza]] | identidad no verificable: no insistir y avisar al administrador |

### 13.2 Problemas frecuentes

| Problema | Solución |
|---|---|
| ningún servidor en la lista del primer inicio | escribir la dirección a mano; comprobar el cortafuegos (UDP 5904, TCP 5903) y que los servicios estén iniciados |
| todo se detiene al cerrar el configurador | es lo previsto: ver §4.5 |
| certificado en espera | aprobarlo en [[Richieste]], o activar la emisión automática |
| pantalla lenta | elegir [[Velocità]], reducir la resolución transmitida, en Windows poner `libzstd.dll` en todos los equipos (§3.1) |
| textos poco legibles | elegir [[Dimensione reale]] y volver a poner la resolución a 100 |
| Ctrl+Alt+Supr no funciona | activar el servicio en el equipo asistido (§5.6) |
| no se ven las ventanas de administración o la pantalla de bloqueo | límite de Windows: debe actuar una persona presente (§15) |
| [[Korg Remote è già in esecuzione (icona nell'area di notifica).]] | abrirlo desde el icono |
| la configuración no se guarda en un PC compartido | faltan permisos en `C:\korgremote`: corregirlos, o usar `%LOCALAPPDATA%` en `DataDir` |
| en Linux no se ve la pantalla | la sesión es Wayland: iniciar sesión con X11 |

## 14. Actualizar, guardar copias, eliminar

* **Actualizar**: primero el servidor, luego los equipos asistidos y por último los técnicos. Ajustes, claves y certificados se mantienen. En Windows cerrar Korg Remote, sustituir los programas y volver a iniciar.
* **Guardar copias**: la carpeta del servidor, con `ca` y su contraseña. Los demás equipos no necesitan copia: pueden pedir un nuevo certificado, con un nuevo ID.
* **Eliminar en Windows**: si está instalado, `KorgRemoteSAS --uninstall`; quitar el inicio automático; borrar los programas y `C:\korgremote`.
* **Eliminar en Linux**: `sudo apt remove korgremote`. Las carpetas de datos se mantienen y se borran a mano.

Cuando se retira un equipo o un técnico deja la empresa, revocar su certificado (§8.4).

## 15. Límites

* En Windows no se ven ni se controlan la pantalla de inicio de sesión, la de bloqueo, la de seguridad y las confirmaciones del administrador (UAC).
* No hay programa de instalación para Windows, ni un servicio de Windows para el servidor.
* El portapapeles (copiar y pegar) no se comparte entre los dos equipos; el sonido no se transmite.
* Wayland y macOS no son compatibles.
* En Windows las claves están protegidas por los permisos de los archivos, no por el sistema (DPAPI).
* La conexión de los equipos al rendezvous no está cifrada: se pueden observar ID y direcciones IP, nunca el contenido de las sesiones.

## 16. Créditos y licencia

Korg Remote ha sido realizado por **Sammarco Francesco** (francesco.sammarco@gmail.com). Es software de código abierto con licencia MIT (archivo `LICENSE`), entregado «tal cual», sin garantías de ningún tipo: quien lo usa lo hace bajo su propia responsabilidad.

Bibliotecas de terceros: CryptoLib4Pascal, HashLib4Pascal y SimpleBaseLib4Pascal (Ugochukwu Mmaduekwe, licencia MIT), Indy, Free Pascal y Lazarus.
