# CUPS Web - OpenWrt 安装与使用

本文档面向把 cups-web 部署到 OpenWrt 路由器的用户。cups-web 是网页管理界面，真正的打印服务仍由 CUPS 提供；本项目不修改 CUPS，只负责启动 cups-web 并连接本机 `cupsd`。

> **两个组件别混淆**
>
> | 组件 | 作用 | 端口 | 界面 |
> | --- | --- | --- | --- |
> | **CUPS**（`cupsd`） | 打印队列、驱动、IPP 服务 | `631` | 自带管理页（默认关闭，可不用） |
> | **cups-web** | 用户实际使用的网页界面 | `8080` | 本项目提供的 Vue 页面 |
>
> 用户日常访问的是 **`http://路由器IP:8080`（cups-web）**。`631` 只是 cups-web 内部通过 IPP 调用的后端，不需要对外开放给普通用户。

> ⚠️ **先看限制**：路由器不是完整的 Debian 容器。Office 转换、OFD、扫描、PDF 预览/水印、驱动 apt 安装等功能依赖较大的外部工具，默认不可用。核心的 PDF/图片/文本上传打印、用户管理、打印记录和定时打印可以工作。详见文末“功能限制”。

## 1. 兼容性

| 项目 | 要求 |
| --- | --- |
| 固件 | OpenWrt / ImmortalWrt，musl libc |
| 架构 | `x86_64`、`aarch64_generic`、`aarch64_cortex-a53`、`aarch64_cortex-a72`、`arm_cortex-a7_neon-vfpv4`、`arm_cortex-a9_neon`、`arm_cortex-a15_neon-vfpv4`、`arm_xscale`、`i386_pentium4`、`mipsel_24kc`（MT7620/MT7621）；大端 MIPS 不支持（见下文） |
| 存储 | 建议 ≥ 256 MB 可用空间；数据库、上传文件、扫描件和字体都在数据目录中 |
| 内存 | 建议 ≥ 128 MB；cups-web 常驻内存约 20–40 MB，处理大 PDF 时更高 |
| CUPS | `openwrt-musl-cups` 的 CUPS 2.1.4 IPK，或其他可用的 OpenWrt CUPS 包 |
| Go | 仅源码编译需要：Go 1.26.1（不要用 1.26.2+） |

`openwrt-musl-cups` 的 IPK 最初面向 OpenWrt 18.06/19.07。较新的固件通常仍可运行这些 musl 二进制，但如果 `cupsd` 启动时报符号/ABI 错误，说明固件的 musl 或内核不兼容，需要自行用当前 SDK 重新编译 CUPS。

**关于 32 位 MIPS**：cups-web 默认使用纯 Go 的 SQLite 驱动，底层 `modernc.org/libc` 没有 `linux/mips`、`linux/mipsle` 移植，所以默认构建无法覆盖 32 位 MIPS。

- **小端 MIPS（`mipsel_24kc`，MT7620/MT7628/MT7621）已支持**：本项目为这个架构单独提供 cgo 版本，用 `github.com/mattn/go-sqlite3` 链接真正的 SQLite C 库，并静态链接 musl。直接使用 `dist/cups-web_*_mipsel_24kc.ipk` 即可。MT7620 的部署细节见 [mt7620.md](mt7620.md)。
- **大端 MIPS（`mips_24kc`、`mips64_octeonplus`）仍不支持**：这类路由器可以只跑 CUPS，把 cups-web 放在局域网内另一台 ARM/AArch64/x86 设备上，并把 `cups_host` 指向路由器的 `IP:631`。

**关于架构名称**：IPK 的 `Architecture` 必须出现在 `opkg print-architecture` 的输出中。`dist/` 默认提供 `aarch64_generic`，但有些固件使用 `aarch64_cortex-a53`、`aarch64_cortex-a72` 等名称。此时可以：

```sh
# 用相同的 arm64 二进制重新打一个匹配架构名的 IPK
./scripts/build-ipk.sh aarch64_cortex-a53
```

或者临时强制安装（二进制相同，但 opkg 不再做架构校验）：

```sh
opkg install --force-architecture /tmp/cups-web_*.ipk
```

## 2. 安装 CUPS

### 2.1 确认架构

```sh
opkg print-architecture
uname -m
```

