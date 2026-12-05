import Foundation

public struct ManifestIssue: Hashable, Sendable, CustomStringConvertible {
    public enum Severity: String, Sendable { case warning, error }
    public var severity: Severity
    public var field: String
    public var message: String
    public init(_ severity: Severity, _ field: String, _ message: String) {
        self.severity = severity; self.field = field; self.message = message
    }
    public var description: String { "\(severity.rawValue): \(field): \(message)" }
}

/// Checks a manifest for mistakes before Harbor loads the extension.
public struct ManifestValidator: Sendable {
    public var hostVersion: SemanticVersion
    /// Files present in the extension folder (relative paths), for entry checks.
    public var availableFiles: Set<String>?

    public init(hostVersion: SemanticVersion, availableFiles: Set<String>? = nil) {
        self.hostVersion = hostVersion; self.availableFiles = availableFiles
    }

    private static let idPattern = try! NSRegularExpression(pattern: "^[a-zA-Z][a-zA-Z0-9-]*(\\.[a-zA-Z0-9][a-zA-Z0-9-]*)+$")
    private static let kindPattern = try! NSRegularExpression(pattern: "^[a-zA-Z0-9][a-zA-Z0-9._-]*$")

    private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    public func validate(_ m: ExtensionManifest) -> [ManifestIssue] {
        var issues: [ManifestIssue] = []
        if !Self.matches(Self.idPattern, m.id) {
            issues.append(.init(.error, "id", "must be reverse-DNS, e.g. com.example.my-widget"))
        } else if m.id.count > 128 {
            issues.append(.init(.error, "id", "must be at most 128 characters"))
        }
        if m.id.hasPrefix("harbor.") && m.runtime != .builtin {
            issues.append(.init(.error, "id", "the harbor.* namespace is reserved for built-in extensions"))
        }
        if m.name.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(.init(.error, "name", "must not be empty"))
        } else if m.name.count > 40 {
            issues.append(.init(.warning, "name", "is longer than 40 characters and will be truncated"))
        }
        if let min = m.minimumHarborVersion, min > hostVersion {
            issues.append(.init(.error, "minHarborVersion", "requires Harbor \(min), this is \(hostVersion)"))
        }
        if m.widgets.isEmpty && m.dockItems.isEmpty {
            issues.append(.init(.error, "widgets", "an extension must contribute at least one widget or dock item"))
        }
        switch m.runtime {
        case .builtin: break
        case .script, .web, .native:
            if let entry = m.entry, !entry.isEmpty {
                if entry.split(separator: "/").contains("..") || entry.hasPrefix("/") || entry.hasPrefix("~")
                    || entry.contains("\\") || entry.contains("\0") || entry.count > 255 {
                    issues.append(.init(.error, "entry", "must be a relative path inside the extension folder"))
                } else if let files = availableFiles, !files.contains(entry) {
                    issues.append(.init(.error, "entry", "file '\(entry)' not found in the extension folder"))
                }
            } else {
                issues.append(.init(.error, "entry", "is required for \(m.runtime.rawValue) extensions"))
            }
        }
        if m.runtime == .script && !m.permissions.contains(.runScript) {
            issues.append(.init(.error, "permissions", "script extensions must declare \"runScript\""))
        }
        var seenKinds = Set<String>()
        for (i, w) in m.widgets.enumerated() {
            let f = "widgets[\(i)]"
            if !Self.matches(Self.kindPattern, w.kind) { issues.append(.init(.error, f + ".kind", "invalid kind '\(w.kind)'")) }
            if !seenKinds.insert(w.kind).inserted { issues.append(.init(.error, f + ".kind", "duplicate kind '\(w.kind)'")) }
            if w.sizes.isEmpty { issues.append(.init(.error, f + ".sizes", "must list at least one size")) }
            if !w.sizes.contains(w.defaultSize) { issues.append(.init(.error, f + ".defaultSize", "must be one of the listed sizes")) }
            if let r = w.refreshInterval, r < 1 { issues.append(.init(.warning, f + ".refreshInterval", "below 1s; clamped to 1s")) }
        }
        for (i, d) in m.dockItems.enumerated() where !seenKinds.insert(d.kind).inserted {
            issues.append(.init(.error, "dockItems[\(i)].kind", "duplicate kind '\(d.kind)'"))
        }
        // Web extensions can't draw icon-sized dock items: they'd show as an
        // "extension unavailable" tile.
        if m.runtime == .web && !m.dockItems.isEmpty {
            issues.append(.init(.warning, "dockItems", "web extensions can't provide dock items; use a widget, or the script or native runtime"))
        }
        for p in m.permissions {
            if case .network(let hosts) = p {
                if hosts.isEmpty {
                    issues.append(.init(.warning, "permissions", "network access without a host list is broad; list the hosts you need"))
                }
                for h in hosts where !HostPattern.isValid(h) {
                    issues.append(.init(.error, "permissions", "invalid network host '\(h)' (use api.example.com or *.example.com, no scheme, port or path)"))
                }
            }
        }
        if m.runtime == .native {
            issues.append(.init(.warning, "runtime", "native extensions run inside Harbor with your user's full rights; permissions can't restrict them"))
        }
        for f in m.settings where f.type == .secret && f.defaultValue != nil {
            issues.append(.init(.warning, "settings.\(f.key)", "secret settings shouldn't ship a default value"))
        }
        issues += validateActions(m)
        return issues
    }

    /// `actions.onTap` / `actions.onDrop`: commands for script extensions (program inside
    /// the folder), `true` for web and native ones.
    func validateActions(_ m: ExtensionManifest) -> [ManifestIssue] {
        guard let actions = m.actions, m.runtime != .builtin else { return [] }
        var issues: [ManifestIssue] = []
        for (name, hook) in [("onTap", actions.onTap), ("onDrop", actions.onDrop)] {
            guard let hook else { continue }
            let field = "actions." + name
            switch (m.runtime, hook) {
            case (.script, .command(let line)):
                do {
                    let parsed = try ExtensionCommandLine.parseHook(line)
                    if let files = availableFiles, !files.contains(parsed.program) {
                        issues.append(.init(.error, field, "file '\(parsed.program)' not found in the extension folder"))
                    }
                } catch let e as ExtensionCommandLine.ParseError {
                    issues.append(.init(.error, field, e.description))
                } catch {
                    issues.append(.init(.error, field, "\(error)"))
                }
            case (.script, .handled):
                let example = (m.entry ?? "script.sh") + (name == "onTap" ? " --tap" : " --drop")
                issues.append(.init(.error, field, "script extensions give a command, e.g. \"\(name)\": \"\(example)\""))
            case (_, .command):
                issues.append(.init(.error, field, "commands run only for script extensions; use true and handle the event in code"))
            case (_, .handled):
                break
            }
        }
        return issues
    }

    public func isLoadable(_ m: ExtensionManifest) -> Bool { !validate(m).contains { $0.severity == .error } }
}
