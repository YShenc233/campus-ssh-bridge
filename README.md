<div align="center">

# Campus SSH Bridge

**从校外连回自己的 GPU 服务器**

Windows 跳板机 · Tailscale · OpenSSH ProxyJump

[看懂原理](#story)　·　[开始配置](#setup)　·　[连接测试](#test)　·　[请 AI 帮忙](#ai)　·　[停用](#stop)

![从家里的笔记本通过校内电脑连接 AutoDL 的路径](docs/how-it-works.png)

</div>

> 给第一次用 SSH 的同学。两台电脑归你管理，学校和实验室允许远程访问指定服务器时，才使用这套方案。它适用于只在内网开放 SSH 的 AutoDL 私有实例和实验室服务器。已有官方校外入口时，优先使用官方入口。

<a id="story"></a>
## 想象你在给实验室打电话

在实验室打分机，拨四位数就有人接。回到家里再拨同一个号码，家里的电话不知道你说的是哪所学校。

现在学校里有一位接线员。你先拨通他，他再帮你拨实验室的分机。接通以后，你仍用自己的身份跟实验室通话。

| 故事里的角色 | 电脑上对应什么 | 它做什么 |
| --- | --- | --- |
| 你手上的电话 | 随身电脑 A | 发命令、收结果，保管私钥 |
| 两台电脑之间的专线 | Tailscale | 让 A 能通过私有地址找到 B |
| 学校里的接线员 | 常开 Windows 电脑 B | 运行 OpenSSH 服务，转接到一个指定的目标 |
| 实验室的分机 | GPU 服务器 C | 检查你原来的登录凭据，执行训练 |

**Tailscale 能 ping 通，只说明你找到了接线员。** 还得让接线员接电话，这就是 B 上的 OpenSSH Server。A 的 SSH 配置里有一行 `ProxyJump campus-bridge`，意思是请经过 B 连接 C。C 无需安装 Tailscale。断网会断开终端，长任务请用平台调度器或已有的后台运行方式。

## 开始前，先看看是否适合

- **A** 使用 Windows 自带的 OpenSSH 客户端。你已能在校内正常登录 C，知道 C 的真实主机指纹，有权使用它。
- **B** 使用仍获安全更新的 Windows 10/11，能安装 Windows 可选功能，具备管理员权限，保持接电、唤醒和校园网认证。需要 64 位 Windows PowerShell、Tailscale 标准安装路径和 Windows OpenSSH 客户端。
- **只支持全新安装**。若 B 已有 SSH 服务、配置、同名账户、22 端口监听或相关规则，脚本会停止。请让管理员保留现有设置后单独评估。不要删除旧文件来通过检查。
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

在 A 和 B 分别获取本仓库。可以点 GitHub 的 **Code → Download ZIP**，解压后在含 README 的文件夹打开 PowerShell。也可以使用 Git。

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

## 常见问题

| 看到什么 | 先做什么 |
| --- | --- |
| Tailscale 显示在线，22 端口拒绝连接 | B 查看 `Get-Service sshd` 和 `Get-NetTCPConnection -LocalPort 22 -State Listen`，未安装就从第 2 步开始 |
| 22 端口超时 | 检查 B 睡眠、两台设备所属网络、Tailscale 访问策略、地址变化和防火墙作用范围 |
| 提示 Permission denied | 先看报错账户。B 只接受 A 配置的公钥。C 用原来的登录方式。不要把私钥拷到 B |
| 提示 administratively prohibited | 校对 C 的真实 IP、端口和 B 的 PermitOpen。目标必须完全一致，不要关闭限制 |
| 主机指纹突然不同 | 立即停止。检查是否换实例、重装系统或连错机器，先向平台核实，不跳过校验 |
| 显示 DERP | Tailscale 在中继传输。延迟可能更高，仍可继续测试 SSH |
| 平台重新分配了端口 | 更新 B 的精确 PermitOpen 和 A 的端口。由管理员在 B 先检查 `sshd -t` 成功后再重启新服务，不重复安装 |
| 安装失败或需重启 | 在 B 核查 Windows 可选功能、服务、规则和账户状态。不要用删除配置、放开防火墙或关闭签名校验来排错 |
| 服务启动后退出，出现 1067 或 7034 | 先看 OpenSSH 事件。即使管理员运行 `sshd -t` 成功，系统服务也可能拒绝主机私钥。[微软的权限说明](https://github.com/PowerShell/Win32-OpenSSH/wiki/Security-protection-of-various-files-in-win32-openssh)要求主机私钥归 SYSTEM 或 Administrators 组所有，只有这两个主体可以访问。新安装会检查并收紧新建主机私钥的权限。已有密钥需单独核对，勿重新生成。 |

<a id="stop"></a>
## 停用和恢复

仅在确认这是由本项目新建的独立服务后操作。在 B 的本地或独立远程桌面上执行，不能依赖即将断开的 SSH。若改过账户名请相应替换。

```powershell
Stop-Service sshd
Set-Service sshd -StartupType Disabled
Disable-NetFirewallRule -Name OpenSSH-Server-In-TCP
Disable-LocalUser -Name campus-relay
```

A 的配置中只移除自己新增的两个 Host 段。验证 A 已无法通过 B 登录。上述步骤保留 Windows 组件、账户、主机密钥与配置。若确定没有其他用途，按 [微软卸载指南](https://learn.microsoft.com/windows-server/administration/openssh/openssh_install_firstuse) 人工卸载组件，保留恢复材料，另行评估账户和文件。恢复访问前先核对设备归属、校园网权限、公钥、端口与防火墙范围，切勿直接启用旧规则。

<a id="ai"></a>
## 复制给 AI 的提示词

### 第一次配置

```text
请帮我用 Campus SSH Bridge 连接我获准访问的内网 GPU 服务器。
先读 README 和两个 PowerShell 脚本，确认眼前设备是 A（随身电脑）还是 B（学校常开电脑）。
用小白能懂的话，每次告诉我在哪台机器做什么、成功会看到什么。
先查 B 到目标端口，再查 A 到 B。用本地 .pub 公钥，绝不索要私钥、密码或令牌。
先做 PlanOnly 和只读检查，给我看拟变更清单。发现已有 SSH 配置就保留并停止安装。
只允许我的一台客户端转发到一个目标，禁止公网映射、整个校园网路由或跳过主机指纹。
等我确认后再安装。用手机热点验证真实目标的 hostname 和显卡，明确哪些步骤尚未实测。
不要把实际地址、账户、密钥、日志、截图或私人配置上传到公开仓库。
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
| [tests/Offline.ps1](tests/Offline.ps1) | 运行 `powershell.exe -NoProfile -File .\tests\Offline.ps1`，不安装、不联网 |
| [插图提示词](docs/illustrations.md) | 两张 AI 手绘图的制作说明和完整提示词 |

本项目组合了 [Tailscale](https://tailscale.com/docs/install/windows)、[Windows OpenSSH](https://learn.microsoft.com/windows-server/administration/openssh/openssh-server-configuration)、[OpenSSH ProxyJump](https://man.openbsd.org/ssh_config#ProxyJump)、[sshd 转发与会话限制](https://man.openbsd.org/sshd_config#PermitOpen) 和 [Windows 防火墙](https://learn.microsoft.com/powershell/module/netsecurity/set-netfirewallrule)。它是独立的社区教程，不包含上述软件的二进制文件，未获厂商背书。脚本和文档采用 [MIT 许可证](LICENSE)。
