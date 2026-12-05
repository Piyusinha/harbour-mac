import Foundation

// Shared by the app (ExtensionRegistry) and the `harbor` developer CLI (HarborCLI).
// Inspiration: Raycast's `ray develop` (MIT, github.com/raycast/extensions docs: auto-reload
// on save, logs in the terminal) and SwiftBar's plug-in folder workflow (MIT). Independent code.

// MARK: - Reload requests (`harbor reload <id>`)

/// The distributed notification `harbor reload` posts and `ExtensionRegistry` observes while
/// developer mode is on. The notification's `object` is the extension id, or `"*"` for all
/// folder extensions (userInfo is not used, so it works across sandbox boundaries).
public enum ExtensionReloadRequest: Hashable, Sendable {
    case all
    case extensionID(String)

    public static let notificationName = "app.harbor.reload-extension"
    static let allMarker = "*"

    /// The notification `object` for this request.
    public var object: String {
        switch self {
        case .all: return Self.allMarker
        case .extensionID(let id): return id
        }
    }

    /// Parses a received notification object; nil for anything that isn't `*` or a plausible id
    /// (any process of the user can post distributed notifications).
    public init?(object: String?) {
        guard let raw = object?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw == Self.allMarker { self = .all; return }
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        guard raw.count <= 128, raw.allSatisfy({ allowed.contains($0) }), raw.contains(".") else { return nil }
        self = .extensionID(raw)
    }
}

// MARK: - Installing a folder

/// Validates an extension folder and copies it into the Extensions folder, the way
/// Settings › Install from Folder… does (`ExtensionRegistry.install` uses it too).
public enum ExtensionFolderInstaller {
    public enum Failure: LocalizedError, Equatable {
        case invalid(String)
        public var errorDescription: String? {
            switch self { case .invalid(let why): return why }
        }
    }

    /// The folder's manifest if it has no errors (warnings are returned for display).
    public static func check(folder: URL, validator: ManifestValidator,
                             fileManager: FileManager = .default) throws -> (manifest: ExtensionManifest, warnings: [ManifestIssue]) {
        let inspected = ExtensionScanner(validator: validator, fileManager: fileManager).inspect(folder: folder)
        if let err = inspected.loadError { throw Failure.invalid(err) }
        guard let manifest = inspected.manifest else { throw Failure.invalid("manifest.json is missing") }
        if let firstError = inspected.issues.first(where: { $0.severity == .error }) { throw Failure.invalid(firstError.description) }
        return (manifest, inspected.issues.filter { $0.severity == .warning })
    }

    /// `<extensionsDirectory>/<safe folder name for the id>`.
    public static func destination(for manifest: ExtensionManifest, in extensionsDirectory: URL) throws -> URL {
        let destination = extensionsDirectory.appendingPathComponent(ExtensionPaths.safeFolderName(for: manifest.id), isDirectory: true)
        guard ExtensionPaths.isDirectChild(destination, of: extensionsDirectory) else {
            throw Failure.invalid("can't install \(manifest.id) outside the Extensions folder")
        }
        return destination
    }

    /// Replaces `destination` with a copy of `folder` (nothing happens if they are the same
    /// folder). Symbolic links are copied as links; the copy is checked again for links that
    /// leave the folder, in case the source changed after it was validated.
    public static func copy(_ folder: URL, to destination: URL, extensionsDirectory: URL, fileManager: FileManager = .default) throws {
        guard folder.standardizedFileURL != destination.standardizedFileURL else { return }
        guard ExtensionPaths.isDirectChild(destination, of: extensionsDirectory) else {
            throw Failure.invalid("can't install outside the Extensions folder")
        }
        if fileManager.fileExists(atPath: destination.path) { try fileManager.removeItem(at: destination) }
        try fileManager.createDirectory(at: extensionsDirectory, withIntermediateDirectories: true)
        try fileManager.copyItem(at: folder, to: destination)
        let escaping = ExtensionPaths.escapingSymlinks(in: destination, fileManager: fileManager)
        if !escaping.isEmpty {
            try? fileManager.removeItem(at: destination)
            throw Failure.invalid("'\(escaping[0])' is a symbolic link to outside the extension folder")
        }
    }
}

// MARK: - Templates (`harbor new`)

