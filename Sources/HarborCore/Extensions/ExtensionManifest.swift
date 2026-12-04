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
    public enum FieldType: String, Codable, Sendable { case text, number, toggle, choice, color, path, secret }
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

    public init(id: String, name: String, version: SemanticVersion, author: String? = nil, summary: String? = nil, homepage: String? = nil,
                symbolName: String? = nil, runtime: ExtensionRuntime, entry: String? = nil, minimumHarborVersion: SemanticVersion? = nil,
                permissions: [ExtensionPermission] = [], widgets: [WidgetContribution] = [], dockItems: [DockItemContribution] = [], settings: [ConfigField] = []) {
        self.id = id; self.name = name; self.version = version; self.author = author; self.summary = summary
        self.homepage = homepage; self.symbolName = symbolName; self.runtime = runtime; self.entry = entry
        self.minimumHarborVersion = minimumHarborVersion; self.permissions = permissions
        self.widgets = widgets; self.dockItems = dockItems; self.settings = settings
    }

    enum CodingKeys: String, CodingKey {
        case id, name, version, author, summary = "description", homepage, symbolName = "icon", runtime, entry
        case minimumHarborVersion = "minHarborVersion", permissions, widgets, dockItems, settings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        version = try c.decode(SemanticVersion.self, forKey: .version)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        homepage = try c.decodeIfPresent(String.self, forKey: .homepage)
        symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName)
        runtime = try c.decode(ExtensionRuntime.self, forKey: .runtime)
        entry = try c.decodeIfPresent(String.self, forKey: .entry)
        minimumHarborVersion = try c.decodeIfPresent(SemanticVersion.self, forKey: .minimumHarborVersion)
        permissions = try c.decodeIfPresent([ExtensionPermission].self, forKey: .permissions) ?? []
        widgets = try c.decodeIfPresent([WidgetContribution].self, forKey: .widgets) ?? []
        dockItems = try c.decodeIfPresent([DockItemContribution].self, forKey: .dockItems) ?? []
        settings = try c.decodeIfPresent([ConfigField].self, forKey: .settings) ?? []
    }

    public static func decode(from data: Data) throws -> ExtensionManifest {
        try JSONDecoder().decode(ExtensionManifest.self, from: data)
    }

    public func widget(kind: String) -> WidgetContribution? { widgets.first { $0.kind == kind } }
}
