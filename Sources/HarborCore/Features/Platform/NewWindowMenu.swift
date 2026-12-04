import Foundation

/// Facts about one menu-bar item, read through Accessibility
/// (`AXTitle`, `AXMenuItemCmdChar`, `AXMenuItemCmdModifiers`, `AXEnabled`).
public struct MenuItemFacts: Hashable, Sendable {
    public var title: String
    /// Key equivalent character ("N"), if any.
    public var commandCharacter: String?
    /// `AXMenuItemCmdModifiers` bits: shift 1, option 2, control 4, "no command" 8.
    /// 0 means ⌘ alone.
    public var commandModifiers: Int
    public var isEnabled: Bool
    /// Title of the top-level menu ("File", "Shell").
    public var menuTitle: String

    public init(title: String, commandCharacter: String? = nil, commandModifiers: Int = 0, isEnabled: Bool = true, menuTitle: String) {
        self.title = title; self.commandCharacter = commandCharacter; self.commandModifiers = commandModifiers
        self.isEnabled = isEnabled; self.menuTitle = menuTitle
    }
}

/// Picks the menu item that opens a new window, for the dock's "New Window".
///
/// macOS has no API to ask another app for a new window; sending ⌘N with
/// AppleScript/System Events is fragile (needs Automation, races focus, and ⌘N
/// means "New Document" or "New Message" in many apps). Instead Harbor presses
/// the app's own menu item through Accessibility, which it already needs for
/// window previews: an item titled "New Window" wins; otherwise ⌘N in the
/// File/Shell menu. Pure, so the choice is unit tested.
public enum NewWindowMenu {
    static let preferredMenus: Set<String> = ["file", "shell"]

    public static func bestItem(_ items: [MenuItemFacts]) -> MenuItemFacts? {
        let enabled = items.filter(\.isEnabled)
        func isNewWindowTitle(_ t: String) -> Bool {
            let lower = t.lowercased().trimmingCharacters(in: .whitespaces)
            return lower == "new window" || lower.hasPrefix("new window ") || lower.hasPrefix("new window\u{2026}")
                || lower == "new finder window"
        }
        let titled = enabled.filter { isNewWindowTitle($0.title) }
        if let item = titled.first(where: { preferredMenus.contains($0.menuTitle.lowercased()) }) ?? titled.first { return item }
        let commandN = enabled.filter { $0.commandCharacter?.uppercased() == "N" && $0.commandModifiers == 0 }
        return commandN.first(where: { preferredMenus.contains($0.menuTitle.lowercased()) }) ?? commandN.first
    }
}