/// Starter extensions for `harbor new <script|web|native> <name>`. Each one validates with
/// `ManifestValidator` as generated (a native one once `build.sh` has produced its bundle) and
/// shows the tap and drop hooks.
public enum ExtensionScaffold {
    public enum Template: String, CaseIterable, Sendable {
        case script, web, native
    }

    public struct File: Hashable, Sendable {
        public var path: String
        public var contents: String
        public var isExecutable: Bool
        public init(path: String, contents: String, isExecutable: Bool = false) {
            self.path = path; self.contents = contents; self.isExecutable = isExecutable
        }
    }

    /// "My Cool Widget!" → "my-cool-widget" (folder name and the end of the default id).
    public static func slug(_ name: String) -> String {
        var out = ""
        var lastDash = true
        for ch in name.lowercased() {
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                out.append(ch); lastDash = false
            } else if !lastDash {
                out.append("-"); lastDash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        if out.isEmpty { out = "extension" }
        if out.first?.isNumber == true { out = "x" + out }
        return String(out.prefix(60))
    }

    /// "my-cool-widget" → "MyCoolWidget" (Swift module and type names for native templates).
    public static func typeName(_ name: String) -> String {
        let parts = slug(name).split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }
        let joined = parts.joined()
        return joined.first?.isLetter == true ? joined : "X" + joined
    }

    public static func defaultID(for name: String) -> String { "com.example." + slug(name) }

    /// The files of a new extension, relative to its folder.
    public static func files(template: Template, name: String, id: String? = nil, harborRepository: String = "../harbour-mac") -> [File] {
        let id = id ?? defaultID(for: name)
        switch template {
        case .script: return scriptFiles(name: name, id: id)
        case .web: return webFiles(name: name, id: id)
        case .native: return nativeFiles(name: name, id: id, harborRepository: harborRepository)
        }
    }

    /// A JSON string literal (quotes included).
    static func json(_ s: String) -> String {
        guard let data = try? JSONEncoder().encode([s]), let text = String(data: data, encoding: .utf8) else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }

