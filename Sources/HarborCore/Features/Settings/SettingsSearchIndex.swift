import Foundation

/// The panes of Harbor's Settings window, in sidebar order.
public enum SettingsPane: String, CaseIterable, Hashable, Identifiable, Sendable {
    case appearance, layout, behaviour, spaces, extensions, presets, permissions, accessibility, about

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .appearance: return "Appearance"
        case .layout: return "Layout"
        case .behaviour: return "Behaviour"
        case .spaces: return "Spaces"
        case .presets: return "Presets"
        case .extensions: return "Extensions"
        case .permissions: return "Permissions"
        case .accessibility: return "Accessibility"
        case .about: return "About"
        }
    }

    /// SF Symbol for the sidebar chip.
    public var symbolName: String {
        switch self {
        case .appearance: return "circle.lefthalf.filled"
        case .layout: return "rectangle.3.group"
        case .behaviour: return "slider.horizontal.3"
        case .spaces: return "square.stack.3d.up"
        case .presets: return "sparkles.rectangle.stack"
        case .extensions: return "puzzlepiece.extension"
        case .permissions: return "hand.raised"
        case .accessibility: return "accessibility"
        case .about: return "info.circle"
        }
    }

    /// Sidebar chip colour, following the System Settings palette.
    public var chipColor: RGBAColor {
        switch self {
        case .appearance: return .systemBlue
        case .layout: return .systemPurple
        case .behaviour: return RGBAColor(hex: "#8E8E93")!
        case .spaces: return .systemTeal
        case .presets: return .systemPink
        case .extensions: return .systemOrange
        case .permissions: return .systemIndigo
        case .accessibility: return RGBAColor(hex: "#0A6CFF")!
        case .about: return RGBAColor(hex: "#6C6C70")!
        }
    }
}

/// One searchable setting.
public struct SettingsSearchEntry: Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var pane: SettingsPane
    public var section: String
    public var keywords: [String]

    public init(id: String, title: String, pane: SettingsPane, section: String, keywords: [String] = []) {
        self.id = id; self.title = title; self.pane = pane; self.section = section; self.keywords = keywords
    }
}

/// A small ranked search over every setting, powering the sidebar search field.
/// (Approach inspired by DockDoor's settings search catalog; implementation is our own.)
public struct SettingsSearchIndex: Sendable {
    public var entries: [SettingsSearchEntry]

    public init(entries: [SettingsSearchEntry] = SettingsSearchIndex.catalog) { self.entries = entries }

    public struct Result: Hashable, Sendable {
        public var entry: SettingsSearchEntry
        public var score: Int
    }

    /// Ranked results. Every query word must match the title, section, pane or a
    /// keyword (prefix match on words, or substring of the title).
    public func search(_ query: String, limit: Int = 30) -> [Result] {
        let words = Self.tokens(query)
        guard !words.isEmpty else { return [] }
        var results: [Result] = []
        for e in entries {
            let titleWords = Self.tokens(e.title)
            let otherWords = Self.tokens(e.section) + Self.tokens(e.pane.title) + e.keywords.flatMap(Self.tokens)
            let lowerTitle = e.title.lowercased()
            var score = 0
            var allMatched = true
            for w in words {
                if titleWords.contains(w) { score += 30 }
                else if titleWords.contains(where: { $0.hasPrefix(w) }) { score += 20 }
                else if lowerTitle.contains(w) { score += 12 }
                else if otherWords.contains(w) { score += 10 }
                else if otherWords.contains(where: { $0.hasPrefix(w) }) { score += 6 }
                else { allMatched = false; break }
            }
            guard allMatched else { continue }
            if lowerTitle.hasPrefix(words.joined(separator: " ")) { score += 15 }
            results.append(Result(entry: e, score: score))
        }
        return Array(results.sorted { $0.score != $1.score ? $0.score > $1.score : $0.entry.title < $1.entry.title }.prefix(limit))
    }

    /// Panes that contain at least one match, in sidebar order.
    public func matchingPanes(_ query: String) -> [SettingsPane] {
        let hits = Set(search(query, limit: .max).map(\.entry.pane))
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return SettingsPane.allCases.filter { hits.contains($0) || (!q.isEmpty && $0.title.lowercased().hasPrefix(q)) }
    }

