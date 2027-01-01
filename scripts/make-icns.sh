#!/usr/bin/env bash
# Régénère Resources/AppIcon.icns (Premium Minimal, icône principale) et Resources/VelaGlass.icns (Liquid Glass), ainsi que
# leurs aperçus dans docs/, à partir de la planche docs/Vela.png.
# À relancer seulement si la planche change : build.sh copie les fichiers déjà prêts.
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swift scripts/make-icon.swift docs/Vela.png "$TMP"
for name in AppIcon VelaGlass; do iconutil -c icns "$TMP/$name.iconset" -o "Resources/$name.icns"; done
cp "$TMP/AppIcon.iconset/icon_256x256@2x.png" docs/icon-premium-minimal.png
cp "$TMP/VelaGlass.iconset/icon_256x256@2x.png" docs/icon-liquid-glass.png
echo "✓ Resources/AppIcon.icns, Resources/VelaGlass.icns et leurs aperçus"
