# cups-web-for-router

把 [cups-web](https://github.com/hanxi/cups-web) 移植到 OpenWrt 路由器上运行的项目。项目结构参考 [songloft-for-router](https://github.com/songloft-org/songloft-for-router)，CUPS 运行时复用同级的 `openwrt-musl-cups` 项目提供的 OpenWrt musl IPK。

> 目标：在路由器上常驻一个轻量的网页打印管理界面，浏览器上传文件后通过本机 CUPS 提交打印任务。cups-web 以 **静态 Go 二进制** 运行，不依赖 glibc、Node、Python 或 Docker。

> 存储提示：Go 二进制安装后约 50 MB，IPK 约 25 MB。16 MB/32 MB 闪存的路由器请使用 USB 存储 + extroot，或把 `cups-web` 装到外置存储后再把数据目录指向同一挂载点。

## 目录

- `openwrt/cups-web/`：OpenWrt 源码包（需要 OpenWrt 25.12+ / Go 1.26.1+ SDK）
- `openwrt/luci-app-cups-web/`：LuCI 配置与状态页面
- `scripts/`：前端构建、交叉编译、IPK 打包脚本
- `dist/`：构建产物（IPK）
- `docs/cn/openwrt.md`：安装、CUPS 配置、限制与排错
- `docs/cn/mt7620.md`：MT7620/MT7621（`mipsel_24kc`）专用部署指南
- `docs/cn/ci.md`：GitHub Actions 自动编译说明

## 快速开始（使用预编译 IPK）

1. 在路由器上确认架构：

   ```sh
   opkg print-architecture
   uname -m
   ```

2. 安装 CUPS。把 `dist/cups/<CUPS 目录>/`（或 `openwrt-musl-cups/<CUPS 目录>/`）下的 `.ipk` 上传到路由器 `/tmp`，CUPS 目录与架构的对应关系见文档。然后：

   ```sh
   cd /tmp
   # 基础库
   opkg install zlib_*.ipk libpng_*.ipk libjpeg_*.ipk libpthread_*.ipk \
                libstdcpp6_*.ipk libusb-1.0-0_*.ipk
   # CUPS 库
   opkg install libcups_*.ipk libcupsmime_*.ipk libcupscgi_*.ipk \
                libcupsppdc_*.ipk libcupsimage_*.ipk
   # CUPS 主程序与客户端
   opkg install cups_*.ipk cups-client_*.ipk cups-filters_*.ipk cups-bsd_*.ipk
   ```

   如果 opkg 提示依赖顺序问题，按提示调整顺序；更完整的说明见 [docs/cn/openwrt.md](docs/cn/openwrt.md)。

3. 安装 cups-web 与 LuCI 页面：

   ```sh
   # 按实际架构替换 aarch64_generic，例如 x86_64、arm_cortex-a7_neon-vfpv4
   opkg install /tmp/cups-web_*_aarch64_generic.ipk
   opkg install /tmp/luci-app-cups-web_*_all.ipk
   ```

4. 打开 LuCI → **服务 → CUPS Web**，填写数据目录（建议 USB/extroot，至少 256 MB），勾选“启用”，保存并应用。

5. 浏览器访问 `http://路由器IP:8080`，默认账号 `admin` / `admin`，登录后立即修改密码。

更完整的 CUPS 配置、USB 打印机、AirPrint 和排错步骤见 [docs/cn/openwrt.md](docs/cn/openwrt.md)。

## 自行编译

### 1. 准备工具

- Go **1.26.1**（不要用 1.26.2+：上游在部分嵌入式设备上解析 `uname -r` 会崩溃，见 cups-web issue #49）
- Node.js >= 20.19（仅构建前端时需要）或 Bun
- 已下载的 cups-web 源码，默认在 `../cups-web`

### 2. 构建前端与二进制

```sh
# 构建前端（如果 frontend/dist 不存在）
./scripts/build-frontend.sh

# 构建所有默认架构的二进制
./scripts/build-binary.sh

# 只构建 x86_64
./scripts/build-binary.sh x86_64
```

默认架构：`x86_64`、`aarch64_generic`、`aarch64_cortex-a53`、`aarch64_cortex-a72`、`arm_cortex-a7_neon-vfpv4`、`arm_cortex-a9_neon`、`arm_cortex-a15_neon-vfpv4`、`arm_xscale`、`i386_pentium4`。相同 Go 目标的架构会复用同一个二进制，不会重复编译。检测到 mipsel musl 工具链时，`build-all.sh` 会额外构建 `mipsel_24kc`。

> **MT7620 / MT7621（`mipsel_24kc`）**：纯 Go 的 SQLite 驱动没有 32 位 MIPS 移植，所以这个架构改用 **cgo + 真正的 SQLite C 库**静态链接。构建前需要 OpenWrt SDK 的 mipsel musl 工具链：
>
> ```sh
> export MIPSEL_CC=/path/to/sdk/staging_dir/toolchain-mipsel_24kc_gcc-*/bin/mipsel-openwrt-linux-musl-gcc
> ./scripts/build-ipk.sh mipsel_24kc
> ```
>
> 详细步骤和硬件注意事项见 [docs/cn/mt7620.md](docs/cn/mt7620.md)。

> 大端 MIPS（`mips_24kc`、`mips64_octeonplus`）仍不支持。这类路由器可以只跑 CUPS，把 cups-web 放在局域网内另一台 ARM/x86 设备上，通过 `cups_host` 连接路由器。

> 架构名不匹配时（例如固件是 `aarch64_cortex-a53`，而默认包是 `aarch64_generic`），可以运行 `./scripts/build-ipk.sh aarch64_cortex-a53` 重新打包（二进制相同），或临时 `opkg install --force-architecture`。

### 3. 打包 IPK

```sh
./scripts/build-ipk.sh
./scripts/build-luci-ipk.sh
```

或者一次完成：

```sh
./scripts/build-all.sh
```

产物在 `dist/`。修改前端或 cups-web 源码后，用 `FORCE=1 ./scripts/build-all.sh` 强制重新编译（默认会复用 `build/` 中已有的二进制）。

### 4. 使用 OpenWrt SDK 编译源码包

把 `openwrt/cups-web` 和 `openwrt/luci-app-cups-web` 复制到 OpenWrt 源码的 `package/` 目录，然后：

```sh
make menuconfig   # Network -> cups-web, LuCI -> Applications -> luci-app-cups-web
make package/cups-web/compile V=s
make package/luci-app-cups-web/compile V=s
```

源码包要求构建环境的 `golang/host` 为 Go 1.26.1 或更高。OpenWrt 25.12 自带 Go 1.26.11，可以编译；但请优先使用本项目的预编译 IPK（固定 Go 1.26.1），避免嵌入式设备内核版本解析问题。

### 5. 用 GitHub Actions 自动编译

仓库自带 `.github/workflows/build.yml`，推到 GitHub 后会自动构建全部架构的 IPK，无需本地环境：

| 触发方式 | 行为 |
| --- | --- |
| push 到 `main` | 构建 10 个架构 + LuCI IPK，**成功后自动更新预发布 `latest`**（Release 页可下载全部 IPK 和 `SHA256SUMS.txt`） |
| push 其他分支 / pull request | 只构建，IPK 作为 Actions artifact 保存 |
| 打 `v*` tag | 额外创建正式 GitHub Release，附上所有 IPK 和 `SHA256SUMS.txt` |
| 手动 `workflow_dispatch` | 可选只构建某一个架构，也可指定 cups-web 的 git ref；`arch=all` 时也会更新 `latest` |

工作流做的事：

1. 从 `hanxi/cups-web` 拉取固定 commit（`CUPS_WEB_REF`，与 `openwrt/cups-web/Makefile` 的 `PKG_SOURCE_VERSION` 保持一致）；
2. 用 Node 22 构建一次前端，作为 artifact 分发给所有架构（二进制通过 `go:embed` 内嵌前端）；
3. 每个架构一个矩阵任务：`scripts/build-ipk.sh <arch>`；
4. `mipsel_24kc` 额外下载 OpenWrt 24.10.4 SDK（缓存到 Actions cache），用 `mipsel-openwrt-linux-musl-gcc` 做 cgo 静态链接；
5. 每个二进制都跑 `scripts/smoke-test.sh` 冒烟测试：`/api/version`、首页、`admin/admin` 登录；mipsel 通过 qemu 执行，等于在 CI 里验证了 MIPS 二进制真的能跑；
6. 全部成功后自动发布：`main` 更新预发布 `latest`，`v*` tag 发正式 Release。

> Go 版本被固定为 **1.26.1**：`scripts/lib.sh` 会拒绝 1.26.2+，因为上游 issue #49 指出这些版本在部分嵌入式设备上解析 `uname -r` 会崩溃。

工作流的触发方式、矩阵结构、缓存与排错细节见 [docs/cn/ci.md](docs/cn/ci.md)。

## 功能与限制

在路由器上可以正常使用：

- 用户登录、用户管理、API Key、Passkey（需 HTTPS）
- PDF、图片（JPG/PNG/GIF/HEIC）、纯文本上传与打印
- 打印选项：份数、单双面、彩色/黑白、纸张、方向、缩放、页码范围、镜像、N-up
- 打印记录、重打、定时打印、Bing 每日图
- 打印机列表、IPP 状态、任务取消
- 上传 PPD 并通过 CUPS 添加打印机

路由器上默认不可用或需要额外软件：

| 功能 | 依赖 | 说明 |
| --- | --- | --- |
| Office 文档转 PDF | LibreOffice | 路由器上无法安装，接口会返回明确错误 |
| OFD 转 PDF | Java + ofd-converter.jar | 需要额外部署 Java 运行时和 jar |
| 扫描 | `scanimage`（SANE） | 可安装 OpenWrt SANE 包；`img2pdf` 缺失时 PDF 输出不可用 |
| PDF 预览/水印/自定义缩放 | Ghostscript (`gs`) | 缺少时预览和水印相关接口失败，普通 PDF 打印不受影响 |
| 驱动管理（apt/deb） | Debian 包管理 | 路由器不支持，请用 CUPS Web UI 或上传 PPD |
| 字体预检/字体管理 | `fc-list` / `fc-cache` | 缺少时跳过字体预检；可手动放置字体到数据目录 |

**打印 PDF 的关键限制**：cups-web 把图片和文本也渲染成 PDF 再提交给 CUPS。CUPS 需要相应的 filter 才能把 PDF 转成打印机语言。支持 PDF/IPP Everywhere/AirPrint 的网络打印机可以直接打印；老式 USB/PCL 打印机通常需要 `pdftops`、`pdftoraster` 或 Ghostscript，而 `openwrt-musl-cups` 的 `cups-filters` 只包含 `pstops` 和 raster filter，不包含 `pdftops`。如果任务一直停在 `processing`，请先确认打印机是否支持 PDF，或改用支持 IPP/AirPrint 的网络打印机。

## 为什么用预编译二进制

cups-web 的 `go.mod` 要求 Go 1.26，并使用了 Go 1.25+ 的 `http.NewCrossOriginProtection`。OpenWrt 24.10 的 Go 是 1.23，无法编译；OpenWrt 25.12 的 Go 1.26.11 可以编译，但上游明确建议固定 1.26.1，以避免部分嵌入式设备启动崩溃。因此本项目默认：

- 用 Go 1.26.1 交叉编译静态二进制（`CGO_ENABLED=0`）
- 把前端 `dist/` 预构建并嵌入二进制
- 用纯 tar 方式生成 opkg IPK，不依赖 OpenWrt SDK

这样同一个二进制可以在 musl 的 OpenWrt 上直接运行，也方便给老路由器打包。

## 相关项目

- cups-web：<https://github.com/hanxi/cups-web>
- songloft-for-router：<https://github.com/songloft-org/songloft-for-router>
- openwrt-musl-cups：本仓库同级的 `openwrt-musl-cups` 源码/预编译包

## License

MIT。cups-web 本身也是 MIT。
