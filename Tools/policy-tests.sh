#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
dir="$(mktemp -d .build/policy.XXXXXXXX)"
trap 'rm -rf "$dir"' EXIT
app=.build/local/Igris.app
reject() {
    if "$@" >"$dir/output" 2>&1; then
        echo "A negative test unexpectedly succeeded: $*" >&2
        exit 1
    fi
}
reject bash Tools/verify.sh "$app" release
grep -q 'Wrong app identity' "$dir/output"
reject env -u DEVELOPER_ID -u NOTARY_PROFILE bash Tools/release.sh
grep -q 'Developer ID Application' "$dir/output"
reject env DEVELOPER_ID=- NOTARY_PROFILE=fake bash Tools/release.sh
grep -q 'Developer ID Application' "$dir/output"
ditto "$app" "$dir/Modified.app"
echo 'Changed' >> "$dir/Modified.app/Contents/Resources/NOTICE"
reject bash Tools/verify.sh "$dir/Modified.app" local
ditto "$app" "$dir/ExtraPermission.app"
sed 's@</dict>@<key>com.apple.security.network.client</key><true/></dict>@' Resources/Igris.entitlements > "$dir/bad.plist"
codesign --force -s - --options runtime --timestamp=none --entitlements "$dir/bad.plist" "$dir/ExtraPermission.app"
reject bash Tools/verify.sh "$dir/ExtraPermission.app" local
grep -q 'Check sandbox' "$dir/output"
echo "5 negative tests passed (untrusted release, missing or invalid identity, tampering, extra privileges)."
