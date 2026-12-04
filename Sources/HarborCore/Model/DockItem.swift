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

public enum StackSort: String, Codable, CaseIterable, Hashable, Sendable { case dateAdded, dateModified, name, kind, size }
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

    public var isWidget: Bool { if case .widget = self { return true }; return false }
    public var isTrash: Bool { if case .trash = self { return true }; return false }
    public var isDivider: Bool { if case .divider = self { return true }; return false }
    /// Things that are "fixed furniture" and cannot be removed in edit mode.
    public var isRemovable: Bool { !isTrash }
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
        case .widget(let w): return w.kind
        case .extensionItem(let e): return e.name
        }
    }

    public var appReference: AppReference? { if case .app(let a) = content { return a }; return nil }
    public var widget: WidgetInstance? { if case .widget(let w) = content { return w }; return nil }
}
