#!/usr/bin/env bash
# Build one or more cups-web binaries for OpenWrt architectures.
#
# Usage:
#   scripts/build-binary.sh                 # all default architectures
#   scripts/build-binary.sh x86_64          # one architecture
#   FORCE=1 scripts/build-binary.sh         # rebuild even if output exists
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

cd "$SRC_DIR"
for arch in "${arches[@]}"; do
	build_binary_for_arch "$arch"
done
