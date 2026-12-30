#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Fixed')]
param(
    [Parameter(Mandatory)][string]$ClientIP,
    [Parameter(Mandatory)][string]$RelayIP,
    [Parameter(Mandatory)][string[]]$TargetIP,
    [Parameter(Mandatory,ParameterSetName='Fixed')][ValidateRange(1,65535)][int]$TargetPort,
    [Parameter(Mandatory,ParameterSetName='Dynamic')][switch]$AllPorts,
    [string]$RelayUser='campus-relay',
    [switch]$PlanOnly,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Bridge.ps1"
. "$PSScriptRoot\Relay.Windows.ps1"
if ($PlanOnly -and $Apply) {throw 'Choose one mode.'}
Assert-CampusPair $ClientIP $RelayIP
$port=if ($AllPorts) {'*'} else {[string]$TargetPort}
$plan=@(New-CampusConfig $RelayUser $TargetIP $port)
if ($PlanOnly) {return $plan}

$state=Get-CampusRelayState $ClientIP $RelayIP $RelayUser
Assert-CampusSyntax $state.Path
Write-Host "Current: $($state.Lines[-1])"
Write-Host "Replace: $($plan[-1])"
if ($plan[-1] -ceq $state.Lines[-1]) {Write-Host 'Already configured.'; return}
if (!$Apply) {Write-Host 'Preview only. Nothing changed.'; return}
if ($AllPorts) {Write-Warning 'Every TCP service on the listed addresses will be reachable via this account.'}
if ((Read-Host 'Replace the entire list and restart sshd? Existing sessions may disconnect. Type UPDATE') -cne 'UPDATE') {
    Write-Host 'Cancelled.'; return
}
# Recheck the service, account and firewall after interactive confirmation.
$current=Get-CampusRelayState $ClientIP $RelayIP $RelayUser
if ([Convert]::ToBase64String($state.Original) -cne [Convert]::ToBase64String($current.Original)) {throw 'Configuration changed during confirmation.'}
Invoke-CampusUpdate $current $plan {param($file) Assert-CampusSyntax $file} {
    Restart-Service -Name sshd
    Wait-CampusListener
}
Write-Host "Ready. $($plan[-1])"
