import AppKit
import ApplicationServices
import SwiftUI
import HarborCore
import HarborSDK

/// Dictation: press a shortcut, talk, press it again, and the words are pasted
/// into the app you're in. While the microphone is live a widget leads the
/// dock's widget group (`showTransientWidget`), then leaves once the text is in.
///
/// Speech is recognised on this Mac (Apple's on-device engines); nothing is
/// uploaded. Opt-in: offered in Settings › Extensions › Discover, off until added.
///
/// The recording, shortcut and paste code is adapted from Speak by Maxime Goossens
/// (AGPL-3.0); see THIRD_PARTY_NOTICES.md.
@MainActor
public final class DictationExtension: HarborExtension, HarborExtensionDefaults {
    public var isEnabledByDefault: Bool { false }

    public static let extensionID = "harbor.dictation"
    public static let widgetKind = "recording"

    public let manifest: ExtensionManifest
    public let controller = DictationController()
    private let hotKey = DictationHotKey()
    private var context: ExtensionContext?
    private var settingsSubscription: HarborSubscription?
    private var accessibilityWatch: Timer?
    private var buddy: DictationBuddy? = .mochi

    public init() {
        manifest = ExtensionManifest(
            id: Self.extensionID, name: "Dictation", version: SemanticVersion(1, 0, 0), author: "Harbor",
            summary: "Press fn ⇧, talk, press it again: your words are typed into the app you're in. A widget shows in the dock while it listens. Speech stays on this Mac.",
            symbolName: "mic.fill", runtime: .builtin,
            permissions: [.microphone, .accessibility],
            widgets: [WidgetContribution(kind: Self.widgetKind, name: "Dictation",
                                         summary: "Shows while you dictate. Add it to keep a push-to-talk button in the dock.",
                                         symbolName: "mic.fill", sizes: [.small, .large], defaultSize: .small)],
            settings: [
                ConfigField(key: "shortcut", label: "Shortcut", type: .choice, defaultValue: .string(DictationShortcut.default.name),
                            choices: DictationShortcut.presets.map(\.name),
                            help: "Press once to start and again to stop. Esc cancels. A single key like Right ⌥ also fires when you use it for other things."),
                ConfigField(key: "language", label: "Language", type: .choice, defaultValue: .string(Self.languages[0].name),
                            choices: Self.languages.map(\.name),
                            help: "Hindi also understands English and Hinglish, written in Roman letters. A language is downloaded once the first time, then works offline."),
                ConfigField(key: "buddy", label: "Buddy", type: .choice, defaultValue: .string(DictationBuddy.mochi.rawValue),
                            choices: DictationBuddy.allCases.map(\.rawValue) + ["None"],
                            help: "A little character who sits on the dock while you dictate: cups his ear, writes, cheers when it's pasted. None: just the tile."),
                ConfigField(key: "autoStop", label: "Stop and paste after silence", type: .choice, defaultValue: .string("5 seconds"),
                            choices: ["3 seconds", "5 seconds", "10 seconds", "Never"],
                            help: "Once you've started talking, this much quiet stops the recording and pastes the text. If you say nothing, it cancels."),
                ConfigField(key: "typeAsYouSpeak", label: "Type as you speak", type: .toggle, defaultValue: .bool(true),
                            help: "Each phrase is typed into the app as soon as you pause (under a second), letter by letter. Off: everything is pasted when you stop. Needs macOS 26."),
                ConfigField(key: "typewriterSound", label: "Typewriter sound while typing", type: .toggle, defaultValue: .bool(true)),
                ConfigField(key: "autoPaste", label: "Paste into the app you're in", type: .toggle, defaultValue: .bool(true),
                            help: "Off: the text is only copied to the clipboard."),
                ConfigField(key: "sounds", label: "Play a sound when it starts and stops", type: .toggle, defaultValue: .bool(true)),
            ])
    }

    public func activate(context: ExtensionContext) async throws {
        guard context.has(.microphone) else {
            throw NSError(domain: "Harbor", code: 1, userInfo: [NSLocalizedDescriptionKey: "Permission to use the microphone was not granted"])
        }
        self.context = context
        apply(context.settings)
        settingsSubscription = context.observeSettings { [weak self] values in
            Task { @MainActor in self?.apply(values) }
        }
        controller.log = { [weak context] in context?.logger.info($0, category: "dictation") }
        controller.onVisibilityChange = { [weak self] visible in
            guard let ctx = self?.context else { return }
            // Large rests Small and opens on hover, like the other widgets.
            if visible { ctx.showTransientWidget(kind: Self.widgetKind, size: .large) } else { ctx.hideTransientWidget() }
        }
        hotKey.onPress = { [weak self] in self?.controller.toggle() }
        // Esc is only ours while recording; otherwise it goes to the app in front.
        hotKey.onEscape = { [weak self] in
            guard let c = self?.controller, c.isRecording else { return false }
            return c.cancel()
        }
        armHotKey()
        controller.warmUp()
        context.logger.info("Dictation ready; shortcut \(hotKey.shortcut.name)", category: "dictation")
    }

