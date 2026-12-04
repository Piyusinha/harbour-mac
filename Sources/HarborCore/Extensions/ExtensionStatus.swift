import Foundation

/// Where an installed extension stands, shown in Settings → Extensions.
public enum ExtensionStatus: Hashable, Sendable {
    case enabled
    case disabled
    case needsPermission([ExtensionPermission])
    case updateAvailable(SemanticVersion)
    case incompatible(String)
    case error(String)

    public var isRunnable: Bool {
        switch self { case .enabled, .updateAvailable: return true; default: return false }
    }

    public var label: String {
        switch self {
        case .enabled: return "On"
        case .disabled: return "Off"
        case .needsPermission: return "Needs permission"
        case .updateAvailable(let v): return "Update \(v)"
        case .incompatible: return "Incompatible"
        case .error: return "Error"
        }
    }
}

/// The SDK lifecycle every widget moves through.
public enum WidgetPhase: Hashable, Sendable {
    /// Shown instantly with redacted content while the extension starts.
    case placeholder
    case loading
    case ready
    /// Ready but nothing to show (e.g. nothing playing).
    case empty(String)
    case error(String)

    public var isTerminal: Bool { if case .ready = self { return true }; if case .empty = self { return true }; return false }
}

/// Pure policy that decides an extension's status from its manifest, the user's
/// state and the host.
public struct ExtensionStatusResolver: Sendable {
    public var validator: ManifestValidator
    public init(validator: ManifestValidator) { self.validator = validator }

    public func missingPermissions(_ m: ExtensionManifest, state: ExtensionUserState) -> [ExtensionPermission] {
        m.permissions.filter { !state.grantedPermissions.contains($0.key) }
    }

    public func status(for m: ExtensionManifest, state: ExtensionUserState, latestVersion: SemanticVersion? = nil, loadError: String? = nil) -> ExtensionStatus {
        let issues = validator.validate(m).filter { $0.severity == .error }
        if let incompatible = issues.first(where: { $0.field == "minHarborVersion" }) { return .incompatible(incompatible.message) }
        if let first = issues.first { return .error(first.description) }
        // Turned off by Harbor after repeated failures: an error with a Re-enable action.
        if state.stoppedResponding && !state.isEnabled { return .error(ExtensionFailurePolicy.standard.stoppedStatus) }
        if let loadError { return .error(loadError) }
        guard state.isEnabled else { return .disabled }
        let missing = missingPermissions(m, state: state)
        if !missing.isEmpty { return .needsPermission(missing) }
        if let latest = latestVersion, latest > m.version { return .updateAvailable(latest) }
        return .enabled
    }
}
