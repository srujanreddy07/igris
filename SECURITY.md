# Igris security and privacy

Igris 1.1 is a sandboxed macOS menu-bar app distributed here as source. Review the code you build. No security test or signature can guarantee that software is free of defects.

## Authority

| Input | What Igris can do | Boundary |
| --- | --- | --- |
| Typed request or completed voice command | Answer, show a guide, propose a launch, or request a source | A launch requires a separate click. Unsupported apps, arbitrary paths, URLs, hidden controls and arguments cannot become launch targets. |
| Voice draft or interrupted speech | Present editable text | Dictation never enters the command parser. Interrupted commands stay unsubmitted. |
| macOS Services | Open a review editor for up to 64,000 bytes of UTF-8 plain text | No file types, URL handling, automatic replacement, model calls or command execution. The provider rejects the general pasteboard. |
| Chosen window | Read one still with Apple Vision and show matches | The system picker is restricted to single-window mode. There is no screen stream or system audio. |
| OCR, pasted text, and model output | Display plain text, read aloud on request, or copy on request | These inputs are untrusted. The model has no tools and cannot launch apps, approve requests or simulate input. |
| App launch | Verify and open one of 15 fixed system apps | A single-use approval expires after 30 seconds. Editing, switching tasks, leaving Igris before confirming, or clearing revokes it. |

The bundle declares exactly App Sandbox and audio input. It uses Hardened Runtime, links to Apple system libraries, and has no client or server network entitlement. There are no external providers, updater, shell execution, Apple events, Accessibility control, key logging, or background recording. Fixed shortcuts use system hotkey registration. Igris never asks for administrator privileges.

[SystemActions.swift](Sources/Mac/SystemActions.swift) checks the fixed path and the application’s Apple code signature including the expected identifier. A launched app may restore a document, contact a server or use its own permissions. Check the preview before proceeding. After the OS accepts an approved launch, cancelling the Igris UI cannot reverse it.

## Content handling

- **Voice** requires explicit user input. [On-device recognition is mandatory](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition). Initial authorization returns to idle. Recording ends on stop, focus loss, cancellation, or the 20-second limit. Speech recognition is English (US). System language and model assets may need separate installation.
- **Screenshots** are capped at 2,560 pixels on the long edge. The picker requests exclusions for Igris and selected password managers, Keychain Access, and Terminal. On macOS 15.2+ the app also checks the selected window owner. These exclusions are incomplete. A browser or another ordinary window can contain credentials. Never choose sensitive material.
- **Point & clear** is a user action. It looks up geometry for the exact selected window ID and checks the owner, unchanged bounds, age and visibility at the center of the match. A click-through outline lasts at most about 2.5 seconds under normal scheduling. It disappears early if those checks fail. Content can change or scroll within an unchanged frame. The outline is a hint.
- **Text** accepts up to 64,000 UTF-8 bytes when pasted or shared. A source can contain up to 400 nonempty text lines or 400 OCR observations. Only OCR observations have a 500-character limit. A partial source is labeled in the panel. Search can show excerpts. Copy and Read aloud use the visible match when one is selected. OCR can misread text. Masking only catches common phone and email patterns and affects the output alone. Review masked output manually. Copy uses the local host pasteboard for plain text. Other local apps, clipboard managers, and other people within earshot of Read aloud may see or hear the result.
- **AI** uses Apple’s on-device Foundation Models framework when available and enabled. The prompt receives the user’s question or a fixed task, plus a bounded text excerpt when present. It never receives raw audio or pixels. Igris masks common password assignments and key strings before splitting text for a prompt. This heuristic can miss sensitive details. Question excerpts have a 1,500-byte limit. Summaries and writing have a 2,400-byte limit. Local tools operate on the imported text, so their output can include sensitive details. Input can contain malicious instructions. The structural safeguard is a text-only response with no tools. Do not execute instructions from untrusted content. Verify generated information, particularly financial, legal, medical, or safety-related content.
- **Memory** holds one current source, the active request and at most three cached generated answers. Closing, hiding, minimizing, locking via session or screen sleep notifications, replacing a source, ⌘N, or three minutes without interaction clears session data. An idle timeout may also discard unfinished work. Copies are unaffected. Clearing releases app references and cancels work. Remnants may exist in memory, OS diagnostics, swap, backups, or third-party input methods.
- **Persistence** is limited by design to pinned tool IDs, system appearance and the AI preference. Hold-to-talk resets at quit. The app does not save user content or a transcript, and has no analytics SDK. macOS manages permissions, window preferences, caches and diagnostics independently.

## Verification and reporting

[Tools/audit.sh](Tools/audit.sh) checks for accidental new capabilities, secrets and unexpected files in a Git checkout. [Tools/verify.sh](Tools/verify.sh) validates the signature, bundle layout, identity, dependency paths, and exact entitlements on each executable architecture. These checks supplement code review. Building a maliciously modified checkout could still run arbitrary build commands before any check.

Public binary packaging is gated on Developer ID signing, notarization, stapling, and Gatekeeper checks. Do not redistribute a developer build as an approved download. A hash helps detect corruption. Use an independently trusted source to authenticate a release. See [release guidance](docs/RELEASING.md).

Report suspected security bugs privately using GitHub’s **Security → Report a vulnerability** if enabled. Otherwise contact the repository owner privately. Include the version, Mac model family, OS version and minimal synthetic steps. Never attach secrets, private screenshots, actual voice recordings or credentials.
