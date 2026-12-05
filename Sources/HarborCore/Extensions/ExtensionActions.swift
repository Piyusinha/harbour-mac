import Foundation

/// What happens when a widget or dock item is tapped, or files are dropped on it.
///
/// Declared in `manifest.json`:
///
/// ```json
/// "actions": { "onTap": "counter.sh --tap", "onDrop": "counter.sh --drop", "refresh": true }
/// ```
///
/// - Script extensions give a **command**: a program inside the extension folder plus
///   arguments, split like a shell would split words (quotes and backslashes) but never
///   run through a shell: no variables, globs, pipes or `;`. Dropped files are appended
///   as extra arguments, one per file.
/// - Web and native extensions give `true`: they handle the event in code
///   (`harbor.onTap`/`harbor.onDrop`, `HarborExtension.handleTap`/`handleDrop`).
///   `"onDrop": true` is also what makes the dock highlight the tile while files are
///   dragged over it.
public struct ExtensionActions: Codable, Hashable, Sendable {
    public var onTap: ExtensionActionHook?
    public var onDrop: ExtensionActionHook?
    /// Script extensions: run the widget script again after a hook finished (default true).
    public var refresh: Bool?

    public init(onTap: ExtensionActionHook? = nil, onDrop: ExtensionActionHook? = nil, refresh: Bool? = nil) {
        self.onTap = onTap; self.onDrop = onDrop; self.refresh = refresh
    }

    public var isEmpty: Bool { onTap == nil && onDrop == nil }
    public var refreshesAfterHook: Bool { refresh ?? true }

    enum CodingKeys: String, CodingKey { case onTap, onDrop, refresh }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        onTap = try Self.decodeHook(c, .onTap)
        onDrop = try Self.decodeHook(c, .onDrop)
        refresh = try c.decodeIfPresent(Bool.self, forKey: .refresh)
    }

    /// A string is a command, `true` means "handled in code", `false`/null/missing means none.
    private static func decodeHook(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> ExtensionActionHook? {
        guard c.contains(key), try !c.decodeNil(forKey: key) else { return nil }
        if let flag = try? c.decode(Bool.self, forKey: key) { return flag ? .handled : nil }
        if let command = try? c.decode(String.self, forKey: key) { return .command(command) }
        throw DecodingError.dataCorruptedError(forKey: key, in: c,
                                               debugDescription: "expected a command string (script extensions) or true (web/native)")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(onTap, forKey: .onTap)
        try c.encodeIfPresent(onDrop, forKey: .onDrop)
        try c.encodeIfPresent(refresh, forKey: .refresh)
    }
}

/// One interaction hook in `manifest.actions`.
public enum ExtensionActionHook: Hashable, Sendable, Codable {
    /// Script extensions: a command line run in the extension folder.
    case command(String)
    /// Web/native extensions: the extension handles the event in code.
    case handled

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let flag = try? c.decode(Bool.self), flag { self = .handled; return }
        self = .command(try c.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .command(let s): try c.encode(s)
        case .handled: try c.encode(true)
        }
    }

    public var command: String? { if case .command(let s) = self { return s }; return nil }
}

// MARK: - Command lines

/// Splits hook commands (`"tap.sh --name 'Big file'"`) into a program and arguments,
/// with shell-like quoting but **no shell**: `$VAR`, `*`, `|`, `;`, `&&` and backticks are
/// plain characters. Rules: whitespace separates words; `'…'` is literal; inside `"…"` a
/// backslash escapes `"` and `\`; outside quotes a backslash escapes the next character.
public enum ExtensionCommandLine {
    public enum ParseError: Error, Equatable, Sendable, CustomStringConvertible {
        case empty
        case unterminatedQuote
        case trailingBackslash
        case invalidCharacter
        case unsafeProgram(String)

        public var description: String {
            switch self {
            case .empty: return "the command is empty"
            case .unterminatedQuote: return "a quote is never closed"
            case .trailingBackslash: return "the command ends with a backslash"
            case .invalidCharacter: return "the command contains a NUL character"
            case .unsafeProgram(let p): return "'\(p)' must be a file inside the extension folder (no '..', '/' or '~' at the start)"
            }
        }
    }

    /// Longest command accepted (characters).
    public static let maxLength = 4_096

