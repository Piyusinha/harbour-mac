import Foundation

/// A ready-made dock you can apply in one click.
public struct Preset: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var summary: String
    public var symbolName: String
    public var appearance: DockAppearance
    public var rowMode: RowMode
    public var apps: [AppReference]
    public var widgets: [(BuiltinWidget, WidgetSize)]
    /// Widgets used when the preset is shown in one row (fewer, so it fits).
    public var oneRowWidgets: [(BuiltinWidget, WidgetSize)]

    public init(id: String, name: String, summary: String, symbolName: String, appearance: DockAppearance, rowMode: RowMode,
                apps: [AppReference], widgets: [(BuiltinWidget, WidgetSize)], oneRowWidgets: [(BuiltinWidget, WidgetSize)]) {
        self.id = id; self.name = name; self.summary = summary; self.symbolName = symbolName
        self.appearance = appearance; self.rowMode = rowMode; self.apps = apps
        self.widgets = widgets; self.oneRowWidgets = oneRowWidgets
    }

    public static func == (l: Preset, r: Preset) -> Bool { l.id == r.id }
    public func hash(into h: inout Hasher) { h.combine(id) }

    /// Builds the layout. Folders, the Downloads stack and Trash are added after
    /// the apps, separated by a divider, matching the system Dock.
    public func makeLayout(rowMode override: RowMode? = nil) -> DockLayout {
        let mode = override ?? rowMode
        var appItems = apps.map { DockItem(content: .app($0)) }
        appItems.append(.divider)
        appItems.append(DockItem(content: .stack(.downloads)))
        appItems.append(.trash)
        let ws = (mode == .two ? widgets : oneRowWidgets).map { $0.0.makeItem(size: $0.1) }
        return DockLayout(rowMode: mode, apps: appItems, widgets: ws)
    }

    public func makeSpace() -> DockSpace {
        DockSpace(name: name, symbolName: symbolName, layout: makeLayout(), appearanceOverride: nil, presetID: id)
    }
}

public enum PresetCatalog {
    public static let everyday = Preset(
        id: "everyday", name: "Everyday", summary: "Your daily apps, music, calendar and weather.", symbolName: "sun.max",
        appearance: DockAppearance(material: .light), rowMode: .two,
        apps: [KnownApp.finder, KnownApp.safari, KnownApp.mail, KnownApp.messages, KnownApp.music, KnownApp.photos, KnownApp.notes, KnownApp.calendar, KnownApp.maps, KnownApp.settings],
        widgets: [(.analogClock, .small), (.nowPlaying, .large), (.calendarDate, .small), (.weather, .medium), (.systemStats, .medium), (.focusTimer, .small), (.pixelPet, .small)],
        oneRowWidgets: [(.analogClock, .small), (.nowPlaying, .large), (.calendarDate, .small), (.pixelPet, .small)])

    public static let studio = Preset(
        id: "studio", name: "Studio", summary: "Creative tools with a big Now Playing tile.", symbolName: "paintpalette",
        appearance: DockAppearance(material: .tinted, tint: .systemPurple), rowMode: .two,
        apps: [KnownApp.finder, KnownApp.safari, KnownApp.music, KnownApp.photos, KnownApp.freeform, KnownApp.tv, KnownApp.messages, KnownApp.notes],
        widgets: [(.nowPlaying, .large), (.digitalClock, .medium), (.weather, .medium), (.pixelPet, .small)],
        oneRowWidgets: [(.nowPlaying, .large), (.weather, .small)])

    public static let developer = Preset(
        id: "developer", name: "Developer", summary: "Terminal, editor, system stats and a focus timer.", symbolName: "chevron.left.forwardslash.chevron.right",
        appearance: DockAppearance(material: .dark, magnification: .small), rowMode: .two,
        apps: [KnownApp.finder, KnownApp.safari, KnownApp.terminal, KnownApp.xcode, KnownApp.vscode, KnownApp.messages, KnownApp.notes, KnownApp.settings],
        widgets: [(.systemStats, .large), (.digitalClock, .medium), (.focusTimer, .medium), (.calendarDate, .small)],
        oneRowWidgets: [(.systemStats, .medium), (.focusTimer, .small)])

    public static let minimal = Preset(
        id: "minimal", name: "Minimal", summary: "One clean row of apps on clear glass.", symbolName: "circle.dashed",
        appearance: DockAppearance(material: .clear, iconSize: 54, magnification: .medium), rowMode: .one,
        apps: [KnownApp.finder, KnownApp.safari, KnownApp.mail, KnownApp.messages, KnownApp.music, KnownApp.photos, KnownApp.notes, KnownApp.calendar, KnownApp.settings],
        widgets: [(.analogClock, .small), (.calendarDate, .small), (.weather, .small), (.nowPlaying, .medium)],
        oneRowWidgets: [])

    public static let focus = Preset(
        id: "focus", name: "Focus", summary: "Fewer apps, a focus timer and your next meeting.", symbolName: "moon",
        appearance: DockAppearance(material: .dark, iconSize: 52, magnification: .off), rowMode: .one,
        apps: [KnownApp.finder, KnownApp.safari, KnownApp.notes, KnownApp.calendar, KnownApp.reminders],
        widgets: [(.focusTimer, .medium), (.calendarDate, .small)],
        oneRowWidgets: [(.focusTimer, .medium), (.calendarDate, .small)])

    public static let music = Preset(
        id: "music", name: "Listening", summary: "Music first, with a playful pixel pet.", symbolName: "headphones",
        appearance: DockAppearance(material: .tinted, tint: .systemPink), rowMode: .two,
        apps: [KnownApp.finder, KnownApp.safari, KnownApp.music, KnownApp.spotify, KnownApp.messages, KnownApp.photos],
        widgets: [(.nowPlaying, .large), (.analogClock, .small), (.pixelPet, .small), (.weather, .small)],
        oneRowWidgets: [(.nowPlaying, .large), (.pixelPet, .small)])

    public static let all: [Preset] = [everyday, studio, developer, minimal, focus, music]

    public static func preset(id: String) -> Preset? { all.first { $0.id == id } }
}
