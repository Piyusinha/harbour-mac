import SwiftUI
import AppKit
import HarborCore

/// The accessibility display options every Harbor surface draws with: the
/// system settings (System Settings › Accessibility › Display) or Harbor's own
/// switches (Settings › Accessibility), whichever asks for more.
///
/// `DockRootView` resolves them once and puts them in the environment, so
/// glass, pop-ups, tooltips and widget backgrounds agree.
public struct HarborAccessibilityOptions: Equatable, Sendable {
    public var reduceMotion: Bool
    public var reduceTransparency: Bool
    public var increaseContrast: Bool
    /// Multiplier for the dock's own label text (tooltips, status pills, pop-up rows).
    public var textScale: Double

    public init(reduceMotion: Bool = false, reduceTransparency: Bool = false, increaseContrast: Bool = false, textScale: Double = 1) {
        self.reduceMotion = reduceMotion; self.reduceTransparency = reduceTransparency
        self.increaseContrast = increaseContrast; self.textScale = textScale
    }

    /// Combines Harbor's switches, the system's options (`NSWorkspace`) and
    /// SwiftUI's environment values: any one being on turns the option on.
    public static func resolve(harborReduceMotion: Bool, harborReduceTransparency: Bool, harborIncreaseContrast: Bool,
                               systemReduceMotion: Bool, systemReduceTransparency: Bool, systemIncreaseContrast: Bool,
                               dynamicTypeSize: DynamicTypeSize = .large) -> HarborAccessibilityOptions {
        HarborAccessibilityOptions(
            reduceMotion: harborReduceMotion || systemReduceMotion,
            reduceTransparency: harborReduceTransparency || systemReduceTransparency,
            increaseContrast: harborIncreaseContrast || systemIncreaseContrast,
            textScale: DockTextScale.factor(step: DynamicTypeSize.allCases.firstIndex(of: dynamicTypeSize) ?? 3))
    }
}

private struct HarborAccessibilityOptionsKey: EnvironmentKey {
    static let defaultValue = HarborAccessibilityOptions()
}

public extension EnvironmentValues {
    /// Resolved accessibility options for Harbor's surfaces (set by the dock).
    var harborAccessibility: HarborAccessibilityOptions {
        get { self[HarborAccessibilityOptionsKey.self] }
        set { self[HarborAccessibilityOptionsKey.self] = newValue }
    }
}

/// `NSWorkspace`'s accessibility display options, kept current.
///
/// SwiftUI's environment values follow the same settings, but they reach a
/// view through its window, and the dock lives in a non-activating panel of an
/// agent app; reading `NSWorkspace` directly (and listening for its change
/// notification) makes sure the dock changes the moment the user flips a switch.
@MainActor
public final class SystemAccessibilitySettings: ObservableObject {
    public static let shared = SystemAccessibilitySettings()

    @Published public private(set) var reduceMotion: Bool
    @Published public private(set) var reduceTransparency: Bool
    @Published public private(set) var increaseContrast: Bool

    private var observer: NSObjectProtocol?

    private init() {
        let ws = NSWorkspace.shared
        reduceMotion = ws.accessibilityDisplayShouldReduceMotion
        reduceTransparency = ws.accessibilityDisplayShouldReduceTransparency
        increaseContrast = ws.accessibilityDisplayShouldIncreaseContrast
        observer = ws.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                     object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    public func refresh() {
        let ws = NSWorkspace.shared
        if reduceMotion != ws.accessibilityDisplayShouldReduceMotion { reduceMotion = ws.accessibilityDisplayShouldReduceMotion }
        if reduceTransparency != ws.accessibilityDisplayShouldReduceTransparency { reduceTransparency = ws.accessibilityDisplayShouldReduceTransparency }
        if increaseContrast != ws.accessibilityDisplayShouldIncreaseContrast { increaseContrast = ws.accessibilityDisplayShouldIncreaseContrast }
    }
}

/// Keyboard focus ring for dock items (canvas, Keyboard focus card: 3 pt white
/// then 3 pt #0A84FF), visible on any wallpaper because of the white inner ring.
public struct DockFocusRing: View {
    public var cornerRadius: CGFloat
    public init(cornerRadius: CGFloat) { self.cornerRadius = cornerRadius }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.inset(by: -1.5).stroke(Color.white, lineWidth: 3)
            shape.inset(by: -4.5).stroke(DesignTokens.Colors.accent, lineWidth: 3)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
