#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/dist/icons}"
mkdir -p "$OUT"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cp "$ROOT/docs/Vela.png" "$TMP/Vela.png"
(cd "$TMP" && xcrun swift "$ROOT/scripts/make-icon.swift")
for name in AppIcon VelaGlass; do
    iconutil -c icns "$TMP/$name.iconset" -o "$OUT/$name.icns"
    test -s "$OUT/$name.icns"
done
