import Foundation
import UniformTypeIdentifiers
import HarborCore

/// Helpers for files dragged onto the dock.
enum DockDropSupport {
    static let acceptedTypes: [UTType] = [.fileURL]

    /// Resolves file URLs from drag providers, then calls back on the main actor.
    static func loadURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { lock.lock(); urls.append(url); lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { completion(urls) }
        }
    }

    /// Builds an app reference for a dropped `.app` bundle.
    static func appReference(for url: URL) -> AppReference? {
        guard url.pathExtension.lowercased() == "app" else { return nil }
        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return AppReference(bundleIdentifier: bundle?.bundleIdentifier, path: url.path, displayName: name)
    }
}
