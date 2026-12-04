import AppKit

/// Reports whether macOS is in Dark Mode, now and whenever it changes, so the
/// dock can follow the system appearance (`DockAppearance.followSystemAppearance`).
///
/// Two sources, because each can miss a change: KVO on `NSApp.effectiveAppearance`
/// (updates when AppKit re-resolves the app's appearance) and the distributed
/// `AppleInterfaceThemeChangedNotification` (posted when the user, or Auto at
/// sunset, switches Light/Dark). Harbor never sets `NSApp.appearance`, so the
/// app's effective appearance is the system one.
@MainActor
final class SystemAppearanceObserver {
    private var observation: NSKeyValueObservation?
    private var themeObserver: NSObjectProtocol?
    private let onChange: (Bool) -> Void
    private var lastValue: Bool?

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        observation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } }
        }
        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in
            // The notification can arrive before NSApp re-resolves its appearance,
            // so read the user default it reflects; KVO confirms shortly after.
            MainActor.assumeIsolated { self?.report(Self.defaultsSayDark) }
        }
        refresh()
    }

    static var isSystemDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// `AppleInterfaceStyle` is "Dark" in Dark Mode and absent in Light Mode.
    static var defaultsSayDark: Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
    }

    func refresh() { report(Self.isSystemDark) }

    private func report(_ dark: Bool) {
        guard dark != lastValue else { return }
        lastValue = dark
        onChange(dark)
    }

    func stop() {
        observation?.invalidate(); observation = nil
        if let themeObserver { DistributedNotificationCenter.default().removeObserver(themeObserver) }
        themeObserver = nil
    }
}
