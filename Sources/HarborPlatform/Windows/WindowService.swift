import AppKit
import ApplicationServices
import ScreenCaptureKit
import HarborCore
import os

private let windowLog = Logger(subsystem: "app.harbor", category: "windows")

/// Lists an app's windows (Accessibility), acts on them (raise, minimise,
/// close) and captures preview thumbnails (ScreenCaptureKit).
///
/// Approach inspired by DockDoor and AltTab (both GPL-3, no code copied):
/// AX gives titles, minimised state and actions; `_AXUIElementGetWindow` maps
/// each AX window to its CGWindowID; CGWindowList adds layer/alpha for
/// filtering; ScreenCaptureKit captures single windows, including ones that
/// are covered. Requires Accessibility (listing/actions) and Screen Recording
/// (thumbnails); without them it degrades to empty results.
public final class WindowService: WindowProviding {
    private let axQueue = DispatchQueue(label: "app.harbor.windows.ax", qos: .userInitiated)
    /// AX elements of listed windows, for actions. Replaced per process on every listing,
    /// so closed windows don't accumulate.
    private var elements: [UInt32: (pid: Int32, element: AXElement)] = [:]
    private let lock = NSLock()
    private let thumbnails = ExpiringLRUCache<UInt32, Data>(capacity: 48, lifetime: 2.5)
    /// Last good full-size image of each window, for when it can't be captured
    /// as it is: in Stage Manager's strip (shrunk and tilted), on another Space,
    /// full screen elsewhere or minimised. Filled while windows are on stage.
    private let snapshots = ExpiringLRUCache<UInt32, Data>(capacity: 160, lifetime: 3 * 3600)
    private var shareableCache: (content: SCShareableContent, at: Date)?
    private let captureTimeout: TimeInterval
    private var activationObserver: NSObjectProtocol?
    private var snapshotTimer: Timer?
    private var snapshotTask: Task<Void, Never>?
    /// Size snapshots are taken at (the pop-up shows them at 200 × 128).
    static let snapshotSize = CGSize(width: 400, height: 256)

    public init(captureTimeout: TimeInterval = 1.5) {
        self.captureTimeout = captureTimeout
        startSnapshotting()
    }

    /// Off: no ScreenCaptureKit captures at all (no background snapshots, no
    /// thumbnails) and the cached images are dropped, so macOS stops showing
    /// Harbor as recording the screen.
    public var capturesWindowImages = true {
        didSet {
            guard capturesWindowImages != oldValue else { return }
            if capturesWindowImages {
                startSnapshotting()
            } else {
                stopSnapshotting()
                snapshots.removeAll()
                thumbnails.removeAll()
            }
            windowLog.notice("window image capture \(self.capturesWindowImages ? "on" : "off")")
        }
    }

    deinit {
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        snapshotTimer?.invalidate()
    }

    // MARK: Listing

