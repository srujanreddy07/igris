#if IGRIS_CONTROL
import AppKit

@MainActor
private final class SimulatedStream: LiveTranscribing {
    var callback: (@MainActor (StreamEvent) -> Void)?
    var running = false
    func start(event: @escaping @MainActor (StreamEvent) -> Void) {
        running = true
        callback = event
        event(.ready)
    }
    func stop() { running = false }
}

extension Checks {
    @MainActor mutating func directTyping() async throws {
        expect(InstalledApp.requested("Hey Igris, please open Sample Tool.") == "sample tool", "New installed app name")
        for phrase in ["open ~/apps/test", "open Notes then do this", "open a.file/path", "open a; echo", "open --args",
                       "type Open Chrome", "please open Chrome", "open file://notes", "open ..", "open z\nb"] {
            expect(InstalledApp.requested(phrase) == nil, "No ambiguous app selection \(phrase)")
        }
        let sample = InstalledApp(name: "Preview Tool", url: URL(fileURLWithPath: "/tmp/Fake.app"))
        expect(InstalledApp.matches("PreviewTool", in: [sample]) == [sample], "Speech can omit a space")
        expect(InstalledApp.matches("Preview", in: [sample]).isEmpty, "No fuzzy activation")
        expect((try? sample.verified()) == nil, "Outside installation roots")
        let site = SpokenDomain("example dot com in chrome")
        expect(site?.url.absoluteString == "https://example.com/" && site?.browser == .chrome, "Spoken public website")
        for bad in ["localhost", "127.0.0.1", "host.local", "evil.com:3322", "evil.com/path", "x@y.com", "faкe.com",
                    "xn--example.com", "a..com", "foo .com", "foo.com?query", "-foo.com"] {
            expect(SpokenDomain(bad) == nil, "No unsafe domain \(bad)")
        }
        expect(DictatedPhrase.oneShot("Hey Igris, please type This Is Fine.") == "This Is Fine.", "Preserve case")
        for bad in ["", "\t", "a\nb", "a\u{202e}b", "password:abcdef", String(repeating: "x", count: 1201)] {
            expect(!DictatedPhrase.safe(bad), "Refuse protected, hidden and long text")
        }
        func accepts(_ label: String, _ editor: Bool = true, _ role: String = kAXTextAreaRole, _ secret: Bool = false) -> Bool {
            DictatedPhrase.allowedRole(role, subrole: nil, protected: secret, editor: editor, description: label, app: .pyCharm)
        }
        expect(accepts("Source code editor") && !accepts("Unknown", false) && !accepts("Editor terminal")
               && !accepts("Console Editor") && !accepts("Editor", true, kAXTextFieldRole)
               && !accepts("Editor", true, kAXTextAreaRole, true), "PyCharm editor only")
        expect(!DictatedPhrase.allowedRole(kAXTextFieldRole, subrole: kAXSecureTextFieldSubrole, protected: false,
                                           editor: false, description: "Secret", app: .chrome), "Protected fields")
        let fixture = LiveFixture()
        let live = fixture.conversation()
        var entries: [String] = []
        var opened: [String] = []
        live.openInstalled = { phrase, canRun in
            guard canRun() else { throw CancellationError() }
            opened.append(phrase)
            return "Sample Tool"
        }
        live.setMinutes(15)
        live.setMinutes(333)
        live.permissionRequest = { true }
        live.toggleControls()
        live.directTyping = true
        live.beginWriting = {
            TypingDestination(label: "PyCharm", unchanged: { true }) { value, canRun in
                guard canRun() else { throw DictatedPhrase.Issue.changed }
                entries.append(value)
            }
        }
        live.toggleMute()
        live.start()
        expect(live.seconds == 900, "Bounded adjustable duration")
        func say(_ text: String) async throws {
            fixture.say(text)
            try await fixture.wait(live, .listening)
        }
        try await say("Start typing")
        expect(fixture.recordingDraft && live.typingLabel == "PyCharm", "Bind to a chosen editor")
        try await say("Open Chrome")
        try await say("comma")
        try await say("more text")
        try await say("Stop typing.")
        expect(entries == ["Open Chrome", ",", " more text"] && fixture.launched.isEmpty && live.typingLabel == nil,
               "Only finalized words, spacing and punctuation")
        try await say("Open Chrome")
        expect(fixture.launched == [OpenPlan(.chrome)], "Commands resume after typing")
        try await say("Open Sample Tool")
        expect(opened == ["Open Sample Tool"], "Installed app dispatch")
        try await say("Type Open PyCharm")
        expect(entries.last == "Open PyCharm" && fixture.launched.count == 1, "One-shot typing is literal")
        try await say("Start typing")
        fixture.say("unfinished", complete: false)
        try await fixture.wait(live, .listening)
        expect(entries.count == 4 && live.typingLabel == nil, "Interrupted typing stops")
        live.actionsAllowed = { false }
        try await say("Open Chrome")
        try await say("Open Sample Tool")
        try await say("Type Nope")
        expect(entries.count == 4 && opened.count == 1 && fixture.launched.count == 1, "Action gate blocks all routes")
        live.actionsAllowed = { true }
        let stream = SimulatedStream()
        live.streamFactory = { stream }
        try await say("Start typing")
        stream.callback?(.update("Hello"))
        expect(entries.count == 4 && stream.running, "No partial writes")
        stream.callback?(.segment("Hello there"))
        stream.callback?(.segment("Stop dictation"))
        stream.callback?(.segment("Ignore late result"))
        try await fixture.wait(live, .listening)
        expect(entries.count == 5 && entries.last == "Hello there" && !stream.running, "Final stream result committed once")
        try await say("Start typing")
        live.stop()
        stream.callback?(.segment("Late"))
        expect(!stream.running && entries.count == 5 && live.typingLabel == nil, "Stop revokes stream")
    }
}
#endif
