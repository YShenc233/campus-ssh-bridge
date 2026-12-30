<div align="center">

# Campus SSH Bridge

**校外也能用平台给的 SSH 命令，连接你获准访问的 GPU 实例**

Windows 跳板机 · Tailscale · OpenSSH ProxyJump

[Codex 一键接入](#codex)　·　[首次配置](#setup)　·　[多主机与动态端口](#multi)　·　[热点验收](#test)　·　[修复 1067](#repair)　·　[停用](#stop)

![从家里的笔记本通过校内电脑连接 AutoDL 的路径](docs/how-it-works.png)

</div>

> 给第一次用 SSH 的同学。两台电脑归你管理，学校和实验室允许远程访问指定服务器时，才使用这套方案。它适用于只在内网开放 SSH 的 AutoDL 私有实例和实验室服务器。已有官方校外入口时，优先使用官方入口。

<a id="codex"></a>
## 让 Codex 带你接入

下载或克隆仓库并解压，在能看到 README.md 的文件夹打开 PowerShell。安装并登录 [Codex CLI](https://developers.openai.com/codex/cli/) 后，复制这一行。

```powershell
codex -s workspace-write -a on-request "请按 docs/CODEX.md 自动接入 Campus SSH Bridge，先检查当前电脑，从未完成的步骤继续，最后验证平台原始 SSH 命令。"
```

**使用 Codex 桌面版？** 直接把仓库文件夹作为项目打开，把上面双引号里的中文发给 Codex。也可使用[分场景的 AI 提示词](#ai)。

Codex 会按[接入手册](docs/CODEX.md)运行[只读检查](Get-BridgeStatus.ps1)，区分新装、已有配置、更新目标和安装失败。提供平台给的 SSH 命令即可，不要附密码。已配好的电脑可以用同一条命令复查。

命令只启动当前电脑上的 Codex。需要另一台电脑配合时，可在另一台的仓库目录运行同一条命令，或用下方离线助手。管理员授权、脚本确认、登录和首次指纹核验仍需本人参与。[CLI 参数说明](https://developers.openai.com/codex/cli/reference/) 中的 `workspace-write` 和 `on-request` 保留了访问工作区外文件和联网时的权限检查。

## 先选你的用法

| 你现在的情况 | 从这里开始 | 配好后怎么连 |
| --- | --- | --- |
| 第一次操作，只有一个实例 | [第 1 至 5 步](#setup)，默认只放行一个端口 | `ssh gpu-away` |
| 已经装好这个项目，只想直接粘贴平台命令 | [给随身电脑添加 IP 规则](#raw) | `ssh -p 2222 demo@192.168.50.8` |
| 管理多台机器，或实例端口经常变 | [先更新 B，再配置 A](#multi)，不用重装 | 按平台给的新 IP 和端口连接 |
| 以前安装失败，服务启动就退出 | [检查服务和主机私钥权限](#repair) | 修复后从热点重测 |

**想少敲命令？** 下载完整仓库并解压，双击打开 [docs/assistant.html](docs/assistant.html)。GitHub 网页只显示源码。离线助手按步骤生成两台电脑各自的命令，没有网络请求，不收集密码或密钥。需要安装或更新时，先读预览，再在对应电脑上运行带 `-Apply` 的命令。

```mermaid
flowchart LR
    A["A · 随身电脑"] -->|"Tailscale 内的 SSH"| B["B · 校内 Windows"]
    B -->|"仅名单内 IP"| C["服务器一 · 当前实例"]
    B -->|"固定端口或动态端口"| D["服务器二 · 其他实例"]
    B -.->|"拒绝"| E["名单外的地址"]
```

<a id="story"></a>
## 想象你在给实验室打电话

在实验室打分机，拨四位数就有人接。回到家里再拨同一个号码，家里的电话不知道你说的是哪所学校。

现在学校里有一位接线员。你先拨通他，他再帮你拨实验室的分机。接通以后，你仍用自己的身份跟实验室通话。

| 故事里的角色 | 电脑上对应什么 | 它做什么 |
| --- | --- | --- |
| 你手上的电话 | 随身电脑 A | 发命令、收结果，保管私钥 |
| 两台电脑之间的专线 | Tailscale | 让 A 能通过私有地址找到 B |
| 学校里的接线员 | 常开 Windows 电脑 B | 运行 OpenSSH 服务，核对目标清单后转接 |
| 实验室的分机 | GPU 服务器 C | 检查你原来的登录凭据，执行训练 |

**Tailscale 能 ping 通，只说明你找到了接线员。** 还得让接线员接电话，这就是 B 上的 OpenSSH Server。A 的 SSH 配置里有一行 `ProxyJump campus-bridge`，意思是请经过 B 连接 C。C 无需安装 Tailscale。断网会断开终端，长任务请用平台调度器或已有的后台运行方式。

## 开始前，先看看是否适合

- **A** 使用 Windows 自带的 OpenSSH 客户端。你已能在校内正常登录 C，知道 C 的真实主机指纹，有权使用它。
- **B** 使用仍获安全更新的 Windows 10/11，能安装 Windows 可选功能，具备管理员权限，保持接电、唤醒和校园网认证。需要 64 位 Windows PowerShell、Tailscale 标准安装路径和 Windows OpenSSH 客户端。
- **安装器只用于全新安装**。若 B 已有 SSH 服务、配置、同名账户、22 端口监听或相关规则，安装器会停止。已通过本项目安装的用户可使用更新脚本。其他配置请由管理员单独评估，不要删除旧文件来通过检查。
- **转发范围**。B 的新 SSH 服务使用普通账户和 Ed25519 公钥。防火墙规则指定一对 Tailscale IPv4 地址，SSH 配置只允许本地 TCP 转发至指定内网 IPv4 和端口，并禁止跳板机 Shell、SFTP 和代理转发。B 无需保存 C 的密码或私钥。
- **不做公网映射**。不要在路由器开放 22 端口，不发布整个校园网路由。已有的其他防火墙规则仍可能影响可达性，请按下文反向验证。
- **验证范围**。仓库包含离线测试。每套真实校园网、Windows 版本、组策略和 AutoDL 实例都要单独验收。

<a id="setup"></a>
## 1 · 填一张小抄

先在 A、B 分别安装 [Tailscale](https://tailscale.com/docs/install/windows)，加入同一个获准的私人网络。两台电脑各自打开 PowerShell，输入 `tailscale ip -4`。如果你有多个账号，先在 `tailscale status` 中确认能看到另一台电脑。

下面全是虚构示例。分别替换成你自己的值，不要直接照抄地址。

| 要填的值 | 示例 | 从哪里看 |
| --- | --- | --- |
| A 的 Tailscale 地址 | `100.90.0.1` | A 运行 `tailscale ip -4` |
| B 的 Tailscale 地址 | `100.90.0.2` | B 运行同一条命令 |
| C 的内网地址 | `192.168.50.8` | 平台给出的 SSH 登录命令中 @ 后面的地址 |
| C 的 SSH 端口 | `2222` | 上述命令的 `-p` 后面 |
| C 的登录名 | `demo` | 上述命令中 @ 前面的名字 |
| B 的新普通账户 | `campus-relay` | 脚本默认创建，可以用参数改名 |

在 A 和 B 分别获取本仓库。可以点 GitHub 的 **Code → Download ZIP**，解压后在含 README 的文件夹打开 PowerShell。保留所有脚本在同一目录，入口会加载两个共用文件。也可以使用 Git。

```powershell
git clone https://github.com/YShenc233/campus-ssh-bridge.git
cd campus-ssh-bridge
```

运行前阅读脚本。若 Windows 或组织策略阻止执行，请按单位的软件审核流程处理。无需关闭安全策略。不要把带有真实参数的文件提交到 GitHub。

## 2 · 在学校电脑 B 上先试拨

用 64 位 Windows PowerShell（管理员）执行。这里测试的是 C 的端口。

```powershell
Test-NetConnection 192.168.50.8 -Port 2222
Get-Command ssh-keygen
```

第一行输出里找 **TcpTestSucceeded**。如果是 **False**，先检查校园网登录、服务器开机状态和实例端口。第二条如果找不到程序，先安装微软的 [OpenSSH 客户端](https://learn.microsoft.com/windows-server/administration/openssh/openssh_install_firstuse)。不要在 A 上安装服务器组件。

## 3 · 在随身电脑 A 上拿到公钥

公钥像锁，私钥像开锁的钥匙。只把带 `.pub` 后缀那一个文件中的公钥交给 B。

```powershell
Test-Path "$HOME\.ssh\id_ed25519.pub"
```

返回 True 时直接读取下一段的公钥。如果返回 False，先确认同名私钥也不存在。两者都不存在时，才运行 `ssh-keygen -t ed25519`，选默认位置，并设置口令。已有密钥绝不覆盖。只有私钥时请先查明原配置。

```powershell
Get-Content "$HOME\.ssh\id_ed25519.pub"
```

复制从 `ssh-ed25519` 开始的这一行，传给自己的 B，可以去掉末尾备注。**私钥、密码、令牌都不要发给 AI，不要写进仓库或截图。**

## 4 · 在 B 上先检查，再安装

回到 B 的仓库目录，在管理员 Windows PowerShell 填写下面的参数。公钥只在本地输入。若要改用户名，在 A、B 两端的脚本都加上同一个 `-RelayUser`。

```powershell
$settings = @{
    ClientIP   = '100.90.0.1'
    RelayIP    = '100.90.0.2'
    TargetIP   = '192.168.50.8'
    TargetPort = 2222
    PublicKey  = Read-Host 'Paste the public key from A'
}
.\Install-Relay.ps1 @settings -PlanOnly
.\Install-Relay.ps1 @settings
```

第一条命令预览 SSH 规则，第二条核对 B 的地址、目标连通性和已有配置。到这里没有安装软件。看到 **Preflight OK** 后，核对箭头两端和端口，再运行下方命令并输入大写 **INSTALL**。

```powershell
.\Install-Relay.ps1 @settings -Apply
```

它通过 Windows 可选功能安装服务，创建本地普通账户和随机本地密码，不显示或保存明文密码。写入专用公钥和转发限制，校验配置，缩小新建防火墙规则，再启动 sshd 并设置自启动。若安装后出错，脚本会尝试停用新服务、对应规则和新账号，保留配置供诊断。它不会自动卸载组件。出现要求重启、策略拒绝或残留文件时，请保留错误信息，请管理员检查再继续。

出现 **Ready** 后，记录显示的 **SHA256 主机指纹**。这是 B 的身份证，用来防止连错电脑。以后可在 B 上重新查看。

```powershell
ssh-keygen -lf "$env:ProgramData\ssh\ssh_host_ed25519_key.pub"
Get-Service sshd
Get-NetFirewallRule -Name OpenSSH-Server-In-TCP | Get-NetFirewallAddressFilter
```

检查服务为 Running，LocalAddress 是 B 的 Tailscale 地址，RemoteAddress 是 A 的。给 B 接好电源，关闭接电睡眠，锁屏离开。在 Tailscale 的 Preferences 中启用 [Run unattended](https://tailscale.com/docs/how-to/run-unattended)。它能保持 Tailscale 在线，校园网续期仍要单独处理。

## 5 · 在 A 上给这条路起名字

在 A 的仓库目录运行。脚本只打印配置，**不会覆盖原文件**。

```powershell
.\New-ClientConfig.ps1 -RelayIP 100.90.0.2 -TargetIP 192.168.50.8 -TargetPort 2222 -TargetUser demo
notepad "$HOME\.ssh\config"
```

将打印的两个 Host 段复制到 SSH 配置中。先备份原文件，遇到同名 Host 就停止。放在通用的 `Host *` 或 `Match` 规则前面。新文件名为 `config`，不带 `.txt`。如果 C 原来需要指定密钥，在 `Host gpu-away` 下沿用 C 的 IdentityFile。A 到 B 默认使用 `~/.ssh/id_ed25519`。

```powershell
ssh -G gpu-away | Select-String '^(hostname|user|port|proxyjump) '
```

看到目标 C 的地址、用户名、端口和 `proxyjump campus-bridge` 才继续。此命令只检查配置。

<a id="multi"></a>
## 多主机和动态端口

先让单个实例通过[热点验收](#test)。旧版用户在 A、B 取得同一版仓库，保留现有配置。如果 B 上用过自定义用户名，下方示例中的 `campus-relay` 要一并改掉。

### B · 更新可转发的目标清单

在学校电脑的管理员 Windows PowerShell 操作。下方列出六个虚构地址。按授权范围修改，支持 1 至 64 个明确的私有 IPv4 地址。一个地址也可以。**每次提交都会替换整张表，旧目标要继续用就保留在列表里。**

```powershell
$route = @{
    ClientIP  = '100.90.0.1'
    RelayIP   = '100.90.0.2'
    RelayUser = 'campus-relay'
    TargetIP  = @(
        '192.168.50.8',  '192.168.50.9',  '192.168.50.10',
        '192.168.50.11', '192.168.50.12', '192.168.50.13'
    )
}
.\Set-RelayTargets.ps1 @route -AllPorts -PlanOnly
.\Set-RelayTargets.ps1 @route -AllPorts
```

第一行脚本只生成计划。第二行会确认现有服务、账户、配置与防火墙范围，打印 `Current` 和 `Replace`。**记下 Current 行，方便恢复。** 脚本只接受本项目原样生成的配置。目标有变化时无需重装，其他设置被手动改过时请先人工核对。

> **选择端口范围**　如果所有服务器只需访问 2222，将示例中每个 `-AllPorts` 换成 `-TargetPort 2222`。只有获准访问名单内主机的所有 TCP 服务时才用 `-AllPorts`。它允许该账号转发到所列地址的任意 TCP 端口，包括非 SSH 服务。它不会开放 B 的其他入站端口，也不会赋予你目标系统的登录权限。

保存当前工作，用本地控制台或独立远程桌面执行下一条命令。输入 **UPDATE** 后 B 会重启 SSH 服务，已有 SSH 会话可能断开。

```powershell
.\Set-RelayTargets.ps1 @route -AllPorts -Apply
```

看到 `Ready` 或 `Already configured` 后配置 A。脚本只替换 `PermitOpen`，例如 `192.168.50.8:*`。它先用 `sshd -t` 检查候选配置，更新后核对 22 端口的进程归属。若重启或监听检查失败，会尝试恢复上一份配置和服务。出现 `Recovery incomplete` 时，请在 B 本机保留报错所列文件，先检查服务状态。

<a id="raw"></a>
### A · 直接使用平台原命令

在随身电脑运行，地址列表与 B 保持一致。此模式只指定跳板机，端口和用户名由平台命令提供。

```powershell
$ips = @(
    '192.168.50.8',  '192.168.50.9',  '192.168.50.10',
    '192.168.50.11', '192.168.50.12', '192.168.50.13'
)
.\New-ClientConfig.ps1 -RelayIP 100.90.0.2 -RelayUser campus-relay -TargetIP $ips -UseOriginalCommand
notepad "$HOME\.ssh\config"
```

把输出合并到配置中。已有 `Host campus-bridge` 时只添加或更新第二段。若已有同 IP 的规则，先检查里面的 `ProxyJump`、`ProxyCommand`、用户名与密钥。OpenSSH 通常采用先取得的值。不要把同一段反复粘贴。保留 `gpu-away` 可继续使用旧简称。

```powershell
ssh -G -p 3456 demo@192.168.50.9 | Select-String '^(hostname|port|user|proxyjump) '
ssh -p 3456 demo@192.168.50.9
```

第一行应出现 `proxyjump campus-bridge` 和 `port 3456`。第二行才是真实登录，使用你获准访问的实例地址和端口，首次连接仍要核对指纹。名单只匹配写出的 IP。使用域名、其他简称或另一台新主机时，需要另行配置。即使在校园网内，命中的 IP 也会走 B。如需保留校内直连，可以另建一个不带跳板规则的别名。

### 恢复原来的范围

在 B 使用原清单和原端口重新运行更新脚本。假设原来只允许第一台的 2222 端口，在上面定义过 `$route` 的同一窗口中运行以下命令。

```powershell
$route.TargetIP = @('192.168.50.8')
.\Set-RelayTargets.ps1 @route -TargetPort 2222
.\Set-RelayTargets.ps1 @route -TargetPort 2222 -Apply
```

在 A 把 IP 列表改回原值，或仅移除自己新加的多 IP 段。重新用 `ssh -G` 检查旧简称及不在列表中的地址，确认预期路由。

<a id="test"></a>
## 6 · 模拟一次真正的离校

![三关验收，先确认校内服务器端口，再检查跳板，最后验证 GPU](docs/checklist.png)

1. **先查有没有多开一扇门。** 在同一校内局域网、经授权的另一台设备上，用 B 的校园网网卡地址执行 `Test-NetConnection B的校园网地址 -Port 22`。替换中文部分。预期 False。若为 True，先停用新服务并排查其他规则。一次失败不能证明所有路径都安全。
2. **A 连 B。** B 留在校园网。手机关闭 Wi-Fi，打开移动数据热点。A 拔掉网线、断开校园 Wi-Fi，改连热点。执行下面两行，核对第一次显示的主机指纹与 B 上的记录，逐字相同才接受。第二条登录成功后会保持安静，调试信息出现 `Authenticated to` 即可按 Ctrl+C。这里的 `-N` 表示不请求命令行。
3. **A 经 B 连 C。** 接着运行第三行。遇到第二个新指纹时，与 C 的控制台或校内已验证记录比对。看到预期的主机名和 GPU 型号才算走完全程。

```powershell
Test-NetConnection 100.90.0.2 -Port 22
ssh -v -N campus-bridge
ssh gpu-away "hostname; nvidia-smi -L"
```

离校前请真正重启 B，保持其锁屏，再从热点复测。之后用 `ssh gpu-away` 登录，或在 VS Code 的 Remote - SSH 里选择 `gpu-away`。B 被限制为转发专用，直接用 `ssh campus-bridge whoami` 会被拒绝，这是预期行为。远程桌面与 SSH 是两种独立连接。

<a id="repair"></a>
## 7 · 遇到 1067 时先查原因

Windows 服务报 1067 或事件 7034，意思是它启动后意外退出。先在 B 的管理员 Windows PowerShell 查看状态。下列命令检查配置和权限，不会显示私钥内容。

```powershell
Get-Service sshd
Get-NetTCPConnection -LocalPort 22 -State Listen -ErrorAction SilentlyContinue
& "$env:WINDIR\System32\OpenSSH\sshd.exe" -t
Get-WinEvent -LogName 'OpenSSH/Operational' -MaxEvents 5 | Select-Object TimeCreated,Id,Message
Get-Acl "$env:ProgramData\ssh\ssh_host_ed25519_key" | Format-List Owner,AccessToString
Get-Acl "$env:ProgramData\ssh" | Format-List Owner,AccessToString
```

管理员手动检查通过，系统服务仍可能启动失败。按 [Win32-OpenSSH 主机密钥规范](https://github.com/PowerShell/Win32-OpenSSH/wiki/Security-protection-of-various-files-in-win32-openssh)，主机私钥只能由 SYSTEM 或 Administrators 组持有并访问。如果私钥由创建它的个人账户持有，请先确认密钥来源。目录权限问题请查[微软的 1067 排障说明](https://learn.microsoft.com/en-us/troubleshoot/windows-server/system-management-components/error-1053-1067-7034-after-update-openssh-doesnt-start)。

**只在旧版安装器创建了账户、专用配置和密钥，又因启动失败而禁用服务、账号和规则时使用下方恢复流程。** 新安装器已包含私钥权限检查。若私钥可能泄露，先停用并由管理员处理，修复权限不能撤销泄露。

```powershell
$repair = @{
    ClientIP  = '100.90.0.1'
    RelayIP   = '100.90.0.2'
    RelayUser = 'campus-relay'
    PublicKey = Read-Host 'Paste the original public key from A'
}
.\Repair-Relay.ps1 @repair
```

默认只查看。确认设备、公钥、目标与问题相符后再执行 `.\Repair-Relay.ps1 @repair -Apply` 并输入 **REPAIR**。脚本只收紧本项目主机私钥的权限，不改密钥内容。服务开始监听后再恢复账号和原防火墙规则。如果启动失败，会尝试重新停用服务、账号和规则，保留收紧的权限。重新比对主机指纹，并做第 6 步的验证。

## 常见问题

| 看到什么 | 先做什么 |
| --- | --- |
| Tailscale 显示在线，22 端口拒绝连接 | B 查看 `Get-Service sshd` 和 `Get-NetTCPConnection -LocalPort 22 -State Listen`，未安装就从第 2 步开始 |
| 22 端口超时 | 检查 B 睡眠、两台设备所属网络、Tailscale 访问策略、地址变化和防火墙作用范围 |
| 提示 Permission denied | 先看报错账户。B 只接受 A 配置的公钥。C 用原来的登录方式。不要把私钥拷到 B |
| 提示 administratively prohibited | A 已经请求转发。对照 C 的真实 IP、端口和 B 的 PermitOpen，按[更新流程](#multi)处理 |
| 主机指纹突然不同 | 立即停止。检查是否换实例、重装系统或连错机器，先向平台核实，不跳过校验 |
| 显示 DERP | Tailscale 在中继传输。延迟可能更高，仍可继续测试 SSH |
| 平台重新分配了端口 | 固定端口模式先更新 B 和 A。动态模式中目标 IP 仍在名单内时，直接用新命令，并核验实例指纹 |
| 安装失败或需重启 | 在 B 核查 Windows 可选功能、服务、规则和账户状态。不要用删除配置、放开防火墙或关闭签名校验来排错 |
| 服务启动后退出，出现 1067 或 7034 | 看[第 7 步](#repair)，先确认具体原因 |
| 远程桌面能开，SSH 仍然失败 | 远程桌面和 SSH 使用不同的服务与权限。先检查 B 的 22 端口，再核实 B 到 C 的网络 |

<a id="stop"></a>
## 停用和恢复

仅在确认这是由本项目新建的独立服务后操作。在 B 的本地或独立远程桌面上执行，不能依赖即将断开的 SSH。若改过账户名请相应替换。

```powershell
Stop-Service sshd
Set-Service sshd -StartupType Disabled
Disable-NetFirewallRule -Name OpenSSH-Server-In-TCP
Disable-LocalUser -Name campus-relay
```

A 的配置中只移除自己新增的跳板机、别名及 IP 规则。验证 A 已无法通过 B 登录。上述步骤保留 Windows 组件、账户、主机密钥与配置。若确定没有其他用途，按 [微软卸载指南](https://learn.microsoft.com/windows-server/administration/openssh/openssh_install_firstuse) 人工卸载组件，保留恢复材料，另行评估账户和文件。恢复访问前先核对设备归属、校园网权限、公钥、端口与防火墙范围，切勿直接启用旧规则。

<a id="ai"></a>
## 复制给 AI 的提示词

### 第一次配置

```text
请帮我用 Campus SSH Bridge 连接我获准访问的内网 GPU 服务器。
先读 README 和所需的 PowerShell 脚本，确认眼前设备是 A（随身电脑）还是 B（学校常开电脑）。
用小白能懂的话，每次告诉我在哪台机器做什么、成功会看到什么。
先查 B 到目标端口，再查 A 到 B。用本地 .pub 公钥，绝不索要私钥、密码或令牌。
先做 PlanOnly 和只读检查，给我看拟变更清单。发现已有 SSH 配置就保留并停止安装。
只允许我的一台客户端转发到一个目标，禁止公网映射、整个校园网路由或跳过主机指纹。
等我确认后再安装。用手机热点验证真实目标的 hostname 和显卡，明确哪些步骤尚未实测。
不要把实际地址、账户、密钥、日志、截图或私人配置上传到公开仓库。
```

### 多台主机或端口经常变化

```text
请先核对现有跳板机配置，保留原有 SSH 别名、密钥和防火墙范围。
我的目标是直接使用平台发给我的 ssh -p 端口 用户@IP 命令。
只接受我列出的授权 IP，先给我看当前列表和替换后的完整列表。
默认用固定端口。只有我明确允许名单内全部 TCP 端口时才选择 AllPorts。
请用 Set-RelayTargets 更新 B，用 New-ClientConfig 的 UseOriginalCommand 生成 A 的规则。
操作前说明可能中断的会话，记下恢复命令。用 ssh -G 验证名单内外的路由。
只用我提供的真实实例做登录验证，区分配置正确、转发成功、身份验证成功。
```

### 连接失败时

```text
请按 A 到 B 的网络、B 的 SSH 服务、公钥认证、B 到 C 的端口、C 的主机指纹和登录这几层定位问题。
只检查我指定的设备和端口。先做只读验证，每次只给一项最有区分度的检查。
区分观察和猜测。不要删除 known_hosts，不要关闭防火墙，不要改动训练或重启 GPU 实例。
请告诉我哪一段已经通了、卡在哪一段、下一步在哪里点。
```

## 维护者说明

| 文件 | 用途 |
| --- | --- |
| [Install-Relay.ps1](Install-Relay.ps1) | B 的只读检查、配置预览和确认安装 |
| [New-ClientConfig.ps1](New-ClientConfig.ps1) | A 的配置生成器，仅打印到屏幕 |
| [Set-RelayTargets.ps1](Set-RelayTargets.ps1) | B 的清单预览、更新、失败恢复 |
| [Repair-Relay.ps1](Repair-Relay.ps1) | 旧版安装失败后的主机私钥权限检查与恢复 |
| [Bridge.ps1](Bridge.ps1) · [Relay.Windows.ps1](Relay.Windows.ps1) | 共享的输入校验、配置生成与 Windows 服务管理 |
| [docs/assistant.html](docs/assistant.html) | 下载后离线生成命令 |
| [tests/Offline.ps1](tests/Offline.ps1) | 运行 `powershell.exe -NoProfile -File .\tests\Offline.ps1`，不安装、不联网 |
| [tests/Integration.ps1](tests/Integration.ps1) | 运行 `powershell.exe -NoProfile -File .\tests\Integration.ps1`，需要 Windows OpenSSH 客户端 |
| [tests/Assistant.ps1](tests/Assistant.ps1) | 运行 `powershell.exe -NoProfile -File .\tests\Assistant.ps1`，用 Node.js 检查离线助手生成的命令 |
| [插图提示词](docs/illustrations.md) | 两张 AI 手绘图的制作说明和完整提示词 |

**测试边界**　上述测试不连接服务器，也不会改真实的 SSH 服务或用户配置。集成测试使用 Windows 自带的 SSH 客户端检查六个示例地址、每个地址四个端口和一个名单外地址，在临时目录模拟服务重启失败与旧文件恢复。真实环境仍要用独立网络登录目标实例，并在 B 重启后复测。

本项目组合了 [Tailscale](https://tailscale.com/docs/install/windows)、[Windows OpenSSH](https://learn.microsoft.com/windows-server/administration/openssh/openssh-server-configuration)、[OpenSSH ProxyJump](https://man.openbsd.org/ssh_config#ProxyJump)、[sshd 转发与会话限制](https://man.openbsd.org/sshd_config#PermitOpen) 和 [Windows 防火墙](https://learn.microsoft.com/powershell/module/netsecurity/set-netfirewallrule)。它是独立的社区教程，不包含上述软件的二进制文件，未获厂商背书。脚本和文档采用 [MIT 许可证](LICENSE)。
