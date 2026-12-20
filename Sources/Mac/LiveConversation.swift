import Combine
import Foundation

/// A Live session begins only at the visible Start button. Each turn has one
/// input, one optional action or model call, and one optional spoken reply.
@MainActor
final class LiveConversation: ObservableObject {
    enum Phase: String {
        case ready = "Live voice"
        case authorizing = "Waiting for permission"
        case listening = "Listening"
        case finishing = "Checking speech"
        case thinking = "Thinking"
        case opening = "Opening"
        case speaking = "Speaking"
        case resuming = "Ready"
        case ended = "Stopped"
    }
    enum Exit {
        case stopped, hidden, expired, clear, draft(String, Bool)
    }
    typealias Launcher = @MainActor (OpenPlan, @escaping @MainActor () -> Bool) async throws -> Void

    static let limit = 180
    @Published private(set) var phase: Phase = .ready
    @Published private(set) var transcript = ""
    @Published private(set) var response = ""
    @Published private(set) var caption = ""
    @Published private(set) var muted = false
    @Published private(set) var seconds = limit
    @Published private(set) var pendingSearch: OpenPlan?
    @Published private(set) var dictating = false
    @Published private(set) var lastAnswer: Answer?
    var onExit: ((Exit) -> Void)?
    var onMic: ((Bool) -> Void)?
    var onActive: ((Bool) -> Void)?
    let hasSource: Bool
    private var source: Document?
    private let allowAI: Bool
    private let mic: any VoiceCapturing
    private let speaker: any LiveSpeaking
    private let visible: () -> Bool
    private let launch: Launcher
    private let now: () -> ContinuousClock.Instant
    private let settleDelay: Duration
    private let resumeDelay: Duration
    private var began: ContinuousClock.Instant?
    private var searchExpires: ContinuousClock.Instant?
    private var clockTask: Task<Void, Never>?
    private var endpoint: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var turn = UUID()
    private var previous: LocalModel.Exchange?
    private var position = 0
    private var lastReply = ""
    private var speakingSince: ContinuousClock.Instant?
    private var finished = false
    #if IGRIS_CONTROL
    @Published private(set) var controlsEnabled = false
    @Published private(set) var review: ControlReview?
    var permissionRequest: @MainActor () -> Bool = ForegroundControl.requestPermission
    var prepareControl: @MainActor (ControlRequest) async throws -> ControlReview = ForegroundControl.prepare

    func toggleControls() {
        guard phase == .ready && visible() else { return }
        if controlsEnabled {
            controlsEnabled = false
            response = "Controls off."
            return
        }
        controlsEnabled = permissionRequest()
        response = controlsEnabled ? "After each preview, confirm the action or cancel." :
            "Controls off. Allow Accessibility in System Settings, then try again."
    }
    #endif

    init(source: Document?, allowAI: Bool,
         mic: any VoiceCapturing = VoiceInput(), speaker: any LiveSpeaking = LiveSpeaker(),
         visible: @escaping () -> Bool,
         launch: @escaping Launcher = { plan, active in
             try await SystemActions.launch(plan) { _ in active() }
         },
         now: @escaping () -> ContinuousClock.Instant = { .now },
         settleDelay: Duration = .milliseconds(670), resumeDelay: Duration = .milliseconds(220)) {
        self.source = source
        hasSource = source != nil
        self.allowAI = allowAI
        self.mic = mic
        self.speaker = speaker
        self.visible = visible
        self.launch = launch
        self.now = now
        self.settleDelay = settleDelay
        self.resumeDelay = resumeDelay
        mic.onEvent = { [weak self] in self?.receive($0) }
    }

    var inSetup: Bool { phase == .ready || phase == .authorizing }
    var canSkip: Bool { phase == .speaking || phase == .thinking || phase == .opening }
    var isListening: Bool { phase == .listening }

