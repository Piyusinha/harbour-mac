import Foundation

/// Which host services an extension may receive, derived from its granted
/// permissions. Pure policy, unit tested; HarborExtensionHost applies it.
public struct ServiceGrants: Hashable, Sendable {
    public var nowPlaying: Bool
    public var systemStats: Bool
    public var weather: Bool
    public var calendar: Bool
    public var runningApps: Bool
    public var appControl: Bool

    public init(nowPlaying: Bool = false, systemStats: Bool = false, weather: Bool = false, calendar: Bool = false, runningApps: Bool = false, appControl: Bool = false) {
        self.nowPlaying = nowPlaying; self.systemStats = systemStats; self.weather = weather
        self.calendar = calendar; self.runningApps = runningApps; self.appControl = appControl
    }

    public static let all = ServiceGrants(nowPlaying: true, systemStats: true, weather: true, calendar: true, runningApps: true, appControl: true)
    public static let none = ServiceGrants()
}

public enum ExtensionPolicy {
    /// Maps permissions to services:
    /// - `mediaControl` → now playing
    /// - `systemStats` → system stats and the running-apps list
    /// - `location` → weather (it reveals your approximate location)
    /// - `calendar` → calendar events
    /// - `accessibility` → app control (activate/hide/quit apps)
    public static func grants(manifest: ExtensionManifest, granted: Set<String>, trustedBuiltin: Bool) -> ServiceGrants {
        if trustedBuiltin { return .all }
        func has(_ p: ExtensionPermission) -> Bool { manifest.permissions.contains(p) && granted.contains(p.key) }
        return ServiceGrants(nowPlaying: has(.mediaControl), systemStats: has(.systemStats), weather: has(.location),
                             calendar: has(.calendar), runningApps: has(.systemStats), appControl: has(.accessibility))
    }

    /// Built-in extensions are trusted (their declared permissions are implicitly
    /// granted) unless they are opt-in, in which case the user sees the
    /// permission sheet like for any third-party extension.
    public static func effectiveState(manifest: ExtensionManifest, state: ExtensionUserState, isBuiltin: Bool, enabledByDefault: Bool) -> ExtensionUserState {
        var s = state
        let pristine = state == ExtensionUserState()
        if pristine && !enabledByDefault { s.isEnabled = false }
        if isBuiltin && enabledByDefault {
            s.grantedPermissions.formUnion(manifest.permissions.map(\.key))
        }
        return s
    }

    /// Grants permissions (removing them from the denied set).
    public static func granting(_ permissions: [ExtensionPermission], to state: ExtensionUserState) -> ExtensionUserState {
        var s = state
        for p in permissions { s.grantedPermissions.insert(p.key); s.deniedPermissions.remove(p.key) }
        return s
    }

    public static func denying(_ permissions: [ExtensionPermission], to state: ExtensionUserState) -> ExtensionUserState {
        var s = state
        for p in permissions { s.deniedPermissions.insert(p.key); s.grantedPermissions.remove(p.key) }
        return s
    }

    /// Hosts a web/script extension may contact; nil = any host (broad network
    /// permission), [] = no network.
    public static func allowedHosts(manifest: ExtensionManifest, granted: Set<String>) -> [String]? {
        var hosts: [String] = []
        for p in manifest.permissions where granted.contains(p.key) {
            if case .network(let h) = p {
                if h.isEmpty { return nil }
                hosts.append(contentsOf: h)
            }
        }
        return hosts
    }

    /// Whether `host` is allowed by a host list (supports `*.example.com`).
    public static func isHostAllowed(_ host: String, allowed: [String]?) -> Bool {
        guard let allowed else { return true }
        let h = host.lowercased()
        return allowed.contains { pattern in
            let p = pattern.lowercased()
            if p.hasPrefix("*.") { let suffix = String(p.dropFirst(1)); return h.hasSuffix(suffix) || h == String(p.dropFirst(2)) }
            return h == p
        }
    }

