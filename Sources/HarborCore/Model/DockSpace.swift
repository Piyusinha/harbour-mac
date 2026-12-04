import Foundation

/// A saved dock layout ("Dock Space"), e.g. Work, Music, Focus.
/// A space may optionally override the global appearance.
public struct DockSpace: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var symbolName: String
    public var layout: DockLayout
    public var appearanceOverride: DockAppearance?
    /// Preset this space was created from (for "reset to preset").
    public var presetID: String?

    public init(id: UUID = UUID(), name: String, symbolName: String = "square.grid.2x2", layout: DockLayout, appearanceOverride: DockAppearance? = nil, presetID: String? = nil) {
        self.id = id; self.name = name; self.symbolName = symbolName; self.layout = layout
        self.appearanceOverride = appearanceOverride; self.presetID = presetID
    }
}

// Missing keys fall back to the memberwise defaults (a missing name becomes
// "Space", a missing id a fresh UUID); unknown keys are ignored.
extension DockSpace {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Space"
        symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName) ?? "square.grid.2x2"
        layout = try c.decodeIfPresent(DockLayout.self, forKey: .layout) ?? DockLayout()
        appearanceOverride = try c.decodeIfPresent(DockAppearance.self, forKey: .appearanceOverride)
        presetID = try c.decodeIfPresent(String.self, forKey: .presetID)
    }
}
