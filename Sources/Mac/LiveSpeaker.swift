import AVFoundation

@MainActor
protocol LiveSpeaking: AnyObject {
    func speak(_ text: String, finished: @escaping @MainActor () -> Void)
    func stop()
}

/// Keep the microphone off for the full utterance. A delayed delegate callback
/// for an older utterance cannot restart the microphone after Stop or Skip.
@MainActor
final class LiveSpeaker: NSObject, LiveSpeaking, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private var done: (@MainActor () -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, finished: @escaping @MainActor () -> Void) {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        #if TESTING
        if CommandLine.arguments.contains("--silent-speech") { utterance.volume = 0 }
        #endif
        current = utterance
        done = finished
        synth.speak(utterance)
    }

    func stop() {
        current = nil
        done = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    private func finish(_ id: ObjectIdentifier) {
        guard let current, ObjectIdentifier(current) == id else { return }
        let completion = done
        self.current = nil
        done = nil
        completion?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finish(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finish(id) }
    }
}
