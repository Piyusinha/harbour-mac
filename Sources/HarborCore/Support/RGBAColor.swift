import Foundation

/// A platform-neutral colour, stored as sRGB components in 0...1.
public struct RGBAColor: Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red.clamped(to: 0...1)
        self.green = green.clamped(to: 0...1)
        self.blue = blue.clamped(to: 0...1)
        self.alpha = alpha.clamped(to: 0...1)
    }

    /// Parses `#RGB`, `#RRGGBB` or `#RRGGBBAA` (the `#` is optional).
    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        if s.count == 6 {
            self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
        } else {
            self.init(red: Double((v >> 24) & 0xFF) / 255, green: Double((v >> 16) & 0xFF) / 255, blue: Double((v >> 8) & 0xFF) / 255, alpha: Double(v & 0xFF) / 255)
        }
    }

    public var hexString: String {
        let r = Int((red * 255).rounded()), g = Int((green * 255).rounded()), b = Int((blue * 255).rounded())
        if alpha >= 0.999 { return String(format: "#%02X%02X%02X", r, g, b) }
        return String(format: "#%02X%02X%02X%02X", r, g, b, Int((alpha * 255).rounded()))
    }

    public func withAlpha(_ a: Double) -> RGBAColor { RGBAColor(red: red, green: green, blue: blue, alpha: a) }

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(red) + 0.7152 * lin(green) + 0.0722 * lin(blue)
    }

    /// Whether text placed on this colour should be dark for legibility.
    public var prefersDarkForeground: Bool { luminance > 0.45 }

    /// Linear interpolation between two colours.
    public func mixed(with other: RGBAColor, amount t: Double) -> RGBAColor {
        let t = t.clamped(to: 0...1)
        return RGBAColor(red: red + (other.red - red) * t, green: green + (other.green - green) * t,
                         blue: blue + (other.blue - blue) * t, alpha: alpha + (other.alpha - alpha) * t)
    }

    // Apple system palette (light appearance values).
    public static let systemBlue = RGBAColor(hex: "#0A84FF")!
    public static let systemPink = RGBAColor(hex: "#FF375F")!
    public static let systemGreen = RGBAColor(hex: "#30D158")!
    public static let systemPurple = RGBAColor(hex: "#BF5AF2")!
    public static let systemOrange = RGBAColor(hex: "#FF9F0A")!
    public static let systemTeal = RGBAColor(hex: "#40C8E0")!
    public static let systemYellow = RGBAColor(hex: "#FFD60A")!
    public static let systemRed = RGBAColor(hex: "#FF453A")!
    public static let systemIndigo = RGBAColor(hex: "#5E5CE6")!
    public static let white = RGBAColor(red: 1, green: 1, blue: 1)
    public static let black = RGBAColor(red: 0, green: 0, blue: 0)

    /// The swatches offered for Tinted glass.
    public static let tintSwatches: [RGBAColor] = [.systemBlue, .systemPink, .systemGreen, .systemPurple, .systemOrange, .systemTeal, .systemYellow, .systemIndigo]
}

extension Comparable {
    @inlinable public func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
