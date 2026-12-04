import AppKit
import ApplicationServices
import ScreenCaptureKit
import HarborCore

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
    private var shareableCache: (content: SCShareableContent, at: Date)?
    private let captureTimeout: TimeInterval

    public init(captureTimeout: TimeInterval = 1.5) { self.captureTimeout = captureTimeout }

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

    // MARK: Thumbnails

    public func thumbnail(for window: WindowInfo, maxSize: CGSize) async -> Data? {
        if let cached = thumbnails.value(for: window.windowID) { return cached }
        guard CGPreflightScreenCaptureAccess() else { return nil }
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
        if let data { thumbnails.set(data, for: window.windowID) }
        return data
    }

    private func shareableContent() async -> SCShareableContent? {
        lock.lock(); let cached = shareableCache; lock.unlock()
        if let c = cached, Date().timeIntervalSince(c.at) < 1 { return c.content }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return nil }
        lock.lock(); shareableCache = (content, Date()); lock.unlock()
        return content
    }

    private func capture(window: WindowInfo, maxSize: CGSize) async -> Data? {
        guard let content = await shareableContent(),
              let scWindow = content.windows.first(where: { $0.windowID == window.windowID }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let config = SCStreamConfiguration()
        let scale = Double(filter.pointPixelScale)
        let fitted = WindowFiltering.fittedSize(source: (Double(scWindow.frame.width), Double(scWindow.frame.height)),
                                                max: (Double(maxSize.width), Double(maxSize.height)))
        config.width = max(1, Int(fitted.width * scale))
        config.height = max(1, Int(fitted.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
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
