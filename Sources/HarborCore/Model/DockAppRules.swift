import Foundation

/// Which apps the dock shows: one set of rules for every Space and preset.
/// Presets change the look and the widgets, never the app logic.
///
/// The dock shows Finder, the essentials (Apps), the apps you keep, the apps
/// you use most (`suggestedAppCount`), a few other running apps
/// (`maxRunningApps`, the rest in one stack), then Downloads and Trash.
public struct DockAppRules: Codable, Hashable, Sendable {
    /// Suggest apps from how you use your Mac. Off: each Space's own app list, as placed.
    public var smartApps: Bool
    public var maxRunningApps: Int
    public var suggestedAppCount: Int
    /// "Keep in Dock": always shown, in every Space.
    public var keptApps: [AppReference]
    /// "Don't Suggest" (`AppUsageStats.key`), in every Space.
    public var hiddenSuggestionKeys: [String]

    public init(smartApps: Bool = true, maxRunningApps: Int = DockLayout.defaultMaxRunningApps,
                suggestedAppCount: Int = DockLayout.defaultSuggestedAppCount,
                keptApps: [AppReference] = [], hiddenSuggestionKeys: [String] = []) {
        self.smartApps = smartApps; self.maxRunningApps = max(0, maxRunningApps)
        self.suggestedAppCount = max(0, suggestedAppCount)
        self.keptApps = keptApps; self.hiddenSuggestionKeys = hiddenSuggestionKeys
    }

    public static let `default` = DockAppRules()

    /// Rules carried by a saved layout from before they were shared.
    public init(migratingFrom layout: DockLayout) {
        self.init(smartApps: layout.smartApps, maxRunningApps: layout.maxRunningApps, suggestedAppCount: layout.suggestedAppCount,
                  keptApps: layout.keptApps, hiddenSuggestionKeys: layout.hiddenSuggestionKeys)
    }

    public func isKept(_ app: AppReference) -> Bool { keptApps.contains { DockLayoutEngine.same($0, app) } }
}

extension DockAppRules {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockAppRules()
        smartApps = try c.decodeIfPresent(Bool.self, forKey: .smartApps) ?? d.smartApps
        maxRunningApps = max(0, try c.decodeIfPresent(Int.self, forKey: .maxRunningApps) ?? d.maxRunningApps)
        suggestedAppCount = max(0, try c.decodeIfPresent(Int.self, forKey: .suggestedAppCount) ?? d.suggestedAppCount)
        keptApps = try c.decodeIfPresent([AppReference].self, forKey: .keptApps) ?? []
        hiddenSuggestionKeys = try c.decodeIfPresent([String].self, forKey: .hiddenSuggestionKeys) ?? []
    }
}

extension DockLayout {
    /// This layout as the dock draws it: its items with the shared app rules.
    public func applying(_ rules: DockAppRules) -> DockLayout {
        var l = self
        l.smartApps = rules.smartApps
        l.maxRunningApps = rules.maxRunningApps
        l.suggestedAppCount = rules.suggestedAppCount
        l.keptApps = rules.keptApps
        l.hiddenSuggestionKeys = rules.hiddenSuggestionKeys
        return l
    }
}
