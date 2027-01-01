#!/usr/bin/env bash
# Refuse une app, un ZIP, un DMG ou un dossier qui contient des traces du Mac qui l'a fabriqué :
# chemins personnels, nom de session, adresse e-mail, secrets, fichiers inattendus.
# Usage : scripts/check-privacy.sh dist/NotchLoft.app [dist/NotchLoft.dmg dist/NotchLoft.zip …]
set -euo pipefail
export LC_ALL=C

WORK="$(mktemp -d)"
MOUNTS=()
cleanup() {
    for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do hdiutil detach -quiet "$m" || true; done
    rm -rf "$WORK"
}
trap cleanup EXIT

BAD=0
fail() { echo "  ✗ $*" >&2; BAD=1; }

# Tout ce que l'app a le droit de contenir. Un fichier de plus arrête la fabrication.
ALLOWED='^Contents/(Info\.plist|MacOS/NotchLoft|Helpers/notchloft-hook|Resources/(AppIcon|VelaGlass)\.icns|Resources/(en|fr)\.lproj/InfoPlist\.strings|_CodeSignature/CodeResources)$'

# Ce qui ne doit apparaître dans aucun fichier, programmes compris.
PATTERNS=(
    '[/:]?Users[/:][A-Za-z0-9._-]+[/:]'
    '/home/[A-Za-z0-9._-]+/'
    '[/:](tmp|var[/:]folders)[/:](?!NotchLoft-dmg)[A-Za-z0-9._-]+'   # sauf le dossier neutre de make-dmg.sh
    '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.(com|fr|net|org|io|dev|me)'
    'sk-(ant|proj|live)-[A-Za-z0-9_-]{8,}'
    'gh[pousr]_[A-Za-z0-9]{20,}'
    'github_pat_[A-Za-z0-9_]{20,}'
    'AKIA[0-9A-Z]{16}'
    'eyJ[A-Za-z0-9_-]{10,}\.eyJ'
    '-----BEGIN [A-Z ]*PRIVATE KEY'
    'CANARI'
)
# Le nom de la session et le dossier personnel de ce Mac. Trop courts ou génériques, ils donneraient de fausses alertes.
ME="$(id -un)"
if [ ${#ME} -ge 4 ] && [ "$ME" != "runner" ] && [ "$ME" != "root" ]; then PATTERNS+=("$ME"); fi
MAIL="$(git config user.email 2>/dev/null || true)"
if [ -n "$MAIL" ]; then PATTERNS+=("${MAIL//./\\.}"); fi

# Une seule lecture par fichier, en octets : les programmes n'ont pas de lignes.
JOINED="$(IFS='|'; echo "${PATTERNS[*]}")"
scan_file() {   # fichier, nom affiché
    local hit
    while IFS= read -r hit; do [ -z "$hit" ] || fail "$2 contient « $hit »"; done < <(
        NEEDLE="$JOINED" perl -0777 -ne 'my %s; my $n = $ENV{NEEDLE}; while (/($n)/gi) { my $h = substr($1, 0, 60); print "$h\n" unless $s{$h}++; last if keys %s > 4 }' "$1")
}

scan_app() {
    local app="$1" f rel
    echo "  $(basename "$app")"
    while IFS= read -r f; do
        rel="${f#"$app"/}"
        [[ "$rel" =~ $ALLOWED ]] || fail "fichier inattendu : $rel"
        scan_file "$f" "$rel"
    done < <(find "$app" ! -type d)
    # Attributs étendus : macOS y range parfois la provenance d'un fichier.
    if xattr -lr "$app" 2>/dev/null | grep -aE 'kMDItemWhereFroms|quarantine' >/dev/null; then fail "attributs de provenance"; fi
    for f in "$app/Contents/MacOS/NotchLoft" "$app/Contents/Helpers/notchloft-hook"; do
        [ -f "$f" ] || { fail "programme manquant : ${f#"$app"/}"; continue; }
        if nm -ap "$f" 2>/dev/null | grep -E ' (OSO|SO) +[^ ]' >/dev/null; then fail "symboles de débogage dans $(basename "$f")"; fi
    done
    codesign --verify --deep --strict "$app" 2>/dev/null || fail "signature invalide"
}

for target in "$@"; do
    [ -e "$target" ] || { fail "introuvable : $target"; continue; }
    case "$target" in
        *.app) scan_app "${target%/}" ;;
        *.zip)
            echo "▸ $(basename "$target")"
            dir="$WORK/zip$RANDOM"; mkdir "$dir"; ditto -xk "$target" "$dir"
            scan_file "$target" "$(basename "$target")"
            while IFS= read -r f; do fail "fichier inattendu dans le ZIP : $f"; done < <(cd "$dir" && find . -mindepth 1 -maxdepth 1 ! -name NotchLoft.app)
            scan_app "$dir/NotchLoft.app" ;;
        *.dmg)
            echo "▸ $(basename "$target")"
            dir="$WORK/dmg$RANDOM"; mkdir "$dir"
            hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$dir" "$target"; MOUNTS+=("$dir")
            while IFS= read -r f; do
                case "$f" in
                    ./NotchLoft.app|./Applications|./.VolumeIcon.icns|./.background|./.fseventsd|./.Trashes) ;;
                    ./.DS_Store) ;;
                    *) fail "fichier inattendu dans le DMG : $f" ;;
                esac
            done < <(cd "$dir" && find . -mindepth 1 -maxdepth 1)
            while IFS= read -r f; do scan_file "$f" "${f#"$dir"/}"; done < <(find "$dir" -type f ! -path "$dir/NotchLoft.app/*" 2>/dev/null)
            scan_app "$dir/NotchLoft.app" ;;
        *)
            echo "▸ $(basename "$target")"
            while IFS= read -r f; do scan_file "$f" "$f"; done < <(find "$target" -type f) ;;
    esac
done

if [ "$BAD" != 0 ]; then echo "✗ Contrôle de confidentialité refusé" >&2; exit 1; fi
echo "✓ Aucune trace personnelle"
