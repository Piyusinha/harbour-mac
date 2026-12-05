import AVFoundation
import Foundation
import Speech

/// Streams microphone audio into Apple's `SpeechTranscriber` while you talk
/// (macOS 26+). Volatile results (the engine's current guess) are shown in the
/// dock tile; each phrase becomes final about a second after you pause and is
/// handed on to be typed.
///
/// Measured on an M-series Mac (2026-12-06): the guess updates roughly once a
/// second, and a phrase is final ~1.2 s after the speech ends.
@available(macOS 26.0, *)
final class DictationLiveSession: @unchecked Sendable {
    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let inFormat: AVAudioFormat
    private let outFormat: AVAudioFormat
    private let converter: AVAudioConverter?
    private var reader: Task<Void, Error>?
    private var runner: Task<Void, Error>?

    /// - Parameters:
    ///   - onVolatile: the current phrase as the engine hears it so far (may change).
    ///   - onFinal: a finished phrase; it won't change again.
    init(locale: Locale, format: AVAudioFormat,
         onVolatile: @escaping @Sendable (String) -> Void, onFinal: @escaping @Sendable (String) -> Void) {
        // A fresh module per session: a transcriber belongs to the one analyzer that used it.
        transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        analyzer = SpeechAnalyzer(modules: [transcriber])
        outFormat = format
        inFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: dictationSampleRate, channels: 1, interleaved: false)!
        converter = inFormat == format ? nil : AVAudioConverter(from: inFormat, to: format)
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.continuation = continuation
        let transcriber = self.transcriber
        // Audio fed before the analyzer starts waits in the stream, so nothing is lost.
        reader = Task {
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                if result.isFinal { onFinal(text) } else { onVolatile(text) }
            }
        }
        let analyzer = self.analyzer
        runner = Task { try await analyzer.start(inputSequence: stream) }
    }

    /// From the audio thread: 16 kHz mono samples.
    func feed(_ samples: [Float]) {
        guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { buffer.floatChannelData?[0].update(from: base, count: samples.count) }
        }
        guard let converter else { continuation.yield(AnalyzerInput(buffer: buffer)); return }
        let capacity = AVAudioFrameCount(Double(samples.count) * outFormat.sampleRate / inFormat.sampleRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, out.frameLength > 0 { continuation.yield(AnalyzerInput(buffer: out)) }
    }

    // Deliberately no `finalize(through:)` to force a phrase out early: tested on
    // macOS 27, every later phrase then came back as ",........." (2026-12-06).

    /// No more audio: finalise what's left and wait for the last results.
    func finish() async throws {
        continuation.finish()
        _ = try await runner?.value
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await reader?.value
    }

    /// Stop without waiting for results.
    func cancel() {
        continuation.finish()
        reader?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }

    /// The audio format the live engine wants, worked out once when Dictation loads.
    static func bestFormat(locale: Locale) async -> AVAudioFormat? {
        let probe = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        return await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [probe])
    }
}

/// Types text into the focused app a few characters at a time, like a
/// typewriter, as keystrokes (the clipboard isn't touched).
@MainActor
final class DictationTypewriter {
    private enum Key { case text(Character), backspace }
    private var queue: [Key] = []
    private var worker: Task<Void, Never>?
    private var waiters: [CheckedContinuation<Void, Never>] = []
    /// A soft key click per keystroke (off: silent).
    var clicks = true
    private let clicker = DictationKeyClick()

    /// Characters still to type.
    var pending: Int { queue.count }

    func type(_ text: String) {
        queue.append(contentsOf: text.map(Key.text))
        run()
    }

    /// Deletes the last `count` characters typed (to correct the end of a phrase).
    func erase(_ count: Int) {
        guard count > 0 else { return }
        queue.append(contentsOf: Array(repeating: Key.backspace, count: count))
        run()
    }

