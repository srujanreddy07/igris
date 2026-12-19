#!/bin/bash
# Update only our own locally built copy. Keep the old app as a recoverable backup.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
installed="$HOME/Applications/Igris.app"
test -d "$installed" && test ! -L "$installed"
oldID="$(plutil -extract CFBundleIdentifier raw "$installed/Contents/Info.plist")"
[[ "$oldID" == io.github.srujanreddy07.Igris.local ]] || { echo "Another app is present. No changes."; exit 1; }
if pgrep -x Igris >/dev/null; then echo "Quit Igris before updating."; exit 1; fi
codesign --verify --strict "$installed"
temp="$(mktemp -d "$HOME/Applications/.Igris-update.XXXXXXXX")"
trap 'rm -rf "$temp"' EXIT
backup="$(mktemp -d .build/previous.XXXXXXXX)"
ditto .build/local/Igris.app "$temp/Igris.app"
bash Tools/verify.sh "$temp/Igris.app" local
mv "$installed" "$backup/Igris.previous"
if ! mv -n "$temp/Igris.app" "$installed"; then
    mv -n "$backup/Igris.previous" "$installed"
    exit 1
fi
test ! -e "$temp/Igris.app"
echo "Updated Igris. Previous copy is in $backup/Igris.previous"
