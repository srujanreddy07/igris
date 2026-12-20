import AppKit
import AVFoundation
import Combine

@MainActor
final class Session: ObservableObject {
    enum Work: String {
        case choosing = "Choose one window in the macOS picker"
        case reading = "Reading text on this Mac…"
        case thinking = "Working on this Mac…"
        case launching = "Verifying app signatures…"
    }
    @Published private(set) var textSource: Document?
    @Published private(set) var draft = ""
    @Published private(set) var aiEnabled = !Preferences.builtInsOnly
    @Published var followSystem = Preferences.systemTheme {
        didSet { Preferences.systemTheme = followSystem }
    }
    @Published private(set) var pinned: [String] = Preferences.pinned.isEmpty ? Catalog.defaults : Preferences.pinned
    @Published var library = false
    @Published private(set) var writing = false
    @Published private(set) var offeredText: String?
    @Published private(set) var dictating = false
    @Published private(set) var compact = false
    @Published private(set) var live: LiveConversation?
    var liveVisible: (() -> Bool)?
    var hideLive: (() -> Void)?
    @Published private(set) var input = ""
    @Published private(set) var answer: Answer? {
        didSet {
            stepIndex = 0
            matchIndex = nil
            if let answer, !answer.steps.isEmpty { setCompact(false) }
        }
    }
    @Published private(set) var stepIndex = 0
    @Published private(set) var matchIndex: Int?
    var focusedMatch: Line? {
        guard let matchIndex, let lines = answer?.highlights, lines.indices.contains(matchIndex) else { return nil }
        return lines[matchIndex]
    }
    var resultText: String? { focusedMatch?.text ?? answer?.body }
    var spokenText: String? {
        guard let answer else { return nil }
        return answer.steps.indices.contains(stepIndex) ? answer.steps[stepIndex] : resultText
    }
    var canBrowseMatches: Bool {
        guard let answer, answer.highlights.count > 1 else { return false }
        return snapshot != nil || answer.searchTerm != nil
    }
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var preview: LaunchApproval.Preview?
    @Published private(set) var work: Work?
    @Published private(set) var message = ""
    @Published private(set) var speaking = false
    private var speechTimer: Task<Void, Never>?
    @Published private(set) var help = false
    @Published private(set) var voiceState = VoiceInput.State.idle
    @Published private(set) var needsWindow = false
    @Published private(set) var focus = UUID()
    @Published var shortcut = "⌥⇧Space"

    private var recent: [(Command, Answer)] = []
    private var pending: Command?
    private var approval = LaunchApproval()
    private let clock = ContinuousClock.now
    private var now: Duration { clock.duration(to: .now) }
    private let voice = VoiceInput()
    private var task: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var idleTimer: Task<Void, Never>?
    private var operation = UUID()
    private var picker: WindowPicker?
    private var speaker: AVSpeechSynthesizer?
    var bringForward: (() -> Void)?
    var pointOut: ((WindowTarget, CGRect) -> Bool)?
    var clearEdits: (() -> Void)?
    var layoutChanged: (() -> Void)?
    var configureTalk: ((Bool) -> Bool)?
    var microphoneChanged: ((Bool) -> Void)?
    @Published private(set) var holdEnabled = false
    private var holding = false
    var source: Document? { snapshot?.document ?? textSource }
    var canInterrupt: Bool { work == .thinking && voiceState == .idle }
    var sizeCode: Int { live != nil ? 3 : !compact ? 0 : (answer != nil || !draft.isEmpty ? 2 : 1) }

    var busy: Bool { live != nil || work != nil || voiceState != .idle }
    var home: Bool { !help && !library && !writing && answer == nil && source == nil && preview == nil && work == nil }
    var hasData: Bool { !home || !input.isEmpty || !message.isEmpty || busy }

    init() {
        voice.onEvent = { [weak self] event in self?.voiceEvent(event) }
    }