    private func run() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            while let self, !self.queue.isEmpty, !Task.isCancelled {
                // Typewriter pace, but keep up with fast speech: more per keystroke when behind.
                if case .backspace = self.queue[0] {
                    self.queue.removeFirst()
                    Self.postBackspace()
                    try? await Task.sleep(for: .milliseconds(12))
                    continue
                }
                let n = self.queue.count > 150 ? 4 : self.queue.count > 60 ? 2 : 1
                var chunk = ""
                while chunk.count < n, case .text(let c) = self.queue.first {
                    chunk.append(c)
                    self.queue.removeFirst()
                }
                Self.post(chunk)
                if self.clicks, chunk.contains(where: { !$0.isWhitespace }) { self.clicker.play() }
                try? await Task.sleep(for: .milliseconds(24))
            }
            self?.worker = nil
            self?.clicker.idle()
            self?.resumeWaiters()
        }
    }

    /// Waits until everything queued has been typed.
    func drain() async {
        if queue.isEmpty && worker == nil { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Drops what hasn't been typed yet.
    func stop() {
        queue.removeAll()
        worker?.cancel()
        worker = nil
        resumeWaiters()
    }

    private func resumeWaiters() {
        let w = waiters
        waiters.removeAll()
        w.forEach { $0.resume() }
    }

    private static func postBackspace() {
        let src = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: 51, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: 51, keyDown: false) else { return }
        down.flags = []
        up.flags = []
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// One keystroke carrying `text` (up to 20 UTF-16 units). No modifier flags, so a
    /// key still held (⇧ from the shortcut) can't turn it into a command.
    private static func post(_ text: String) {
        let units = Array(text.utf16)
        let src = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false) else { return }
        down.flags = []
        up.flags = []
        units.withUnsafeBufferPointer { p in
            down.keyboardSetUnicodeString(stringLength: p.count, unicodeString: p.baseAddress)
            up.keyboardSetUnicodeString(stringLength: p.count, unicodeString: p.baseAddress)
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}

/// A short, quiet typewriter click, synthesised (nothing is bundled): a filtered
/// noise burst with a fast decay and a little metallic ring.
@MainActor
final class DictationKeyClick {
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var buffers: [AVAudioPCMBuffer] = []
    private var next = 0
    private var lastPlay = Date.distantPast
    private var idleTask: Task<Void, Never>?

    func play() {
        // Rapid keystrokes blur together; one click per ~35 ms reads as typing.
        guard Date().timeIntervalSince(lastPlay) > 0.035 else { return }
        lastPlay = Date()
        idleTask?.cancel()
        guard let player = ready() else { return }
        // A few variations so it doesn't sound like a machine gun.
        let buffer = buffers[next % buffers.count]
        next += 1
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    /// Typing paused: release the audio device after a moment.
    func idle() {
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.player?.stop()
            self.engine?.stop()
            self.engine = nil
            self.player = nil
        }
    }

    private func ready() -> AVAudioPlayerNode? {
        if let player, engine?.isRunning == true { return player }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return nil }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        if buffers.isEmpty { buffers = (0..<4).compactMap { Self.click(format: format, variant: $0) } }
        guard !buffers.isEmpty, (try? engine.start()) != nil else { return nil }
        self.engine = engine
        self.player = player
        return player
    }

    private static func click(format: AVAudioFormat, variant: Int) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(rate * 0.028)
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), let out = b.floatChannelData?[0] else { return nil }
        b.frameLength = frames
        var seed = UInt32(0x9E37_79B9 &+ UInt32(variant) &* 7919)
        var lowpass: Float = 0
        let ring = 1_900 + Double(variant) * 230
        for i in 0..<Int(frames) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Float(Int32(bitPattern: seed)) / Float(Int32.max)
            lowpass += 0.55 * (noise - lowpass)
            let t = Double(i) / rate
            let body = lowpass * Float(exp(-t / 0.0028))
            let tone = Float(sin(2 * .pi * ring * t) * exp(-t / 0.006)) * 0.35
            out[i] = (body + tone) * 0.16
        }
        return b
    }
}
