#!/usr/bin/env bash
# Shared helpers for cups-web-for-router build scripts.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${CUPS_WEB_SRC:-$(cd "$ROOT_DIR/../cups-web" 2>/dev/null && pwd || true)}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"
VERSION="${VERSION:-$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")}"
PKG_RELEASE="${PKG_RELEASE:-1}"

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

require_src() {
	[ -n "$SRC_DIR" ] && [ -f "$SRC_DIR/go.mod" ] || \
		die "cups-web source not found. Set CUPS_WEB_SRC=/path/to/cups-web."
}

go_version() {
	go version 2>/dev/null | awk '{print $3}' | sed 's/^go//'
}

check_go() {
	command -v go >/dev/null 2>&1 || die "Go is required. Install Go 1.26.1 (not 1.26.2+) or set PATH."
	local v
	v="$(go_version)"
	[ -n "$v" ] || die "Unable to read Go version."
	local major minor patch
	IFS=. read -r major minor patch <<<"$v"
	[ "$major" -eq 1 ] && [ "$minor" -ge 26 ] || die "Go >= 1.26 is required (found $v)."
	if [ "$minor" -eq 26 ] && [ "${patch:-0}" -ge 2 ] && [ "${ALLOW_UNSAFE_GO:-0}" != 1 ]; then
		warn "Go $v is known to crash on some embedded devices when uname -r cannot be parsed (upstream issue #49)."
		warn "Use Go 1.26.1, or set ALLOW_UNSAFE_GO=1 to continue anyway."
		exit 1
	fi
	info "Using Go $v"
}

# Map OpenWrt package architecture to Go environment variables.
# Prints: GOARCH=... GOARM=... GOMIPS=...
arch_goenv() {
	case "$1" in
		x86_64)                         echo "GOARCH=amd64" ;;
		i386_pentium4)                   echo "GOARCH=386 GO386=sse2" ;;
		i386_pentium-mmx)                echo "GOARCH=386 GO386=softfloat" ;;
		aarch64_generic|aarch64_cortex-a53|aarch64_cortex-a72|aarch64_cortex-a76)
		                                echo "GOARCH=arm64" ;;
		arm_cortex-a7_neon-vfpv4|arm_cortex-a7|arm_cortex-a9|arm_cortex-a9_neon|arm_cortex-a15_neon-vfpv4)
		                                echo "GOARCH=arm GOARM=7" ;;
		arm_xscale|arm_arm926ej-s|arm_arm1176jzf-s_vfp)
		                                echo "GOARCH=arm GOARM=5" ;;
		mipsel_24kc|mipsel_4kec)        echo "GOARCH=mipsle GOMIPS=softfloat" ;;
		mips64el_octeonplus)            echo "GOARCH=mips64le GOMIPS64=softfloat" ;;
		riscv64_riscv64|riscv64)        echo "GOARCH=riscv64" ;;
		*) return 1 ;;
	esac
}

default_arches() {
	cat <<'EOF'
x86_64
aarch64_generic
aarch64_cortex-a53
aarch64_cortex-a72
arm_cortex-a7_neon-vfpv4
arm_cortex-a9_neon
arm_cortex-a15_neon-vfpv4
arm_xscale
i386_pentium4
EOF
	# MT7620/MT7621 needs cgo and a mipsel musl toolchain; only add it when one
	# is available so a plain build-all.sh still works without the SDK.
	if mipsel_cc >/dev/null 2>&1; then
		echo mipsel_24kc
	fi
}

frontend_dist() {
	[ -f "$SRC_DIR/frontend/dist/index.html" ]
}

build_frontend() {
	require_src
	if frontend_dist; then
		info "Frontend dist already present: $SRC_DIR/frontend/dist"
		return 0
	fi
	info "Building frontend"
	if command -v bun >/dev/null 2>&1; then
		(cd "$SRC_DIR/frontend" && bun install && bunx vite build)
	elif command -v npm >/dev/null 2>&1; then
		(cd "$SRC_DIR/frontend" && npm install --no-audit --no-fund && npm run build)
	else
		die "Frontend dist is missing and neither bun nor npm is available."
	fi
	frontend_dist || die "Frontend build did not create frontend/dist/index.html."
}

