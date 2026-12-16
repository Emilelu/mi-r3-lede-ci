#!/bin/sh
# Restore IPv4 ECMP across main-router STA and eth0.2/PC-WinNAT.
# IPv6 remains on the main-router STA only.
set -eu
rm -f /etc/dualwan-main-only
/usr/local/sbin/dualwan-ecmp.sh
ip -4 route