    public static func split(_ line: String) throws -> [String] {
        guard !line.contains("\0") else { throw ParseError.invalidCharacter }
        var words: [String] = []
        var current = ""
        var inWord = false
        var it = Array(line.prefix(maxLength)).makeIterator()
        while let ch = it.next() {
            switch ch {
            case " ", "\t", "\n", "\r":
                if inWord { words.append(current); current = ""; inWord = false }
            case "'":
                inWord = true
                var closed = false
                while let c = it.next() { if c == "'" { closed = true; break }; current.append(c) }
                if !closed { throw ParseError.unterminatedQuote }
            case "\"":
                inWord = true
                var closed = false
                while let c = it.next() {
                    if c == "\"" { closed = true; break }
                    if c == "\\" {
                        guard let next = it.next() else { throw ParseError.unterminatedQuote }
                        if next != "\"" && next != "\\" { current.append("\\") }
                        current.append(next)
                    } else {
                        current.append(c)
                    }
                }
                if !closed { throw ParseError.unterminatedQuote }
            case "\\":
                guard let next = it.next() else { throw ParseError.trailingBackslash }
                inWord = true
                current.append(next)
            default:
                inWord = true
                current.append(ch)
            }
        }
        if inWord { words.append(current) }
        guard !words.isEmpty, !words[0].isEmpty else { throw ParseError.empty }
        return words
    }

    /// The program path normalised for a lookup in the extension folder (`./x.sh` → `x.sh`),
    /// or nil if it would leave the folder.
    public static func relativeProgram(_ program: String) -> String? {
        var p = program
        while p.hasPrefix("./") { p.removeFirst(2) }
        guard !p.isEmpty, !p.hasPrefix("/"), !p.hasPrefix("~"), !p.contains("\\"), !p.contains("\0"), p.count <= 255,
              !p.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0 == ".." || $0.isEmpty }) else { return nil }
        return p
    }

    /// Parses a manifest hook command: the first word must be a file inside the extension folder.
    public static func parseHook(_ line: String) throws -> (program: String, arguments: [String]) {
        let words = try split(line)
        guard let program = relativeProgram(words[0]) else { throw ParseError.unsafeProgram(words[0]) }
        return (program, Array(words.dropFirst()))
    }
}

// MARK: - Script output actions (SwiftBar `bash=`)

/// A command attached to script output: SwiftBar-style `bash=… param1=… refresh=true`
/// on a text line, or `"bash": "…", "params": [...]` in JSON. Runs when that line (or
/// the widget) is tapped; the program is a file in the extension folder or an absolute
/// path, started directly with the params as arguments (never through a shell).
public struct ScriptOutputAction: Hashable, Codable, Sendable {
    public var program: String
    public var arguments: [String]
    /// Run the widget script again once the action finished (`refresh=true`).
    public var refresh: Bool

    public init(program: String, arguments: [String] = [], refresh: Bool = false) {
        self.program = program; self.arguments = arguments; self.refresh = refresh
    }

    /// At most this many `paramN` arguments are passed.
    public static let maxArguments = 64

    /// A program is accepted if it is absolute (`/usr/bin/open`) or inside the folder.
    static func acceptedProgram(_ raw: String) -> String? {
        let p = raw.trimmingCharacters(in: .whitespaces)
        if p.hasPrefix("/") { return p.contains("\0") || p.split(separator: "/").contains("..") ? nil : p }
        return ExtensionCommandLine.relativeProgram(p)
    }

    /// From SwiftBar parameters (lower-cased keys): `bash` (alias `shell`), `param1`…`paramN`
    /// in numeric order, `refresh=true`. `terminal=` is ignored: Harbor never opens Terminal.
    public static func fromParams(_ params: [String: String]) -> ScriptOutputAction? {
        guard let raw = params["bash"] ?? params["shell"], let program = acceptedProgram(raw) else { return nil }
        let args = params.compactMap { key, value -> (Int, String)? in
            guard key.hasPrefix("param"), let n = Int(key.dropFirst(5)), n >= 0 else { return nil }
            return (n, value)
        }.sorted { $0.0 < $1.0 }.prefix(maxArguments).map(\.1)
        return ScriptOutputAction(program: program, arguments: args, refresh: params["refresh"]?.lowercased() == "true")
    }

    /// From a JSON object: `"bash"` (alias `"shell"`), `"params": [...]` or `"param1"`…, `"refresh": true`.
    static func fromJSON(_ o: JSONValue) -> ScriptOutputAction? {
        guard case .object(let dict) = o, let raw = (dict["bash"] ?? dict["shell"])?.stringValue,
              let program = acceptedProgram(raw) else { return nil }
        var args: [String]
        if let list = dict["params"]?.arrayValue {
            args = list.prefix(maxArguments).compactMap(Self.argument)
        } else {
            args = dict.compactMap { key, value -> (Int, String)? in
                guard key.hasPrefix("param"), let n = Int(key.dropFirst(5)), let s = Self.argument(value) else { return nil }
                return (n, s)
            }.sorted { $0.0 < $1.0 }.prefix(maxArguments).map(\.1)
        }
        let refresh = dict["refresh"]?.boolValue == true || dict["refresh"]?.doubleValue == 1
        return ScriptOutputAction(program: program, arguments: args, refresh: refresh)
    }

