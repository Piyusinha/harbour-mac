import AppKit
import Combine
import CoreGraphics
import SwiftUI
import HarborCore
import HarborSDK

// Shared, extension-owned view models. One instance per extension feeds every
// widget instance, so adding three Now Playing tiles doesn't start three
// subscriptions. Each model starts its service subscription lazily on first use.

/// Now Playing state + commands.
@MainActor
final class NowPlayingModel: ObservableObject {
    @Published private(set) var info: NowPlayingInfo? {
        didSet {
            if info?.artworkData != oldValue?.artworkData { decodeArtwork(info?.artworkData) }
        }
    }
    @Published private(set) var hasReceivedFirstValue = false
    /// Decoded once per artwork change, not per render.
    @Published private(set) var artworkImage: NSImage?
    let isAvailable: Bool
    private let service: NowPlayingProviding?
    private var subscription: HarborCore.HarborSubscription?

    init(service: NowPlayingProviding?) {
        self.service = service
        isAvailable = service != nil
    }

    func start() {
        guard subscription == nil, let service else { return }
        subscription = service.subscribe { [weak self] info in
            Task { @MainActor in
                guard let self else { return }
                // @Published fires on every assignment; only assign real changes.
                if self.info != info { self.info = info }
                if !self.hasReceivedFirstValue { self.hasReceivedFirstValue = true }
            }
        }
        // A service with nothing to report (no player open) may never send a
        // first value; after a moment that means "Not Playing", not "Loading…".
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if let self, !self.hasReceivedFirstValue { self.hasReceivedFirstValue = true }
        }
    }

    private var artworkGeneration = 0

    /// Decodes and downsamples artwork (often 1000+ px) off the main thread, once per
    /// change. `NSImage(data:)` would decode lazily, at full size, on the main thread
    /// during the first draw.
    private func decodeArtwork(_ data: Data?) {
        artworkGeneration += 1
        let generation = artworkGeneration
        guard let data else { artworkImage = nil; return }
        Task.detached(priority: .utility) { [weak self] in
            let image = ArtworkDecoder.thumbnail(data, maxPixelSize: 256)
            await MainActor.run {
                guard let self, self.artworkGeneration == generation else { return }
                self.artworkImage = image
            }
        }
    }

    func stop() { subscription?.cancel(); subscription = nil }

    func send(_ command: MediaCommand) { service?.send(command) }
    func seek(to seconds: TimeInterval) { service?.seek(to: seconds) }

}

/// Live system statistics plus short histories for sparklines.
@MainActor
final class SystemStatsModel: ObservableObject {
    @Published private(set) var snapshot: SystemSnapshot?
    @Published private(set) var cpuHistory = SampleHistory(capacity: 40)
    @Published private(set) var memoryHistory = SampleHistory(capacity: 40)
    @Published private(set) var netInHistory = SampleHistory(capacity: 40)
    @Published private(set) var netOutHistory = SampleHistory(capacity: 40)
    @Published private(set) var temperatureHistory = SampleHistory(capacity: 40)
    let isAvailable: Bool
    private let service: SystemStatsProviding?
    private var subscription: HarborCore.HarborSubscription?
    /// Visible consumers (stats widgets, the pet). Sampling runs only while > 0.
    private var demand = 0

    init(service: SystemStatsProviding?) {
        self.service = service
        isAvailable = service != nil
    }

    /// Call when a consumer appears; balance with `removeDemand()`.
    func addDemand() {
        demand += 1
        start()
    }

    /// Call when a consumer disappears; sampling stops when none is left.
    func removeDemand() {
        demand = max(0, demand - 1)
        if demand == 0 { stop() }
    }

    func start() {
        guard subscription == nil, let service else { return }
        subscription = service.subscribe(interval: 2) { [weak self] snap in
            Task { @MainActor in self?.ingest(snap) }
        }
    }

    func stop() { subscription?.cancel(); subscription = nil }

    private func ingest(_ s: SystemSnapshot) {
        snapshot = s
        cpuHistory.append(s.cpuUsage)
        memoryHistory.append(s.memoryUsage)
        netInHistory.append(s.networkInBytesPerSec)
        netOutHistory.append(s.networkOutBytesPerSec)
        if let t = s.cpuTemperature { temperatureHistory.append(t) }
    }
}

