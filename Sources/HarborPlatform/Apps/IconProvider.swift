import AppKit
import UniformTypeIdentifiers
import HarborCore

/// Real app and file icons from the system, cached by key and point size.
/// Safe to call from the main thread; lookups after the first are O(1).
public final class IconProvider {
    public static let shared = IconProvider()

    private let cache = NSCache<NSString, NSImage>()
    private let workspace: NSWorkspace

    public init(workspace: NSWorkspace = .shared) {
        self.workspace = workspace
        cache.countLimit = 400
    }

    public func icon(for app: AppReference, size: CGFloat) -> NSImage {
        let key = "app:\(app.key)@\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image: NSImage
        if let p = app.path, FileManager.default.fileExists(atPath: p) {
            image = workspace.icon(forFile: p)
        } else if let id = app.bundleIdentifier, let url = workspace.urlForApplication(withBundleIdentifier: id) {
            image = workspace.icon(forFile: url.path)
        } else {
            image = Self.genericAppIcon(workspace)
        }
        return store(image, size: size, key: key)
    }

    public func icon(forFile path: String, size: CGFloat) -> NSImage {
        let key = "file:\(path)@\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image = FileManager.default.fileExists(atPath: path) ? workspace.icon(forFile: path) : workspace.icon(for: .data)
        return store(image, size: size, key: key)
    }

    /// Icon for a file type (stack placeholders).
    public func icon(forType type: UTType, size: CGFloat) -> NSImage {
        let key = "type:\(type.identifier)@\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        return store(workspace.icon(for: type), size: size, key: key)
    }

    /// Drops cached icons (call when apps are installed/updated).
    public func invalidate() { cache.removeAllObjects() }

    private func store(_ source: NSImage, size: CGFloat, key: NSString) -> NSImage {
        // Copy before resizing: NSWorkspace may return shared instances.
        let image = (source.copy() as? NSImage) ?? source
        image.size = NSSize(width: size, height: size)
        cache.setObject(image, forKey: key)
        return image
    }

    private static func genericAppIcon(_ workspace: NSWorkspace) -> NSImage {
        workspace.icon(for: .applicationBundle)
    }
}
