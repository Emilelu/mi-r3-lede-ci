#!/bin/sh
# R3 dual-uplink routing helper.
#
# Default: IPv4 ECMP across the main-router STA (wlan0-2/wlan0) and the
# PC-WinNAT WAN link (eth0.2). If /etc/dualwan-main-only exists, use only the
# main-router STA. IPv6 is never added here; it stays on the main-router STA.
#
# Installed at /usr/local/sbin/dualwan-ecmp.sh.
# No credentials are stored in this script.

sysctl -w net.ipv4.fib_multipath_hash_policy=1 >/dev/null 2>&1
sysctl -w net.ipv6.fib_multipath_hash_policy=1 >/dev/null 2>&1

WAN_IF="${WAN_IF:-eth0.2}"
WAN_GW="${WAN_GW:-192.168.137.1}"
WAN_EXPECT_ADDR="${WAN_EXPECT_ADDR:-192.168.137.2}"
MAIN_ONLY_MARKER="${MAIN_ONLY_MARKER:-/etc/dualwan-main-only}"

# STA interface is dynamic: it can be wlan0, wlan0-2, etc. when an AP VAP
# occupies wlan0-1 on the same radio.
WLAN_IF=$(ubus call network.interface.wwan status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null)
[ -z "$WLAN_IF" ] && WLAN_IF=$(iw dev 2>/dev/null | awk '/Interface/ {ifname=$2} /type managed/ {print ifname; exit}')
WLAN_GW=""
wifi_ok=0
if [ -n "$WLAN_IF" ] && iw dev "$WLAN_IF" link 2>/dev/null | grep -q '^Connected' &&
   ip -4 addr show dev "$WLAN_IF" 2>/dev/null | grep -q 'inet '; then
  WLAN_GW=$(ubus call network.interface.wwan status 2>/dev/null | jsonfilter -e '@.route[0].nexthop' 2>/dev/null)
  [ -z "$WLAN_GW" ] && WLAN_GW=$(ip -4 route show default dev "$WLAN_IF" 2>/dev/null | awk '/via/ {print $3; exit}')
  [ -n "$WLAN_GW" ] && wifi_ok=1
fi

wan_ok=0
if ip link show dev "$WAN_IF" 2>/dev/null | grep -q 'state UP' &&
   ip -4 addr show dev "$WAN_IF" 2>/dev/null | grep -q "${WAN_EXPECT_ADDR}/"; then
  wan_ok=1
fi

MAIN_ONLY=0
[ -f "$MAIN_ONLY_MARKER" ] && MAIN_ONLY=1

while ip route del default 2>/dev/null; do :; done

if [ "$MAIN_ONLY" = 1 ] && [ "$wifi_ok" = 1 ]; then
  ip route add default via "$WLAN_GW" dev "$WLAN_IF"
elif [ "$wifi_ok" = 1 ] && [ "$wan_ok" = 1 ]; then
  ip route add default scope global \
    nexthop via "$WLAN_GW" dev "$WLAN_IF" weight 1 \
    nexthop via "$WAN_GW" dev "$WAN_IF" weight 1
elif [ "$wifi_ok" = 1 ]; then
  ip route add default via "$WLAN_GW" dev "$WLAN_IF"
elif [ "$wan_ok" = 1 ]; then
  ip route add default via "$WAN_GW" dev "$WAN_IF" metric 20
fi
