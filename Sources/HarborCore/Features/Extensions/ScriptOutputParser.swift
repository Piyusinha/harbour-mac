import Foundation

/// What a script extension printed, normalised into a single model that the
/// host renders with declarative templates.
///
/// Scripts may print either
/// - **JSON** (an object):
///   `{"title": "42", "subtitle": "stars", "value": "1.2k", "progress": 0.4,
///     "symbol": "star.fill", "color": "#FFD60A", "badge": "3", "href": "https://…",
///     "items": [{"title": "repo", "value": "12", "symbol": "book", "progress": 0.2}]}`
/// - **SwiftBar-style text**: header lines, then `---`, then body lines. Each line
///   may carry `| key=value` parameters (`sfimage`, `color`, `href`, `progress`,
///   `value`, `badge`, and SwiftBar's `bash`/`shell` + `param1…N` + `refresh` actions).
///   The first header line is the title, the second the subtitle.
///   Body lines become `items`; nested `--` lines are flattened. (Format popularised by
///   BitBar/SwiftBar, MIT — this is an independent implementation.)
///
/// JSON output may also carry `"status"`: a pill above an app's dock icon
/// (`{"app": "com.apple.FinalCut", "text": "Exporting · 42 %", "tone": "accent",
/// "symbol": "film"}`), or an array of them. `text` and `symbol` both missing or
/// empty clears that app's pill. See `ScriptStatusUpdate`.
public struct ScriptWidgetOutput: Hashable, Codable, Sendable {
    public struct Item: Hashable, Codable, Sendable {
        public var title: String
        public var value: String?
        public var symbol: String?
        public var color: RGBAColor?
        public var progress: Double?
        public var href: String?
        /// Runs when this line is tapped (SwiftBar `bash=`; see `ScriptOutputAction`).
        public var action: ScriptOutputAction?
        public init(title: String, value: String? = nil, symbol: String? = nil, color: RGBAColor? = nil, progress: Double? = nil, href: String? = nil,
                    action: ScriptOutputAction? = nil) {
            self.title = title; self.value = value; self.symbol = symbol; self.color = color; self.progress = progress; self.href = href
            self.action = action
        }
    }

    public var title: String
    public var subtitle: String?
    public var value: String?
    /// 0...1
    public var progress: Double?
    public var symbol: String?
    public var color: RGBAColor?
    public var badge: String?
    public var href: String?
    public var items: [Item]
    /// Optional message when there is nothing to show (renders the empty phase).
    public var empty: String?
    /// Optional error message to show (renders the error phase).
    public var error: String?
    /// Status pills to set (or clear) above app icons in the dock.
    public var statuses: [ScriptStatusUpdate]
    /// Runs when the widget is tapped (SwiftBar `bash=` on the first line, or JSON `"bash"`).
    public var action: ScriptOutputAction?

    public init(title: String = "", subtitle: String? = nil, value: String? = nil, progress: Double? = nil, symbol: String? = nil,
                color: RGBAColor? = nil, badge: String? = nil, href: String? = nil, items: [Item] = [], empty: String? = nil, error: String? = nil,
                statuses: [ScriptStatusUpdate] = [], action: ScriptOutputAction? = nil) {
        self.title = title; self.subtitle = subtitle; self.value = value; self.progress = progress; self.symbol = symbol
        self.color = color; self.badge = badge; self.href = href; self.items = items; self.empty = empty; self.error = error
        self.statuses = statuses; self.action = action
    }

    /// True when there is nothing meaningful to draw.
    public var isEmpty: Bool { title.isEmpty && value == nil && progress == nil && items.isEmpty && symbol == nil }
}

/// One status pill a script (or web page) asks Harbor to show above an app's
/// dock icon. `status == nil` clears the pill for that app.
public struct ScriptStatusUpdate: Hashable, Codable, Sendable {
    public var bundleID: String
    public var status: AppStatus?
    public init(bundleID: String, status: AppStatus?) { self.bundleID = bundleID; self.status = status }

    /// At most this many pills per run (protects the dock from runaway output).
    public static let maxPerOutput = 8

