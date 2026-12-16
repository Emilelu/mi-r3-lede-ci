# 小米路由器 3（R3）Lean LEDE 折腾全记录（脱敏版）

本文记录从云编译固件、刷机、PassWall、电脑 WinNAT/TUN、双上行 ECMP、Wi-Fi 调优到最终“只走主路由”方案的完整过程，以及涉及的文件和回滚方式。

> **脱敏说明**：仓库内所有 SSID、Wi-Fi 密码、路由器后台密码、代理节点/域名/地址、MAC 地址、客户端主机名都已替换为占位符或省略。脚本中的 `192.168.x.x` 和端口是 RFC1918/示例拓扑参数，可以直接按自己的网段修改；不要把真实的 `/etc/config/*` 或带凭据的备份提交进 Git。

## 占位符

| 占位符 | 含义 |
| --- | --- |
| `<MAIN_SSID>` | 主路由 5G SSID |
| `<MAIN_5G_PSK>` | 主路由 5G 密码 |
| `<R3_5G_SSID>` / `<R3_2.4G_SSID>` | R3 5G / 2.4G SSID |
| `<R3_PSK>` | R3 Wi-Fi 密码 |
| `<ROUTER_PASSWORD>` | R3 root/LuCI 密码 |
| `<PROXY_NODE>` / `<PROXY_SERVER>` | PassWall 原代理节点及服务器（不公开） |
| `<PC_ETH_IP>` / `<PC_WIFI_IP>` | 电脑有线/无线地址（示例 `192.168.137.1` / 主路由 DHCP） |
| `<CLIENT_IP>` | R3 局域网下的客户端地址（示例 `192.168.1.122`） |

## 0. 最终形态

硬件：Xiaomi Mi Router R3，MT7620A 单核（580MHz），128MB RAM，128MB SLC NAND，1×WAN + 2×LAN 均为 100Mbps，5G 射频 MT76x2（2×2 VHT80），2.4G 射频 MT7620。

最终网络：

```text
主路由 5G (<MAIN_SSID>, 信道 149 / VHT80)
        ^
        | STA: wlan0-2 (192.168.2.x, DHCP)
        |
+-------+----------------------------------------------------+
| R3                                                         |
|  br-lan 192.168.1.1/24                                     |
|    ├─ 5G AP  wlan0-1: <R3_5G_SSID>,  信道 149 VHT80        |
|    ├─ 2.4G AP wlan1:  <R3_2.4G_SSID>, 信道 11 HT20         |
|    └─ LAN 口（Port 1 / Port 4）                            |
|                                                            |
|  WAN eth0.2: 192.168.137.2/24, gw 192.168.137.1            |
+------------------------------------------------------------+
        |
        | 网线接电脑有线网卡（电脑侧为 192.168.137.1/24 + WinNAT）
        v
电脑 Ethernet 192.168.137.1 (WinNAT "R3-WAN"，IPv4 转发)
电脑 Wi-Fi → 主路由（Clash Verge Rev / Mihomo TUN 开启）
电脑 Clash mixed-port: 192.168.137.1:17890（SOCKS5/HTTP）
```

最终状态：

- R3 IPv4 默认路由只走主路由：`default via 192.168.2.1 dev wlan0-2`，由 `/etc/dualwan-main-only` 标记控制。
- 主路由 5G 直出下 `speedtest.cn` 实测约 200M 宽带水平；有线口仍是百兆物理上限（约 94Mbps TCP）。
- R3 IPv6 只走主路由 `wlan0-2`，得到的全局地址来自主路由 RA；WAN `eth0.2` 没有全局 IPv6。
- PassWall 的分流规则保留，但代理类规则统一转发到电脑 Clash 的 SOCKS 端口；R3 上只跑 Xray shunt + DNS，不跑 sing-box 和任何远端代理节点。
- PassWall 自动启动保持关闭（手动启动），因为启动一次约 1～2 分钟且内存占用较高。
- IPv4 双上行能力已实现为可选模式（删除 `/etc/dualwan-main-only` 即启用 ECMP），默认保持主路由单上行。

## 1. 固件云编译

