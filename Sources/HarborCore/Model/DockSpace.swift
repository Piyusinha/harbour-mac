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
