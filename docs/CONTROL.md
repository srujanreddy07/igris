# Igris Control

Igris Control is an optional, local-only build for specific Mac menu commands and text insertion. The standard Igris app already opens Chrome and other verified apps, visits sites, searches and answers questions. Those features need no Accessibility permission.

**This separate build runs outside App Sandbox.** [Apple Developer Technical Support](https://developer.apple.com/forums/thread/794253) describes the restriction on using Accessibility across apps from a sandboxed process. The system permission gives this app broad control of your Mac. Read the [source](../Control/ForegroundControl.swift) and [security model](../SECURITY.md#optional-igris-control) before deciding to grant it. A local ad hoc build can require new permission after you rebuild it.

## Try the optional build

1. From the source folder, run `make control`. This builds and checks a separate app without installing it or requesting permissions. Use your own reviewed build.
2. Quit standard Igris to free the shortcut. From the project folder run `open ".build/control/Igris Control.app"`.
3. Click **Live**. The bar should say **IGRIS CONTROL**. Click **Enable controls** to request access. Visit **System Settings → Privacy & Security → Accessibility** if macOS asks. Return and click **Enable controls** again. The setting starts off for every session.
4. Choose **Start listening**. If prompted, allow microphone and on-device speech recognition and start again. Re-enable app controls if the setup screen says they are off.
5. Bring a supported app to the front without covering the bar. Say a command, review its exact target, then say the displayed confirmation within 15 seconds. A different request, an interrupted response, an expired timer or stopping Live cancels the pending action.

<p align="center"><img src="control.png" width="594" alt="A synthetic preview for File, New Tab in Google Chrome"></p>

| Frontmost app | Say | Confirm |
| --- | --- | --- |
| Google Chrome or Safari | New tab, New window, Next tab, Previous tab | Confirm action |
| Google Chrome or Safari | Click Back, Click Forward, Zoom in, Zoom out | Confirm action |
| TextEdit | New document | Confirm action |
| TextEdit with one insertion point | Type The rehearsal is at noon | Confirm typing |

Only supported English menu titles are matched. Browser versions, localized menus, sheets and inactive items can make actions unavailable. Typing accepts one short line of up to 100 characters and 240 UTF-8 bytes. It requires a focused TextEdit text area with no selected text. Choose an empty, non-sensitive local document for testing. Inserted text can be autosaved or synced by TextEdit.

Igris Control never tries to guess the position of a button. It cannot click arbitrary web content, submit forms, access terminal windows, enter text into login fields, send messages or make purchases. If a request times out, check the target before repeating it.

## Stop and remove access

Use **Stop** any time. Quit Igris Control, turn off its Accessibility access in System Settings and reopen standard Igris. The optional build is only in the project’s hidden `.build/control` folder. No login item or persistent service is installed.

## Test coverage

The optional build tests use synthetic targets. Real Accessibility access, browser menus, insertion and microphone recognition require a separate interactive test. Check the app and window shown in the preview before confirming. For a cancellation test, request a new tab, switch to another app, then confirm. The operation should be refused.
