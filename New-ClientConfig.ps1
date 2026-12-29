#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RelayIP,
    [Parameter(Mandatory)][string]$TargetIP,
    [Parameter(Mandatory)][ValidateRange(1,65535)][int]$TargetPort,
    [Parameter(Mandatory)][string]$TargetUser,
    [string]$RelayUser = 'campus-relay'
)
$ErrorActionPreference = 'Stop'
if ($TargetUser -cnotmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}\z' -or
    $RelayUser -cnotmatch '^[a-z][a-z0-9-]{0,18}\z') {throw 'Invalid account name.'}
foreach ($value in @($RelayIP,$TargetIP)) {
    $ip = $null
    if (![ipaddress]::TryParse($value,[ref]$ip) -or $ip.AddressFamily -ne 'InterNetwork' -or $ip.ToString() -cne $value) {
        throw 'Expected canonical IPv4 address.'
    }
}
if ($RelayIP -notmatch '^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.' -or $RelayIP -eq '100.100.100.100') {throw 'Expected a Tailscale address.'}
if ($TargetIP -notmatch '^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)') {throw 'Expected a private server address.'}
@"
Host campus-bridge
    HostName $RelayIP
    Port 22
    User $RelayUser
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
    ForwardAgent no
    StrictHostKeyChecking ask
    ConnectTimeout 15

Host gpu-away
    HostName $TargetIP
    Port $TargetPort
    User $TargetUser
    ProxyJump campus-bridge
    ForwardAgent no
    StrictHostKeyChecking ask
    ConnectTimeout 25
    ServerAliveInterval 30
    ServerAliveCountMax 3
"@
