import Foundation
import ServiceManagement
import HarborCore

/// Launch at Login via `SMAppService.mainApp` (macOS 13+). Requires Harbor to
/// run from an app bundle (not `swift run`).
public final class LaunchAtLoginService: LaunchAtLoginControlling {
    public init() {}

    public var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    public func setEnabled(_ enabled: Bool) throws {
        if enabled {
            guard SMAppService.mainApp.status != .enabled else { return }
            try SMAppService.mainApp.register()
        } else {
            guard SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval else { return }
            try SMAppService.mainApp.unregister()
        }
    }

    /// True when the user must approve Harbor in System Settings › General › Login Items.
    public var requiresApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    public func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }
}
