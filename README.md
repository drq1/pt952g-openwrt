# 友华 PT952G (EN7526FU) OpenWrt 刷机与运维续接文档

> 本文档整理了 **友华 PT952G** 从原厂系统破解、分区备份、TTL 调试、GitHub Actions 云端定制编译，到最终写入 256MB SPI-NAND 闪存并持久化运行 **OpenWrt 6.18** 的完整过程与关键参数。任何新对话直接读取本文件即可无缝接续后续配置或升级。

---

## 1. 硬件规格与关键接口

| 项目 | 实测参数 |
| :--- | :--- |
| **设备型号 / 主板丝印** | 友华 PT952G（中国联通定制 GPON）/ `PT936G REV1.0` |
| **主控 SoC** | **EcoNet EN7526FU**（`EN751221` 家族，MIPS 34Kc 双核四线程 900MHz，大端 `mips`） |
| **内存 (RAM)** | **256 MB** DDR3（OpenWrt 下可用约 `243 MB`） |
| **闪存 (Flash)** | **256 MB** Toshiba SPI-NAND (`TC58CVG1S3H`)，`en75_bmt` 坏块池 `163` 块，可用 `235 MiB` |
| **2.4G 无线** | **MediaTek MT7603E**（PCIe，`kmod-mt7603` 原生开源驱动） |
| **USB 接口** | **xHCI USB 3.0 / 2.0**（`xhci-mtk`，支持 `usb-storage` / `uas` / USB 网卡） |
| **Bootloader** | **TcBoot**（`EN751221 ... version 1.1 free bootbase`） |
| **TTL 串口焊盘 (`J521`)** | 位于主控 `EN7526FU` 右上方，从左到右依次为 **`VCC | TX | RX | GND`**<br>仅接 `TX`、`RX`、`GND`（3.3V），**切勿接 `VCC`**；波特率 `115200` 8N1 |

---

## 2. 当前运行环境与访问方式

* **OpenWrt 版本**：`OpenWrt SNAPSHOT (main)`，内核 `Linux 6.18.66`（2026-12-05 编译）
* **网页后台（Argon 简体中文）**：`http://192.168.222.250`
* **SSH 访问**：`ssh root@192.168.222.250`（当前密码：`root123`）
* **时区**：`Asia/Shanghai` (`CST-8`)
* **网络策略**：
  * 已预置关闭 `dnsmasq`（IPv4 DHCP）和 `odhcpd`（IPv6 RA/DHCPv6），**可安全直插主交换机而不干扰主网**。
  * 当前 `eth0` 接管内置交换机，4 个黄色网口硬件互通，可直接作为 **4 口交换机 + 2.4G AP + 旁路由** 使用。
* **闪存持久化**：`/overlay`（`/dev/ubi0_1` UBIFS）总计 `173.5 MB`，**剩余可用约 `168.7 MB`**，断电重启配置与软件不丢失。
* **已内置核心模块与软件**：
  * 内核模块：`kmod-tun`、`kmod-wireguard`、`kmod-nft-tproxy`、`kmod-nft-socket`、`kmod-mt7603`、`kmod-usb3`、`kmod-usb-storage`、`kmod-usb-storage-uas`、`kmod-fs-ext4/vfat/exfat/ntfs3`、`kmod-usb-net-rndis`、`kmod-usb-net-cdc-ether`
  * 应用与界面：`luci-theme-argon`、全套简体中文包（`luci-i18n-base-zh-cn` 等）、`luci-app-ttyd`、`luci-app-wol` (`etherwake`)、`luci-app-upnp`、`luci-proto-wireguard`、`zerotier`、`htop`、`curl`、`iperf3`、`nano`

---

## 3. 本地备份与仓库路径索引

