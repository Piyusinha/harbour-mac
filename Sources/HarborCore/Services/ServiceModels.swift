import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// MARK: - Now playing

public enum MediaSource: String, Codable, Hashable, Sendable {
    case appleMusic, spotify, system, unknown
}

public struct NowPlayingInfo: Hashable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var artworkData: Data?
    public var duration: TimeInterval?
    public var elapsed: TimeInterval?
    /// When `elapsed` was sampled; UI extrapolates while playing.
    public var elapsedTimestamp: Date
    public var isPlaying: Bool
    public var playbackRate: Double
    public var source: MediaSource
    public var bundleIdentifier: String?
    /// Whether shuffle is on (nil: the player doesn't say).
    public var isShuffling: Bool?
    /// Commands the player accepts (nil: unknown, assume all). A browser tab
    /// usually takes play/pause and skip but not shuffle.
    public var supportedCommands: Set<MediaCommand>?

    public init(title: String, artist: String = "", album: String = "", artworkData: Data? = nil, duration: TimeInterval? = nil,
                elapsed: TimeInterval? = nil, elapsedTimestamp: Date = Date(), isPlaying: Bool = false, playbackRate: Double = 1,
                source: MediaSource = .unknown, bundleIdentifier: String? = nil) {
        self.title = title; self.artist = artist; self.album = album; self.artworkData = artworkData
        self.duration = duration; self.elapsed = elapsed; self.elapsedTimestamp = elapsedTimestamp
        self.isPlaying = isPlaying; self.playbackRate = playbackRate; self.source = source; self.bundleIdentifier = bundleIdentifier
    }

    public func supports(_ command: MediaCommand) -> Bool { supportedCommands?.contains(command) ?? true }

    /// Elapsed time extrapolated to `date`.
    public func elapsed(at date: Date) -> TimeInterval? {
        guard let e = elapsed else { return nil }
        let live = isPlaying ? e + date.timeIntervalSince(elapsedTimestamp) * playbackRate : e
        if let d = duration, d > 0 { return min(max(0, live), d) }
        return max(0, live)
    }

    public func progress(at date: Date) -> Double? {
        guard let d = duration, d > 0, let e = elapsed(at: date) else { return nil }
        return (e / d).clamped(to: 0...1)
    }
}

public enum MediaCommand: String, Codable, Sendable { case play, pause, togglePlayPause, nextTrack, previousTrack, toggleShuffle }

// MARK: - System stats

public struct SystemSnapshot: Hashable, Sendable {
    /// 0...1
    public var cpuUsage: Double
    public var perCoreUsage: [Double]
    public var memoryUsed: UInt64
    public var memoryTotal: UInt64
    public var memoryPressure: Double
    public var diskUsed: UInt64
    public var diskTotal: UInt64
    public var networkInBytesPerSec: Double
    public var networkOutBytesPerSec: Double
    /// Celsius, nil when no sensor is readable.
    public var cpuTemperature: Double?
    public var batteryLevel: Double?
    public var isCharging: Bool?
    public var timestamp: Date

    public init(cpuUsage: Double = 0, perCoreUsage: [Double] = [], memoryUsed: UInt64 = 0, memoryTotal: UInt64 = 0, memoryPressure: Double = 0,
                diskUsed: UInt64 = 0, diskTotal: UInt64 = 0, networkInBytesPerSec: Double = 0, networkOutBytesPerSec: Double = 0,
                cpuTemperature: Double? = nil, batteryLevel: Double? = nil, isCharging: Bool? = nil, timestamp: Date = Date()) {
        self.cpuUsage = cpuUsage; self.perCoreUsage = perCoreUsage; self.memoryUsed = memoryUsed; self.memoryTotal = memoryTotal
        self.memoryPressure = memoryPressure; self.diskUsed = diskUsed; self.diskTotal = diskTotal
        self.networkInBytesPerSec = networkInBytesPerSec; self.networkOutBytesPerSec = networkOutBytesPerSec
        self.cpuTemperature = cpuTemperature; self.batteryLevel = batteryLevel; self.isCharging = isCharging; self.timestamp = timestamp
    }

    public var memoryUsage: Double { memoryTotal == 0 ? 0 : Double(memoryUsed) / Double(memoryTotal) }
    public var diskUsage: Double { diskTotal == 0 ? 0 : Double(diskUsed) / Double(diskTotal) }
}

// MARK: - Weather

public enum WeatherCondition: String, Codable, Hashable, Sendable, CaseIterable {
    case clear, mostlyClear, partlyCloudy, cloudy, fog, drizzle, rain, heavyRain, freezingRain, snow, heavySnow, sleet, thunderstorm, hail, unknown
}

