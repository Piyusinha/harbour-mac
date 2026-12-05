// The flow (start on the first audio buffer, cancel with Escape, clipboard + ⌘V, sound
// cues) follows Speak (https://github.com/mugoosse/speak), Sources/speak/AppDelegate.swift
// `toggle()` and Sources/speak/Cue.swift. Copyright (C) 2026 Maxime Goossens. Licensed under
// the GNU Affero General Public License v3.0; see LICENSES/AGPL-3.0.txt and
// THIRD_PARTY_NOTICES.md. Modified for Harbor on 2026-12-06: state published for the dock
// widget instead of a menu bar icon and floating pill.

import AppKit
import AVFoundation
import Combine
import HarborCore

/// One dictation at a time: press, talk, press again, the text is pasted.
@MainActor
public final class DictationController: ObservableObject {
    public enum Phase: Equatable {
        case idle
        /// Pressed; waiting for the microphone to deliver audio.
        case starting
        case listening(since: Date)
        case transcribing
        case pasted(String)
        /// Something needs the user (a permission, a dead microphone). Stays until clicked.
        case attention(DictationProblem)
    }

    @Published public private(set) var phase: Phase = .idle
    /// The last ~40 loudness readings (0…1), newest last, for the level bars.
    @Published public private(set) var levels: [Float] = Array(repeating: 0, count: 40)
    @Published public private(set) var deviceName: String?
    @Published public private(set) var lastTranscript: String?
    /// While typing as you speak: the phrase the engine is hearing right now.
    @Published public private(set) var liveText: String?

    var autoPaste = true
    var sounds = true
    /// Stop and paste after this many seconds without speech, once you've spoken
    /// (nil: only the shortcut stops). With no speech at all it cancels instead.
    var silenceTimeout: TimeInterval? = 5
    /// Type each phrase into the app about a second after you pause (macOS 26+),
    /// instead of pasting everything at the end.
    var typeAsYouSpeak = true
    /// A soft typewriter click while live text is typed.
    var typewriterSound: Bool {
        get { typewriter.clicks }
        set { typewriter.clicks = newValue }
    }

    /// Loudness (0…1) that counts as speech: about -41 dBFS, above a quiet room.
    static let speechLevel: Float = 0.35
    var shortcutName = DictationShortcut.default.name
    /// Called whenever the widget should appear (true) or leave (false).
    var onVisibilityChange: ((Bool) -> Void)?
    var log: ((String) -> Void)?

    private let recorder = DictationRecorder()
    private let transcriber = DictationTranscriber()
    private var hideTask: Task<Void, Never>?
    private var startTimeout: Task<Void, Never>?
    private var silenceWatch: Task<Void, Never>?
    private var lastVoice: Date?
    private var heardSpeech = false
    /// Live transcription state (macOS 26+). `live` is a `DictationLiveSession`.
    private var live: AnyObject?
    private var liveSetup: (locale: Locale, format: AVAudioFormat)?
    private let typewriter = DictationTypewriter()
    private var typed = ""
    private var liveGeneration = 0
    private var liveStarted = Date()
    /// Text typed for the phrase still being heard (not final yet), and the engine's
    /// previous guess for it: words both guesses agree on are safe to type.
    private var phraseTyped = ""
    private var previousGuess: [Substring] = []

    public init() {}

    public var isRecording: Bool { recorder.isRecording }

    /// The language to listen for (BCP 47, e.g. "hi-IN"); nil follows the Mac's language.
    func setLanguage(_ tag: String?) {
        guard tag != language else { return }
        language = tag
        liveSetup = nil
        Task { [transcriber, weak self] in
            await transcriber.setLanguage(tag)
            self?.warmUp()
        }
    }
    private var language: String?

    /// Loads the speech engine early so the first dictation isn't slow.
    func warmUp() {
        Task { [transcriber, weak self] in
            do {
                try await transcriber.prepare()
                let setup = await transcriber.liveSetup()
                self?.liveSetup = setup
                if let name = await transcriber.languageName { self?.log?("Speech engine ready: \(name)") }
            } catch { self?.log?("Speech engine not ready: \(error.localizedDescription)") }
        }
    }

