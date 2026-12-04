import Foundation

/// Small, pure helpers for the Spaces UI.
public enum SpaceHelpers {
    /// SF Symbols offered in the Space symbol picker.
    public static let symbolChoices: [String] = [
        "square.grid.2x2", "house", "briefcase", "hammer", "chevron.left.forwardslash.chevron.right", "paintpalette",
        "music.note", "headphones", "film", "gamecontroller", "book", "graduationcap", "moon", "sun.max",
        "leaf", "airplane", "cup.and.saucer", "heart", "star", "bolt", "camera", "globe",
    ]

    private static let keywordSymbols: [(String, String)] = [
        ("work", "briefcase"), ("office", "briefcase"), ("home", "house"), ("dev", "chevron.left.forwardslash.chevron.right"),
        ("code", "chevron.left.forwardslash.chevron.right"), ("build", "hammer"), ("design", "paintpalette"), ("studio", "paintpalette"),
        ("art", "paintpalette"), ("music", "music.note"), ("listen", "headphones"), ("video", "film"), ("movie", "film"),
        ("game", "gamecontroller"), ("read", "book"), ("study", "graduationcap"), ("school", "graduationcap"),
        ("focus", "moon"), ("night", "moon"), ("day", "sun.max"), ("travel", "airplane"), ("photo", "camera"), ("web", "globe"),
    ]

    /// Suggests a symbol from words in the name ("Work stuff" → briefcase).
    public static func suggestedSymbol(for name: String) -> String {
        let lower = name.lowercased()
        for (word, symbol) in keywordSymbols where lower.contains(word) { return symbol }
        return "square.grid.2x2"
    }

    /// A name not used by any existing space: "Space", "Space 2", "Space 3"…
    public static func uniqueName(_ base: String, existing: [String]) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = trimmed.isEmpty ? "Space" : trimmed
        let taken = Set(existing.map { $0.lowercased() })
        if !taken.contains(root.lowercased()) { return root }
        var n = 2
        while taken.contains("\(root) \(n)".lowercased()) { n += 1 }
        return "\(root) \(n)"
    }

    /// "10 apps · 3 widgets · Two rows"
    public static func summary(of space: DockSpace) -> String {
        let apps = space.layout.apps.filter { item in
            switch item.content { case .app, .folder: return true; default: return false }
        }.count
        let widgets = space.layout.widgets.filter { $0.content.isWidget }.count
        var parts = ["\(apps) \(apps == 1 ? "app" : "apps")"]
        if widgets > 0 { parts.append("\(widgets) \(widgets == 1 ? "widget" : "widgets")") }
        parts.append(space.layout.rowMode == .two ? "Two rows" : "One row")
        if let pid = space.presetID, let p = PresetCatalog.preset(id: pid) { parts.append("\(p.name) preset") }
        return parts.joined(separator: " · ")
    }

    /// Bundle ids of the first few apps, for the little icon strip in the list.
    public static func previewApps(of space: DockSpace, limit: Int = 5) -> [AppReference] {
        Array(space.layout.apps.compactMap(\.appReference).prefix(limit))
    }
}

/// Resolves which Space each display shows in per-display mode.
public enum DisplayAssignmentResolver {
    public struct Row: Hashable, Sendable {
        public var display: DisplayInfo
        public var spaceID: UUID
        /// False when the display falls back to the active space.
        public var isExplicit: Bool
    }

    public static func rows(displays: [DisplayInfo], settings: HarborSettings) -> [Row] {
        let ids = Set(settings.spaces.map(\.id))
        let sorted = displays.sorted { ($0.isMain ? 0 : 1, $0.name) < ($1.isMain ? 0 : 1, $1.name) }
        return sorted.map { d in
            if let sid = settings.displayAssignments[d.id], ids.contains(sid) {
                return Row(display: d, spaceID: sid, isExplicit: true)
            }
            return Row(display: d, spaceID: settings.activeSpaceID, isExplicit: false)
        }
    }

