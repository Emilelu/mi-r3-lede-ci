#!/usr/bin/env bash
set -euo pipefail

CFG="${1:-.config}"
fail=0

required=(
  "CONFIG_TARGET_ramips=y"
  "CONFIG_TARGET_ramips_mt7620=y"
  "CONFIG_TARGET_ramips_mt7620_DEVICE_xiaomi_miwifi-r3=y"
  "# CONFIG_KERNEL_KALLSYMS is not set"
  "# CONFIG_KERNEL_BPF_EVENTS is not set"
  "# CONFIG_KERNEL_KPROBES is not set"
  "# CONFIG_KERNEL_FTRACE is not set"
  "CONFIG_PACKAGE_luci=y"
  "CONFIG_PACKAGE_luci-compat=y"
  "CONFIG_PACKAGE_kmod-zram=y"
  "CONFIG_PACKAGE_zram-swap=y"
  "CONFIG_PACKAGE_luci-app-turboacc=y"
  "CONFIG_PACKAGE_TURBOACC_INCLUDE_FLOW_OFFLOADING=y"
  "CONFIG_PACKAGE_TURBOACC_INCLUDE_BBR_CCA=y"
  "CONFIG_PACKAGE_luci-app-passwall=y"
  "CONFIG_PACKAGE_luci-app-passwall_Nftables_Transparent_Proxy=y"
  "CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y"
  "CONFIG_PACKAGE_luci-app-passwall_INCLUDE_V2ray_Geodata=y"
)

forbidden=(
  "CONFIG_PACKAGE_luci-app-ssr-plus=y"
  "CONFIG_PACKAGE_luci-app-passwall2=y"
  "CONFIG_PACKAGE_luci-app-dockerman=y"
  "CONFIG_PACKAGE_docker=y"
  "CONFIG_PACKAGE_dockerd=y"
  "CONFIG_XRAY_CORE_NAIVE=y"
)

echo "=== Required config lines (must exist verbatim) ==="
for line in "${required[@]}"; do
  if grep -Fxq "$line" "$CFG"; then
    echo "OK      $line"
  else
    echo "MISSING $line"
    fail=1
  fi
done

echo
echo "=== Forbidden heavy/duplicate config lines (must be absent) ==="
for line in "${forbidden[@]}"; do
  if grep -Fxq "$line" "$CFG"; then
    echo "PRESENT $line"
    fail=1
  else
    echo "ABSENT  $line"
  fi
done

echo
echo "=== Selected target/feature lines from $CFG ==="
grep -E '^(CONFIG_TARGET_ramips|# CONFIG_KERNEL_KALLSYMS|CONFIG_PACKAGE_luci=|CONFIG_PACKAGE_kmod-zram=|CONFIG_PACKAGE_zram-swap=|CONFIG_PACKAGE_luci-app-turboacc=|CONFIG_PACKAGE_TURBOACC_|CONFIG_PACKAGE_luci-app-passwall=|CONFIG_PACKAGE_luci-app-passwall_|CONFIG_XRAY_CORE_NAIVE|CONFIG_PACKAGE_luci-app-ssr-plus|CONFIG_PACKAGE_luci-app-passwall2|CONFIG_PACKAGE_luci-app-dockerman|CONFIG_PACKAGE_docker|CONFIG_PACKAGE_luci-i18n-)' "$CFG" || true

echo
echo "=== Related package selection check ==="
grep -E 'CONFIG_PACKAGE_(xray-core|v2ray-geoip|v2ray-geosite|shadowsocksr-libev|simple-obfs|ipt2socks|kmod-ipt-offload|kmod-tcp-bbr|kmod-zram|zram-swap)=' "$CFG" || true

if [ "$fail" -ne 0 ]; then
  echo "CONFIG VALIDATION FAILED" >&2
  exit 1
fi
echo "CONFIG VALIDATION PASSED"
