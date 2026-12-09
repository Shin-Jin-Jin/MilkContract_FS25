#!/usr/bin/env bash
# Prueft die Mod und baut die ModHub-taugliche ZIP nach dist/.
# Lokal wie in GitHub Actions nutzbar: bash .github/scripts/build.sh
# Benoetigt: xmllint, zip, unzip; luac5.1 (optional, sonst wird der Lua-Check uebersprungen).
set -euo pipefail

MOD_NAME="FS25_MilkContract"
cd "$(git rev-parse --show-toplevel)"

fail() { echo "::error::$*" >&2; exit 1; }

# 1. XML wohlgeformt
mapfile -d '' xmls < <(find . -name '*.xml' -not -path './.git/*' -not -path './dist/*' -print0)
xmllint --noout "${xmls[@]}" || fail "XML-Datei nicht wohlgeformt"

# 2. Lua-Syntax (Lua 5.1 wie im GIANTS-Engine)
LUAC="$(command -v luac5.1 || command -v luac || true)"
if [[ -n "$LUAC" ]]; then
    while IFS= read -r -d '' f; do
        "$LUAC" -p "$f" || fail "Lua-Syntaxfehler in $f"
    done < <(find . -name '*.lua' -not -path './.git/*' -not -path './dist/*' -print0)
else
    echo "::warning::luac nicht gefunden - Lua-Syntaxcheck uebersprungen"
fi

# 3. Version und Dateiverweise aus modDesc.xml
VERSION="$(xmllint --xpath 'string(/modDesc/version)' modDesc.xml)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Version '$VERSION' ist nicht vierteilig (z. B. 1.0.1.0)"

refs="$(xmllint --xpath '//sourceFile/@filename' modDesc.xml 2>/dev/null \
        | grep -oE 'filename="[^"]+"' | sed -E 's/^filename="(.*)"$/\1/' || true)"
refs+=$'\n'"$(xmllint --xpath 'string(/modDesc/iconFilename)' modDesc.xml)"
while IFS= read -r ref; do
    [[ -z "$ref" || -f "$ref" ]] || fail "modDesc verweist auf fehlende Datei: $ref"
done <<< "$refs"
prefix="$(xmllint --xpath 'string(/modDesc/l10n/@filenamePrefix)' modDesc.xml)"
for lang in en de; do
    [[ -f "${prefix}_${lang}.xml" ]] || fail "Uebersetzung fehlt: ${prefix}_${lang}.xml"
done

# 4. ZIP bauen (alles ausser Repo-/Doku-Dateien, wie die bisherigen Releases)
rm -rf dist && mkdir dist
zip -q -r -X -9 "dist/${MOD_NAME}.zip" . \
    -x '.git/*' '.github/*' 'dist/*' 'docs/*' 'tests/*' '*.md' '.gitignore' '.gitattributes' '.editorconfig'
unzip -l "dist/${MOD_NAME}.zip" | grep -qE ' modDesc\.xml$' || fail "modDesc.xml liegt nicht im ZIP-Wurzelverzeichnis"

echo "Gebaut: dist/${MOD_NAME}.zip (Version ${VERSION})"
unzip -l "dist/${MOD_NAME}.zip" | tail -n 1

if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "MOD_VERSION=${VERSION}" >> "$GITHUB_ENV"
    echo "MOD_NAME=${MOD_NAME}" >> "$GITHUB_ENV"
fi
