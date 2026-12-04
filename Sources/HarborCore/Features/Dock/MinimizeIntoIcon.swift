import Foundation

/// "Minimise windows into their app icon" (`DockBehaviour.minimizeIntoIcon`).
///
/// Harbor never shows minimised windows as separate dock tiles, so a window
/// minimised from any app lives "in" its app icon. With the setting on, clicking
/// the icon of an app whose windows are all minimised brings one back, as the
/// system Dock does; with it off the click only activates the app and the
/// windows stay in the window-preview pop-up.
public enum MinimizeIntoIcon {
    /// The window a click on the app icon should restore, if any: the first
    /// minimised window when the app has no visible (unminimised) window.
    public static func windowToRestore(_ windows: [WindowInfo], enabled: Bool) -> WindowInfo? {
        guard enabled, !windows.contains(where: { !$0.isMinimized }) else { return nil }
        return windows.first { $0.isMinimized }
    }
}