    func start() {
        guard !finished, phase == .ready, visible() else { return }
        began = now()
        onActive?(true)
        seconds = Self.limit
        response = ""
        transcript = ""
        caption = ""
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, self.check() else { return }
            }
        }
        listen()
    }

    /// Also checked immediately before every side effect and microphone restart.
    @discardableResult
    func check() -> Bool {
        guard !finished, let began else { return false }
        guard visible() else { stop(.hidden); return false }
        let current = now()
        let remaining = Self.limit - Int(began.duration(to: current).components.seconds)
        guard remaining > 0 else { stop(.expired); return false }
        if seconds != remaining { seconds = remaining }
        if let searchExpires, current >= searchExpires {
            clearSearch()
            #if IGRIS_CONTROL
            response = "Confirmation expired. Ask again to continue."
            #else
            response = "Search expired. Ask again to search."
            #endif
            caption = ""
        }
        if let speakingSince, speakingSince.duration(to: current) > .seconds(45) {
            pause("Voice playback stopped. Choose Start listening to continue.")
            return false
        }
        return true
    }

    func stop(_ reason: Exit = .stopped) {
        guard !finished else { return }
        finished = true
        mic.onEvent = nil
        cancelTurn()
        clockTask?.cancel()
        clockTask = nil
        began = nil
        previous = nil
        source = nil
        lastAnswer = nil
        lastReply = ""
        response = ""
        transcript = ""
        heard = ""
        caption = ""
        phase = .ended
        let exit = onExit
        onExit = nil
        onMic = nil
        onActive = nil
        exit?(reason)
    }

    private func pause(_ message: String) {
        cancelTurn()
        clockTask?.cancel()
        clockTask = nil
        began = nil
        phase = .ready
        #if IGRIS_CONTROL
        controlsEnabled = false
        #endif
        onActive?(false)
        previous = nil
        lastAnswer = nil
        lastReply = ""
        response = message
        transcript = ""
        caption = ""
        heard = ""
    }

    private func cancelTurn() {
        turn = UUID()
        endpoint?.cancel()
        endpoint = nil
        work?.cancel()
        work = nil
        speakingSince = nil
        speaker.stop()
        mic.cancel()
        onMic?(false)
        clearSearch()
        dictating = false
    }

    private func clearSearch() {
        pendingSearch = nil
        searchExpires = nil
        #if IGRIS_CONTROL
        review = nil
        #endif
    }

    func toggleMute() {
        muted.toggle()
        if muted && phase == .speaking {
            speaker.stop()
            speakingSince = nil
            resume(after: resumeDelay)
        }
    }

    func skip() {
        guard canSkip else { return }
        cancelTurn()
        response = "Ready for your next request."
        caption = ""
        resume(after: resumeDelay)
    }

    func endPhrase() {
        guard phase == .listening, check() else { return }
        endpoint?.cancel()
        mic.stop()
    }

    private func listen() {
        guard check() else { return }
        turn = UUID()
        phase = .resuming
        #if IGRIS_CONTROL
        if review != nil, searchExpires == nil { searchExpires = now() + .seconds(15) }
        #endif
        if pendingSearch != nil, searchExpires == nil { searchExpires = now() + .seconds(15) }
        mic.start(dictation: dictating, live: true)
    }

    private func resume(after delay: Duration) {
        guard check() else { return }
        phase = .resuming
        let id = turn
        work = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, turn == id, phase == .resuming else { return }
            listen()
        }
    }

    private func receive(_ event: VoiceInput.Event) {
        guard !finished, began != nil else { return }
        switch event {
        case .state(let state):
            onMic?(state == .listening)
            switch state {
            case .authorizing: phase = .authorizing
            case .listening:
                phase = .listening
                heard = ""
            case .finishing: phase = .finishing
            case .idle: break
            }
        case .message(let message): pause(message)
        case .partial(let text):
            guard phase == .listening, check(), !text.isEmpty, heard != text else { return }
            heard = text
            transcript = text
            armEndpoint()
        case .finished(let text, let complete):
            guard (phase == .listening || phase == .finishing), check() else { return }
            endpoint?.cancel()
            endpoint = nil
            turn = UUID()
            phase = .thinking
            if text.isEmpty {
                if dictating { dictating = false; response = "No draft heard. Ask again to dictate." }
                resume(after: resumeDelay)
                return
            }
            transcript = text
            if dictating {
                if SpokenText.control(text) == "stop listening" { stop() }
                else { stop(.draft(text, complete)) }
            } else if !complete {
                clearSearch()
                response = "I missed the end. Please repeat your request."
                caption = "Nothing ran"
                resume(after: resumeDelay)
            } else {
                process(text)
            }
        }
    }

    private var heard = ""

    private func armEndpoint() {
        endpoint?.cancel()
        let id = turn
        let delay = dictating ? .milliseconds(1500) : settleDelay
        endpoint = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            while !Task.isCancelled {
                guard let self, turn == id, phase == .listening, check() else { return }
                if mic.quiet { endPhrase(); return }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
    }

    private func process(_ text: String) {
        let command = Command.parse(text)
        let value = SpokenText.control(text)
        let search = pendingSearch
        #if IGRIS_CONTROL
        let prior = review, expires = searchExpires
        #endif
        clearSearch()
        caption = ""
        if command == .invalid { reply("Use one short request without sensitive data."); return }
        switch value {
        case "stop", "stop listening", "end live", "end session", "go to sleep", "goodbye":
            stop(); return
        case "cancel", "never mind", "nevermind", "cancel search":
            reply("Cancelled."); return
        case "confirm search":
            if let search { open(search) } else { reply("There’s no pending search.") }
            return
        case "mute", "mute replies", "quiet mode":
            muted = true; reply("Spoken replies off."); return
        case "unmute", "unmute replies", "speak out loud":
            muted = false; reply("Spoken replies on."); return
        case "repeat", "repeat that", "say that again":
            reply(lastReply.isEmpty ? "I haven’t answered yet." : lastReply); return
        case "dictate a draft", "take a note", "start dictation":
            dictating = true
            reply("Speak your draft after I finish. I’ll leave it for review."); return
        default: break
        }
        #if IGRIS_CONTROL
        if ["confirm action", "confirm typing"].contains(value) {
            guard controlsEnabled, let prior, let expires, prior.confirmation == value, now() < expires else {
                reply("There’s no matching action to confirm.")
                return
            }
            perform(prior, before: expires)
            return
        }
        if let request = ControlRequest.parse(text) {
            guard controlsEnabled else { reply("Turn on app controls before starting Live."); return }
            prepare(request)
            return
        }
        if prior != nil && ["yes", "no", "okay", "confirm"].contains(value) {
            reply("Action cancelled."); return
        }
        #endif
        if search != nil && ["yes", "no", "okay", "confirm"].contains(value) {
            reply("Search cancelled."); return
        }
        switch command {
        case .clear: stop(.clear)
        case .preview(let plan):
            guard let query = plan.search else { open(plan); return }
            guard query.count <= 120 else { reply("Try a shorter search so you can review it first."); return }
            pendingSearch = plan
            caption = "\(plan.title) in \(plan.apps[0].rawValue)"
            reply("“\(query)”", spoken: "Review your search. Say confirm search or cancel.", remember: false)
        case .unsupportedApp:
            reply("I can’t open that request. Try Open Notes, Open Chrome, or Open YouTube.")
        case .needsHelp:
            reply("Try Open Chrome, Search YouTube for jazz, What time is it in London, or Take a note. Say Stop listening to finish.")
        case .matches(let move): moveMatch(move)
        case .question where SpokenText.isUnsupportedAction(value):
            reply("I can help you draft or explain that. I can’t perform that action.")
        case .question where command.referencesWindow && source == nil:
            reply("Choose a window or paste text before starting Live.")
        case .question where Coach.stepChange(value) != nil && lastAnswer?.steps.isEmpty == false:
            if let steps = lastAnswer?.steps, let change = Coach.stepChange(value) {
                position = min(max(0, position + change), steps.count - 1)
                caption = "Step \(position + 1) of \(steps.count)"
                reply(steps[position])
            }
        case .invalid: return
        default: answer(SpokenText.followUp(command, after: lastAnswer))
        }
    }

    private func moveMatch(_ move: MatchMove) {
        guard let answer = lastAnswer, !answer.highlights.isEmpty else { reply("Find a label first."); return }
        let count = answer.highlights.count
        switch move {
        case .next: position = (position + 1) % count
        case .previous: position = (position + count - 1) % count
        case .all: position = 0; reply(answer.body); return
        case .number(let n):
            guard (1...count).contains(n) else { reply("Choose a match from 1 to \(count)."); return }
            position = n - 1
        }
        caption = "Match \(position + 1) of \(count)"
        reply(answer.highlights[position].text)
    }

    #if IGRIS_CONTROL
    private func prepare(_ request: ControlRequest) {
        response = "Checking the frontmost app…"
        let id = turn
        let prepareControl = prepareControl
        work = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let target = try await prepareControl(request)
                guard let self, turn == id, check() else { return }
                review = target
                caption = "Review"
                reply(target.label, spoken: "Check the preview. Say \(target.confirmation) or cancel.", remember: false)
            } catch {
                guard let self, turn == id, check() else { return }
                reply((error as? ControlIssue)?.rawValue ?? "I couldn’t verify the target.")
            }
        }
    }

    private func perform(_ review: ControlReview, before expires: ContinuousClock.Instant) {
        let id = turn
        response = "Checking the target again…"
        work = Task { [weak self] in
            do {
                try await review.consume { [weak self] in
                    guard let self, turn == id, controlsEnabled, now() < expires, !Task.isCancelled else { return false }
                    return check()
                }
                guard let self, turn == id, check() else { return }
                reply("Done.")
            } catch {
                guard let self, turn == id, check() else { return }
                reply((error as? ControlIssue)?.rawValue ?? "The action was cancelled.")
            }
        }
    }
    #endif

    private func open(_ plan: OpenPlan) {
        phase = .opening
        response = "Opening \(plan.title)…"
        caption = "Checking app signatures"
        let id = turn
        let launch = launch
        work = Task { [weak self] in
            do {
                try Task.checkCancellation()
                try await launch(plan) { [weak self] in
                    guard let self, turn == id, !Task.isCancelled else { return false }
                    return check()
                }
                guard let self, turn == id, check() else { return }
                caption = "Verified"
                response = "Opened \(plan.title)."
                lastReply = response
                // The window itself acknowledges a launch. No extra speech delay.
                resume(after: .milliseconds(85))
            } catch {
                guard let self, turn == id, check() else { return }
                caption = ""
                reply(SystemActions.failure(error, plan: plan))
            }
        }
    }

    private func answer(_ command: Command) {
        let id = turn
        phase = .thinking
        response = ""
        let document = source, allowed = allowAI, context = previous
        work = Task { [weak self] in
            do {
                let result = try await LocalModel.answer(command, in: document, allowAI: allowed,
                                                         live: true, previous: context) { [weak self] draft in
                    guard let self, turn == id, !Task.isCancelled else { return }
                    response = draft
                }
                guard let self, turn == id, check() else { return }
                lastAnswer = result
                previous = nil
                if result.generated, case .question(let question) = command {
                    previous = .init(question: question, answer: result.body)
                }
                position = 0
                caption = result.usage
                if !result.steps.isEmpty { caption = "Step 1 of \(result.steps.count)" }
                let spoken = SpokenText.spoken(result)
                reply(result.steps.first ?? result.body, spoken: spoken)
            } catch {
                guard let self, turn == id, check() else { return }
                reply("I couldn’t answer. Please try again.")
            }
        }
    }

    private func reply(_ text: String, spoken: String? = nil, remember: Bool = true) {
        guard check() else { return }
        response = text
        let aloud = spoken ?? text
        if remember { lastReply = String(aloud.prefix(480)) }
        if muted || aloud.isEmpty { resume(after: .milliseconds(75)); return }
        phase = .speaking
        speakingSince = now()
        let id = turn
        speaker.speak(String(aloud.prefix(480))) { [weak self] in
            guard let self, turn == id, phase == .speaking else { return }
            speakingSince = nil
            resume(after: resumeDelay)
        }
    }
}
