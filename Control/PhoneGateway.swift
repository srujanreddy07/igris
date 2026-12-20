#if IGRIS_CONTROL
import AppKit
import Security

/// Key material lives only in this process and the paired browser tab.
/// Never place a bearer credential in an HTTP path, log, or preferences.
enum PhoneRandom {
    static func token() -> String {
        var random = SystemRandomNumberGenerator()
        return (0..<4).map { _ in String(format: "%016llx", random.next()) }.joined()
    }

    static func code() -> String {
        String(format: "%010lld", UInt64.random(in: 0..<10_000_000_000))
    }

    static func equals(_ lhs: String, _ rhs: String) -> Bool {
        guard lhs.utf8.count == rhs.utf8.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(lhs.utf8, rhs.utf8) { difference |= a ^ b }
        return difference == 0
    }
}

@MainActor
enum DesktopGate {
    static var unlocked: Bool {
        guard let state = CGSessionCopyCurrentDictionary() as? [String: Any],
              state[kCGSessionOnConsoleKey] as? Bool == true,
              state[kCGSessionLoginDoneKey] as? Bool == true,
              (state[kCGSessionUserIDKey] as? NSNumber)?.uint32Value == getuid(),
              state["CGSSessionScreenIsLocked"] as? Bool != true,
              CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return false }
        return true
    }
}

/// This adapter never opens the Mac microphone or plays through its speakers.
/// A request feeds exactly one final transcript to the same Live command parser.
@MainActor
private final class PhoneVoice: VoiceCapturing, LiveSpeaking {
    var onEvent: ((VoiceInput.Event) -> Void)?
    let quiet = true
    func start(dictation: Bool, live: Bool) { onEvent?(.state(.listening)) }
    func stop() {}
    func cancel() {}
    func speak(_ text: String, finished: @escaping @MainActor () -> Void) { finished() }
    func deliver(_ words: String) { onEvent?(.finished(words, complete: true)) }
}

@MainActor
final class PhoneGateway {
    @MainActor struct Resources {
        let page: String
        let capture: Data

        static func bundled() throws -> Resources {
            guard let page = Bundle.main.url(forResource: "Phone", withExtension: "html"),
                  let capture = Bundle.main.url(forResource: "PhoneCapture", withExtension: "js") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let icon = NSBitmapImageRep(cgImage: Artwork.icon(128))
            let image = icon.representation(using: .png, properties: [:])?.base64EncodedString() ?? ""
            let html = try String(contentsOf: page, encoding: .utf8).replacingOccurrences(of: "__MARK__", with: image)
            return .init(page: html, capture: try Data(contentsOf: capture))
        }
    }

    private let voice = PhoneVoice()
    private let narrator = PhoneNarrator()
    private let address: PhoneIdentity
    private let files: Resources
    private let allowActions: Bool
    private let allowTyping: Bool
    private let allowAI: Bool
    private let unlocked: @MainActor () -> Bool
    private let now: @MainActor () -> ContinuousClock.Instant
    private let launch: LiveConversation.Launcher
    private var conversation: LiveConversation?
    private var authorizedAtStart = false
    private(set) var deadline: ContinuousClock.Instant
    private(set) var pairing = PhoneRandom.token()
    private(set) var code = PhoneRandom.code()
    private var tries = 0
    private var allowedIPs: Set<String> = []
    private var bearer = ""
    private var sequence: UInt64 = 0
    private var workID: UUID?
    private var lastRequest: ContinuousClock.Instant?
    private(set) var closed = false
    var onPaired: (@MainActor () -> Void)?
    var onDisconnect: (@MainActor () -> Void)?
    var onActivity: (@MainActor (Bool) -> Void)?
    var available: @MainActor () -> Bool = { true }
    #if TESTING
    var prepareTest: (@MainActor (LiveConversation) -> Void)?
    #endif

    init(address: PhoneIdentity, files: Resources, allowActions: Bool, allowTyping: Bool, allowAI: Bool,
         unlocked: @escaping @MainActor () -> Bool = { DesktopGate.unlocked },
         now: @escaping @MainActor () -> ContinuousClock.Instant = { .now },
         launch: @escaping LiveConversation.Launcher = { plan, active in
             try await SystemActions.launch(plan) { _ in active() }
         }) {
        self.address = address
        self.files = files
        self.allowActions = allowActions
        self.allowTyping = allowActions && allowTyping
        self.allowAI = allowAI
        self.unlocked = unlocked
        self.now = now
        self.launch = launch
        deadline = now() + .seconds(300)
    }

    var active: Bool { !closed && now() < deadline && available() }
    var paired: Bool { active && !bearer.isEmpty }
    var canAct: Bool { paired && allowActions && unlocked() }

    func pause() {
        workID = nil
        authorizedAtStart = false
        narrator.cancel()
        conversation?.stop()
        conversation = nil
        onActivity?(false)
    }

    func disconnect() {
        guard !closed else { return }
        closed = true
        pause()
        pairing = ""
        code = ""
        bearer = ""
        allowedIPs.removeAll()
        onDisconnect?()
    }

    private func state() -> [String: Any] {
        ["actions": canAct, "typing": conversation?.typingLabel ?? "",
         "canType": canAct && allowTyping, "muted": conversation?.muted ?? false]
    }

