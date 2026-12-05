// The macOS 26 engine is adapted from Speak (https://github.com/mugoosse/speak),
// Sources/speak/AppleEngine.swift. Copyright (C) 2026 Maxime Goossens. Licensed under the
// GNU Affero General Public License v3.0; see LICENSES/AGPL-3.0.txt and THIRD_PARTY_NOTICES.md.
// Modified for Harbor on 2026-12-06: no saved locale, an on-device SFSpeechRecognizer
// engine for macOS 14 and 15, and errors the dock widget can show.

import AVFoundation
import Foundation
import Speech

enum DictationTranscriberError: LocalizedError {
    case notAuthorized
    case onDeviceUnavailable
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized: return "Speech recognition isn't allowed. Turn it on in System Settings › Privacy & Security."
        case .onDeviceUnavailable: return "This Mac can't recognise speech on-device for your language."
        case .failed(let m): return m
        }
    }
}

/// Turns recorded audio into text, entirely on this Mac.
///
/// macOS 26 and later: `SpeechTranscriber` (the engine behind system dictation; its
/// assets are usually already installed). macOS 14 and 15: `SFSpeechRecognizer` with
/// `requiresOnDeviceRecognition`, and never the server fallback.
actor DictationTranscriber {
    private var engine: AnyObject?
    /// The one load in flight: the actor is re-entrant across `await`, so a warm-up and a
    /// first dictation must share it rather than each loading an engine.
    private var loading: Task<AnyObject, Error>?
    /// BCP 47 tag the user picked (e.g. "hi-IN"), or nil to follow the Mac's language.
    private var language: String?

    /// Switches language; the next `prepare()` loads it (downloading it once if needed).
    func setLanguage(_ tag: String?) {
        guard tag != language else { return }
        language = tag
        engine = nil
        loading = nil
    }

    /// Prepares the engine (may fetch a language asset the first time). Safe to call again.
    func prepare() async throws {
        if engine != nil { return }
        if loading == nil {
            let language = self.language
            loading = Task {
                if #available(macOS 26.0, *) {
                    let e = ModernSpeechEngine()
                    try await e.load(preferred: language)
                    return e as AnyObject
                }
                return try await LegacySpeechEngine.make(preferred: language) as AnyObject
            }
        }
        do {
            engine = try await loading!.value
        } catch {
            loading = nil   // try again next time
            throw error
        }
    }

    /// The text, or nil if nothing was said.
    func transcribe(_ pcm: [Float]) async throws -> String? {
        try await prepare()
        // Short clips are padded with silence: recognisers do badly on a single word.
        var padded = pcm
        let minimum = Int(dictationSampleRate)
        if padded.count < minimum { padded += [Float](repeating: 0, count: minimum - padded.count) }
        guard let url = Self.writeTempWAV(padded) else { throw DictationTranscriberError.failed("Couldn't write the recording.") }
        defer { try? FileManager.default.removeItem(at: url) }
        if #available(macOS 26.0, *), let e = engine as? ModernSpeechEngine { return try await e.transcribe(url) }
        if let e = engine as? LegacySpeechEngine { return try await e.transcribe(url) }
        return nil
    }

    /// Locale and audio format for a live session, once the macOS 26 engine is loaded
    /// (nil on macOS 14/15, where dictation transcribes at the end instead).
    func liveSetup() async -> (locale: Locale, format: AVAudioFormat)? {
        guard #available(macOS 26.0, *), let e = engine as? ModernSpeechEngine, let f = e.liveFormat else { return nil }
        return (e.locale, f)
    }

    var languageName: String? {
        if #available(macOS 26.0, *), let e = engine as? ModernSpeechEngine { return e.languageName }
        return (engine as? LegacySpeechEngine)?.languageName
    }

    static func writeTempWAV(_ pcm: [Float]) -> URL? {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: dictationSampleRate, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count)) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-dictation-\(UUID().uuidString).wav")
        guard let file = try? AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false) else { return nil }
        buffer.frameLength = AVAudioFrameCount(pcm.count)
        pcm.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { buffer.floatChannelData?[0].update(from: base, count: pcm.count) }
        }
        do { try file.write(from: buffer) } catch { return nil }
        return url
    }
}

// MARK: - macOS 26: SpeechTranscriber

