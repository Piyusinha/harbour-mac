import Foundation

/// A short live status an extension shows above an app's dock icon (LiveDock
/// board: "Exporting · 42 %", a call timer, a build tick or cross).
///
/// Text-only statuses draw as a pill beyond the icon; a status with a symbol and
/// no text draws as the small round chip at the icon's top-trailing corner.
public struct AppStatus: Codable, Hashable, Sendable {
    public enum Tone: String, Codable, CaseIterable, Hashable, Sendable {
        /// Dark translucent pill (default).
        case neutral
        /// Accent blue: something in progress.
        case accent
        /// Green: finished, call active.
        case success
        /// Orange: needs a look.
        case warning
        /// Red: failed, recording.
        case critical
    }

    /// Longest text drawn; longer text is cut with an ellipsis.
    public static let maxLength = 28

    public var text: String
    public var tone: Tone
    /// SF Symbol name drawn before the text (or alone, as a chip).
    public var symbolName: String?

    /// Text is sanitised: whitespace and newlines collapse to single spaces and
    /// the result is capped at `maxLength` characters.
    public init(text: String, tone: Tone = .neutral, symbolName: String? = nil) {
        self.text = Self.sanitized(text)
        self.tone = tone
        let symbol = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.symbolName = (symbol?.isEmpty ?? true) ? nil : symbol
    }

    /// Nothing to draw.
    public var isEmpty: Bool { text.isEmpty && symbolName == nil }
    /// Drawn as the round corner chip (symbol, no text) rather than a pill.
    public var isChip: Bool { text.isEmpty && symbolName != nil }

    public static func sanitized(_ raw: String) -> String {
        let collapsed = raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(maxLength - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Tolerant decoding (missing tone → neutral, unknown tone → neutral).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let tone = (try? c.decodeIfPresent(Tone.self, forKey: .tone)) ?? nil
        self.init(text: try c.decodeIfPresent(String.self, forKey: .text) ?? "",
                  tone: tone ?? .neutral,
                  symbolName: try c.decodeIfPresent(String.self, forKey: .symbolName))
    }

    /// Parses a loosely typed status (web/script bridges, manifests):
    /// `"Exporting"` or `{"text": "…", "tone": "success", "symbol": "checkmark"}`.
    /// Returns nil for null, empty or unparseable values (meaning "clear").
    public static func parse(_ value: JSONValue?) -> AppStatus? {
        guard let value else { return nil }
        if let s = value.stringValue {
            let status = AppStatus(text: s)
            return status.isEmpty ? nil : status
        }
        guard case .object(let o) = value else { return nil }
        let tone = o["tone"]?.stringValue.flatMap(Tone.init(rawValue:)) ?? .neutral
        let symbol = o["symbol"]?.stringValue ?? o["symbolName"]?.stringValue
        let status = AppStatus(text: o["text"]?.stringValue ?? "", tone: tone, symbolName: symbol)
        return status.isEmpty ? nil : status
    }
}

/// Geometry of the status pill beyond an icon, scaled from the 56 pt LiveDock
/// board (`DesignTokens` status pill: 12 pt semibold on a dark 70 % capsule):
/// 24 pt tall, 10 pt side padding, 6 pt beyond the icon.
public struct DockStatusPillMetrics: Equatable, Sendable {
    public var iconSize: Double
    public init(iconSize: Double) { self.iconSize = iconSize }

    public var height: Double { max(14, (iconSize * 24 / 56).rounded()) }
    public var fontSize: Double { max(9, (iconSize * 12 / 56).rounded()) }
    public var horizontalPadding: Double { max(5, (iconSize * 10 / 56).rounded()) }
    public var symbolSpacing: Double { max(2, (iconSize * 4 / 56).rounded()) }
    /// Gap between the icon and the pill.
    public var gap: Double { max(3, (iconSize * 6 / 56).rounded()) }
    /// The widest a pill may be (keeps neighbours' pills apart at rest).
    public var maxWidth: Double { (iconSize * 2.4).rounded() }
}
