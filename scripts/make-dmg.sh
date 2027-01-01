#!/usr/bin/env bash
# Crée dist/NotchLoft.dmg (create-dmg, avec repli sur un DMG simple).
set -euo pipefail
cd "$(dirname "$0")/.."
APP="dist/NotchLoft.app"
DMG="dist/NotchLoft.dmg"
[ -d "$APP" ] || { echo "Lance d'abord ./build.sh"; exit 1; }
rm -f "$DMG"

# La mise en page du DMG garde le chemin du dossier où il a été fabriqué : toujours le même, sans nom de session.
NEUTRAL="/tmp/NotchLoft-dmg"
mkdir "$NEUTRAL" || { echo "✗ $NEUTRAL existe déjà : une autre fabrication est en cours, ou s'est arrêtée en route" >&2; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP" "$NEUTRAL"' EXIT
OUT="$NEUTRAL/NotchLoft.dmg"
swift scripts/make-dmg-background.swift "$TMP/bg.png" 1
swift scripts/make-dmg-background.swift "$TMP/bg@2x.png" 2
tiffutil -cathidpicheck "$TMP/bg.png" "$TMP/bg@2x.png" -out "$TMP/background.tiff"

STAGE="$TMP/stage"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"

if command -v create-dmg >/dev/null && create-dmg \
    --volname "Vela" \
    --volicon "$APP/Contents/Resources/AppIcon.icns" \
    --background "$TMP/background.tiff" \
    --window-pos 200 120 \
    --window-size 660 400 \
    --icon-size 110 \
    --icon "NotchLoft.app" 170 200 \
    --hide-extension "NotchLoft.app" \
    --app-drop-link 490 200 \
    --no-internet-enable \
    "$OUT" "$STAGE"; then
    KIND="stylisé"
else
    echo "⚠︎ create-dmg a échoué : DMG simple"
    rm -f "$OUT"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -volname "Vela" -srcfolder "$STAGE" -ov -format UDZO "$OUT"
    KIND="simple"
fi
mv "$OUT" "$DMG"
echo "✓ $DMG ($KIND)"

# Le fichier distribué repasse le même contrôle que l'app.
scripts/check-privacy.sh "$DMG"