    public func deactivate() {
        accessibilityWatch?.invalidate()
        accessibilityWatch = nil
        hotKey.uninstall()
        controller.stop()
        controller.onVisibilityChange = nil
        context?.hideTransientWidget()
        settingsSubscription = nil
        context = nil
    }

    private func apply(_ values: [String: JSONValue]) {
        let get = { (key: String) in values[key] ?? self.manifest.settings.first { $0.key == key }?.defaultValue }
        hotKey.shortcut = DictationShortcut.named(get("shortcut")?.stringValue)
        controller.shortcutName = hotKey.shortcut.name
        controller.autoPaste = get("autoPaste")?.boolValue ?? true
        controller.sounds = get("sounds")?.boolValue ?? true
        controller.silenceTimeout = Self.silenceTimeout(get("autoStop")?.stringValue)
        controller.typeAsYouSpeak = get("typeAsYouSpeak")?.boolValue ?? true
        buddy = DictationBuddy.named(get("buddy")?.stringValue)
        let languageName = get("language")?.stringValue
        controller.setLanguage(Self.languages.first { $0.name == languageName }?.tag ?? nil)
        controller.typewriterSound = (get("typewriterSound")?.boolValue ?? true) && controller.sounds
    }

    /// What the Language setting offers (Apple's on-device engine supports these).
    static let languages: [(name: String, tag: String?)] = [
        ("Automatic (your Mac's language)", nil),
        ("English (India)", "en-IN"),
        ("Hindi + English (Hinglish)", "hi-IN"),
        ("English (US)", "en-US"),
        ("English (UK)", "en-GB"),
        ("Marathi", "mr-IN"), ("Bengali", "bn-IN"), ("Gujarati", "gu-IN"), ("Punjabi", "pa-IN"),
        ("Tamil", "ta-IN"), ("Telugu", "te-IN"), ("Kannada", "kn-IN"), ("Malayalam", "ml-IN"), ("Urdu", "ur-IN"),
    ]

    /// "5 seconds" → 5; "Never" → nil; anything unknown → the 5 s default.
    static func silenceTimeout(_ choice: String?) -> TimeInterval? {
        guard let choice else { return 5 }
        if choice == "Never" { return nil }
        return choice.split(separator: " ").first.flatMap { TimeInterval(String($0)) } ?? 5
    }

    /// The event tap needs Accessibility. If Harbor isn't trusted yet, keep
    /// checking (a cheap call every 2 s) so the shortcut works the moment it's granted.
    private func armHotKey() {
        if hotKey.install() { context?.logger.info("Dictation shortcut armed (listenOnly=\(hotKey.isListenOnly))", category: "dictation"); return }
        context?.logger.warning("Dictation shortcut needs Accessibility (trusted=\(AXIsProcessTrusted()), listen=\(CGPreflightListenEventAccess()), post=\(CGPreflightPostEventAccess()))", category: "dictation")
        controller.needs(.accessibility)
        accessibilityWatch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else { timer.invalidate(); return }
                if self.hotKey.install() {
                    timer.invalidate(); self.accessibilityWatch = nil
                    self.context?.logger.info("Dictation shortcut armed", category: "dictation")
                    if case .attention(.accessibility) = self.controller.phase { self.controller.cancel() }
                }
            }
        }
    }

    public func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
        guard kind == Self.widgetKind else { return nil }
        return AnyView(DictationWidgetView(controller: controller))
    }

    /// The buddy, sitting on the dock's edge above the Dictation tile.
    public func makeTileTopper(kind: String, context: DockItemContext) -> AnyView? {
        guard kind == Self.widgetKind else { return nil }
        return AnyView(DictationBuddyTopper(controller: controller, buddy: { [weak self] in self?.buddy }))
    }

    /// A click on the widget outside its buttons: start, stop, or fix what's wrong.
    public func handleTap(kind: String, context: InteractionContext) {
        guard kind == Self.widgetKind else { return }
        if !hotKey.isInstalled, controller.phase == .idle || controller.phase == .attention(.accessibility) {
            DictationHotKey.requestAccess()
            return
        }
        controller.toggle()
    }
}
