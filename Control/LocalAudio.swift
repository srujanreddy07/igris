#if IGRIS_CONTROL
@preconcurrency import AVFoundation
import Foundation
import Speech

/// On-device transcription shared by the iPhone audio endpoint and continuous
/// Mac dictation. PCM stays in memory. No recording is written to a file.
@available(macOS 26.0, *)
enum LocalAudio {
    enum Failure: Error { case language, format, empty, overflow }

    static func transcriber() async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")),
              await SpeechTranscriber.installedLocales.contains(locale) else { throw Failure.language }
        return SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
    }

    /// Conversion consumes each supplied buffer once. The converter can call
    /// the input block again for more frames before returning.
    private final class SingleInput: @unchecked Sendable {
        var next: AVAudioPCMBuffer?
        init(_ value: AVAudioPCMBuffer) { next = value }
    }

    static func convert(_ source: AVAudioPCMBuffer, using converter: AVAudioConverter) throws -> AVAudioPCMBuffer {
        let format = converter.outputFormat
        if format == source.format { return source }
        let frames = ceil(Double(source.frameLength) * format.sampleRate / source.format.sampleRate) + 128
        guard frames > 0, frames < 4_000_000,
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        else { throw Failure.format }
        let input = SingleInput(source)
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, flag in
            if let next = input.next {
                input.next = nil
                flag.pointee = .haveData
                return next
            }
            flag.pointee = .noDataNow
            return nil
        }
        guard status != .error, error == nil, output.frameLength > 0 else { throw Failure.format }
        return output
    }

    static func phone(_ pcm: Data) async throws -> String {
        guard (3_200...960_000).contains(pcm.count), pcm.count.isMultiple(of: 2),
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count / 2)),
              let samples = buffer.int16ChannelData?.pointee else { throw Failure.format }
        buffer.frameLength = buffer.frameCapacity
        _ = pcm.copyBytes(to: UnsafeMutableBufferPointer(start: samples, count: pcm.count / 2))
        let module = try await transcriber()
        guard let output = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]),
              let converter = AVAudioConverter(from: format, to: output) else { throw Failure.format }
        let audio = try convert(buffer, using: converter)
        try Task.checkCancellation()
        let analyzer = SpeechAnalyzer(modules: [module])
        let reader = Task {
            var text = ""
            for try await result in module.results where result.isFinal {
                text.append(String(result.text.characters))
                if text.utf8.count > Command.maximumBytes { throw Failure.overflow }
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        do {
            let input = AsyncStream<AnalyzerInput>.makeStream()
            input.continuation.yield(AnalyzerInput(buffer: audio))
            input.continuation.finish()
            _ = try await analyzer.analyzeSequence(input.stream)
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            let result = try await reader.value
            guard !result.isEmpty else { throw Failure.empty }
            return result
        } catch {
            reader.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}

@MainActor
protocol LiveTranscribing: AnyObject {
    func start(event: @escaping @MainActor (StreamEvent) -> Void)
    func stop()
}

enum StreamEvent: Sendable {
    case ready, update(String), segment(String), unavailable, interrupted
}

@available(macOS 26.0, *)
@MainActor
final class DictationStream: LiveTranscribing {
    private var task: Task<Void, Never>?
    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var end: (() -> Void)?
    private var generation = UUID()

    func start(event: @escaping @MainActor (StreamEvent) -> Void) {
        stop()
        let token = generation
        task = Task { [weak self] in
            guard let self else { return }
            var ready = false
            do {
                guard VoiceInput.authorized else { throw LocalAudio.Failure.language }
                let module = try await LocalAudio.transcriber()
                guard let output = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                    throw LocalAudio.Failure.format
                }
                try Task.checkCancellation()
                let analyzer = SpeechAnalyzer(modules: [module])
                self.analyzer = analyzer
                try await analyzer.prepareToAnalyze(in: output)
                try Task.checkCancellation()
                let audio = AVAudioEngine()
                let node = audio.inputNode
                let format = node.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0,
                      let converter = AVAudioConverter(from: format, to: output) else { throw LocalAudio.Failure.format }
                let incoming = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(96))
                let converted = AsyncThrowingStream<AnalyzerInput, Error>.makeStream(bufferingPolicy: .bufferingOldest(96))
                let conversion = Task.detached(priority: .userInitiated) {
                    do {
                        for await item in incoming.stream {
                            let buffer = try LocalAudio.convert(item.buffer, using: converter)
                            if case .dropped = converted.continuation.yield(AnalyzerInput(buffer: buffer)) {
                                throw LocalAudio.Failure.overflow
                            }
                        }
                        converted.continuation.finish()
                    } catch { converted.continuation.finish(throwing: error) }
                }
                end = {
                    incoming.continuation.finish()
                    conversion.cancel()
                    converted.continuation.finish()
                }
                try await analyzer.start(inputSequence: converted.stream)
                try Task.checkCancellation()
                guard generation == token else { return }
                engine = audio
                node.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in
                    guard let copy = buffer.copy() as? AVAudioPCMBuffer else {
                        converted.continuation.finish(throwing: LocalAudio.Failure.format)
                        return
                    }
                    if case .dropped = incoming.continuation.yield(AnalyzerInput(buffer: copy)) {
                        converted.continuation.finish(throwing: LocalAudio.Failure.overflow)
                    }
                }
                audio.prepare()
                try audio.start()
                ready = true
                event(.ready)
                var lastEnd = -1.0
                for try await result in module.results {
                    guard generation == token, !Task.isCancelled else { return }
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    if result.isFinal {
                        let end = result.range.end.seconds
                        guard end > lastEnd else { continue }
                        lastEnd = end
                        event(.segment(text))
                    } else { event(.update(text)) }
                }
            } catch { /* Choose a fallback only before capturing the first buffer. */ }
            guard token == generation, !Task.isCancelled else { return }
            stop()
            event(ready ? .interrupted : .unavailable)
        }
    }

    func stop() {
        generation = UUID()
        task?.cancel()
        task = nil
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil
        end?()
        end = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }
}
#endif
