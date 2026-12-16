# 小米路由器3 (Xiaomi Mi Router R3) Lean LEDE CI

通过 GitHub Actions 为 Xiaomi Mi Router R3（MT7620A / 128MB SLC NAND / 128MB RAM / pb-boot）云编译 Lean LEDE 固件。

## 关键说明

- 上游 `coolsnowwolf/lede` 最新 `master` 已在 2026-11-01 的 `ceb680a46340`（ramips 迁移到 QWRT Linux 6.18）中删除 `mt7620_nand` 与 `xiaomi_miwifi-r3` 设备定义。
- 本工作流固定使用**迁移前最后一个原生支持 R3 的提交**：`f1a2fa877daa56ec5aff2525c3cbcaa3806b4cd8`。在该提交中，R3 归属 `ramips/mt7620` 子目标（子目标 `target.mk` 带 `FEATURES+=usb nand ramdisk`，设备定义使用 UBI/NAND），Profile 为 `xiaomi_miwifi-r3`。
- `luci-app-turboacc` 已于 2026-10-29 从 `coolsnowwolf/luci` 删除；工作流在 `feeds update` 后从删除前的父提交 `d27cdc8ce2513e2caebda0fb60d8fddcd82eca01` 恢复该包并重新生成 feed 索引。
- 参考恩山帖子 [【2025】小米路由器3(R3) 自编译LEDE（OpenWrt 24.10.2）固件 纯净学术版](https://www.right.com.cn/forum/forum.php?mod=viewthread&tid=8442511)，采用其刷机路径：pb-boot 先刷 `breed-factory` 底包，再进系统刷 `sysupgrade` 完整包并取消保留配置。

## 配置语义

| 项目 | 值 |
| --- | --- |
| Target System | MediaTek Ralink MIPS (`ramips`) |
| Subtarget | MT7620 based boards (`mt7620`，含 NAND/UBI) |
| Target Profile | Xiaomi Mi Router R3 (`xiaomi_miwifi-r3`) |
| LuCI | `luci` + `luci-compat` |
| Zram | `kmod-zram` + `zram-swap`（首次启动自动启用 64 MiB lzo swap） |
| Turbo ACC | `luci-app-turboacc`（flow offloading + BBR；禁用不适用于 MT7620 的硬件 offload） |
| PassWall | `luci-app-passwall` + Xray + v2ray-geodata + SSR-libev client + simple-obfs（nftables 透明代理） |
| 内核体积 | `# CONFIG_KERNEL_KALLSYMS is not set` |
| 精简项 | 关闭 Docker、PassWall2、SSR-Plus、vsftpd、filetransfer、vlmcsd、ddns、upnp、wol、nlbwmon 等 |

## 产物

- `openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs-breed-factory.bin`：pb-boot 底包（双 4MiB 内核槽 + UBI rootfs）。
- `openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs-factory.bin`：单内核 factory 备用底包。
- `openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs-sysupgrade.bin`：LEDE 完整升级包。
- `kernel1.bin` / `rootfs0.bin`：拆分镜像备用。
- `.config`、关键配置行、SHA256、构建信息。

## 刷机顺序

1. 电脑有线网卡设为 `192.168.1.3/24`，网线接 R3 的 LAN 口，浏览器打开 `http://192.168.1.1` 进入 pb-boot。
2. 在 pb-boot 上传并刷入 `...-squashfs-breed-factory.bin`，等待完成并重启。
3. 电脑改回 DHCP，访问 `http://192.168.1.1`（root / password）。
4. LuCI → 系统 → 备份与升级 → 刷写新固件，上传 `...-squashfs-sysupgrade.bin`，**取消“保留配置”**，刷入并等待 3–5 分钟。
5. 重启后访问 `http://192.168.1.1` 配置 PassWall 节点等。

## 实战记录与复现脚本（已脱敏）

从云编译、刷机、PassWall 分流、电脑 WinNAT/TUN、双上行 ECMP、双频 Wi-Fi 到最终“只走主路由”方案的全过程，以及涉及的可复用脚本，见：

- [`docs/r3-ops-journey.md`](docs/r3-ops-journey.md)：完整折腾记录、参数、验证结果、性能结论与回滚方式
- [`deploy/pc/`](deploy/pc/)：电脑侧 WinNAT、R3 LAN 路由、ICS 误配置恢复脚本
- [`deploy/r3/`](deploy/r3/)：双上行 ECMP / 主路由单上行切换、网络/防火墙/无线/PassWall 配置脚本

仓库中的文档和脚本已脱敏：不包含真实 SSID、Wi-Fi 密码、路由器密码、代理节点/域名/地址或订阅信息；配置脚本通过环境变量读取凭据，请勿把真实配置备份提交到 Git。
