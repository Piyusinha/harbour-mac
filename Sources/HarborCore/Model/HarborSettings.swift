import Foundation

/// User state for one extension.
public struct ExtensionUserState: Codable, Hashable, Sendable {
    public var isEnabled: Bool
    public var grantedPermissions: Set<String>
    public var deniedPermissions: Set<String>
    public var settings: [String: JSONValue]
    public init(isEnabled: Bool = true, grantedPermissions: Set<String> = [], deniedPermissions: Set<String> = [], settings: [String: JSONValue] = [:]) {
        self.isEnabled = isEnabled; self.grantedPermissions = grantedPermissions
        self.deniedPermissions = deniedPermissions; self.settings = settings
    }
}

/// The complete persisted state of Harbor. Versioned for migrations.
public struct HarborSettings: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var appearance: DockAppearance
    public var behaviour: DockBehaviour
    public var spaces: [DockSpace]
    public var activeSpaceID: UUID
    /// Display UUID string → space id, used in `.perDisplay` mode.
    public var displayAssignments: [String: UUID]
    public var extensions: [String: ExtensionUserState]
    public var hasCompletedOnboarding: Bool
    public var developerMode: Bool

    public init(schemaVersion: Int = HarborSettings.currentSchemaVersion, appearance: DockAppearance = .default,
                behaviour: DockBehaviour = .default, spaces: [DockSpace], activeSpaceID: UUID? = nil,
                displayAssignments: [String: UUID] = [:], extensions: [String: ExtensionUserState] = [:],
                hasCompletedOnboarding: Bool = false, developerMode: Bool = false) {
        precondition(!spaces.isEmpty, "HarborSettings requires at least one space")
        self.schemaVersion = schemaVersion; self.appearance = appearance; self.behaviour = behaviour
        self.spaces = spaces; self.activeSpaceID = activeSpaceID ?? spaces[0].id
        self.displayAssignments = displayAssignments; self.extensions = extensions
        self.hasCompletedOnboarding = hasCompletedOnboarding; self.developerMode = developerMode
    }

    public var activeSpace: DockSpace {
        get { spaces.first { $0.id == activeSpaceID } ?? spaces[0] }
        set {
            if let i = spaces.firstIndex(where: { $0.id == newValue.id }) { spaces[i] = newValue }
            else { spaces.append(newValue) }
            activeSpaceID = newValue.id
        }
    }

    /// The space shown on a display, honouring the multi-display mode.
    public func space(forDisplay displayID: String?) -> DockSpace {
        guard behaviour.multiDisplay == .perDisplay, let displayID,
              let sid = displayAssignments[displayID], let s = spaces.first(where: { $0.id == sid }) else { return activeSpace }
        return s
    }

    /// Effective appearance for a space (space override wins).
    public func appearance(for space: DockSpace) -> DockAppearance { space.appearanceOverride ?? appearance }

    public mutating func updateSpace(_ id: UUID, _ body: (inout DockSpace) -> Void) {
        guard let i = spaces.firstIndex(where: { $0.id == id }) else { return }
        body(&spaces[i])
    }

    public func extensionState(_ id: String) -> ExtensionUserState { extensions[id] ?? ExtensionUserState() }

    /// Fresh install defaults: the "Everyday" preset.
    public static func makeDefault() -> HarborSettings {
        let space = PresetCatalog.everyday.makeSpace()
        return HarborSettings(spaces: [space])
    }
}
