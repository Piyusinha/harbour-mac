import Foundation

/// User state for one extension.
public struct ExtensionUserState: Codable, Hashable, Sendable {
    public var isEnabled: Bool
    public var grantedPermissions: Set<String>
    public var deniedPermissions: Set<String>
    public var settings: [String: JSONValue]
    /// When recent failures (activation errors, script timeouts/crashes, web
    /// page crashes) happened, oldest first; trimmed to `ExtensionFailurePolicy.window`.
    public var recentFailures: [Date]
    /// Harbor turned the extension off because it failed too often
    /// (`isEnabled` is false while this is set). Cleared by Re-enable.
    public var stoppedResponding: Bool
    public init(isEnabled: Bool = true, grantedPermissions: Set<String> = [], deniedPermissions: Set<String> = [], settings: [String: JSONValue] = [:],
                recentFailures: [Date] = [], stoppedResponding: Bool = false) {
        self.isEnabled = isEnabled; self.grantedPermissions = grantedPermissions
        self.deniedPermissions = deniedPermissions; self.settings = settings
        self.recentFailures = recentFailures; self.stoppedResponding = stoppedResponding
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
    /// Which apps the dock shows; shared by every Space and preset.
    public var appRules: DockAppRules

    public init(schemaVersion: Int = HarborSettings.currentSchemaVersion, appearance: DockAppearance = .default,
                behaviour: DockBehaviour = .default, spaces: [DockSpace], activeSpaceID: UUID? = nil,
                displayAssignments: [String: UUID] = [:], extensions: [String: ExtensionUserState] = [:],
                hasCompletedOnboarding: Bool = false, developerMode: Bool = false, appRules: DockAppRules = .default) {
        precondition(!spaces.isEmpty, "HarborSettings requires at least one space")
        self.schemaVersion = schemaVersion; self.appearance = appearance; self.behaviour = behaviour
        self.spaces = spaces; self.activeSpaceID = activeSpaceID ?? spaces[0].id
        self.displayAssignments = displayAssignments; self.extensions = extensions
        self.hasCompletedOnboarding = hasCompletedOnboarding; self.developerMode = developerMode
        self.appRules = appRules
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

// Missing keys fall back to the memberwise defaults; unknown keys are ignored.
extension ExtensionUserState {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        grantedPermissions = try c.decodeIfPresent(Set<String>.self, forKey: .grantedPermissions) ?? []
        deniedPermissions = try c.decodeIfPresent(Set<String>.self, forKey: .deniedPermissions) ?? []
        settings = try c.decodeIfPresent([String: JSONValue].self, forKey: .settings) ?? [:]
        recentFailures = (try? c.decodeIfPresent([Date].self, forKey: .recentFailures)) ?? []
        stoppedResponding = try c.decodeIfPresent(Bool.self, forKey: .stoppedResponding) ?? false
    }
}

extension HarborSettings {
    /// A file with no (or no non-empty) `spaces` gets the default "Everyday" Space,
    /// and a missing or unknown `activeSpaceID` points at the first Space.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? HarborSettings.currentSchemaVersion
        appearance = try c.decodeIfPresent(DockAppearance.self, forKey: .appearance) ?? .default
        behaviour = try c.decodeIfPresent(DockBehaviour.self, forKey: .behaviour) ?? .default
        let decodedSpaces = try c.decodeIfPresent([DockSpace].self, forKey: .spaces) ?? []
        spaces = decodedSpaces.isEmpty ? [PresetCatalog.everyday.makeSpace()] : decodedSpaces
        let active = try c.decodeIfPresent(UUID.self, forKey: .activeSpaceID)
        activeSpaceID = active.flatMap { id in decodedSpaces.contains { $0.id == id } ? id : nil } ?? spaces[0].id
        displayAssignments = try c.decodeIfPresent([String: UUID].self, forKey: .displayAssignments) ?? [:]
        extensions = try c.decodeIfPresent([String: ExtensionUserState].self, forKey: .extensions) ?? [:]
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        developerMode = try c.decodeIfPresent(Bool.self, forKey: .developerMode) ?? false
        // Older files kept these per Space: adopt the active Space's.
        let decodedActive = activeSpaceID, allSpaces = spaces
        let activeLayout = allSpaces.first { $0.id == decodedActive }?.layout ?? allSpaces[0].layout
        appRules = try c.decodeIfPresent(DockAppRules.self, forKey: .appRules) ?? DockAppRules(migratingFrom: activeLayout)
    }
}
