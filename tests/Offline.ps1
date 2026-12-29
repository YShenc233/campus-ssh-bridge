# No network, changes to SSH, local accounts, installations or elevation.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$install = Join-Path $root 'Install-Relay.ps1'
$client = Join-Path $root 'New-ClientConfig.ps1'
$key = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI' + ('A' * 43)
$p = @{ClientIP='100.90.0.1'; RelayIP='100.90.0.2'; TargetIP='192.168.50.8'; TargetPort=2222; PublicKey=$key}
$plan = & $install @p -PlanOnly
foreach ($line in @('MaxSessions 0','PermitOpen 192.168.50.8:2222','AllowTcpForwarding local','PasswordAuthentication no','AuthenticationMethods publickey','AllowUsers campus-relay')) {
    if ($plan -cnotcontains $line) {throw "Missing: $line"}
}
function Assert-Blocked([scriptblock]$Case) {
    try {& $Case | Out-Null} catch {return}
    throw 'Invalid input was accepted.'
}
foreach ($x in @($p.RelayIP,'100.63.0.2','100.128.1.1','100.100.100.100','127.0.0.1','100.64.1.256')) {
    $q=$p.Clone()
    $q.ClientIP=$x
    Assert-Blocked { & $install @q -PlanOnly }
}
foreach ($x in @('192.0.2.1','10.0.0.1:22','10.0.0.1/24',('10.0.0.1'+[char]10+'AllowUsers *'))) {
    $q=$p.Clone()
    $q.TargetIP=$x
    Assert-Blocked { & $install @q -PlanOnly }
}
$q=$p.Clone()
$q.PublicKey=$key+[char]10+$key
Assert-Blocked { & $install @q -PlanOnly }
Assert-Blocked { & $install @p -PlanOnly -Apply }
$c=@{RelayIP=$p.RelayIP; TargetIP=$p.TargetIP; TargetPort=2222; TargetUser='demo'}
$config=& $client @c
if ($config -notmatch 'ProxyJump campus-bridge' -or $config -notmatch 'Host gpu-away' -or $config -notmatch 'Port 2222') {throw 'Bad host config'}
$c.TargetUser='user'+[char]10+'ProxyCommand bad'
Assert-Blocked { & $client @c }
Write-Host 'PASS: offline validation and config generation'
