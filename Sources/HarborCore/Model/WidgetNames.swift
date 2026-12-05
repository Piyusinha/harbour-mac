import Foundation

/// People-facing widget names: built-in widgets by their real names, others
/// from their kind ("music.nowPlaying" never shows). The extension registry
/// has the manifest's names and prefers those where it can.
public enum WidgetNames {
    /// Built-in plug-ins that aren't `BuiltinWidget`s.
    static let known: [String: String] = ["harbor.claude-status/sessions": "Agents", "harbor.dictation/recording": "Dictation"]

    public static func name(extensionID: String, kind: String) -> String {
        if extensionID == BuiltinWidget.extensionID, let w = BuiltinWidget(rawValue: kind) { return w.displayName }
        if let n = known[extensionID + "/" + kind] { return n }
        return readable(kind)
    }

    /// "weather.current" → "Weather Current", "nowPlaying" → "Now Playing".
    public static func readable(_ kind: String) -> String {
        var words: [String] = []
        var current = ""
        for ch in kind {
            if ch == "." || ch == "-" || ch == "_" || ch == " " {
                if !current.isEmpty { words.append(current); current = "" }
            } else if ch.isUppercase, let last = current.last, last.isLowercase {
                words.append(current); current = String(ch)
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { words.append(current) }
        return words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}
