# Using Igris

## I closed the window. Where did it go?

Igris lives in the menu bar. Click the helmet, press ⌥⇧Space or open `~/Applications/Igris.app`. If that shortcut was already in use, look at the bottom of the main window for the fallback ⌃⌥I. Right-click the helmet to quit. The Guide switch can follow your Mac’s appearance.

## What do the numbers mean?

**Built in · 0 AI tokens** means a deterministic tool answered. OCR and speech still require computation. **Local AI** means an on-device language-model request was attempted. Where supported, a token count comes from Apple’s session transcript. It can include instructions, input and generated output. It is neither a network charge nor a per-second performance estimate. **Reused** means a matching generated answer for this source was reused. Hover over the label in the full window for timing and source bytes. Choose **Built-ins only** to skip generation.

## Can I change the pinned commands?

Press ⌘K, search for a task and use its pin. Up to three pins appear on Home. New pins go first. Removing the last pin restores defaults. The same library works in the compact bar.

<p align="center"><img src="library.png" width="640" alt="Igris command library with search and pin controls"></p>

## Why did voice stop?

Use ⌘D for a command and ⇧⌘D for a draft. The first tap may request permissions. Tap again after approval. If you denied access, check **System Settings → Privacy & Security → Microphone** and **Speech Recognition** for Igris. Check the selected microphone under Sound. If on-device English speech is unavailable, type your request. Changing focus stops listening. Recording is bounded to 20 seconds. Hold-to-talk works only after setup and must be enabled in Guide each time Igris starts.

## Can I inspect a selection without showing a window?

Select plain text in a supporting app and choose **Services → Inspect with Igris**. Review before accepting. If the action is missing, open the installed app once, check System Settings → Keyboard → Keyboard Shortcuts → Services, then reopen the source app. Some apps do not expose text to Services. You can always paste into **Text**. Finish current work or clear pending requests first.

## The text looks incomplete

Igris accepts up to 64,000 UTF-8 bytes from Text or Services. The counter shows bytes because characters can take more than one byte. Igris keeps the first 400 nonempty lines, trims their edges and replaces hidden controls with spaces. A long paragraph counts as one line. Window recognition has separate limits of 400 observations and 500 characters per observation. **Partial text** or **Partial snapshot** means some content was omitted. Writing tools need a complete source of at most 2,400 UTF-8 bytes. Generative output has a 220-token ceiling and may stop mid-sentence. Try a shorter passage. Use **Show text** to compare recognized content with the original.

## How do I move through matches?

Try **Find boarding** in the sample. The overview shows two results. Press **⌘G** for the first matching line, then press it again to reach the next one. **⇧⌘G** goes back. You can use the arrow buttons or say **Next match**, **Previous match**, **Match 2** or **Show all matches**. The arrows wrap around. Navigation makes no model requests.

A match is a line. **Find** works with pasted text and window snapshots. A long pasted line shows an excerpt around the first hit. Choose **Show text** for the full imported source. When a match is selected, **Copy line** and **Read aloud** use the displayed match. Choose **All** to go back. The overview draws up to 80 outlines. Type **Match 81** or use the arrows to reach later matches. With a real window, **Point & clear** uses the selected line.

<p align="center"><img src="matches.png" width="630" alt="The second of two boarding matches selected with the boarding time highlighted"></p>

## Can I look up a detail without using AI?

Paste two lines such as `Meeting room: Aurora 912` and `Host = Mina`. Choose **Use text**, then ask **What is the meeting room?** or **Who is the host?** Igris can quote a short, unique labeled field directly. If labels conflict, the source was shortened, or a value is unclear, try **Find** to inspect the lines yourself. Auto mode can use the on-device model for unanswered questions.

## Why is Point & clear missing?

Use **Find** on a fresh, single-window snapshot on macOS 15.2 or later. The demo and pasted text have no desktop target. Bring the selected window into view, avoid scrolling, retake the snapshot, and use the control within 30 seconds. A hidden window, changed size, different display layout or unavailable geometry can prevent drawing. The snapshot remains available if location checks fail.

## How do I get hands-free clicking?

This build keeps App Sandbox enabled and guides the user. Ask **Show me how to use Voice Control** for a walkthrough of [Apple’s separate Voice Control feature](https://support.apple.com/guide/mac-help/mh40719/mac). Enabling Voice Control changes system-wide microphone behavior. It is optional.

## I see an Apple verification warning

The current release is source-only. Do not run an unfamiliar prebuilt app, remove quarantine attributes or disable protection. Go back to a trusted source checkout and follow the [build steps](../README.md#build-and-open). If macOS reports malware or damage, stop and investigate using [Apple’s guidance](https://support.apple.com/en-us/102445).

## The build failed

Run `xcode-select -p`, `xcrun swiftc --version` and `xcrun --show-sdk-version`. Use current Apple tools. Build from the directory with `Makefile` and run `make check` to locate the failure. Run tests from a signed-in graphical Mac session. A missing SDK symbol can mean the tools are too old. If installation detects an existing Igris, quit your local copy and use `make update`. An unrelated app with the same name must be moved only after you verify what it is.

## Command index

The library has 50 entries. Several are templates that put a working example in the input field so you can change it before pressing Return.

| Group | Entries |
| --- | --- |
| Get started | Find “Gate” demo, Read a window, Work with text, Dictate a draft, Quick bar, Guide and settings |
| Inspect | Highlight a label, Summarize, Show text |
| Everyday tools | Calculate, Convert units, World clock, Calculate a tip, Mac shortcut lookup |
| Text tools | Extract emails, Extract links, Extract dates and times, Extract prices, Find action items, Count words, Clean up text, Sort lines, Mask contact details, Show key lines |
| Writing | Polish text, Make it shorter, Draft a reply, Explain simply, Make a checklist |
| Mac guides | Take a screenshot, Record my screen, Save as PDF, Preview a file, Find text on a page, Use Voice Control |
| Open app previews | Calculator, Calendar, Clock, Dictionary, Finder, Freeform, Maps, Music, Notes, Preview, Reminders, Safari, System Settings, TextEdit, Weather |

A missing or unverifiable system app will fail to open. Clear the session before starting an unrelated task.
