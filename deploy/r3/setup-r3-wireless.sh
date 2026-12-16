#!/bin/sh
# Example R3 wireless baseline: 2.4G HT20 on the cleanest channel + 5G AP/STA
# channel alignment. Required env vars (never commit real values):
#   MAIN_SSID, MAIN_5G_PSK, R3_SSID, R3_PSK
# Optional: MAIN_5G_CHANNEL=149, R3_5G_CHANNEL=149, R3_2G_CHANNEL=11
#
# Section names below match the config in this repo's journey note:
#   radio0  = 5G PHY, default_radio0 = 5G AP, wifinet2 = 5G STA
#   radio1  = 2.4G PHY, default_radio1 = 2.4G AP
# Adjust section names if your /etc/config/wireless differs.
set -eu

: "${MAIN_SSID:?set MAIN_SSID}"
: "${MAIN_5G_PSK:?set MAIN_5G_PSK}"
: "${R3_SSID:?set R3_SSID}"
: "${R3_PSK:?set R3_PSK}"
MAIN_5G_CHANNEL="${MAIN_5G_CHANNEL:-149}"
R3_5G_CHANNEL="${R3_5G_CHANNEL:-$MAIN_5G_CHANNEL}"
R3_2G_CHANNEL="${R3_2G_CHANNEL:-11}"

stamp=$(date +%Y%m%d-%H%M%S)
cp /etc/config/wireless "/root/wireless.bak-$stamp"

# 5G PHY: AP and STA share one radio and must use the same channel as the
# upstream AP (<MAIN_SSID>).
uci set wireless.radio0.disabled='0'
uci set wireless.radio0.channel="$R3_5G_CHANNEL"
uci set wireless.radio0.htmode='VHT80'
uci set wireless.radio0.country='US'

uci set wireless.default_radio0.device='radio0'
uci set wireless.default_radio0.network='lan'
uci set wireless.default_radio0.mode='ap'
uci set wireless.default_radio0.ssid="$R3_SSID"
uci set wireless.default_radio0.encryption='psk2+ccmp'
uci set wireless.default_radio0.key="$R3_PSK"

if uci -q get wireless.wifinet2 >/dev/null 2>&1; then
  uci set wireless.wifinet2.device='radio0'
  uci set wireless.wifinet2.mode='sta'
  uci set wireless.wifinet2.network='wwan'
  uci set wireless.wifinet2.ssid="$MAIN_SSID"
  uci set wireless.wifinet2.encryption='psk2+ccmp'
  uci set wireless.wifinet2.key="$MAIN_5G_PSK"
else
  echo "warning: wireless.wifinet2 not found; preserve your existing STA section manually" >&2
fi

# 2.4G PHY: enable as an AP on a quiet non-overlapping channel, HT20 for
# stability in crowded 2.4G environments.
uci set wireless.radio1.disabled='0'
uci set wireless.radio1.country='CN'
uci set wireless.radio1.channel="$R3_2G_CHANNEL"
uci set wireless.radio1.htmode='HT20'
uci set wireless.default_radio1.device='radio1'
uci set wireless.default_radio1.network='lan'
uci set wireless.default_radio1.mode='ap'
uci set wireless.default_radio1.ssid="${R3_SSID}_2.4G"
uci set wireless.default_radio1.encryption='psk2+ccmp'
uci set wireless.default_radio1.key="$R3_PSK"
uci set wireless.default_radio1.disabled='0'

uci commit wireless
wifi reload
sleep 8

echo "Applied wireless config. Expected:"
echo "  5G AP  SSID=$R3_SSID channel=$R3_5G_CHANNEL VHT80"
echo "  2.4G  SSID=${R3_SSID}_2.4G channel=$R3_2G_CHANNEL HT20"
echo "  5G STA SSID=$MAIN_SSID channel=$MAIN_5G_CHANNEL (must match main router)"
iwinfo wlan0-1 info 2>/dev/null | head -n 8 || true
iwinfo wlan1 info 2>/dev/null | head -n 8 || true
