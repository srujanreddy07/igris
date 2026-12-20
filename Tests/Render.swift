import AppKit
import SwiftUI

@MainActor
enum DesignChecks {
    static func settle(_ session: Session) async throws {
        for _ in 0..<300 {
            if session.work == nil { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CocoaError(.executableRuntimeMismatch)
    }

    static func run() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        #if IGRIS_CONTROL
        let dir = URL(fileURLWithPath: ".build/control-screens", isDirectory: true)
        #else
        let dir = URL(fileURLWithPath: ".build/screens", isDirectory: true)
        #endif
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let session = Session()

        /// Draw only our own view into a bitmap. Never call a screen capture API.
        func render(_ name: String, dark: Bool = false, compact: Bool = false) async throws {
            let normal = compact ? CGSize(width: 630, height: 515) : CGSize(width: 720, height: 578)
            let requestedSize = session.live != nil ? CGSize(width: 594, height: LiveBar.height) :
                session.compact ? CGSize(width: 594, height: session.sizeCode == 2 ? 217 : 98) : normal
            #if IGRIS_CONTROL
            let size = name == "iphone" ? CGSize(width: 484, height: 612) : requestedSize
            #else
            let size = requestedSize
            #endif
            let frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let content = PanelView(session: session).environment(\.colorScheme, dark ? .dark : .light)
            #if IGRIS_CONTROL
            let root = name == "iphone" ? AnyView(PhonePanel(station: PhoneStation())) : AnyView(content)
            let hosted = NSHostingView(rootView: root)
            #else
            let hosted = NSHostingView(rootView: content)
            #endif
            hosted.sizingOptions = []
            hosted.frame = frame
            window.contentView = hosted
            window.setContentSize(size)
            window.alphaValue = 0
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(240))
            if name == "night", let primary = NSScreen.screens.first {
                let top = primary.frame.maxY
                let bounds = CGRect(x: window.frame.minX, y: top - window.frame.maxY,
                                    width: window.frame.width, height: window.frame.height)
                let target = WindowTarget(id: CGWindowID(window.windowNumber),
                                          owner: ProcessInfo.processInfo.processIdentifier,
                                          frame: bounds, captured: .now)
                let box = CGRect(x: 0.2, y: 0.4, width: 0.3, height: 0.1)
                guard let live = target.currentRect(box), abs(live.midX - (window.frame.minX + 0.35 * size.width)) < 1 else {
                    throw NSError(domain: "Test window geometry unavailable", code: 3)
                }
                print("Verified the geometry of the test window.")
            }
            hosted.layoutSubtreeIfNeeded()
            hosted.displayIfNeeded()
            guard let image = hosted.bitmapImageRepForCachingDisplay(in: frame) else { throw CocoaError(.fileReadUnknown) }
            hosted.cacheDisplay(in: frame, to: image)
            guard let png = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: dir.appendingPathComponent(name + ".png"))
            window.close()
            print("Rendered", name)
        }

        #if IGRIS_CONTROL
        try await render("iphone", dark: true)
        #endif
        try await render("home")
        let io = LiveFixture()
        let conversation = io.conversation()
        #if IGRIS_CONTROL
        conversation.directTyping = true
        conversation.setMinutes(15)
        #endif
        session.prepareLive(conversation)
        try await render("live-start", dark: true)
        #if IGRIS_CONTROL
        conversation.permissionRequest = { true }
        conversation.prepareControl = { request in
            ControlReview(label: request.label(for: .chrome) ?? "", confirmation: request.confirmation) { _ in }
        }
        conversation.toggleControls()
        #endif
        conversation.start()
        io.say("What’s fifteen percent of two hundred forty?")
        try await io.wait(conversation, .speaking)
        io.finishReply()
        try await io.wait(conversation, .listening)
        try await render("live", dark: true)
        io.say("Search YouTube for how to make fresh pasta")
        io.finishReply()
        try await io.wait(conversation, .listening)
        try await render("live-search", dark: true)
        #if IGRIS_CONTROL
        io.say("New tab")
        try await io.wait(conversation, .speaking)
        io.finishReply()
        try await io.wait(conversation, .listening)
        try await render("control-preview", dark: true)
        conversation.beginWriting = {
            TypingDestination(label: "PyCharm", unchanged: { true }) { _, _ in }
        }
        io.say("Start typing")
        try await io.wait(conversation, .listening)
        try await render("typing", dark: true)
        #endif
        conversation.stop()
        session.clear()
        session.submit("Open Notes and Calculator")
        try await render("pair", compact: true)
        session.clear()
        session.submit("Search YouTube for fresh pasta in Chrome")
        try await render("web", dark: true, compact: true)
        session.clear()
        try await render("night", dark: true)
        try await render("compact", compact: true)
        session.chooseWindow(sample: true)
        try await settle(session)
        try await render("sample")
        try await render("sample-dark", dark: true, compact: true)
        session.submit("Find boarding")
        try await settle(session)
        session.moveMatch(.previous)
        guard session.focusedMatch != nil else { throw NSError(domain: "No focused match", code: 4) }
        try await render("matches", dark: true, compact: true)
        session.moveMatch(.all)
        try await render("overview")
        session.clear()
        session.submit("Find Aurora")
        session.acceptText(String(repeating: "The agenda has changed. ", count: 120) + "Rehearsal is in Aurora room 912.")
        try await settle(session)
        try await render("long-text", compact: true)
        session.clear()
        session.submit("Find Aurora")
        session.acceptText((1...400).map { "Aurora · Review item \($0)" }.joined(separator: "\n"))
        try await settle(session)
        session.submit("Match 400")
        try await render("last-match", dark: true, compact: true)
        session.clear()
        session.acceptText("Meeting room: Aurora 912\nHost: Mina")
        try await settle(session)
        session.submit("What is the meeting room?")
        try await settle(session)
        try await render("field")
        session.clear()
        session.submit("Open Calculator")
        try await render("preview", dark: true)
        guard session.preview?.plan.singleApp == .calculator else {
            throw NSError(domain: "Preview lost on first focus", code: 1)
        }
        session.clear()
        session.toggleHelp()
        try await render("guide")
        session.clear()
        session.showLibrary()
        try await render("library", dark: true)
        session.clear()
        session.beginText()
        try await render("text", dark: true)
        session.clear()
        session.setCompact(true)
        try await render("bar", dark: true)
        session.submit("15% of 240")
        try await settle(session)
        try await render("bar-result", dark: true)
        session.clear()
        session.setCompact(false)
        session.submit("Show me how to save as PDF")
        try await settle(session)
        try await render("lesson", dark: true)
        session.clear()
        session.submit("Find Export")
        try await render("choose", compact: true)
        guard session.needsWindow else { throw NSError(domain: "Pending query lost on first focus", code: 2) }
    }
}