write_dist_readme() {
	local out="$DIST_DIR/README.txt"
	mkdir -p "$DIST_DIR"
	{
		echo "cups-web-for-router $VERSION-$PKG_RELEASE"
		echo "Built: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
		echo
		echo "Packages:"
		( cd "$DIST_DIR" && ls -1 *.ipk 2>/dev/null | while read -r f; do
			printf '  %-58s %s\n' "$f" "$(du -h "$f" | cut -f1)"
		done )
		echo
		echo "Optional CUPS runtime: dist/cups/<group>/*.ipk"
		echo "  (copied by scripts/fetch-cups-ipks.sh; see docs/cn/openwrt.md for the arch mapping)."
		echo
		echo "Install order (opkg, OpenWrt 24.10 and older):"
		echo "  1. Install CUPS and its libraries from dist/cups/<group>/."
		echo "  2. opkg install cups-web_<version>_<arch>.ipk"
		echo "  3. opkg install luci-app-cups-web_<version>_all.ipk   # optional LuCI page"
		echo "  4. uci set cups-web.main.enabled=1"
		echo "     uci commit cups-web"
		echo "     /etc/init.d/cups-web restart"
		echo
		echo "CUPS dependency warning (read before installing dist/cups/*):"
		echo "  The bundled CUPS IPKs date from 2019 and ship old copies of libpthread,"
		echo "  libstdcpp6, zlib, libpng and libusb-1.0-0. Do NOT install those copies:"
		echo "  take them from the firmware feed instead, otherwise you downgrade the"
		echo "  system libraries. Keep only the bundled libjpeg (it provides"
		echo "  libjpeg.so.9, while modern feeds ship libjpeg.so.62) and the libcups*/"
		echo "  cups* packages themselves. libgcc1 is missing from the set but every"
		echo "  CUPS binary needs libgcc_s.so.1, so install libgcc1 from the feed."
		echo "  Details: docs/cn/openwrt.md section 2.2 and docs/cn/mt7620.md section 4."
		echo
		echo "Default login: admin / admin (change immediately)."
		echo "OpenWrt 25.12+ uses apk; build from openwrt/ with the SDK instead."
		echo "MT7620 (mipsel_24kc) is built with cgo + mattn/go-sqlite3; big-endian MIPS is not supported."
	} >"$out"
	info "Wrote $out"
}

# Locate a little-endian MIPS musl cross compiler.
# Priority: MIPSEL_CC, an OpenWrt SDK toolchain, a musl.cc toolchain, PATH.
mipsel_cc() {
	if [ -n "${MIPSEL_CC:-}" ]; then
		if [ -x "$MIPSEL_CC" ]; then
			echo "$MIPSEL_CC"
			return 0
		fi
		if command -v "$MIPSEL_CC" >/dev/null 2>&1; then
			command -v "$MIPSEL_CC"
			return 0
		fi
		return 1
	fi

	local cand
	for cand in \
		"$ROOT_DIR"/toolchain/*/bin/mipsel*-gcc \
		/opt/openwrt-sdk-*/staging_dir/toolchain-*/bin/mipsel*-gcc \
		/tmp/openwrt-sdk-*/staging_dir/toolchain-*/bin/mipsel*-gcc \
		/tmp/sdk-*/openwrt-sdk-*/staging_dir/toolchain-*/bin/mipsel*-gcc; do
		[ -x "$cand" ] && { echo "$cand"; return 0; }
	done

	for cand in mipsel-openwrt-linux-musl-gcc mipsel-openwrt-linux-gcc \
		mipsel-linux-muslsf-gcc mipsel-linux-musl-gcc; do
		command -v "$cand" >/dev/null 2>&1 && { command -v "$cand"; return 0; }
	done
	return 1
}

# Copy cups-web to build/src-mipsel and switch it to the cgo SQLite driver.
# The original checkout is never modified.
prepare_mipsel_source() {
	local dst="$BUILD_DIR/src-mipsel"
	if [ -f "$dst/.mipsel-patched" ] && [ "${FORCE:-0}" != 1 ]; then
		info "mipsel source already prepared: $dst"
		return 0
	fi
	info "Preparing mipsel source copy in $dst"
	rm -rf "$dst"
	mkdir -p "$dst"
	tar -C "$SRC_DIR" \
		--exclude=.git --exclude=node_modules --exclude=frontend/node_modules \
		-cf - . | tar -C "$dst" -xf -
	python3 "$ROOT_DIR/scripts/patch-mipsel-sqlite.py" "$dst"
	: >"$dst/.mipsel-patched"
}

