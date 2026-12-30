#Requires -Version 5.1
# Local inventory for Codex. No SSH connection, service change or credential read.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
if ($env:OS -ne 'Windows_NT') {throw 'Use the Windows computer you want to configure.'}
$me=[Security.Principal.WindowsIdentity]::GetCurrent()
$admin=([Security.Principal.WindowsPrincipal]::new($me)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$ts=Get-Command tailscale.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$tsFile=Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
if (!(Test-Path -LiteralPath $tsFile) -and $ts) {$tsFile=$ts.Source}
$tsState='not installed'
if (Test-Path -LiteralPath $tsFile) {
    $tsState='no local IPv4'
    $ip=@(& $tsFile ip -4 2>$null)
    if ($LASTEXITCODE -eq 0 -and $ip -match '^100\.') {$tsState='local IPv4 present'}
}
$cfg=Join-Path $env:ProgramData 'ssh\sshd_config'
$service=Get-Service sshd -ErrorAction SilentlyContinue
$serviceState=if ($service) {$service.Status.ToString()} else {'not detected'}
$kind='not detected'
try {
    if (Test-Path -LiteralPath $cfg) {
        $kind='other configuration'
        $item=Get-Item -LiteralPath $cfg -Force
        if (!$item.LinkType -and !($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
            (Get-Content -LiteralPath $cfg -TotalCount 1) -ceq '# campus-ssh-bridge v1') {
            $kind='project marker found'
        }
    }
} catch {$kind='unknown or inaccessible'}
$client=Join-Path $HOME '.ssh\config'
$pub=Join-Path $HOME '.ssh\id_ed25519.pub'
$hasJump=$false
if (Test-Path -LiteralPath $client -PathType Leaf) {
    $item=Get-Item -LiteralPath $client -Force
    if (!$item.LinkType -and !($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        $hasJump=[bool](Select-String -LiteralPath $client -Pattern '^\s*ProxyJump[\s=]+(?!none\s*$)\S+' -Quiet -ErrorAction SilentlyContinue)
    }
}
$hint=if ($kind -eq 'project marker found') {'possible relay'} elseif ($service -or $kind -ne 'not detected') {'review existing SSH first'} elseif ($hasJump) {'possible client'} else {'unknown'}
[pscustomobject]@{
    RoleHint=$hint
    Administrator=$admin
    Process64Bit=[Environment]::Is64BitProcess
    Tailscale=$tsState
    SSHClient=[bool](Get-Command ssh.exe -CommandType Application -ErrorAction SilentlyContinue)
    ClientConfigPresent=(Test-Path -LiteralPath $client -PathType Leaf)
    ProxyJumpRulePresent=$hasJump
    Ed25519PublicKeyPresent=(Test-Path -LiteralPath $pub -PathType Leaf)
    SSHService=$serviceState
    ServerConfig=$kind
}
