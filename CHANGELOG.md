# Igris release notes

## 1.1.0

- Browse matching lines with ⌘G, ⇧⌘G, the arrow buttons or spoken requests. Jump to a numbered match and copy, read aloud or point to that line.
- Search long paragraphs and see the words surrounding a match. Choose **Show text** to recover the imported passage. The editor shows how many UTF-8 bytes are in the draft.
- Ask about a short, uniquely labeled field such as a meeting room. Igris quotes it directly without invoking a language model.
- Keep pasted and shared text up to 64,000 bytes and 400 nonempty lines. The 500-character limit now applies only to window recognition.
- Mask common secret assignments before selecting model excerpts. Neighboring text helps preserve answers that cross an excerpt boundary.

Build this source release with `make start`. To replace a previous local build, quit Igris and run `make update`. Both commands run the local checks first.

## 1.0.0

First source release with on-device voice input, single-window text recognition, a text workspace, guided Mac tasks and confirmed previews for supported Apple apps.