public struct WeatherReport: Hashable, Sendable {
    public struct Hour: Hashable, Sendable {
        public var date: Date
        public var temperature: Double
        public var condition: WeatherCondition
        /// Open-Meteo's hourly `is_day`; nil when the provider didn't send it.
        public var isDaylight: Bool?
        public init(date: Date, temperature: Double, condition: WeatherCondition, isDaylight: Bool? = nil) {
            self.date = date; self.temperature = temperature; self.condition = condition; self.isDaylight = isDaylight
        }

        /// Day or night for the hour's icon: the provider's `is_day`, else an
        /// approximation (06:00–18:00 local in `calendar`'s time zone).
        public func isDaytime(calendar: Calendar = .current) -> Bool {
            if let isDaylight { return isDaylight }
            return (6..<18).contains(calendar.component(.hour, from: date))
        }
    }
    public var locationName: String
    public var temperature: Double
    public var apparentTemperature: Double?
    public var high: Double
    public var low: Double
    public var condition: WeatherCondition
    public var isDaylight: Bool
    public var hourly: [Hour]
    public var unit: TemperatureUnit
    public var fetchedAt: Date

    public init(locationName: String, temperature: Double, apparentTemperature: Double? = nil, high: Double, low: Double,
                condition: WeatherCondition, isDaylight: Bool = true, hourly: [Hour] = [], unit: TemperatureUnit = .celsius, fetchedAt: Date = Date()) {
        self.locationName = locationName; self.temperature = temperature; self.apparentTemperature = apparentTemperature
        self.high = high; self.low = low; self.condition = condition; self.isDaylight = isDaylight
        self.hourly = hourly; self.unit = unit; self.fetchedAt = fetchedAt
    }
}

public enum TemperatureUnit: String, Codable, Hashable, Sendable, CaseIterable { case celsius, fahrenheit
    public var symbol: String { self == .celsius ? "°C" : "°F" }
}

public struct GeoCoordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }
}

// MARK: - Calendar

public struct CalendarEvent: Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendarColor: RGBAColor
    public var location: String?
    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, calendarColor: RGBAColor = .systemBlue, location: String? = nil) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.isAllDay = isAllDay
        self.calendarColor = calendarColor; self.location = location
    }
}

// MARK: - Files

public struct FileEntry: Hashable, Identifiable, Sendable {
    public var path: String
    public var name: String
    public var isDirectory: Bool
    public var size: UInt64
    public var dateAdded: Date?
    public var dateModified: Date?
    public var kind: String?
    public init(path: String, name: String, isDirectory: Bool = false, size: UInt64 = 0, dateAdded: Date? = nil, dateModified: Date? = nil, kind: String? = nil) {
        self.path = path; self.name = name; self.isDirectory = isDirectory; self.size = size
        self.dateAdded = dateAdded; self.dateModified = dateModified; self.kind = kind
    }
    public var id: String { path }
}

// MARK: - Windows & displays

public struct WindowInfo: Hashable, Identifiable, Sendable {
    public var windowID: UInt32
    public var processID: Int32
    public var title: String
    public var frame: HarborRect
    public var isMinimized: Bool
    public var isOnScreen: Bool
    public var spaceID: UInt64?
    public init(windowID: UInt32, processID: Int32, title: String, frame: HarborRect, isMinimized: Bool = false, isOnScreen: Bool = true, spaceID: UInt64? = nil) {
        self.windowID = windowID; self.processID = processID; self.title = title; self.frame = frame
        self.isMinimized = isMinimized; self.isOnScreen = isOnScreen; self.spaceID = spaceID
    }
    public var id: UInt32 { windowID }
}

public struct DisplayInfo: Hashable, Identifiable, Sendable {
    /// Stable UUID string (CGDisplayCreateUUIDFromDisplayID).
    public var id: String
    public var name: String
    public var frame: HarborRect
    public var visibleFrame: HarborRect
    public var isMain: Bool
    public var backingScale: Double
    public init(id: String, name: String, frame: HarborRect, visibleFrame: HarborRect, isMain: Bool, backingScale: Double = 2) {
        self.id = id; self.name = name; self.frame = frame; self.visibleFrame = visibleFrame; self.isMain = isMain; self.backingScale = backingScale
    }
}

// MARK: - Permissions

public enum SystemPermission: String, CaseIterable, Codable, Hashable, Sendable {
    case accessibility, screenRecording, automationMusic, automationSpotify, calendar, location, fullDiskAccess
}

public enum PermissionState: String, Codable, Hashable, Sendable { case granted, denied, notDetermined, unknown }

// MARK: - Geometry

/// Hashable, Codable rectangle (CGRect is neither on every platform).
public struct HarborRect: Codable, Hashable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
    public init(_ r: CGRect) { self.init(x: Double(r.origin.x), y: Double(r.origin.y), width: Double(r.size.width), height: Double(r.size.height)) }
    public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public static let zero = HarborRect(x: 0, y: 0, width: 0, height: 0)
    public func contains(x px: Double, y py: Double) -> Bool { px >= x && px <= maxX && py >= y && py <= maxY }
}