# MT7620 / mipsel_24kc needs cgo because modernc.org/libc has no 32-bit MIPS
# port. Build a static musl binary so it runs on OpenWrt without a libc package.
build_mipsel_binary() {
	local arch="$1" out cc cxx
	out="$BUILD_DIR/$arch/cups-web"
	if [ -x "$out" ] && [ "${FORCE:-0}" != 1 ]; then
		info "Binary already exists: $out"
		return 0
	fi

	cc="$(mipsel_cc)" || die "No mipsel musl cross compiler found.
Install an OpenWrt SDK for ramips/mt7620 and point MIPSEL_CC at
  <sdk>/staging_dir/toolchain-mipsel_24kc_gcc-*/bin/mipsel-openwrt-linux-musl-gcc
or use musl.cc's mipsel-linux-muslsf-cross toolchain."
	cxx="${cc%gcc}g++"
	[ -x "$cxx" ] || cxx="$cc"

	# OpenWrt's gcc wrapper wants STAGING_DIR; derive it from the toolchain path.
	local staging=""
	case "$cc" in
		*/staging_dir/toolchain-*/bin/*) staging="${cc%%/staging_dir/*}/staging_dir" ;;
	esac

	prepare_mipsel_source
	mkdir -p "$BUILD_DIR/$arch"
	info "Building $arch with cgo (GOARCH=mipsle GOMIPS=softfloat) using $cc"
	( cd "$BUILD_DIR/src-mipsel" && env \
		CGO_ENABLED=1 GOOS=linux GOARCH=mipsle GOMIPS=softfloat \
		CC="$cc" CXX="$cxx" \
		${staging:+STAGING_DIR="$staging"} \
		CGO_CFLAGS="-O2" CGO_LDFLAGS="-static" \
		GOPROXY="${GOPROXY:-https://goproxy.cn,direct}" \
		GOFLAGS="-mod=mod" \
		go build -tags "netgo osusergo" -trimpath -buildvcs=false \
			-ldflags="-s -w -linkmode external -X main.Version=v$VERSION-router -X main.BuildChannel=router -X main.BuildCommit=${BUILD_COMMIT:-router}" \
			-o "$out" ./cmd/server )
	[ -s "$out" ] || die "Build produced an empty binary for $arch"
	if readelf -l "$out" 2>/dev/null | grep -qi INTERP; then
		warn "$out is dynamically linked; expected a static musl binary."
	fi
	info "Built $(du -h "$out" | cut -f1) $out"
}

build_binary_for_arch() {
	local arch="$1" goenv out
	case "$arch" in
		mipsel_24kc|mipsel_4kec)
			# MT7620 and other 24KEc routers: modernc.org/libc has no
			# 32-bit MIPS port, so this arch is built with cgo and the
			# real SQLite C library. See build_mipsel_binary.
			build_mipsel_binary "$arch"
			return $?
			;;
		mips_24kc|mips_4kec|mips64_octeonplus)
			die "$arch is not supported: cups-web stores data with pure-Go SQLite (modernc.org/libc), which has no big-endian MIPS port. Use a little-endian MT7620/MT7621 router, an ARM/AArch64/x86 router, or run cups-web on another machine and point it at this router's CUPS."
			;;
	esac
	goenv="$(arch_goenv "$arch")" || die "Unsupported architecture: $arch"
	out="$BUILD_DIR/$arch/cups-web"
	if [ -x "$out" ] && [ "${FORCE:-0}" != 1 ]; then
		info "Binary already exists: $out"
		return 0
	fi

	# Several OpenWrt package architectures share one Go target (for example
	# aarch64_generic, aarch64_cortex-a53 and aarch64_cortex-a72 are all
	# GOARCH=arm64). Reuse an existing binary instead of linking it again.
	if [ "${FORCE:-0}" != 1 ]; then
		local candidate cand_arch cand_goenv
		for candidate in "$BUILD_DIR"/*/cups-web; do
			[ -x "$candidate" ] || continue
			cand_arch="$(basename "$(dirname "$candidate")")"
			[ "$cand_arch" = "$arch" ] && continue
			cand_goenv="$(arch_goenv "$cand_arch" 2>/dev/null)" || continue
			if [ "$cand_goenv" = "$goenv" ]; then
				mkdir -p "$BUILD_DIR/$arch"
				cp "$candidate" "$out"
				info "Reused $cand_arch binary for $arch ($goenv)"
				return 0
			fi
		done
	fi

	mkdir -p "$BUILD_DIR/$arch"
	info "Building $arch ($goenv)"
	# shellcheck disable=SC2086
	(cd "$SRC_DIR" && env CGO_ENABLED=0 GOOS=linux $goenv \
		go build -trimpath -buildvcs=false \
		-ldflags="-s -w -X main.Version=v$VERSION-router -X main.BuildChannel=router -X main.BuildCommit=${BUILD_COMMIT:-router}" \
		-o "$out" ./cmd/server)
	[ -s "$out" ] || die "Build produced an empty binary for $arch"
	info "Built $(du -h "$out" | cut -f1) $out"
}
