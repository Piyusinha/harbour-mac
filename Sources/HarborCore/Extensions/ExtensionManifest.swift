import Foundation

/// How an extension is implemented.
public enum ExtensionRuntime: String, Codable, CaseIterable, Hashable, Sendable {
    /// Compiled into Harbor (built-in widgets, the Claude plug-in).
    case builtin
    /// A loadable `.bundle` whose principal class conforms to the SDK entry point.
    case native
    /// An executable script whose stdout (JSON or SwiftBar-style text) is rendered
    /// with a declarative template. No compiling required.
    case script
    /// An HTML/JS widget rendered in a sandboxed web view.
    case web
}

/// One widget an extension contributes.
public struct WidgetContribution: Codable, Hashable, Sendable {
    public var kind: String
    public var name: String
    public var summary: String?
    public var symbolName: String?
    public var sizes: [WidgetSize]
    public var defaultSize: WidgetSize
    /// Seconds between refreshes for script/web widgets. `nil` = event driven.
    public var refreshInterval: Double?
    /// Variants offered in the style pop-over, e.g. ["analog", "digital"].
    public var variants: [String]?

    public init(kind: String, name: String, summary: String? = nil, symbolName: String? = nil, sizes: [WidgetSize] = WidgetSize.allCases,
                defaultSize: WidgetSize = .small, refreshInterval: Double? = nil, variants: [String]? = nil) {
        self.kind = kind; self.name = name; self.summary = summary; self.symbolName = symbolName
        self.sizes = sizes; self.defaultSize = defaultSize; self.refreshInterval = refreshInterval; self.variants = variants
    }
}

/// A dock item (icon-sized) contributed by an extension, e.g. a quick action.
public struct DockItemContribution: Codable, Hashable, Sendable {
    public var kind: String
    public var name: String
    public var symbolName: String?
    public init(kind: String, name: String, symbolName: String? = nil) {
        self.kind = kind; self.name = name; self.symbolName = symbolName
    }
}

/// A user-configurable setting declared by an extension; Harbor renders a form.
public struct ConfigField: Codable, Hashable, Sendable {
    public enum FieldType: String, Codable, Sendable {
        case text, number, toggle, choice, color, path, secret

        /// Accepts the canonical names plus common aliases (`int`, `bool`, `string`, …).
        public init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            let raw = try c.decode(String.self)
            guard let t = FieldType(manifestName: raw) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown setting type '\(raw)'")
            }
            self = t
        }

        public init?(manifestName: String) {
            switch manifestName.lowercased() {
            case "int", "integer", "double", "float", "number": self = .number
            case "bool", "boolean", "toggle": self = .toggle
            case "string", "text": self = .text
            default:
                guard let t = FieldType(rawValue: manifestName) else { return nil }
                self = t
            }
        }
    }
    public var key: String
    public var label: String
    public var type: FieldType
    public var defaultValue: JSONValue?
    public var choices: [String]?
    public var help: String?
    public init(key: String, label: String, type: FieldType, defaultValue: JSONValue? = nil, choices: [String]? = nil, help: String? = nil) {
        self.key = key; self.label = label; self.type = type; self.defaultValue = defaultValue; self.choices = choices; self.help = help
    }

    enum CodingKeys: String, CodingKey { case key, label, type, defaultValue = "default", choices, help }
}