仓库：`Emilelu/mi-r3-lede-ci`

关键决定：

- 上游 `coolsnowwolf/lede` 最新 `master` 已在 `ceb680a46340`（2026-11-01，ramips 迁移 QWRT Linux 6.18）中删除 `mt7620_nand` 和 `xiaomi_miwifi-r3`。
- 工作流固定在最后一个原生支持 R3 的提交：`f1a2fa877daa56ec5aff2525c3cbcaa3806b4cd8`，目标 `ramips/mt7620`，Profile `xiaomi_miwifi-r3`。
- `luci-app-turboacc` 已从 `coolsnowwolf/luci` 删除，工作流从删除前提交 `d27cdc8ce2513e2caebda0fb60d8fddcd82eca01` 恢复该包并重新生成 feed 索引。
- 参考恩山帖子：<https://www.right.com.cn/forum/forum.php?mod=viewthread&tid=8442511>，采用 pb-boot 先刷 `breed-factory.bin`、再进系统刷 `sysupgrade.bin`（取消保留配置）的路径。

构建过程中遇到的问题（对应已有修复文件/工作流步骤）：

1. 下载阶段卡住：改用 `DOWNLOAD_MIRROR=https://sources.cdn.openwrt.org`，下载超时 25 分钟，`make download -j16`，失败后再 `-j4` 重试。
2. 宿主工具 `tools/dwarves` 等被 CMake 4.x 拒绝：设置 `CMAKE_POLICY_VERSION_MINIMUM=3.5`。
3. procd 在 Linux 5.10 上缺少 `AUDIT_ARCH_LOONGARCH64` 宏：使用 `patches/procd/003-seccomp-oci-compat-old-headers.patch`。
4. 内核 `.config` 里 `CONFIG_KALLSYMS` 仍被选中：`KERNEL_BPF_EVENTS`、`KERNEL_KPROBES` 会间接选中 `KALLSYMS`，已全部关闭，并在构建末尾验证内核 `.config` 为 `# CONFIG_KALLSYMS is not set`。
5. 编译并发降到 `make -j4`，减少内存溢出。

构建结果（run 7）：

- 构建运行：<https://github.com/Emilelu/mi-r3-lede-ci/actions/runs/49669558896>
- Release：<https://github.com/Emilelu/mi-r3-lede-ci/releases/tag/mi-r3-lede-f1a2fa87-run7>
- LEDE commit：`f1a2fa877daa56ec5aff2525c3cbcaa3806b4cd8`
- 上游 HEAD（记录时）：`5da4690b54bf8d5a03ffcc46331052b9686ace3a`
- 内核：Linux 5.10.273，`# CONFIG_KALLSYMS is not set`
- 集成：LuCI、`luci-compat`、`kmod-zram` + `zram-swap`（64MiB lzo）、`luci-app-turboacc`（flow offloading + BBR）、`luci-app-passwall`（Xray + geodata + SSR-libev + simple-obfs，nftables 透明代理）
- 精简：Docker、PassWall2、SSR-Plus、vsftpd、filetransfer、vlmcsd、ddns、upnp、wol、nlbwmon 等全部关闭

镜像文件与 SHA256：

| 文件 | SHA256 |
| --- | --- |
| `openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs-breed-factory.bin` | `5aa3a76b524e1ba412e83cf1cb5099b5153b96ab7b8c51a2b4c845d81ffe9432` |
| `openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs-factory.bin` | `a0a45a6b9fa90ce27ad8bf81736395af3165fb9eaa0ee76318d2b5b0cb230cab` |
| `openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs-sysupgrade.bin` | `ed90f6050a8313ae7b2bc1307143e2510d423c7bb17ec9b25e3ad3ed5db48b28` |
| `openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs-kernel1.bin` | `9e1646e7715d7f71b958cbb5558ea59670cc6ee044d60344232f6a4fec475696` |
| `openwrt-ramips-mt7620-xiaomi_miwifi-r3-squashfs-rootfs0.bin` | `68563b9c5665ddda7764f851f57d94638ebb3256c234a65c97f9501bb409b859` |

刷机顺序：

