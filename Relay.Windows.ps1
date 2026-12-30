function Set-CampusKeyDescriptor([Security.AccessControl.FileSecurity]$acl) {
    $sid=[Security.Principal.SecurityIdentifier]
    $admins='S-1-5-32-544'
    $system='S-1-5-18'
    $operator=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    if ($acl.GetOwner($sid).Value -notin @($admins,$system,$operator)) {throw 'Unexpected key owner. Review locally.'}
    $acl.SetOwner([Security.Principal.SecurityIdentifier]::new($admins))
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($ace in $acl.GetAccessRules($true,$false,$sid)) {
        if ($ace.AccessControlType -eq 'Deny') {throw 'Unexpected explicit deny on host key.'}
        $acl.RemoveAccessRuleSpecific($ace)
    }
    foreach ($id in $system,$admins) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($id),'FullControl','Allow'))
    }
}
function Protect-CampusHostKey([string]$Path) {
    $file=Get-Item -LiteralPath $Path -Force
    if ($file.PSIsContainer -or $file.Name -notmatch '^ssh_host_(ed25519|ecdsa|rsa)_key$' -or
        ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.LinkType) {throw 'Unexpected host key file.'}
    $sid=[Security.Principal.SecurityIdentifier]
    $admins='S-1-5-32-544'
    $system='S-1-5-18'
    $acl=Get-Acl -LiteralPath $Path
    Set-CampusKeyDescriptor $acl
    Set-Acl -LiteralPath $Path -AclObject $acl
    $fresh=Get-Acl -LiteralPath $Path
    $rules=@($fresh.GetAccessRules($true,$true,$sid))
    $allowed=@($rules | Where-Object {$_.AccessControlType -eq 'Allow' -and $_.FileSystemRights -eq 'FullControl'} | ForEach-Object {$_.IdentityReference.Value})
    if (!$fresh.AreAccessRulesProtected -or $fresh.GetOwner($sid).Value -ne $admins -or
        $rules.Count -ne 2 -or $allowed -notcontains $system -or $allowed -notcontains $admins) {throw 'Key permission verification failed.'}
    Write-Host "Verified $($file.Name) permissions."
}
function Wait-CampusListener {
    $listener=$null
    for ($attempt=0; $attempt -lt 15; $attempt++) {
        $service=Get-CimInstance Win32_Service -Filter "Name='sshd'"
        if ($service.State -eq 'Stopped') {throw "sshd stopped. Exit code $($service.ExitCode)"}
        if ($service.State -eq 'Running') {
            $listener=Get-NetTCPConnection -LocalPort 22 -State Listen -OwningProcess $service.ProcessId -ErrorAction SilentlyContinue
            if ($listener) {break}
        }
        Start-Sleep -Seconds 1
    }
    if (!$listener) {throw 'No SSH listener owned by sshd.'}
}

function Assert-CampusSyntax([string]$Path) {
    $exe = Join-Path $env:WINDIR 'System32\OpenSSH\sshd.exe'
    & $exe -t -f $Path
    if ($LASTEXITCODE -ne 0) {throw 'sshd -t rejected the configuration.'}
}