@available(macOS 26.0, *)
private final class ModernSpeechEngine {
    private(set) var locale = Locale.current
    private(set) var liveFormat: AVAudioFormat?
    private var loaded = false

    var languageName: String { locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier }

    /// The closest locale the engine supports, preferring one already installed.
    /// The supported list isn't ordered by usefulness (first English match is en-ZA).
    private static func bestLocale() async -> Locale {
        let supported = await SpeechTranscriber.supportedLocales
        let installed = await SpeechTranscriber.installedLocales
        let mine = Locale.current
        func tag(_ l: Locale) -> String { l.identifier(.bcp47) }
        if let exact = supported.first(where: { tag($0) == tag(mine) }) { return exact }
        let lang = mine.language.languageCode?.identifier
        if let lang, let region = mine.region?.identifier,
           let m = supported.first(where: { $0.language.languageCode?.identifier == lang && $0.region?.identifier == region }) { return m }
        if let lang {
            let same = supported.filter { $0.language.languageCode?.identifier == lang }
            if let ready = same.first(where: { s in installed.contains { tag($0) == tag(s) } }) { return ready }
            if let any = same.first { return any }
        }
        for preferred in ["en-US", "en-GB"] {
            if let m = supported.first(where: { tag($0) == preferred }) { return m }
        }
        return supported.first { $0.language.languageCode?.identifier == "en" } ?? Locale(identifier: "en-US")
    }

    func load(preferred: String?) async throws {
        let supported = await SpeechTranscriber.supportedLocales
        if let preferred, let match = supported.first(where: { $0.identifier(.bcp47) == preferred }) {
            locale = match
        } else {
            locale = await Self.bestLocale()
        }
        let t = SpeechTranscriber(locale: locale, preset: .transcription)
        // System-managed assets; a language never used before may need a short download.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [t]) {
            try await request.downloadAndInstall()
        }
        liveFormat = await DictationLiveSession.bestFormat(locale: locale)
        loaded = true
    }

    func transcribe(_ url: URL) async throws -> String? {
        guard loaded else { return nil }
        // A fresh module every time: a SpeechTranscriber belongs to the one analyzer that
        // first used it, and handing it to a second analyzer traps inside Speech
        // (TranscriberCommon.worker.setter). Speak reused one; that crashed Harbor.
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let file = try AVAudioFile(forReading: url)
        // Results arrive as a sequence that ends when the analyzer finishes: collect first.
        let collector = Task { () -> String in
            var parts: [String] = []
            for try await result in transcriber.results { parts.append(String(result.text.characters)) }
            return parts.joined()
        }
        _ = try await analyzer.analyzeSequence(from: file)
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        let text = try await collector.value.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

// MARK: - macOS 14 and 15: SFSpeechRecognizer, on-device only

private final class LegacySpeechEngine: @unchecked Sendable {
    private let recognizer: SFSpeechRecognizer

    private init(recognizer: SFSpeechRecognizer) { self.recognizer = recognizer }

    var languageName: String {
        let l = recognizer.locale
        return l.localizedString(forIdentifier: l.identifier) ?? l.identifier
    }

    static func make(preferred: String?) async throws -> LegacySpeechEngine {
        let status = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard status == .authorized else { throw DictationTranscriberError.notAuthorized }
        let chosen = preferred.map { Locale(identifier: $0) } ?? .current
        guard let r = SFSpeechRecognizer(locale: chosen) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              r.supportsOnDeviceRecognition else { throw DictationTranscriberError.onDeviceUnavailable }
        return LegacySpeechEngine(recognizer: r)
    }

    func transcribe(_ url: URL) async throws -> String? {
        let request = SFSpeechURLRecognitionRequest(url: url)
        // Never send audio to a server: Harbor's dictation is on-device only.
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<String?, Error>) in
            var resumed = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let result, result.isFinal {
                    resumed = true
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    c.resume(returning: text.isEmpty ? nil : text)
                } else if let error {
                    resumed = true
                    // "No speech detected" is an empty result, not a failure.
                    let code = (error as NSError).code
                    if code == 1110 { c.resume(returning: nil) } else { c.resume(throwing: DictationTranscriberError.failed(error.localizedDescription)) }
                }
            }
        }
    }
}
