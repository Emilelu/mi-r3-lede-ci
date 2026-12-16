#Requires -RunAsAdministrator
<#
.SYNOPSIS
Configure ONLY the PC Ethernet NIC as the R3 WAN/NAT uplink (PV4 WinNAT).
.DESCRIPTION
Leaves the PC Wi-Fi adapter and Wi-Fi profile untouched. Run elevated.
Typical topology: PC Ethernet <-> R3 WAN; PC Wi-Fi <-> main router.
#>
[CmdletBinding()]
param(
  [string]$Ethernet = 'Ethernet',
  [string]$PcIp = '192.168.137.1',
  [string]$Mask = '255.255.255.0',
  [string]$NatName = 'R3-WAN',
  [string]$NatPrefix = '192.168.137.0/24'
)

$ErrorActionPreference = 'Stop'

Write-Host "--- before ---"
Get-NetIPAddress -InterfaceAlias $Ethernet -AddressFamily IPv4 -ErrorAction SilentlyContinue |
  Format-Table -AutoSize IPAddress, PrefixLength, AddressState

# Only the Ethernet adapter is modified here.
netsh interface ipv4 set address name="$Ethernet" source=static addr=$PcIp mask=$Mask gateway=none | Out-Null
if ($LASTEXITCODE -ne 0) { throw "netsh static IP failed with code $LASTEXITCODE" }

Set-NetIPInterface -InterfaceAlias $Ethernet -AddressFamily IPv4 `
  -InterfaceMetric 500 -AutomaticMetric Disabled
Get-NetRoute -InterfaceAlias $Ethernet -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
  Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
Set-NetIPInterface -InterfaceAlias $Ethernet -AddressFamily IPv4 -Forwarding Enabled

Get-NetNat -Name $NatName -ErrorAction SilentlyContinue |
  Remove-NetNat -Confirm:$false -ErrorAction SilentlyContinue
New-NetNat -Name $NatName -InternalIPInterfaceAddressPrefix $NatPrefix | Out-Null

Start-Sleep -Seconds 2
Write-Host "--- after ---"
Get-NetIPAddress -AddressFamily IPv4 |
  Where-Object { $_.InterfaceAlias -in @($Ethernet, 'Wi-Fi') } |
  Format-Table -AutoSize InterfaceAlias, IPAddress, PrefixLength, AddressState
Get-NetIPInterface -InterfaceAlias $Ethernet, 'Wi-Fi' -AddressFamily IPv4 |
  Format-Table -AutoSize InterfaceAlias, InterfaceMetric, AutomaticMetric, Forwarding
Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' |
  Format-Table -AutoSize InterfaceAlias, NextHop, InterfaceMetric
Get-NetNat -Name $NatName | Format-Table -AutoSize Name, Active, InternalIPInterfaceAddressPrefix

Write-Host "Done. Wi-Fi was not touched. Run add-r3-lan-route.ps1 to reach R3 LAN clients from this PC."
