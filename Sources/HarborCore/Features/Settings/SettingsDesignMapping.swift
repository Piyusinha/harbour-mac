import Foundation

// Small pure mappings between the approved design's controls and the model,
// used by Settings, edit mode, the gallery and onboarding.

/// Swatch lists in the order the design shows them.
public enum SettingsSwatches {
    /// Appearance › Tint colour: Blue, Indigo, Purple, Pink, Orange, Yellow, Green, Teal.
    public static let dockTints: [RGBAColor] = [
        .systemBlue, .systemIndigo, .systemPurple, .systemPink, .systemOrange, .systemYellow, .systemGreen, .systemTeal,
    ]
    /// Widget style pop-over › Accent: blue, green, orange, pink, purple.
    public static let widgetAccents: [RGBAColor] = [.systemBlue, .systemGreen, .systemOrange, .systemPink, .systemPurple]
}

/// Layout › Size: a Magnification switch plus an amount slider (0...1) over the three levels.
public enum MagnificationControl {
    public static func isOn(_ level: MagnificationLevel) -> Bool { level != .off }

    /// Slider position for a level (off shows the medium position, greyed out).
    public static func amount(for level: MagnificationLevel) -> Double {
        switch level {
        case .small: return 0
        case .medium, .off: return 0.5
        case .large: return 1
        }
    }

    /// Nearest level for a slider position.
    public static func level(forAmount amount: Double) -> MagnificationLevel {
        if amount < 0.25 { return .small }
        if amount < 0.75 { return .medium }
        return .large
    }

    /// Turning the switch on from off picks Medium; turning it off picks Off.
    public static func toggled(_ on: Bool, current: MagnificationLevel) -> MagnificationLevel {
        guard on else { return .off }
        return current == .off ? .medium : current
    }
}

/// Layout › Details: "Show indicators for open apps".
public enum IndicatorControl {
    public static func isShown(_ style: RunningIndicatorStyle) -> Bool { style != .none }

    public static func toggled(_ on: Bool, current: RunningIndicatorStyle) -> RunningIndicatorStyle {
        guard on else { return .none }
        return current == .none ? .dot : current
    }

    /// Styles offered once indicators are shown.
    public static let visibleStyles: [RunningIndicatorStyle] = [.dot, .line, .glow]
}

/// Appearance › "Widgets match the dock material".
public enum WidgetMaterialMatch {
    public static func matchesDock(_ tone: WidgetTone) -> Bool { tone == .automatic }

    /// Turning matching off keeps today's look by pinning the resolved tone.
    public static func tone(matching: Bool, current: WidgetTone, material: DockMaterial) -> WidgetTone {
        if matching { return .automatic }
        return current == .automatic ? current.resolved(for: material) : current
    }
}

/// The permissions shown in onboarding step 2, with the design's short copy.
public enum OnboardingPermissions {
    public static let list: [SystemPermission] = [.accessibility, .automationMusic, .location, .calendar]

    public static func title(for p: SystemPermission) -> String {
        switch p {
        case .automationMusic, .automationSpotify: return "Music and Spotify"
        default: return PermissionExplainer.info(for: p).title
        }
    }

    public static func note(for p: SystemPermission) -> String {
        switch p {
        case .accessibility: return "Needed now: reads windows, hides the system Dock"
        case .automationMusic, .automationSpotify: return "Asked when you add Now Playing"
        case .location: return "Asked when you add Weather"
        case .calendar: return "Asked when you add Calendar"
        case .screenRecording: return "Asked when you turn on window previews"
        case .fullDiskAccess: return "Asked when a stack needs a protected folder"
        }
    }
}

/// Gallery sidebar chip colours.
public enum WidgetChipPalette {
    public static func color(extensionID: String, kind: String) -> RGBAColor {
        if extensionID == BuiltinWidget.extensionID, let builtin = BuiltinWidget(rawValue: kind) {
            switch builtin {
            case .analogClock: return RGBAColor(hex: "#8E8E93")!
            case .digitalClock: return RGBAColor(hex: "#2C2C2E")!
            case .nowPlaying: return .systemPink
            case .calendarDate: return .systemRed
            case .weather: return .systemBlue
            case .systemStats: return .systemGreen
            case .focusTimer: return .systemOrange
            case .pixelPet: return RGBAColor(hex: "#FF8A65")!
            case .gif: return .systemPurple
            case .timeWeather: return .systemTeal
            }
        }
        // Stable colour for extension widgets: a simple deterministic hash.
        let palette = SettingsSwatches.dockTints
        var hash: UInt32 = 5381
        for byte in "\(extensionID)/\(kind)".utf8 { hash = (hash &* 33) &+ UInt32(byte) }
        return palette[Int(hash % UInt32(palette.count))]
    }
}

/// Copy used by the edit-mode toolbar and gallery.
public enum EditModeCopy {
    /// "Editing dock · Home space" (no doubled "space" for names that already end with it).
    public static func title(spaceName: String) -> String {
        let name = spaceName.trimmingCharacters(in: .whitespaces)
        if name.lowercased().hasSuffix("space") { return "Editing dock · \(name)" }
        return "Editing dock · \(name) space"
    }

    public static func dragHint(rowMode: RowMode) -> String {
        rowMode == .two ? "or drag the preview into either row" : "or drag the preview into the dock"
    }
}

/// Layout › "Widget row height" (canvas value: "1.2 × icon size").
public enum WidgetRowHeightControl {
    /// Choices offered in the pop-up menu.
    public static let options: [Double] = [1.0, 1.1, 1.2, 1.3, 1.4, 1.5]

    /// "1.2 × icon size", "1 × icon size".
    public static func label(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
        return "\(text) × icon size"
    }

    /// Nearest offered option, so an odd stored value still selects a menu item.
    public static func nearestOption(_ value: Double) -> Double {
        options.min { abs($0 - value) < abs($1 - value) } ?? DockAppearance.defaultWidgetRowHeight
    }
}

/// Appearance › "Follow system appearance" (canvas: "Light by day, Dark at night").
public enum FollowSystemAppearanceCopy {
    public static let title = "Follow system appearance"
    public static let subtitle = "Light by day, Dark at night"

    /// Footnote shown while the toggle is on but the material ignores it.
    public static func note(followSystem: Bool, material: DockMaterial) -> String? {
        guard followSystem, material == .clear || material == .tinted else { return nil }
        return "\(material.displayName) glass looks the same in Light and Dark. Pick Light or Dark to follow the system."
    }
}
