#if os(macOS)
import AppKit
import Foundation
import HarborCore

/// Now-playing information for the Music widget.
///
/// Strategy (researched from ungive/mediaremote-adapter & media-control, BSD-3):
/// 1. Since macOS 15.4 the private MediaRemote framework only answers entitled
///    processes. The `media-control` CLI (Homebrew) works around that via
///    `/usr/bin/perl`; if it is installed we stream its JSON lines. This covers
///    every player (Music, Spotify, browsers, Podcasts…).
/// 2. Otherwise we ask Apple Music and Spotify with AppleScript (needs the
///    Automation permission per app). Event-driven: both players post a
///    distributed notification on every play/pause/track change, which triggers
///    one query. A slow safety poll (10 s, `PollPolicy`) corrects position drift,
///    runs only while one of the players is running and the user is present, and
///    slows down 3× while the dock is hidden. Every Apple Event wakes the player
///    too, so fewer polls also save the player's CPU. Every NSAppleScript call
///    runs on one dedicated serial queue, never the main thread.
public final class NowPlayingService: NowPlayingProviding {
    public enum Backend: Equatable { case mediaControl(path: String), appleScript }

    private let broadcaster = Broadcaster<NowPlayingInfo?>(initial: nil)
    private let logger: HarborLogger
    private let workQueue = DispatchQueue(label: "app.harbor.nowplaying", qos: .utility)
    private var subscriberCount = 0
    private let lock = NSLock()

    // media-control state (workQueue-confined)
    private var streamProcess: Process?
    private var lineBuffer = Data()
    private var merger = MediaControlStateMerger()
    private var restartAttempts = 0

    // AppleScript state (scriptQueue-confined). NSAppleScript is not thread-safe,
    // so every script runs on this one serial queue, off the main thread.
    private let scriptQueue = DispatchQueue(label: "app.harbor.nowplaying.applescript", qos: .utility)
    private lazy var poller = AdaptivePollTimer(queue: scriptQueue) { [weak self] in self?.pollAppleScript() }
    private var pollingWanted = false             // scriptQueue-confined
    private var playerObservers: [(NotificationCenter, NSObjectProtocol)] = []   // scriptQueue-confined
    private var activity: HarborSubscription?
    static let safetyPollInterval: TimeInterval = 10
    /// Posted by the players on every state/track change (userInfo carries the state).
    static let playerNotifications = ["com.apple.Music.playerInfo", "com.apple.iTunes.playerInfo", "com.spotify.client.PlaybackStateChanged"]
    private var lastArtworkURL: String?
    private var lastArtwork: Data?

    public private(set) var backend: Backend

    public static let mediaControlSearchPaths = ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"]
    static let musicBundleID = "com.apple.Music"
    static let spotifyBundleID = "com.spotify.client"

