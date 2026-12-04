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
            if info?.artworkData != oldValue?.artworkData {
                artworkImage = info?.artworkData.flatMap(NSImage.init(data:))
            }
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
                self?.info = info
                self?.hasReceivedFirstValue = true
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
    private let service: WeatherProviding?
    private var loop: Task<Void, Never>?
    private var lastFetch: Date = .distantPast

    init(service: WeatherProviding?) {
        self.service = service
        isAvailable = service != nil
    }

    func start() {
        guard loop == nil, service != nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }   // model gone: end the loop
                await self?.load()
                try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
            }
        }
    }

    func stop() { loop?.cancel(); loop = nil }

    func refresh(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastFetch) > 60 else { return }
        Task { [weak self] in await self?.load() }
    }

    private func load() async {
        guard let service else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let r = try await service.currentWeather(unit: unit)
            report = r
            errorMessage = nil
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
        authorization = service.authorization
        guard authorization == .granted else { events = []; return }
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? now.addingTimeInterval(86_400)
        events = (try? await service.events(from: start, to: end)) ?? []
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
    private static let storageKey = "focusTimer.state"

    init(configuration: FocusTimerConfiguration, storage: KeyValueStoring?, clock: HarborClock = SystemClock(), notify: @escaping @MainActor (String, String) -> Void) {
        self.clock = clock
        self.storage = storage
        self.notify = notify
        if let saved = storage?.value(forKey: Self.storageKey)?.stringValue,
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

    private func updateTicker() {
        if timer.isRunning {
            guard ticker == nil else { return }
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
            t.tolerance = 0.1
            RunLoop.main.add(t, forMode: .common)
            ticker = t
        } else {
            ticker?.invalidate(); ticker = nil
        }
    }

    private func tick() {
        now = clock.now
        let transitions = timer.tick(now: now)
        for t in transitions {
            switch t.finished {
            case .focus: notify("Focus session complete", t.next == .longBreak ? "Time for a long break." : "Take a short break.")
            case .shortBreak, .longBreak: notify("Break over", "Ready to focus again?")
            }
        }
        if !transitions.isEmpty { persist(); updateTicker() }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(timer), let s = String(data: data, encoding: .utf8) else { return }
        storage?.set(.string(s), forKey: Self.storageKey)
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
    private var stepsSinceSave = 0
    private static let storageKey = "pet.state"

    init(name: String, storage: KeyValueStoring?, stats: SystemStatsModel?, music: NowPlayingModel?) {
        self.storage = storage
        self.stats = stats
        self.music = music
        if let saved = storage?.value(forKey: Self.storageKey)?.stringValue,
           let data = saved.data(using: .utf8),
           let restored = try? JSONDecoder().decode(PixelPetBrain.self, from: data) {
            brain = restored
        } else {
            brain = PixelPetBrain(state: PetState(name: name, now: Date()), seed: UInt64.random(in: 1...UInt64.max))
        }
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
        guard ticker == nil else { return }
        stats?.addDemand()
        music?.start()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.step() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    func disappear() {
        visibleCount = max(0, visibleCount - 1)
        guard visibleCount == 0, ticker != nil else { return }
        ticker?.invalidate(); ticker = nil
        stats?.removeDemand()   // stop sampling CPU while no pet is visible
        persist()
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
        storage?.set(.string(s), forKey: Self.storageKey)
    }

    func stop() {
        if ticker != nil { stats?.removeDemand() }
        ticker?.invalidate(); ticker = nil; visibleCount = 0
        persist()
    }
}