    func edit(_ value: String) {
        guard value != input else { return }
        if canInterrupt { cancel() }
        guard !busy else { return }
        if needsWindow { answer = nil }
        if preview != nil { revoke() }
        input = String(value.prefix(Command.maximumBytes + 1))
        pending = nil
        needsWindow = false
        message = ""
        armTimeout()
    }

    func requestFocus() { focus = UUID() }

    /// Changing tasks revokes previous approvals and any held picker callback.
    private func resetWork() {
        if let active = live {
            live = nil
            active.stop()
            layoutChanged?()
        }
        operation = UUID()
        task?.cancel()
        task = nil
        draft = ""
        work = nil
        library = false
        writing = false
        offeredText = nil
        dictating = false
        picker?.cancel()
        picker = nil
        pending = nil
        needsWindow = false
        voice.cancel()
        holding = false
        stopSpeaking()
        revoke()
        help = false
        message = ""
    }

    func clear() {
        resetWork()
        idleTimer?.cancel()
        idleTimer = nil
        snapshot = nil
        textSource = nil
        recent.removeAll()
        input = ""
        answer = nil
        clearEdits?()
        requestFocus()
    }

    func cancel() {
        let hadVoice = voiceState != .idle
        resetWork()
        if hadVoice { input = "" }
        requestFocus()
    }

    func setCompact(_ enabled: Bool) {
        guard live == nil, compact != enabled, !enabled || (!writing && !library && !help && preview == nil) else { return }
        compact = enabled
        layoutChanged?()
        requestFocus()
    }

    func setAI(_ enabled: Bool) {
        if canInterrupt { cancel() }
        aiEnabled = enabled
        Preferences.builtInsOnly = !enabled
        recent.removeAll()
    }

    func togglePin(_ item: CatalogItem) {
        if pinned.contains(item.id) {
            pinned.removeAll { $0 == item.id }
            if pinned.isEmpty { pinned = Catalog.defaults }
        } else {
            pinned = Array(([item.id] + pinned).prefix(3))
        }
        Preferences.pinned = pinned
    }

    func resetPins() {
        pinned = Catalog.defaults
        Preferences.pinned = pinned
    }

    func perform(_ item: CatalogItem) {
        library = false
        switch item.action {
        case .help: toggleHelp()
        case .window: chooseWindow()
        case .demo: chooseWindow(sample: true)
        case .text: beginText()
        case .dictate: toggleVoice(dictate: true)
        case .live: prepareLive()
        case .compact: setCompact(true)
        case .request(let text): submit(text)
        case .template(let text): edit(text); requestFocus()
        }
    }

    func showLibrary() {
        guard !busy, !writing else { return }
        if library { library = false; requestFocus(); return }
        if needsWindow { answer = nil }
        cancel()
        setCompact(false)
        library = true
        armTimeout()
    }

    func offerText(_ value: String) -> Bool {
        guard !busy, !writing, preview == nil, pending == nil, input.isEmpty,
              value.utf8.count <= Document.maximumTextBytes, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        stopSpeaking()
        offeredText = value
        beginText()
        bringForward?()
        return true
    }

    func copyDraft(_ text: String) {
        guard writing, !text.isEmpty, text.utf8.count <= Document.maximumTextBytes else { return }
        message = SystemActions.copy(text) ? "Copied the draft to this Mac." : "Couldn’t copy this draft."
        armTimeout()
    }

    func endText() {
        dictating = false
        offeredText = nil
        writing = false
        message = ""
        clearEdits?()
        requestFocus()
    }

    func activity() { armTimeout() }

    func beginText() {
        guard !busy else { return }
        revoke()
        library = false
        help = false
        setCompact(false)
        writing = true
        armTimeout()
    }

    func acceptText(_ value: String) {
        guard let document = Document(plainText: value) else { message = "Enter up to 64 KB."; return }
        guard !document.lines.isEmpty else {
            message = "Enter some readable text."
            return
        }
        let command: Command
        if offeredText != nil {
            command = .read
        } else if let pending {
            command = pending
        } else {
            let request = Command.parse(input)
            switch request {
            case .question, .find, .textTool, .writing:
                command = request
            case .summarize: command = .summarize
            default: command = .read
            }
        }
        clear()
        textSource = document
        armTimeout()
        respond(command)
    }