1. 电脑有线网卡设 `192.168.1.3/24`，接 R3 LAN 口，打开 `http://192.168.1.1` 进入 pb-boot。
2. 刷 `...-squashfs-breed-factory.bin`，等待写入完成并重启。
3. 电脑改回 DHCP，访问 `http://192.168.1.1`（默认 `root / password`），在 LuCI 的“备份与升级”里刷 `...-squashfs-sysupgrade.bin`，**取消“保留配置”**。
4. 重启后重新配置；首次启动较慢，等 3～5 分钟。

仓库内现有文件：

- `.github/workflows/build-lede-xiaomi-r3.yml`
- `configs/xiaomi-r3.seed`
- `files/etc/uci-defaults/zz-miwifi-r3-tuning`
- `patches/procd/003-seccomp-oci-compat-old-headers.patch`
- `scripts/patch-target.sh`
- `scripts/verify-config.sh`
- `scripts/verify-artifacts.sh`

## 2. 电脑 WinNAT、R3 WAN 与局域网访问

最初试过 Windows ICS，但把 Wi-Fi 适配器误设为共享私有口后 Wi-Fi 被改成 `192.168.137.1` 并断网；恢复方法是禁用 ICS、把 Wi-Fi 改回 DHCP 并重新连接。最终改用**只动有线网卡的 WinNAT 方案**，不再触碰电脑 Wi-Fi：

电脑侧：

- Ethernet 静态 `192.168.137.1/24`，无默认网关，metric 500
- 开启 Ethernet IPv4 Forwarding
- `New-NetNat -Name 'R3-WAN' -InternalIPInterfaceAddressPrefix '192.168.137.0/24'`
- 添加持久路由：`192.168.1.0/24` via `192.168.137.2`，出接口 Ethernet（用于从电脑访问 R3 LAN 设备）
- 脚本见 [`deploy/pc/setup-pc-winnat.ps1`](../deploy/pc/setup-pc-winnat.ps1) 和 [`deploy/pc/add-r3-lan-route.ps1`](../deploy/pc/add-r3-lan-route.ps1)

R3 侧：

- `network.wan`（`eth0.2`）静态 `192.168.137.2/24`，网关 `192.168.137.1`，DNS `223.5.5.5`，metric 20
- 防火墙规则名（脚本会创建同名 section）：
  - `Allow-PC-192.168.137-to-LAN`：`src=wan`, `src_ip=192.168.137.0/24`, `dest=lan`, `target=ACCEPT`
  - `Allow-PC-192.168.137-to-Router`：`src=wan`, `src_ip=192.168.137.0/24`, `target=ACCEPT`
- 另外保留从主路由网段访问 LuCI/SSH 的规则（实际网段会变，脚本通过 `MAIN_LAN_CIDR` 参数传入）
- 生成脚本见 [`deploy/r3/setup-r3-network.sh`](../deploy/r3/setup-r3-network.sh)

Clash TUN 验证：

- 电脑上 Clash Verge Rev 使用 `Mihomo` TUN（`mixed-port: 17890`，允许局域网连接）。
- 让 R3 通过 WAN 下载时，电脑 `Mihomo` TUN 接收计数与 Ethernet 转发计数同步增长；说明 R3 WAN 流量经 WinNAT 后进入了电脑路由表，命中 Clash TUN 的公网路由，而不是绕过 Clash 直出 Wi-Fi。
- R3 能通过 `192.168.137.1:17890` 访问电脑 Clash 的 SOCKS5 端口，供 PassWall 转发代理流量。

## 3. 双上行 ECMP（可选模式）

mwan3 曾尝试安装，但固件缺少 `kmod-nft-compat`、`kmod-ipt-conntrack-extra`、`kmod-ipt-ipopt` 等内核模块，iptables 规则无法加载，已卸载。最终使用 Linux 内核的多路径默认路由：

```text
default
    nexthop via 192.168.2.1 dev wlan0-2 weight 1
    nexthop via 192.168.137.1 dev eth0.2 weight 1
```

关键点：

