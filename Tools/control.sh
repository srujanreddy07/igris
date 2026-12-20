#!/bin/bash
# Explicit local build. The standard installer and release scripts never use it.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
test ! -L .build
mkdir -p .build
target="$(uname -m)"
common=(-swift-version 6 -parse-as-library -warnings-as-errors -module-name IgrisControl -D IGRIS_CONTROL
        -target "$target-apple-macos14.0" -file-prefix-map "$PWD=.")
sources=(Sources/Core/*.swift Sources/Mac/*.swift Control/*.swift)
xcrun swiftc "${common[@]}" -D TESTING "${sources[@]}" Tests/*.swift -o .build/control-checks
.build/control-checks
.build/control-checks --render
bash Tools/verify.sh .build/local/Igris.app local
temp="$(mktemp -d .build/control.XXXXXXXX)"
trap 'rm -rf "$temp"' EXIT
app="$temp/Igris Control.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
info="$app/Contents/Info.plist"
cp Resources/Info.plist "$info"
plutil -replace CFBundleIdentifier -string io.github.srujanreddy07.Igris.control "$info"
plutil -replace CFBundleName -string "Igris Control" "$info"
plutil -replace CFBundleDisplayName -string "Igris Control" "$info"
plutil -replace CFBundleExecutable -string "Igris Control" "$info"
plutil -remove NSServices "$info"
plutil -insert NSAccessibilityUsageDescription -string "Type into a supported focused field and run reviewed menu actions when enabled, including from a paired iPhone." "$info"
plutil -replace NSMicrophoneUsageDescription -string "Listen for voice requests and dictation when you start Live, for your chosen session of up to 60 minutes. Stop anytime." "$info"
cp Control/Phone.html Control/PhoneCapture.js "$app/Contents/Resources/"
cp .build/local/Igris.app/Contents/Resources/AppIcon.icns LICENSE NOTICE Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
binary="$app/Contents/MacOS/Igris Control"
xcrun swiftc "${common[@]}" -O -whole-module-optimization "${sources[@]}" -o "$binary"
codesign --force --sign - --options runtime --timestamp=none --entitlements Control/Voice.entitlements "$app"
codesign --verify --deep --strict --verbose=2 "$app"
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == io.github.srujanreddy07.Igris.control ]]
[[ "$(plutil -extract CFBundleExecutable raw "$info")" == 'Igris Control' ]]
[[ "$(codesign -d --verbose=4 "$app" 2>&1)" == *"runtime"* ]]
policy="$(printf '%s\n' '{"com.apple.security.device.audio-input":true}' | plutil -convert xml1 -o - -)"
actual="$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - -)"
[[ "$actual" == "$policy" ]]
if bash Tools/verify.sh "$app" local >/dev/null 2>&1; then
    echo "Optional build could replace standard app" >&2
    exit 1
fi
dest=".build/control"
test ! -L "$dest"
mkdir -p "$dest"
if [[ -e "$dest/Igris Control.app" ]]; then
    [[ -f "$dest/.generated" && ! -L "$dest/Igris Control.app" ]] || exit 1
    mv "$dest/Igris Control.app" "$temp/previous.app"
fi
mv "$app" "$dest/"
touch "$dest/.generated"
echo "Verified local optional build at $dest/Igris Control.app. No App Sandbox. Accessibility is opt-in."
