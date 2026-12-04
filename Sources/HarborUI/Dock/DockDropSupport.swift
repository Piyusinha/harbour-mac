import Foundation
import UniformTypeIdentifiers
import HarborCore

/// Helpers for files and gallery widgets dragged onto the dock.
enum DockDropSupport {
    /// Types accepted by individual tiles (apps, folders, Trash).
    static let acceptedTypes: [UTType] = [.fileURL]
    /// Types accepted by the dock body: files plus `harbor-widget:` text payloads
    /// dragged from the widget gallery (`WidgetDragPayload`).
    static let dockAcceptedTypes: [UTType] = [.fileURL, .plainText]

    /// Thread-safe accumulator for values delivered on arbitrary queues by
    /// `NSItemProvider` (its completion handlers are `@Sendable`, so they can't
    /// mutate a captured `var`).
    private final class Collector<Value>: @unchecked Sendable {
        private var values: [Value] = []
        private let lock = NSLock()
        func append(_ value: Value) { lock.lock(); values.append(value); lock.unlock() }
        var all: [Value] { lock.lock(); defer { lock.unlock() }; return values }
    }

    /// Resolves file URLs from drag providers, then calls back on the main actor.
    static func loadURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        let urls = Collector<URL>()
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { urls.append(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { completion(urls.all) }
        }
    }

    /// Decodes widget payloads (`harbor-widget:…` strings from the gallery),
    /// then calls back on the main actor. File drags are ignored here.
    static func loadWidgetPayloads(from providers: [NSItemProvider], completion: @escaping @MainActor ([WidgetDragPayload]) -> Void) {
        let group = DispatchGroup()
        let payloads = Collector<WidgetDragPayload>()
        for provider in providers
        where !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            && provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            group.enter()
            _ = provider.loadObject(ofClass: String.self) { string, _ in
                if let string, let payload = WidgetDragPayload(string: string) { payloads.append(payload) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { completion(payloads.all) }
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