    /// Keys accepted for the app: `app`, `bundleID`, `bundleId`, `bundle_id`.
    static func bundleID(in o: [String: JSONValue]) -> String? {
        for key in ["app", "bundleID", "bundleId", "bundle_id"] {
            if let s = o[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        }
        return nil
    }

    /// Parses `{"app": "com.x", "text": "…", "tone": "success", "symbol": "checkmark"}`
    /// or an array of those. Entries without an app are dropped; an entry with no
    /// text and no symbol (or `"clear": true`) clears that app's pill.
    public static func parseList(_ value: JSONValue?) -> [ScriptStatusUpdate] {
        guard let value else { return [] }
        let entries: [JSONValue]
        switch value {
        case .array(let a): entries = a
        case .object: entries = [value]
        default: return []
        }
        var out: [ScriptStatusUpdate] = []
        for entry in entries {
            guard case .object(let o) = entry, let app = bundleID(in: o) else { continue }
            // JSONSerialization may hand booleans over as numbers (NSNumber), so accept 1 too.
            let clear = o["clear"]?.boolValue == true || o["clear"]?.doubleValue == 1
            let update = ScriptStatusUpdate(bundleID: app, status: clear ? nil : AppStatus.parse(entry))
            if let i = out.firstIndex(where: { $0.bundleID == app }) { out[i] = update } else { out.append(update) }
            if out.count == maxPerOutput { break }
        }
        return out
    }
}

public enum ScriptOutputError: Error, Equatable, Sendable {
    case emptyOutput
    case invalidJSON(String)
}

public enum ScriptOutputParser {
    /// Maximum output we look at; anything longer is truncated (protects the UI).
    public static let maxBytes = 64 * 1024

    public static func parse(_ data: Data) throws -> ScriptWidgetOutput {
        return try parse(decodeText(data.prefix(maxBytes)))
    }

    /// UTF-8 first. Truncating at `maxBytes` can split a multi-byte character, so
    /// up to three trailing bytes are dropped before giving up on UTF-8; then
    /// Latin-1, then a lossy UTF-8 decode (never fails).
    static func decodeText(_ slice: Data) -> String {
        for drop in 0...min(3, slice.count) {
            if let s = String(data: slice.dropLast(drop), encoding: .utf8) { return s }
        }
        if let s = String(data: slice, encoding: .isoLatin1) { return s }
        return String(decoding: slice, as: UTF8.self)
    }

    public static func parse(_ text: String) throws -> ScriptWidgetOutput {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ScriptOutputError.emptyOutput }
        if trimmed.hasPrefix("{") { return try parseJSON(trimmed) }
        return parseText(trimmed)
    }

    // MARK: JSON

    static func parseJSON(_ text: String) throws -> ScriptWidgetOutput {
        let obj: Any
        do { obj = try JSONSerialization.jsonObject(with: Data(text.utf8)) }
        catch { throw ScriptOutputError.invalidJSON(String(describing: error)) }
        guard let dict = obj as? [String: Any] else { throw ScriptOutputError.invalidJSON("top level must be an object") }
        let v = JSONValue(any: dict)
        var out = ScriptWidgetOutput()
        out.title = string(v["title"]) ?? ""
        out.subtitle = string(v["subtitle"])
        out.value = string(v["value"])
        out.progress = number(v["progress"]).map { $0.clamped(to: 0...1) }
        out.symbol = string(v["symbol"]) ?? string(v["sfimage"])
        out.color = string(v["color"]).flatMap { RGBAColor(hex: $0) }
        out.badge = string(v["badge"])
        out.href = string(v["href"])
        out.empty = string(v["empty"])
        out.error = string(v["error"])
        out.statuses = ScriptStatusUpdate.parseList(v["status"] ?? v["statuses"])
        out.action = ScriptOutputAction.fromJSON(v)
        out.items = (v["items"]?.arrayValue ?? []).prefix(50).compactMap { item -> ScriptWidgetOutput.Item? in
            if let s = item.stringValue { return .init(title: s) }
            guard item.objectValue != nil else { return nil }
            return .init(title: string(item["title"]) ?? "",
                         value: string(item["value"]),
                         symbol: string(item["symbol"]) ?? string(item["sfimage"]),
                         color: string(item["color"]).flatMap { RGBAColor(hex: $0) },
                         progress: number(item["progress"]).map { $0.clamped(to: 0...1) },
                         href: string(item["href"]),
                         action: ScriptOutputAction.fromJSON(item))
        }
        return out
    }