/// Weather with periodic refresh.
@MainActor
final class WeatherModel: ObservableObject {
    @Published private(set) var report: WeatherReport?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    let isAvailable: Bool
    var unit: TemperatureUnit = .celsius { didSet { if oldValue != unit { refresh(force: true) } } }
    /// City to report on; nil uses the Mac's location. Callers refresh after changing it.
    var city: String?
    private let service: WeatherProviding?
    private var loop: Task<Void, Never>?
    private var lastFetch: Date = .distantPast
    private var activity: HarborCore.HarborSubscription?
    /// Weather widgets currently showing this model (one model per city/unit).
    private var viewers = 0
    private var wasShown = false
    /// Shown before and by no widget now (a model just created for a widget that
    /// hasn't appeared yet is not idle).
    var isIdle: Bool { wasShown && viewers == 0 }

    init(service: WeatherProviding?) {
        self.service = service
        isAvailable = service != nil
    }

    /// A widget appeared: refresh loop runs while at least one shows this model.
    func appear() { viewers += 1; wasShown = true; start() }

    /// A widget disappeared; the loop stops with the last one.
    func disappear() {
        viewers = max(0, viewers - 1)
        if viewers == 0 { stop() }
    }

    func start() {
        guard loop == nil, service != nil else { return }
        // Task.sleep doesn't advance while the Mac sleeps: refresh on return instead of
        // showing last night's forecast for up to 15 minutes. (The service caches 15 min.)
        activity = ActivityMonitor.shared.subscribe { [weak self] _ in
            Task { @MainActor in
                let present = ActivityMonitor.shared.state.isUserPresent   // latest, not captured
                self?.userPresenceChanged(present)
            }
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }   // model gone: end the loop
                await self?.load()
                try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
            }
        }
    }

    func stop() { loop?.cancel(); loop = nil; activity = nil }

    private var wasPresent = true

    private func userPresenceChanged(_ present: Bool) {
        defer { wasPresent = present }
        guard present, !wasPresent, loop != nil, Date().timeIntervalSince(lastFetch) > 15 * 60 else { return }
        refresh()
    }

    func refresh(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastFetch) > 60 else { return }
        Task { [weak self] in await self?.load() }
    }

    private func load() async {
        guard let service else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let r = try await service.currentWeather(unit: unit, city: city)
            if report != r { report = r }
            if errorMessage != nil { errorMessage = nil }
            lastFetch = Date()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// Today's events, refreshed on store changes and every 5 minutes.
@MainActor
final class CalendarModel: ObservableObject {
    @Published private(set) var events: [CalendarEvent] = []
    @Published private(set) var authorization: PermissionState = .unknown
    let isAvailable: Bool
    private let service: CalendarProviding?
    private var changeSubscription: HarborCore.HarborSubscription?
    private var loop: Task<Void, Never>?

    init(service: CalendarProviding?) {
        self.service = service
        isAvailable = service != nil
        authorization = service?.authorization ?? .unknown
    }

    func start() {
        guard loop == nil, let service else { return }
        changeSubscription = service.subscribeToChanges { [weak self] in
            Task { @MainActor in await self?.reload() }
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }   // model gone: end the loop
                await self?.reload()
                try? await Task.sleep(nanoseconds: 5 * 60 * 1_000_000_000)
            }
        }
    }

    func stop() { loop?.cancel(); loop = nil; changeSubscription?.cancel(); changeSubscription = nil }

    func requestAccess() {
        guard let service else { return }
        Task { [weak self] in
            _ = await service.requestAccess()
            await self?.reload()
        }
    }

    private func reload() async {
        guard let service else { return }
        let auth = service.authorization
        if authorization != auth { authorization = auth }
        guard auth == .granted else { if !events.isEmpty { events = [] }; return }
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? now.addingTimeInterval(86_400)
        let fresh = (try? await service.events(from: start, to: end)) ?? []
        // EventKit posts bursts of change notifications while syncing; identical
        // results must not invalidate the widget.
        if fresh != events { events = fresh }
    }
}