    private static func argument(_ v: JSONValue) -> String? {
        switch v {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }
}

// MARK: - Resolving taps and drops for script extensions

/// Why a script runs: the widget refresh (no event) or a hook.
public enum ScriptEvent: String, Hashable, Sendable {
    case tap, drop
}

/// A program to run for a tap or drop, resolved against the manifest and last output.
public struct ScriptInvocation: Hashable, Sendable {
    /// Relative to the extension folder, or absolute (output actions only).
    public var program: String
    public var arguments: [String]
    public var event: ScriptEvent
    /// Re-run the widget script afterwards.
    public var refreshAfter: Bool

    public init(program: String, arguments: [String], event: ScriptEvent, refreshAfter: Bool) {
        self.program = program; self.arguments = arguments; self.event = event; self.refreshAfter = refreshAfter
    }

    /// The file to execute; nil if a relative program would resolve outside `folder`.
    public func executableURL(folder: URL) -> URL? {
        if program.hasPrefix("/") { return URL(fileURLWithPath: program) }
        return ExtensionPaths.entryURL(folder: folder, entry: program)
    }

    /// Extra environment for the run (on top of `ExtensionPolicy.scriptEnvironment`).
    public var environment: [String: String] {
        var env = ["HARBOR_EVENT": event.rawValue]
        if event == .drop { env["HARBOR_DROPPED_COUNT"] = String(max(0, arguments.count)) }
        return env
    }
}

/// What a tap on a script widget does.
public enum ScriptTapResolution: Hashable, Sendable {
    case openURL(String)
    case run(ScriptInvocation)
    case none
}

/// Pure decision logic for script taps and drops (the host runs the result).
public enum ScriptInteraction {
    /// At most this many dropped files are passed as arguments.
    public static let maxDroppedFiles = 256

    /// Precedence: the tapped line's `bash=` then `href`, then the widget's `bash=` then
    /// `href`, then `manifest.actions.onTap`. A tapped line with neither falls back to the
    /// widget, so tapping anywhere on the tile does the same thing.
    public static func tap(output: ScriptWidgetOutput?, itemIndex: Int? = nil, actions: ExtensionActions?) -> ScriptTapResolution {
        if let output {
            if let i = itemIndex, output.items.indices.contains(i) {
                let item = output.items[i]
                if let a = item.action { return .run(invocation(a)) }
                if let href = item.href { return .openURL(href) }
            }
            if let a = output.action { return .run(invocation(a)) }
            if let href = output.href { return .openURL(href) }
        }
        if let command = actions?.onTap?.command, let parsed = try? ExtensionCommandLine.parseHook(command) {
            return .run(ScriptInvocation(program: parsed.program, arguments: parsed.arguments, event: .tap,
                                         refreshAfter: actions?.refreshesAfterHook ?? true))
        }
        return .none
    }

    /// The `onDrop` command with the dropped files appended (absolute paths only, NUL-free,
    /// at most `maxDroppedFiles`). nil when the manifest has no drop command or nothing usable was dropped.
    public static func drop(paths: [String], actions: ExtensionActions?) -> ScriptInvocation? {
        guard let command = actions?.onDrop?.command, let parsed = try? ExtensionCommandLine.parseHook(command) else { return nil }
        let files = sanitizedPaths(paths)
        guard !files.isEmpty else { return nil }
        return ScriptInvocation(program: parsed.program, arguments: parsed.arguments + files, event: .drop,
                                refreshAfter: actions?.refreshesAfterHook ?? true)
    }

    static func sanitizedPaths(_ paths: [String]) -> [String] {
        Array(paths.filter { $0.hasPrefix("/") && !$0.contains("\0") }.prefix(maxDroppedFiles))
    }

    private static func invocation(_ a: ScriptOutputAction) -> ScriptInvocation {
        ScriptInvocation(program: a.program, arguments: a.arguments, event: .tap, refreshAfter: a.refresh)
    }
}

// MARK: - Web events (host → page)

/// Events Harbor delivers to a web widget's `harbor.onTap` / `harbor.onDrop` listeners.
public enum WebBridgeEvent: Hashable, Sendable {
    /// The tile was activated from the keyboard or VoiceOver (mouse clicks reach the
    /// page directly and fire the same listeners from the bridge script).
    case tap
    /// Files were dropped on the tile. The page gets paths and names only: WebKit's
    /// sandbox still keeps it from reading files outside its folder.
    case drop(paths: [String])

    /// The object passed to `window.harbor._event(…)`.
    public var payload: [String: JSONValue] {
        switch self {
        case .tap:
            return ["type": .string("tap"), "source": .string("host")]
        case .drop(let paths):
            let files = ScriptInteraction.sanitizedPaths(paths)
            return ["type": .string("drop"),
                    "paths": .array(files.map(JSONValue.string)),
                    "names": .array(files.map { .string(($0 as NSString).lastPathComponent) })]
        }
    }
}

public extension ExtensionManifest {
    /// Whether the dock should accept files dragged onto this extension's tiles.
    var acceptsDrops: Bool { actions?.onDrop != nil }
}
