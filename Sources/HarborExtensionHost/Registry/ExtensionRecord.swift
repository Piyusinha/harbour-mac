import Foundation
import HarborCore

/// Where an extension came from.
public enum ExtensionSource: Hashable, Sendable {
    /// Compiled into Harbor.
    case builtin
    /// A folder in `~/Library/Application Support/Harbor/Extensions`.
    case folder(URL)

    public var folderURL: URL? { if case .folder(let u) = self { return u }; return nil }
    public var isBuiltin: Bool { self == .builtin }
}

/// Everything Settings → Extensions shows about one extension.
public struct ExtensionRecord: Identifiable, Hashable {
    public var manifest: ExtensionManifest
    public var status: ExtensionStatus
    public var source: ExtensionSource
    /// Last activation/loading error, if any.
    public var lastError: String?
    /// Validation warnings (errors are reflected in `status`).
    public var issues: [ManifestIssue]
    /// True while the extension is activated and serving views.
    public var isActive: Bool
    /// Permissions declared but not yet granted.
    public var missingPermissions: [ExtensionPermission]
    /// The user's (effective) state.
    public var userState: ExtensionUserState
    /// Built-ins that ship enabled get their declared permissions implicitly.
    public var isTrustedBuiltin: Bool = false
    /// Compiled into Harbor but opt-in (Agents, Dictation): offered in Discover
    /// until you add it, and listed under Installed once you have.
    public var isOptionalBuiltin: Bool { source.isBuiltin && !isTrustedBuiltin }
    /// Folder extension paused for this Safe Mode session (its own state is untouched).
    public var isPausedBySafeMode: Bool = false
    /// Harbor turned it off after repeated failures ("Stopped responding 3×").
    public var stoppedResponding: Bool { userState.stoppedResponding && !userState.isEnabled }

    public var id: String { manifest.id }
    public var isEnabled: Bool { userState.isEnabled }

    public init(manifest: ExtensionManifest, status: ExtensionStatus, source: ExtensionSource, lastError: String? = nil, issues: [ManifestIssue] = [],
                isActive: Bool = false, missingPermissions: [ExtensionPermission] = [], userState: ExtensionUserState = .init()) {
        self.manifest = manifest; self.status = status; self.source = source; self.lastError = lastError; self.issues = issues
        self.isActive = isActive; self.missingPermissions = missingPermissions; self.userState = userState
    }
}

/// One widget the gallery can offer.
public struct WidgetCatalogEntry: Identifiable, Hashable {
    public var extensionID: String
    public var extensionName: String
    public var contribution: WidgetContribution
    public var isBuiltin: Bool

    public init(extensionID: String, extensionName: String, contribution: WidgetContribution, isBuiltin: Bool) {
        self.extensionID = extensionID; self.extensionName = extensionName; self.contribution = contribution; self.isBuiltin = isBuiltin
    }

    public var id: String { extensionID + "/" + contribution.kind }

    /// A ready-to-insert dock item for this widget. A size the widget doesn't
    /// list falls back to the nearest one it does.
    public func makeItem(size: WidgetSize? = nil) -> DockItem {
        let resolved = size.map { contribution.nearestSupportedSize(to: $0) } ?? contribution.defaultSize
        return DockItem(content: .widget(WidgetInstance(extensionID: extensionID, kind: contribution.kind, size: resolved)))
    }
}

/// Receives the live decorations extensions publish (implemented by the dock store adapter).
@MainActor
public protocol ExtensionHostDelegate: AnyObject {
    func extensionSetBadge(_ badge: String?, bundleID: String)
    func extensionSetProgress(_ progress: Double?, bundleID: String)
    func extensionSetStatus(_ status: AppStatus?, bundleID: String)
    /// A widget an extension shows for a while at the front of the widget group; nil removes it.
    func extensionSetTransientWidget(_ item: DockItem?, extensionID: String)
}

extension ExtensionHostDelegate {
    /// Default for delegates written before status pills existed: ignore.
    public func extensionSetStatus(_ status: AppStatus?, bundleID: String) {}
    public func extensionSetTransientWidget(_ item: DockItem?, extensionID: String) {}
}

public enum ExtensionRegistryError: LocalizedError, Equatable {
    case notFound(String)
    case invalidExtension(String)
    case cannotUninstallBuiltin
    case idConflict(String)
    case loadFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let id): return "No extension with id \(id)."
        case .invalidExtension(let why): return "This folder isn't a valid Harbor extension: \(why)"
        case .cannotUninstallBuiltin: return "Built-in extensions can be turned off but not removed."
        case .idConflict(let id): return "Another extension already uses the id \(id)."
        case .loadFailed(let why): return why
        }
    }
}
