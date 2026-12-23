#!/usr/bin/env bash
# Build frontend, binaries, cups-web IPKs and the LuCI app IPK.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

"$ROOT_DIR/scripts/build-frontend.sh"
"$ROOT_DIR/scripts/build-binary.sh" "$@"
"$ROOT_DIR/scripts/build-ipk.sh" "$@"
"$ROOT_DIR/scripts/build-luci-ipk.sh"

info "All packages are in $DIST_DIR"
ls -lh "$DIST_DIR"/*.ipk 2>/dev/null || true
