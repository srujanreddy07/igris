#!/bin/bash
# Package source alone. Neither local builds nor credentials are included.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
test -e .git
[[ -z "$(git status --porcelain)" ]] || { echo "Commit reviewed changes before packaging." >&2; exit 1; }
bash Tools/audit.sh
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
test ! -L dist
mkdir -p dist
name="Igris-Assistant-$version-source"
zip="$name.zip"
[[ ! -L "dist/$zip" && ! -L "dist/$zip.sha256" ]]
git archive --format=zip --prefix="igris-$version/" --output="dist/$zip" HEAD
(
    cd dist
    unzip -tq "$zip"
    shasum -a 256 "$zip" > "$zip.sha256"
    shasum -a 256 -c "$zip.sha256"
)
echo "Source only: dist/$zip"
