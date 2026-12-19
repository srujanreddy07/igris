#!/bin/bash
# Run the test binary with the app's actual Sandbox and Hardened Runtime options.
# This never requests hardware access or takes a screenshot.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
test -x .build/checks
dir="$(mktemp -d .build/checkbundle.XXXXXXXX)"
trap 'rm -rf "$dir"' EXIT
app="$dir/IgrisChecks.app"
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string io.github.srujanreddy07.Igris.tests "$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string IgrisChecks "$app/Contents/Info.plist"
cp .build/checks "$app/Contents/MacOS/IgrisChecks"
codesign --force -s - --options runtime --timestamp=none --entitlements Resources/Igris.entitlements "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/IgrisChecks" "$@"
