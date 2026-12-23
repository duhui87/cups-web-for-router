#!/usr/bin/env bash
# Build the architecture independent LuCI app IPK.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

LUCI_VERSION="${LUCI_VERSION:-1.0.0}"
LUCI_RELEASE="${LUCI_RELEASE:-1}"
APP_DIR="$ROOT_DIR/openwrt/luci-app-cups-web"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"

[ -f "$APP_DIR/luasrc/controller/cups-web.lua" ] || die "LuCI app source not found: $APP_DIR"

tmp="$(mktemp -d)"
mkdir -p "$tmp/data" "$tmp/control"

copy_file() {
	local src="$1" dst="$2" mode="${3:-0644}"
	mkdir -p "$tmp/data/$(dirname "$dst")"
	install -m "$mode" "$src" "$tmp/data/$dst"
}

copy_file "$APP_DIR/luasrc/controller/cups-web.lua" usr/lib/lua/luci/controller/cups-web.lua
copy_file "$APP_DIR/luasrc/model/cbi/cups-web.lua" usr/lib/lua/luci/model/cbi/cups-web.lua
copy_file "$APP_DIR/luasrc/view/cups-web/status.htm" usr/lib/lua/luci/view/cups-web/status.htm
copy_file "$APP_DIR/luasrc/view/cups-web/log.htm" usr/lib/lua/luci/view/cups-web/log.htm
copy_file "$APP_DIR/htdocs/luci-static/resources/view/cups-web.css" www/luci-static/resources/view/cups-web.css
copy_file "$APP_DIR/root/usr/share/rpcd/acl.d/luci-app-cups-web.json" usr/share/rpcd/acl.d/luci-app-cups-web.json
copy_file "$APP_DIR/root/usr/share/ucitrack/luci-app-cups-web.json" usr/share/ucitrack/luci-app-cups-web.json
copy_file "$APP_DIR/root/etc/uci-defaults/90-cups-web-luci" etc/uci-defaults/90-cups-web-luci 0755
for lang in zh-cn zh_Hans; do
	lmo="$APP_DIR/prebuilt/lmo/cups-web.$lang.lmo"
	if [ -f "$lmo" ]; then
		copy_file "$lmo" "usr/lib/lua/luci/i18n/cups-web.$lang.lmo"
	fi
done

installed_size="$(du -sk "$tmp/data" | awk '{print $1}')"

cat >"$tmp/control/control" <<EOF
Package: luci-app-cups-web
Version: $LUCI_VERSION-$LUCI_RELEASE
Depends: libc, luci-compat, cups-web
Source: cups-web-for-router
SourceName: luci-app-cups-web
Section: luci
Category: LuCI
Architecture: all
Installed-Size: $installed_size
Maintainer: cups-web-for-router contributors
License: MIT
Description: LuCI support for CUPS Web
 Provides a LuCI configuration and status page for CUPS Web, a browser
 based CUPS print management interface.
EOF

cat >"$tmp/control/postinst" <<'EOF'
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] || {
	if [ -x /etc/uci-defaults/90-cups-web-luci ]; then
		/etc/uci-defaults/90-cups-web-luci >/dev/null 2>&1
		rm -f /etc/uci-defaults/90-cups-web-luci
	fi
	rm -f /tmp/luci-indexcache* 2>/dev/null
	rm -rf /tmp/luci-modulecache 2>/dev/null
}
exit 0
EOF
cat >"$tmp/control/prerm" <<'EOF'
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] || {
	rm -f /tmp/luci-indexcache* 2>/dev/null
	rm -rf /tmp/luci-modulecache 2>/dev/null
}
exit 0
EOF
chmod 0755 "$tmp/control/postinst" "$tmp/control/prerm"

( cd "$tmp/data" && tar -czf "$tmp/data.tar.gz" . )
( cd "$tmp/control" && tar -czf "$tmp/control.tar.gz" . )
printf '2.0\n' >"$tmp/debian-binary"

mkdir -p "$DIST_DIR"
out="$DIST_DIR/luci-app-cups-web_${LUCI_VERSION}-${LUCI_RELEASE}_all.ipk"
( cd "$tmp" && tar -czf "$out" debian-binary control.tar.gz data.tar.gz )
rm -rf "$tmp"
info "Wrote $out ($(du -h "$out" | cut -f1))"
write_dist_readme