* **原厂全套救砖备份**：`e:\work\pt952g_backup\`
  * `mtd0_bootloader.bin` (256 KB) / `tcboot_decompressed.bin` (解压后 `193,552` 字节)
  * `mtd1_romfile.bin` (256 KB) / `romfile.cfg` (XML 明文配置)
  * `mtd2_kernel.bin` (~1.63 MB) / `mtd3_rootfs.bin` (~16.4 MB)
  * `mtd4_tclinux.bin` (20 MB，**刷回原厂用此文件**)
  * `mtd10_reservearea.bin` (1.75 MB，含 MAC/SN/校准数据)
* **正式版 OpenWrt 固件产物**：`e:\work\pt952g_release\`
  * `tclinux_patched.trx`：**修正过 `2RDH` 总长度与 CRC32** 的 `TcBoot` 首次刷机包
  * `openwrt-econet-en751221-youhua_pt952g-squashfs-sysupgrade.bin`：**后续网页升级包**
  * `openwrt-econet-en751221-youhua_pt952g-squashfs-tclinux.trx`（原始未修正头版本）
  * `openwrt-econet-en751221-youhua_pt952g-initramfs-kernel.bin`（内存版，注意 12.6MB 超出 TcBoot 内存解压上限，仅作参考）
  * `openwrt-econet-en751221-youhua_pt952g.manifest`
* **云端编译配置仓库**：`e:\work\pt952g-openwrt\`（GitHub：`drq1/pt952g-openwrt`）
  * `.github/workflows/build.yml`：GitHub Actions 自动拉取 `openwrt/openwrt` 主线 + `jerrykuku/luci-theme-argon` 编译
  * `dts/en7526f_youhua_pt952g.dts`：PT952G 专属设备树
  * `device_snippet.mk` & `openwrt.config`：机型打包规则与内核/软件包配置
  * `files/etc/config/dhcp` & `files/etc/uci-defaults/99-pt952g-init`：开机网络、时区、中文、Argon 与 LED 初始化

---

## 4. 256MB SPI-NAND 分区布局（OpenWrt）

```text
0x00000000 - 0x00040000 (256 KB)   [只读] bootloader        (TcBoot)
0x00040000 - 0x00080000 (256 KB)   [只读] romfile           (原厂配置)
0x00080000 - 0x00480000 (4 MB)     tclinux_kernel           (OpenWrt 内核)
0x00480000 - 0x01480000 (16 MB)    tclinux_rootfs  (rootA)  ┐
0x01480000 - 0x01880000 (4 MB)     tclinux_alt_kernel       │ virtual_flash 拼接为
0x01880000 - 0x02880000 (16 MB)    tclinux_alt_rootfs(rootB)│ ubi (~209 MB, overlay 173.5M)
0x02880000 - 0x0d980000 (177 MB)   common_rootfs   (root2)  ┘
0x0de40000 - 0x0e000000 (1.75 MB)  [只读] reservearea       (校准/MAC/SN)
0x0e000000 - 0x10000000 (32 MB)    [底层] BMT/BBT 坏块池     (163 块)
```

---

## 5. 关键机制与踩坑备忘

### 5.1 以后如何升级固件（无需 TTL）
1. 修改 `e:\work\pt952g-openwrt\` 中的配置并 `git push` 到 GitHub（或用 `gh workflow run` 触发）。
2. 编译完成后下载产物中的 **`*-squashfs-sysupgrade.bin`**。
3. 打开 OpenWrt 网页后台：**系统 -> 备份/升级 -> 刷写新的固件**，上传 `sysupgrade.bin` 即可完成升级并保留配置。

### 5.2 救砖 / 刷回原厂系统（需 TTL）
* **进 `TcBoot` 注意事项**：
  * 通电 3 秒内按任意键中断，提示 `UserName:` / `Password:` 时输入 **`telecomadmin`** / **`nE7jA%5m`**。
  * **串口脚本必须只发 `\r`，不能发 `\r\n`**（否则残留的 `\n` 会被当成密码第一位导致登录失败）。
  * 进 `bldr>` 后可用 `ipaddr 192.168.222.250` 临时设定 TFTP 地址；所有十六进制地址参数**不要带 `0x` 前缀**（如 `jump 80020000`）。
* **`2RDH` 头部长度与 CRC32 修正（如果用 `TcBoot` TFTP 刷 `.trx`）**：
  * OpenWrt 默认 `tclinux-trx` 只在偏移 `0x08..0x0f` 写入了前 4MB 内核的长度和校验，导致 `TcBoot` TFTP 报 `Check data fail`。
  * 修正公式（大端序写入偏移 `8` 处）：
    ```python
    dlen = len(data)
    crc = (~zlib.crc32(data[0x100:dlen])) & 0xffffffff
    struct.pack_into('>II', data, 8, dlen, crc)
    ```
  * 若要恢复联通原厂系统：在 `bldr>` 通过 TFTP 将备份的 `mtd4_tclinux.bin` 重命名为 `tclinux.bin` 上传刷回即可。

### 5.3 原厂系统历史凭证（仅原厂固件有效，备查）
* 恢复出厂（未插光纤）联通超管：`cuadmin` / `cuadmin`
* 原厂 Telnet：`yhtcAdmin` / `Cuc@YHfw`（`http://192.168.1.1/cgi-bin/telnet.asp` 开启）
* 原厂串口登录：`admin` / `1234`；原厂 FTP (`bftpd`)：`admin` / `1234`

### 5.4 架构与软件选型约束
* **CPU 温度**：`EN7526FU` 无开源温度传感器驱动，建议在主控和 `MT7603E` 芯片上各贴一小块带导热背胶的铝散热片。
* **4 口交换机与 WAN 口**：`cjdelisle/econet_eth` 上游目前尚未实现 MT7530 DSA 分口驱动，当前 4 个黄口共用 `eth0` 作普通交换机；若需独立 WAN 口，可插 **USB 网卡**、使用 **VLAN 单臂路由**，或等待上游 DSA 补丁合入后重新编译 `sysupgrade.bin` 升级。
* **Docker / `dae`**：32 位大端 MIPS 不适合跑 Docker 与 `dae`（受限于 32 位 eBPF JIT/BTF 支持及 `TcBoot` 约 7.5MB 内核解压上限）。
* **推荐服务**：
  * **网络唤醒**：内置 `luci-app-wol` (`etherwake`)，开箱即用。
  * **内网穿透**：内置 `zerotier` + `WireGuard`（`kmod-tun` 已就绪）。
  * **透明代理**：推荐 `sing-box`（`linux-mips` softfloat 版）+ `nftables TProxy`（`kmod-nft-tproxy`、`kmod-nft-socket` 已内置）。
  * **广告过滤**：`AdGuardHome` 可运行但建议只留精简规则集、关闭冗余日志以控制内存占用。

---

## 6. 后续可继续的事项清单
- [ ] 配置 **ZeroTier** 虚拟局域网 / **WireGuard** 回家隧道
- [ ] 配置 **WOL 网络唤醒**（网页一键唤醒局域网电脑）
- [ ] 部署 **sing-box**（TProxy 透明代理）或轻量 **AdGuardHome**
- [ ] 面板 LED 精细调节（如关闭光信号红灯、把电源/网络灯绑定到流量活动）
- [ ] 跟进上游 `econet` 的 **MT7530 DSA 分口补丁**，合入后云端重编 `sysupgrade.bin` 网页升级
