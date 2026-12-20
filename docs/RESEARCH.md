# How Igris was designed and measured

The design goal was to make common questions and guided tasks fast on a Mac with 8 GB of memory while keeping the user in control of external actions. These are design comparisons based on documentation. There was no controlled head-to-head performance test of Skydive or Freefall.

## What informed the design

| Source | Observation | Igris decision |
| --- | --- | --- |
| [Freefall at the reviewed revision](https://github.com/walidboulanouar/freefall/tree/2a563a4d4ed8cb9bc462d7e97de3753e4363d534) | Desktop actions, screen and voice streams, a planner, model choices and safety checks. Its Mac installation notes describe an unsigned release. | Reuse portions of its MIT-licensed display geometry. Use one native Swift app, one user-selected still, and locally checked commands. Keep release verification separate from the development build. |
| [OpenAI Skydive](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows) and [product overview](https://openai.com/index/meet-skydive/) | Compact voice or keyboard access, on-screen teaching, and supervised interaction. | Provide a floating Live bar, spoken follow-ups, interruptible answers, guided steps and a short-lived highlight. Limit direct actions to verified launches and fixed sites in the sandboxed build. |
| [Handy](https://github.com/cjpais/Handy) and [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) | Local dictation and shortcuts reduce the effort to start a task. | Offer separate commands and drafts, an optional held chord, and a fallback if the primary chord is occupied. Use Carbon hotkey registration without a key monitor. |
| [Open Skydive](https://github.com/Valen-Team/open-skydive) | A practice area can demonstrate value before access to a private desktop. | Use a synthetic boarding pass rendered with Core Text. Run the actual Vision recognizer and allow follow-up questions. |
| [TipTour](https://github.com/milind-soni/tiptour-macos) | OCR labels can anchor a voice request to something visible. | Match labels on-device, retain the bounding boxes and verify window geometry before showing a marker. |
| [Runse](https://github.com/madeye/runse-mac), [QRMe](https://github.com/nvk/qrme) and [Copy as Markdown](https://github.com/saintpete/copy-as-markdown) | macOS Services provide direct access to selected content. | Accept only plain text through a review step. Extract or rewrite without reading the general clipboard or replacing the selection automatically. |

Only the documented Freefall portions were adapted. The other projects informed feature choices. None of their libraries, models, installers, keys, speech samples or artwork ship with Igris.

## Why the boundaries matter

- [Apple’s content picker](https://developer.apple.com/documentation/screencapturekit/sccontentsharingpicker) lets the user choose a window. [Targeted WindowServer metadata](https://developer.apple.com/documentation/coregraphics/cgwindowlistcreatedescriptionfromarray(_:)) helps reject a closed, moved or resized target before drawing. A still cannot detect all subsequent changes.
- [Apple Developer Technical Support](https://developer.apple.com/forums/thread/794253) explains the incompatibility of general cross-app Accessibility control with App Sandbox. The standard build provides an outline, a step reader, a text Service and verified launches. [Igris Control](CONTROL.md) is a separate, optional local build with explicitly confirmed menu commands and TextEdit insertion.
- [Apple’s speech setting](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition) requires on-device recognition. When unavailable, keyboard input stays usable. Live ends each [buffer request](https://developer.apple.com/documentation/speech/sfspeechaudiobufferrecognitionrequest) after a stable transcript and a quiet interval. A final result is required to dispatch a command. A short pause after playback helps keep synthesized speech out of the next recording.
- [Apple’s Services guide](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/SysServices/Articles/providing.html) explains the selection handoff. Igris declares input only and treats incoming words as inert text.
- [Apple’s model context guidance](https://developer.apple.com/documentation/foundationmodels/managing-the-context-window) informs the context budget. Generated answers receive at most 1,500 source bytes for questions or 2,400 for summaries and writing. Instructions and a question are separate. Output is capped at 220 tokens, with a 110-token ceiling for ordinary Live replies. Only the previous generated exchange, bounded to 700 bytes, is available for Live follow-ups without a source. The model has no tools. A fresh session is used per uncached question.
- [Apple’s Gatekeeper guidance](https://support.apple.com/en-us/102445) distinguishes an unknown developer warning from malware or tampering alerts. Without the original warning text we cannot diagnose which alert appeared. No installer disables these protections.

## Measurements for Igris 2.0.0

Test host was an Apple M2 Mac with 8 GB RAM, macOS 26.5.1, Swift 6.3.3 and the macOS 26.5 SDK. Run `make benchmark` for an optimized local rerun. The benchmark uses entirely synthetic data, performs a warm-up for each group and checks every result. Timings below are a single run and will vary with hardware, thermal conditions and system load.

| Workload | Timed samples | Median | 95th percentile |
| --- | ---: | ---: | ---: |
| Parse and plan one of seven app or web commands | 1,000 | 0.021 ms | 0.029 ms |
| Parse and answer one of eight rotating built-ins | 1,000 | 0.056 ms | 0.083 ms |
| Search 351 report lines | 250 | 0.978 ms | 1.041 ms |
| Parse and quote a labeled field | 250 | 0.054 ms | 0.059 ms |
| Import a long paragraph, find a room and extract an email | 50 | 10.750 ms | 11.031 ms |
| Select question excerpts from the long paragraph | 50 | 9.220 ms | 9.404 ms |
| Recognize a 1,200 × 720 boarding pass with Vision | 12 | 109.459 ms | 114.345 ms |

The app planning benchmark excludes speech recognition, signature checks, dispatch and application startup. A separate sandboxed test injected a completed “Open Chrome” transcript, brought an existing verified Chrome window to the front and returned to the listening state in 0.241 seconds on this machine. This single observation includes validation and dispatch. It excludes audio processing and cannot predict cold launches. Initial validation of a large app can take seconds.

First OCR in the benchmark process took 494.815 ms. Timings exclude window selection, microphone input, rendering and user interaction. The 12-sample OCR p95 is the slowest timed sample. All 1,000 rotating requests and the 250 labeled field lookups finished with zero model calls.

The synthetic report contained 28,992 UTF-8 bytes. Igris selected 1,436 bytes for a question, retaining the detail from the last line, and 2,371 bytes for a summary. The single-paragraph fixture contained 62,554 bytes. The question excerpt used 304 bytes and retained the room number near the end. Actual tokens depend on the model and text.

For long sources, Igris masks common credential assignments before splitting the text. The highest-ranked excerpt can include its immediate neighbors from the same paragraph. This keeps a label and value together when the split falls between them. The tests cover this boundary, multibyte text, a value on the next line, and questions with the on-device model enabled and disabled.

A test caught a false ambiguity between the heading “BOARDING PASS” and the boarding time. Before the fix, that question used 161 on-device transcript tokens in one run. Requiring a time on the matching line answered it directly with zero new model tokens. If two plausible times remain, the deterministic path abstains. The model-enabled test also verified one request for a new question, no new request on an identical repeat, and invalidation when the source changed.

## Verification scope

`make ci` runs local tests, a sandboxed test binary, negative release and entitlement checks, both CPU builds, synthetic UI renders and a temporary ZIP round trip. `bash Tools/sandbox-test.sh --model` adds model tests when available. Default tests do not record audio, request a user’s actual windows or open a target app. The optional launch tests in [the release guide](RELEASING.md) use simulated final speech and real app activation. The separate control tests use simulated targets. A test window validates the geometry lookup. A private scratch pasteboard validates the Services handler. The visual tests draw SwiftUI views into bitmaps without capturing the desktop.

Actual microphone input, OS permission decisions, real Accessibility operations, cross-app Services, real selected windows, Intel hardware and signed public distribution need separate manual acceptance checks. See [release instructions](RELEASING.md).
