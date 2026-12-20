import AppKit
import Accelerate
import AVFoundation
import Speech

/// The system can return its permission decision on any queue. Keeping this
/// bridge out of the main actor also makes that behavior testable without TCC.
enum SpeechPermission {
    typealias Reply = @Sendable (SFSpeechRecognizerAuthorizationStatus) -> Void

    static func granted(using ask: @Sendable (@escaping Reply) -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            ask { @Sendable status in continuation.resume(returning: status == .authorized) }
        }
    }
}

/// The audio tap runs on a realtime thread. It only appends to the speech
/// request. Removing the tap and ending the request never race an append.
private final class AudioPipe: @unchecked Sendable {
    let request = SFSpeechAudioBufferRecognitionRequest()
    private let lock = NSLock()
    private var ended = false
    private var lastSound: ContinuousClock.Instant?
    private var floor: Float = 0.001

    /// Keep the endpoint open if speech continues between recognizer updates.
    /// The tap retains a timestamp and a noise estimate, never a buffer.
    var quiet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return lastSound.map { $0.duration(to: .now) >= .milliseconds(420) } ?? true
    }

    init(dictation: Bool) {
        request.addsPunctuation = dictation
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = dictation ? [] : SupportedApp.allCases.map(\.rawValue) + WebSite.allCases.map(\.rawValue) + [
            "Igris", "Arise", "Find", "Highlight", "Summarize", "Next match", "Previous match",
            "Show all matches", "Next step", "Previous step", "Stop listening", "Confirm search",
            "PyCharm", "Open PyCharm", "Google Chrome", "Start typing", "Stop typing", "Confirm typing"
        ]
    }

    func install(on input: AVAudioInputNode, format: AVAudioFormat) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable [weak self] buffer, _ in
            guard let self, lock.try() else { return }
            defer { lock.unlock() }
            guard !ended else { return }
            if let channel = buffer.floatChannelData?.pointee, buffer.frameLength > 0 {
                var rms: Float = 0
                vDSP_rmsqv(channel, vDSP_Stride(buffer.stride), &rms, vDSP_Length(buffer.frameLength))
                if rms > max(0.004, floor * 3.5) { lastSound = .now }
                floor += (rms - floor) * (rms > floor ? 0.012 : 0.2)
            }
            request.append(buffer)
        }
    }

    func end() {
        lock.lock()
        defer { lock.unlock() }
        if !ended {
            ended = true
            request.endAudio()
        }
    }
}

@MainActor
protocol VoiceCapturing: AnyObject {
    var onEvent: ((VoiceInput.Event) -> Void)? { get set }
    var quiet: Bool { get }
    func start(dictation: Bool, live: Bool)
    func stop()
    func cancel()
}

@MainActor
final class VoiceInput: VoiceCapturing {
    enum State: Equatable { case idle, authorizing, listening, finishing }
    enum Event {
        case state(State)
        case partial(String)
        case finished(String, complete: Bool)
        case message(String)
    }

    static let limit = 20
    private(set) var state: State = .idle
    var onEvent: ((Event) -> Void)?
    private var recordingID = UUID()
    private var engine: AVAudioEngine?
    private var pipe: AudioPipe?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var timer: Task<Void, Never>?
    private var latest = ""
    private var continuous = false
    private var began: ContinuousClock.Instant?
    var quiet: Bool { pipe?.quiet ?? true }

    static var authorized: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized &&
            AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    private func change(_ state: State) {
        self.state = state
        onEvent?(.state(state))
    }

    func start(dictation: Bool, live: Bool = false) {
        guard state == .idle else { return }
        recordingID = UUID()
        let id = recordingID
        continuous = live
        guard Self.authorized else {
            change(.authorizing)
            Task { [weak self] in await self?.authorize(id) }
            return
        }
        guard live || NSApp.isActive else { return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            onEvent?(.message("On-device English speech is unavailable. Type your request instead."))
            return
        }
        let audio = AVAudioEngine()
        let node = audio.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            onEvent?(.message("Connect a microphone or type a request."))
            return
        }
        latest = ""
        let pipe = AudioPipe(dictation: dictation)
        self.engine = audio
        self.pipe = pipe
        self.recognizer = recognizer
        pipe.install(on: node, format: format)
        recognition = recognizer.recognitionTask(with: pipe.request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = error == nil && result?.isFinal == true
            let interrupted = error != nil
            Task { @MainActor in self?.update(text, final: final, interrupted: interrupted, id: id) }
        }
        do {
            audio.prepare()
            try audio.start()
            began = .now
            change(.listening)
            timer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(Self.limit)) } catch { return }
                guard self?.recordingID == id else { return }
                self?.stop()
            }
        } catch {
            cancel()
            onEvent?(.message("The microphone couldn’t start. Check the selected audio input."))
        }
    }

    /// A grant never starts a recording in the background. The user taps again.
    private func authorize(_ id: UUID) async {
        let speechOK: Bool
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: speechOK = true
        case .notDetermined:
            speechOK = await SpeechPermission.granted { reply in
                SFSpeechRecognizer.requestAuthorization(reply)
            }
        default: speechOK = false
        }
        guard id == recordingID else { return }
        let supportsLocal = speechOK && SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.supportsOnDeviceRecognition == true
        let micOK = supportsLocal ? await AVCaptureDevice.requestAccess(for: .audio) : false
        guard id == recordingID else { return }
        change(.idle)
        if micOK {
            onEvent?(.message(continuous ? "Voice is ready. Choose Start listening." : "Ready. Tap the microphone again to speak."))
        } else if speechOK && !supportsLocal {
            onEvent?(.message("This Mac doesn’t have on-device English recognition. You can still type."))
        } else {
            onEvent?(.message("Voice needs Microphone and Speech Recognition in Privacy & Security. Typing still works."))
        }
    }

    private func update(_ text: String?, final: Bool, interrupted: Bool, id: UUID) {
        guard id == recordingID, state == .listening || state == .finishing else { return }
        if let text, !text.isEmpty { latest = String(text.prefix(Command.maximumBytes + 1)) }
        if final || interrupted {
            // An empty final result can never promote a partial to a command.
            let complete = final && !interrupted && text?.isEmpty == false
            let phrase = latest
            let idle = continuous && (began?.duration(to: .now) ?? .zero) >= .seconds(5)
            cancel()
            if phrase.isEmpty && !idle { onEvent?(.message("No speech recognized. Check the mic and try again.")) }
            else { onEvent?(.finished(phrase, complete: complete)) }
        } else {
            onEvent?(.partial(latest))
        }
    }

    private func stopAudio() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil
        pipe?.end()
    }

    func stop() {
        guard state == .listening else { return }
        stopAudio()
        change(.finishing)
        let id = recordingID
        timer?.cancel()
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
            self?.update(nil, final: false, interrupted: true, id: id)
        }
    }

    func cancel() {
        recordingID = UUID()
        timer?.cancel()
        timer = nil
        stopAudio()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        pipe = nil
        latest = ""
        began = nil
        if state != .idle { change(.idle) }
    }
}
