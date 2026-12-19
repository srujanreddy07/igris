#!/bin/bash
# Inspect the signed bundle, including the actual entitlements on *each* slice.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
app="$1"
mode="$2"
fail() { echo "Bundle verification failed: $*" >&2; exit 1; }
case "$mode" in
    local|universal) expected=io.github.srujanreddy07.Igris.local ;;
    signed|release) expected=io.github.srujanreddy07.Igris ;;
    *) fail "Unknown verification mode" ;;
esac
[[ -d "$app" && ! -L "$app" ]] || fail "Missing app or symbolic link"
[[ -z "$(find "$app" -type l -print -quit)" ]] || fail "Unexpected symlink"
codesign --verify --deep --strict --all-architectures --verbose=2 "$app"
info="$app/Contents/Info.plist"
exe="$app/Contents/MacOS/Igris"
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == "$expected" ]] || fail "Wrong app identity for $mode"
[[ "$(plutil -extract CFBundleExecutable raw "$info")" == Igris && -x "$exe" ]] || fail "Wrong executable"
[[ "$(plutil -extract CFBundleShortVersionString raw "$info")" == "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" ]] || fail "Wrong version"
[[ "$(find "$app" -type f -perm +111 | wc -l | tr -d ' ')" == 1 ]] || fail "Expected a single executable"
[[ -z "$(find "$app/Contents" -type f ! -path "$exe" ! -path "$info" \
    ! -path "$app/Contents/CodeResources" ! -path "$app/Contents/_CodeSignature/CodeResources" \
    ! -path "$app/Contents/Resources/AppIcon.icns" ! -path "$app/Contents/Resources/PrivacyInfo.xcprivacy" \
    ! -path "$app/Contents/Resources/LICENSE" ! -path "$app/Contents/Resources/NOTICE" -print -quit)" ]] || fail "Unexpected resource"
cmp LICENSE "$app/Contents/Resources/LICENSE"
cmp NOTICE "$app/Contents/Resources/NOTICE"
cmp Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/PrivacyInfo.xcprivacy"
[[ -s "$app/Contents/Resources/AppIcon.icns" ]] || fail "Icon missing"
archs="$(xcrun lipo -archs "$exe")"
if [[ "$mode" != local ]]; then
    xcrun lipo "$exe" -verify_arch arm64 x86_64 || fail "Both architectures are required"
fi
# Compare against an independent fixed entitlement policy, even if the input
# XML was accidentally broadened in a source change.
policy="$(printf '%s\n' '{"com.apple.security.app-sandbox":true,"com.apple.security.device.audio-input":true}' | plutil -convert xml1 -o - -)"
for arch in $archs; do
    case "$arch" in arm64|x86_64) ;; *) fail "Unexpected architecture" ;; esac
    if xcrun otool -arch "$arch" -L "$exe" | awk '/^\t/{print $1}' | grep -Ev '^(/usr/lib/|/System/Library/)'; then
        fail "Non-system dependency"
    fi
    details="$(codesign -d --arch "$arch" --verbose=4 "$app" 2>&1)"
    grep -E 'flags=.*runtime' <<< "$details" >/dev/null || fail "Hardened Runtime missing"
    ent="$(codesign -d --arch "$arch" --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - -)"
    [[ "$ent" == "$policy" ]] || fail "Check sandbox and audio entitlements for $arch"
    if [[ "$mode" == signed || "$mode" == release ]]; then
        grep -F 'Authority=Developer ID Application: ' <<< "$details" >/dev/null || fail "Missing Developer ID"
        grep -E '^Timestamp=' <<< "$details" >/dev/null || fail "Missing secure timestamp"
        grep -E '^TeamIdentifier=[A-Z0-9]{10}$' <<< "$details" >/dev/null || fail "Missing signing team"
    else
        grep -F 'Signature=adhoc' <<< "$details" >/dev/null || fail "Wrong local signing mode"
    fi
done
if [[ "$mode" == release ]]; then
    xcrun stapler validate "$app"
    syspolicy_check distribution "$app"
    spctl --assess --type execute --verbose=4 "$app"
fi
echo "Verified $mode build ($archs) with App Sandbox, audio input and Hardened Runtime."
