#!/usr/bin/env bash
set -euo pipefail

LEDE_DIR="${1:?usage: patch-target.sh <lede-dir>}"
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MK="$LEDE_DIR/target/linux/ramips/image/mt7620.mk"

python3 - "$MK" <<'PY'
import pathlib, sys
mk = pathlib.Path(sys.argv[1])
text = mk.read_text(encoding="utf-8")

old = """define Device/xiaomi_miwifi-r3
  SOC := mt7620a
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  KERNEL_SIZE := 4096k
  IMAGE_SIZE := 32768k
  UBINIZE_OPTS := -E 5
  IMAGES += kernel1.bin rootfs0.bin
  IMAGE/kernel1.bin := append-kernel | check-size $$$$(KERNEL_SIZE)
  IMAGE/rootfs0.bin := append-ubi | check-size $$$$(IMAGE_SIZE)
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
  DEVICE_VENDOR := Xiaomi
  DEVICE_MODEL := Mi Router R3
  DEVICE_PACKAGES := kmod-mt76x2 kmod-usb2 kmod-usb-ohci uboot-envtools
endef
TARGET_DEVICES += xiaomi_miwifi-r3
"""

new = """define Device/xiaomi_miwifi-r3
  SOC := mt7620a
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  KERNEL_SIZE := 4096k
  IMAGE_SIZE := 32768k
  UBINIZE_OPTS := -E 5
  IMAGES += kernel1.bin rootfs0.bin factory.bin breed-factory.bin
  IMAGE/kernel1.bin := append-kernel | check-size $$$$(KERNEL_SIZE)
  IMAGE/rootfs0.bin := append-ubi | check-size $$$$(IMAGE_SIZE)
  IMAGE/factory.bin := append-kernel | pad-to $$(KERNEL_SIZE) | append-ubi | check-size $$$$(IMAGE_SIZE)
  IMAGE/breed-factory.bin := append-kernel | pad-to $$(KERNEL_SIZE) | append-kernel | pad-to $$(KERNEL_SIZE) | append-ubi | check-size $$$$(IMAGE_SIZE)
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
  DEVICE_VENDOR := Xiaomi
  DEVICE_MODEL := Mi Router R3
  DEVICE_PACKAGES := kmod-mt76x2 kmod-usb2 kmod-usb-ohci uboot-envtools
endef
TARGET_DEVICES += xiaomi_miwifi-r3
"""

if new not in text:
    if old not in text:
        raise SystemExit("ERROR: exact Device/xiaomi_miwifi-r3 block not found in mt7620.mk")
    text = text.replace(old, new, 1)
    mk.write_text(text, encoding="utf-8")
    print("Patched Device/xiaomi_miwifi-r3: added factory.bin + breed-factory.bin")
else:
    print("Device/xiaomi_miwifi-r3 already patched")
PY

mkdir -p "$LEDE_DIR/files/etc/uci-defaults"
install -m 0755 "$REPO_DIR/files/etc/uci-defaults/zz-miwifi-r3-tuning" \
  "$LEDE_DIR/files/etc/uci-defaults/zz-miwifi-r3-tuning"

# Linux 5.10 audit headers lack AUDIT_ARCH_LOONGARCH64, which newer procd
# references unconditionally in jail/seccomp-oci.c.
mkdir -p "$LEDE_DIR/package/system/procd/patches"
install -m 0644 "$REPO_DIR/patches/procd/003-seccomp-oci-compat-old-headers.patch" \
  "$LEDE_DIR/package/system/procd/patches/003-seccomp-oci-compat-old-headers.patch"

echo "--- patched device definition ---"
sed -n '/^define Device\/xiaomi_miwifi-r3$/,/^TARGET_DEVICES += xiaomi_miwifi-r3$/p' "$MK"