    public func windows(forProcessID pid: Int32) -> [WindowInfo] {
        guard AXIsProcessTrusted() else { return cgOnlyWindows(pid: pid) }
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.3)
        let cgInfo = Self.cgWindowInfo(pid: pid)
        var raw: [RawWindow] = []
        var found: [UInt32: AXElement] = [:]
        for w in app.windows {
            guard let id = w.windowID else { continue }
            let origin = w.position ?? .zero, size = w.size ?? .zero
            let cg = cgInfo[id]
            raw.append(RawWindow(windowID: id, processID: pid, title: w.title ?? "",
                                 frame: HarborRect(x: Double(origin.x), y: Double(origin.y), width: Double(size.width), height: Double(size.height)),
                                 layer: cg?.layer ?? 0, alpha: cg?.alpha ?? 1, isOnScreen: cg?.onScreen ?? false,
                                 isMinimized: w.isMinimized, subrole: w.subrole))
            found[id] = w
        }
        lock.lock()
        elements = elements.filter { $0.value.pid != pid }
        found.forEach { elements[$0.key] = (pid, $0.value) }
        lock.unlock()
        return WindowFiltering.userWindows(raw)
    }

    /// Fallback without Accessibility: on-screen windows from CGWindowList only
    /// (titles need Screen Recording; no minimised windows).
    private func cgOnlyWindows(pid: Int32) -> [WindowInfo] {
        let info = Self.cgWindowInfo(pid: pid)
        let raw = info.map { id, i in
            RawWindow(windowID: id, processID: pid, title: i.title, frame: i.frame, layer: i.layer, alpha: i.alpha, isOnScreen: i.onScreen)
        }
        return WindowFiltering.userWindows(raw.sorted { $0.windowID < $1.windowID })
    }

    private struct CGInfo { var layer: Int; var alpha: Double; var onScreen: Bool; var title: String; var frame: HarborRect }

    /// The whole window list, shared by every per-app lookup made within 0.5 s: the
    /// minimised-window shelf lists every running app in one pass, which used to copy
    /// the full window-server list once per app.
    private static let windowListCache = WindowListCache()

    private final class WindowListCache: @unchecked Sendable {
        private let lock = NSLock()
        private var cached: (list: [[String: Any]], at: Date)?
        func list() -> [[String: Any]] {
            lock.lock(); defer { lock.unlock() }
            if let c = cached, Date().timeIntervalSince(c.at) < 0.5 { return c.list }
            let list = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
            cached = (list, Date())
            return list
        }
    }

    private static func cgWindowInfo(pid: Int32) -> [UInt32: CGInfo] {
        let list = windowListCache.list()
        var out: [UInt32: CGInfo] = [:]
        for w in list {
            guard let owner = w[kCGWindowOwnerPID as String] as? Int32, owner == pid,
                  let num = w[kCGWindowNumber as String] as? UInt32 else { continue }
            var frame = HarborRect.zero
            if let b = w[kCGWindowBounds as String] as? [String: Any],
               let rect = CGRect(dictionaryRepresentation: b as CFDictionary) { frame = HarborRect(rect) }
            out[num] = CGInfo(layer: w[kCGWindowLayer as String] as? Int ?? 0,
                              alpha: w[kCGWindowAlpha as String] as? Double ?? 1,
                              onScreen: w[kCGWindowIsOnscreen as String] as? Bool ?? false,
                              title: w[kCGWindowName as String] as? String ?? "", frame: frame)
        }
        return out
    }

    // MARK: Actions

    private func element(for window: WindowInfo) -> AXElement? {
        lock.lock(); let cached = elements[window.windowID]?.element; lock.unlock()
        if let cached { return cached }
        _ = windows(forProcessID: window.processID)
        lock.lock(); defer { lock.unlock() }
        return elements[window.windowID]?.element
    }

    public func focus(_ window: WindowInfo) {
        axQueue.async { [weak self] in
            guard let self, let el = self.element(for: window) else { return }
            if el.isMinimized { el.set(kAXMinimizedAttribute, kCFBooleanFalse) }
            el.perform(kAXRaiseAction)
            el.set(kAXMainAttribute, kCFBooleanTrue)
            DispatchQueue.main.async {
                _ = NSRunningApplication(processIdentifier: window.processID)?.activate()
            }
        }
    }

    public func minimize(_ window: WindowInfo) {
        axQueue.async { [weak self] in
            self?.element(for: window)?.set(kAXMinimizedAttribute, kCFBooleanTrue)
        }
    }

    public func close(_ window: WindowInfo) {
        axQueue.async { [weak self] in
            guard let self, let el = self.element(for: window),
                  let button: AXUIElement = el.attribute(kAXCloseButtonAttribute) else { return }
            AXElement(button).perform(kAXPressAction)
            self.lock.lock(); self.elements[window.windowID] = nil; self.lock.unlock()
            self.thumbnails.removeAll()
        }
    }

    // MARK: Snapshots

    /// Snapshots the frontmost app's windows shortly after it comes forward
    /// (once Stage Manager has finished moving it on stage) and every few
    /// seconds while it stays in front, so every window has a recent image.
    private func startSnapshotting() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let pid = app?.processIdentifier else { return }
            self?.snapshotSoon(pid: pid, delay: 0.9)
        }
        let timer = Timer(timeInterval: 6, repeats: true) { [weak self] _ in
            guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  pid != ProcessInfo.processInfo.processIdentifier else { return }
            self?.snapshotSoon(pid: pid, delay: 0)
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        snapshotTimer = timer
    }

    private func stopSnapshotting() {
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        snapshotTimer?.invalidate()
        snapshotTimer = nil
        snapshotTask?.cancel()
        snapshotTask = nil
    }

    private func snapshotSoon(pid: Int32, delay: TimeInterval) {
        guard snapshotTask == nil || delay > 0 else { return }   // a periodic pass is still running
        snapshotTask?.cancel()
        snapshotTask = Task { @MainActor [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard !Task.isCancelled, let self else { return }
            await self.snapshotWindows(pid: pid)
            self.snapshotTask = nil
        }
    }

    private func snapshotWindows(pid: Int32) async {
        guard capturesWindowImages else { return }
        guard CGPreflightScreenCaptureAccess() else { windowLog.notice("snapshot skipped: no Screen Recording access"); return }
        guard let content = await shareableContent() else { windowLog.notice("snapshot skipped: window list unavailable"); return }
        let windows = content.windows.filter {
            $0.owningApplication?.processID == pid && $0.windowLayer == 0 && Self.isOnStage($0, displays: content.displays)
        }
        let all = content.windows.filter { $0.owningApplication?.processID == pid && $0.windowLayer == 0 }
        var saved = 0
        for w in windows.prefix(8) {
            if Task.isCancelled { return }
            if let data = await capture(scWindow: w, maxSize: Self.snapshotSize) {
                snapshots.set(data, for: w.windowID)
                thumbnails.set(data, for: w.windowID)
                saved += 1
            }
        }
        windowLog.notice("snapshot pid \(pid): \(all.count) windows, \(windows.count) on stage, \(saved) saved")
    }

    /// Whether a window is shown as itself: on screen, upright and full size.
    /// Stage Manager's strip shrinks windows to ~170 pt tiles at the screen's
    /// edge (partly off screen); captures of those come out tilted or fail.
    static func isOnStage(_ w: SCWindow, displays: [SCDisplay]) -> Bool {
        guard w.isOnScreen, w.frame.width >= 180, w.frame.height >= 120 else { return false }
        let centre = CGPoint(x: w.frame.midX, y: w.frame.midY)
        return displays.isEmpty || displays.contains { $0.frame.contains(centre) }
    }

    // MARK: Thumbnails

    public func thumbnail(for window: WindowInfo, maxSize: CGSize) async -> Data? {
        guard capturesWindowImages else { return nil }
        if let cached = thumbnails.value(for: window.windowID) { return cached }
        guard CGPreflightScreenCaptureAccess() else { return nil }
        // Not on stage (Stage Manager strip, another Space, minimised): the last snapshot.
        if let content = await shareableContent(),
           let scWindow = content.windows.first(where: { $0.windowID == window.windowID }), !Self.isOnStage(scWindow, displays: content.displays) {
            return snapshots.value(for: window.windowID)
        }
        let timeout = captureTimeout
        // Race the capture against a timer. A task group would wait for the
        // (non-cancellable) ScreenCaptureKit call before returning, so the
        // timeout is enforced with a resume-once continuation instead.
        let data: Data? = await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
            let once = ResumeOnce()
            Task { [weak self] in
                let d = await self?.capture(window: window, maxSize: maxSize)
                if once.claim() { cont.resume(returning: d) }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if once.claim() { cont.resume(returning: nil) }
            }
        }
        if let data {
            thumbnails.set(data, for: window.windowID)
            snapshots.set(data, for: window.windowID)
        }
        return data ?? snapshots.value(for: window.windowID)
    }

    private func shareableContent() async -> SCShareableContent? {
        lock.lock(); let cached = shareableCache; lock.unlock()
        if let c = cached, Date().timeIntervalSince(c.at) < 1 { return c.content }
        let content: SCShareableContent
        do { content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) }
        catch { windowLog.notice("window list failed: \(error.localizedDescription, privacy: .public)"); return nil }
        lock.lock(); shareableCache = (content, Date()); lock.unlock()
        return content
    }

    private func capture(window: WindowInfo, maxSize: CGSize) async -> Data? {
        guard let content = await shareableContent(),
              let scWindow = content.windows.first(where: { $0.windowID == window.windowID }) else { return nil }
        return await capture(scWindow: scWindow, maxSize: maxSize)
    }

    /// Captures one window: first on its own (works when it's covered), then,
    /// if that fails (it does for some windows: error -3811), the part of its
    /// display it occupies with only that window included.
    private func capture(scWindow: SCWindow, maxSize: CGSize) async -> Data? {
        let fitted = WindowFiltering.fittedSize(source: (Double(scWindow.frame.width), Double(scWindow.frame.height)),
                                                max: (Double(maxSize.width), Double(maxSize.height)))
        let single = SCContentFilter(desktopIndependentWindow: scWindow)
        let config = SCStreamConfiguration()
        let scale = Double(single.pointPixelScale)
        config.width = max(1, Int(fitted.width * scale))
        config.height = max(1, Int(fitted.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        do {
            let image = try await SCScreenshotManager.captureImage(contentFilter: single, configuration: config)
            return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        } catch {
            windowLog.debug("single-window capture of \(scWindow.windowID) failed: \(error.localizedDescription, privacy: .public)")
        }
        // Fallback: the window's rectangle of its display, that window only.
        guard let content = await shareableContent(),
              let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: scWindow.frame.midX, y: scWindow.frame.midY)) })
        else { return nil }
        let filter = SCContentFilter(display: display, including: [scWindow])
        let region = SCStreamConfiguration()
        region.sourceRect = scWindow.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        region.width = config.width
        region.height = config.height
        region.showsCursor = false
        do {
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: region)
            return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        } catch {
            windowLog.notice("capture of window \(scWindow.windowID) failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

/// Thread-safe "first caller wins" flag for racing continuations.
final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}
