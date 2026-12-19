#!/bin/bash
# Test ZIP preservation in a private scratch folder without submitting anything.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
dir="$(mktemp -d .build/roundtrip.XXXXXXXX)"
trap 'rm -rf "$dir"' EXIT
app=.build/universal/Igris.app
bash Tools/verify.sh "$app" universal
ditto -c -k --keepParent "$app" "$dir/check.zip"
(
    cd "$dir"
    shasum -a 256 check.zip > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
)
ditto -x -k "$dir/check.zip" "$dir/unpacked"
bash Tools/verify.sh "$dir/unpacked/Igris.app" universal
cmp "$dir/unpacked/Igris.app/Contents/MacOS/Igris" "$app/Contents/MacOS/Igris"
echo "Local packaging rehearsal passed. Temporary ZIP will be discarded."
