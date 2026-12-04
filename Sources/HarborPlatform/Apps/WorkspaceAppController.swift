import AppKit
import HarborCore

public enum AppControlError: Error, LocalizedError {
    case notInstalled(String)
    public var errorDescription: String? {
        switch self { case .notInstalled(let name): return "\(name) isn't installed." }
    }
}

/// Launching, activating, hiding and quitting apps through NSWorkspace.
public final class WorkspaceAppController: AppControlling {
    private let workspace: NSWorkspace

    public init(workspace: NSWorkspace = .shared) { self.workspace = workspace }

    public func path(for app: AppReference) -> String? {
        if let p = app.path, FileManager.default.fileExists(atPath: p) { return p }
        if let id = app.bundleIdentifier, let url = workspace.urlForApplication(withBundleIdentifier: id) { return url.path }
        return nil
    }

    private func url(for app: AppReference) throws -> URL {
        guard let p = path(for: app) else { throw AppControlError.notInstalled(app.displayName) }
        return URL(fileURLWithPath: p)
    }

    /// Opens the app. For a running app this sends a "reopen" so an app without
    /// windows creates one, exactly like clicking its icon in the system Dock.
    public func open(_ app: AppReference) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await workspace.openApplication(at: try url(for: app), configuration: config)
    }

    public func activate(processID: Int32) {
        guard let app = NSRunningApplication(processIdentifier: processID) else { return }
        if app.isHidden { app.unhide() }
        _ = app.activate()
    }

    public func hide(processID: Int32) { NSRunningApplication(processIdentifier: processID)?.hide() }
    public func unhide(processID: Int32) { NSRunningApplication(processIdentifier: processID)?.unhide() }

    public func quit(processID: Int32, force: Bool) {
        guard let app = NSRunningApplication(processIdentifier: processID) else { return }
        if force { app.forceTerminate() } else { app.terminate() }
    }

    public func open(files: [String], with app: AppReference) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await workspace.open(files.map { URL(fileURLWithPath: $0) }, withApplicationAt: try url(for: app), configuration: config)
    }

    public func openFile(_ path: String) { workspace.open(URL(fileURLWithPath: path)) }

    public func revealInFinder(_ path: String) { workspace.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
}
