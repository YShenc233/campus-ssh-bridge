#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Alias')]
param(
    [Parameter(Mandatory)][string]$RelayIP,
    [Parameter(Mandatory)][string[]]$TargetIP,
    [Parameter(Mandatory,ParameterSetName='Alias')][ValidateRange(1,65535)][int]$TargetPort,
    [Parameter(Mandatory,ParameterSetName='Alias')][string]$TargetUser,
    [string]$RelayUser = 'campus-relay',
    [Parameter(Mandatory,ParameterSetName='Original')][switch]$UseOriginalCommand
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Bridge.ps1"
Assert-CampusAddress $RelayIP -Overlay
Assert-CampusTargets $TargetIP
Assert-CampusUser $RelayUser
if (!$UseOriginalCommand -and ($TargetIP.Count -ne 1 -or $TargetUser -cnotmatch '\A[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}\z')) {
    throw 'Alias mode requires one address and a valid target user.'
}
$destination=if ($UseOriginalCommand) {
    'Host ' + ($TargetIP -join ' ')
} else {
    @(
        'Host gpu-away'
        "    HostName $($TargetIP[0])"
        "    Port $TargetPort"
        "    User $TargetUser"
    ) -join [Environment]::NewLine
}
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

$destination
    ProxyJump campus-bridge
    ForwardAgent no
    StrictHostKeyChecking ask
    ConnectTimeout 25
    ServerAliveInterval 30
    ServerAliveCountMax 3
"@
