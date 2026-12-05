import Foundation

/// A reference to an application, resolved at runtime via bundle identifier
/// (preferred) or file path.
public struct AppReference: Codable, Hashable, Sendable {
    public var bundleIdentifier: String?
    public var path: String?
    public var displayName: String

    public init(bundleIdentifier: String? = nil, path: String? = nil, displayName: String) {
        self.bundleIdentifier = bundleIdentifier; self.path = path; self.displayName = displayName
    }

    /// Stable key for de-duplication.
    public var key: String { bundleIdentifier ?? path ?? displayName }
}

/// A user-made app folder: a grid of small icons that pops up on click.
public struct AppFolder: Codable, Hashable, Sendable {
    public var name: String
    public var apps: [AppReference]
    public var symbolName: String?
    public init(name: String, apps: [AppReference] = [], symbolName: String? = nil) {
        self.name = name; self.apps = apps; self.symbolName = symbolName
    }
}

/// Order of the files shown in a stack pop-up.
public enum StackSort: String, Codable, CaseIterable, Hashable, Sendable {
    case dateAdded, dateModified, name, kind, size

    /// Menu title, as in the system Dock's "Sort By" menu.
    public var title: String {
        switch self {
        case .dateAdded: return "Date Added"
        case .dateModified: return "Date Modified"
        case .name: return "Name"
        case .kind: return "Kind"
        case .size: return "Size"
        }
    }
}

/// How a stack pop-up lays out its files (`automatic` picks fan or grid by count).
public enum StackDisplay: String, Codable, CaseIterable, Hashable, Sendable { case automatic, fan, grid, list }

/// A file-system stack (e.g. Downloads).
public struct FileStack: Codable, Hashable, Sendable {
    public var name: String
    public var path: String
    public var sort: StackSort
    public var display: StackDisplay
    public var maxItems: Int
    public init(name: String, path: String, sort: StackSort = .dateAdded, display: StackDisplay = .automatic, maxItems: Int = 20) {
        self.name = name; self.path = path; self.sort = sort; self.display = display; self.maxItems = maxItems
    }
    public static let downloads = FileStack(name: "Downloads", path: "~/Downloads")
}

/// Per-widget style overrides (the per-widget style pop-over).
public struct WidgetStyle: Codable, Hashable, Sendable {
    public var tone: WidgetTone
    public var accent: RGBAColor?
    /// Extension-defined variant, e.g. "analog" / "digital" for the clock.
    public var variant: String?
    public init(tone: WidgetTone = .automatic, accent: RGBAColor? = nil, variant: String? = nil) {
        self.tone = tone; self.accent = accent; self.variant = variant
    }
}

/// A widget placed in the dock.
public struct WidgetInstance: Codable, Hashable, Sendable {
    /// The extension that provides the widget, e.g. `harbor.builtin.clock`.
    public var extensionID: String
    /// Widget kind within that extension (an extension may provide several).
    public var kind: String
    public var size: WidgetSize
    public var style: WidgetStyle
    public var configuration: [String: JSONValue]

    public init(extensionID: String, kind: String, size: WidgetSize = .small, style: WidgetStyle = .init(), configuration: [String: JSONValue] = [:]) {
        self.extensionID = extensionID; self.kind = kind; self.size = size; self.style = style; self.configuration = configuration
    }
}

/// An icon-sized dock item contributed by an extension (see `DockItemContribution`).
public struct ExtensionItemReference: Codable, Hashable, Sendable {
    public var extensionID: String
    public var kind: String
    public var name: String
    public init(extensionID: String, kind: String, name: String) {
        self.extensionID = extensionID; self.kind = kind; self.name = name
    }
}

/// What a dock slot holds.
public enum DockItemContent: Codable, Hashable, Sendable {
    case app(AppReference)
    case folder(AppFolder)
    case stack(FileStack)
    case trash
    case divider
    case spacer
    case widget(WidgetInstance)
    case extensionItem(ExtensionItemReference)
    /// A minimised window shown as a small card before Trash (only when
    /// "Minimise windows into application icon" is off). Live state: produced by
    /// `DockLayoutEngine`, never stored (`DockEditor` drops it).
    case minimizedWindow(MinimizedWindowReference)
    /// Running apps that didn't fit, as one live stack tile. Live state:
    /// produced by `DockLayoutEngine`, never stored (`DockEditor` drops it).
    case appOverflow(AppOverflow)

