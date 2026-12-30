#Requires -Version 5.1
# Windows + OpenSSH client only. No network, live services or user config.
[CmdletBinding()]
param([string]$ScratchRoot=[IO.Path]::GetTempPath())
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. "$root\Bridge.ps1"
. "$root\Relay.Windows.ps1"
$base=(Get-Item -LiteralPath $ScratchRoot -Force).FullName
$work=Join-Path $base ('campus-test-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -Path $work -ItemType Directory
$clientFile=Join-Path $work 'client.conf'
$cfg=Join-Path $work 'relay.conf'
try {
    $targets=@('192.168.50.8','192.168.50.9','192.168.50.10','192.168.50.11','192.168.50.12','192.168.50.13')
    $text=& "$root\New-ClientConfig.ps1" -RelayIP 100.90.0.2 -TargetIP $targets -UseOriginalCommand
    [IO.File]::WriteAllText($clientFile,$text+[Environment]::NewLine,[Text.Encoding]::ASCII)
    foreach ($ip in $targets) {
        foreach ($number in 1,22,2222,65535) {
            $settings=@(ssh.exe -G -F $clientFile -p $number "demo@$ip")
            if ($LASTEXITCODE -ne 0 -or $settings -notcontains "port $number" -or
                $settings -notcontains "hostname $ip" -or $settings -notcontains 'user demo' -or
                $settings -notcontains 'proxyjump campus-bridge') {throw "Route mismatch $ip $number"}
        }
    }
    $negative=@(ssh.exe -G -F $clientFile 192.168.50.14)
    if ($LASTEXITCODE -ne 0 -or $negative -match '^proxyjump ') {throw 'Unlisted target forwarded.'}
    $original=@(New-CampusConfig 'campus-relay' $targets[0] '2222')
    $next=@(New-CampusConfig 'campus-relay' $targets '*')
    [IO.File]::WriteAllLines($cfg,[string[]]$original,[Text.Encoding]::ASCII)
    $snapshot=[pscustomobject]@{Path=$cfg;Original=[IO.File]::ReadAllBytes($cfg)}
    $check={param($file) Assert-CampusConfig ([IO.File]::ReadAllLines($file)) 'campus-relay'}
    $attempts=[System.Collections.Generic.List[string]]::new()
    $retry={
        $attempts.Add([IO.File]::ReadAllLines($cfg)[-1])
        if ($attempts.Count -eq 1) {throw 'Simulated restart failure.'}
    }
    $restored=$false
    try {Invoke-CampusUpdate $snapshot $next $check $retry} catch {
        if ($_.Exception.Message -notmatch 'Previous configuration and service restored') {throw}
        $restored=$true
    }
    if (!$restored -or $attempts.Count -ne 2 -or $attempts[0] -ne $next[-1] -or $attempts[1] -ne $original[-1] -or
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($cfg)) -cne [Convert]::ToBase64String($snapshot.Original)) {
        throw 'Rollback failed.'
    }
    $denied=$false
    try {Invoke-CampusUpdate $snapshot ($next+@('Unexpected')) $check {throw 'Should not restart.'}} catch {
        if ($_.Exception.Message -notmatch 'Missing project') {throw}
        $denied=$true
    }
    if (!$denied) {throw 'Accepted malformed file.'}
    Invoke-CampusUpdate $snapshot $next $check {}
    if (([IO.File]::ReadAllLines($cfg) -join '|') -cne ($next -join '|')) {throw 'Update failed.'}
    $stale=$false
    try {Invoke-CampusUpdate $snapshot $original $check {throw 'Should not restart.'}} catch {
        if ($_.Exception.Message -notmatch 'Configuration changed') {throw}
        $stale=$true
    }
    if (!$stale) {throw 'Stale update allowed.'}
    Write-Host 'PASS: 24 ssh -G routes, unlisted IP, validation, file replacement, simulated rollback and stale edit'
} finally {
    # Only the two files created by the test. A nonempty folder is never removed recursively.
    [IO.File]::Delete($cfg)
    [IO.File]::Delete($clientFile)
    [IO.Directory]::Delete($work,$false)
}