    func toggleHelp() {
        guard live == nil else { return }
        setCompact(false)
        if help { help = false; requestFocus(); return }
        if needsWindow { answer = nil }
        cancel()
        help = true
        armTimeout()
    }

    func prepareLive(_ controller: LiveConversation? = nil) {
        guard !busy, !writing, preview == nil else { return }
        resetWork()
        let conversation = controller ?? LiveConversation(source: source, allowAI: aiEnabled, visible: { [weak self] in
            self?.live != nil && self?.liveVisible?() == true
        })
        #if IGRIS_CONTROL
        if controller == nil {
            conversation.configureDesktop()
            conversation.actionsAllowed = { DesktopGate.unlocked }
        }
        #endif
        conversation.onMic = { [weak self] active in self?.microphoneChanged?(active) }
        conversation.onActive = { [weak self] active in
            if active { self?.idleTimer?.cancel() } else { self?.armTimeout() }
        }
        conversation.onExit = { [weak self, weak conversation] reason in
            guard let self, let conversation, live === conversation else { return }
            live = nil
            layoutChanged?()
            switch reason {
            case .stopped:
                message = "Live ended. The microphone is off."
                armTimeout()
                requestFocus()
            case .clear: clear()
            case .expired, .hidden: clear(); hideLive?()
            case .draft(let value, let complete):
                finishVoice(value, complete: complete, asDraft: true)
                bringForward?()
            }
        }
        live = conversation
        layoutChanged?()
        armTimeout()
    }

    func lostFocus() {
        stopSpeaking()
        if voiceState == .listening || voiceState == .finishing {
            voice.cancel()
            dictating = false
            input = ""
        }
        if preview != nil { revoke() }
    }

