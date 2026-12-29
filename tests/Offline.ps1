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
# Exercise the descriptor logic in memory. Never create a host key or touch machine ACLs.
$tree=[scriptblock]::Create((Get-Content -LiteralPath $install -Raw)).Ast
$helper=$tree.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Set-CampusKeyDescriptor'},$true)
if (!$helper) {throw 'Missing host key permissions helper.'}
. ([scriptblock]::Create($helper.Extent.Text))
$sample=[Security.AccessControl.FileSecurity]::new()
$creator=[Security.Principal.WindowsIdentity]::GetCurrent().User
$sample.SetOwner($creator)
$sample.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($creator,'Modify','Allow'))
foreach ($pass in 1,2) {
    Set-CampusKeyDescriptor $sample
    $type=[Security.Principal.SecurityIdentifier]
    $rules=@($sample.GetAccessRules($true,$true,$type))
    $trusted=@($rules | Where-Object {$_.AccessControlType -eq 'Allow' -and $_.FileSystemRights -eq 'FullControl'} | ForEach-Object {$_.IdentityReference.Value})
    if ($sample.GetOwner($type).Value -ne 'S-1-5-32-544' -or !$sample.AreAccessRulesProtected -or $rules.Count -ne 2 -or
        $trusted -notcontains 'S-1-5-18' -or $trusted -notcontains 'S-1-5-32-544') {throw 'Unexpected host key permissions.'}
}
$sample.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-1-0'))
Assert-Blocked {Set-CampusKeyDescriptor $sample}
Write-Host 'PASS: offline validation, config generation and host key ACLs'
