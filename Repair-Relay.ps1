#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ClientIP,
    [Parameter(Mandatory)][string]$RelayIP,
    [Parameter(Mandatory)][string]$PublicKey,
    [string]$RelayUser='campus-relay',
    [switch]$Apply
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Bridge.ps1"
. "$PSScriptRoot\Relay.Windows.ps1"
$key=Get-CampusPublicKey $PublicKey
function Get-CampusRecoveryState {
    $s=Get-CampusRelayState $ClientIP $RelayIP $RelayUser -Disabled
    if ([IO.File]::ReadAllText($s.PublicKey).TrimEnd() -cne $key) {throw 'Client public key mismatch.'}
    return $s
}
$state=Get-CampusRecoveryState
$dir=Split-Path -Parent $state.Path
$paths=foreach ($name in 'ssh_host_ed25519_key','ssh_host_ecdsa_key','ssh_host_rsa_key') {
    $path=Join-Path $dir $name
    if (Test-Path -LiteralPath $path) {$path}
}
foreach ($path in $paths) {
    $acl=Get-Acl -LiteralPath $path
    Write-Host "$path owner=$($acl.Owner)"
    $acl.Access | Format-Table IdentityReference,FileSystemRights,AccessControlType
    Set-CampusKeyDescriptor $acl # In memory only. Reject unknown owners before writing.
}
Write-Host $state.Lines[-1]
if (!$Apply) {Write-Host 'Preview only. No files or services changed.'; return}
if ((Read-Host 'Restrict host keys and re-enable this bridge? Type REPAIR') -cne 'REPAIR') {return}
$again=Get-CampusRecoveryState
if ([Convert]::ToBase64String($state.Original) -cne [Convert]::ToBase64String($again.Original) -or $state.Account.SID -ne $again.Account.SID) {
    throw 'Bridge changed during confirmation.'
}
foreach ($path in $paths) {Protect-CampusHostKey $path}
Assert-CampusSyntax $state.Path
try {
    Set-Service sshd -StartupType Manual
    Start-Service sshd
    Wait-CampusListener
    Enable-LocalUser -SID $state.Account.SID
    Set-Service sshd -StartupType Automatic
    Enable-NetFirewallRule -Name $state.Rule
} catch {
    Disable-NetFirewallRule -Name $state.Rule -ErrorAction Continue
    Disable-LocalUser -SID $state.Account.SID -ErrorAction Continue
    Stop-Service sshd -ErrorAction SilentlyContinue
    Set-Service sshd -StartupType Disabled -ErrorAction Continue
    throw
}
Write-Host 'Ready. Verify the original fingerprint before connecting.'
& "$env:WINDIR\System32\OpenSSH\ssh-keygen.exe" -lf ($state.HostKey+'.pub')
