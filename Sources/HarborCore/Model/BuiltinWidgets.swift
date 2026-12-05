import Foundation

/// Identifiers for the widgets that ship with Harbor. Built-in widgets are
/// implemented as ordinary extensions (dog-fooding the SDK); these constants
/// keep presets and the gallery in sync with the implementations.
public enum BuiltinWidget: String, CaseIterable, Codable, Sendable {
    case analogClock = "clock.analog"
    case digitalClock = "clock.digital"
    case nowPlaying = "music.nowPlaying"
    case calendarDate = "calendar.date"
    case weather = "weather.current"
    case systemStats = "system.stats"
    case focusTimer = "focus.timer"
    case pixelPet = "pet.pixel"
    case gif = "media.gif"
    /// Time above the weather in one icon-sized tile.
    case timeWeather = "time.weather"

    public static let extensionID = "harbor.builtin"

    public var kind: String { rawValue }

    public var displayName: String {
        switch self {
        case .analogClock: return "Clock"
        case .digitalClock: return "Digital Clock"
        case .nowPlaying: return "Now Playing"
        case .calendarDate: return "Calendar"
        case .weather: return "Weather"
        case .systemStats: return "System Stats"
        case .focusTimer: return "Focus Timer"
        case .pixelPet: return "Pixel Pet"
        case .gif: return "GIF"
        case .timeWeather: return "Time & Weather"
        }
    }

    public var symbolName: String {
        switch self {
        case .analogClock: return "clock"
        case .digitalClock: return "clock.badge"
        case .nowPlaying: return "music.note"
        case .calendarDate: return "calendar"
        case .weather: return "cloud.sun"
        case .systemStats: return "cpu"
        case .focusTimer: return "timer"
        case .pixelPet: return "pawprint"
        case .gif: return "photo.on.rectangle.angled"
        case .timeWeather: return "clock.badge"
        }
    }

    public var summary: String {
        switch self {
        case .analogClock: return "An analog clock face with optional seconds hand."
        case .digitalClock: return "Large digital time with date or a second time zone."
        case .nowPlaying: return "Apple Music and Spotify: artwork, play/pause, skip, progress."
        case .calendarDate: return "Today's date and your next event."
        case .weather: return "Current conditions and the day's high and low."
        case .systemStats: return "CPU, memory, disk, network and temperature."
        case .focusTimer: return "A Pomodoro-style focus timer with breaks."
        case .pixelPet: return "A tiny pixel pet that reacts to your Mac."
        case .gif: return "Loop any GIF or image in the dock."
        case .timeWeather: return "The time and weather stacked in one icon-sized tile."
        }
    }

    public var supportedSizes: [WidgetSize] {
        switch self {
        case .timeWeather: return [.small]
        case .analogClock, .calendarDate, .pixelPet, .gif: return [.small, .medium, .large]
        default: return [.small, .medium, .large]
        }
    }

    public var defaultSize: WidgetSize {
        switch self {
        case .nowPlaying: return .large
        case .weather, .systemStats, .digitalClock: return .medium
        default: return .small
        }
    }

    public func makeItem(size: WidgetSize? = nil, style: WidgetStyle = .init()) -> DockItem {
        .widget(Self.extensionID, kind, size ?? defaultSize, style: style)
    }
}

/// Well-known bundle identifiers used by presets.
public enum KnownApp {
    public static let finder = AppReference(bundleIdentifier: "com.apple.finder", displayName: "Finder")
    public static let safari = AppReference(bundleIdentifier: "com.apple.Safari", displayName: "Safari")
    public static let mail = AppReference(bundleIdentifier: "com.apple.mail", displayName: "Mail")
    public static let messages = AppReference(bundleIdentifier: "com.apple.MobileSMS", displayName: "Messages")
    public static let music = AppReference(bundleIdentifier: "com.apple.Music", displayName: "Music")
    public static let photos = AppReference(bundleIdentifier: "com.apple.Photos", displayName: "Photos")
    public static let notes = AppReference(bundleIdentifier: "com.apple.Notes", displayName: "Notes")
    public static let calendar = AppReference(bundleIdentifier: "com.apple.iCal", displayName: "Calendar")
    public static let maps = AppReference(bundleIdentifier: "com.apple.Maps", displayName: "Maps")
    public static let settings = AppReference(bundleIdentifier: "com.apple.systempreferences", displayName: "System Settings")
    public static let terminal = AppReference(bundleIdentifier: "com.apple.Terminal", displayName: "Terminal")
    public static let xcode = AppReference(bundleIdentifier: "com.apple.dt.Xcode", displayName: "Xcode")
    public static let vscode = AppReference(bundleIdentifier: "com.microsoft.VSCode", displayName: "Visual Studio Code")
    public static let tv = AppReference(bundleIdentifier: "com.apple.TV", displayName: "TV")
    public static let freeform = AppReference(bundleIdentifier: "com.apple.freeform", displayName: "Freeform")
    public static let preview = AppReference(bundleIdentifier: "com.apple.Preview", displayName: "Preview")
    public static let spotify = AppReference(bundleIdentifier: "com.spotify.client", displayName: "Spotify")
    public static let reminders = AppReference(bundleIdentifier: "com.apple.reminders", displayName: "Reminders")
    public static let appStore = AppReference(bundleIdentifier: "com.apple.AppStore", displayName: "App Store")
}
