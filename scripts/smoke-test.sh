#!/usr/bin/env bash
# Smoke test a built cups-web binary over loopback HTTP.
#
# Usage:
#   scripts/smoke-test.sh build/x86_64/cups-web
#   scripts/smoke-test.sh build/mipsel_24kc/cups-web qemu-mipsel-static
#
# The second argument is an optional runner prefix, used to execute a foreign
# architecture binary through qemu-user. The test starts the server on a random
# loopback port with throwaway data directories, then checks:
#   * /api/version answers with a version string
#   * / serves the embedded Vue index page
#   * the default admin/admin login succeeds
set -euo pipefail

bin="${1:?usage: smoke-test.sh <binary> [runner]}"
runner="${2:-}"

[ -x "$bin" ] || { echo "not executable: $bin" >&2; exit 1; }

tmp="$(mktemp -d)"
port="${SMOKE_PORT:-18090}"
pid=""

cleanup() {
	if [ -n "$pid" ]; then
		kill "$pid" 2>/dev/null || true
		wait "$pid" 2>/dev/null || true
	fi
	rm -rf "$tmp"
}
trap cleanup EXIT

mkdir -p "$tmp/data" "$tmp/uploads" "$tmp/scans" "$tmp/fonts"

cmd=()
if [ -n "$runner" ]; then
	command -v "$runner" >/dev/null 2>&1 || { echo "runner not found: $runner" >&2; exit 1; }
	cmd=("$(command -v "$runner")")
fi

env LISTEN_ADDR="127.0.0.1:$port" \
	DB_PATH="$tmp/data/db.sqlite" \
	UPLOAD_DIR="$tmp/uploads" \
	SCAN_DIR="$tmp/scans" \
	FONTS_DIR="$tmp/fonts" \
	SCAN_DEVICES_CACHE_TTL=0 \
	CUPS_HOST="127.0.0.1:631" \
	"${cmd[@]}" "$bin" >"$tmp/log" 2>&1 &
pid=$!

ready=0
for _ in $(seq 1 60); do
	if curl -fsS -m 2 "http://127.0.0.1:$port/api/version" -o "$tmp/version" 2>/dev/null; then
		ready=1
		break
	fi
	kill -0 "$pid" 2>/dev/null || break
	sleep 1
done

if [ "$ready" != 1 ]; then
	echo "server did not become ready" >&2
	cat "$tmp/log" >&2
	exit 1
fi

echo "version: $(cat "$tmp/version")"
grep -q '"version"' "$tmp/version" || { echo "unexpected /api/version body" >&2; exit 1; }

code="$(curl -sS -m 5 -o "$tmp/index" -w '%{http_code}' "http://127.0.0.1:$port/")"
if [ "$code" != 200 ]; then
	echo "GET / returned $code" >&2
	cat "$tmp/log" >&2
	exit 1
fi
grep -qi '<title>' "$tmp/index" || { echo "GET / did not return an HTML page" >&2; exit 1; }

asset="$(grep -oE '/assets/[^" ]+\.js' "$tmp/index" | head -1 || true)"
if [ -n "$asset" ]; then
	acode="$(curl -sS -m 10 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port$asset")"
	[ "$acode" = 200 ] || { echo "GET $asset returned $acode" >&2; exit 1; }
	echo "asset: $asset -> 200"
fi

curl -fsS -m 5 -c "$tmp/cookies" -H 'Content-Type: application/json' \
	-d '{"username":"admin","password":"admin"}' \
	"http://127.0.0.1:$port/api/login" -o "$tmp/login" || {
	echo "login request failed" >&2
	cat "$tmp/log" >&2
	exit 1
}
grep -q '"ok":true' "$tmp/login" || { echo "login failed: $(cat "$tmp/login")" >&2; exit 1; }

echo "smoke test OK: $bin"