根据输出选择 `openwrt-musl-cups` 下的目录：

| `uname -m` / 架构 | 目录 |
| --- | --- |
| `x86_64` | `x86_64/` |
| `aarch64` | `aarch64/` |
| `armv7l`（ipq40xx、sunxi、brcm2708） | `ipq40xx/`、`sunxi/` 或 `brcm2708/` |
| `armv5tel`（kirkwood） | `kirkwood/` |
| `mips` | `mips/` |
| `mipsel` | `mipsel/` |
| `i386` / `i686` | `x86_32/` |

### 2.2 上传并安装

把对应目录下的 `.ipk` 全部上传到路由器 `/tmp/cups/`。本项目 `dist/cups/<架构>/` 已经复制了一份，也可以直接用 `openwrt-musl-cups/<架构>/`。

> ⚠️ **不要整套照单全收**。这套包编译于 2019 年（面向 OpenWrt 18.06/19.07），里面夹带了当年的 `libpthread`、`libstdcpp6`、`zlib`、`libpng`、`libusb-1.0-0`。在现代固件上装它们会把系统库**降级**，甚至和固件里已有的包冲突。基础库优先用固件源，只有固件源确实缺的才用自带的。

```sh
opkg update

# 1. 基础库全部走固件源（libgcc1 必须显式装：所有 CUPS 二进制都 NEEDED libgcc_s.so.1）
opkg install libgcc1 zlib libpng libjpeg-turbo libusb-1.0-0 libstdcpp6 libpthread librt

# 2. 自带的 libjpeg 提供 libjpeg.so.9，固件源的 libjpeg-turbo 只提供 libjpeg.so.62，
#    且它 Provides: libjpeg 会让 opkg 误判依赖已满足，所以这一步要手动装。
cd /tmp/cups
opkg install libjpeg_9c-*.ipk

# 3. CUPS 库
opkg install libcups_*.ipk libcupsmime_*.ipk libcupscgi_*.ipk \
             libcupsppdc_*.ipk libcupsimage_*.ipk

# 4. CUPS 主程序与客户端
opkg install cups_*.ipk cups-client_*.ipk cups-filters_*.ipk cups-bsd_*.ipk

# 5. 可选：中文界面、BJNP 后端、PPD 工具
opkg install cups-locale-zh_*.ipk cups-bjnp_*.ipk cups-ppdc_*.ipk
```

各包为什么这样处理：

| 包 | 处理 | 原因 |
| --- | --- | --- |
| `libgcc1` | 固件源 | 自带套装里**没有**这个包，但所有 CUPS 二进制都依赖 `libgcc_s.so.1` |
| `libjpeg_9c` | 用自带的 | CUPS 链的是 `libjpeg.so.9`，现代固件的 `libjpeg-turbo` 是 `libjpeg.so.62` |
| `libstdcpp6` | 固件源 | `libcupsppdc.so.1` 需要 `libstdc++.so.6`；自带的 7.4.0 会降级固件版本 |
| `libpthread` | 固件源 | 自带的 `1.1.24-2` 是空包（musl 1.2 已把 pthread 并入 libc），还依赖 `libgcc1` |
| `zlib` / `libpng` / `libusb-1.0-0` / `librt` | 固件源 | soname 一致，新版更安全 |
| `libcups*` / `cups*` | 用自带的 | 这些才是 CUPS 本体 |

安装完成后检查动态库是否全部可解析（无输出即正常）：

```sh
ldd /usr/sbin/cupsd | grep -i 'not found'
which cupsd lpadmin lpinfo lpstat
cupsd -h 2>&1 | head
```