    private func armTimeout() {
        idleTimer?.cancel()
        idleTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(180)) } catch { return }
            self?.clear()
        }
    }

    func moveMatch(_ move: MatchMove) {
        guard canBrowseMatches, !busy, !help, !writing, !library, let count = answer?.highlights.count else { return }
        stopSpeaking()
        armTimeout()
        setCompact(false)
        message = ""
        switch move {
        case .next: matchIndex = ((matchIndex ?? -1) + 1) % count
        case .previous: matchIndex = ((matchIndex ?? 0) + count - 1) % count
        case .all: matchIndex = nil
        case .number(let number):
            guard (1...count).contains(number) else {
                message = "Choose a match from 1 to \(count)."
                requestFocus()
                return
            }
            matchIndex = number - 1
        }
        requestFocus()
    }

    func changeStep(_ delta: Int) {
        guard let steps = answer?.steps, !steps.isEmpty, !busy, (-1...1).contains(delta) else { return }
        stopSpeaking()
        armTimeout()
        message = ""
        stepIndex = max(0, min(steps.count - 1, stepIndex + delta))
        requestFocus()
    }

    func submit(_ request: String? = nil) {
        if canInterrupt { cancel() }
        guard !busy else { return }
        let command = Command.parse(request ?? input)
        if case .matches(let move) = command, canBrowseMatches {
            input = ""
            moveMatch(move)
            return
        }
        if case .matches = command, answer?.highlights.count == 1 {
            input = ""
            message = "There’s only one matching line."
            armTimeout()
            requestFocus()
            return
        }
        if case .question(let text) = command, let step = Coach.stepChange(text), answer?.steps.isEmpty == false {
            input = ""
            changeStep(step)
            return
        }
        resetWork()
        armTimeout()
        input = ""
        answer = nil
        switch command {
        case .matches:
            answer = Answer(title: "Find a label first", body: "Try “Find Export”. When several lines match, use ⌘G or say “Next match”.")
        case .clear: clear()
        case .invalid:
            message = "Use one short line without hidden characters."
        case .needsHelp: setCompact(false); help = true
        case .preview(let plan): propose(plan)
        case .unsupportedApp:
            answer = Answer(title: "I can’t open that request",
                            body: "Try “Open Chrome”, “Open Notes and Calculator” or “Open YouTube”. Every target must be supported.",
                            note: "Choose Guide to see the full list.")
        case .read, .find, .summarize, .textTool, .writing:
            requireWindow(command)
        case .question where command.referencesWindow: requireWindow(command)
        default: respond(command)
        }
    }

    private func requireWindow(_ command: Command) {
        if source != nil { respond(command); return }
        setCompact(false)
        pending = command
        needsWindow = true
        answer = Answer(title: "What should I inspect?",
                        body: "Choose one window for a single snapshot, or paste text for me to inspect.",
                        note: "Avoid private documents, passwords and codes.")
    }

    private func propose(_ plan: OpenPlan) {
        setCompact(false)
        let candidate = approval.propose(plan, now: now)
        preview = candidate
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard let self, preview == candidate else { return }
            revoke()
            message = "Approval expired. Ask again to reopen the preview."
        }
    }

    private func revoke() {
        timer?.cancel()
        timer = nil
        approval.cancel()
        preview = nil
    }

    /// Only the separate confirmation button calls this function.
    func approve(_ candidate: LaunchApproval.Preview) {
        guard NSApp.isActive, preview == candidate,
              let plan = approval.take(candidate, now: now) else { revoke(); return }
        resetWork()
        let id = operation
        work = .launching
        task = Task { [weak self] in
            do {
                try await SystemActions.launch(plan) { [weak self] first in
                    self?.operation == id && (!first || NSApp.isActive)
                }
                guard let self, operation == id else { return }
                work = nil
                message = "Opened \(plan.title)."
            } catch {
                guard let self, operation == id else { return }
                work = nil
                message = SystemActions.failure(error, plan: plan)
            }
        }
    }

    func chooseWindow(sample: Bool = false) {
        guard !busy else { return }
        setCompact(false)
        let typed = Command.parse(input)
        let request: Command
        switch typed {
        case .question, .find, .summarize, .read, .textTool, .writing: request = typed
        default: request = pending ?? .read
        }
        clear()
        armTimeout()
        let id = operation
        work = sample ? .reading : .choosing
        task = Task { [weak self] in
            guard let self, operation == id else { return }
            do {
                let image: CGImage
                var target: WindowTarget?
                if sample {
                    image = Sample.boardingPass()
                } else {
                    let picker = WindowPicker()
                    self.picker = picker
                    image = try await picker.capture()
                    target = picker.target
                    guard operation == id else { return }
                    self.picker = nil
                    bringForward?()
                }
                work = .reading
                let capture = try await Snapshot.recognize(image, sample: sample, target: target)
                guard operation == id else { return }
                snapshot = capture
                armTimeout()
                respond(sample ? .find("Gate") : request)
            } catch {
                guard operation == id else { return }
                self.picker = nil
                work = nil
                if !sample { bringForward?() }
                switch error {
                case is CancellationError: message = "Window selection cancelled."
                case CaptureError.noText: message = "No readable text found. Try a larger window."
                case CaptureError.wrongTarget: message = "Choose one supported window with visible text."
                default: message = "Couldn’t read this window. Try another window or the sample."
                }
                requestFocus()
            }
        }
    }

    private func respond(_ command: Command) {
        let document = source
        let id = operation
        let start = ContinuousClock.now
        let allowed = aiEnabled
        if var hit = recent.first(where: { $0.0 == command })?.1, allowed {
            hit.reused = true
            hit.modelAttempts = 0
            hit.elapsedMS = 0
            answer = hit
            work = nil
            requestFocus()
            return
        }
        work = .thinking
        task = Task { [weak self] in
            do {
                var result = try await LocalModel.answer(command, in: document, allowAI: allowed) { [weak self] text in
                    guard let self, operation == id else { return }
                    draft = text
                }
                guard let self, operation == id, !Task.isCancelled else { return }
                let timing = start.duration(to: .now).components
                result.elapsedMS = Int(timing.seconds) * 1000 + Int(timing.attoseconds / 1_000_000_000_000_000)
                if result.generated {
                    recent.insert((command, result), at: 0)
                    recent = Array(recent.prefix(3))
                }
                draft = ""
                work = nil
                answer = result
                requestFocus()
            } catch {
                guard let self, operation == id else { return }
                work = nil
                if !(error is CancellationError) { message = "Try asking again." }
            }
        }
    }

    func setHoldEnabled(_ enabled: Bool) {
        if enabled && !VoiceInput.authorized {
            message = "Use the mic once to set up on-device speech, then enable hold to talk."
            return
        }
        guard configureTalk?(enabled) == true else {
            message = "Another app already uses ⌥⇧V."
            holdEnabled = false
            return
        }
        message = ""
        holdEnabled = enabled
    }

    func beginHold() {
        guard holdEnabled, VoiceInput.authorized, voiceState == .idle,
              (!busy || canInterrupt), preview == nil, !help, !writing, !library else { return }
        toggleVoice()
        holding = voiceState == .listening
    }

    func endHold() {
        guard holding else { return }
        holding = false
        voice.stop()
    }

    func toggleVoice(dictate: Bool = false) {
        if canInterrupt { cancel() }
        if voiceState == .listening { voice.stop(); return }
        guard !busy, !writing, !library, !help else { return }
        resetWork()
        input = ""
        armTimeout()
        dictating = dictate
        voice.start(dictation: dictate)
        if voiceState == .idle { dictating = false }
    }

    private func voiceEvent(_ event: VoiceInput.Event) {
        switch event {
        case .state(let state):
            voiceState = state
            if state == .idle { holding = false }
            microphoneChanged?(state == .listening)
        case .message(let text):
            dictating = false
            message = text
        case .partial(let text): input = text
        case .finished(let text, let complete):
            finishVoice(text, complete: complete, asDraft: dictating)
        }
    }

    /// Dictation never enters the command parser, even if it sounds like a command.
    func finishVoice(_ text: String, complete: Bool, asDraft: Bool) {
        guard !busy else { return }
        dictating = asDraft
        if asDraft {
            input = ""
            offeredText = text
            beginText()
            if !complete { message = "Voice stopped early. Check the draft before using it." }
        } else if complete {
            submit(text)
        } else {
            input = text
            message = "Voice stopped early. Check your words and press Return to use them."
            requestFocus()
        }
    }

    func showOnMac(_ line: Line) {
        guard !busy, let target = snapshot?.target, answer?.highlights.contains(line) == true,
              focusedMatch == nil || focusedMatch == line else { return }
        if pointOut?(target, line.box) == true {
            clear()
        } else {
            message = "The match is covered, moved or over 30 seconds old. Choose the window again."
        }
    }

    func copyAnswer() {
        guard let resultText else { return }
        message = SystemActions.copy(resultText) ? "Copied to the Mac clipboard." : "Couldn’t copy text."
        armTimeout()
    }

    func toggleSpeech() {
        if speaking { stopSpeaking(); message = ""; return }
        guard let passage = spokenText, !busy else { return }
        let synth = AVSpeechSynthesizer()
        speaker = synth
        let utterance = AVSpeechUtterance(string: String(passage.prefix(1600)))
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        synth.speak(utterance)
        speaking = true
        speechTimer = Task { [weak self] in
            repeat {
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            } while self?.speaker?.isSpeaking == true
            self?.stopSpeaking()
        }
        armTimeout()
    }

    func stopSpeaking() {
        speechTimer?.cancel()
        speechTimer = nil
        speaking = false
        speaker?.stopSpeaking(at: .immediate)
        speaker = nil
    }
}