/// The shared focus timer. Persisted in the extension's key-value storage so it
/// survives relaunch; notifies when a phase ends.
@MainActor
final class FocusTimerModel: ObservableObject {
    @Published private(set) var timer: FocusTimer
    @Published private(set) var now = Date()
    private let clock: HarborClock
    private let storage: KeyValueStoring?
    private let notify: @MainActor (String, String) -> Void
    private var ticker: Timer?
    private var tickerIsLive = false
    private var activity: HarborCore.HarborSubscription?
    private var dockOnScreen = ActivityMonitor.shared.state.isDockOnScreen
    private let storageKey: String

    /// The shared timer keeps the original key; a widget with its own lengths has its own.
    nonisolated static func storageKey(owner: UUID?) -> String {
        owner.map { "focusTimer.state.\($0.uuidString)" } ?? "focusTimer.state"
    }

    init(configuration: FocusTimerConfiguration, storage: KeyValueStoring?, storageKey: String = FocusTimerModel.storageKey(owner: nil),
         clock: HarborClock = SystemClock(), notify: @escaping @MainActor (String, String) -> Void) {
        self.clock = clock
        self.storage = storage
        self.storageKey = storageKey
        self.notify = notify
        if let saved = storage?.value(forKey: storageKey)?.stringValue,
           let data = saved.data(using: .utf8),
           var restored = try? JSONDecoder().decode(FocusTimer.self, from: data) {
            restored.configuration = configuration
            timer = restored
        } else {
            timer = FocusTimer(configuration: configuration)
        }
        now = clock.now
        _ = timer.tick(now: now) // catch up on phases that ended while Harbor was closed
        updateTicker()
        activity = ActivityMonitor.shared.subscribe { [weak self] _ in
            Task { @MainActor in
                let visible = ActivityMonitor.shared.state.isDockOnScreen   // latest, not captured
                self?.setDockOnScreen(visible)
            }
        }
    }

    private func setDockOnScreen(_ visible: Bool) {
        guard visible != dockOnScreen else { return }
        dockOnScreen = visible
        if visible { now = clock.now; if !tickAndNotify().isEmpty { persist() } }
        updateTicker()
    }

    func updateConfiguration(_ c: FocusTimerConfiguration) {
        guard c != timer.configuration else { return }
        timer.configuration = c
        persist()
    }

    var remaining: TimeInterval { timer.remaining(at: now) }
    var fractionRemaining: Double { timer.fractionRemaining(at: now) }

    func toggle() { timer.toggle(now: clock.now); changed() }
    func reset() { timer.reset(); changed() }
    func skip() { _ = timer.skip(now: clock.now); changed() }

    private func changed() {
        now = clock.now
        persist()
        updateTicker()
    }

