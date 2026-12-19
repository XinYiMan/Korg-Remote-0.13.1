# Korg Remote – 完整手册

版本 {{version}}。本手册介绍 Korg Remote 的全部功能，面向接受协助的人、提供协助的人和系统管理员。**粗体**的按钮、选项卡和消息名称与程序中文界面显示的一致。

快速查阅：用户见 §6，技术人员见 §7，管理员见 §2 和 §4。

## 1. Korg Remote 是什么

Korg Remote 让 IT 部门可以远程查看和控制公司的计算机。一切都在公司内部：服务器归公司所有，数据不经过任何外部服务。

### 1.1 功能

* **远程屏幕**：显示一个或所有显示器，质量和速度可调，可适应窗口、按实际大小或全屏显示。
* **鼠标和键盘**：控制远程计算机，包括 Ctrl+Alt+Del 等组合键。
* **文件和文件夹**：双向传输，中断后可续传，完成后校验。
* **聊天**：提供协助的人与接受协助的人之间互发消息。
* **需批准的协助**（密码加用户同意），或对已授权计算机的**无人值守访问**。
* **同时打开多个会话**，每个会话一个选项卡。
* **自动配置**：新计算机只需知道服务器。
* **安全**：身份由公司认证，会话端到端加密，访问规则经过签名，吊销立即生效，访问有记录。
* **五种语言**：意大利语、英语、法语、西班牙语和简体中文。

### 1.2 各个程序

| 程序 | 位置 | 用途 |
|---|---|---|
| `KorgRemote` | 每台计算机 | 接受和提供协助，是同一个程序 |
| `KorgRemoteServerConfig` | 服务器 | 准备并启动服务器，批准申请，吊销证书 |
| `KorgRemoteRendezvous` | 服务器 | 登记计算机，让它们互相找到，分发配置、吊销信息和规则 |
| `KorgRemoteRelay` | 服务器 | 无法直接连接时转发会话 |
| `KorgRemoteAdmin` | 管理员的计算机 | 证书颁发机构、访问规则、服务器状态、日志 |
| `KorgRemoteCA` | 管理员的计算机 | 同样的证书功能，通过命令行使用 |
| `KorgRemoteSAS` | 被协助的 Windows 计算机，可选 | 允许远程发送 Ctrl+Alt+Del |

### 1.3 工作原理

1. 每台计算机用自己的 ID 在服务器（rendezvous）上登记，例如 `KR-123-456-789`。
2. 技术人员输入 ID，服务器让两台计算机建立联系。
3. 两台计算机**直接**连接（UDP 或 TCP）。如果网络不允许，会话经过 relay，它只能看到加密数据。
4. 两台计算机互相验证证书并加密会话，之后被协助的计算机才会处理请求。

### 1.4 支持的系统

| 系统 | 状态 |
|---|---|
| Windows 10 和 11（64 位） | 支持；需从源代码编译，没有安装程序 |
| Ubuntu 24.04+、Linux Mint 22+、Debian 13+（amd64），X11 会话 | 支持，提供 `.deb` 软件包 |
| 使用 Wayland 的 Linux | 不支持：请使用 X11 会话 |
| macOS | 不支持 |

## 2. 快速入门

