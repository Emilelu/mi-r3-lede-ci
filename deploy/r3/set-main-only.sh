#!/bin/sh
# Force all R3 IPv4/IPv6 traffic through the main-router STA (default route
# via wlan0-2/wlan0), no eth0.2 next-hop. The PC-Clash SOCKS route
# 192.168.137.0/24 stays reachable through eth0.2 for PassWall proxy rules.
set -eu
touch /etc/dualwan-main-only
/usr/local/sbin/dualwan-ecmp.sh
ip -4 route