    /// While running and visible: 1 Hz (tolerance 0.1 s) for the countdown. While
    /// running but nobody can see the dock: one timer for the end of the phase only,
    /// so the notification still fires on time with ~0 wake-ups in between.
    private func updateTicker() {
        ticker?.invalidate(); ticker = nil
        guard case .running(let end) = timer.runState else { return }
        let live = dockOnScreen
        tickerIsLive = live
        let t: Timer
        if live {
            // On whole seconds, like the clocks' AlignedTimelineSchedule, so macOS
            // can serve the clock, the pet and the timer with one wake-up.
            t = Timer(fire: Self.nextWholeSecond(), interval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
            t.tolerance = 0.1
        } else {
            t = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
            t.tolerance = 0.5
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func tick() {
        let transitions = tickAndNotify()
        if tickerIsLive { now = clock.now }
        if !transitions.isEmpty { now = clock.now; persist(); updateTicker() }
        else if !tickerIsLive { updateTicker() }   // woke early (tolerance): re-arm for the end
    }

    /// The next wall-clock whole second (timers aligned to it coalesce with the clocks).
    nonisolated static func nextWholeSecond(after now: Date = Date()) -> Date {
        Date(timeIntervalSinceReferenceDate: now.timeIntervalSinceReferenceDate.rounded(.down) + 1)
    }

    @discardableResult
    private func tickAndNotify() -> [FocusTimer.Transition] {
        let transitions = timer.tick(now: clock.now)
        for t in transitions {
            switch t.finished {
            case .focus: notify("Focus session complete", t.next == .longBreak ? "Time for a long break." : "Take a short break.")
            case .shortBreak, .longBreak: notify("Break over", "Ready to focus again?")
            }
        }
        return transitions
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(timer), let s = String(data: data, encoding: .utf8) else { return }
        storage?.set(.string(s), forKey: storageKey)
    }

    func stop() { ticker?.invalidate(); ticker = nil }
}

/// The pixel pet, stepped at 1 Hz while any pet widget is visible.
@MainActor
final class PetModel: ObservableObject {
    @Published private(set) var brain: PixelPetBrain
    private let storage: KeyValueStoring?
    private weak var stats: SystemStatsModel?
    private weak var music: NowPlayingModel?
    private var ticker: Timer?
    private var visibleCount = 0
    private var activity: HarborCore.HarborSubscription?
    private var dockOnScreen = true
    private var stepsSinceSave = 0
    private let storageKey: String

    /// The shared pet keeps the original key; a widget with its own name has its own pet.
    nonisolated static func storageKey(owner: UUID?) -> String {
        owner.map { "pet.state.\($0.uuidString)" } ?? "pet.state"
    }

    init(name: String, storage: KeyValueStoring?, storageKey: String = PetModel.storageKey(owner: nil),
         stats: SystemStatsModel?, music: NowPlayingModel?) {
        self.storage = storage
        self.storageKey = storageKey
        self.stats = stats
        self.music = music
        if let saved = storage?.value(forKey: storageKey)?.stringValue,
           let data = saved.data(using: .utf8),
           let restored = try? JSONDecoder().decode(PixelPetBrain.self, from: data) {
            brain = restored
        } else {
            brain = PixelPetBrain(state: PetState(name: name, now: Date()), seed: UInt64.random(in: 1...UInt64.max))
        }
        setName(name)   // the configured name wins over a saved one
    }

    func setName(_ name: String) {
        guard !name.isEmpty, brain.state.name != name else { return }
        var s = brain.state
        s.name = name
        brain = PixelPetBrain(state: s, seed: UInt64.random(in: 1...UInt64.max))
        persist()
    }

    func appear() {
        visibleCount += 1
        if activity == nil {
            activity = ActivityMonitor.shared.subscribe { [weak self] _ in
                Task { @MainActor in
                    let visible = ActivityMonitor.shared.state.isDockOnScreen   // latest, not captured
                    self?.setDockOnScreen(visible)
                }
            }
        }
        updateTicker()
    }

    func disappear() {
        visibleCount = max(0, visibleCount - 1)
        if visibleCount == 0 { activity = nil }
        updateTicker()
    }

    private func setDockOnScreen(_ visible: Bool) {
        guard visible != dockOnScreen else { return }
        dockOnScreen = visible
        updateTicker()
    }

    /// Steps at 1 Hz (tolerance 0.2 s) only while a pet is in a dock that is on
    /// screen; also holds the stats/music demand only then (the pet reads CPU load).
    private func updateTicker() {
        let wanted = visibleCount > 0 && dockOnScreen
        if wanted, ticker == nil {
            stats?.addDemand()
            music?.start()
            let t = Timer(fire: FocusTimerModel.nextWholeSecond(), interval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.step() }
            }
            t.tolerance = 0.2
            RunLoop.main.add(t, forMode: .common)
            ticker = t
        } else if !wanted, ticker != nil {
            ticker?.invalidate(); ticker = nil
            stats?.removeDemand()   // stop sampling CPU while no pet is visible
            persist()
        }
    }

    func feed() {
        brain.feed(now: Date())
        persist()
    }

    private func step() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0) ?? .null)
        let inputs = PetInputs(cpuLoad: stats?.snapshot?.cpuUsage ?? 0,
                               isMusicPlaying: music?.info?.isPlaying ?? false,
                               idleSeconds: idle)
        brain.step(inputs: inputs, now: Date())
        stepsSinceSave += 1
        if stepsSinceSave >= 60 { persist() }
    }

    private func persist() {
        stepsSinceSave = 0
        guard let data = try? JSONEncoder().encode(brain), let s = String(data: data, encoding: .utf8) else { return }
        storage?.set(.string(s), forKey: storageKey)
    }

    func stop() {
        if ticker != nil { stats?.removeDemand() }
        ticker?.invalidate(); ticker = nil; visibleCount = 0
        activity = nil
        persist()
    }
}
