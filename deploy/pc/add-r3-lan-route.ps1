#Requires -RunAsAdministrator
<#
.SYNOPSIS
Add a persistent route for R3's LAN through the PC Ethernet/R3 WAN link.
.DESCRIPTION
Lets the PC reach R3 LAN clients (for example 192.168.1.x) even though the
Ethernet NIC is on the 192.168.137.0/24 WinNAT segment.
#>
[CmdletBinding()]
param(
  [string]$Prefix = '192.168.1.0/24',
  [string]$NextHop = '192.168.137.2',
  [string]$InterfaceAlias = 'Ethernet',
  [int]$RouteMetric = 1
)

$ErrorActionPreference = 'Stop'

Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $Prefix -InterfaceAlias $InterfaceAlias -ErrorAction SilentlyContinue |
  Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue

New-NetRoute -DestinationPrefix $Prefix -InterfaceAlias $InterfaceAlias -NextHop $NextHop `
  -RouteMetric $RouteMetric -PolicyStore PersistentStore | Out-Null

Write-Host "Persistent route installed:"
Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $Prefix -PolicyStore PersistentStore |
  Format-Table -AutoSize InterfaceAlias, NextHop, RouteMetric, PolicyStore
