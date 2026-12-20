#!/bin/bash
# Regression checks supplement review. They are intentionally small and offline.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
for tool in Tools/*.sh; do bash -n "$tool"; done
plutil -lint Resources/Info.plist Resources/Igris.entitlements Resources/PrivacyInfo.xcprivacy
forbidden='URLSession|NSURLConnection|NWConnection|NWListener|WebSocket|WebKit|Process\(|execv|posix_spawn|NSAppleScript|AppleEvent|AXUIElement|CGEvent|NSEvent\.addGlobalMonitor|SCShareableContent\.|SCStream\(|SCScreenshotManager\.captureImage\(in:|\.write\(to:|print\(|NSLog\(|Logger\('
if grep -nE "$forbidden" Sources/*/*.swift; then
    echo "Unexpected network, automation, logging, storage or capture API in app code." >&2
    exit 1
fi
# The separate Control target uses Accessibility and targeted Unicode entry.
plutil -lint Control/Voice.entitlements
control_forbidden="$(printf '%s' "$forbidden" | sed 's/|AXUIElement|CGEvent//')"
for file in Control/*.swift; do
    pattern="$control_forbidden"
    case "$file" in
        Control/PhoneHTTP.swift) pattern="$(printf '%s' "$pattern" | sed 's/|NWConnection|NWListener//')" ;;
        Control/PrivateRelay.swift) pattern="$(printf '%s' "$pattern" | sed 's/|Process\\(//')" ;;
    esac
    if grep -nEH "$pattern|AXUIElementCreateSystemWide|AXUIElementPostKeyboardEvent|NSWorkspace.shared.open|NSPasteboard" "$file"; then
        echo "Unexpected API in optional control target." >&2
        exit 1
    fi
done
grep -Fq 'requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)' Control/PhoneHTTP.swift
grep -Fq 'certificate leaf[subject.OU] = "W5364U7YZB"' Control/PrivateRelay.swift
grep -Fq '["serve", "--https=8443", PrivateRelay.target(port)]' Control/PrivateRelay.swift
grep -Fq 'http://127.0.0.1:' Control/PrivateRelay.swift
if grep -nE '"/bin/|"/usr/bin/(env|open|osascript)|"funnel"|"--bg"|"--yes"' Control/PrivateRelay.swift; then exit 1; fi
[[ "$(grep -h 'let child = Process()' Control/*.swift | wc -l | tr -d ' ')" == 1 ]]
[[ "$(grep -h 'AXUIElementPerformAction(' Control/*.swift | wc -l | tr -d ' ')" == 1 ]]
[[ "$(grep -h 'AXUIElementSetAttributeValue(' Control/*.swift | wc -l | tr -d ' ')" == 1 ]]
grep -Fq 'current.same(as: target), allowed()' Control/ForegroundControl.swift
grep -Fq 'case .insert(let text)' Control/ForegroundControl.swift
grep -Fq 'current.same(as: field), current.cursor == cursor' Control/Dictation.swift
grep -Fq 'IsSecureEventInputEnabled()' Control/Dictation.swift
if grep -nH 'CGEvent' Control/*.swift | grep -v '^Control/Dictation.swift:'; then exit 1; fi
if grep -nE '\.post\(tap:|tapCreate|\.postToPSN|keyboardSetUnicodeString.*\\n' Control/*.swift; then exit 1; fi
[[ "$(grep -h 'postToPid(owner.processIdentifier)' Control/*.swift | wc -l | tr -d ' ')" == 2 ]]
grep -Fq 'sources=(Sources/Core/*.swift Sources/Mac/*.swift)' Tools/build.sh
# Permit a single geometry check by exact picker-supplied window ID.
if grep -nH 'CGWindowList' Sources/*/*.swift | grep -v '^Sources/Mac/WindowMarker.swift:[0-9]*: *let rows = CGWindowListCreateDescriptionFromArray(ids) as? '; then
    echo "Window enumeration is disallowed." >&2; exit 1
fi
grep -Fq 'let ids = CFArrayCreate(nil, &value, 1, nil)' Sources/Mac/WindowMarker.swift
grep -Fq 'cue.ignoresMouseEvents = true' Sources/Mac/WindowMarker.swift
if grep -nE 'xattr.*quarantine|spctl.*disable|curl .*\| *([/a-z]*sh)|sudo ' Tools/*.sh | grep -v 'Tools/audit.sh:'; then
    echo "Installer or release policy violation." >&2; exit 1
fi
if grep -nH 'UserDefaults' Sources/*/*.swift | grep -v '^Sources/Mac/Preferences.swift:'; then
    echo "Only the settings file may persist explicit preferences." >&2; exit 1
fi
grep -Fq 'options.allowedPickerModes = [.singleWindow]' Sources/Mac/Snapshot.swift
grep -Fq 'request.requiresOnDeviceRecognition = true' Sources/Mac/VoiceInput.swift
grep -Fq 'recognizer.supportsOnDeviceRecognition' Sources/Mac/VoiceInput.swift
grep -Fq 'tools: []' Sources/Mac/LocalModel.swift
grep -Fq 'approval.take(candidate' Sources/Mac/Session.swift
grep -Fq 'SecStaticCodeCheckValidity' Sources/Mac/SystemActions.swift
[[ "$(grep -h 'NSWorkspace.shared.openApplication(' Sources/*/*.swift | wc -l | tr -d ' ')" == 1 ]]
[[ "$(grep -h 'NSWorkspace.shared.open(' Sources/*/*.swift | wc -l | tr -d ' ')" == 1 ]]
grep -Fq 'config.allowsRunningApplicationSubstitution = false' Sources/Mac/SystemActions.swift
grep -Fq 'kSecCodeInfoTeamIdentifier' Sources/Mac/SystemActions.swift
[[ "$(grep -h 'SCScreenshotManager.captureImage' Sources/*/*.swift | wc -l | tr -d ' ')" == 1 ]]
if [[ -e .git ]]; then
    while IFS= read -r -d '' file; do
        [[ ! -L "$file" && "$file" != *$'\n'* ]] || { echo "Unexpected symlink or filename"; exit 1; }
        case "$file" in
            LICENSE|NOTICE|Makefile|.gitignore|README.md|SECURITY.md|CHANGELOG.md|.github/workflows/check.yml|Resources/Info.plist|Resources/Igris.entitlements|Resources/PrivacyInfo.xcprivacy|docs/*.md|docs/*.png|Control/*.swift|Control/Phone.html|Control/PhoneCapture.js|Control/Voice.entitlements|Sources/*/*.swift|Tools/*.swift|Tools/*.sh|Tests/*.swift) ;;
            *) echo "Review unexpected tracked file: $file" >&2; exit 1 ;;
        esac
    done < <(git ls-files -z)
    if git grep --cached -IlE '(/Users/[a-zA-Z0-9_-]+/|BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{45,}|sk-[A-Za-z0-9_-]{30,}|AKIA[0-9A-Z]{16})' -- .; then
        echo "Review the indicated files for secrets or local paths." >&2; exit 1
    else
        code=$?
        [[ "$code" == 1 ]] || { echo "Git scan failed" >&2; exit 1; }
    fi
fi
echo "Source checks passed."
