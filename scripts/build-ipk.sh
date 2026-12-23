#!/usr/bin/env bash
# Build cups-web IPK packages from prebuilt Go binaries.
#
# Usage:
#   scripts/build-ipk.sh                    # all default architectures
#   scripts/build-ipk.sh x86_64             # one architecture
#   FORCE=1 scripts/build-ipk.sh aarch64_generic
#
# The resulting IPK is a plain opkg package: debian-binary + control.tar.gz +
# data.tar.gz inside a gzipped tar, matching the openwrt-musl-cups packages.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_src
check_go
build_frontend

if [ "$#" -gt 0 ]; then
	arches=("$@")
else
	mapfile -t arches < <(default_arches)
fi

mkdir -p "$DIST_DIR"

package_one() {
	local arch="$1"
	local bin="$BUILD_DIR/$arch/cups-web"
	[ -x "$bin" ] || build_binary_for_arch "$arch"

	local tmp
	tmp="$(mktemp -d)"

	mkdir -p "$tmp/data/usr/bin" "$tmp/data/etc/init.d" \
		"$tmp/data/etc/config" "$tmp/data/etc/uci-defaults" \
		"$tmp/data/usr/share/doc/cups-web"
	install -m 0755 "$bin" "$tmp/data/usr/bin/cups-web"
	install -m 0755 "$ROOT_DIR/openwrt/cups-web/files/cups-web.init" \
		"$tmp/data/etc/init.d/cups-web"
	install -m 0644 "$ROOT_DIR/openwrt/cups-web/files/cups-web.config" \
		"$tmp/data/etc/config/cups-web"
	install -m 0755 "$ROOT_DIR/openwrt/cups-web/files/90-cups-web" \
		"$tmp/data/etc/uci-defaults/90-cups-web"
	install -m 0644 "$ROOT_DIR/README.md" \
		"$tmp/data/usr/share/doc/cups-web/README.md" 2>/dev/null || true

	local installed_size
	installed_size="$(du -sk "$tmp/data" | awk '{print $1}')"

	mkdir -p "$tmp/control"
	cat >"$tmp/control/control" <<EOF
Package: cups-web
Version: $VERSION-$PKG_RELEASE
Depends: libc, ca-bundle
Source: cups-web-for-router
SourceName: cups-web
Section: net
Category: Network
Architecture: $arch
Installed-Size: $installed_size
Maintainer: cups-web-for-router contributors
License: MIT
Description: Web based CUPS print management
 CUPS Web is a browser based print management interface for CUPS. It
 supports multi-user login, document upload, print options, print history,
 scheduled photo printing and optional scanning. It talks to cupsd over IPP.
 .
 Install a CUPS package first. The openwrt-musl-cups project provides
 prebuilt CUPS 2.1.4 IPKs for several OpenWrt architectures.
EOF

	cat >"$tmp/control/conffiles" <<'EOF'
/etc/config/cups-web
EOF

	cat >"$tmp/control/postinst" <<'EOF'
#!/bin/sh
# Hand-built IPKs do not go through OpenWrt's default_postinst, so run the
# packaged uci-defaults script ourselves (and skip it for image builds).
[ -n "$IPKG_INSTROOT" ] || {
	[ -x /etc/init.d/cups-web ] && /etc/init.d/cups-web enable >/dev/null 2>&1
	if [ -x /etc/uci-defaults/90-cups-web ]; then
		/etc/uci-defaults/90-cups-web >/dev/null 2>&1
		rm -f /etc/uci-defaults/90-cups-web
	fi
	if [ "$(uci -q get cups-web.main.enabled 2>/dev/null)" = "1" ]; then
		/etc/init.d/cups-web restart >/dev/null 2>&1
	fi
	if [ ! -x /usr/sbin/cupsd ]; then
		echo "cups-web: CUPS is not installed yet. Install the CUPS IPKs first, then enable cups-web in LuCI or /etc/config/cups-web."
	fi
}
exit 0
EOF

	cat >"$tmp/control/prerm" <<'EOF'
#!/bin/sh
[ -x /etc/init.d/cups-web ] && /etc/init.d/cups-web stop >/dev/null 2>&1
exit 0
EOF
	chmod 0755 "$tmp/control/postinst" "$tmp/control/prerm"

	( cd "$tmp/data" && tar -czf "$tmp/data.tar.gz" . )
	( cd "$tmp/control" && tar -czf "$tmp/control.tar.gz" . )
	printf '2.0\n' >"$tmp/debian-binary"

	local out="$DIST_DIR/cups-web_${VERSION}-${PKG_RELEASE}_${arch}.ipk"
	( cd "$tmp" && tar -czf "$out" debian-binary control.tar.gz data.tar.gz )
	info "Wrote $out ($(du -h "$out" | cut -f1))"
	rm -rf "$tmp"
}

for arch in "${arches[@]}"; do
	package_one "$arch"
done

write_dist_readme
info "Done. Packages are in $DIST_DIR"