    public init(logger: HarborLogger = PrintLogger(), preferMediaControl: Bool = true) {
        self.logger = logger
        if preferMediaControl, let path = Self.mediaControlSearchPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            backend = .mediaControl(path: path)
        } else {
            backend = .appleScript
        }
        activity = ActivityMonitor.shared.subscribe { [weak self] _ in
            guard let self else { return }
            self.scriptQueue.async { self.reschedulePolling() }
        }
    }

    deinit {
        streamProcess?.terminate()
        playerObservers.forEach { $0.0.removeObserver($0.1) }
    }

    public var nowPlaying: NowPlayingInfo? { broadcaster.latest ?? nil }

    public func subscribe(_ handler: @escaping (NowPlayingInfo?) -> Void) -> HarborSubscription {
        let sub = broadcaster.subscribe(handler)
        lock.lock(); subscriberCount += 1; let first = subscriberCount == 1; lock.unlock()
        if first { start() }
        return HarborSubscription { [weak self] in
            sub.cancel()
            guard let self else { return }
            self.lock.lock(); self.subscriberCount -= 1; let last = self.subscriberCount == 0; self.lock.unlock()
            if last { self.stop() }
        }
    }

    // MARK: - Lifecycle

    private func start() {
        SystemActivityObserver.shared.startIfNeeded()
        switch backend {
        case .mediaControl(let path): workQueue.async { self.startStream(path: path) }
        case .appleScript: scriptQueue.async { self.startPolling() }
        }
    }

    private func stop() {
        workQueue.async {
            self.streamProcess?.terminate()
            self.streamProcess = nil
        }
        scriptQueue.async { self.stopPolling() }
    }

    // MARK: - media-control backend

    private func startStream(path: String) {
        guard streamProcess == nil else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["stream", "--debounce=150"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        merger.reset()
        lineBuffer.removeAll()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self, !data.isEmpty else { return }
            self.workQueue.async { self.consume(data) }
        }
        process.terminationHandler = { [weak self] p in
            pipe.fileHandleForReading.readabilityHandler = nil
            guard let self else { return }
            self.workQueue.async { self.streamEnded(status: p.terminationStatus, path: path) }
        }
        do {
            try process.run()
            streamProcess = process
            logger.info("media-control stream started", category: "nowplaying")
        } catch {
            logger.warning("media-control failed to start: \(error). Falling back to AppleScript.", category: "nowplaying")
            switchToAppleScript()
        }
    }

    private func consume(_ data: Data) {
        lineBuffer.append(data)
        while let nl = lineBuffer.firstIndex(of: 0x0A) {
            let lineData = lineBuffer[lineBuffer.startIndex..<nl]
            lineBuffer.removeSubrange(lineBuffer.startIndex...nl)
            guard let line = String(data: lineData, encoding: .utf8), let parsed = MediaControlParser.parseStreamLine(line) else { continue }
            restartAttempts = 0
            let state = merger.apply(parsed)
            broadcaster.publishIfChanged(NowPlayingInfo.from(mediaControlPayload: state))
        }
        // Guard against a runaway line (e.g. huge artwork without newline).
        if lineBuffer.count > 16 * 1024 * 1024 { lineBuffer.removeAll() }
    }

    private func streamEnded(status: Int32, path: String) {
        let wasRunning = streamProcess != nil
        streamProcess = nil
        guard wasRunning else { return }                 // stopped on purpose
        lock.lock(); let wanted = subscriberCount > 0; lock.unlock()
        guard wanted else { return }
        restartAttempts += 1
        if restartAttempts > 3 {
            logger.warning("media-control keeps exiting (status \(status)); using AppleScript", category: "nowplaying")
            switchToAppleScript()
            return
        }
        let delay = pow(2.0, Double(restartAttempts))
        workQueue.asyncAfter(deadline: .now() + delay) { [weak self] in self?.startStream(path: path) }
    }

    private func switchToAppleScript() {
        backend = .appleScript
        scriptQueue.async { self.startPolling() }
    }

    private func runMediaControl(_ path: String, _ args: [String]) {
        workQueue.async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { self.logger.warning("media-control \(args) failed: \(error)", category: "nowplaying") }
        }
    }

    // MARK: - AppleScript backend (scriptQueue only: NSAppleScript is not thread-safe)

    private func startPolling() {
        guard !pollingWanted else { return }
        pollingWanted = true
        let m = scriptQueue
        func observe(_ center: NotificationCenter, _ name: Notification.Name, only filter: @escaping (Notification) -> Bool = { _ in true },
                     _ action: @escaping () -> Void) {
            playerObservers.append((center, center.addObserver(forName: name, object: nil, queue: nil) { note in
                if filter(note) { m.async(execute: action) }
            }))
        }
        let players: Set<String> = [Self.musicBundleID, Self.spotifyBundleID]
        let isPlayer: (Notification) -> Bool = { note in
            (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier.map(players.contains) ?? false
        }
        for name in Self.playerNotifications {
            observe(DistributedNotificationCenter.default(), Notification.Name(name)) { [weak self] in self?.pollAppleScript() }
        }
        // Start/stop the safety poll as the players launch and quit.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observe(NSWorkspace.shared.notificationCenter, name, only: isPlayer) { [weak self] in
                self?.reschedulePolling()
                self?.pollAppleScript()
            }
        }
        reschedulePolling()
    }

    private func stopPolling() {
        pollingWanted = false
        playerObservers.forEach { $0.0.removeObserver($0.1) }
        playerObservers.removeAll()
        poller.set(interval: nil)
    }

    private func reschedulePolling() {
        guard pollingWanted else { poller.set(interval: nil); return }
        let interval = runningPlayers().isEmpty ? nil
            : PollPolicy.interval(base: Self.safetyPollInterval, activity: ActivityMonitor.shared.state, whenHidden: .slowDown(factor: 3))
        poller.set(interval: interval)
    }

    /// Which supported player to query: the one that is playing wins, Music first.
    private func runningPlayers() -> [(MediaSource, String)] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var out: [(MediaSource, String)] = []
        if running.contains(Self.musicBundleID) { out.append((.appleMusic, Self.musicBundleID)) }
        if running.contains(Self.spotifyBundleID) { out.append((.spotify, Self.spotifyBundleID)) }
        return out
    }

    private func pollAppleScript() {
        let players = runningPlayers()
        guard !players.isEmpty else {
            broadcaster.publishIfChanged(nil)
            return
        }
        var best: NowPlayingInfo?
        var bestArtworkURL: String?
        for (source, bundleID) in players {
            guard let output = Self.run(Self.statusScript(for: source)) else { continue }
            guard let info = AppleScriptNowPlayingParser.parse(output, source: source, bundleIdentifier: bundleID) else { continue }
            if best == nil || (info.isPlaying && !(best?.isPlaying ?? false)) {
                best = info
                let parts = output.split(separator: AppleScriptNowPlayingParser.separator, omittingEmptySubsequences: false)
                bestArtworkURL = parts.count > 6 ? String(parts[6]) : nil
            }
        }
        guard var info = best else {
            broadcaster.publishIfChanged(nil)
            return
        }
        if let urlString = bestArtworkURL, !urlString.isEmpty {
            if urlString == lastArtworkURL { info.artworkData = lastArtwork } else { fetchArtwork(urlString) }
        }
        let previous = broadcaster.latest ?? nil
        // Avoid republishing identical states except for position drift.
        if previous?.title != info.title || previous?.isPlaying != info.isPlaying || abs((previous?.elapsed(at: Date()) ?? 0) - (info.elapsed ?? 0)) > 2 || previous?.artworkData != info.artworkData {
            broadcaster.publish(info)
        }
    }

    private func fetchArtwork(_ urlString: String) {
        lastArtworkURL = urlString
        lastArtwork = nil
        guard let url = URL(string: urlString), url.scheme == "https" else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self, let data else { return }
            self.scriptQueue.async {
                guard self.lastArtworkURL == urlString else { return }
                self.lastArtwork = data
                if var current = self.broadcaster.latest ?? nil {
                    current.artworkData = data
                    self.broadcaster.publish(current)
                }
            }
        }.resume()
    }

    static func statusScript(for source: MediaSource) -> String {
        let app = source == .spotify ? "Spotify" : "Music"
        // Field 6: artwork URL (Spotify only, empty for Music); field 7: shuffle.
        let artwork = source == .spotify ? " & sep & (artwork url of t)" : " & sep & \"\""
        let shuffle = source == .spotify ? "shuffling" : "shuffle enabled"
        return """
        set sep to (ASCII character 31)
        tell application "\(app)"
            set s to (player state as string)
            if s is "stopped" then return "stopped"
            set t to current track
            return s & sep & (name of t) & sep & (artist of t) & sep & (album of t) & sep & ((duration of t) as string) & sep & ((player position) as string)\(artwork) & sep & ((\(shuffle)) as string)
        end tell
        """
    }

    @discardableResult
    static func run(_ source: String) -> String? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if error != nil { return nil }
        return result.stringValue
    }

    // MARK: - Commands

    public func send(_ command: MediaCommand) {
        switch backend {
        case .mediaControl(let path):
            let arg: String
            switch command {
            case .play: arg = "play"
            case .pause: arg = "pause"
            case .togglePlayPause: arg = "toggle-play-pause"
            case .nextTrack: arg = "next-track"
            case .previousTrack: arg = "previous-track"
            case .toggleShuffle: arg = "toggle-shuffle"
            }
            runMediaControl(path, [arg])
        case .appleScript:
            guard let target = currentAppleScriptTarget() else { return }
            let verb: String
            switch command {
            case .play: verb = "play"
            case .pause: verb = "pause"
            case .togglePlayPause: verb = "playpause"
            case .nextTrack: verb = "next track"
            case .previousTrack: verb = "previous track"
            case .toggleShuffle:
                verb = target == "Spotify" ? "set shuffling to not shuffling" : "set shuffle enabled to not shuffle enabled"
            }
            scriptQueue.async {
                Self.run("tell application \"\(target)\" to \(verb)")
                self.pollAppleScript()
            }
        }
        optimisticallyApply(command)
    }

    public func seek(to seconds: TimeInterval) {
        let s = max(0, seconds)
        switch backend {
        case .mediaControl(let path):
            runMediaControl(path, ["seek", String(format: "%.2f", s)])
        case .appleScript:
            guard let target = currentAppleScriptTarget() else { return }
            scriptQueue.async {
                Self.run("tell application \"\(target)\" to set player position to \(String(format: "%.2f", s))")
                self.pollAppleScript()
            }
        }
        if var info = broadcaster.latest ?? nil {
            info.elapsed = s; info.elapsedTimestamp = Date()
            broadcaster.publish(info)
        }
    }

    private func currentAppleScriptTarget() -> String? {
        let current = broadcaster.latest ?? nil
        switch current?.source {
        case .spotify?: return "Spotify"
        case .appleMusic?: return "Music"
        default:
            return runningPlayers().first.map { $0.0 == .spotify ? "Spotify" : "Music" }
        }
    }

    /// Flip the play state immediately so the button responds before the player reports back.
    private func optimisticallyApply(_ command: MediaCommand) {
        guard var info = broadcaster.latest ?? nil else { return }
        let now = Date()
        let newPlaying: Bool
        switch command {
        case .play: newPlaying = true
        case .pause: newPlaying = false
        case .togglePlayPause: newPlaying = !info.isPlaying
        case .toggleShuffle:
            info.isShuffling = !(info.isShuffling ?? false)
            broadcaster.publish(info)
            return
        case .nextTrack, .previousTrack: return
        }
        info.elapsed = info.elapsed(at: now)
        info.elapsedTimestamp = now
        info.isPlaying = newPlaying
        broadcaster.publish(info)
    }
}
#endif