    /// The shortcut, or a click on the widget.
    func toggle() {
        switch phase {
        case .starting, .listening: finish()
        case .transcribing: return
        case .attention(let problem): resolve(problem)
        case .idle, .pasted: start()
        }
    }

    /// Escape while listening, or the widget's cancel button: nothing is pasted.
    @discardableResult
    func cancel() -> Bool {
        if case .attention = phase { setPhase(.idle); return true }
        guard recorder.isRecording else { return false }
        _ = recorder.stop()
        startTimeout?.cancel()
        silenceWatch?.cancel()
        endLiveSession(cancel: true)
        play("Bottle")
        setPhase(.idle)
        return true
    }

    /// Shows a problem in the dock until it's clicked (e.g. the shortcut can't work yet).
    func needs(_ problem: DictationProblem) {
        guard phase == .idle else { return }
        setPhase(.attention(problem))
    }

    func stop() {
        if recorder.isRecording { _ = recorder.stop() }
        startTimeout?.cancel()
        silenceWatch?.cancel()
        endLiveSession(cancel: true)
        hideTask?.cancel()
        setPhase(.idle)
    }

    // MARK: Flow

    private func start() {
        hideTask?.cancel()
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor in
                    if granted { self?.start() } else { self?.setPhase(.attention(.microphoneDenied)) }
                }
            }
            return
        default:
            setPhase(.attention(.microphoneDenied)); play("Basso"); return
        }

        levels = Array(repeating: 0, count: levels.count)
        recorder.onFirstBuffer = { [weak self] in
            Task { @MainActor in
                guard let self, self.recorder.isRecording, self.phase == .starting else { return }
                self.startTimeout?.cancel()
                self.play("Tink")
                self.setPhase(.listening(since: Date()))
                self.watchSilence()
            }
        }
        recorder.onLevel = { [weak self] level in
            Task { @MainActor in self?.push(level) }
        }
        recorder.onAudio = nil
        startLiveSession()
        do {
            try recorder.start()
            deviceName = recorder.deviceName
            setPhase(.starting)
            // A device held by another app may never deliver audio: say so instead of hanging.
            startTimeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self, self.phase == .starting else { return }
                _ = self.recorder.stop()
                self.play("Basso")
                self.setPhase(.attention(.microphoneSilent))
            }
            warmUp()
        } catch {
            endLiveSession(cancel: true)
            log?("Microphone failed: \(error)")
            play("Basso")
            setPhase(.attention(.microphoneFailed((error as? LocalizedError)?.errorDescription ?? "The microphone could not be started.")))
        }
    }

    /// Auto-stop: after `silenceTimeout` seconds of quiet following speech, finish and paste.
    private func watchSilence() {
        silenceWatch?.cancel()
        lastVoice = Date()
        heardSpeech = false
        guard let timeout = silenceTimeout else { return }
        silenceWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, case .listening = self.phase, let last = self.lastVoice else { return }
                if Date().timeIntervalSince(last) >= timeout {
                    if self.heardSpeech {
                        self.log?("Silence for \(Int(timeout)) s: stopping and pasting")
                        self.finish()
                    } else {
                        self.log?("Nothing said for \(Int(timeout)) s: cancelled")
                        self.cancel()
                    }
                    return
                }
            }
        }
    }

    private func finish() {
        startTimeout?.cancel()
        silenceWatch?.cancel()
        if live != nil { finishLive(); return }
        guard let pcm = recorder.stop() else { log?("Recording too short: nothing to write"); setPhase(.idle); return }
        log?("Recorded \(String(format: "%.1f", Double(pcm.count) / dictationSampleRate)) s; transcribing")
        setPhase(.transcribing)
        Task { [transcriber] in
            do {
                let text = try await transcriber.transcribe(pcm)
                self.log?("Transcribed \(text?.count ?? 0) characters")
                self.deliver(text)
            } catch {
                self.log?("Transcription failed: \(error.localizedDescription)")
                self.play("Basso")
                if case DictationTranscriberError.notAuthorized = error { self.setPhase(.attention(.speechNotAllowed)); return }
                self.setPhase(.attention(.speechFailed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)))
            }
        }
    }

    // MARK: Typing as you speak (macOS 26+)

    private func startLiveSession() {
        typed = ""
        liveText = nil
        guard typeAsYouSpeak, autoPaste, #available(macOS 26.0, *), let setup = liveSetup else { return }
        liveGeneration += 1
        let generation = liveGeneration
        let session = DictationLiveSession(locale: setup.locale, format: setup.format, onVolatile: { [weak self] text in
            Task { @MainActor in
                guard let self, self.liveGeneration == generation else { return }
                self.liveText = text.trimmingCharacters(in: .whitespaces)
                self.typeStableWords(of: text)
            }
        }, onFinal: { [weak self] text in
            Task { @MainActor in
                guard let self, self.liveGeneration == generation else { return }
                self.typePhrase(text)
            }
        })
        live = session
        liveStarted = Date()
        phraseTyped = ""
        previousGuess = []
        recorder.onAudio = { [session] samples in session.feed(samples) }
    }

    /// How a phrase is written after what's already typed: a space between phrases,
    /// none at the very start.
    private func spaced(_ phrase: String) -> String {
        let body = String(phrase.drop { $0.isWhitespace })
        guard !body.isEmpty else { return "" }
        return typed.isEmpty || typed.last?.isWhitespace == true ? body : " " + body
    }

    /// While you talk: type the words the engine's last two guesses agree on, except
    /// the newest word (it may still change). Text follows speech by a second or two.
    private func typeStableWords(of guess: String) {
        let words = guess.split(whereSeparator: \.isWhitespace)
        defer { previousGuess = words }
        var agreed = 0
        while agreed < min(words.count, previousGuess.count), words[agreed] == previousGuess[agreed] { agreed += 1 }
        let stable = min(agreed, words.count - 1)
        guard stable > 0 else { return }
        let target = spaced(words.prefix(stable).joined(separator: " ") + " ")
        // Only ever extend what's typed; if the engine rewrote earlier words, the
        // final result corrects them.
        guard target.count > phraseTyped.count, target.hasPrefix(phraseTyped) else { return }
        let delta = String(target.dropFirst(phraseTyped.count))
        phraseTyped = target
        typewriter.type(delta)
    }

    /// A finished phrase: correct the end of what was typed early, type the rest.
    private func typePhrase(_ phrase: String) {
        let target = spaced(phrase)
        defer { phraseTyped = ""; previousGuess = []; liveText = nil }
        guard !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            typewriter.erase(phraseTyped.count)
            return
        }
        let common = zip(phraseTyped, target).prefix { $0 == $1 }.count
        typewriter.erase(phraseTyped.count - common)
        typewriter.type(String(target.dropFirst(common)))
        let quiet = lastVoice.map { String(format: "%.1f", Date().timeIntervalSince($0)) } ?? "?"
        log?("Phrase final \(quiet) s after you last spoke; \(phraseTyped.count) characters were typed early, \(phraseTyped.count - common) corrected")
        typed += target
    }

    /// Stopped (shortcut, click or silence): finish the last phrase, type it, then copy
    /// everything to the clipboard. The finish sound plays once, here.
    private func finishLive() {
        guard #available(macOS 26.0, *), let session = live as? DictationLiveSession else { return }
        _ = recorder.stop()
        recorder.onAudio = nil
        setPhase(.transcribing)
        Task { [weak self] in
            do { try await session.finish() } catch { self?.log?("Live transcription ended with: \(error.localizedDescription)") }
            guard let self else { return }
            // Let the last phrase's main-actor hop (onFinal) run before draining.
            await Task.yield(); await Task.yield()
            await self.typewriter.drain()
            self.live = nil
            self.liveText = nil
            let text = self.typed.trimmingCharacters(in: .whitespacesAndNewlines)
            self.log?("Typed \(text.count) characters as you spoke")
            guard !text.isEmpty else { self.play("Basso"); self.setPhase(.idle); return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            self.lastTranscript = text
            self.play("Blow")
            self.setPhase(.pasted(text))
            self.hideTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let self, case .pasted = self.phase else { return }
                self.setPhase(.idle)
            }
        }
    }

    /// Cancel: stop listening and typing. Anything already typed stays in the app.
    private func endLiveSession(cancel: Bool) {
        recorder.onAudio = nil
        liveGeneration += 1
        phraseTyped = ""
        previousGuess = []
        if #available(macOS 26.0, *), let session = live as? DictationLiveSession, cancel { session.cancel() }
        live = nil
        liveText = nil
        typewriter.stop()
    }

    private func deliver(_ text: String?) {
        guard let text, !text.isEmpty else {
            play("Basso")
            setPhase(.idle)
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        if autoPaste {
            // A beat for the pasteboard and for the shortcut keys to come up, so the
            // app sees a clean ⌘V rather than fn ⇧ ⌘ V.
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                let trusted = AXIsProcessTrusted()
                DictationHotKey.paste()
                self.log?("Pasted with ⌘V (accessibility \(trusted ? "on" : "OFF: paste may be ignored"))")
            }
        }
        lastTranscript = text
        play("Blow")
        setPhase(.pasted(text))
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self, case .pasted = self.phase else { return }
            self.setPhase(.idle)
        }
    }

    private func resolve(_ problem: DictationProblem) {
        // Shortcut access: let macOS add this build to the right lists (and prompt);
        // the tile stays until the shortcut is armed.
        if problem == .accessibility { DictationHotKey.requestAccess(); return }
        if let url = problem.settingsURL { NSWorkspace.shared.open(url) }
        setPhase(.idle)
    }

    private func push(_ level: Float) {
        guard recorder.isRecording else { return }
        if level >= Self.speechLevel { lastVoice = Date(); heardSpeech = true }
        levels.removeFirst()
        levels.append(level)
    }

    private func setPhase(_ new: Phase) {
        guard phase != new else { return }
        let wasVisible = phase != .idle
        phase = new
        let visible = new != .idle
        if visible != wasVisible { onVisibilityChange?(visible) }
    }

    /// System sounds: they follow the user's alert volume and nothing ships with Harbor.
    private func play(_ name: String) {
        guard sounds else { return }
        NSSound(named: name)?.play()
    }
}

