<p align="center">
  <img src="docs/icon.png" width="108" alt="Igris, a violet steel helmet with a crimson plume">
</p>

<h1 align="center">Igris</h1>

<p align="center"><strong>A voice and window assistant that runs on your Mac.</strong><br>
Talk hands-free, switch apps, search the web or ask about a window you choose.</p>

<p align="center">
  <a href="#build-and-open">Build and open</a> ·
  <a href="#first-minute">First minute</a> ·
  <a href="SECURITY.md">Privacy</a> ·
  <a href="docs/RESEARCH.md">Research and measurements</a>
</p>

<p align="center">
  <img src="docs/igris.png" width="720" alt="Igris home screen with a microphone, window and text controls, and three pinned commands">
</p>

Igris uses the Mac’s own speech, text recognition, and optional language model. It has no API keys, web service, analytics, third-party packages, or background server. The **Built-ins only** switch keeps the language model off. Search, calculations, text extraction, and six guided Mac tasks still work.

**Version 2.0.0 is a source release.** Build it on your Mac with Apple’s developer tools. There is no Developer ID–signed, notarized download for this version. Never disable Gatekeeper to run Igris. See [Apple’s guide to opening Mac apps safely](https://support.apple.com/en-us/102445).

## Highlights

| | |
|---|---|
| **On-device AI** | Swift 6 (~4,800 lines) on Apple's Foundation Models (on-device LLM), Vision OCR and Speech. No API keys, network service, analytics or third-party packages |
| **Context budgeting** | Long sources are ranked and trimmed before they reach the model. In the benchmark, a question about a 28,992-byte report sent 1,436 bytes, **95% less text**, and kept the answer. Output is capped at 220 tokens, and the model has no tools |
| **Zero-token fast path** | Built-ins (math, conversions, search, labeled-field lookup, guided steps) are answered by deterministic code in **0.055 ms median**. 1,000 rotating requests made zero model calls |
| **Privacy by design** | App Sandbox, the system window picker (no blanket screen recording), session-only memory that clears after 3 minutes, credential masking before text is split, and an Apple signature check before opening any app |
| **Verified** | `make check` runs the tests, a source audit, bundle and sandbox verification and negative security tests; `make ci` also renders test screens for both architectures. Benchmarks use synthetic data ([measurements](docs/RESEARCH.md)) |

## Build and open

1. Download the source ZIP from GitHub and expand it. Review the source, especially [Makefile](Makefile) and [Tools](Tools), before building.
2. On a Mac without Apple’s free [Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/), run `xcode-select --install` in Terminal and finish the installation. Use a recent Swift 6 toolchain. The tested setup is Swift 6.3.3 with the macOS 26.5 SDK.
3. In Terminal, type `cd ` with a space, drag the extracted folder from Finder into Terminal, then press Return. Run the following command.

```sh
make start
```

This checks the source, runs tests, compiles for your Mac, checks the app’s signature and sandbox permissions, installs it in `~/Applications/Igris.app`, and opens it. The local build has an ad hoc signature. A paid developer account is unnecessary. The installer leaves any existing app untouched.

- **Already installed?** Open Igris in your home Applications folder or click the helmet in the menu bar. Right-click the helmet for Quit.
- **Updating a local build?** Quit Igris and run `make update` from the new source. The previous local build is backed up in `.build/previous.*/`. Reopen Igris. macOS may ask again about voice permissions.
- **Removing it?** Quit Igris and move the app to the Trash. No login item, daemon, or browser extension is installed. You can also remove your downloaded project folder and revoke optional permissions in System Settings.

The deployment target is macOS 14. Some features have newer requirements. Building the source requires a toolchain with the necessary SDK, even when targeting an older system. The project builds for Apple Silicon and Intel. Runtime checks were performed on Apple Silicon.

## First minute

Click **Live** or press **⇧⌘L**. Choose **Start listening**. After the first Microphone and Speech Recognition prompts, choose **Start listening** again. Wait for the red mic and **Listening** before each request.

<p align="center">
  <img src="docs/live.png" width="594" alt="Live voice showing a spoken calculation and its answer">
</p>

- Say **Open Chrome**. The floating bar stays with you as you work. Try **Open Notes and Calculator** or **Open YouTube in Chrome** next.
- Say **Search YouTube for fresh pasta**, check the words on screen and say **Confirm search** within 15 seconds. The browser sends the query to the site. Say **Cancel** to discard it.
- Ask **What’s six times seven?** then **Plus eight**. Try **Time in London** followed by **And Tokyo?**. Use **Take a note** to dictate a draft for review.
- Say **Stop listening** while the mic is on. The **Stop** button also works during speech or processing. **⌥⇧Space** stops and hides Igris.

Live lasts up to three minutes. Nearby voices can open supported apps and sites during that time. Igris pauses the microphone while it responds. Press **Skip** to interrupt a reply or turn off **Speak replies**. For a single command with a launch preview, use the regular mic or type your request.

### Without the microphone

1. Click **Find “Gate”**. Igris reads a fictional boarding pass with Vision and highlights **Gate B12**. The demo needs no microphone or window sharing.
2. Ask **What time is boarding?** Igris quotes the time directly from the ticket. Look for the zero-token label. Then type **Find boarding** and press **⌘G** to move between the two matches.
3. Press **⌘N**, then type **Show me how to save as PDF**. Follow the cards with **Next step** or **Previous**. Read aloud plays the current card.
4. Press **⌘K**, search among 96 commands, then use the pin icon. The three most recent pins fit on Home. Type **Arise** for a greeting.

<p align="center">
  <img src="docs/window.png" width="630" alt="A fictional Igris Air boarding pass with Gate B12 highlighted">
</p>

### Try a real task

| Goal | What to do |
| --- | --- |
| Find a control | Ask `Find Export`, then choose one window in the system picker. Click the snapshot to enlarge it. |
| Browse matches | Press ⌘G or ⇧⌘G. Say `Match 2` to select a line, then use **Read aloud** or **Copy line**. Choose **All** to return to the overview. |
| Locate it on your Mac | Within 30 seconds, choose **Point & clear** on a supported match. The assistant clears the session and outlines the location briefly. You make the click. |
| Inspect text | Paste into **Text**, or select text in a compatible Mac app and choose **Services → Inspect with Igris**. Review it and choose **Use text**. |
| Look up a field | Paste `Meeting room: Aurora 912` in **Text**, choose **Use text**, then ask `What is the meeting room?` Igris can quote a unique labeled field without AI. |
| Extract details | Try `Extract dates`, `Find action items`, `Extract prices`, `Sort lines`, or `Mask contact details`. Verify the result before copying. |
| Write | Dictate a draft with ⇧⌘D, then edit or copy it. With Apple Intelligence, try `Polish text`, `Make it shorter`, or `Draft a reply`. Igris never sends it. |
| Calculate | Try `15% of 240`, `Tip 18% on 45`, `12 miles to km` or `32 F to C`. |
| Get help | Try `Time in Hyderabad`, `Shortcut for screenshot` or `Show me how to use Voice Control`. |
| Open an app | Ask `Open Chrome` or `Switch to Notes`. Igris checks the path and code signature of each app. For typed and single-mic requests, review the preview and click **Open**. |

**Text limits.** Paste or share up to 64,000 UTF-8 bytes. Igris keeps the first 400 nonempty lines. Search shows the surrounding words for long paragraphs. Choose **Show text** to read or copy the entire imported passage. See [what changed in 2.0](CHANGELOG.md).

**Scope.** Igris reads text from a single still image. It cannot interpret every icon or chart. A moved or obscured window can prevent an outline. Scrolling can make a location stale. Select the window again for a fresh view. The standard app has no general mouse, keyboard or Accessibility control over other apps. [Igris Control](docs/CONTROL.md) is a separate optional local build for reviewed browser menu actions and TextEdit insertion. It runs outside App Sandbox.

## Shortcuts

<p align="center">
  <img src="docs/bar.png" width="594" alt="Compact Igris quick bar">
</p>

| Shortcut | Action |
| --- | --- |
| ⌥⇧Space | Show the compact bar from another app, or clear and hide the active panel. If unavailable, Igris tries ⌃⌥I. |
| ⌘G · ⇧⌘G | Move to the next or previous matching line in the full window. |
| ⌘K | Search the command library. Use arrows and Return to select. |
| ⇧⌘B | Switch between the compact bar and full window. |
| ⇧⌘L | Open Live setup. Press ⌘Return to start listening. |
| ⌘D | Start or finish a spoken command. |
| ⇧⌘D | Dictate a draft. Speech goes to the editor. |
| ⌥⇧V | Optional hold-to-talk, enabled in Guide after voice setup. Release to finish. The option resets at quit. |
| ⇧⌘O | Choose a window from the full panel when no source is attached. |
| ⌘/ | Guide and settings, or back from a secondary view. |
| Esc | Cancel active work, back out, clear the current result, or close an empty panel. |
| ⌘N · ⌘Q | Clear the session · Quit Igris. |

## What needs permission?

- **Typing, the demo, and local tools** work without microphone or screen access.
- **Voice** uses Microphone and Speech Recognition after you select a voice action. Granting access alone does not start a recording. Tap again to speak. English (US) recognition must be available on the device. One-shot recording stops after 20 seconds or when focus is lost. Live can resume between requests and across apps while its bar is visible. Each recording is capped at 20 seconds.
- **Apps and sites** use a fixed list of 46 apps and 13 websites. Apps must be installed and pass verification. Websites open in Safari unless you name Chrome. Browsers and launched apps can use the network and keep history.
- **Windows** use [Apple’s content picker](https://developer.apple.com/documentation/screencapturekit/sccontentsharingpicker). Select just the window you want to inspect. Avoid private, authentication, and financial information. The temporary desktop outline requires macOS 15.2 or later.
- **Generated answers** need a compatible Mac with Apple Intelligence enabled, downloaded, and available on macOS 26 or later. Apple’s system software may need to download language assets. AI results and OCR can be wrong. Verify important details.

The app keeps recent answers for the current session only. Closing, hiding, minimizing, sleeping, clearing, or three minutes of inactivity clears the session. The only saved app preferences are pinned tools, theme, and the on-device AI switch. Clipboard copies remain available after clearing. Read the [security model](SECURITY.md) for limits and the [troubleshooting guide](docs/HELP.md) for common fixes.

## Development

| Command | Purpose |
| --- | --- |
| `make check` | Audit, tests, optimized local build, bundle verification and negative security tests. |
| `make ci` | Also build both architectures, render test screens, and rehearse ZIP packaging. |
| `make benchmark` | Measure built-in tools and sample OCR using synthetic inputs. |
| `make source` | Create a source ZIP and SHA-256 file from a clean Git commit. |
| `make control` | Build and test the optional [Igris Control](docs/CONTROL.md) locally without installing it or requesting permissions. |

See [release instructions](docs/RELEASING.md) for GitHub publication and the separate, credential-gated notarization process. [Research notes](docs/RESEARCH.md) explain the design choices, measured performance and verification limits.

## Credits

The name and reserved knight persona are a fan tribute to Igris from *Solo Leveling*. The illustration is drawn in Swift. This independent project has no official affiliation with the series, Apple, OpenAI, or the Freefall project. Parts of the display geometry are adapted from [Freefall](https://github.com/walidboulanouar/freefall). See [NOTICE](NOTICE) and the [MIT license](LICENSE).
