$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot '..\..\nic-settings-changer.ps1'
$failed = 0

function Check {
    param([string]$Name, [bool]$Ok, [string]$Detail)
    if ($Ok) { Write-Host "OK    $Name" } else { Write-Host "FAIL  $Name  $Detail"; $script:failed++ }
}

function Get-IPv4 {
    @(Get-NetIPAddress -InterfaceAlias $alias -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" })
}

Write-Host "PowerShell $($PSVersionTable.PSVersion), $((Get-CimInstance Win32_OperatingSystem).Caption)"
$main = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object RouteMetric | Select-Object -First 1).InterfaceAlias
Start-Service docker -ErrorAction SilentlyContinue
foreach ($attempt in 1..30) {
    $spare = @(Get-NetAdapter | Where-Object { $_.Name -ne $main -and $_.Status -eq 'Up' })
    $withIp = @($spare | Where-Object { Get-NetIPInterface -InterfaceAlias $_.Name -AddressFamily IPv4 -ErrorAction SilentlyContinue })
    $bare = @($spare | Where-Object { $_.Name -notin $withIp.Name })
    $adapter = $withIp | Select-Object -First 1
    if ($adapter) { break }
    Start-Sleep -Seconds 2
}
if (-not $adapter) { throw 'No spare adapter' }
$alias = $adapter.Name
Write-Host "Main: $main, test: $alias, without IPv4: $($bare.Name -join ', ')"

$before = @(Get-IPv4)
& $script -InterfaceAlias $alias -IPAddress 192.168.77.10 -Gateway 192.168.77.1 -WhatIf
Check 'WhatIf changes nothing' (($before -join ',') -eq ((Get-IPv4) -join ',')) ((Get-IPv4) -join ',')

$backup = Join-Path $env:RUNNER_TEMP 'backup.json'
& $script -InterfaceAlias $alias -IPAddress 192.168.77.10 -PrefixLength 24 -Dns 1.1.1.1, 9.9.9.9 -BackupPath $backup
$ip = @(Get-IPv4)
Check 'Static address' ($ip.Count -eq 1 -and $ip[0] -eq '192.168.77.10/24') ($ip -join ',')
$dns = (Get-DnsClientServerAddress -InterfaceAlias $alias -AddressFamily IPv4).ServerAddresses -join ','
Check 'DNS servers' ($dns -eq '1.1.1.1,9.9.9.9') $dns
$dhcp = (Get-NetIPInterface -InterfaceAlias $alias -AddressFamily IPv4).Dhcp
Check 'DHCP disabled' ("$dhcp" -eq 'Disabled') "$dhcp"
Check 'Backup is JSON' ((Get-Content $backup -Raw -Encoding UTF8 | ConvertFrom-Json).Adapteris -eq $alias) ''

& $script -InterfaceAlias $alias -IPAddress 192.168.77.20 -Gateway 192.168.77.1 -BackupPath $backup
$ip = @(Get-IPv4)
Check 'Second change replaces address' ($ip.Count -eq 1 -and $ip[0] -eq '192.168.77.20/24') ($ip -join ',')
$gateway = (Get-NetRoute -InterfaceAlias $alias -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue).NextHop
Check 'Gateway' ("$gateway" -eq '192.168.77.1') "$gateway"

$bad = @()
foreach ($n in 31..35) {
    & $script -InterfaceAlias $alias -IPAddress "192.168.77.$n" -Gateway 192.168.77.1 -BackupPath $backup | Out-Null
    $ip = @(Get-IPv4)
    if ($ip.Count -ne 1 -or $ip[0] -ne "192.168.77.$n/24") { $bad += ($ip -join ',') }
}
Check 'Five changes in a row' ($bad.Count -eq 0) ($bad -join '; ')

& $script -InterfaceAlias $alias -Dhcp -BackupPath $backup
$dhcp = (Get-NetIPInterface -InterfaceAlias $alias -AddressFamily IPv4).Dhcp
Check 'DHCP enabled' ("$dhcp" -eq 'Enabled') "$dhcp"
Check 'Static address removed' (-not ((Get-IPv4) -match '^192\.168\.77\.')) ((Get-IPv4) -join ',')

$message = ''
try { & $script -InterfaceAlias 'no-such-adapter' -Dhcp } catch { $message = $_.Exception.Message }
Check 'Unknown adapter is rejected' ($message -match 'no-such-adapter') $message
$message = ''
try { & $script -InterfaceAlias $alias -IPAddress 'fe80::1' } catch { $message = $_.Exception.Message }
Check 'IPv6 is rejected' ($message -match 'IPv4') $message

foreach ($item in $bare) {
    $message = ''
    try { & $script -InterfaceAlias $item.Name -Dhcp } catch { $message = $_.Exception.Message }
    Check "Adapter without IPv4 is rejected: $($item.Name)" ($message -match 'IPv4') $message
}

Write-Host "Failed: $failed"
exit $failed
