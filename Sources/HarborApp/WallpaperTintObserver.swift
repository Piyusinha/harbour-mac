import AppKit
import Combine
import HarborCore
import HarborPlatform
import HarborUI

/// Keeps `DockStore.wallpaperTints` in step with each display's desktop picture
/// while some Space uses Tinted glass with "Match wallpaper" on.
///
/// macOS has no reliable "wallpaper changed" notification, so this re-checks on
/// Space changes (each Space can have its own picture), screen changes, wake,
/// the undocumented `com.apple.desktop` "BackgroundChanged" distributed
/// notification when it does arrive, and every few minutes. A check is cheap (URL +
/// modification date per screen, `WallpaperTintCache`); only a changed picture is
/// decoded, on a background queue. (Approach after Ice's menu bar colour manager,
/// GPL-3.0, ideas only: Space/screen notifications plus a periodic re-check.)
@MainActor
final class WallpaperTintObserver {
    private let store: DockStore
    private var cache = WallpaperTintCache()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var generation = 0
    private var pendingCheck: DispatchWorkItem?

    init(store: DockStore) {
        self.store = store
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            observers.append((workspace, workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleCheck() }
            }))
        }
        let local = NotificationCenter.default
        observers.append((local, local.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        }))
        let distributed = DistributedNotificationCenter.default()
        observers.append((distributed, distributed.addObserver(forName: Notification.Name("com.apple.desktop"), object: "BackgroundChanged", queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        }))
        let t = Timer(timeInterval: WallpaperTintCache.recheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Turning the toggle on, switching to Tinted or moving the dock to another edge.
        store.$settings
            // $settings fires before the property changes: read the new value from the argument.
            .map { settings in "\(settings.usesWallpaperTint)-\(settings.behaviour.position.rawValue)" }
            .removeDuplicates()
            .sink { [weak self] _ in self?.scheduleCheck(force: true) }
            .store(in: &cancellables)
        store.$displays.dropFirst().sink { [weak self] _ in self?.scheduleCheck() }.store(in: &cancellables)
    }

    /// Coalesces bursts (a Space switch posts several notifications; the picture
    /// for the new Space is in place a moment later).
    private func scheduleCheck(force: Bool = false) {
        pendingCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.check(force: force) } }
        pendingCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func check(force: Bool = false) {
        guard store.needsWallpaperTint else {
            if !store.wallpaperTints.isEmpty { store.setWallpaperTints([:]) }
            cache = WallpaperTintCache()
            return
        }
        if force { cache = WallpaperTintCache() }
        var screens: [String: NSScreen] = [:]
        for screen in NSScreen.screens {
            if let id = ScreenDisplayService.identifier(for: screen) { screens[id] = screen }
        }
        if cache.retain(screens: Set(screens.keys)) { store.setWallpaperTints(cache.colors) }
        let stale = screens.compactMap { id, screen -> WallpaperSampleKey? in
            guard let key = WallpaperSampler.sampleKey(for: screen, screenID: id), cache.needsSample(key) else { return nil }
            return key
        }
        guard !stale.isEmpty else { return }
        generation += 1
        let token = generation
        let edge = store.behaviour.position
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let results = stale.map { key in (key, WallpaperSampler.sample(imageAt: key.imagePath, edge: edge)) }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, token == self.generation else { return }
                    for (key, color) in results { self.cache.store(key, color: color) }
                    self.store.setWallpaperTints(self.cache.colors)
                }
            }
        }
    }

    func stop() {
        observers.forEach { center, token in center.removeObserver(token) }
        observers.removeAll()
        timer?.invalidate(); timer = nil
        pendingCheck?.cancel()
        cancellables.removeAll()
    }
}