    /// A Swift string literal (quotes included).
    static func swift(_ s: String) -> String {
        var out = "\""
        for ch in s.unicodeScalars {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if ch.value < 0x20 { out += "\\u{\(String(ch.value, radix: 16))}" } else { out.unicodeScalars.append(ch) }
            }
        }
        return out + "\""
    }

    private static func scriptFiles(name: String, id: String) -> [File] {
        let manifest = """
        {
          "id": \(json(id)),
          "name": \(json(name)),
          "version": "0.1.0",
          "description": "A script widget. Tap it to count, drop files on it to reset.",
          "icon": "hand.tap",
          "runtime": "script",
          "entry": "widget.sh",
          "permissions": ["runScript"],
          "widgets": [
            { "kind": "main", "name": \(json(name)), "sizes": ["S", "M"], "defaultSize": "S", "refreshInterval": 60 }
          ],
          "actions": { "onTap": "widget.sh --tap", "onDrop": "widget.sh --drop" }
        }

        """
        let script = """
        #!/bin/sh
        # A Harbor script widget (Docs/EXTENSIONS.md).
        #   no arguments          draw the widget: print JSON (or SwiftBar-style text)
        #   --tap                 the widget was tapped           (manifest "actions.onTap")
        #   --drop FILE...        files were dropped on it        (manifest "actions.onDrop")
        # Harbor runs the widget again after a hook. stderr goes to the developer log panel.
        # Try it without the app:  harbor run-script .   |   harbor run-script . --tap
        DIR="${HARBOR_SUPPORT_DIR:-${TMPDIR:-/tmp}/harbor-dev}"
        mkdir -p "$DIR"
        STATE="$DIR/count"

        case "$1" in
          --tap)
            n=$(cat "$STATE" 2>/dev/null || echo 0)
            echo $((n + 1)) > "$STATE"
            exit 0 ;;
          --drop)
            shift
            echo "dropped $# file(s): $*" >&2
            echo 0 > "$STATE"
            exit 0 ;;
        esac

        n=$(cat "$STATE" 2>/dev/null || echo 0)
        printf '{ "title": "Taps", "value": "%s", "subtitle": "tap to count", "symbol": "hand.tap" }\\n' "$n"

        """
        return [File(path: "manifest.json", contents: manifest), File(path: "widget.sh", contents: script, isExecutable: true)]
    }

    private static func webFiles(name: String, id: String) -> [File] {
        let manifest = """
        {
          "id": \(json(id)),
          "name": \(json(name)),
          "version": "0.1.0",
          "description": "A web widget. Tap it to count, drop files on it to see their names.",
          "icon": "globe",
          "runtime": "web",
          "entry": "index.html",
          "permissions": [],
          "widgets": [
            { "kind": "main", "name": \(json(name)), "sizes": ["S", "M", "L"], "defaultSize": "S" }
          ],
          "actions": { "onTap": true, "onDrop": true }
        }

        """
        let html = """
        <!doctype html>
        <html>
        <head>
          <meta charset="utf-8">
          <style>
            html, body { margin: 0; height: 100%; font: 600 13px -apple-system, system-ui, sans-serif; }
            body { display: flex; flex-direction: column; justify-content: center; padding: var(--harbor-padding, 10px); box-sizing: border-box; }
            html[data-tone="dark"] body, html[data-tone="glass"] body { color: white; }
            #value { font-size: 28px; color: var(--harbor-accent, #0A84FF); }
            #label { opacity: 0.7; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
          </style>
        </head>
        <body>
          <div id="value">0</div>
          <div id="label">tap to count</div>
          <script>
            // window.harbor is ready before this runs (Docs/EXTENSIONS.md, "Web runtime").
            let count = Number(harbor.store.get('count') || 0);
            const render = () => { document.getElementById('value').textContent = count; };
            harbor.onTap(() => {                       // a click, or Return/VoiceOver on the tile
              count += 1;
              harbor.store.set('count', count);
              render();
            });
            harbor.onDrop((drop) => {                  // drop.paths, drop.names (the page can't read the files)
              document.getElementById('label').textContent = drop.names.join(', ');
              harbor.log('dropped ' + drop.paths.length + ' file(s)');
            });
            render();
            harbor.ready();
          </script>
        </body>
        </html>

        """
        return [File(path: "manifest.json", contents: manifest), File(path: "index.html", contents: html)]
    }

    private static func nativeFiles(name: String, id: String, harborRepository: String) -> [File] {
        let type = typeName(name)
        let repoDefault = harborRepository.hasPrefix("/") ? harborRepository : "$HERE/" + harborRepository
        let manifest = """
        {
          "id": \(json(id)),
          "name": \(json(name)),
          "version": "0.1.0",
          "description": "A native SwiftUI widget. Run build.sh first.",
          "icon": "swift",
          "runtime": "native",
          "entry": "\(type).bundle",
          "permissions": [],
          "widgets": [
            { "kind": "main", "name": \(json(name)), "sizes": ["S", "M"], "defaultSize": "S" }
          ],
          "actions": { "onTap": true, "onDrop": true }
        }

        """
        let package = """
        // swift-tools-version:5.10
        // Build the bundle with ./build.sh, not `swift build`: it must not contain its own copy of
        // HarborSDK (it links against the running Harbor with `-undefined dynamic_lookup`).
        // This Package.swift exists so Xcode can index and autocomplete the sources.
        import PackageDescription

        let package = Package(
            name: \(swift(type)),
            platforms: [.macOS(.v14)],
            dependencies: [.package(name: "Harbor", path: \(swift(harborRepository)))],   // your Harbor checkout
            targets: [
                .target(name: \(swift(type)), dependencies: [.product(name: "HarborSDK", package: "Harbor")]),
            ]
        )

        """
        let source = """
        import SwiftUI
        import HarborSDK

        /// Principal class named in the bundle's Info.plist (`NSPrincipalClass`, written by build.sh).
        @objc(\(type)Principal)
        final class \(type)Principal: HarborExtensionPrincipal {
            @MainActor override func makeExtension() -> HarborExtension? { \(type)Extension() }
        }

        /// Keep state in the extension (or an ObservableObject it owns), not in views.
        @MainActor
        final class \(type)Extension: HarborExtension {
            // Must match manifest.json (Harbor reads ids, permissions and actions from the file).
            let manifest = ExtensionManifest(
                id: \(swift(id)),
                name: \(swift(name)),
                version: SemanticVersion(0, 1, 0),
                runtime: .native,
                entry: "\(type).bundle",
                widgets: [WidgetContribution(kind: "main", name: \(swift(name)), sizes: [.small, .medium], defaultSize: .small)],
                actions: ExtensionActions(onTap: .handled, onDrop: .handled))

            let model = \(type)Model()

            func activate(context: ExtensionContext) async throws {
                model.count = context.storage.value(forKey: "count")?.intValue ?? 0
            }

            func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
                AnyView(\(type)View(model: model).widgetPhase(.ready))
            }

            /// A click on the tile (when your view doesn't handle it), Return or VoiceOver.
            func handleTap(kind: String, context: InteractionContext) {
                model.count += 1
                context.extensionContext.storage.set(.number(Double(model.count)), forKey: "count")
            }

            /// Files dropped on the tile ("onDrop": true in manifest.json turns the drop target on).
            func handleDrop(urls: [URL], kind: String, context: InteractionContext) -> Bool {
                model.lastDrop = urls.map(\\.lastPathComponent).joined(separator: ", ")
                return true
            }
        }

        @MainActor
        final class \(type)Model: ObservableObject {
            @Published var count = 0
            @Published var lastDrop: String?
        }

        struct \(type)View: View {
            @ObservedObject var model: \(type)Model
            @Environment(\\.harborWidget) private var widget

            var body: some View {
                VStack(alignment: .leading, spacing: 2 * widget.scale) {
                    Image(systemName: "hand.tap.fill")
                        .font(.system(size: 15 * widget.scale))
                        .foregroundStyle(widget.accentColor)
                    Spacer(minLength: 0)
                    Text("\\(model.count)")
                        .font(.widgetRounded(20, weight: .bold, scale: widget.scale))
                        .foregroundStyle(widget.primary)
                    Text(model.lastDrop ?? "tap to count")
                        .font(.widgetText(10, scale: widget.scale))
                        .foregroundStyle(widget.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }

        """
        let build = """
        #!/bin/sh
        # Builds \(type).bundle next to manifest.json, linked against the running Harbor
        # (`-undefined dynamic_lookup`), and signs it ad hoc. See Examples/hello-native/build.sh.
        # Usage: ./build.sh [path-to-harbor-repo] [debug|release]
        set -eu
        HERE="$(cd "$(dirname "$0")" && pwd)"
        HARBOR="${1:-\(repoDefault)}"
        CONFIG="${2:-debug}"
        NAME=\(type)

        (cd "$HARBOR" && swift build -c "$CONFIG" --product HarborSDK)
        BIN="$(cd "$HARBOR" && swift build -c "$CONFIG" --show-bin-path)"
        OUT="$HERE/$NAME.bundle/Contents"
        rm -rf "$HERE/$NAME.bundle"
        mkdir -p "$OUT/MacOS"
        xcrun swiftc -emit-library -parse-as-library -module-name "$NAME" \\
          -target "$(uname -m)-apple-macos14.0" -I "$BIN/Modules" -I "$BIN" \\
          -Xlinker -undefined -Xlinker dynamic_lookup \\
          "$HERE"/Sources/$NAME/*.swift -o "$OUT/MacOS/$NAME"
        cat > "$OUT/Info.plist" <<PLIST
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>CFBundleIdentifier</key><string>\(xml(id))</string>
          <key>CFBundleName</key><string>$NAME</string>
          <key>CFBundleExecutable</key><string>$NAME</string>
          <key>CFBundlePackageType</key><string>BNDL</string>
          <key>CFBundleShortVersionString</key><string>0.1.0</string>
          <key>NSPrincipalClass</key><string>\(type)Principal</string>
        </dict>
        </plist>
        PLIST
        codesign --force --sign - "$HERE/$NAME.bundle"
        echo "Built $HERE/$NAME.bundle. Next: harbor install \\"$HERE\\" (then restart Harbor: bundles can't be unloaded)"

        """
        return [File(path: "manifest.json", contents: manifest), File(path: "Package.swift", contents: package),
                File(path: "Sources/\(type)/\(type).swift", contents: source), File(path: "build.sh", contents: build, isExecutable: true)]
    }

    private static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Writes the files into `folder` (which must not exist yet, or be empty).
    public static func write(_ files: [File], to folder: URL, fileManager: FileManager = .default) throws {
        if fileManager.fileExists(atPath: folder.path) {
            let existing = (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []
            guard existing.isEmpty else { throw ExtensionFolderInstaller.Failure.invalid("\(folder.path) already exists and isn't empty") }
        }
        for file in files {
            let url = folder.appendingPathComponent(file.path)
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(file.contents.utf8).write(to: url)
            if file.isExecutable { try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        }
    }
}
