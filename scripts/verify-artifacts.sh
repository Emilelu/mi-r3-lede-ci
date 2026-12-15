#!/usr/bin/env bash
set -euo pipefail

LEDE_DIR="${1:?usage: verify-artifacts.sh <lede-dir>}"
LEDE_DIR="$(cd "$LEDE_DIR" && pwd)"
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BIN_DIR="$LEDE_DIR/bin/targets/ramips/mt7620"
DIST="$REPO_DIR/dist"
PREFIX="openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs"

rm -rf "$DIST"
mkdir -p "$DIST"

for f in \
  "$PREFIX-breed-factory.bin" \
  "$PREFIX-factory.bin" \
  "$PREFIX-sysupgrade.bin" \
  "$PREFIX-kernel1.bin" \
  "$PREFIX-rootfs0.bin"; do
  if [ ! -s "$BIN_DIR/$f" ]; then
    echo "ERROR: missing or empty firmware artifact: $BIN_DIR/$f" >&2
    ls -la "$BIN_DIR" >&2 || true
    exit 1
  fi
done

cp -a "$BIN_DIR"/*.bin "$BIN_DIR"/*.manifest "$BIN_DIR"/profiles.json "$BIN_DIR"/sha256sums "$DIST"/ 2>/dev/null || true
cp -a "$LEDE_DIR/.config" "$DIST/config.txt"
if [ -f "$LEDE_DIR/config-key-lines.txt" ]; then
  cp -a "$LEDE_DIR/config-key-lines.txt" "$DIST/config-key-lines.txt"
fi

KERNEL_CFG="$(find "$LEDE_DIR/build_dir" -path '*/linux-5.10*/.config' -type f 2>/dev/null | head -n 1 || true)"
KERNEL_KALLSYMS_LINE="not-found"
if [ -n "$KERNEL_CFG" ]; then
  if grep -qE '^CONFIG_KALLSYMS(=y|_ALL=y)' "$KERNEL_CFG"; then
    echo "ERROR: CONFIG_KALLSYMS is enabled in $KERNEL_CFG" >&2
    grep -E 'KALLSYMS' "$KERNEL_CFG" >&2 || true
    exit 1
  fi
  KERNEL_KALLSYMS_LINE="$(grep -E 'KALLSYMS' "$KERNEL_CFG" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
  [ -n "$KERNEL_KALLSYMS_LINE" ] || KERNEL_KALLSYMS_LINE="not set (absent from kernel .config)"
fi
echo "Kernel config: ${KERNEL_CFG:-not found}"
echo "KALLSYMS: $KERNEL_KALLSYMS_LINE"

(
  cd "$DIST"
  sha256sum \
    "$PREFIX-breed-factory.bin" \
    "$PREFIX-factory.bin" \
    "$PREFIX-sysupgrade.bin" \
    "$PREFIX-kernel1.bin" \
    "$PREFIX-rootfs0.bin" > sha256sums.txt
)

size_bytes() { stat -c '%s' "$1"; }
size_human() { du -h "$1" | awk '{print $1}'; }

FEED_INFO=""
for feed in packages luci routing telephony helloworld; do
  if [ -d "$LEDE_DIR/feeds/$feed/.git" ]; then
    rev="$(git -C "$LEDE_DIR/feeds/$feed" rev-parse HEAD 2>/dev/null || echo unknown)"
    FEED_INFO="${FEED_INFO}${feed}=${rev}"$'\n'
  fi
done

cat > "$DIST/build-info.txt" <<EOF
build_time_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
run_id=${GITHUB_RUN_ID:-local}
run_number=${GITHUB_RUN_NUMBER:-local}
repo=${GITHUB_REPOSITORY:-Emilelu/mi-r3-lede-ci}
lede_commit=${LEDE_COMMIT:-f1a2fa877daa56ec5aff2525c3cbcaa3806b4cd8}
lede_short=${LEDE_SHORT:-f1a2fa87}
upstream_lede_head=${UPSTREAM_HEAD:-unknown}
turboacc_restored_from=${TURBOACC_SHA:-d27cdc8ce2513e2caebda0fb60d8fddcd82eca01}
kernel_config=${KERNEL_CFG:-not-found}
kernel_kallsyms=${KERNEL_KALLSYMS_LINE}
feed_commits:
${FEED_INFO}
image_sizes_bytes:
EOF
for f in "$DIST/$PREFIX-breed-factory.bin" "$DIST/$PREFIX-factory.bin" "$DIST/$PREFIX-sysupgrade.bin" "$DIST/$PREFIX-kernel1.bin" "$DIST/$PREFIX-rootfs0.bin"; do
  echo "  $(basename "$f") $(size_bytes "$f") $(size_human "$f")" >> "$DIST/build-info.txt"