    /// Accepts strings and numbers (numbers are formatted without a trailing ".0").
    private static func string(_ v: JSONValue?) -> String? {
        switch v {
        case .string(let s)?: return s
        case .number(let n)?: return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .bool(let b)?: return b ? "true" : "false"
        default: return nil
        }
    }

    private static func number(_ v: JSONValue?) -> Double? {
        switch v {
        case .number(let n)?: return n
        case .string(let s)?: return parseNumber(s)
        default: return nil
        }
    }

    // MARK: SwiftBar-style text

    static func parseText(_ text: String) -> ScriptWidgetOutput {
        var header: [(String, [String: String])] = []
        var body: [(String, [String: String])] = []
        var inBody = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line == "---" { inBody = true; continue }
            var content = line
            // Flatten submenu markers ("--", "----", …) used by SwiftBar. The bare
            // "---" separator was handled above, so every leading "--" pair is a level.
            while content.hasPrefix("--") { content = String(content.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            let parsed = splitParams(content)
            if inBody { body.append(parsed) } else { header.append(parsed) }
        }
        var out = ScriptWidgetOutput()
        if let first = header.first {
            out.title = first.0
            out.symbol = first.1["sfimage"] ?? first.1["symbol"]
            out.color = first.1["color"].flatMap { RGBAColor(hex: $0) }
            out.href = first.1["href"]
            out.value = first.1["value"]
            out.badge = first.1["badge"]
            out.progress = first.1["progress"].flatMap(parseNumber).map { $0.clamped(to: 0...1) }
            out.action = ScriptOutputAction.fromParams(first.1)
        }
        if header.count > 1 { out.subtitle = header[1].0 }
        out.items = body.prefix(50).map { title, p in
            .init(title: title, value: p["value"], symbol: p["sfimage"] ?? p["symbol"], color: p["color"].flatMap { RGBAColor(hex: $0) },
                  progress: p["progress"].flatMap(parseNumber).map { $0.clamped(to: 0...1) }, href: p["href"],
                  action: ScriptOutputAction.fromParams(p))
        }
        return out
    }

    /// Splits `Title | key=value key2="quoted value"` into title and lower-cased params.
    public static func splitParams(_ line: String) -> (String, [String: String]) {
        guard let bar = line.range(of: "|") else { return (line, [:]) }
        let title = line[..<bar.lowerBound].trimmingCharacters(in: .whitespaces)
        return (title, parseParams(String(line[bar.upperBound...])))
    }

    public static func parseParams(_ s: String) -> [String: String] {
        var params: [String: String] = [:]
        let chars = Array(s)
        var i = 0
        func skipSpace() { while i < chars.count, chars[i] == " " || chars[i] == "\t" { i += 1 } }
        while i < chars.count {
            skipSpace()
            guard i < chars.count else { break }
            let keyStart = i
            while i < chars.count, chars[i] != "=", chars[i] != " " { i += 1 }
            guard i < chars.count, chars[i] == "=" else {
                // A bare word without "=": skip it.
                while i < chars.count, chars[i] != " " { i += 1 }
                continue
            }
            let key = String(chars[keyStart..<i]).lowercased()
            i += 1
            var value = ""
            if i < chars.count, chars[i] == "\"" || chars[i] == "'" {
                let q = chars[i]; i += 1
                while i < chars.count {
                    if chars[i] == "\\", i + 1 < chars.count { value.append(chars[i + 1]); i += 2; continue }
                    if chars[i] == q { i += 1; break }
                    value.append(chars[i]); i += 1
                }
            } else {
                while i < chars.count, chars[i] != " ", chars[i] != "\t" { value.append(chars[i]); i += 1 }
            }
            if !key.isEmpty { params[key] = value }
        }
        return params
    }

    /// Parses "0.4", "40%", " 1 ".
    static func parseNumber(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("%"), let n = Double(t.dropLast()) { return n / 100 }
        return Double(t)
    }
}
