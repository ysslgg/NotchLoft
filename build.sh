#!/usr/bin/env bash
# Compile l'app Swift et assemble NotchLoft.app.
# UNIVERSAL=1 ./build.sh     -> binaire arm64 + x86_64
# CLAUDE_QUOTA=0 ./build.sh  -> sans la lecture des quotas Claude (celle de Codex reste)
set -euo pipefail
cd "$(dirname "$0")"

ROOT="$PWD"
APP="$ROOT/dist/NotchLoft.app"

echo "▸ Compilation Swift"
ARCHS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then ARCHS=(--arch arm64 --arch x86_64); fi
FLAGS=()
if [ "${CLAUDE_QUOTA:-1}" = "0" ]; then FLAGS+=(-Xswiftc -DNOTCHLOFT_NO_CLAUDE_QUOTA); echo "  sans la lecture des quotas Claude"; fi
# Chaque variante a son dossier de compilation : la version distribuée ne reprend rien d'une version d'essai.
if [ ${#FLAGS[@]} -gt 0 ]; then ARCHS+=(--scratch-path "$ROOT/.build/variante-0${CLAUDE_QUOTA:-1}"); fi
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} ${FLAGS[@]+"${FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

echo "▸ Assemblage de l'app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN_DIR/NotchLoft" "$APP/Contents/MacOS/NotchLoft"
cp "$BIN_DIR/notchloft-hook" "$APP/Contents/Helpers/notchloft-hook"   # lancé par les agents IA connectés
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
for lp in "$ROOT"/Resources/*.lproj; do
    [ -d "$lp" ] && cp -R "$lp" "$APP/Contents/Resources/"
done
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# SIGN_ID="NotchLoft Dev" ./build.sh : signe avec un certificat local, pour que macOS garde les
# autorisations (Accessibilité…) d'une compilation à l'autre. Sans SIGN_ID : signature ad hoc.
SIGN="${SIGN_ID:--}"
echo "▸ Signature (${SIGN})"
codesign --force --deep --sign "$SIGN" "$APP"

echo "✓ $APP"
lipo -info "$APP/Contents/MacOS/NotchLoft" "$APP/Contents/Helpers/notchloft-hook"