/// Why dictation stopped and what the user can do about it.
public enum DictationProblem: Equatable {
    case microphoneDenied
    case microphoneSilent
    case microphoneFailed(String)
    case accessibility
    case speechNotAllowed
    case speechFailed(String)

    var title: String {
        switch self {
        case .microphoneDenied: return "Mic access needed"
        case .microphoneSilent: return "No sound"
        case .microphoneFailed: return "Mic error"
        case .accessibility: return "Shortcut off"
        case .speechNotAllowed: return "Speech access needed"
        case .speechFailed: return "Couldn't write"
        }
    }

    var shortTitle: String {
        switch self {
        case .microphoneDenied, .microphoneFailed: return "Mic off"
        case .microphoneSilent: return "No sound"
        case .accessibility: return "Shortcut off"
        case .speechNotAllowed: return "Not allowed"
        case .speechFailed: return "Failed"
        }
    }

    var detail: String {
        switch self {
        case .microphoneDenied: return "Click to allow Harbor in Privacy › Microphone"
        case .microphoneSilent: return "The microphone sent no audio. Is another app using it?"
        case .microphoneFailed(let m), .speechFailed(let m): return m
        case .accessibility: return "Click to allow Harbor in Privacy › Accessibility"
        case .speechNotAllowed: return "Click to allow Harbor in Privacy › Speech Recognition"
        }
    }

    var settingsURL: URL? {
        switch self {
        case .microphoneDenied: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        case .accessibility: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .speechNotAllowed: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
        default: return nil
        }
    }
}
