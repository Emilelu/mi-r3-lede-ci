#!/bin/sh
# Example R3 network + firewall baseline for the "PC WinNAT as WAN" topology.
# Run ON R3 after backing up /etc/config/{network,firewall}.
#
# Tunables (override with env):
#   PC_NET=192.168.137.0/24  PC-side WinNAT subnet (R3 accesses PC WinNAT here)
#   WAN_IP=192.168.137.2     R3 WAN static address (must match PC side)
#   WAN_GW=192.168.137.1     PC Ethernet address
#   WAN_DNS=223.5.5.5
#   MAIN_LAN_CIDR=           optional, e.g. 192.168.2.0/24, to allow LuCI/SSH
#                            TCP 80/22 from the main-router LAN to R3.
set -eu

PC_NET="${PC_NET:-192.168.137.0/24}"
WAN_IP="${WAN_IP:-192.168.137.2}"
WAN_MASK="${WAN_MASK:-255.255.255.0}"
WAN_GW="${WAN_GW:-192.168.137.1}"
WAN_DNS="${WAN_DNS:-223.5.5.5}"
MAIN_LAN_CIDR="${MAIN_LAN_CIDR:-}"

stamp=$(date +%Y%m%d-%H%M%S)
cp /etc/config/network "/root/network.bak-$stamp"
cp /etc/config/firewall "/root/firewall.bak-$stamp"

# WAN: static IPv4 on eth0.2 (the cable to the PC's Ethernet NIC).
uci set network.wan.proto='static'
uci set network.wan.device='eth0.2'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns || true
uci add_list network.wan.dns="$WAN_DNS"
uci set network.wan.metric='20'
uci commit network

# Firewall: allow the PC WinNAT subnet to reach R3 LAN clients and R3 itself.
uci -q delete firewall.allow_pcnet_lan || true
uci set firewall.allow_pcnet_lan=rule
uci set firewall.allow_pcnet_lan.name='Allow-PC-WinNAT-to-LAN'
uci set firewall.allow_pcnet_lan.src='wan'
uci set firewall.allow_pcnet_lan.src_ip="$PC_NET"
uci set firewall.allow_pcnet_lan.dest='lan'
uci set firewall.allow_pcnet_lan.proto='all'
uci set firewall.allow_pcnet_lan.target='ACCEPT'

uci -q delete firewall.allow_pcnet_router || true
uci set firewall.allow_pcnet_router=rule
uci set firewall.allow_pcnet_router.name='Allow-PC-WinNAT-to-Router'
uci set firewall.allow_pcnet_router.src='wan'
uci set firewall.allow_pcnet_router.src_ip="$PC_NET"
uci set firewall.allow_pcnet_router.proto='all'
uci set firewall.allow_pcnet_router.target='ACCEPT'

if [ -n "$MAIN_LAN_CIDR" ]; then
  uci -q delete firewall.allow_mainlan_http || true
  uci set firewall.allow_mainlan_http=rule
  uci set firewall.allow_mainlan_http.name='Allow-Main-LAN-LuCI-HTTP'
  uci set firewall.allow_mainlan_http.src='wan'
  uci set firewall.allow_mainlan_http.src_ip="$MAIN_LAN_CIDR"
  uci set firewall.allow_mainlan_http.proto='tcp'
  uci set firewall.allow_mainlan_http.dest_port='80'
  uci set firewall.allow_mainlan_http.target='ACCEPT'

  uci -q delete firewall.allow_mainlan_ssh || true
  uci set firewall.allow_mainlan_ssh=rule
  uci set firewall.allow_mainlan_ssh.name='Allow-Main-LAN-SSH'
  uci set firewall.allow_mainlan_ssh.src='wan'
  uci set firewall.allow_mainlan_ssh.src_ip="$MAIN_LAN_CIDR"
  uci set firewall.allow_mainlan_ssh.proto='tcp'
  uci set firewall.allow_mainlan_ssh.dest_port='22'
  uci set firewall.allow_mainlan_ssh.target='ACCEPT'
fi
uci commit firewall

ifup wan || true
/etc/init.d/firewall reload
echo "Applied WAN static $WAN_IP/$WAN_MASK gw $WAN_GW; firewall rules for $PC_NET"
