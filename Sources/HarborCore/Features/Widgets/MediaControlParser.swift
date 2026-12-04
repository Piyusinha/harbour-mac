import Foundation

/// Parses the JSON-lines output of `media-control stream` / `media-control get`
/// (ungive/media-control, built on ungive/mediaremote-adapter, BSD-3-Clause).
///
/// Stream lines look like `{"type":"data","diff":true,"payload":{...}}`. When
/// `diff` is true the payload only carries changed keys, and a key set to
/// `null` means "removed". `MediaControlStateMerger` folds lines into the
/// current state; `NowPlayingInfo.from(mediaControlPayload:)` maps the merged
/// dictionary to the domain model.
public enum MediaControlParser {
    public struct StreamLine: Equatable {
        public var isDiff: Bool
        public var payload: [String: JSONValue]
    }

    /// Parses one stream line. Returns nil for blank or non-data lines.
    public static func parseStreamLine(_ line: String) -> StreamLine? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              let obj = value.objectValue else { return nil }
        if let type = obj["type"]?.stringValue, type != "data" { return nil }
        guard let payload = obj["payload"]?.objectValue else { return nil }
        return StreamLine(isDiff: obj["diff"]?.boolValue ?? false, payload: payload)
    }

    /// Parses the output of `media-control get` (a payload object or `null`).
    public static func parseGetOutput(_ output: String) -> [String: JSONValue]? {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        return value.objectValue
    }
}

/// Folds stream lines into the latest full payload.
public struct MediaControlStateMerger: Sendable {
    public private(set) var state: [String: JSONValue] = [:]
    public init() {}

    /// Applies a line and returns the merged state.
    @discardableResult
    public mutating func apply(_ line: MediaControlParser.StreamLine) -> [String: JSONValue] {
        if line.isDiff {
            for (k, v) in line.payload {
                if v.isNull { state[k] = nil } else { state[k] = v }
            }
        } else {
            state = line.payload.filter { !$0.value.isNull }
        }
        return state
    }

    public mutating func reset() { state = [:] }
}

public extension NowPlayingInfo {
    /// Maps a merged media-control payload. Returns nil when nothing is playing
    /// (empty payload or no title).
    static func from(mediaControlPayload p: [String: JSONValue], receivedAt: Date = Date()) -> NowPlayingInfo? {
        guard let title = p["title"]?.stringValue, !title.isEmpty else { return nil }
        let bundle = p["bundleIdentifier"]?.stringValue ?? p["parentApplicationBundleIdentifier"]?.stringValue
        var artwork: Data?
        if let b64 = p["artworkData"]?.stringValue { artwork = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) }
        let timestamp = parseTimestamp(p["timestamp"]) ?? parseMicrosTimestamp(p["timestampEpochMicros"]) ?? receivedAt
        let duration = p["duration"]?.doubleValue ?? p["durationMicros"]?.doubleValue.map { $0 / 1_000_000 }
        let elapsed = p["elapsedTime"]?.doubleValue ?? p["elapsedTimeMicros"]?.doubleValue.map { $0 / 1_000_000 }
        let playing = p["playing"]?.boolValue ?? ((p["playbackRate"]?.doubleValue ?? 0) > 0)
        return NowPlayingInfo(
            title: title,
            artist: p["artist"]?.stringValue ?? "",
            album: p["album"]?.stringValue ?? "",
            artworkData: artwork,
            duration: duration,
            elapsed: elapsed,
            elapsedTimestamp: timestamp,
            isPlaying: playing,
            // A paused player reports rate 0; keep 1 so extrapolation resumes correctly.
            playbackRate: { let r = p["playbackRate"]?.doubleValue ?? 1; return r > 0 ? r : 1 }(),
            source: MediaSource(bundleIdentifier: bundle),
            bundleIdentifier: bundle)
    }

    private static func parseTimestamp(_ v: JSONValue?) -> Date? {
        guard let v else { return nil }
        if let s = v.stringValue {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: s)
        }
        if let n = v.doubleValue { return Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n) }
        return nil
    }

    private static func parseMicrosTimestamp(_ v: JSONValue?) -> Date? {
        guard let n = v?.doubleValue else { return nil }
        return Date(timeIntervalSince1970: n / 1_000_000)
    }
}

public extension MediaSource {
    init(bundleIdentifier: String?) {
        switch bundleIdentifier {
        case "com.apple.Music", "com.apple.iTunes": self = .appleMusic
        case "com.spotify.client": self = .spotify
        case nil: self = .unknown
        default: self = .system
        }
    }
}

/// Parses the single-line output of the AppleScript fallback used for Music and
/// Spotify. The script returns fields separated by ASCII unit separators (0x1F):
/// `state␟title␟artist␟album␟durationSeconds␟positionSeconds`.
public enum AppleScriptNowPlayingParser {
    public static let separator: Character = "\u{1F}"

    public static func parse(_ output: String, source: MediaSource, bundleIdentifier: String, now: Date = Date()) -> NowPlayingInfo? {
        let parts = output.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 6 else { return nil }
        let state = parts[0].lowercased()
        guard state == "playing" || state == "paused" else { return nil }
        let title = parts[1]
        guard !title.isEmpty else { return nil }
        var duration = Double(parts[4].replacingOccurrences(of: ",", with: "."))
        // Spotify reports duration in milliseconds.
        if source == .spotify, let d = duration { duration = d / 1000 }
        let position = Double(parts[5].replacingOccurrences(of: ",", with: "."))
        return NowPlayingInfo(title: title, artist: parts[2], album: parts[3], duration: duration, elapsed: position,
                              elapsedTimestamp: now, isPlaying: state == "playing", playbackRate: 1,
                              source: source, bundleIdentifier: bundleIdentifier)
    }
}