1. **服务器**：打开 `KorgRemoteServerConfig`。在 [[Autorità (CA)]] 中点击 [[Crea la CA aziendale]]，并勾选 [[Conserva la password della CA sul server (necessario per il rilascio automatico)]]。
2. 在 [[Server]] 中填写名称和地址，点击 [[Salva la configurazione]]，然后 [[Servizi]] → [[Avvia i servizi]]。
3. **每台计算机**：启动 `KorgRemote`，从列表中选择服务器，点击 [[Configura]]。
4. **技术人员**：在 [[Dai assistenza]] 中点击 [[Richiedi l'abilitazione a dare assistenza]]。管理员在配置程序的 [[Richieste]] 选项卡中批准。
5. **第一次会话**：技术人员输入用户念出的 ID 和密码，点击 [[Connetti]]；用户点击 [[Consenti]]。

## 3. 安装

### 3.1 Windows

1. 安装 64 位 Lazarus，并在其在线软件包管理器中安装 Indy 10。
2. 把源代码复制到名称不含空格的文件夹，例如 `C:\korg`，然后编译：

@@win-build

程序生成在 `server\build` 和 `remote\build` 中。如果 Lazarus 不在 `C:\lazarus`，请先把 `lazbuild.exe` 的路径写入变量 `LAZBUILD`。

在每台计算机上，把 `KorgRemote.exe` 复制到 `C:\Program Files\KorgRemote`，普通用户无法修改这个文件夹。旁边可以放：

* `config.ini`：由配置程序导出，可直接列出正确的服务器（§5.2）；
* `KorgRemoteSAS.exe`：用于 Ctrl+Alt+Del（§5.6）；
* `libzstd.dll`：可选，可减少屏幕数据。请放到**所有**计算机上（包括技术人员的计算机），或者都不放。

在服务器上，把 `server\build` 中的三个程序复制到**同一文件夹**：配置程序会在自己旁边查找另外两个。

### 3.2 Linux

检查软件包，并安装供计算机使用的软件包：

@@deb-check

@@deb-client

| 软件包 | 内容 |
|---|---|
| `korgremote` | 接受和提供协助的程序；每个用户登录时自动启动 |
| `korgremote-admin` | `korgremote-admin`、`korgremote-server-config` 和 `korgremote-ca` |
| `korgremote-rendezvous` | rendezvous 服务器，作为 systemd 服务运行 |
| `korgremote-relay` | relay 服务器，作为 systemd 服务运行 |

程序位于 `/opt/korgremote`。

### 3.3 端口和防火墙

**服务器**上必须可以访问以下端口：

| 端口 | 协议 | 用途 |
|---|---|---|
| 5900 | TCP | rendezvous |
| 5901 | UDP | rendezvous，用于直接连接 |
| 5902 | TCP | relay |
| 5903 | TCP | 自动配置和证书 |
| 5904 | UDP | 在网络中查找服务器 |

在 Windows 上，以管理员身份打开命令提示符：

@@win-firewall

各台计算机不需要开放固定端口：如果直接连接被阻止，会话会经过 relay。

### 3.4 数据文件夹

配置、密钥、证书和日志在 Windows 上位于 `C:\korgremote`，在 Linux 上位于 `~/.config/korgremote`。可以选择其他文件夹，优先顺序为：`--datadir=`、变量 `KR_DATA_DIR`、`config.ini` 中的 `DataDir`。

| 文件 | 内容 |
|---|---|
| `host.ini` | 接受协助的设置 |
| `client.ini` | 提供协助的设置，最近使用和已保存的计算机 |
| `ca.pub` | 公司颁发机构的公钥 |
| `device.key`、`device.pub`、`device.krc` | 计算机的私钥、公钥和证书 |
| `machine.secret` | 保护 `device.key` 的本地秘密 |
| `operatore.key`、`operatore.krc` | 技术人员的密钥和证书 |
| `audit-host`、`audit-client` | 访问日志 |

> 切勿把 `device.key` 从一台计算机复制到另一台，也不要包含在磁盘映像中：否则两台计算机会有相同的身份。在 Windows 上，`C:\korgremote` 由该电脑的所有用户共用。

## 4. 服务器

`KorgRemoteServerConfig` 在一个窗口中完成所有工作。默认的服务器文件夹在 Windows 上是 `C:\korgremote\server`，在 Linux 上是 `~/korgremote-server`。

### 4.1 创建公司颁发机构

证书颁发机构（CA）代表公司的身份：它为计算机和技术人员签发证书。

1. [[Autorità (CA)]] 选项卡 → [[Crea la CA aziendale]]。密码至少 10 个字符。
2. 记下显示的**指纹**并告知用户：用它可以识别真正的服务器。
3. 把 `ca` 文件夹的副本和密码保存在安全的地方。如果丢失，所有证书都必须重新签发。

在同一选项卡中决定如何签发证书：

| 项目 | 选项 | 建议 |
|---|---|---|
| [[Computer (per ricevere assistenza):]] | [[automatico]]、[[con approvazione nella scheda Richieste]]、[[disattivato]] | 自动 |
| [[Operatori (per dare assistenza):]] | 同上 | 需批准 |
| [[Validità dei certificati (giorni): computer]] | 1 到 3650 | 365 |

> 自动签发需要把 CA 密码保存在服务器的 `ca.password` 文件中。能读取该文件的人就能创建证书：请保护好这个文件夹。

### 4.2 服务器选项卡

| 项目 | 含义 |
|---|---|
| [[Nome del server (lo vedono i computer):]] | 计算机首次启动时列表中显示的名称 |
| [[Indirizzo del server per i computer:]] | 自动，或 IP 地址或 DNS 名称 |
| [[Rendezvous: porta TCP]] | rendezvous 的 TCP 和 UDP 端口 |
| [[Relay: indirizzo e porta TCP]] | 留空 = 与服务器地址相同 |
| [[Configurazione automatica: porta HTTP]] | HTTP 端口和网络查找 |
| [[Collegamento dei computer:]] | 自动、仅 TCP，或始终经过 relay |
| [[Ricerche al minuto per operatore:]] | 每个技术人员查找计算机的次数限制 |
| [[Scadenza della registrazione (s):]] | 计算机多久没有响应即视为已断开 |
| [[Conservazione dell'audit (giorni):]] | 服务器日志的保存时间 |

每次修改后点击 [[Salva la configurazione]]。

### 4.3 针对计算机的设置

**初始设置**：在配置计算机时生效，包括 [[Accettano richieste di assistenza (con approvazione dell'utente)]] 和 [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]]。

**即时设置**：几秒钟内生效，对已连接的计算机也有效：

* [[Avvia sempre Korg Remote all'accesso dell'utente (subito, anche sui computer già configurati)]]：见 §5.5。
* [[Risoluzione dello schermo trasmesso (%):]]：100 为完整分辨率。较低的值可减少慢速网络上的数据量，点击位置仍然准确。
* [[Combinazioni di tasti che gli operatori possono inviare]]：只有勾选的组合键会出现在 [[Tasti]] 菜单中。

### 4.4 申请、证书和吊销

* [[Richieste]] 选项卡：等待中的计算机和技术人员。[[Approva]] 会询问 ID、名称、角色和有效期；[[Rifiuta]] 会询问原因，申请人可以看到。
* [[Certificati]] 选项卡：所有已签发的证书。[[Revoca il certificato]] 立即生效：使用该证书的会话会被关闭。

### 4.5 启动服务

在 [[Servizi]] 选项卡中：

* [[Avvia i servizi]] 和 [[Ferma i servizi]] 控制 rendezvous 和 relay，并显示它们的消息；
* [[Verifica la configurazione automatica]] 检查计算机能否找到服务器；
* [[Esporta config.ini per i computer]] 生成放在 `KorgRemote` 旁边的文件（§5.2）。

> 从这里启动的服务**在关闭配置程序时会停止**。

要在 Windows 上始终运行服务，请在任务计划程序中创建两个“计算机启动时”触发的任务，使用以下命令：

@@win-services

### 4.6 Linux 上的 systemd 服务

软件包 `korgremote-rendezvous` 和 `korgremote-relay` 以用户 `korgremote` 运行，没有特权。只有存在 `/etc/korgremote/ca.pub` 时 rendezvous 才会启动。

@@deb-server

在 `rendezvous.ini` 的 `[Relay] Host` 中填写计算机所看到的 relay 地址。要使用自动配置，请在 `[Provisioning]` 中设置 `Enabled=1`（§11.3）。

### 4.7 不使用窗口

配置程序也可以在脚本中使用。在 Linux 上仍需要图形会话：如果服务器没有图形会话，请使用服务（§4.6）和 `KorgRemoteCA`（§8.5）。

@@srvcfg-init

## 5. 计算机

### 5.1 首次启动

首次启动时出现 [[Korg Remote - configurazione]]，列出在网络中找到的服务器。

1. 选择公司的服务器。如果没有显示，请输入其地址。
2. 点击 [[Configura]]，并把指纹与管理员告知的进行比较。
3. 计算机创建自己的密钥，申请证书并获得 ID。使用自动签发时只需几秒钟。

证书在到期前会自动续期。要更换服务器：[[Configurazione]] → [[Cambia server aziendale]]。

### 5.2 准备大量计算机

把 `config.ini` 放在程序旁边：

@@config-ini

设置 `CaFingerprint` 后，计算机**只**接受具有该指纹的服务器。`Servers` 为首次启动的列表添加地址。所有行都是可选的。

要在不提问的情况下完成配置，请使用 `--server=` 加地址，或使用 `--server=auto` 选择找到的第一个服务器。

> 在 Windows 上，`--server=` 可能会显示消息窗口：不要在组策略脚本中使用，否则脚本会卡住。

### 5.3 计算机的设置

[[Ricevi assistenza]] 选项卡 → [[Configurazione]]：

| 项目 | 含义 |
|---|---|
| [[Nome di questo computer:]] | 技术人员看到的名称 |
| [[Accetta richieste di assistenza (con approvazione dell'utente)]] | 有人值守的协助 |
| [[Accesso non presidiato (senza approvazione, solo operatori autorizzati)]] | 见 §5.4 |
| [[Permetti agli operatori di inviare e ricevere file]] | 关闭后，任何技术人员都不能复制文件 |
| [[Avvia Korg Remote all'accesso dell'utente]] | 见 §5.5 |
| [[Password personale:]] | 代替随机密码；至少 6 个字符 |
| [[FPS massimi:]] | 每秒图像数，最多 60 |
| [[Timeout approvazione (s):]] | 回应请求的时间 |
| [[Finestra di riconnessione (s):]] | 网络中断后恢复会话的时间 |
| [[Cartella registro di audit:]] | 日志的写入位置 |
| [[Registro diagnostico dettagliato]] | 更多技术消息，用于查找问题 |
| [[Modalità di sviluppo NON sicura (solo laboratorio)]] | 取消加密和身份验证：公司中绝不可使用 |

点击 [[Salva e riavvia il servizio]]：打开的会话会被关闭。

### 5.4 无人值守访问

技术人员无需密码，也无需任何人确认即可连接。条件是：

* 计算机允许这样做（§5.3）；
* 技术人员证书的角色为 [[Operatore]] 或 [[Amministratore]]；
* 如果有访问规则，规则允许这样做（§8.2）。

会话在计算机上始终可见，也可以在那里中断。

### 5.5 自动启动

Korg Remote 在**用户登录时**启动，并最小化到通知区域。在登录屏幕上不会启动。有三种方式：

| 由谁决定 | 方法 | 适用于 |
|---|---|---|
| 用户 | 选项 [[Avvia Korg Remote all'accesso dell'utente]] | 仅该用户 |
| 服务器 | 配置程序中的选项（§4.3） | 至少启动过一次 Korg Remote 的每个用户；该选项变为灰色：[[(deciso dal server aziendale)]] |
| Windows 电脑的管理员 | 注册表项 | 该电脑的所有用户：[[(deciso dall'amministratore del computer)]] |

注册表项需以管理员身份设置，或通过组策略设置：

@@win-run

如果服务器取消强制要求，已启用的自动启动会保留，该选项可以重新修改。在 Linux 上，软件包已为所有用户启用自动启动。

### 5.6 Windows 上的 Ctrl+Alt+Del

Windows 只接受由系统服务发出的 Ctrl+Alt+Del。`KorgRemoteSAS` 就是这个服务，除此之外什么也不做：不打开端口，也不启动 Korg Remote。以管理员身份启用一次即可，使用 [[Attiva Ctrl+Alt+Canc]] 或：

@@sas

### 5.7 用脚本设置个人密码

该命令对当前用户有效；值为空时恢复随机密码。文件中只保存加密的校验值，绝不保存密码本身。

@@access-password

## 6. 接受协助

### 6.1 接受协助选项卡

点击通知区域的图标可打开 Korg Remote。关闭窗口只是将其隐藏：要真正退出，请使用图标菜单中的 [[Esci]]。

顶部是需要告诉技术人员的两项信息：

* **计算机的 ID**；[[Copia ID]] 可复制它；
* **密码**：随机生成，每次启动都会更换。[[Nuova password]] 可立即更换。如果设置了个人密码，则使用个人密码。

仅有密码是不够的：始终还需要您的同意。

### 6.2 允许或拒绝

技术人员连接时会出现 [[Korg Remote - richiesta di accesso]]，显示其姓名、已验证的身份和请求的权限：[[Vedere lo schermo]]、[[Usare il mouse]]、[[Usare la tastiera]]、[[Inviare e ricevere file]]。

可以取消勾选某些权限，然后选择 [[Consenti]] 或 [[Rifiuta]]。如果没有回应，请求会过期，通常为 60 秒。

> 只允许您正在等待的人。有了文件权限，技术人员可以读写已登录用户能访问的所有内容。

### 6.3 会话期间

在 [[Sessioni]] 选项卡中：

* [[Sospendi controllo]] 收回技术人员的鼠标和键盘，但对方仍能看到屏幕；[[Riprendi controllo]] 重新交还；
* [[Solo visualizzazione]] 取消控制，直到会话结束；
* [[Interrompi sessione]] 和 [[Interrompi tutte]] 立即关闭会话。

底部显示正在复制哪些文件。[[Chat]] 选项卡用于给已连接的技术人员写消息：如果有多人，所有人都能看到全部消息。[[Registro]] 选项卡显示以往的访问。

Korg Remote 绝不记录键入的内容。

## 7. 提供协助

### 7.1 获得权限

只需做一次。在 [[Dai assistenza]] 中点击 [[Richiedi l'abilitazione a dare assistenza]]，填写姓名、标识和至少 8 个字符的密码。密码用于保护该计算机上的个人密钥，绝不会发送出去。

管理员批准后，只要保持 Korg Remote 打开，权限就会自动送达。到期前会出现 [[Rinnova l'abilitazione]]。

### 7.2 连接

1. 输入 ID，或从 [[Recenti:]] 和 [[Computer salvati:]] 中选择。[[Salva ID]] 可为计算机命名。
2. 选择 [[Assistenza (l'utente approva)]] 并输入对方计算机上显示的密码，或选择 [[Accesso non presidiato]]。
3. 选择 [[Solo visualizzazione]] 时只能观看，不能控制。
4. 点击 [[Connetti]]。第一次会要求输入自己密钥的密码。

输错 5 次密码后需要等待一分钟。同一时间只有一名技术人员可以控制一台计算机，其他人可以观看。

### 7.3 会话工具栏

| 命令 | 作用 |
|---|---|
| 选择显示器 | 某一个显示器或 [[Tutti i monitor]] |
| [[Automatica]]、[[Velocità]]、[[Qualità]] | [[Velocità]] 对照片和视频压缩更多；其他选项不丢失细节 |
| [[Adatta alla finestra]]、[[Dimensione reale]] | 后者最适合阅读小字 |
| [[Mouse]]、[[Tastiera]] | 打开或关闭自己的控制 |
| [[Pausa]] | 暂停鼠标和键盘；图像继续更新 |
| [[Aggiorna]] | 重新绘制整个屏幕 |
| [[Schermo intero]] | 也可使用 Ctrl+Alt+Enter |
| [[File]]、[[Tasti]]、[[Chat]] | 见 §7.4、§7.5 和 §7.6 |
| [[Disconnetti]] | 关闭会话 |

要退出全屏，请把鼠标移到屏幕上边缘：会出现带退出按钮的工具条。再次按 Ctrl+Alt+Enter 也可以。

状态行显示连接类型、延迟（RTT）、每秒图像数、数据量和已授予的权限。

### 7.4 文件

最快的方法是把文件和文件夹**拖到**图像上：它们会到达远程计算机的桌面。要选择文件夹或接收文件，请点击 [[File]]：左边是 [[Questo computer]]，右边是远程计算机。

1. 打开两边的文件夹。[[Risorse]] 可转到桌面、文档和磁盘。
2. 选择一个或多个文件或文件夹。
3. 点击 [[Invia]] 或 [[Ricevi]]。

如果名称已存在，可选择 [[Mantieni entrambi]]、[[Sostituisci]] 或 [[Salta]]：不会未经询问就覆盖任何内容。关闭窗口后复制仍会继续，网络短暂中断后会自动续传。只有完整到达并通过校验后，文件才会以其名称出现。

如果 [[File]] 不可用，说明以下至少一处缺少权限：证书、规则、用户的同意、计算机的设置。也可能是另一台计算机的版本早于 0.13.0。

### 7.5 组合键

[[Tasti]] 向远程计算机发送会被本机截获的组合键：Ctrl+Alt+Del、Ctrl+Shift+Esc、Alt+Tab、Win+R、Win+L、Print Screen 等。列表由服务器决定，并且需要键盘权限。

> 在 Windows 上，安全屏幕（Ctrl+Alt+Del）和锁定屏幕（Win+L）**无法远程看到**，也无法控制：必须由计算机前的人继续操作。要打开任务管理器，请使用 Ctrl+Shift+Esc。

### 7.6 聊天

[[Chat]] 在图像旁边打开消息窗格。接受协助的人写消息时，它会自动打开。

### 7.7 如果网络中断

会话会尝试自动恢复，通常持续 60 秒。远程计算机上不会有按键一直处于按下状态。

## 8. 管理

### 8.1 KorgRemoteAdmin 控制台

用于配置程序不提供的功能，主要是访问规则。它可以打开与配置程序相同的 CA：服务器文件夹中的 `ca` 文件夹。

| 选项卡 | 功能 |
|---|---|
| [[Autorità]] | [[Apri (password)]]、[[Crea nuova CA]] |
| [[Computer]] | 证书列表、[[Certifica computer (device.pub)]]、[[Revoca]] |
| [[Operatori]] | 列表、[[Genera chiave operatore]]、[[Certifica operatore]]、[[Revoca]] |
| [[Policy]] | 访问规则（§8.2） |
| [[Pubblicazione]] | [[Genera lista di revoca]]、[[Pubblica revoca e policy]] |
| [[Server]] | 已连接的计算机、版本、relay 统计、服务器日志 |
| [[Registri]] | [[Apri file di audit]]：可打开一台或多台计算机的日志，支持筛选 |

### 8.2 访问规则

没有规则时，由证书和计算机的设置决定。一旦发布了规则，**没有任何规则允许的访问都会被禁止**。

每条规则说明：哪台计算机（ID，或 `*` 表示全部）、哪个技术人员（ID、`role:operator` 表示某个角色，或 `*`）、哪些权限，以及适用于有人值守的协助、无人值守访问还是两者。

1. [[Policy]] 选项卡 → [[Aggiungi regola]]，填写该行，然后 [[Firma la policy]]。
2. [[Pubblicazione]] 选项卡：填写服务器的 `publish` 文件夹，点击 [[Pubblica revoca e policy]]。

已连接的计算机在几秒钟内收到并保存。

> 0.13.0 之前编写的规则不包含文件权限，因此会拒绝文件传输：请添加该权限，重新签名并发布。

### 8.3 角色

| 角色 | 可以 |
|---|---|
| [[Visualizzatore]] | 仅观看，需批准 |
| [[Operatore]] | 观看、控制、复制文件，在允许的地方无需批准即可访问 |
| [[Amministratore]] | 与操作员相同；用于在规则中区分人员 |

### 8.4 吊销

在配置程序中，使用 [[Revoca il certificato]] 即可。在控制台中：先 [[Revoca]]，再 [[Genera lista di revoca]] 和 [[Pubblica revoca e policy]]。控制台询问的有效天数只是提醒：已发布的列表一直有效，直到收到更新的列表。

### 8.5 命令行

密码从 `KR_CA_PASSWORD` 和 `KR_KEY_PASSWORD` 读取，否则会要求输入。

@@ca-cli

规则文件每行一条规则：计算机、技术人员、权限、模式。

@@rules

## 9. 安全

* **身份**：每台计算机和每个技术人员都有一个从不离开自己计算机的私钥，以及由公司签名的证书。计算机的 ID 由其密钥得出：没有人能使用别人的 ID。
* **端到端加密**：密钥和签名使用 X25519 和 Ed25519，数据使用 AES-256 和 HMAC-SHA256。每次会话都使用新密钥。服务器和 relay 无法读取屏幕、按键、文件或聊天。
* **权限**：只有证书、角色、规则、计算机的设置和用户的同意都允许的内容才有效。
* **吊销**：几秒钟内关闭正在进行的会话。
* **密码**：使用 Argon2id 保护，从不以明文保存。例外是 `ca.password`（选择自动签发时）。
* **首次连接**：初始配置未经加密传输。请比较指纹，或用 `CaFingerprint` 强制要求指纹一致。
* **防病毒**：Korg Remote 不检查收到的文件，由系统的防病毒软件负责。
* 加密代码没有经过外部审查：建议在关键用途之前进行审查。

务必保护：`ca` 文件夹、它的密码和服务器文件夹。

## 10. 日志（审计）

每台计算机每天写一个文件，例如 `audit-2026-12-17.jsonl`，位于 `audit-host`（接受的协助）和 `audit-client`（提供的协助）中。rendezvous 也有自己的日志，位于 `status` 文件夹。

日志包含：谁、何时、来自哪台计算机、权限、结果和原因、复制的文件（路径和大小）、发送的组合键。日志**绝不**包含键入的内容、图像、文件内容或聊天内容。

用 [[Mostra registro di audit]] 阅读，用 [[Esporta audit (CSV)]] 导出，也可在控制台的 [[Registri]] 选项卡中一起查看。时间为 UTC，文字为英语，全公司一致。

## 11. 配置文件

通常不需要手动修改：它们由程序写入。括号中是允许的值。

### 11.1 host.ini 和 client.ini

| 项目 | 默认值 | 含义 |
|---|---|---|
| `[Server] RendezvousHost` | – | 服务器地址 |
| `[Server] RendezvousTcpPort` | 5900 | TCP 端口 |
| `[Server] RendezvousUdpPort` | 5901 | UDP 端口 |
| `[Server] Transport` | auto | 连接方式（auto、tcp、relay） |
| `[Host] AllowAttended` | 1 | 需批准的协助 |
| `[Host] AllowUnattended` | 0 | 无人值守访问 |
| `[Host] AllowFileTransfer` | 1 | 复制文件 |
| `[Session] ApprovalTimeoutSec` | 60 | 回应时间（5–600） |
| `[Session] ReconnectWindowSec` | 60 | 重新连接时间（0–3600） |
| `[Session] MaxSessions` | 8 | 同时会话数（1–64） |
| `[Session] MaxControllingSessions` | 1 | 同时控制的技术人员数 |
| `[Screen] QualityProfile` | auto | 质量（auto、speed、quality） |
| `[Screen] MaxFps` | 30 | 每秒图像数（1–60） |
| `[Security] CaPublicKey` | – | CA 的公钥 |
| `[Security] Certificate` | – | 计算机或技术人员的证书 |
| `[Security] PrivateKey` | – | 技术人员的密钥，仅用于 `client.ini` |
| `[Security] RevocationList` | – | 吊销列表，可选 |
| `[Log] Directory` | 数据文件夹 | 日志文件夹 |
| `[Log] AuditRetentionDays` | 180 | 保存天数（1–3650） |
| `[Log] Diagnostic` | 0 | 详细技术消息 |

相对路径以数据文件夹为起点。在 Linux 上，`/etc/korgremote` 中的公司模板文件会在每个用户首次启动时复制。

### 11.2 config.ini

| 项目 | 含义 |
|---|---|
| `DataDir` | 数据文件夹；可使用 `%LOCALAPPDATA%` 等变量 |
| `Servers` | 首次启动时列出的服务器 |
| `CaFingerprint` | 唯一接受的指纹 |

### 11.3 rendezvous.ini

| 项目 | 默认值 | 含义 |
|---|---|---|
| `[Rendezvous] TcpPort`、`UdpPort` | 5900、5901 | 端口 |
| `[Relay] Host`、`Port` | –、5902 | 计算机访问 relay 的地址 |
| `[Security] CaPublicKey` | – | CA 的公钥 |
| `[Security] PublishDirectory` | – | 吊销列表和规则的文件夹 |
| `[Screen] ScalePercent` | 100 | 传输分辨率（10–100）★ |
| `[Keyboard] Shortcuts` | 全部 | 允许的组合键；留空 = 无 ★ |
| `[Computers] Autostart` | 0 | 强制登录时启动 ★ |
| `[Limits] MaxLookupsPerMinute` | 30 | 每个技术人员的查找次数；0 = 无限制 |
| `[Limits] ClientTtlSeconds` | 120 | 登记的过期时间（10–3600） |
| `[Status] Directory` | – | 状态和日志 |
| `[Status] AuditRetentionDays` | 365 | 保存天数 |
| `[Provisioning] Enabled` | 0 | 自动配置；由配置程序启用 |
| `[Provisioning] ServerName`、`PublicHost` | – | 向计算机显示的名称和地址 |
| `[Provisioning] Port`、`DiscoveryPort` | 5903、5904 | HTTP 和查找；0 = 不查找 |
| `[Provisioning] Transport` | auto | 计算机的连接方式 |
| `[Provisioning] HostAllowAttended`、`HostAllowUnattended` | 1、0 | 计算机的初始设置 |
| `[Enrollment] Devices`、`Operators` | auto、manual | 签发证书（auto、manual、off） |
| `[Enrollment] CaDirectory`、`CaPasswordFile` | – | 自动签发所需 |
| `[Enrollment] DeviceDays`、`OperatorDays` | 365 | 证书有效期 |
| `[Enrollment] OperatorRole` | 1 | 自动角色（0 查看者，1 操作员，2 管理员） |
| `[Enrollment] MaxRequestsPerMinute` | 20 | 每个地址的申请次数 |

★ 服务器运行时会重新读取；其他项目需要重新启动服务。

`Shortcuts` 的名称，用逗号分隔：`ctrl-alt-del`、`ctrl-shift-esc`、`ctrl-esc`、`alt-tab`、`alt-f4`、`alt-f2`、`win`、`win-d`、`win-e`、`win-r`、`win-l`、`win-tab`、`print-screen`、`alt-print-screen`。

### 11.4 relay.ini

| 项目 | 默认值 | 含义 |
|---|---|---|
| `[Relay] TcpPort` | 5902 | 端口 |
| `[Limits] MaxPairings` | 4096 | 同时会话数 |
| `[Limits] MaxBytesPerSecondPerPairing` | 0 | 每个会话每个方向的带宽限制；0 = 无 |
| `[Status] Directory` | – | `relay.json` 所在的文件夹 |
| `[Status] StatsIntervalSec` | 60 | 写入统计的间隔 |

## 12. 选项和变量

### 12.1 KorgRemote

@@connect

| 选项 | 作用 |
|---|---|
| `--minimized` | 在通知区域启动，不显示窗口 |
| `--server=` | 从指定的服务器配置，或 `auto` |
| `--connect=` | 立即连接到某个 ID |
| `--unattended`、`--viewonly` | 与 `--connect=` 一起使用：无需批准、仅观看 |
| `--no-host` | 仅提供协助 |
| `--no-setup`、`--no-splash` | 不进行初始配置、不显示启动画面 |
| `--datadir=` | 数据文件夹 |
| `--host-config=`、`--client-config=` | 其他配置文件 |
| `--set-access-password` | 设置个人密码（§5.7） |
| `--lang=` | 语言：`it`、`en`、`fr`、`es`、`zh` |

### 12.2 KorgRemoteServerConfig

| 选项 | 作用 |
|---|---|
| `--dir=` | 服务器文件夹 |
| `--init` | 创建 CA 和配置 |
| `--list`、`--approve-all` | 显示或批准等待中的申请 |
| `--server-name=`、`--public-host=`、`--relay-host=` | 名称和地址 |
| `--rdv-tcp=`、`--rdv-udp=`、`--relay-port=`、`--prov-port=`、`--disc-port=` | 端口 |
| `--devices=`、`--operators=` | 签发方式：`auto`、`manual`、`off` |
| `--unattended=`、`--autostart=` | 0 或 1 |
| `--screen-scale=`、`--shortcuts=` | 传输分辨率、允许的组合键 |
| `--store-password` | 保存 CA 密码 |

`KorgRemoteRendezvous` 和 `KorgRemoteRelay` 接受 `--config=` 和 `--credits`。

### 12.3 环境变量

| 变量 | 用途 |
|---|---|
| `KR_DATA_DIR` | 数据文件夹 |
| `KR_LANG` | 语言 |
| `KR_CA_PASSWORD` | CA 密码，用于脚本 |
| `KR_KEY_PASSWORD` | 技术人员密钥的密码 |
| `KR_ACCESS_PASSWORD` | 访问密码 |

### 12.4 语言

Korg Remote 使用系统语言；如果不在这五种之内，则使用英语。可在 [[Crediti]] 选项卡中更改，重新启动后生效，程序会立即提示重新启动。每个人自己选择：技术人员和用户可以使用不同的语言。

## 13. 解决问题

### 13.1 关闭消息

| 消息 | 处理方法 |
|---|---|
| [[computer non in linea o ID errato]] | 检查 ID；确认另一台计算机上已启动 Korg Remote |
| [[password di accesso errata]] | 请对方重新念一遍密码：每次启动都会更换；输错 5 次后等待一分钟 |
| [[rifiutata dall'utente]] | 用户选择了拒绝 |
| [[nessuna risposta alla richiesta]] | 用户没有及时回应 |
| [[non consentita dalle regole]] | 规则、角色或计算机的设置不允许此访问 |
| [[computer occupato]] | 另一名技术人员正在控制，只能观看；或者打开的会话过多 |
| [[interrotta dall'utente del computer]] | 用户关闭了会话 |
| [[credenziale revocata]]、[[credenziale scaduta]] | 向管理员申请新证书 |
| [[versione incompatibile]] | 更新较旧的程序 |
| [[il computer remoto non risponde]] | 计算机已关机、休眠或断开网络 |
| [[errore di sicurezza]] | 无法验证身份：不要继续尝试，并通知管理员 |

### 13.2 常见问题

| 问题 | 解决方法 |
|---|---|
| 首次启动的列表中没有服务器 | 手动输入地址；检查防火墙（UDP 5904、TCP 5903）以及服务是否已启动 |
| 关闭配置程序后一切停止 | 这是正常的：见 §4.5 |
| 证书等待中 | 在 [[Richieste]] 中批准，或启用自动签发 |
| 屏幕很慢 | 选择 [[Velocità]]，降低传输分辨率；在 Windows 上把 `libzstd.dll` 放到所有计算机上（§3.1） |
| 文字不清晰 | 选择 [[Dimensione reale]]，并把分辨率恢复为 100 |
| Ctrl+Alt+Del 不起作用 | 在被协助的计算机上启用该服务（§5.6） |
| 看不到管理员提示窗口或锁定屏幕 | Windows 的限制：必须由现场人员操作（§15） |
| [[Korg Remote è già in esecuzione (icona nell'area di notifica).]] | 从图标打开 |
| 共用电脑上无法保存配置 | 缺少对 `C:\korgremote` 的权限：请修正，或在 `DataDir` 中使用 `%LOCALAPPDATA%` |
| 在 Linux 上看不到屏幕 | 当前是 Wayland 会话：请用 X11 登录 |

## 14. 更新、备份、删除

* **更新**：先更新服务器，再更新被协助的计算机，最后更新技术人员的计算机。设置、密钥和证书会保留。在 Windows 上，关闭 Korg Remote，替换程序，然后重新启动。
* **备份**：服务器文件夹，包括 `ca` 及其密码。其他计算机不需要备份：可以申请新证书，并获得新的 ID。
* **在 Windows 上删除**：如果已安装该服务，运行 `KorgRemoteSAS --uninstall`；取消自动启动；删除程序和 `C:\korgremote`。
* **在 Linux 上删除**：`sudo apt remove korgremote`。数据文件夹会保留，需手动删除。

计算机停用或技术人员离开公司时，请吊销其证书（§8.4）。

## 15. 限制

* 在 Windows 上，无法看到或控制登录屏幕、锁定屏幕、安全屏幕和管理员确认窗口（UAC）。
* 没有 Windows 安装程序，服务器也没有 Windows 服务。
* 两台计算机之间不共享剪贴板（复制和粘贴），也不传输声音。
* 不支持 Wayland 和 macOS。
* 在 Windows 上，密钥由文件权限保护，而不是由系统（DPAPI）保护。
* 计算机与 rendezvous 的连接未加密：可以观察到 ID 和 IP 地址，但绝看不到会话内容。

## 16. 致谢和许可

Korg Remote 由 **Sammarco Francesco** 开发（francesco.sammarco@gmail.com）。它是采用 MIT 许可证的开源软件（文件 `LICENSE`），按“原样”提供，不附带任何形式的保证：使用者自行承担责任。

第三方库：CryptoLib4Pascal、HashLib4Pascal 和 SimpleBaseLib4Pascal（Ugochukwu Mmaduekwe，MIT 许可证）、Indy、Free Pascal 和 Lazarus。