- L4 哈希：`net.ipv4.fib_multipath_hash_policy=1`、`net.ipv6.fib_multipath_hash_policy=1`，否则只看源/目的 IP，测速多连接会被哈希到同一出口（曾出现测速只走 WAN 的假象）。
- STA 接口名可能不是 `wlan0`：当 5G AP 占用 `wlan0-1` 时，STA 会变成 `wlan0-2`；脚本通过 `ubus call network.interface.wwan status` 的 `l3_device` 和 `route[0].nexthop` 动态获取接口与网关。
- 持久化：`/usr/local/sbin/dualwan-ecmp.sh`、`/etc/init.d/dualwan-ecmp`、`/etc/hotplug.d/iface/99-dualwan-ecmp`。
- 主路由单上行模式：存在 `/etc/dualwan-main-only` 时脚本只添加 `default via <WLAN_GW> dev <WLAN_IF>`。当前仓库默认示例也是这个模式；删除标记并重跑脚本即恢复双上行。
- 实测结论：双上行时测速在 100M～200M 间波动，单条连接不会叠加；WAN 端口只有百兆，PC 侧还有 WinNAT；改为只走主路由后 `speedtest.cn` 稳定到约 200M，因此最终保留主路由单上行。

脚本：

- [`deploy/r3/dualwan-ecmp.sh`](../deploy/r3/dualwan-ecmp.sh)
- [`deploy/r3/dualwan-ecmp.init`](../deploy/r3/dualwan-ecmp.init)
- [`deploy/r3/99-dualwan-ecmp.hotplug`](../deploy/r3/99-dualwan-ecmp.hotplug)
- [`deploy/r3/set-main-only.sh`](../deploy/r3/set-main-only.sh)
- [`deploy/r3/set-dual-uplink.sh`](../deploy/r3/set-dual-uplink.sh)

## 4. PassWall 分流与电脑 Clash SOCKS

原始 PassWall 方案（节点为 `<PROXY_NODE>`，类型 AnyTLS/sing-box；分流节点 `myshunt` 为 Xray `_shunt`）：

- 直连规则：`clash_direct_local`、`clash_direct_bing`、`clash_direct_private`、`clash_direct_apple`、`clash_direct_cn`、`clash_direct_lancidr`、`clash_direct_cncidr`
- 代理规则：`clash_proxy_early`、`clash_proxy_aigc`、`clash_proxy_ads`、`clash_proxy_microsoft`、`clash_proxy_google`、`clash_proxy_generic`、`clash_proxy_telegram`，默认节点也是代理

最初 PassWall 同时跑 Xray + sing-box，在这台 128MB RAM 的机器上造成内存紧张（可用内存约 8MB、swap 40MB+、LuCI 严重卡顿）。处理过程：

1. 停止 PassWall，关闭 `/etc/rc.d/S99passwall*` 自启；保留配置。
2. 后来需要继续使用它的分流规则，新增 PassWall 节点 `pcclash`：
   - 类型：Xray，协议：`socks`
   - 地址：`192.168.137.1`（电脑 Ethernet），端口：`17890`（Clash Verge mixed-port）
   - 所有 `clash_proxy_*` 规则和 `default_node` 改指向 `pcclash`
   - 所有 `clash_direct_*` 规则保持 `_direct`
3. 这样 Xray 只作为分流器运行，代理类流量走 `eth0.2 → 电脑 Clash SOCKS`，直连流量走 R3 默认路由（当前是主路由）；sing-box 和远端节点不再启动。
4. 修复测速卡顿：PassWall 默认 `tcp_redir_ports` 只包含常用端口（22/25/53/80/143/443/.../9418），而 `speedtest.cn` 数据连接使用 TCP **51090**。控制连接走代理、数据连接直连导致测速不动。设置：

```sh
uci set passwall.@global_forwarding[0].tcp_redir_ports='1:65535'
uci commit passwall
```

重启 PassWall 后，nftables 出现针对所有 TCP 的 `redirect to :1041` 规则；抓包/conntrack 可见 51090 连接完成约 200MB 传输，测速正常。

注意：

