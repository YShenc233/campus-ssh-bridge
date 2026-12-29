#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ClientIP,
    [Parameter(Mandatory)][string]$RelayIP,
    [Parameter(Mandatory)][string]$TargetIP,
    [Parameter(Mandatory)][ValidateRange(1,65535)][int]$TargetPort,
    [Parameter(Mandatory)][string]$PublicKey,
    [ValidatePattern('^[a-z][a-z0-9-]{0,18}$')][string]$RelayUser = 'campus-relay',
    [switch]$Apply,
    [switch]$PlanOnly
)
$ErrorActionPreference = 'Stop'
function Test-CampusIPv4([string]$Address) {
    $parsed = $null
    if (![ipaddress]::TryParse($Address,[ref]$parsed)) {return $false}
    return ($parsed.AddressFamily -eq 'InterNetwork' -and $parsed.ToString() -ceq $Address)
}
function Test-OverlayIP([string]$Address) {
    if (!(Test-CampusIPv4 $Address)) {return $false}
    $bytes = ([ipaddress]$Address).GetAddressBytes()
    return ($bytes[0] -eq 100 -and $bytes[1] -ge 64 -and $bytes[1] -le 127 -and $Address -ne '100.100.100.100')
}
if ($PlanOnly -and $Apply) {throw 'Choose one mode.'}
if (!(Test-OverlayIP $ClientIP) -or !(Test-OverlayIP $RelayIP) -or $ClientIP -eq $RelayIP) {
    throw 'Use two distinct Tailscale IPv4 addresses.'
}
if (!(Test-CampusIPv4 $TargetIP) -or $TargetIP -notmatch '^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)') {
    throw 'Use the private IPv4 address of an authorized campus server.'
}
if ($RelayUser -cnotmatch '^[a-z][a-z0-9-]{0,18}\z') {throw 'Use a lowercase local account name.'}
if ($PublicKey -cnotmatch '\Assh-ed25519 (AAAAC3NzaC1lZDI1NTE5AAAAI[A-Za-z0-9+/]{43})(?: [^\r\n]*)?\z') {
    throw 'Expected one OpenSSH ssh-ed25519 public key from a .pub file.'
}
$key = 'ssh-ed25519 ' + $Matches[1]
$destination = '{0}:{1}' -f $TargetIP,$TargetPort
$config = @(
    '# campus-ssh-bridge v1'
    'AddressFamily inet'
    'Port 22'
    'HostKey __PROGRAMDATA__/ssh/ssh_host_ed25519_key'
    "AllowUsers $RelayUser"
    'AuthenticationMethods publickey'
    'PubkeyAuthentication yes'
    'PasswordAuthentication no'
    'AuthorizedKeysFile __PROGRAMDATA__/ssh/campus_bridge.pub'
    'MaxSessions 0'
    'AllowAgentForwarding no'
    'AllowTcpForwarding local'
    "PermitOpen $destination"
)
if ($PlanOnly) {return $config}
if ($env:OS -ne 'Windows_NT' -or ![Environment]::Is64BitProcess) {throw 'Open 64-bit Windows PowerShell on the relay.'}
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if (!([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run as administrator on the relay PC.'
}
$ts = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
$ssh = Join-Path $env:WINDIR 'System32\OpenSSH'
$dir = Join-Path $env:ProgramData 'ssh'
$cfg = Join-Path $dir 'sshd_config'
$pub = Join-Path $dir 'campus_bridge.pub'
$hostkey = Join-Path $dir 'ssh_host_ed25519_key'
$rule = 'OpenSSH-Server-In-TCP'
$capName = 'OpenSSH.Server~~~~0.0.1.0'
if (!(Test-Path -LiteralPath $ts) -or ((& $ts ip -4) -notcontains $RelayIP)) {
    throw 'Wrong PC or Tailscale profile. Run tailscale ip -4 on the relay.'
}
if (!(Test-NetConnection -ComputerName $TargetIP -Port $TargetPort -InformationLevel Quiet -WarningAction SilentlyContinue)) {
    throw 'Relay cannot reach the target. Check campus network and instance first.'
}
function Assert-CampusClean {
    if ((Test-Path -LiteralPath $dir) -and ((Get-Item -Force -LiteralPath $dir).Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unexpected SSH directory link.'}
    foreach ($item in @($cfg,$pub,$hostkey,($hostkey+'.pub'))) {
        if (Test-Path -LiteralPath $item) {throw "Existing file: $item. Preserve it and review manually."}
    }
    if (Get-LocalUser | Where-Object Name -eq $RelayUser) {throw 'Relay account already exists. No changes to existing accounts.'}
    if (Get-NetTCPConnection -State Listen | Where-Object LocalPort -eq 22) {throw 'TCP 22 is already in use.'}
}
Assert-CampusClean
$cap = Get-WindowsCapability -Online -Name $capName
if ($cap.State -ne 'NotPresent' -or (Get-Service sshd -ErrorAction SilentlyContinue) -or
    (Get-NetFirewallRule -Name $rule -ErrorAction SilentlyContinue)) {
    throw 'Existing or pending SSH installation. This installer is for a clean PC only.'
}
Write-Host "Preflight OK on $env:COMPUTERNAME. $ClientIP -> $RelayIP (22) -> $destination"
if (!$Apply) {Write-Host 'Read-only check finished. No changes.'; return}
if ((Read-Host 'Install OpenSSH, create a dedicated local user and limit SSH forwarding? Type INSTALL') -cne 'INSTALL') {
    Write-Host 'Cancelled.'; return
}
$created = $false
$installed = $false
try {
    $result = Add-WindowsCapability -Online -Name $capName
    $installed = $true
    if (Get-NetFirewallRule -Name $rule -ErrorAction SilentlyContinue) {Disable-NetFirewallRule -Name $rule}
    Set-Service -Name sshd -StartupType Disabled
    if ((Get-Service sshd).Status -ne 'Stopped') {Stop-Service sshd}
    if ($result.RestartNeeded) {throw 'Restart required. Leave sshd disabled and review before continuing.'}
    Assert-CampusClean
    if (!(Test-Path -LiteralPath $dir)) {New-Item -Path $dir -ItemType Directory | Out-Null}
    if (!(Test-Path -LiteralPath "$ssh\ssh-keygen.exe")) {throw 'Windows OpenSSH Client is required for ssh-keygen.'}
    if (!(Get-NetFirewallRule -Name $rule -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -Name $rule -DisplayName 'OpenSSH Server (campus bridge)' -Enabled False -Protocol TCP -LocalPort 22 -Action Allow -Direction Inbound | Out-Null
    }
    Set-NetFirewallRule -Name $rule -LocalAddress $RelayIP -RemoteAddress $ClientIP -Protocol TCP -LocalPort 22 -Enabled False -Profile Any -Action Allow -Direction Inbound
    $scope = Get-NetFirewallRule -Name $rule | Get-NetFirewallAddressFilter
    if (($scope.RemoteAddress -join ',') -ne $ClientIP -or ($scope.LocalAddress -join ',') -ne $RelayIP) {throw 'Firewall scope mismatch.'}
    $bytes = New-Object byte[] 36
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {$rng.GetBytes($bytes)} finally {$rng.Dispose()}
    $password = ConvertTo-SecureString ('Aa!9'+[Convert]::ToBase64String($bytes)) -AsPlainText -Force
    $account = New-LocalUser -Name $RelayUser -Password $password -Description 'Campus SSH bridge (forwarding only)' -UserMayNotChangePassword
    $created = $true
    $password.Dispose()
    $adminSID = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    if (Get-LocalGroupMember -SID $adminSID | Where-Object {$_.SID -eq $account.SID}) {throw 'Unexpected administrator membership.'}
    function Write-CampusFile([string]$Path,[string[]]$Lines) {
        $stream = [IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            $data = [Text.Encoding]::ASCII.GetBytes(($Lines -join [Environment]::NewLine)+[Environment]::NewLine)
            $stream.Write($data,0,$data.Length)
        } finally {$stream.Dispose()}
        & "$env:WINDIR\System32\icacls.exe" $Path /inheritance:r /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F' | Out-Null
        if ($LASTEXITCODE -ne 0) {throw 'Could not protect SSH files.'}
    }
    Write-CampusFile $pub @($key)
    Write-CampusFile $cfg $config
    & "$ssh\ssh-keygen.exe" -A
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath ($hostkey+'.pub'))) {throw 'Host key generation failed.'}
    & "$ssh\sshd.exe" -t -f $cfg
    if ($LASTEXITCODE -ne 0) {throw 'sshd configuration check failed.'}
    Set-Service sshd -StartupType Manual
    Start-Service sshd
    if (!(Get-NetTCPConnection -LocalPort 22 -State Listen -ErrorAction Stop)) {throw 'No SSH listener.'}
    Enable-NetFirewallRule -Name $rule
    Set-Service sshd -StartupType Automatic
    Write-Host 'Ready. Compare this host fingerprint on your client before trusting it:'
    & "$ssh\ssh-keygen.exe" -lf ($hostkey+'.pub')
} catch {
    if ($installed) {
        Disable-NetFirewallRule -Name $rule -ErrorAction SilentlyContinue
        Stop-Service sshd -ErrorAction SilentlyContinue
        Set-Service sshd -StartupType Disabled -ErrorAction SilentlyContinue
    }
    if ($created) {Disable-LocalUser -Name $RelayUser -ErrorAction SilentlyContinue}
    throw
}
