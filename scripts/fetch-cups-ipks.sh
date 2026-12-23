#!/usr/bin/env bash
# Copy CUPS IPKs from the openwrt-musl-cups checkout into dist/cups/<arch>.
#
# Usage:
#   scripts/fetch-cups-ipks.sh                    # all available groups
#   scripts/fetch-cups-ipks.sh aarch64 ipq40xx    # selected groups
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

CUPS_SRC="${CUPS_IPK_SRC:-$(cd "$ROOT_DIR/../openwrt-musl-cups" 2>/dev/null && pwd || true)}"
[ -n "$CUPS_SRC" ] && [ -d "$CUPS_SRC" ] || \
	die "openwrt-musl-cups not found. Set CUPS_IPK_SRC=/path/to/openwrt-musl-cups."

if [ "$#" -gt 0 ]; then
	groups=("$@")
else
	mapfile -t groups < <(find "$CUPS_SRC" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)
fi

for group in "${groups[@]}"; do
	src="$CUPS_SRC/$group"
	[ -d "$src" ] || { warn "Skipping missing group: $group"; continue; }
	dst="$DIST_DIR/cups/$group"
	mkdir -p "$dst"
	cp -f "$src"/*.ipk "$dst"/ 2>/dev/null || true
	info "Copied $(find "$dst" -name '*.ipk' | wc -l) packages to $dst"
done