- PassWall 重启约需 1～2 分钟，启动期间 CPU/Load 很高，属正常现象。
- 当前 PassWall 是手动启动状态，开机自启仍关闭；重启 R3 后需要 `/etc/init.d/passwall start` 或重新开启自启。
- 电脑上的 Clash Verge 及 `mixed-port 17890` 必须保持运行；否则代理规则流量无法转发，直连规则不受影响。
- PassWall 的代理类流量实际走电脑 Clash 的 SOCKS 入口（等价于走电脑 Clash 规则/代理），不是经过电脑 TUN 虚拟网卡；直连流量不经过电脑。
- 脱敏后的配置脚本：[`deploy/r3/setup-passwall-pc-clash.sh`](../deploy/r3/setup-passwall-pc-clash.sh)。脚本中的分流 section 名称需与自己的 `/etc/config/passwall` 对照，真实节点密码/地址不要提交到仓库。

## 5. Wi-Fi 调优

5G：

- 主路由 5G 当前为信道 149（5745MHz，VHT80）。R3 的 STA 连主路由信道 149，而 R3 5G AP 原配置是信道 36；同一块 MT76x2 射频不能同时工作在两个信道，hostapd 会报 `Wrong coupling between HT and VHT/HE channel setting`，5G AP 实际不发送信标，手机扫不到。
- 修复：`wireless.radio0.channel='149'`、`htmode='VHT80'`，重载后 AP/STA 都在 149/VHT80；错误日志消失。
- 重新加载后接口名可能变化：5G AP = `wlan0-1`，5G STA = `wlan0-2`；脚本已按 `wwan` 的 `l3_device` 动态识别，不要硬编码 `wlan0`。
- 5G AP 与 STA 共用一块射频，客户端预期吞吐实测约 69Mbps（AP+STA 同频竞争），不要用理论 866Mbps 判断。

2.4G：

- 启用 `wireless.radio1`，国家码 `CN`，`channel='11'`（2462MHz），`htmode='HT20'`，SSID `<R3_2.4G_SSID>`，WPA2 PSK/CCMP。
- 扫描依据：信道 6 邻居最多且最强（约 -69dBm）；信道 1 次之（约 -75dBm）；信道 11 最少且最弱（约 -77dBm），故选 11。2.4G 环境拥挤，20MHz 比 40MHz 更稳定。
- 2.4G AP 为 `wlan1`。

脚本：[`deploy/r3/setup-r3-wireless.sh`](../deploy/r3/setup-r3-wireless.sh)

## 6. IPv6 行为

- R3 只有 `wlan0-2`（主路由 STA）获得全局 IPv6 地址（来自主路由 RA，前缀会随主路由变化）和 IPv6 默认路由。
- R3 WAN `eth0.2` 只有链路本地 `fe80::`，没有全局 IPv6；电脑 Ethernet 静态配置和 WinNAT 仅处理 IPv4。
- 因此：

| 模式 | IPv4 出口 | IPv6 出口 |
| --- | --- | --- |
| 主路由单上行（当前） | `wlan0-2 → 主路由` | `wlan0-2 → 主路由` |
| 双上行（删除标记后） | `wlan0-2 + eth0.2` ECMP | `wlan0-2 → 主路由` |

- 验证命令：`ping -6 -c 1 2400:3200::1`、`curl -6 -sS -o /dev/null -w '%{http_code}\n' https://www.baidu.com`，均成功。
- 不建议强行让 WAN/PC TUN 承载 IPv6：Windows WinNAT 不做 IPv6 NAT，R3 WAN 需要额外的 PC 侧 IPv6 转发/RA/NAT66 配置，复杂且不稳定。IPv6 留在主路由直出即可。

## 7. 是否优化到极致

未到绝对极致，但已接近现有硬件和功能组合的实用上限：

- 当前空闲：Load Average 约 0.08，CPU 约 80%空闲
- 可用内存约 13MB；zram 64MiB，已用约 37MB
- PassWall Xray shunt 约 25MB RSS，chinadns-ng / dnsmasq_default 各约 1～4MB
- 流量卸载：`flow_offloading=1`，`flow_offloading_hw=0`（MT7620 无硬件 NAT 卸载）
- 5G AP+STA 共用一个射频；WAN/LAN 都是百兆口；MT7620A 单核
- `speedtest.cn` 主路由直出约 200M；有线 LAN 客户端理论上限约 94Mbps TCP