/// `manifest.json` at the root of every extension folder.
///
/// ```json
/// {
///   "id": "com.example.github-stars",
///   "name": "GitHub Stars",
///   "version": "1.0.0",
///   "author": "Jane",
///   "runtime": "script",
///   "entry": "stars.sh",
///   "permissions": ["runScript", {"network": ["api.github.com"]}],
///   "widgets": [{"kind": "stars", "name": "Stars", "sizes": ["S","M"], "defaultSize": "S", "refreshInterval": 300}]
/// }
/// ```
public struct ExtensionManifest: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var version: SemanticVersion
    public var author: String?
    public var summary: String?
    public var homepage: String?
    public var symbolName: String?
    public var runtime: ExtensionRuntime
    /// Script path (script), HTML file (web), or bundle name (native), relative to the folder.
    public var entry: String?
    public var minimumHarborVersion: SemanticVersion?
    public var permissions: [ExtensionPermission]
    public var widgets: [WidgetContribution]
    public var dockItems: [DockItemContribution]
    public var settings: [ConfigField]
    /// What the extension adds to the dock (gallery label). Optional; see `galleryKind`.
    public var kind: ExtensionKind?
    /// Tap and drop hooks (`"actions": {"onTap": …, "onDrop": …}`); see `ExtensionActions`.
    public var actions: ExtensionActions?

    public init(id: String, name: String, version: SemanticVersion, author: String? = nil, summary: String? = nil, homepage: String? = nil,
                symbolName: String? = nil, runtime: ExtensionRuntime, entry: String? = nil, minimumHarborVersion: SemanticVersion? = nil,
                permissions: [ExtensionPermission] = [], widgets: [WidgetContribution] = [], dockItems: [DockItemContribution] = [], settings: [ConfigField] = [], kind: ExtensionKind? = nil,
                actions: ExtensionActions? = nil) {
        self.id = id; self.name = name; self.version = version; self.author = author; self.summary = summary
        self.homepage = homepage; self.symbolName = symbolName; self.runtime = runtime; self.entry = entry
        self.minimumHarborVersion = minimumHarborVersion; self.permissions = permissions
        self.widgets = widgets; self.dockItems = dockItems; self.settings = settings; self.kind = kind
        self.actions = actions
    }

    enum CodingKeys: String, CodingKey {
        case id, name, version, author, summary = "description", homepage, symbolName = "icon", runtime, entry
        case minimumHarborVersion = "minHarborVersion", permissions, widgets, dockItems, settings, kind, actions
    }

    /// Short forms accepted when decoding (see Docs/EXTENSIONS.md, "Short form").
    private enum ShorthandKeys: String, CodingKey { case minHarbor, sizes, refresh, defaultSize }
    private struct RefreshSpec: Decodable { var every: Double? }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        version = try c.decode(SemanticVersion.self, forKey: .version)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        homepage = try c.decodeIfPresent(String.self, forKey: .homepage)
        symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName)
        entry = try c.decodeIfPresent(String.self, forKey: .entry)
        runtime = try c.decodeIfPresent(ExtensionRuntime.self, forKey: .runtime) ?? .inferred(fromEntry: entry)
        let short = try decoder.container(keyedBy: ShorthandKeys.self)
        minimumHarborVersion = try c.decodeIfPresent(SemanticVersion.self, forKey: .minimumHarborVersion)
            ?? short.decodeIfPresent(SemanticVersion.self, forKey: .minHarbor)
        permissions = try c.decodeIfPresent([ExtensionPermission].self, forKey: .permissions) ?? []
        dockItems = try c.decodeIfPresent([DockItemContribution].self, forKey: .dockItems) ?? []
        settings = try c.decodeIfPresent([ConfigField].self, forKey: .settings) ?? []
        kind = try c.decodeIfPresent(ExtensionKind.self, forKey: .kind)
        actions = try c.decodeIfPresent(ExtensionActions.self, forKey: .actions)
        if let list = try c.decodeIfPresent([WidgetContribution].self, forKey: .widgets) {
            widgets = list
        } else if let sizes = try short.decodeIfPresent([WidgetSize].self, forKey: .sizes) {
            // Short form: top-level "sizes" (+ "refresh": {"every": s}) describes one widget, kind "main".
            let refresh = try short.decodeIfPresent(RefreshSpec.self, forKey: .refresh)?.every
            let preferred = try short.decodeIfPresent(WidgetSize.self, forKey: .defaultSize)
            let fallback = sizes.first ?? .small
            widgets = [WidgetContribution(kind: "main", name: name, sizes: sizes,
                                          defaultSize: preferred ?? fallback, refreshInterval: refresh)]
        } else {
            widgets = []
        }
    }

    public static func decode(from data: Data) throws -> ExtensionManifest {
        try JSONDecoder().decode(ExtensionManifest.self, from: data)
    }

    public func widget(kind: String) -> WidgetContribution? { widgets.first { $0.kind == kind } }
}
