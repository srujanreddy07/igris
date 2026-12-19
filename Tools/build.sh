#!/bin/bash
# The only build dependencies are the Apple developer tools that ship with Swift.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 022
test ! -L .build
mkdir -p .build
mode="$1"
common=(-swift-version 6 -parse-as-library -warnings-as-errors -module-name IgrisApp -file-prefix-map "$PWD=.")
sources=(Sources/Core/*.swift Sources/Mac/*.swift)
target="$(uname -m)"
case "$mode" in
    benchmark)
        xcrun swiftc "${common[@]}" -O -whole-module-optimization -D TESTING -target "$target-apple-macos14.0" "${sources[@]}" Tests/*.swift -o .build/benchmarks
        .build/benchmarks --benchmark
        exit 0 ;;
    test|render)
        xcrun swiftc "${common[@]}" -D TESTING -target "$target-apple-macos14.0" "${sources[@]}" Tests/*.swift -o .build/checks
        if [[ "$mode" == render ]]; then
            .build/checks --render
        else
            .build/checks
        fi
        exit 0 ;;
    app) kind=local; platforms=("$target") ;;
    universal) kind=universal; platforms=(arm64 x86_64) ;;
    distribution) kind=distribution; platforms=(arm64 x86_64) ;;
    *) echo "Unknown build mode" >&2; exit 2 ;;
esac
temp="$(mktemp -d ".build/$kind.XXXXXXXX")"
trap 'rm -rf "$temp"' EXIT
app="$temp/Igris.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
plutil -lint Resources/Info.plist Resources/Igris.entitlements Resources/PrivacyInfo.xcprivacy
cp Resources/Info.plist "$app/Contents/"
cp LICENSE NOTICE Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
xcrun swiftc -swift-version 6 -parse-as-library -warnings-as-errors Sources/Mac/Artwork.swift Tools/Icons.swift -o "$temp/icons"
"$temp/icons" "$temp/AppIcon.iconset"
iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" "$temp/AppIcon.iconset"
images=()
for arch in "${platforms[@]}"; do
    echo "Compiling Igris for $arch"
    xcrun swiftc "${common[@]}" -O -whole-module-optimization -target "$arch-apple-macos14.0" "${sources[@]}" -o "$temp/$arch"
    images+=("$temp/$arch")
done
binary="$app/Contents/MacOS/Igris"
xcrun lipo -create "${images[@]}" -output "$binary"
chmod 755 "$binary"
if [[ "$mode" == distribution ]]; then
    identity="$2"
    [[ "$identity" == "Developer ID Application: "* ]] || exit 2
    codesign --force --sign "$identity" --options runtime --timestamp --entitlements Resources/Igris.entitlements "$app"
else
    plutil -replace CFBundleIdentifier -string io.github.srujanreddy07.Igris.local "$app/Contents/Info.plist"
    codesign --force --sign - --options runtime --timestamp=none --entitlements Resources/Igris.entitlements "$app"
fi
codesign --verify --strict --verbose=2 "$app"
# Only replace a tool-generated directory inside .build, with a complete app.
dest=".build/$kind"
test ! -L "$dest"
mkdir -p "$dest"
if [[ -e "$dest/Igris.app" ]]; then
    [[ -f "$dest/.generated" ]] || { echo "Refusing to replace an unknown app"; exit 1; }
    mv "$dest/Igris.app" "$temp/previous.app"
fi
mv "$app" "$dest/"
touch "$dest/.generated"
echo "Built $dest/Igris.app"