继续优化只能做取舍：

1. 停掉 PassWall，把分流完全迁到电脑 Clash/规则提供器：R3 可再省 20～30MB 内存，但失去 PassWall 本地规则引擎，且电脑必须常开。
2. 恢复双上行：删除 `/etc/dualwan-main-only` 后重跑脚本；吞吐更依赖测速连接数与哈希，WAN 口上限 100M。
3. 换硬件：要稳定 300M、双 WAN 千兆、更多设备，MT7620A + 128MB + 百兆口已经是物理瓶颈。

## 8. 文件与复现/回滚

新增/相关的部署文件：

```text
deploy/
  pc/
    setup-pc-winnat.ps1
    add-r3-lan-route.ps1
    disable-ics-restore-wifi.ps1
  r3/
    dualwan-ecmp.sh
    dualwan-ecmp.init
    99-dualwan-ecmp.hotplug
    set-main-only.sh
    set-dual-uplink.sh
    setup-r3-network.sh
    setup-r3-wireless.sh
    setup-passwall-pc-clash.sh
docs/
  r3-ops-journey.md
```

R3 侧安装示例（在 R3 上执行）：

```sh
install -m 0755 deploy/r3/dualwan-ecmp.sh /usr/local/sbin/dualwan-ecmp.sh
install -m 0755 deploy/r3/dualwan-ecmp.init /etc/init.d/dualwan-ecmp
install -m 0755 deploy/r3/99-dualwan-ecmp.hotplug /etc/hotplug.d/iface/99-dualwan-ecmp
/etc/init.d/dualwan-ecmp enable

# 选择模式
sh deploy/r3/set-main-only.sh    # 只走主路由（当前）
# sh deploy/r3/set-dual-uplink.sh # 恢复双上行
```

电脑侧（管理员 PowerShell）：

```powershell
powershell -ExecutionPolicy Bypass -File deploy\pc\setup-pc-winnat.ps1
powershell -ExecutionPolicy Bypass -File deploy\pc\add-r3-lan-route.ps1
```

配置类脚本（`setup-r3-network.sh`、`setup-r3-wireless.sh`、`setup-passwall-pc-clash.sh`）会通过环境变量读取 SSID/密码/网段，不在仓库保存任何真实凭据；执行前先备份并对照自己的 UCI section 名称。

R3 上现场备份（**只保存在路由器本地，未提交仓库**）：

- `/root/wireless.bak-2g-enable`：开启 2.4G 前的无线备份
- `/root/passwall.bak-pcclash`：改 `pcclash` 前的 PassWall 备份
- `/root/passwall.bak-allports`：改 `tcp_redir_ports=1:65535` 前的 PassWall 备份
- `/tmp/network.bak-before-dualwan`：双上行实验前的 network 备份（`/tmp` 重启会清空）
- 电脑本地 `D:\Mi R3 LEDE` 还保留了本次折腾的临时测试脚本和日志，不属于仓库内容

回滚要点：

- 关闭 PassWall：`/etc/init.d/passwall stop`；恢复配置可从 `/root/passwall.bak-*` 取回后同步到仓库外备份。
- 恢复双上行/主路由单上行：删除或创建 `/etc/dualwan-main-only` 后执行 `/usr/local/sbin/dualwan-ecmp.sh`。
- 恢复无线：`uci` 恢复 `/root/wireless.bak-2g-enable` 或按需调整 `radio0.channel`、`radio1`。
- 电脑侧回退：禁用/移除 WinNAT `R3-WAN`，恢复 Ethernet DHCP 与默认路由（本仓库不包含破坏性回退脚本，按需手动操作）。

## 9. 脱敏检查

本仓库的文档和脚本不包含：

- 真实路由器密码、SSID、Wi-Fi PSK
- 真实代理节点地址、域名、端口、密码、UUID
- MAC 地址、客户端主机名、手机型号
- 真实订阅链接、Clash 配置、PassWall 完整配置备份

提交前已用关键词扫描确认上述凭据未进入仓库；如果后续维护时要贴日志或配置，先做同样的替换。