    static func tokens(_ s: String) -> [String] {
        s.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    // swiftlint:disable line_length
    public static let catalog: [SettingsSearchEntry] = [
        // Appearance
        .init(id: "appearance.material", title: "Material", pane: .appearance, section: "Dock", keywords: ["glass", "light", "dark", "clear", "tinted", "liquid", "theme", "style"]),
        .init(id: "appearance.tint", title: "Tint colour", pane: .appearance, section: "Dock", keywords: ["color", "colour", "accent", "swatch", "tinted"]),
        .init(id: "appearance.matchWallpaper", title: "Match wallpaper colour", pane: .appearance, section: "Dock", keywords: ["wallpaper", "desktop", "background", "picture", "automatic", "tint", "colour", "color"]),
        .init(id: "appearance.opacity", title: "Glass opacity", pane: .appearance, section: "Dock", keywords: ["transparency", "translucent", "see-through"]),
        .init(id: "appearance.followSystem", title: "Follow system appearance", pane: .appearance, section: "Dock", keywords: ["dark mode", "light mode", "auto", "night", "day", "theme"]),
        .init(id: "appearance.iconStyle", title: "Icon style", pane: .appearance, section: "Icons and widgets", keywords: ["tinted", "clear", "monochrome", "icons", "default"]),
        .init(id: "appearance.cornerStyle", title: "Corner style", pane: .appearance, section: "Icons and widgets", keywords: ["concentric", "radius", "rounded", "corners", "uniform", "compact"]),
        .init(id: "appearance.widgetTone", title: "Widgets match the dock material", pane: .appearance, section: "Icons and widgets", keywords: ["tone", "widget", "style", "colorful"]),
        .init(id: "appearance.labels", title: "Show names on hover", pane: .appearance, section: "Icons and widgets", keywords: ["labels", "tooltip", "title"]),
        .init(id: "appearance.badges", title: "Show badges", pane: .appearance, section: "Icons and widgets", keywords: ["notification", "count", "unread"]),
        // Layout
        .init(id: "layout.rows", title: "Rows", pane: .layout, section: "Arrangement", keywords: ["one row", "two rows", "widgets row"]),
        .init(id: "layout.position", title: "Position on screen", pane: .layout, section: "Arrangement", keywords: ["bottom", "left", "right", "edge", "side"]),
        .init(id: "layout.edgeOffset", title: "Distance from screen edge", pane: .layout, section: "Arrangement", keywords: ["margin", "offset", "gap"]),
        .init(id: "layout.running", title: "Show open apps that aren't in the dock", pane: .layout, section: "Details", keywords: ["running", "unpinned"]),
        .init(id: "layout.recent", title: "Show recent apps", pane: .layout, section: "Details", keywords: ["recents", "history"]),
        .init(id: "layout.dividers", title: "Show dividers", pane: .layout, section: "Details", keywords: ["separator", "section"]),
        .init(id: "layout.indicator", title: "Show indicators for open apps", pane: .layout, section: "Details", keywords: ["dot", "running", "line", "glow"]),
        .init(id: "layout.widgetRowHeight", title: "Widget row height", pane: .layout, section: "Arrangement", keywords: ["widgets", "taller", "unit", "row", "height"]),
        .init(id: "layout.iconSize", title: "Icon size", pane: .layout, section: "Size", keywords: ["bigger", "smaller", "scale"]),
        .init(id: "layout.magnification", title: "Magnification", pane: .layout, section: "Size", keywords: ["zoom", "hover", "grow", "magnify", "amount"]),
        // Behaviour
        .init(id: "behaviour.hideSystemDock", title: "Hide the system Dock", pane: .behaviour, section: "System Dock", keywords: ["apple dock", "replace", "restore", "defaults", "autohide"]),
        .init(id: "behaviour.autoHide", title: "Automatically hide and show Harbor", pane: .behaviour, section: "Harbor", keywords: ["auto-hide", "autohide", "reveal", "full screen"]),
        .init(id: "behaviour.delays", title: "Hide and reveal delay", pane: .behaviour, section: "Harbor", keywords: ["delay", "timing", "speed"]),
        .init(id: "behaviour.click", title: "Clicking an open app", pane: .behaviour, section: "Harbor", keywords: ["click", "minimize", "hide", "activate"]),
        .init(id: "behaviour.minimize", title: "Minimise windows into their app icon", pane: .behaviour, section: "Harbor", keywords: ["minimize", "minimise", "restore", "windows", "icon"]),
        .init(id: "behaviour.hotKeys", title: "Keyboard shortcuts", pane: .behaviour, section: "Keyboard", keywords: ["hotkey", "shortcut", "global", "option command d", "edit mode", "hide harbor"]),
        .init(id: "behaviour.previews", title: "Window previews on hover", pane: .behaviour, section: "Windows", keywords: ["thumbnails", "preview", "windows", "tabs"]),
        .init(id: "behaviour.captureWindowImages", title: "Capture window images", pane: .behaviour, section: "Windows", keywords: ["screen recording", "sharing", "share screen", "privacy", "capture", "purple", "indicator", "stop"]),
        .init(id: "behaviour.bounce", title: "Bounce when apps open", pane: .behaviour, section: "Harbor", keywords: ["animation", "launch", "attention"]),
        .init(id: "behaviour.login", title: "Open Harbor at login", pane: .behaviour, section: "Harbor", keywords: ["startup", "launch at login", "boot"]),
        .init(id: "behaviour.displays", title: "Docks on multiple displays", pane: .behaviour, section: "Displays", keywords: ["monitor", "screen", "external", "per display", "mirror"]),
        // Spaces
        .init(id: "spaces.list", title: "Dock Spaces", pane: .spaces, section: "Spaces", keywords: ["layouts", "profiles", "work", "home", "switch"]),
        .init(id: "spaces.new", title: "New Space", pane: .spaces, section: "Spaces", keywords: ["add", "create", "duplicate"]),
        .init(id: "spaces.displays", title: "Space for each display", pane: .spaces, section: "Switching", keywords: ["monitor", "screen", "external", "per display"]),
        .init(id: "spaces.ownAppearance", title: "Space has its own look", pane: .spaces, section: "Spaces", keywords: ["appearance", "override"]),
        // Presets
        .init(id: "presets.apply", title: "Apply a preset", pane: .presets, section: "Presets", keywords: ["template", "everyday", "studio", "developer", "minimal", "focus"]),
        .init(id: "presets.import", title: "Import preset file", pane: .presets, section: "Sharing", keywords: ["harborpreset", "share", "open"]),
        .init(id: "presets.export", title: "Export preset file", pane: .presets, section: "Sharing", keywords: ["harborpreset", "share", "save"]),
        // Extensions
        .init(id: "extensions.installed", title: "Installed extensions", pane: .extensions, section: "Extensions", keywords: ["plugins", "plug-ins", "widgets", "add-ons"]),
        .init(id: "extensions.developer", title: "Reload extensions when files change", pane: .extensions, section: "Developer", keywords: ["developer", "hot reload", "sdk"]),
        .init(id: "extensions.claude", title: "Claude Code status", pane: .extensions, section: "Extensions", keywords: ["agent", "ai", "hooks", "claude"]),
        // Permissions
        .init(id: "permissions.accessibility", title: "Accessibility access", pane: .permissions, section: "Privacy", keywords: ["windows", "badges", "privacy"]),
        .init(id: "permissions.screen", title: "Screen Recording", pane: .permissions, section: "Privacy", keywords: ["previews", "thumbnails", "capture"]),
        .init(id: "permissions.automation", title: "Automation for Music and Spotify", pane: .permissions, section: "Privacy", keywords: ["apple events", "now playing"]),
        .init(id: "permissions.calendar", title: "Calendar access", pane: .permissions, section: "Privacy", keywords: ["events", "meetings"]),
        .init(id: "permissions.location", title: "Location for weather", pane: .permissions, section: "Privacy", keywords: ["gps", "city", "weather"]),
        // Accessibility
        .init(id: "a11y.reduceMotion", title: "Reduce motion", pane: .accessibility, section: "Motion", keywords: ["animation", "bounce", "magnification"]),
        .init(id: "a11y.transparency", title: "Reduce transparency", pane: .accessibility, section: "Display", keywords: ["solid glass", "opaque", "transparency", "blur"]),
        .init(id: "a11y.contrast", title: "Increase contrast", pane: .accessibility, section: "Display", keywords: ["outlines", "borders", "dividers", "legibility", "contrast"]),
        // About
        .init(id: "about.reset", title: "Reset Harbor", pane: .about, section: "Maintenance", keywords: ["defaults", "factory", "start over"]),
        .init(id: "about.backup", title: "Export or import settings", pane: .about, section: "Maintenance", keywords: ["backup", "restore", "migrate"]),
        .init(id: "about.version", title: "Version", pane: .about, section: "Harbor", keywords: ["update", "build"]),
    ]
    // swiftlint:enable line_length
}