function Get-CampusRelayState([string]$ClientIP,[string]$RelayIP,[string]$RelayUser,[switch]$Disabled) {
    Assert-CampusPair $ClientIP $RelayIP
    Assert-CampusUser $RelayUser
    $me = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (![Environment]::Is64BitProcess -or !([Security.Principal.WindowsPrincipal]::new($me)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Open 64-bit administrator Windows PowerShell on the relay.'
    }
    $ts = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
    if ((& $ts ip -4) -notcontains $RelayIP) {throw 'Wrong relay or network.'}
    $dir = Join-Path $env:ProgramData 'ssh'
    $cfg = Join-Path $dir 'sshd_config'
    $pub = Join-Path $dir 'campus_bridge.pub'
    $hostKey = Join-Path $dir 'ssh_host_ed25519_key'
    foreach ($path in @($dir,$cfg,$pub,$hostKey,($hostKey+'.pub'))) {
        $item = Get-Item -LiteralPath $path -Force
        if ($item.LinkType -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unexpected link.'}
    }
    $original = [IO.File]::ReadAllBytes($cfg)
    $lines = [IO.File]::ReadAllLines($cfg)
    Assert-CampusConfig $lines $RelayUser
    $null = Get-CampusPublicKey ([IO.File]::ReadAllText($pub).TrimEnd())
    $account = Get-LocalUser -Name $RelayUser
    if ($account.Description -ne 'Campus SSH bridge (forwarding only)' -or
        (Get-LocalGroupMember -SID 'S-1-5-32-544' | Where-Object {$_.SID -eq $account.SID})) {
        throw 'Unexpected relay account or administrator membership.'
    }
    $svc = Get-CimInstance Win32_Service -Filter "Name='sshd'"
    $exe = Join-Path $env:WINDIR 'System32\OpenSSH\sshd.exe'
    if (!$svc -or [Environment]::ExpandEnvironmentVariables($svc.PathName.Trim('"')) -ne $exe -or $svc.StartName -ne 'LocalSystem') {
        throw 'Unexpected service path or identity.'
    }
    $rule = Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP'
    $addr = $rule | Get-NetFirewallAddressFilter
    $port = $rule | Get-NetFirewallPortFilter
    if ($rule.Action -ne 'Allow' -or $rule.Direction -ne 'Inbound' -or
        ($addr.LocalAddress -join ',') -ne $RelayIP -or ($addr.RemoteAddress -join ',') -ne $ClientIP -or
        ($port.LocalPort -join ',') -ne '22' -or $port.Protocol -ne 'TCP') {throw 'Unexpected firewall scope.'}
    if ($Disabled) {
        if ($svc.State -ne 'Stopped' -or $svc.StartMode -ne 'Disabled' -or $account.Enabled -or $rule.Enabled -ne 'False') {
            throw 'Recovery expects the stopped, disabled state left by the installer.'
        }
        if (Get-NetTCPConnection -State Listen | Where-Object LocalPort -eq 22) {throw 'Port 22 is in use.'}
    } elseif ($svc.State -ne 'Running' -or !$account.Enabled -or $rule.Enabled -ne 'True') {
        throw 'Updating requires a working bridge.'
    }
    return [pscustomobject]@{ Path=$cfg; Original=$original; Lines=$lines; PublicKey=$pub; HostKey=$hostKey; Account=$account; Rule=$rule.Name }
}

# Validate a sibling file before replacement. Keep a protected rollback copy until
# the service has restarted and the listener belongs to sshd.
function Invoke-CampusUpdate($State,[string[]]$Lines,[scriptblock]$Validate,[scriptblock]$Restart) {
    $cfg = $State.Path
    $temp = "$cfg.$([guid]::NewGuid()).pending"
    $backup = "$temp.previous"
    $stream = [IO.File]::Open($temp,'CreateNew','Write','None')
    try {
        try {
            $bytes = [Text.Encoding]::ASCII.GetBytes(($Lines -join [Environment]::NewLine)+[Environment]::NewLine)
            $stream.Write($bytes,0,$bytes.Length)
        } finally {$stream.Dispose()}
        Set-Acl -LiteralPath $temp -AclObject (Get-Acl -LiteralPath $cfg)
        & $Validate $temp
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($cfg)) -cne [Convert]::ToBase64String($State.Original)) {
            throw 'Configuration changed. Check the new version first.'
        }
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($temp)) -cne [Convert]::ToBase64String($bytes)) {
            throw 'Candidate file changed.'
        }
        [IO.File]::Replace($temp,$cfg,$backup)
        try {
            & $Restart
        } catch {
            $reason=$_.Exception.Message
            try {
                [IO.File]::Replace($backup,$cfg,$temp)
                & $Restart
            } catch {
                throw "Recovery incomplete. Check $cfg and $backup locally. $($_.Exception.Message)"
            }
            throw "Previous configuration and service restored. Update failed: $reason"
        }
        [IO.File]::Delete($backup)
    } finally {
        if ([IO.File]::Exists($temp)) {[IO.File]::Delete($temp)}
    }
}