done

cat > "$DIST/RELEASE_NOTES.md" <<EOF
# 小米路由器3 (Xiaomi Mi Router R3) Lean LEDE 云编译固件

- 构建运行：${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-Emilelu/mi-r3-lede-ci}/actions/runs/${GITHUB_RUN_ID:-0}
- 实际 LEDE commit：\`${LEDE_COMMIT:-f1a2fa877daa56ec5aff2525c3cbcaa3806b4cd8}\`
- 上游最新 master：\`${UPSTREAM_HEAD:-unknown}\`（已移除 mt7620 NAND / xiaomi_miwifi-r3，故采用最后一个原生支持 R3 的提交）
- 内核：Linux 5.10（Lean LEDE 24.10 分支默认），\`CONFIG_KERNEL_KALLSYMS\` 已关闭
- 集成：LuCI、Zram（64 MiB swap + lzo）、Turbo ACC（软件 flow offloading + BBR）、PassWall（Xray + geodata + SSR-libev + simple-obfs）
- 未集成：Docker、PassWall2、SSR-Plus 及其他重复/无关重型服务

## 文件说明

- \`${PREFIX}-breed-factory.bin\`：**pb-boot 底包**（双内核 + UBI rootfs，与论坛 XWRT breed-factory 布局一致），在 pb-boot 后台 192.168.1.1 刷入。
- \`${PREFIX}-sysupgrade.bin\`：**LEDE 完整包**，进入系统后在 LuCI 上传刷入，取消“保留配置”。
- \`${PREFIX}-factory.bin\`：单内核 factory 备用底包（同布局去掉第二个内核）。
- \`${PREFIX}-kernel1.bin\` / \`rootfs0.bin\`：拆分内核与 UBI rootfs，备用。

## 刷机顺序

1. 电脑有线网卡设为 \`192.168.1.3/24\`，网线接路由器 LAN 口，浏览器打开 \`http://192.168.1.1\` 进入 pb-boot。
2. 在 pb-boot 上传 \`${PREFIX}-breed-factory.bin\` 并刷入，等待写入完成与路由器重启。
3. 将电脑网卡改回自动获取 IP（DHCP），访问 \`http://192.168.1.1\`，用户名 \`root\`，密码 \`password\`。
4. 进入 LuCI → 系统 → 备份与升级 → 刷写新固件，上传 \`${PREFIX}-sysupgrade.bin\`，**取消勾选“保留配置”**，刷入并等待重启。
5. 重启后重新访问 \`http://192.168.1.1\` 完成配置；首次启动较慢，请等待 3–5 分钟。

SHA256 见 \`sha256sums.txt\`；关键 .config 行见 \`config-key-lines.txt\`。
EOF

{
  echo "## 小米路由器3 Lean LEDE 构建结果"
  echo
  echo "- LEDE commit: \`${LEDE_COMMIT:-f1a2fa877daa56ec5aff2525c3cbcaa3806b4cd8}\`"
  echo "- 上游 HEAD: \`${UPSTREAM_HEAD:-unknown}\`（已无 R3 支持）"
  echo "- 运行链接: ${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-Emilelu/mi-r3-lede-ci}/actions/runs/${GITHUB_RUN_ID:-0}"
  echo
  echo "| 文件 | 大小 | SHA256 |"
  echo "| --- | ---: | --- |"
  while read -r hash name; do
    echo "| $name | $(size_human "$DIST/$name") ($(size_bytes "$DIST/$name") bytes) | \`$hash\` |"
  done < "$DIST/sha256sums.txt"
  echo
  echo "### 关键 .config"
  echo '```'
  cat "$DIST/config-key-lines.txt" 2>/dev/null || true
  echo '```'
  echo
  echo "### 内核 KALLSYMS 验证"
  echo '```'
  echo "$KERNEL_KALLSYMS_LINE"
  echo '```'
} > "$DIST/summary.md"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  cat "$DIST/summary.md" >> "$GITHUB_STEP_SUMMARY"
fi

echo "=== Artifact validation passed ==="
cat "$DIST/sha256sums.txt"
cat "$DIST/build-info.txt"
