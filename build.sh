#!/usr/bin/env bash
# Compile l'app Swift et assemble Vela. Le fichier s'appelle toujours NotchLoft.app, pour remplacer la version installée ;
# le Finder l'affiche sous le nom de Vela (voir Resources/*/InfoPlist.strings).
# UNIVERSAL=1 ./build.sh     -> binaire arm64 + x86_64
# CANDIDATE=1 ./build.sh     -> dist/Vela V4 Candidate.app, à côté de la version installée
# CLAUDE_QUOTA=1 ./build.sh  -> avec la lecture des quotas Claude. Réservée à l'essai personnel (elle y est d'office) : la
#                               version publique s'en passe tant qu'Anthropic ne l'a pas confirmée. Codex reste dans les deux.
# Les symboles de débogage vont dans dist/symboles/ : ils servent à lire un rapport de plantage, et ne sont pas distribués.
set -euo pipefail
cd "$(dirname "$0")"

ROOT="$PWD"
APP="$ROOT/dist/NotchLoft.app"
# Version d'essai personnelle : autre app, autres données, autres réglages, aucune mise à jour.
if [ "${CANDIDATE:-0}" = "1" ]; then APP="$ROOT/dist/Vela V4 Candidate.app"; fi

echo "▸ Compilation Swift"
ARCHS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then ARCHS=(--arch arm64 --arch x86_64); fi
FLAGS=()
CLAUDE_QUOTA="${CLAUDE_QUOTA:-${CANDIDATE:-0}}"
if [ "$CLAUDE_QUOTA" = "0" ]; then FLAGS+=(-Xswiftc -DNOTCHLOFT_NO_CLAUDE_QUOTA); echo "  sans la lecture des quotas Claude"; fi
if [ "${CANDIDATE:-0}" = "1" ]; then FLAGS+=(-Xswiftc -DNOTCHLOFT_CANDIDATE); fi
# Chaque variante a son dossier de compilation : la version distribuée ne reprend rien d'une version d'essai.
if [ ${#FLAGS[@]} -gt 0 ]; then ARCHS+=(--scratch-path "$ROOT/.build/variante-${CANDIDATE:-0}$CLAUDE_QUOTA"); fi
# Les chemins du Mac qui compile (donc le nom de sa session) deviennent relatifs au projet, dans le code
# comme dans les informations de débogage. Mêmes options pour toutes les variantes.
PRIVACY=(-Xswiftc -file-prefix-map -Xswiftc "$ROOT=.")
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} ${FLAGS[@]+"${FLAGS[@]}"} "${PRIVACY[@]}"
BIN_DIR="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

echo "▸ Assemblage de l'app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN_DIR/NotchLoft" "$APP/Contents/MacOS/NotchLoft"
cp "$BIN_DIR/notchloft-hook" "$APP/Contents/Helpers/notchloft-hook"   # lancé par les agents IA connectés

# L'éditeur de liens ajoute encore le chemin complet de chaque fichier compilé : `strip -S` les retire, une fois les
# symboles gardés à part. Même identifiant (UUID) des deux côtés : un rapport de plantage reste lisible.
echo "▸ Symboles de débogage mis à part"
SYMBOLS="$ROOT/dist/symboles/$(basename "$APP" .app)"
rm -rf "$SYMBOLS"; mkdir -p "$SYMBOLS"
for bin in MacOS/NotchLoft Helpers/notchloft-hook; do
    dsym="$SYMBOLS/$(basename "$bin").dSYM"
    dsymutil --quiet -o "$dsym" "$APP/Contents/$bin"
    rm -rf "$dsym/Contents/Resources/Relocations"   # ne sert qu'à refaire le fichier, et cite ce Mac
    strip -S "$APP/Contents/$bin"
done

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ "${CANDIDATE:-0}" = "1" ]; then
    for kv in "CFBundleIdentifier com.notchloft.candidate" "CFBundleName Vela V4 Candidate" \
              "CFBundleDisplayName Vela V4 Candidate" "CFBundleShortVersionString 4.0" "CFBundleVersion 2"; do
        /usr/libexec/PlistBuddy -c "Set :${kv%% *} ${kv#* }" "$APP/Contents/Info.plist"
    done
fi
for lp in "$ROOT"/Resources/*.lproj; do
    [ -d "$lp" ] && cp -R "$lp" "$APP/Contents/Resources/"
done
cp "$ROOT"/Resources/*.icns "$APP/Contents/Resources/"
if [ "${CANDIDATE:-0}" = "1" ]; then
    # La version d'essai garde son propre nom, pour ne pas la confondre avec l'autre.
    /usr/libexec/PlistBuddy -c "Delete :LSHasLocalizedDisplayName" "$APP/Contents/Info.plist"
    sed -i '' '/^"CFBundle/d' "$APP"/Contents/Resources/*.lproj/InfoPlist.strings
fi

# SIGN_ID="NotchLoft Dev" ./build.sh : signe avec un certificat local, pour que macOS garde les
# autorisations (Accessibilité…) d'une compilation à l'autre. Sans SIGN_ID : signature ad hoc.
SIGN="${SIGN_ID:--}"
echo "▸ Signature (${SIGN})"
codesign --force --deep --sign "$SIGN" "$APP"

echo "▸ Contrôle de confidentialité"
"$ROOT/scripts/check-privacy.sh" "$APP"

if [ "$CLAUDE_QUOTA" = "0" ]; then
    # Annoncée sans lecture des quotas Claude : la commande qui les demande ne doit pas s'y trouver du tout.
    if strings -a - "$APP/Contents/MacOS/NotchLoft" | grep -E -- '--safe-mode|^/usage$' >/dev/null; then
        echo "✗ La lecture des quotas Claude est restée dans l'app" >&2; exit 1
    fi
    echo "✓ Aucune lecture des quotas Claude"
fi

echo "✓ $APP"
lipo -info "$APP/Contents/MacOS/NotchLoft" "$APP/Contents/Helpers/notchloft-hook"
