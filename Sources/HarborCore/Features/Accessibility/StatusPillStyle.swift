import Foundation

/// The small status pills in Settings and Extensions ("Allowed", "Error",
/// "Update"…): a tinted fill, text in the same hue made legible on it, and a
/// symbol, so the state never rests on colour alone (WCAG 1.4.1).
public enum StatusPillStyle: String, CaseIterable, Sendable {
    case positive, informational, warning, negative, neutral

    /// A different shape per state, read the same way in any colour vision.
    public var symbolName: String {
        switch self {
        case .positive: return "checkmark.circle.fill"
        case .informational: return "arrow.down.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .negative: return "xmark.octagon.fill"
        case .neutral: return "minus.circle.fill"
        }
    }

    /// The system colour the pill is tinted with.
    public var hue: RGBAColor {
        switch self {
        case .positive: return .systemGreen
        case .informational: return .systemBlue
        case .warning: return .systemOrange
        case .negative: return RGBAColor(hex: "#FF3B30")!
        case .neutral: return RGBAColor(hex: "#8E8E93")!
        }
    }

    /// Window and grouped-form backgrounds the pill sits on (macOS light/dark).
    public static func surfaces(dark: Bool) -> [RGBAColor] {
        dark ? [RGBAColor(hex: "#1E1E1E")!, RGBAColor(hex: "#2C2C2E")!, RGBAColor(hex: "#3A3A3C")!]
             : [.white, RGBAColor(hex: "#F2F2F7")!, RGBAColor(hex: "#E5E5EA")!]
    }

    /// Fill (translucent hue) and text colour (hue adjusted to 4.5:1 on that
    /// fill over every surface). Increase Contrast makes the fill stronger;
    /// the text is solved against it, so it stays legible.
    public func colors(dark: Bool, increaseContrast: Bool = false) -> (fill: RGBAColor, text: RGBAColor) {
        let fill = hue.withAlpha(increaseContrast ? 0.24 : (dark ? 0.2 : 0.14))
        let text = ContrastMath.legibleText(hue, on: Self.surfaces(dark: dark).map { [$0, fill] })
        return (fill, text)
    }
}

public extension ExtensionPillTone {
    var pillStyle: StatusPillStyle {
        switch self {
        case .installed: return .positive
        case .update: return .informational
        case .attention: return .warning
        case .error: return .negative
        case .disabled: return .neutral
        }
    }
}
