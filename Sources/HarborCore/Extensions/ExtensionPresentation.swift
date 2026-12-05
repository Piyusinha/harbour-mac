import Foundation

/// What an extension adds to the dock, shown on gallery cards and in the
/// permission sheet ("Widget", "Stack", "Tool"). Declared with the optional
/// manifest field `kind`; otherwise inferred from the contributions.
public enum ExtensionKind: String, Codable, CaseIterable, Hashable, Sendable {
    /// A tile in the widget row.
    case widget
    /// A dock stack (a folder-like pile of items).
    case stack
    /// An icon-sized action.
    case tool

    public var displayName: String {
        switch self { case .widget: return "Widget"; case .stack: return "Stack"; case .tool: return "Tool" }
    }
}

public extension ExtensionManifest {
    /// The declared `kind`, else Widget when it contributes widgets, else Tool.
    var galleryKind: ExtensionKind {
        if let kind { return kind }
        return widgets.isEmpty && !dockItems.isEmpty ? .tool : .widget
    }
}

public extension ExtensionRuntime {
    /// Runtime implied by an entry file when the manifest omits `runtime`.
    static func inferred(fromEntry entry: String?) -> ExtensionRuntime {
        guard let entry, !entry.isEmpty else { return .native }
        let ext = (entry as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return .web
        case "sh", "bash", "zsh", "py", "rb", "js", "mjs", "pl", "php", "swift", "command": return .script
        default: return .native
        }
    }
}

public extension WidgetContribution {
    /// `requested` if the widget supports it, else the closest listed size
    /// (ties go to the smaller one). Falls back to `defaultSize` if none are listed.
    func nearestSupportedSize(to requested: WidgetSize) -> WidgetSize {
        if sizes.contains(requested) { return requested }
        let candidates = sizes.sorted()
        guard var best = candidates.first else { return defaultSize }
        for s in candidates where abs(s.cellSpan - requested.cellSpan) < abs(best.cellSpan - requested.cellSpan) {
            best = s
        }
        return best
    }
}

// MARK: - Installed list

/// Colour family of a status pill in the installed list.
public enum ExtensionPillTone: String, Hashable, Sendable {
    case installed, update, attention, error, disabled
}

/// The one action button an installed-list row offers.
public enum ExtensionRowAction: String, Hashable, Sendable {
    case update, retry, enable, review, open
    /// Turn back on an extension Harbor stopped after repeated failures.
    case reenable

    public var title: String {
        switch self {
        case .reenable: return "Re-enable"
        case .update: return "Update"
        case .retry: return "Retry"
        case .enable: return "Enable"
        case .review: return "Review…"
        case .open: return "Open"
        }
    }
}

public extension ExtensionStatus {
    /// Sentence-case pill text used by the installed list.
    var pillTitle: String {
        switch self {
        case .enabled: return "Installed"
        case .disabled: return "Disabled"
        case .needsPermission: return "Needs permission"
        case .updateAvailable: return "Update"
        case .incompatible: return "Incompatible"
        case .error: return "Error"
        }
    }

    var pillTone: ExtensionPillTone {
        switch self {
        case .enabled: return .installed
        case .disabled: return .disabled
        case .needsPermission: return .attention
        case .updateAvailable: return .update
        case .incompatible, .error: return .error
        }
    }

    /// The row's action. Built-ins that are simply on get none (they can't be "opened" anywhere else).
    func rowAction(isBuiltin: Bool, isEnabled: Bool) -> ExtensionRowAction? {
        switch self {
        case .enabled: return isBuiltin ? nil : .open
        case .disabled: return .enable
        case .needsPermission: return isEnabled ? .review : .enable
        case .updateAvailable: return .update
        case .incompatible: return nil
        case .error: return .retry
        }
    }

    /// Like `rowAction(isBuiltin:isEnabled:)`, but an extension Harbor stopped after
    /// repeated failures offers Re-enable, and one paused by Safe Mode offers nothing.
    func rowAction(isBuiltin: Bool, isEnabled: Bool, stoppedResponding: Bool, pausedBySafeMode: Bool = false) -> ExtensionRowAction? {
        if pausedBySafeMode { return nil }
        if stoppedResponding, ExtensionFailurePolicy.standard.isStoppedStatus(self) { return .reenable }
        return rowAction(isBuiltin: isBuiltin, isEnabled: isEnabled)
    }
}

/// The secondary line under an extension's name in the installed list.
public enum ExtensionRowNote {
    public static func text(manifest m: ExtensionManifest, status: ExtensionStatus, isBuiltin: Bool, lastError: String? = nil) -> String {
        if ExtensionFailurePolicy.standard.isStoppedStatus(status) { return ExtensionFailurePolicy.standard.stoppedNote }
        if let lastError, !lastError.isEmpty { return lastError }
        switch status {
        case .error(let message), .incompatible(let message):
            return message
        case .needsPermission(let perms):
            return "Needs permission to " + perms.map { $0.title.lowercasedFirst }.joined(separator: ", ")
        case .updateAvailable(let latest):
            let base = "Version \(m.version) → \(latest)"
            return m.summary.map { base + " · " + $0 } ?? base
        case .disabled:
            return "Turned off by you. Its tiles show as off until you enable it."
        case .enabled:
            if isBuiltin { return "Built in" + (m.summary.map { " · " + $0 } ?? "") }
            return [m.author, "version \(m.version)"].compactMap { $0 }.joined(separator: " · ")
        }
    }
}

public extension ExtensionRowNote {
    /// The note for a folder extension paused for this session by Safe Mode.
    static let pausedBySafeMode = "Paused for Safe Mode. It runs again after a normal restart."
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

// MARK: - Permission colours

public extension ExtensionPermission {
    /// Icon tile colour on the permission sheet (one per capability, as on the design canvas).
    var tint: RGBAColor {
        switch self {
        case .clipboard, .calendar, .reminders, .location: return RGBAColor(hex: "#0A84FF") ?? .systemBlue
        case .accessibility, .automation: return RGBAColor(hex: "#5E5CE6") ?? .systemBlue
        case .network, .localSocket, .systemStats: return RGBAColor(hex: "#30D158") ?? .systemBlue
        case .fileRead, .runScript: return RGBAColor(hex: "#FF9F0A") ?? .systemBlue
        case .screenRecording, .mediaControl, .microphone: return RGBAColor(hex: "#FF375F") ?? .systemBlue
        case .notifications: return RGBAColor(hex: "#FF3B30") ?? .systemBlue
        }
    }

    /// Grey used for the "Nothing extra" row when an extension asks for nothing.
    static var nothingExtraTint: RGBAColor { RGBAColor(hex: "#8E8E93") ?? .systemBlue }
}
