import AppKit

/// Synthetic input, deterministic time and a recording launcher. None of the
/// normal tests need mic permission, audible output, real apps or a browser.
@MainActor
final class LiveFixture: VoiceCapturing, LiveSpeaking {
    var onEvent: ((VoiceInput.Event) -> Void)?
    var quiet = true
    var visible = true
    var active = false
    var attempts = 0
    var finishes = 0
    var recordingDraft = false
    var speech = ""
    var callback: (@MainActor () -> Void)?
    var launched: [OpenPlan] = []
    var time = ContinuousClock.now
    var permission = false
    var waitToOpen = false

    func conversation(_ source: Document? = nil) -> LiveConversation {
        LiveConversation(source: source, allowAI: false, mic: self, speaker: self, visible: { self.visible },
            launch: { plan, active in
                if self.waitToOpen { try await Task.sleep(for: .milliseconds(150)) }
                guard active() else { throw CancellationError() }
                self.launched.append(plan)
            }, now: { self.time }, settleDelay: .milliseconds(15), resumeDelay: .milliseconds(5))
    }

    func start(dictation: Bool, live: Bool) {
        attempts += 1
        if permission { onEvent?(.state(.authorizing)); return }
        active = live
        recordingDraft = dictation
        onEvent?(.state(.listening))
    }

    func stop() {
        if active {
            active = false
            finishes += 1
            onEvent?(.state(.finishing))
        }
        callback = nil
    }

    func cancel() {
        active = false
        onEvent?(.state(.idle))
    }

    func say(_ text: String, complete: Bool = true) {
        cancel()
        onEvent?(.finished(text, complete: complete))
    }

    func speak(_ text: String, finished: @escaping @MainActor () -> Void) {
        speech = text
        callback = finished
    }

    func finishReply() {
        let done = callback
        callback = nil
        done?()
    }

    func wait(_ live: LiveConversation, _ target: LiveConversation.Phase) async throws {
        for _ in 0..<250 {
            if live.phase == target { return }
            try await Task.sleep(for: .milliseconds(8))
        }
        throw NSError(domain: "Live test expected \(target.rawValue), got \(live.phase.rawValue).", code: 5)
    }
}

