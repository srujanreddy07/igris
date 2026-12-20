# Igris release notes

## 2.0.0

- Start **Live** for a three-minute hands-free conversation across apps. Pause between requests. Use Stop at any time. The microphone pauses while Igris speaks.
- Open up to three verified apps with one request. The list now includes Google Chrome, Microsoft Office apps, WhatsApp and VS Code. Each app must pass its path and signature checks.
- Visit 13 fixed websites in Safari or Chrome. Review the exact search before sharing it with Google, YouTube, GitHub, Google Maps or Wikipedia.
- Ask follow-up questions, calculate with spoken numbers, switch cities, repeat a reply or dictate a draft. The on-device model has no tools.
- Build [Igris Control](docs/CONTROL.md) separately for reviewed browser menu actions and text insertion. The optional build runs outside App Sandbox and requires explicit Accessibility access. The standard build keeps its original entitlements.

## 1.1.0

- Browse matching lines with ⌘G, ⇧⌘G, the arrow buttons or spoken requests. Jump to a numbered match and copy, read aloud or point to that line.
- Search long paragraphs and see the words surrounding a match. Choose **Show text** to recover the imported passage. The editor shows how many UTF-8 bytes are in the draft.
- Ask about a short, uniquely labeled field such as a meeting room. Igris quotes it directly without invoking a language model.
- Keep pasted and shared text up to 64,000 bytes and 400 nonempty lines. The 500-character limit now applies only to window recognition.
- Mask common secret assignments before selecting model excerpts. Neighboring text helps preserve answers that cross an excerpt boundary.

Build this source release with `make start`. To replace a previous local build, quit Igris and run `make update`. Both commands run the local checks first.

## 1.0.0

First source release with on-device voice input, single-window text recognition, a text workspace, guided Mac tasks and confirmed previews for supported Apple apps.
