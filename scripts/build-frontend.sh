#!/usr/bin/env bash
# Build the cups-web Vue frontend and refresh the tarball used by the OpenWrt
# source package.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_src
build_frontend

info "Refreshing OpenWrt frontend tarball"
mkdir -p "$ROOT_DIR/openwrt/cups-web/files"
tar -czf "$ROOT_DIR/openwrt/cups-web/files/frontend-dist.tar.gz" \
	-C "$SRC_DIR/frontend" dist
info "Wrote openwrt/cups-web/files/frontend-dist.tar.gz ($(du -h "$ROOT_DIR/openwrt/cups-web/files/frontend-dist.tar.gz" | cut -f1))"
