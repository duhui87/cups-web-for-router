# GitHub Actions 自动编译

仓库自带 `.github/workflows/build.yml`，推到 GitHub 后不需要本地环境就能产出全部架构的 IPK。

## 1. 触发方式

| 触发 | 行为 |
| --- | --- |
| push 到 `main` | 构建 10 个架构 + LuCI IPK；**成功后自动更新预发布 `latest`** |
| push 到其他分支 / pull request | 只构建，IPK 保存为 Actions artifact |
| 推送 `v*` tag | 额外创建正式 GitHub Release，附所有 IPK 和 `SHA256SUMS.txt` |
| 手动 `workflow_dispatch` | 可只构建单个架构（只出 artifact）；`arch=all` 时也会更新 `latest` |

手动触发时有两个输入：

- `cups_web_ref`：cups-web 的 tag / 分支 / commit。留空则用工作流里的 `CUPS_WEB_REF` 默认值。
- `arch`：`all` 或某个具体架构。

## 2. 任务结构

```text
frontend ──> build (matrix: 10 个架构) ──┐
                                        ├──> release (main 更新 latest / tag 发正式版)
luci ───────────────────────────────────┘
```

- **frontend**：Node 22 跑一次 `npm ci` + `npm run build`，产物作为 artifact 分发给所有架构。
  二进制通过 `go:embed` 内嵌前端，所以只需要构建一次。
- **build**：每个架构一个矩阵任务，跑 `scripts/build-ipk.sh <arch>`。
- **luci**：`scripts/build-luci-ipk.sh`，纯 Lua，不依赖 Go/Node。
- **release**：下载全部 `ipk-*` artifact，生成 `SHA256SUMS.txt` 并发布：
  - push `main`：创建/更新预发布 `latest`（tag `latest` 指向最新 commit，IPK 覆盖上传，标题带版本和短 SHA）；
  - push `v*` tag：创建正式 Release，tag 为版本号，附自动生成的 release notes。

`fail-fast: false`，某个架构挂了不影响其他架构；但 release 需要全部架构成功才会执行。
`release` 使用 `GITHUB_TOKEN`（`contents: write`），不需要额外配置 secret。

## 3. 关键变量

都在 `build.yml` 顶部的 `env:` 里：

| 变量 | 值 | 说明 |
| --- | --- | --- |
| `GO_VERSION` | `1.26.1` | 必须精确。`scripts/lib.sh` 会拒绝 1.26.2+（上游 issue #49） |
| `NODE_VERSION` | `22` | Vite 7 需要 ≥ 20.19，`vue-i18n` 要求 ≥ 22 |
| `CUPS_WEB_REPO` | `hanxi/cups-web` | 换成自己的 fork 也可以 |
| `CUPS_WEB_REF` | 固定 commit | **必须与 `openwrt/cups-web/Makefile` 的 `PKG_SOURCE_VERSION` 一致** |
| `OPENWRT_SDK_URL` | 24.10.4 / ramips-mt7620 | 只给 `mipsel_24kc` 用 |

升级 cups-web 版本时，这三处要一起改：

1. `VERSION`
2. `openwrt/cups-web/Makefile` 的 `PKG_VERSION` 和 `PKG_SOURCE_VERSION`
3. `.github/workflows/build.yml` 的 `CUPS_WEB_REF`

## 4. mipsel_24kc 为什么特殊

MT7620 是 32 位小端 MIPS，纯 Go 的 SQLite 驱动没有移植，所以这个架构：

1. 下载 OpenWrt SDK（199 MB tar.zst，解压约 1 GB），缓存到 Actions cache，key 是 `openwrt-sdk-24.10.4-ramips-mt7620`；
2. 从 SDK 里找出 `mipsel-openwrt-linux-musl-gcc`，写进 `MIPSEL_CC`；
3. `scripts/build-ipk.sh mipsel_24kc` 内部会：复制源码到 `build/src-mipsel` → 打补丁换成 `mattn/go-sqlite3` → `CGO_ENABLED=1 GOARCH=mipsle GOMIPS=softfloat` 静态链接。

