# Shared by the installer, client generator and maintenance scripts.
# These functions never access the network or change the machine.
function Assert-CampusAddress([string]$Address, [switch]$Overlay) {
    $parsed = $null
    if (![ipaddress]::TryParse($Address,[ref]$parsed) -or
        $parsed.AddressFamily -ne 'InterNetwork' -or $parsed.ToString() -cne $Address) {
        throw 'Expected a canonical IPv4 address.'
    }
    if ($Overlay) {
        $bytes = $parsed.GetAddressBytes()
        if ($bytes[0] -ne 100 -or $bytes[1] -lt 64 -or $bytes[1] -gt 127 -or $Address -eq '100.100.100.100') {
            throw 'Expected a Tailscale IPv4 address.'
        }
    } elseif ($Address -notmatch '^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)') {
        throw 'Use the private IPv4 address of an authorized campus server.'
    }
}

function Assert-CampusTargets([string[]]$Addresses) {
    if (!$Addresses -or $Addresses.Count -gt 64) {throw 'Specify 1 to 64 individual target addresses.'}
    $seen = @{}
    foreach ($address in $Addresses) {
        Assert-CampusAddress $address
        if ($seen.ContainsKey($address)) {throw "Duplicate target: $address"}
        $seen[$address] = $true
    }
}

function Assert-CampusPair([string]$ClientIP, [string]$RelayIP) {
    Assert-CampusAddress $ClientIP -Overlay
    Assert-CampusAddress $RelayIP -Overlay
    if ($ClientIP -eq $RelayIP) {throw 'The two devices must be distinct.'}
}

function Assert-CampusUser([string]$Name) {
    if ($Name -cnotmatch '\A[a-z][a-z0-9-]{0,18}\z') {throw 'Use a lowercase local account name.'}
}

function Get-CampusPublicKey([string]$Line) {
    if ($Line -cnotmatch '\Assh-ed25519 (AAAAC3NzaC1lZDI1NTE5AAAAI[A-Za-z0-9+/]{43})(?: [^\r\n]*)?\z') {
        throw 'Expected one OpenSSH ssh-ed25519 public key from a .pub file.'
    }
    return 'ssh-ed25519 ' + $Matches[1]
}

function New-CampusPermit([string[]]$Addresses, [string]$Port) {
    Assert-CampusTargets $Addresses
    if ($Port -cne '*' -and ($Port -cnotmatch '\A[1-9][0-9]{0,4}\z' -or [int]$Port -gt 65535)) {
        throw 'Invalid TCP port.'
    }
    $pairs = foreach ($ip in $Addresses) {'{0}:{1}' -f $ip,$Port}
    return 'PermitOpen ' + ($pairs -join ' ')
}

function New-CampusConfig([string]$RelayUser, [string[]]$Addresses, [string]$Port) {
    Assert-CampusUser $RelayUser
    $permit = New-CampusPermit $Addresses $Port
    @(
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
        $permit
    )
}

# Accept only intact project files, including the original single-target v1.
function Assert-CampusConfig([string[]]$Lines, [string]$RelayUser) {
    if (!$Lines -or !$Lines[-1].StartsWith('PermitOpen ')) {throw 'Missing project PermitOpen rule.'}
    $port = $null
    $addresses = foreach ($entry in $Lines[-1].Substring(11).Split(' ')) {
        if ($entry -cnotmatch '\A([0-9.]+):([0-9]+|\*)\z') {throw 'Unexpected target entry.'}
        if ($port -and $port -cne $Matches[2]) {throw 'Mixed ports require manual review.'}
        $port = $Matches[2]
        $Matches[1]
    }
    $expected = @(New-CampusConfig $RelayUser $addresses $port)
    if ($Lines.Count -ne $expected.Count) {throw 'Unexpected config length. Preserve existing settings.'}
    for ($i=0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -cne $expected[$i]) {throw "Unexpected config line $($i+1). Preserve existing settings."}
    }
}
