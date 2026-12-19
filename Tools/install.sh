#!/bin/bash
# Explicitly local installation. Refuse to overwrite any existing application.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
source_app=".build/local/Igris.app"
dest="$HOME/Applications/Igris.app"
if [[ -e "$dest" || -L "$dest" ]]; then
    echo "An app already exists at $dest. It was left untouched." >&2
    echo "Quit and move the previous app aside before installing this local build." >&2
    exit 1
fi
mkdir -p "$HOME/Applications"
temp="$(mktemp -d "$HOME/Applications/.Igris-install.XXXXXXXX")"
trap 'rm -rf "$temp"' EXIT
ditto "$source_app" "$temp/Igris.app"
bash Tools/verify.sh "$temp/Igris.app" local
mv -n "$temp/Igris.app" "$dest"
test ! -e "$temp/Igris.app"
echo "Locally built Igris is installed at $dest"