extension LiveFixture {
    /// Muted system synthesis with a fake microphone. Check that a real
    /// delegate callback reliably releases the turn without capturing audio.
    static func silentPlayback() async throws {
        let io = LiveFixture()
        let live = LiveConversation(source: nil, allowAI: false, mic: io, speaker: LiveSpeaker(), visible: { true })
        live.start()
        defer { live.stop() }
        for phrase in ["six times seven", "plus eight"] {
            let starts = io.attempts
            let start = ContinuousClock.now
            io.say(phrase)
            try await io.wait(live, .speaking)
            guard !io.active else { throw CocoaError(.executableRuntimeMismatch) }
            for _ in 0..<600 {
                if live.isListening { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            guard live.isListening && io.active && io.attempts == starts + 1 else {
                throw NSError(domain: "Speech did not finish and rearm once", code: 10)
            }
            print("Muted system reply", live.response, "returned to the fake microphone in", start.duration(to: .now))
        }
    }

    /// Only run explicitly with --launch-calculator or --launch-chrome. Exercise the production
    /// launch path from a simulated final utterance inside App Sandbox.
    static func smokeLaunch(_ target: SupportedApp) async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let io = LiveFixture()
        let live = LiveConversation(source: nil, allowAI: false, mic: io, speaker: io, visible: { true })
        live.start()
        defer { live.stop() }
        guard live.phase == .listening else { throw CocoaError(.executableRuntimeMismatch) }
        let start = ContinuousClock.now
        io.say("Open " + target.rawValue)
        for _ in 0..<500 {
            if live.phase == .speaking { break }
            if live.phase == .listening && live.response == "Opened \(target.rawValue)." {
                let targets = NSRunningApplication.runningApplications(withBundleIdentifier: target.identifier)
                if targets.contains(where: {
                    #if IGRIS_CONTROL
                    $0.isActive && AppAccess.matches($0, target)
                    #else
                    !$0.isTerminated && $0.bundleURL?.path == target.path && $0.isActive
                    #endif
                }) {
                    print("Live activated verified", target.rawValue, "and returned to listening in", start.duration(to: .now))
                    return
                }
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw NSError(domain: "\(target.rawValue) dispatch failed. \(live.response)", code: 9)
    }
}

extension Checks {
    @MainActor
    mutating func conversations() async throws {
        let io = LiveFixture()
        let live = io.conversation()
        let session = Session()
        session.edit("Keep this draft")
        session.prepareLive(live)
        expect(session.live === live && session.sizeCode == 3 && io.attempts == 0, "Live waits for opt-in")
        expect(!session.offerText("replacement"), "A service cannot interrupt Live")
        session.submit("Open Mail")
        expect(session.preview == nil, "No typed action underneath Live")
        io.permission = true
        live.start()
        expect(live.phase == .authorizing && !io.active, "Start can request permission")
        io.onEvent?(.state(.idle))
        io.onEvent?(.message("Grant complete"))
        expect(live.phase == .ready && io.attempts == 1 && !io.active, "A grant waits for another click")
        io.permission = false
        live.start()
        live.start()
        expect(io.attempts == 2 && live.isListening && io.active, "Single active recorder")
        session.lostFocus()
        expect(live.isListening, "Live can follow an app switch while visible")
        io.quiet = false
        io.onEvent?(.partial("Open Chrome"))
        try await Task.sleep(for: .milliseconds(50))
        expect(live.isListening && io.launched.isEmpty, "Sound keeps the turn open")
        io.quiet = true
        io.onEvent?(.partial("Open Chrome and"))
        try await io.wait(live, .finishing)
        expect(io.finishes == 1 && io.launched.isEmpty, "Endpoint waits for final transcript")
        io.say("Open Chrome", complete: false)
        try await io.wait(live, .listening)
        expect(io.launched.isEmpty && live.caption == "Nothing ran", "Interrupted requests stay inert")
        io.say("Open Notes and Calculator")
        io.onEvent?(.finished("Open Mail", complete: true))
        try await io.wait(live, .listening)
        expect(io.launched.count == 1 && io.launched.first?.apps == [.notes, .calculator], "Complete group runs once")
        io.say("Open GitHub in Chrome")
        try await io.wait(live, .listening)
        expect(io.launched.last?.web?.site == .github && io.launched.last?.web?.browser == .chrome, "Exact web target")
        io.say("Open Notes and Terminal")
        expect(io.launched.count == 2 && !io.active && live.phase == .speaking, "Reject unsafe groups")
        io.finishReply()
        try await io.wait(live, .listening)
        io.say("What's six times seven?")
        try await io.wait(live, .speaking)
        expect(io.speech == "42" && !io.active && live.lastAnswer?.modelAttempts == 0, "Spoken math with mic off")
        io.onEvent?(.finished("Open Mail", complete: true))
        expect(io.launched.count == 2, "Ignore a transcript while speaking")
        io.finishReply()
        try await io.wait(live, .listening)
        io.say("plus eight")
        try await io.wait(live, .speaking)
        expect(io.speech == "50", "Calculate a follow-up")
        let stale = io.callback
        live.skip()
        try await io.wait(live, .listening)
        let starts = io.attempts
        stale?()
        expect(starts == io.attempts && live.isListening, "No duplicate restart from an old speech callback")
        io.say("Time in London")
        try await io.wait(live, .speaking)
        expect(io.speech.contains("London"), "Speak clock city")
        io.finishReply()
        try await io.wait(live, .listening)
        io.say("And Tokyo?")
        try await io.wait(live, .speaking)
        expect(io.speech.contains("Tokyo") && live.lastAnswer?.modelAttempts == 0, "Clock follow-up without AI")
        live.toggleMute()
        try await io.wait(live, .listening)
        expect(live.muted && io.callback == nil, "Mute interrupts speech")
        io.say("Search YouTube for jazz")
        try await io.wait(live, .listening)
        expect(live.pendingSearch?.search == "jazz" && io.launched.count == 2, "Preview search before sharing")
        io.say("Yes")
        try await io.wait(live, .listening)
        expect(live.pendingSearch == nil && io.launched.count == 2, "Generic yes cannot confirm")
        io.say("Search for a telescope")
        try await io.wait(live, .listening)
        io.time += .seconds(15)
        io.say("Confirm search")
        try await io.wait(live, .listening)
        expect(io.launched.count == 2, "Expire at 15 seconds even between clock ticks")
        io.say("Search for jazz on YouTube")
        try await io.wait(live, .listening)
        io.say("Confirm search")
        try await io.wait(live, .listening)
        expect(io.launched.count == 3 && io.launched.last?.search == "jazz" && io.launched.last?.web?.site == .youtube,
               "Exact confirmation sends one bounded query")
        io.say("Confirm search")
        try await io.wait(live, .listening)
        expect(io.launched.count == 3, "No replay")
        io.say("Search for news")
        try await io.wait(live, .listening)
        io.say("Confirm search", complete: false)
        try await io.wait(live, .listening)
        expect(io.launched.count == 3 && live.pendingSearch == nil, "An interrupted confirmation expires")
        io.say("Send my email")
        try await io.wait(live, .listening)
        expect(live.response.contains("can’t perform") && io.launched.count == 3, "Unavailable action is explicit")
        io.say("Stop listening")
        expect(!io.active && session.live == nil && session.input == "Keep this draft", "Spoken stop preserves typed input")
        expect(live.transcript.isEmpty && live.lastAnswer == nil && live.response.isEmpty, "End clears turn data")
        let count = io.attempts
        live.start()
        expect(count == io.attempts, "No restart after Stop")
        session.clear()

        let dictation = io.conversation()
        session.prepareLive(dictation)
        dictation.start()
        io.say("Take a note")
        io.finishReply()
        try await io.wait(dictation, .listening)
        expect(io.recordingDraft, "Dictation mode is explicit")
        io.say("Open Mail")
        expect(session.offeredText == "Open Mail" && session.writing && session.dictating && session.preview == nil,
               "A live draft never runs")
        session.clear()

        let material = Document(plainText: "Open Notes\nGate A\nGate B")
        let docs = io.conversation(material)
        docs.start()
        io.say("Read this")
        try await io.wait(docs, .speaking)
        expect(io.speech.contains("Open Notes") && io.launched.count == 3, "Source content is inert")
        io.finishReply()
        try await io.wait(docs, .listening)
        io.say("Find Gate")
        try await io.wait(docs, .speaking)
        io.finishReply()
        try await io.wait(docs, .listening)
        io.say("Match two")
        expect(io.speech == "Gate B", "Navigate source matches by voice")
        io.finishReply()
        try await io.wait(docs, .listening)
        io.say("Show me how to save as PDF")
        try await io.wait(docs, .speaking)
        io.finishReply()
        try await io.wait(docs, .listening)
        io.say("next step")
        expect(io.speech == Coach.Topic.pdf.lines[1], "Follow guide steps")
        let late = io.callback
        docs.stop()
        late?()
        try await Task.sleep(for: .milliseconds(30))
        expect(!io.active && docs.phase == .ended, "A late reply cannot record again")

        let timed = io.conversation()
        session.prepareLive(timed)
        timed.start()
        io.time += .seconds(180)
        io.say("Open Notes")
        expect(!io.active && session.live == nil && io.launched.count == 3, "Time limit blocks late commands")
        let hidden = io.conversation()
        session.prepareLive(hidden)
        hidden.start()
        io.waitToOpen = true
        io.say("Open Notes")
        try await Task.sleep(for: .milliseconds(30))
        io.visible = false
        try await io.wait(hidden, .ended)
        expect(io.launched.count == 3 && !io.active && !session.hasData, "Visibility rechecked before dispatch")
        io.visible = true
        let cancelled = io.conversation()
        session.prepareLive(cancelled)
        cancelled.start()
        io.say("Open Chrome")
        session.clear()
        try await Task.sleep(for: .milliseconds(170))
        expect(io.launched.count == 3 && !io.active, "Clear cancels pending dispatch")
        let noAudio = io.conversation()
        noAudio.start()
        io.say("")
        try await io.wait(noAudio, .listening)
        expect(io.active && io.launched.count == 3, "An empty listen window can roll over")
        noAudio.stop()
        let blocked = LiveFixture()
        blocked.visible = false
        let invisible = blocked.conversation()
        invisible.start()
        expect(blocked.attempts == 0, "Never begin recording behind a hidden panel")
        invisible.stop()
    }
}