    public var isWidget: Bool { if case .widget = self { return true }; return false }
    public var isTrash: Bool { if case .trash = self { return true }; return false }
    public var isDivider: Bool { if case .divider = self { return true }; return false }
    public var isMinimizedWindow: Bool { if case .minimizedWindow = self { return true }; return false }
    public var isAppOverflow: Bool { if case .appOverflow = self { return true }; return false }
    /// Produced from live state on every refresh; never part of a saved layout.
    public var isLiveOnly: Bool { isMinimizedWindow || isAppOverflow }
    /// Whether the tile grows under the pointer. Widgets, dividers and spacers keep their size.
    public var isMagnifiable: Bool {
        switch self {
        case .app, .folder, .stack, .trash, .extensionItem, .minimizedWindow, .appOverflow: return true
        case .divider, .spacer, .widget: return false
        }
    }
    /// Things that are "fixed furniture" and cannot be removed in edit mode.
    public var isRemovable: Bool { !isTrash && !isLiveOnly }
}

/// One slot in the dock.
public struct DockItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var content: DockItemContent
    /// Whether the item stays when its app is not running (apps only).
    public var isPinned: Bool

    public init(id: UUID = UUID(), content: DockItemContent, isPinned: Bool = true) {
        self.id = id; self.content = content; self.isPinned = isPinned
    }

    public static func app(_ bundleID: String, _ name: String) -> DockItem {
        DockItem(content: .app(AppReference(bundleIdentifier: bundleID, displayName: name)))
    }
    public static func widget(_ ext: String, _ kind: String, _ size: WidgetSize, style: WidgetStyle = .init()) -> DockItem {
        DockItem(content: .widget(WidgetInstance(extensionID: ext, kind: kind, size: size, style: style)))
    }
    public static var trash: DockItem { DockItem(content: .trash) }
    public static var divider: DockItem { DockItem(content: .divider) }

    public var displayName: String {
        switch content {
        case .app(let a): return a.displayName
        case .folder(let f): return f.name
        case .stack(let s): return s.name
        case .trash: return "Trash"
        case .divider: return "Divider"
        case .spacer: return "Spacer"
        case .widget(let w): return WidgetNames.name(extensionID: w.extensionID, kind: w.kind)
        case .extensionItem(let e): return e.name
        case .minimizedWindow(let w): return w.title
        case .appOverflow(let o): return o.apps.count == 1 ? "1 More App" : "\(o.apps.count) More Apps"
        }
    }

    public var appReference: AppReference? { if case .app(let a) = content { return a }; return nil }
    public var widget: WidgetInstance? { if case .widget(let w) = content { return w }; return nil }
}

// MARK: - Tolerant decoding
// Missing keys fall back to the memberwise defaults; unknown keys are ignored.
// Required identity fields (`name`, `path`, `extensionID`, `kind`) stay required.

extension AppFolder {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Folder"
        apps = try c.decodeIfPresent([AppReference].self, forKey: .apps) ?? []
        symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName)
    }
}

extension FileStack {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        name = try c.decodeIfPresent(String.self, forKey: .name)
            ?? (path as NSString).lastPathComponent
        sort = try c.decodeIfPresent(StackSort.self, forKey: .sort) ?? .dateAdded
        display = try c.decodeIfPresent(StackDisplay.self, forKey: .display) ?? .automatic
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? 20
    }
}

extension WidgetStyle {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tone = try c.decodeIfPresent(WidgetTone.self, forKey: .tone) ?? .automatic
        accent = try c.decodeIfPresent(RGBAColor.self, forKey: .accent)
        variant = try c.decodeIfPresent(String.self, forKey: .variant)
    }
}

extension WidgetInstance {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        extensionID = try c.decode(String.self, forKey: .extensionID)
        kind = try c.decode(String.self, forKey: .kind)
        size = try c.decodeIfPresent(WidgetSize.self, forKey: .size) ?? .small
        style = try c.decodeIfPresent(WidgetStyle.self, forKey: .style) ?? WidgetStyle()
        configuration = try c.decodeIfPresent([String: JSONValue].self, forKey: .configuration) ?? [:]
    }
}
