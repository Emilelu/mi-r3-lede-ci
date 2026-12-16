#!/bin/sh
# Repoint PassWall shunt-node proxy rules to a SOCKS5 endpoint on the PC
# (Clash Verge mixed-port). Direct rules remain _direct.
#
# This script assumes a PassWall Xray _shunt node named "myshunt" with the
# rule fields created in that node (clash_proxy_*). Section names must match
# your /etc/config/passwall. It does NOT store any proxy credentials.
#
# Env:
#   PASSWALL_SHUNT=myshunt
#   PC_CLASH_IP=192.168.137.1
#   PC_CLASH_PORT=17890
#   START_NOW=0  (set 1 to restart PassWall after commit; takes 1-2 min)
set -eu

PASSWALL_SHUNT="${PASSWALL_SHUNT:-myshunt}"
PC_CLASH_IP="${PC_CLASH_IP:-192.168.137.1}"
PC_CLASH_PORT="${PC_CLASH_PORT:-17890}"

uci -q get "passwall.$PASSWALL_SHUNT" >/dev/null || {
  echo "PassWall shunt section '$PASSWALL_SHUNT' not found; edit PASSWALL_SHUNT" >&2
  exit 1
}

stamp=$(date +%Y%m%d-%H%M%S)
cp /etc/config/passwall "/root/passwall.bak-$stamp"

# Xray SOCKS node pointing at the PC's Clash mixed-port. The node is used by
# PassWall's shunt rules; Xray opens a local SOCKS outbound and no sing-box
# node process is required.
uci set "passwall.pcclash=nodes"
uci set "passwall.pcclash.remarks=PC Clash SOCKS"
uci set "passwall.pcclash.type=Xray"
uci set "passwall.pcclash.protocol=socks"
uci set "passwall.pcclash.address=$PC_CLASH_IP"
uci set "passwall.pcclash.port=$PC_CLASH_PORT"

# Keep direct/local rules as _direct. Repoint only the proxy buckets and the
# default outbound of the shunt node.
uci set "passwall.$PASSWALL_SHUNT.default_node=pcclash"
for field in \
  clash_proxy_early clash_proxy_aigc clash_proxy_ads \
  clash_proxy_microsoft clash_proxy_google clash_proxy_generic \
  clash_proxy_telegram; do
  uci set "passwall.$PASSWALL_SHUNT.$field=pcclash"
done

# The earlier config only redirected common TCP ports. speedtest.cn talks
# TCP data on 51090, so control went through PassWall while data bypassed it
# and the test stalled. Redirect all TCP and UDP ports instead.
uci set passwall.@global_forwarding[0].tcp_redir_ports='1:65535'
uci set passwall.@global_forwarding[0].udp_redir_ports='1:65535'
uci set passwall.@global_forwarding[0].tcp_proxy_drop_ports='disable'
uci set passwall.@global[0].enabled='1'
uci commit passwall

echo "PassWall shunts now send proxy buckets to Xray SOCKS $PC_CLASH_IP:$PC_CLASH_PORT"
if [ "${START_NOW:-0}" = "1" ]; then
  echo "Restarting PassWall (may take 1-2 minutes on MT7620A)..."
  /etc/init.d/passwall restart
else
  echo "Run '/etc/init.d/passwall restart' when ready. Autostart is unchanged."
fi
