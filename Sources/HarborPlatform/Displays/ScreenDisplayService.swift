import AppKit
import ApplicationServices   // CGDisplayCreateUUIDFromDisplayID (ColorSync)
import HarborCore

/// Connected displays with stable identifiers, republished whenever the screen
/// configuration changes (plug/unplug, resolution, arrangement, menu bar move).
public final class ScreenDisplayService: DisplayProviding {
    private let broadcaster = Broadcaster<[DisplayInfo]>(initial: [])
    private var observer: NSObjectProtocol?

    public init() {
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        if Thread.isMainThread { refresh() } else { DispatchQueue.main.async { [weak self] in self?.refresh() } }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    public var displays: [DisplayInfo] { broadcaster.latest ?? [] }

    public func subscribe(_ handler: @escaping ([DisplayInfo]) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }

    /// Must run on the main thread (NSScreen).
    public func refresh() {
        let screens = NSScreen.screens
        let infos = screens.enumerated().map { index, screen in
            DisplayInfo(id: Self.identifier(for: screen) ?? "display-\(index)", name: screen.localizedName,
                        frame: HarborRect(screen.frame), visibleFrame: HarborRect(screen.visibleFrame),
                        isMain: index == 0, backingScale: Double(screen.backingScaleFactor))
        }
        if infos != broadcaster.latest { broadcaster.publish(infos) }
    }

    public static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Stable across reboots and reconnection (unlike CGDirectDisplayID).
    public static func identifier(for screen: NSScreen) -> String? {
        guard let id = displayID(for: screen), let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// Finds the NSScreen for a `DisplayInfo.id`.
    public static func screen(withIdentifier identifier: String) -> NSScreen? {
        NSScreen.screens.first { Self.identifier(for: $0) == identifier }
    }
}
