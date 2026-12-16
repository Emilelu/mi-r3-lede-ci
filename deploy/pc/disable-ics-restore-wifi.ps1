#Requires -RunAsAdministrator
<#
.SYNOPSIS
Disable Windows ICS sharing on Wi-Fi/Ethernet, restore DHCP and reconnect Wi-Fi.
.DESCRIPTION
Recovery helper for an accidentally misconfigured ICS attempt. It may briefly
disconnect Wi-Fi; pass the exact SSID profile you want to reconnect to.
This is NOT part of the normal WinNAT setup (setup-pc-winnat.ps1); prefer that.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$MainSsid,
  [string]$WifiAdapter = 'Wi-Fi',
  [string]$EthernetAdapter = 'Ethernet'
)

$ErrorActionPreference = 'Continue'

$m = New-Object -ComObject HNetCfg.HNetShare
foreach ($c in $m.EnumEveryConnection) {
  $p = $m.NetConnectionProps($c)
  if ($p.Name -in @($WifiAdapter, $EthernetAdapter)) {
    try {
      $cfg = $m.INetSharingConfigurationForINetConnection($c)
      if ($cfg.SharingEnabled) { $cfg.DisableSharing() }
    } catch {
      Write-Host "disable $($p.Name) failed: $($_.Exception.Message)"
    }
  }
}
Start-Sleep -Seconds 2

netsh interface ipv4 set address name="$WifiAdapter" source=dhcp | Out-Null
netsh interface ipv4 set dnsservers name="$WifiAdapter" source=dhcp | Out-Null
netsh interface ipv4 set address name="$EthernetAdapter" source=dhcp | Out-Null
netsh wlan disconnect interface="$WifiAdapter" | Out-Null
Start-Sleep -Seconds 2
netsh wlan connect name="$MainSsid" ssid="$MainSsid" interface="$WifiAdapter" | Out-Null

for ($i = 0; $i -lt 30; $i++) {
  Start-Sleep -Seconds 2
  $ip = Get-NetIPAddress -InterfaceAlias $WifiAdapter -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.AddressState -eq 'Preferred' -and $_.IPAddress -notlike '169.254.*' } |
    Select-Object -First 1
  if ($ip) { break }
}

Write-Host "--- Wi-Fi IPv4 ---"
Get-NetIPAddress -InterfaceAlias $WifiAdapter -AddressFamily IPv4 -ErrorAction SilentlyContinue |
  Format-Table -AutoSize IPAddress, PrefixLength, AddressState
Write-Host "--- default route ---"
Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
  Format-Table -AutoSize InterfaceAlias, NextHop, InterfaceMetric