    /// Drops assignments that point at deleted spaces. Assignments for displays
    /// that are not connected right now are kept (they come back when it reconnects).
    public static func pruned(_ assignments: [String: UUID], spaces: [DockSpace]) -> [String: UUID] {
        let ids = Set(spaces.map(\.id))
        return assignments.filter { ids.contains($0.value) }
    }

    public static func label(for mode: MultiDisplayMode) -> (title: String, detail: String) {
        switch mode {
        case .mainOnly: return ("Main display only", "One dock on the display with the menu bar.")
        case .mirrored: return ("Same dock on every display", "Every screen shows the same dock.")
        case .perDisplay: return ("Separate dock on each display", "Each screen keeps its own Space.")
        case .followPointer: return ("Follow the pointer", "The dock moves to the display you are using.")
        }
    }
}

/// Copy for permission explanations shared by onboarding and Settings.
public enum PermissionExplainer {
    public struct Info: Hashable, Sendable {
        public var title: String
        public var reason: String
        public var features: String
        public var symbolName: String
        public var color: RGBAColor
        /// `x-apple.systempreferences:` deep link to the right privacy pane.
        public var settingsURL: String
        /// Requested during onboarding (vs. lazily when a feature needs it).
        public var askedUpFront: Bool
    }

    public static func info(for p: SystemPermission) -> Info {
        let base = "x-apple.systempreferences:com.apple.preference.security?"
        switch p {
        case .accessibility:
            return Info(title: "Accessibility", reason: "Lets Harbor see app windows and read badges from the system Dock.",
                        features: "Window previews, badges, minimise into icon", symbolName: "accessibility",
                        color: .systemBlue, settingsURL: base + "Privacy_Accessibility", askedUpFront: true)
        case .screenRecording:
            return Info(title: "Screen Recording", reason: "Needed only to draw live window thumbnails. Nothing is recorded or saved.",
                        features: "Window previews", symbolName: "rectangle.dashed.badge.record",
                        color: .systemRed, settingsURL: base + "Privacy_ScreenCapture", askedUpFront: false)
        case .automationMusic:
            return Info(title: "Control Music", reason: "Reads what's playing in Music and sends play, pause and skip.",
                        features: "Now Playing widget", symbolName: "music.note",
                        color: .systemPink, settingsURL: base + "Privacy_Automation", askedUpFront: false)
        case .automationSpotify:
            return Info(title: "Control Spotify", reason: "Reads what's playing in Spotify and sends play, pause and skip.",
                        features: "Now Playing widget", symbolName: "headphones",
                        color: .systemGreen, settingsURL: base + "Privacy_Automation", askedUpFront: false)
        case .calendar:
            return Info(title: "Calendars", reason: "Shows your next event on the Calendar widget. Events stay on your Mac.",
                        features: "Calendar widget", symbolName: "calendar",
                        color: .systemOrange, settingsURL: base + "Privacy_Calendars", askedUpFront: false)
        case .location:
            return Info(title: "Location", reason: "Finds local weather. Your approximate location is sent only to the weather service.",
                        features: "Weather widget", symbolName: "location.fill",
                        color: .systemTeal, settingsURL: base + "Privacy_LocationServices", askedUpFront: false)
        case .fullDiskAccess:
            return Info(title: "Full Disk Access", reason: "Only needed if a stack points at a protected folder.",
                        features: "Some stacks", symbolName: "externaldrive",
                        color: RGBAColor(hex: "#8E8E93")!, settingsURL: base + "Privacy_AllFiles", askedUpFront: false)
        }
    }

    public static func statusLabel(_ s: PermissionState) -> String {
        switch s {
        case .granted: return "Allowed"
        case .denied: return "Not allowed"
        case .notDetermined: return "Not asked yet"
        case .unknown: return "Unknown"
        }
    }
}