    private func pair(_ request: PhoneRequest, ip: String) -> PhoneResponse {
        guard !paired, tries < 5, let value = String(data: request.body, encoding: .utf8) else { return .error(403) }
        guard PhoneRandom.equals(value, pairing) || PhoneRandom.equals(value, code) else {
            tries += 1
            if tries == 5 { disconnect() }
            return .error(403, "Pairing failed. Check the code on the Mac.")
        }
        pairing = ""
        code = ""
        allowedIPs = address.peers.first(where: { $0.contains(ip) }) ?? [ip]
        deadline = now() + .seconds(8 * 3600)
        bearer = PhoneRandom.token()
        onPaired?()
        return .json(state().merging(["token": bearer]) { first, _ in first })
    }

    func handle(_ request: PhoneRequest) async -> PhoneResponse {
        guard !Task.isCancelled, active, let ip = address.admit(request) else { return .error(403) }
        if request.path == "/" {
            let nonce = PhoneRandom.token()
            let body = files.page.replacingOccurrences(of: "__NONCE__", with: nonce)
            return .init(status: 200, mime: "text/html", data: Data(body.utf8), nonce: nonce)
        }
        if request.path == "/capture.js" {
            return .init(status: 200, mime: "text/javascript", data: files.capture)
        }
        guard request.headers["origin"] == address.origin, request.headers["x-igris"] == "1" else { return .error(403) }
        if request.path == "/pair" { return pair(request, ip: ip) }
        guard paired, allowedIPs.contains(ip), let authorization = request.headers["authorization"],
              PhoneRandom.equals(authorization, "Bearer " + bearer) else { return .error(401, "Pair again on the Mac.") }
        guard let raw = request.headers["x-igris-turn"], let next = UInt64(raw), next > sequence, raw == String(next)
        else { return .error(409, "This request has already been handled.") }
        sequence = next
        switch request.path {
        case "/disconnect": disconnect(); return .json(["closed": true])
        case "/pause": pause(); return .json(state())
        case "/state": return .json(state())
        case "/voice", "/text": break
        default: return .error(404)
        }
        guard workID == nil else { return .error(409, "Wait for the previous reply.") }
        if let lastRequest, lastRequest.duration(to: now()) < .milliseconds(150) { return .error(429, "Please pause a moment.") }
        lastRequest = now()
        let taskID = UUID()
        workID = taskID
        authorizedAtStart = canAct
        onActivity?(true)
        defer {
            if workID == taskID {
                workID = nil
                authorizedAtStart = false
                onActivity?(false)
            }
        }
        var text = ""
        if request.path == "/voice" {
            guard #available(macOS 26.0, *) else { return .error(422, "Use the iPhone keyboard microphone on this Mac.") }
            do { text = try await LocalAudio.phone(request.body) }
            catch { return .error(422, "I couldn’t hear a complete request. Try again or use the keyboard.") }
        } else if let typed = String(data: request.body, encoding: .utf8) {
            text = typed
        }
        guard workID == taskID, paired, !Task.isCancelled else { return .error(409) }
        guard DictatedPhrase.safe(text) else { return .error(422, "Use a short, single line without sensitive data.") }
        if conversation?.phase == .ended { conversation = nil }
        if conversation == nil {
            let live = LiveConversation(source: nil, allowAI: allowAI, mic: voice, speaker: voice, visible: { [weak self] in
                self?.paired == true
            }, launch: launch, resumeDelay: .zero)
            live.configurePhone(allowTyping: allowTyping, allowed: { [weak self] in
                guard let self else { return false }
                return self.authorizedAtStart && self.canAct && self.workID != nil
            })
            #if TESTING
            prepareTest?(live)
            #endif
            conversation = live
            live.start()
        }
        guard let live = conversation, live.isListening else { pause(); return .error(409, "Start a new conversation.") }
        let wasTyping = live.typingLabel != nil
        voice.deliver(text)
        let until = ContinuousClock.now + .seconds(35)
        while !live.isListening && live.phase != .ended {
            guard !Task.isCancelled, paired, workID == taskID, ContinuousClock.now < until else {
                if workID == taskID { pause() }
                return .error(408, "The request stopped. Check the Mac before repeating an action.")
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard paired, workID == taskID, !Task.isCancelled else { return .error(409) }
        var payload = state()
        let ended = live.phase == .ended
        let message = ended ? "Listening stopped." : live.response
        let quietEntry = wasTyping && live.typingLabel != nil && message.hasPrefix("Typed in ")
        let speak = live.muted || quietEntry ? "" : (live.phoneSpeech.isEmpty ? String(message.prefix(480)) : live.phoneSpeech)
        payload["heard"] = text
        payload["reply"] = message
        payload["speak"] = speak
        payload["ended"] = ended
        if request.headers["x-igris-voice"] == "pcm", !speak.isEmpty,
           let clip = await narrator.render(speak) {
            payload["rate"] = clip.rate
            payload["samples"] = clip.pcm.base64EncodedString()
        }
        guard workID == taskID, paired, !Task.isCancelled else { return .error(409) }
        if ended { conversation = nil }
        return .json(payload)
    }
}
#endif
