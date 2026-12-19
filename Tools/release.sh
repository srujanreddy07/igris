#!/bin/bash
# Public ZIP release. No unsigned path. Run locally from a reviewed commit.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
umask 022
fail() { echo "Release stopped: $*" >&2; exit 1; }
identity="${DEVELOPER_ID:-}"
profile="${NOTARY_PROFILE:-}"
[[ "$identity" == "Developer ID Application: "* ]] || fail "Set DEVELOPER_ID to a Developer ID Application identity. See docs/RELEASING.md."
[[ -n "$profile" ]] || fail "Set NOTARY_PROFILE to an existing notarytool Keychain profile."
security find-identity -v -p codesigning | grep -F "\"$identity\"" >/dev/null || fail "No matching valid Developer ID Application certificate and private key."
command -v jq >/dev/null || fail "The system jq tool is required."
xcrun --find notarytool >/dev/null || fail "notarytool is unavailable."
xcrun --find stapler >/dev/null || fail "stapler is unavailable."
test -e .git || fail "Use a clean local Git checkout."
[[ -z "$(git status --porcelain)" ]] || fail "Commit or move unreviewed changes first."
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Invalid version"
test ! -L dist && test ! -L .build || fail "Unexpected symlink"
mkdir -p dist .build
out="dist/Igris-Assistant-$version-macOS"
[[ ! -e "$out" && ! -L "$out" ]] || fail "This version already has a release directory."
bash Tools/audit.sh
commit="$(git rev-parse HEAD)"
stage="$(mktemp -d .build/notary.XXXXXXXX)"
echo "Notary results will be in $stage"
# Build solely from tracked files. No untracked Swift files or build cache.
mkdir -p "$stage/source"
git archive "$commit" | tar -x -C "$stage/source"
(
    cd "$stage/source"
    make check
    bash Tools/build.sh distribution "$identity"
)
app="$stage/source/.build/distribution/Igris.app"
bash Tools/verify.sh "$app" signed
[[ "$(git rev-parse HEAD)" == "$commit" && -z "$(git status --porcelain)" ]] || fail "Checkout changed during the build."
zip="Igris-Assistant-$version-macOS.zip"
ditto -c -k --keepParent "$app" "$stage/submission.zip"
xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$profile" --wait --output-format json > "$stage/status.json"
id="$(plutil -extract id raw "$stage/status.json")"
xcrun notarytool log "$id" --keychain-profile "$profile" "$stage/log.json"
[[ "$(plutil -extract status raw "$stage/status.json")" == Accepted ]] || fail "Not accepted. Review $stage/log.json"
jq -e 'has("issues") and .status == "Accepted" and ((.issues == null) or (.issues == []))' "$stage/log.json" >/dev/null || fail "Review the notary log, including warnings."
xcrun stapler staple "$app"
bash Tools/verify.sh "$app" release
mkdir -p "$stage/output" "$stage/unpacked"
ditto -c -k --keepParent "$app" "$stage/output/$zip"
ditto -x -k "$stage/output/$zip" "$stage/unpacked"
bash Tools/verify.sh "$stage/unpacked/Igris.app" release
(
    cd "$stage/output"
    shasum -a 256 "$zip" > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
    printf 'Igris %s\nSource commit %s\n' "$version" "$commit" > BUILD.txt
)
mv "$stage/output" "$out"
chmod 755 "$out"
chmod 644 "$out"/*
echo "Verified public download in $out. No upload to GitHub has occurred."