> MT7620/MT7621（`mipsel_24kc`）的具体差异见 [mt7620.md](mt7620.md#4-安装-cups)。

### 2.3 配置 cupsd

编辑 `/etc/cups/cupsd.conf`，至少确认以下内容：

```apache
# 监听所有网卡（Port 631 与 Listen 0.0.0.0:631 二选一即可）
Port 631
Listen /var/run/cups/cups.sock

# CUPS 自带的管理页面（可选，与 cups-web 无关）
# 打开后 http://路由器IP:631 可以进 CUPS 自己的管理页；
# 日常使用请用 cups-web 的 8080 端口，见第 5 节。不需要就删掉这行。
WebInterface no

# 允许局域网访问
<Location />
  Order Allow,Deny
  Allow From 127.0.0.1
  Allow From 192.168.0.0/16
  Allow From 10.0.0.0/8
  Allow From 172.16.0.0/12
</Location>

<Location /admin>
  Order Allow,Deny
  Allow From 127.0.0.1
  Allow From 192.168.0.0/16
  Allow From 10.0.0.0/8
  Allow From 172.16.0.0/12
</Location>

# 远程客户端不使用加密时，避免 426 Upgrade Required
DefaultEncryption Never

# iPhone/AirPrint 纸张列表需要 PPD 尺寸名
ReadyPaperSizes A4,A3,A5,A6,EnvDL
```

如果只需要 cups-web 通过本机 IPP 访问，可以保留 `Listen localhost:631`，cups-web 默认连接 `127.0.0.1:631`。但要让局域网其他设备直接使用 CUPS/AirPrint，需要监听 LAN。

启动并设置开机自启：

```sh
/etc/init.d/cupsd enable
/etc/init.d/cupsd start
```

检查 631 端口：

```sh
netstat -lntp | grep 631
wget -qO- http://127.0.0.1:631/ | head
```

### 2.4 USB 打印机

1. 安装 USB 打印支持（不同固件包名可能不同）：

   ```sh
   opkg update
   opkg install kmod-usb-printer usbutils
   ```

2. 如果同时加载了 `usblp`，CUPS 的 `usb` 后端可能无法直接访问设备。旧版 CUPS 建议卸载 `usblp`：

   ```sh
   lsmod | grep usblp
   rmmod usblp 2>/dev/null
   ```

   某些固件会自动加载 `usblp`，需要在 `/etc/modules.d/` 或启动脚本中禁用它。

3. 确认设备：

   ```sh
   lsusb
   lpinfo -v
   ```

   `lpinfo -v` 应出现 `usb://...` 或 `direct usb://...`。

4. 给 USB 后端执行权限：

   ```sh
   chmod 700 /usr/lib/cups/backend/usb
   ```

### 2.5 添加打印机

推荐先用 CUPS 自带 Web 管理页面：

```text
http://路由器IP:631/admin
```

登录用户名 `root`，密码是路由器的 root 密码（或 CUPS 配置的系统账号）。添加打印机时：

- 网络打印机：选择 `ipp://`、`ipps://`、`socket://`、`lpd://` 或 `dnssd://`。
- USB 打印机：选择 `usb://厂商/型号`。
- 驱动：优先选择 `IPP Everywhere` / `driverless`，其次选择对应 PPD。
- 勾选 **Share This Printer** 以便局域网共享。

也可以在 cups-web 的“驱动”页面上传 PPD。上传 PPD 后会调用 `lpadmin` 添加队列；这要求 `lpadmin` 存在且 cups-web 以 root 运行（本项目的 procd 服务默认以 root 运行）。

## 3. 安装 cups-web

### 3.1 安装 IPK

把以下文件上传到 `/tmp`：

- `cups-web_<版本>-<修订>_<架构>.ipk`
- `luci-app-cups-web_<版本>-<修订>_all.ipk`

```sh
opkg install /tmp/cups-web_*.ipk
opkg install /tmp/luci-app-cups-web_*.ipk
```

如果只想用命令行，可以不安装 LuCI 页面；`cups-web` 包本身已经包含 `/etc/init.d/cups-web` 和 `/etc/config/cups-web`。

> **opkg 与 apk**：本项目 `dist/` 中的预编译包是 opkg 格式，适用于 OpenWrt 24.10 及更早版本。OpenWrt 25.12+ 已切换到 apk，不能直接 `apk add` 这些 `.ipk`。25.12 用户请用 OpenWrt SDK 从 `openwrt/` 源码包编译，或手动解包 IPK：`tar -xzf cups-web_*.ipk`，再把 `data.tar.gz` 解到 `/`，最后手动创建 `/etc/config/cups-web` 并启用 init 脚本。

### 3.2 配置数据目录

cups-web 把数据库、上传文件、扫描件和字体放在一个数据目录下。默认是 `/etc/cups-web`，但路由器 flash 通常很小，**强烈建议改到 USB/extroot**：

```sh
uci set cups-web.main.data_dir='/mnt/sda1/cups-web'
uci set cups-web.main.enabled='1'
uci commit cups-web
/etc/init.d/cups-web restart
```

或使用 LuCI：**服务 → CUPS Web → 基本设置 → 数据目录**。

目录会自动创建：

```text
<data_dir>/
├── cups-web.db       # SQLite 数据库
├── uploads/          # 上传的原始文件和转换后的 PDF
├── scans/            # 扫描件
└── fonts/            # 自定义字体
```

确保数据目录所在分区在启动时已挂载。若使用 USB，建议配置 `block mount` 或 `fstab`，并让 cups-web 在挂载完成后启动。

### 3.3 启动与开机自启

```sh
/etc/init.d/cups-web enable
/etc/init.d/cups-web start
/etc/init.d/cups-web status
```

查看日志：

```sh
logread -e cups-web
```

浏览器打开：

```text
http://路由器IP:8080
```

默认管理员：`admin` / `admin`。**登录后立即修改密码**。

### 3.4 UCI 配置项

配置文件：`/etc/config/cups-web`

| 选项 | 默认值 | 说明 |
| --- | --- | --- |
| `enabled` | `0` | 是否启用服务 |
| `listen_addr` | `0.0.0.0:8080` | Web UI 监听地址 |
| `data_dir` | `/etc/cups-web` | 数据目录，必须是绝对路径 |
| `cups_host` | `127.0.0.1:631` | CUPS IPP 地址 |
| `cups_socket` | 空 | CUPS Unix Socket，非空时优先于 `cups_host` |
| `scan_cache_ttl` | `0` | 扫描仪发现缓存；0 关闭启动预热 |
| `timezone` | 空 | 留空读取 `/etc/TZ` |
| `cookie_secure` | `0` | HTTPS 反向代理时设为 1 |
| `trusted_origins` | 空 | 反向代理额外信任的来源，逗号分隔 |
| `ofd_converter_jar` | 空 | OFD 转换器 jar 路径 |

修改后：

```sh
/etc/init.d/cups-web reload
```

### 3.5 反向代理

如果通过 Nginx/Caddy 在子路径或 HTTPS 下访问，需要：

```sh
uci set cups-web.main.cookie_secure='1'
uci set cups-web.main.trusted_origins='https://print.example.com'
uci commit cups-web
/etc/init.d/cups-web restart
```

Passkey 需要 HTTPS 和正确的域名，配置 `PASSKEY_ENABLED` 等环境变量不在 UCI 中暴露；如需使用，请在 `/etc/init.d/cups-web` 中追加 `procd_append_param env`。

## 4. LuCI 页面

安装 `luci-app-cups-web` 后，在 **服务 → CUPS Web** 中：

- **状态与操作**：查看运行状态、PID、启动/停止/重启、打开 Web UI。
- **基本设置**：监听地址、数据目录、CUPS 地址/Socket。
- **高级设置**：扫描缓存、时区、安全 Cookie、受信任来源、OFD jar。
- **日志**：查看 `logread -e cups-web` 最近 128 KiB。

保存并应用后，`ucitrack` 会自动重启服务。

## 5. 源码编译

### 5.1 使用本项目脚本（推荐）

需要 Go 1.26.1 和 Node.js >= 20.19（或 Bun）。cups-web 源码默认在 `../cups-web`，也可以用 `CUPS_WEB_SRC` 指定。

```sh
export CUPS_WEB_SRC=/path/to/cups-web
export PATH=/path/to/go1.26.1/bin:$PATH

./scripts/build-all.sh
```

只构建某个架构：

```sh
./scripts/build-all.sh x86_64
```

### 5.2 使用 OpenWrt SDK

把 `openwrt/cups-web` 和 `openwrt/luci-app-cups-web` 复制到 OpenWrt 源码的 `package/` 目录：

```sh
cp -r openwrt/cups-web /path/to/openwrt/package/
cp -r openwrt/luci-app-cups-web /path/to/openwrt/package/

cd /path/to/openwrt
make menuconfig
make package/cups-web/compile V=s
make package/luci-app-cups-web/compile V=s
```

源码包内已经带了预构建的 `frontend-dist.tar.gz`，构建时不需要 Node。Go 版本必须 ≥ 1.26.1；OpenWrt 24.10 的 Go 1.23 无法编译。

> **注意**：OpenWrt 25.12 构建环境自带 Go 1.26.11，虽然能编译，但上游 issue #49 指出 Go 1.26.2+ 在部分嵌入式设备上解析 `uname -r` 时可能崩溃。遇到 cups-web 启动即退出时，优先改用本项目用 Go 1.26.1 构建的预编译 IPK，或在构建环境中替换为 Go 1.26.1。

### 5.3 为 MT7620（mipsel_24kc）构建

MT7620 不能走默认的纯 Go 构建，需要 OpenWrt SDK 的 mipsel musl 工具链（或者 musl.cc 的 `mipsel-linux-muslsf-cross`）：

```sh
export CUPS_WEB_SRC=/path/to/cups-web
export PATH=/path/to/go1.26.1/bin:$PATH
export MIPSEL_CC=/path/to/sdk/staging_dir/toolchain-mipsel_24kc_gcc-13.3.0_musl/bin/mipsel-openwrt-linux-musl-gcc

./scripts/build-ipk.sh mipsel_24kc
```

脚本会：

1. 把源码复制到 `build/src-mipsel`（不修改原源码）；
2. 把 `modernc.org/sqlite` 换成 `github.com/mattn/go-sqlite3`；
3. 用 `CGO_ENABLED=1 GOARCH=mipsle GOMIPS=softfloat` 静态链接 musl。

产物是 `dist/cups-web_<版本>-<修订>_mipsel_24kc.ipk`。工具链必须是 **softfloat**（24KEc 没有 FPU）。

> OpenWrt SDK 里的 `openwrt/cups-web` 源码包走的是纯 Go 构建，不能直接产出 mipsel 包。MT7620 请使用上面的脚本，或直接使用预编译 IPK。

### 5.4 用 GitHub Actions 自动编译

不想本地装工具链，可以把仓库推到 GitHub，用自带的 `.github/workflows/build.yml`：

- push / PR 自动构建全部 10 个架构的 IPK，作为 Actions artifact；
- 打 `v*` tag 自动发 Release，附 `SHA256SUMS.txt`；
- 手动触发可只构建一个架构，也可指定 cups-web 的 git ref；
- `mipsel_24kc` 会自动下载 OpenWrt SDK 并缓存，构建完用 qemu 跑冒烟测试。

细节见 [ci.md](ci.md)。

## 6. 升级与卸载

升级：

```sh
opkg install /tmp/cups-web_新版本_*.ipk
```

`/etc/config/cups-web` 是 conffile，升级不会覆盖你的配置。数据目录不会自动迁移或删除。

卸载：

```sh
opkg remove luci-app-cups-web
opkg remove cups-web
```

卸载不会删除数据目录；如需彻底清理：

```sh
rm -rf /mnt/sda1/cups-web
```

## 7. 功能限制

### 7.1 Office / OFD

- Office（doc/docx/xls/xlsx/ppt/pptx）依赖 LibreOffice，路由器无法安装，上传后会返回“未安装 LibreOffice”一类错误。
- OFD 依赖 Java 和 `ofd-converter.jar`。除非你在路由器上部署了 Java 运行时并把 jar 路径写入 `ofd_converter_jar`，否则不要使用 OFD。

### 7.2 扫描

需要 `scanimage`（SANE）。OpenWrt 有 `sane-backends-all` 和各类 `sane-*` 后端包，可以按扫描仪型号安装。安装后：

```sh
scanimage -L
```

再把 `scan_cache_ttl` 设为 `60s` 或 `24h`。扫描 PDF 输出还依赖 `img2pdf`；缺少时请选择 PNG/JPEG。

### 7.3 PDF 预览、水印、自定义缩放

这些功能调用 Ghostscript（`gs`）。OpenWrt 官方包索引通常没有 Ghostscript。缺少 `gs` 时：

- 普通 PDF 打印仍然可用（直接把原始 PDF 交给 CUPS）。
- 预览页、水印、百分比缩放、部分手动双面处理会失败或降级。
- 扫描 PDF 合成也会失败。

如果打印机支持 PDF/AirPrint，可以忽略这些限制。

### 7.4 驱动管理

cups-web 的“驱动”页面原本面向 Debian，使用 `apt`、`dpkg`、`/opt/cups-drivers` 脚本。路由器上没有这些工具：

- **上传 PPD** 仍然可用（走 `lpadmin`）。
- 厂商 `.deb`、apt 驱动安装、HPLIP 插件安装不可用。
- 建议直接用 CUPS Web UI 添加打印机，或上传 PPD。

### 7.5 字体

字体预检依赖 `fc-list`，字体刷新依赖 `fc-cache`。缺少时：

- 字体管理页面可能显示空列表或报错。
- 文档缺字预检会被跳过，打印仍会继续。
- 可以把字体文件放到 `<data_dir>/fonts`，并在系统安装 `fontconfig` 后手动运行 `fc-cache -f`。

## 8. 排错

### cups-web 启动失败

```sh
/etc/init.d/cups-web status
logread -e cups-web
/usr/bin/cups-web --help
```

常见原因：

- `data_dir` 不是绝对路径或不可写。
- 数据目录所在 USB 未挂载。
- 8080 端口被其他程序占用：`netstat -lntp | grep 8080`。
- 二进制与固件架构不匹配：`opkg print-architecture` 与 IPK 文件名对比。
- 路由器是大端 MIPS（`mips_24kc`/`mips64_octeonplus`）：本项目不提供该架构的 cups-web 包。请把 cups-web 部署到局域网内其他 ARM/x86 设备，并把 `cups_host` 指向路由器。
- MT7620/MT7621（`mipsel_24kc`）报 `exec format error`：确认装的是 `mipsel_24kc` 包，而不是 `mips_24kc`（大端）或 ARM 包。

### 页面能打开但打印机列表为空

```sh
wget -qO- http://127.0.0.1:631/printers/
lpstat -v
```

- CUPS 未启动：`/etc/init.d/cupsd start`。
- `cups_host` 配置错误。
- cupsd 只监听 localhost，但 cups-web 配置了别的地址。
- CUPS 的 `<Location />` 没有允许 127.0.0.1。

### 打印任务一直 processing / stopped

- 查看 CUPS 日志：`logread | grep cupsd` 或 `/var/log/cups/error_log`（取决于配置）。
- PDF 任务需要 filter。确认打印机支持 PDF/AirPrint，或安装对应的 `pdftops`/`pdftoraster`/Ghostscript。
- PPD 不匹配：在 CUPS Web UI 删除队列，重新选择正确驱动。
- USB 后端权限：`chmod 700 /usr/lib/cups/backend/usb`。
- `usblp` 占用设备：`rmmod usblp`。

### `cupsd` 无法启动 / 符号错误

`openwrt-musl-cups` 的二进制较老，可能与新固件的 musl/内核不兼容。检查：

```sh
cupsd -h
ldd /usr/sbin/cupsd
```

如果报 `not found` 或符号错误，需要用当前 OpenWrt SDK 重新编译 CUPS，或换用与固件版本匹配的 CUPS 包。

### 忘记管理员密码

cups-web 没有内置的密码重置命令。可以：

1. 停止服务。
2. 备份并删除数据目录中的 `cups-web.db`（会丢失用户、打印记录和设置）。
3. 启动服务，重新创建默认 `admin/admin`。

或者用 SQLite 工具直接修改 `users` 表中的密码哈希（需要生成 bcrypt 哈希）。

### 时区/定时任务时间不对

```sh
cat /etc/TZ
date
```

在 LuCI 中设置时区，或在 `/etc/config/cups-web` 中填写 `timezone`。使用 IANA 名称（如 `Asia/Shanghai`）需要安装 `zoneinfo` 包；否则使用 `/etc/TZ` 中的 POSIX 格式（如 `CST-8`）。

## 9. 安全建议

- 立即修改默认 `admin/admin` 密码。
- 不要把 8080 和 631 暴露到 WAN；只在 LAN 或 VPN 内访问。
- CUPS 管理页面使用 root 账号，建议限制 `<Location /admin>` 的来源网段。
- 使用 HTTPS 反向代理时设置 `cookie_secure=1`，并配置 `trusted_origins`。
- 定期清理上传文件；可在 cups-web 管理后台设置打印记录保留天数。
- 数据目录包含数据库和上传文件，备份时注意隐私。
