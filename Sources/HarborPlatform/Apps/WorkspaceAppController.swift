import AppKit
import ApplicationServices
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

    /// "New Window": presses the app's own New Window (or File ⌘N) menu item
    /// through Accessibility (`NewWindowMenu` picks it). Without Accessibility,
    /// or when the app has no such item, falls back to reopening the app with
    /// `createsNewApplicationInstance = false`, which makes an app with no open
    /// windows create one (the same "reopen" the system Dock sends).
    /// Not via AppleScript/System Events ⌘N: that needs Automation and races focus.
    public func openNewWindow(_ app: AppReference, processID: Int32?) async throws {
        if let pid = processID {
            activate(processID: pid)
            let pressed = await Task.detached(priority: .userInitiated) { Self.pressNewWindowMenuItem(pid: pid) }.value
            if pressed { return }
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = false
        _ = try await workspace.openApplication(at: try url(for: app), configuration: config)
    }

    /// Walks the app's menu bar one level deep (menu → items) and presses the
    /// best "new window" item. Returns false without Accessibility or a match.
    static func pressNewWindowMenuItem(pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.5)
        guard let bar: AXUIElement = app.attribute(kAXMenuBarAttribute) else { return false }
        var candidates: [(facts: MenuItemFacts, element: AXElement)] = []
        // Skip the Apple menu (first menu bar item).
        for top in AXElement(bar).children.dropFirst() {
            let menuTitle = top.title ?? ""
            for menu in top.children {
                for item in menu.children {
                    guard let title = item.title, !title.isEmpty else { continue }
                    let char: String? = item.attribute(kAXMenuItemCmdCharAttribute)
                    let modifiers = item.attribute(kAXMenuItemCmdModifiersAttribute, as: NSNumber.self)?.intValue ?? 0
                    let enabled = item.attribute(kAXEnabledAttribute, as: Bool.self) ?? true
                    candidates.append((MenuItemFacts(title: title, commandCharacter: char, commandModifiers: modifiers,
                                                     isEnabled: enabled, menuTitle: menuTitle), item))
                }
            }
        }
        guard let best = NewWindowMenu.bestItem(candidates.map(\.facts)),
              let element = candidates.first(where: { $0.facts == best })?.element else { return false }
        return element.perform(kAXPressAction)
    }

    public func openFile(_ path: String) { workspace.open(URL(fileURLWithPath: path)) }

    public func revealInFinder(_ path: String) { workspace.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
}
