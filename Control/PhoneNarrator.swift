#if IGRIS_CONTROL
import AVFoundation
import Foundation

/// Generate the reply without playing it on the Mac. The phone can use
/// native speech if a voice or the returned PCM format isn't available.
@MainActor
final class PhoneNarrator {
    struct Clip: Sendable {
        var pcm = Data()
        var rate = 0
    }

    private final class Writer: @unchecked Sendable {
        private let lock = NSLock()
        private var clip = Clip()
        private var finished = false
        private var failed = false

        func append(_ buffer: AVAudioBuffer) {
            lock.lock()
            defer { lock.unlock() }
            guard !finished, !failed else { return }
            guard let audio = buffer as? AVAudioPCMBuffer else { failed = true; return }
            if audio.frameLength == 0 { finished = true; return }
            let count = Int(audio.frameLength)
            let rate = Int(audio.format.sampleRate)
            guard (8000...48000).contains(rate), clip.rate == 0 || clip.rate == rate,
                  audio.format.channelCount == 1, clip.pcm.count + count * 2 <= rate * 54 else {
                failed = true
                return
            }
            clip.rate = rate
            if let values = audio.floatChannelData?.pointee {
                var pcm = [Int16](repeating: 0, count: count)
                for i in 0..<count {
                    let sample = values[i]
                    guard sample.isFinite else { failed = true; return }
                    pcm[i] = Int16(max(-1, min(1, sample)) * 32767).littleEndian
                }
                pcm.withUnsafeBytes { clip.pcm.append(contentsOf: $0) }
            } else if let values = audio.int16ChannelData?.pointee {
                clip.pcm.append(Data(bytes: values, count: count * 2))
            } else { failed = true }
        }

        func result() -> (Bool, Clip?) {
            lock.lock()
            defer { lock.unlock() }
            return (finished || failed, finished && !failed && !clip.pcm.isEmpty ? clip : nil)
        }
    }

    private var synth: AVSpeechSynthesizer?
    private var generation = UUID()

    func cancel() {
        generation = UUID()
        synth?.stopSpeaking(at: .immediate)
        synth = nil
    }

    func render(_ words: String) async -> Clip? {
        cancel()
        guard !words.isEmpty, !Task.isCancelled else { return nil }
        let id = generation
        let writer = Writer()
        let engine = AVSpeechSynthesizer()
        synth = engine
        let phrase = AVSpeechUtterance(string: String(words.prefix(480)))
        phrase.voice = AVSpeechSynthesisVoice(language: "en-US")
        phrase.rate = AVSpeechUtteranceDefaultSpeechRate
        engine.write(phrase) { @Sendable buffer in writer.append(buffer) }
        for _ in 0..<150 {
            guard id == generation else { return nil }
            if Task.isCancelled { break }
            let (ready, clip) = writer.result()
            if ready { synth = nil; return clip }
            try? await Task.sleep(for: .milliseconds(20))
        }
        if id == generation { cancel() }
        return nil
    }
}
#endif
