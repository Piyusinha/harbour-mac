import Foundation

/// The result of looking at one folder in the Extensions directory.
public struct DiscoveredExtension: Hashable, Sendable {
    public var folder: URL
    public var manifest: ExtensionManifest?
    /// Relative paths of regular files in the folder (max depth 4), for entry checks.
    public var files: Set<String>
    /// Why the manifest could not be read, if it couldn't.
    public var loadError: String?
    public var issues: [ManifestIssue]

    public var isLoadable: Bool { manifest != nil && loadError == nil && !issues.contains { $0.severity == .error } }
}

/// Finds extension folders (`<root>/<name>/manifest.json`) and validates them.
/// Foundation-only so it is unit tested on every platform.
public struct ExtensionScanner {
    public static let manifestFileName = "manifest.json"
    public static let maxManifestBytes = 256 * 1024
    public var validator: ManifestValidator
    public var fileManager: FileManager

    public init(validator: ManifestValidator, fileManager: FileManager = .default) {
        self.validator = validator; self.fileManager = fileManager
    }

    /// Scans `root` (one level deep). Hidden folders and folders without a manifest are skipped.
    public func scan(root: URL) -> [DiscoveredExtension] {
        guard let children = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        return children
            .filter { isDirectory($0) && fileManager.fileExists(atPath: $0.appendingPathComponent(Self.manifestFileName).path) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { inspect(folder: $0) }
    }

    /// Reads and validates a single extension folder.
    public func inspect(folder: URL) -> DiscoveredExtension {
        let files = listFiles(in: folder)
        let manifestURL = folder.appendingPathComponent(Self.manifestFileName)
        do {
            let size = (try? fileManager.attributesOfItem(atPath: manifestURL.path)[.size] as? NSNumber)?.intValue ?? 0
            guard size <= Self.maxManifestBytes else {
                return DiscoveredExtension(folder: folder, manifest: nil, files: files, loadError: "manifest.json is larger than 256 KB", issues: [])
            }
            let data = try Data(contentsOf: manifestURL)
            let manifest = try ExtensionManifest.decode(from: data)
            var v = validator
            v.availableFiles = files
            var issues = v.validate(manifest)
            // A link pointing outside the folder would give the extension (or install/uninstall)
            // access to files it was never granted.
            for link in ExtensionPaths.escapingSymlinks(in: folder, fileManager: fileManager).prefix(3) {
                issues.append(ManifestIssue(.error, "files", "'\(link)' is a symbolic link to outside the extension folder"))
            }
            return DiscoveredExtension(folder: folder, manifest: manifest, files: files, loadError: nil, issues: issues)
        } catch let e as DecodingError {
            return DiscoveredExtension(folder: folder, manifest: nil, files: files, loadError: "manifest.json: " + Self.describe(e), issues: [])
        } catch {
            return DiscoveredExtension(folder: folder, manifest: nil, files: files, loadError: "manifest.json: \(error.localizedDescription)", issues: [])
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Relative file paths, depth-limited so a huge folder can't stall discovery.
    /// Directories that are bundles (e.g. `Widget.bundle`) are also listed, since
    /// native entries point at them.
    func listFiles(in folder: URL, maxDepth: Int = 4, limit: Int = 2000) -> Set<String> {
        var out = Set<String>()
        func walk(_ dir: URL, _ prefix: String, _ depth: Int) {
            guard depth <= maxDepth, out.count < limit,
                  let items = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
            for item in items {
                let rel = prefix.isEmpty ? item.lastPathComponent : prefix + "/" + item.lastPathComponent
                if isDirectory(item) {
                    if ["bundle", "app", "framework"].contains(item.pathExtension) { out.insert(rel) }
                    walk(item, rel, depth + 1)
                } else {
                    out.insert(rel)
                }
            }
        }
        walk(folder, "", 0)
        return out
    }

    static func describe(_ e: DecodingError) -> String {
        switch e {
        case .keyNotFound(let k, _): return "missing \"\(k.stringValue)\""
        case .typeMismatch(_, let c), .valueNotFound(_, let c):
            return "wrong type at \(c.codingPath.map { $0.stringValue }.joined(separator: "."))"
        case .dataCorrupted(let c):
            let path = c.codingPath.map { $0.stringValue }.joined(separator: ".")
            return path.isEmpty ? c.debugDescription : "\(path): \(c.debugDescription)"
        @unknown default: return String(describing: e)
        }
    }
}

/// Resolves an extension's `entry` safely inside its folder (no `..`, no symlink escape).
public enum ExtensionPaths {
    public static func entryURL(folder: URL, entry: String?) -> URL? {
        guard let entry, !entry.isEmpty, !entry.hasPrefix("/"), !entry.split(separator: "/").contains("..") else { return nil }
        let url = folder.appendingPathComponent(entry).standardizedFileURL.resolvingSymlinksInPath()
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().path
        let basePrefix = base.hasSuffix("/") ? base : base + "/"
        guard url.path.hasPrefix(basePrefix) else { return nil }
        return url
    }

    /// True if `url` is the folder itself or inside it.
    public static func isInside(_ url: URL, folder: URL) -> Bool {
        let p = url.standardizedFileURL.resolvingSymlinksInPath().path
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().path
        return p == base || p.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }

    /// A filesystem-safe folder name for an extension id.
    public static func folderName(for id: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        return String(id.map { allowed.contains($0) ? $0 : "-" })
    }
}