SDK 缓存命中时整步跳过下载；缓存没命中才从 `downloads.openwrt.org` 拉。

## 5. 冒烟测试

每个架构构建完都会跑 `scripts/smoke-test.sh`：

- 在随机 loopback 端口启动服务，用临时目录做数据目录；
- 检查 `/api/version`、`/` 返回 200 且是 HTML、`/assets/*.js` 返回 200、`admin/admin` 登录成功。

非 x86_64 的二进制通过 qemu-user 执行：

| 架构 | Ubuntu 24.04 runner | Ubuntu 26.04 runner |
| --- | --- | --- |
| `x86_64` | 直接运行 | 直接运行 |
| `i386_pentium4` | `qemu-i386-static` | `qemu-i386` |
| `aarch64_*` | `qemu-aarch64-static` | `qemu-aarch64` |
| `arm_*` | `qemu-arm-static` | `qemu-arm` |
| `mipsel_24kc` | `qemu-mipsel-static` | `qemu-mipsel` |

`ubuntu-latest` 迁移到 Ubuntu 26.04 后，`qemu-user-static` 变成虚拟包、二进制也去掉了 `-static` 后缀。
工作流会自动检测并兼容两种命名：安装步骤先试 `qemu-user-static`，失败则装 `qemu-user-binfmt`；
冒烟测试按 `qemu-<arch>-static` → `qemu-<arch>` 的顺序查找 runner。

也就是说 **CI 里真的把 MIPS 二进制跑起来验证过**，不只是编译通过。本地也可以手动跑：

```sh
./scripts/smoke-test.sh build/x86_64/cups-web
./scripts/smoke-test.sh build/mipsel_24kc/cups-web qemu-mipsel-static
```

## 6. 下载产物

- 自动发布（`main`）：**Releases → Latest build**（标签 `latest`，标记为 Pre-release），每次成功构建覆盖更新，含全部 IPK 和 `SHA256SUMS.txt`。
- 正式发布：推送 `v*` tag 后到 **Releases** 下载对应版本，含 `SHA256SUMS.txt`。
- 单次运行：Actions 页面 → 该次运行 → 底部 **Artifacts**，每个架构一个 `ipk-<arch>`。

```sh
sha256sum -c SHA256SUMS.txt
```

## 7. 增加一个新架构

1. `scripts/lib.sh` 的 `arch_goenv` 加映射；
2. `scripts/lib.sh` 的 `default_arches` 加一行（本地构建用）；
3. `build.yml` 的 `matrix.arch` 和 `workflow_dispatch.inputs.arch.options` 各加一项；
4. 冒烟测试的 `case` 里补 runner；纯 Go 架构一般补 qemu 名称即可。

## 8. 排错

**`Go >= 1.26 is required` 或拒绝 1.26.2+**
`setup-go` 没拿到 1.26.1。确认 `GO_VERSION` 没被改，或临时设 `ALLOW_UNSAFE_GO=1`（不推荐）。

**`npm ci` 失败**
`package-lock.json` 和 `package.json` 不同步。本地在 cups-web 里跑一次 `npm install` 更新锁文件。

**`mipsel musl toolchain not found in the OpenWrt SDK`**
SDK 缓存损坏或 URL 变了。删掉对应 cache（Settings → Actions → Caches），或改 `OPENWRT_SDK_URL`。

**`no qemu runner found for ...` / `qemu-*-static: not found`**
`qemu-user-static`/`qemu-user-binfmt` 没装上，看 "Install qemu-user" 那一步的 apt 输出；Ubuntu 26.04 上使用不带 `-static` 后缀的 `qemu-<arch>`。

**`server did not become ready`**
二进制启动了但 HTTP 没起来，通常是内嵌前端缺失（`frontend/dist` 没恢复成功）或数据目录不可写。看冒烟测试打印的服务日志。
