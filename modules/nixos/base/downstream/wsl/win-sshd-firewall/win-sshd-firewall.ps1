# Check or upsert the Windows firewall rule that lets this WSL distro reach
# Windows sshd (TCP 22) from the WSL subnet only.
#
#   win-sshd-firewall.ps1 -Check   read-only; exit 0 when the rule matches the
#                                  current WSL subnet, exit 1 otherwise
#   win-sshd-firewall.ps1          replace the rule to match the current WSL
#                                  subnet (needs an elevated token)

param(
    [switch]$Check
)

$ErrorActionPreference = "Stop"

$ruleName = "OpenSSH-WSL-In-TCP"
$ruleDisplayName = "OpenSSH WSL Server (sshd)"
$sshProgram = "$env:SystemRoot\System32\OpenSSH\sshd.exe"
$localPort = 22

# The Windows-side vEthernet (WSL*) adapter holds the gateway address and
# prefix of the WSL NAT subnet. That subnet changes across Windows and WSL
# restarts, so it is recomputed on every run rather than stored once.
$adapter = Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias "vEthernet (WSL*" |
    Where-Object { $_.IPAddress -notlike "169.254.*" } |
    Select-Object -First 1
if (-not $adapter) {
    Write-Output "win-sshd-firewall: no vEthernet (WSL*) IPv4 address found"
    exit 2
}

function Get-NetworkMask([int]$prefixLength) {
    return ([uint64]4294967295 -shl (32 - $prefixLength)) -band [uint64]4294967295
}

function ConvertTo-NetworkCidr([string]$ip, [int]$prefixLength) {
    $octets = $ip.Split(".")
    [uint64]$value = ([uint64]$octets[0] -shl 24) -bor ([uint64]$octets[1] -shl 16) -bor
        ([uint64]$octets[2] -shl 8) -bor [uint64]$octets[3]
    [uint64]$network = $value -band (Get-NetworkMask $prefixLength)
    return "{0}.{1}.{2}.{3}/{4}" -f (($network -shr 24) -band 0xFF),
        (($network -shr 16) -band 0xFF), (($network -shr 8) -band 0xFF),
        ($network -band 0xFF), $prefixLength
}

function ConvertTo-DottedMask([int]$prefixLength) {
    [uint64]$mask = Get-NetworkMask $prefixLength
    return "{0}.{1}.{2}.{3}" -f (($mask -shr 24) -band 0xFF),
        (($mask -shr 16) -band 0xFF), (($mask -shr 8) -band 0xFF), ($mask -band 0xFF)
}

$wslSubnet = ConvertTo-NetworkCidr $adapter.IPAddress $adapter.PrefixLength
# Windows stores a remote range as address/dotted-mask (172.24.224.0/255.255.240.0);
# accept the CIDR spelling too in case another Windows build keeps it.
$wslRanges = @($wslSubnet, "$($wslSubnet.Split('/')[0])/$(ConvertTo-DottedMask $adapter.PrefixLength)")

# Returns $null when the rule matches, otherwise the reason it does not.
function Get-RuleProblem {
    $rule = Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue
    if (-not $rule) {
        return "rule $ruleName not found"
    }
    if ("$($rule.Enabled)" -ne "True" -or "$($rule.Direction)" -ne "Inbound" -or
        "$($rule.Action)" -ne "Allow" -or "$($rule.Profile)" -ne "Any") {
        return "rule $ruleName has stale settings"
    }

    $port = $rule | Get-NetFirewallPortFilter | Select-Object -First 1
    if ("$($port.Protocol)" -ne "TCP" -or "$($port.LocalPort)" -ne "$localPort") {
        return "rule $ruleName does not match TCP $localPort"
    }

    $application = $rule | Get-NetFirewallApplicationFilter | Select-Object -First 1
    if ("$($application.Program)" -ne $sshProgram) {
        return "rule $ruleName does not match $sshProgram"
    }

    $remote = @(($rule | Get-NetFirewallAddressFilter | Select-Object -First 1).RemoteAddress)
    if ($remote.Count -ne 1 -or $remote[0] -notin $wslRanges) {
        return "rule $ruleName does not match WSL subnet $wslSubnet"
    }

    return $null
}

$problem = Get-RuleProblem
if ($Check) {
    if ($problem) {
        Write-Output "win-sshd-firewall: $problem"
        exit 1
    }
    exit 0
}

Remove-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue
New-NetFirewallRule -Name $ruleName -DisplayName $ruleDisplayName `
    -Description "Allow Windows sshd from the WSL subnet only" `
    -Direction Inbound -Action Allow -Profile Any -Enabled True `
    -Protocol TCP -LocalPort $localPort -Program $sshProgram -RemoteAddress $wslSubnet |
    Out-Null
Write-Output "win-sshd-firewall: rule $ruleName allows TCP $localPort from $wslSubnet"
exit 0
