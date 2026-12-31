[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'List')]
param(
    [Parameter(ParameterSetName = 'List')]
    [switch]$List,

    [Parameter(Mandatory, ParameterSetName = 'Static')]
    [Parameter(Mandatory, ParameterSetName = 'Dhcp')]
    [string]$InterfaceAlias,

    [Parameter(Mandatory, ParameterSetName = 'Dhcp')]
    [switch]$Dhcp,

    [Parameter(Mandatory, ParameterSetName = 'Static')]
    [ipaddress]$IPAddress,

    [Parameter(ParameterSetName = 'Static')]
    [ValidateRange(1, 32)]
    [int]$PrefixLength = 24,

    [Parameter(ParameterSetName = 'Static')]
    [ipaddress]$Gateway,

    [Parameter(ParameterSetName = 'Static')]
    [ipaddress[]]$Dns = @('1.1.1.1', '8.8.8.8'),

    [Parameter(ParameterSetName = 'Static')]
    [Parameter(ParameterSetName = 'Dhcp')]
    [string]$BackupPath
)

$ErrorActionPreference = 'Stop'

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-IPv4 {
    param([ipaddress]$Address, [string]$Name)
    if ($Address -and $Address.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) {
        throw "$Name turi būti IPv4 adresas: $Address"
    }
}

function Get-AdapterSettings {
    param([string]$Alias)
    $ipInterface = Get-NetIPInterface -InterfaceAlias $Alias -AddressFamily IPv4 -ErrorAction SilentlyContinue
    $config = $null
    if ($ipInterface) {
        $config = Get-NetIPConfiguration -InterfaceAlias $Alias
    }
    [pscustomobject]@{
        Adapteris = $Alias
        DHCP      = $ipInterface.Dhcp
        IPv4      = ($config.IPv4Address | Where-Object { $_ } | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" }) -join ', '
        Sliuzas   = ($config.IPv4DefaultGateway | Where-Object { $_ } | ForEach-Object { $_.NextHop }) -join ', '
        DNS       = ($config.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) -join ', '
    }
}

function Show-Adapters {
    $adapters = Get-NetAdapter | Sort-Object -Property Name
    foreach ($adapter in $adapters) {
        $line = [pscustomobject]@{
            Pavadinimas = $adapter.Name
            Aprasymas   = $adapter.InterfaceDescription
            Busena      = $adapter.Status
            MAC         = $adapter.MacAddress
        }
        if ($adapter.Status -eq 'Up') {
            $settings = Get-AdapterSettings -Alias $adapter.Name
            $line | Add-Member -NotePropertyName DHCP -NotePropertyValue $settings.DHCP
            $line | Add-Member -NotePropertyName IPv4 -NotePropertyValue $settings.IPv4
            $line | Add-Member -NotePropertyName Sliuzas -NotePropertyValue $settings.Sliuzas
            $line | Add-Member -NotePropertyName DNS -NotePropertyValue $settings.DNS
        }
        $line
    }
}

function Save-Backup {
    param([string]$Alias, [string]$Path)
    if (-not $Path) {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $Path = Join-Path -Path $PSScriptRoot -ChildPath "backup-$($Alias -replace '\W', '_')-$stamp.json"
    }
    Get-AdapterSettings -Alias $Alias | ConvertTo-Json | Set-Content -Path $Path -Encoding UTF8
    Write-Host "Dabartiniai nustatymai išsaugoti: $Path"
}

function Clear-IPv4 {
    param([string]$Alias)
    Get-NetIPAddress -InterfaceAlias $Alias -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Remove-NetIPAddress -Confirm:$false
    Get-NetRoute -InterfaceAlias $Alias -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Remove-NetRoute -Confirm:$false
}

function Remove-ExtraIPv4 {
    param([string]$Alias, [string]$Keep)
    foreach ($attempt in 1..4) {
        Get-NetIPAddress -InterfaceAlias $Alias -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -ne $Keep } |
            Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 1
    }
}

function Set-StaticAddress {
    Assert-IPv4 -Address $IPAddress -Name 'IPAddress'
    Assert-IPv4 -Address $Gateway -Name 'Gateway'
    foreach ($server in $Dns) { Assert-IPv4 -Address $server -Name 'Dns' }

    $target = "$IPAddress/$PrefixLength, šliuzas $Gateway, DNS $($Dns -join ', ')"
    if (-not $PSCmdlet.ShouldProcess($InterfaceAlias, "Statinis IPv4: $target")) { return }

    Save-Backup -Alias $InterfaceAlias -Path $BackupPath
    Clear-IPv4 -Alias $InterfaceAlias
    Set-NetIPInterface -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -Dhcp Disabled

    $address = @{
        InterfaceAlias = $InterfaceAlias
        AddressFamily  = 'IPv4'
        IPAddress      = $IPAddress.IPAddressToString
        PrefixLength   = $PrefixLength
    }
    if ($Gateway) { $address.DefaultGateway = $Gateway.IPAddressToString }
    New-NetIPAddress @address | Out-Null
    Remove-ExtraIPv4 -Alias $InterfaceAlias -Keep $address.IPAddress

    Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ServerAddresses ($Dns | ForEach-Object { $_.IPAddressToString })
}

function Set-DhcpAddress {
    if (-not $PSCmdlet.ShouldProcess($InterfaceAlias, 'IPv4 per DHCP')) { return }

    Save-Backup -Alias $InterfaceAlias -Path $BackupPath
    Clear-IPv4 -Alias $InterfaceAlias
    Set-NetIPInterface -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -Dhcp Enabled
    Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ResetServerAddresses
    Restart-NetAdapter -Name $InterfaceAlias -Confirm:$false
}

if ($PSCmdlet.ParameterSetName -eq 'List') {
    Show-Adapters | Format-List
    return
}

if (-not (Test-Administrator)) {
    throw 'Paleiskite PowerShell kaip administratorius (Run as administrator).'
}

if (-not (Get-NetAdapter -Name $InterfaceAlias -ErrorAction SilentlyContinue)) {
    throw "Adapteris '$InterfaceAlias' nerastas. Sąrašas: .\nic-settings-changer.ps1 -List"
}

if (-not (Get-NetIPInterface -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
    throw "Adapteris '$InterfaceAlias' neturi IPv4 sąsajos (pvz., priskirtas virtualiam tiltui), todėl jo keisti negalima."
}

if ($PSCmdlet.ParameterSetName -eq 'Static') {
    Set-StaticAddress
}
else {
    Set-DhcpAddress
}

if (-not $WhatIfPreference) {
    Start-Sleep -Seconds 3
    Write-Host 'Nauji nustatymai:'
    Get-AdapterSettings -Alias $InterfaceAlias | Format-List
}