    /// Manifest defaults, overridden by the user's extension settings, overridden
    /// by per-widget configuration.
    public static func resolvedConfiguration(manifest: ExtensionManifest, settings: [String: JSONValue], instance: [String: JSONValue]) -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for f in manifest.settings { if let d = f.defaultValue { out[f.key] = d } }
        settings.forEach { out[$0.key] = $0.value }
        instance.forEach { out[$0.key] = $0.value }
        return out
    }

    /// Environment passed to script extensions.
    public static func scriptEnvironment(manifest: ExtensionManifest, size: WidgetSize, tone: WidgetTone, kind: String,
                                         configuration: [String: JSONValue], supportDirectory: String, hostVersion: SemanticVersion,
                                         base: [String: String]) -> [String: String] {
        var env = base.filter { ["PATH", "HOME", "USER", "LANG", "LC_ALL", "TMPDIR", "SHELL"].contains($0.key) }
        if env["PATH"] == nil { env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin" }
        // Homebrew tools are common in scripts.
        if let path = env["PATH"], !path.contains("/opt/homebrew/bin") { env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + path }
        env["HARBOR_EXTENSION_ID"] = manifest.id
        env["HARBOR_WIDGET_KIND"] = kind
        env["HARBOR_SIZE"] = size.rawValue
        env["HARBOR_TONE"] = tone.rawValue
        env["HARBOR_SUPPORT_DIR"] = supportDirectory
        env["HARBOR_VERSION"] = hostVersion.description
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        env["HARBOR_CONFIG_JSON"] = (try? enc.encode(configuration)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return env
    }
}

/// Messages a web extension sends through `window.harbor` (postMessage bridge).
public enum WebBridgeMessage: Equatable, Sendable {
    case setBadge(String?, bundleID: String?)
    case setProgress(Double?, bundleID: String)
    /// `harbor.setStatus(status, bundleID)`: a pill above an app's dock icon;
    /// `status` is a string or `{text, tone, symbol}`; null/empty clears it.
    case setStatus(AppStatus?, bundleID: String)
    case openURL(String)
    case log(String)
    case phase(WidgetPhaseMessage)
    case store(key: String, value: JSONValue?)
    /// `console.log/info/warn/error/debug`, uncaught errors and unhandled rejections
    /// (forwarded by the bridge script for the developer log panel).
    case console(level: LogLevel, message: String)

    public enum WidgetPhaseMessage: Equatable, Sendable { case ready, loading, empty(String), error(String) }

    public static func parse(_ body: Any) -> WebBridgeMessage? {
        guard case .object(let o) = JSONValue(any: body), let type = o["type"]?.stringValue else { return nil }
        switch type {
        case "setBadge": return .setBadge(o["value"]?.stringValue, bundleID: o["bundleID"]?.stringValue)
        case "setProgress":
            guard let b = o["bundleID"]?.stringValue else { return nil }
            return .setProgress(o["value"]?.doubleValue.map { $0.clamped(to: 0...1) }, bundleID: b)
        case "setStatus":
            guard let b = o["bundleID"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !b.isEmpty else { return nil }
            return .setStatus(AppStatus.parse(o["value"]), bundleID: b)
        case "openURL":
            guard let u = o["url"]?.stringValue else { return nil }
            return .openURL(u)
        case "log": return .log(o["message"]?.stringValue ?? "")
        case "console":
            return .console(level: ExtensionLogBuffer.level(forConsoleMethod: o["level"]?.stringValue ?? "log"),
                            message: o["message"]?.stringValue ?? "")
        case "phase":
            switch o["value"]?.stringValue {
            case "ready"?: return .phase(.ready)
            case "loading"?: return .phase(.loading)
            case "empty"?: return .phase(.empty(o["message"]?.stringValue ?? "Nothing to show"))
            case "error"?: return .phase(.error(o["message"]?.stringValue ?? "Something went wrong"))
            default: return nil
            }
        case "store":
            guard let k = o["key"]?.stringValue else { return nil }
            let v = o["value"]
            return .store(key: k, value: (v == nil || v == .null) ? nil : v)
        default: return nil
        }
    }
}
