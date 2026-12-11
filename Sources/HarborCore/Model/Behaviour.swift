import Foundation

public enum AutoHideMode: String, Codable, CaseIterable, Hashable, Sendable {
    /// Always visible; windows are not resized around it.
    case never
    /// Hide after the pointer leaves; reveal at the screen edge.
    case always
    /// Hide only when a window would overlap the dock.
    case whenOverlapped
    /// Hide when the frontmost app is full screen (default for all modes).
    case fullScreenOnly
}

public enum MultiDisplayMode: String, Codable, CaseIterable, Hashable, Sendable {
    /// One dock on the main display.
    case mainOnly
    /// The same dock mirrored on every display.
    case mirrored
    /// A separate dock (and Space) per display.
    case perDisplay
    /// The dock follows the display with the pointer.
    case followPointer
}

public enum ClickAction: String, Codable, CaseIterable, Hashable, Sendable {
    case activate, activateOrHide, activateOrMinimize, showPreviews
}

/// How Harbor behaves (System Settings → Behaviour).
public struct DockBehaviour: Codable, Hashable, Sendable {
    public var position: DockPosition
    public var hideSystemDock: Bool
    public var autoHide: AutoHideMode
    public var revealDelay: Double
    public var hideDelay: Double
    public var multiDisplay: MultiDisplayMode
    public var launchAtLogin: Bool
    public var windowPreviewsOnHover: Bool
    /// Harbor may capture images of windows (ScreenCaptureKit) for previews.
    /// Off: no screen capture at all, so macOS's screen-recording indicator goes
    /// away; previews show titles and app icons instead of pictures.
    public var captureWindowImages: Bool
    public var previewHoverDelay: Double
    public var clickAction: ClickAction
    public var bounceOnLaunch: Bool
    public var bounceOnAttention: Bool
    public var showInAllSpaces: Bool
    public var keepAboveFullScreen: Bool
    public var reduceMotion: Bool
    /// Distance from the screen edge in points.
    public var edgeOffset: Double
    /// Clicking an app whose windows are all minimised brings the last one back
    /// (macOS "Minimise windows into application icon").
    public var minimizeIntoIcon: Bool
    /// System-wide shortcuts: ⌥⌘D shows/hides Harbor, ⌥⇧⌘D toggles edit mode.
    public var globalHotKeys: Bool
    /// Two-row docks: the widget row stays hidden and slides in above the apps
    /// while the pointer is over the dock (apps never move under the pointer).
    public var widgetRowOnHover: Bool
    /// Medium and Large widgets rest at icon size and open to full size while
    /// the pointer is over them (horizontal docks, outside edit mode).
    public var compactWidgets: Bool
    /// Harbor's icon in the menu bar. Off: the same commands (Settings, Quit…)
    /// are in the dock's right-click menu, and opening Harbor again shows Settings.
    public var showMenuBarIcon: Bool

    public init(position: DockPosition = .bottom, hideSystemDock: Bool = true, autoHide: AutoHideMode = .fullScreenOnly,
                revealDelay: Double = 0.15, hideDelay: Double = 0.6, multiDisplay: MultiDisplayMode = .mainOnly,
                launchAtLogin: Bool = false, windowPreviewsOnHover: Bool = true, captureWindowImages: Bool = true, previewHoverDelay: Double = 0.45,
                clickAction: ClickAction = .activate, bounceOnLaunch: Bool = true, bounceOnAttention: Bool = true,
                showInAllSpaces: Bool = true, keepAboveFullScreen: Bool = false, reduceMotion: Bool = false, edgeOffset: Double = 8,
                minimizeIntoIcon: Bool = true, globalHotKeys: Bool = true, widgetRowOnHover: Bool = true,
                compactWidgets: Bool = true, showMenuBarIcon: Bool = true) {
        self.position = position; self.hideSystemDock = hideSystemDock; self.autoHide = autoHide
        self.revealDelay = revealDelay; self.hideDelay = hideDelay; self.multiDisplay = multiDisplay
        self.launchAtLogin = launchAtLogin; self.windowPreviewsOnHover = windowPreviewsOnHover
        self.captureWindowImages = captureWindowImages
        self.previewHoverDelay = previewHoverDelay; self.clickAction = clickAction
        self.bounceOnLaunch = bounceOnLaunch; self.bounceOnAttention = bounceOnAttention
        self.showInAllSpaces = showInAllSpaces; self.keepAboveFullScreen = keepAboveFullScreen
        self.reduceMotion = reduceMotion; self.edgeOffset = edgeOffset
        self.minimizeIntoIcon = minimizeIntoIcon
        self.globalHotKeys = globalHotKeys
        self.widgetRowOnHover = widgetRowOnHover
        self.compactWidgets = compactWidgets
        self.showMenuBarIcon = showMenuBarIcon
    }

    public static let `default` = DockBehaviour()
}

// Missing keys fall back to the memberwise defaults; unknown keys are ignored.
extension DockBehaviour {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockBehaviour()
        position = try c.decodeIfPresent(DockPosition.self, forKey: .position) ?? d.position
        hideSystemDock = try c.decodeIfPresent(Bool.self, forKey: .hideSystemDock) ?? d.hideSystemDock
        autoHide = try c.decodeIfPresent(AutoHideMode.self, forKey: .autoHide) ?? d.autoHide
        revealDelay = try c.decodeIfPresent(Double.self, forKey: .revealDelay) ?? d.revealDelay
        hideDelay = try c.decodeIfPresent(Double.self, forKey: .hideDelay) ?? d.hideDelay
        multiDisplay = try c.decodeIfPresent(MultiDisplayMode.self, forKey: .multiDisplay) ?? d.multiDisplay
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        windowPreviewsOnHover = try c.decodeIfPresent(Bool.self, forKey: .windowPreviewsOnHover) ?? d.windowPreviewsOnHover
        captureWindowImages = try c.decodeIfPresent(Bool.self, forKey: .captureWindowImages) ?? d.captureWindowImages
        previewHoverDelay = try c.decodeIfPresent(Double.self, forKey: .previewHoverDelay) ?? d.previewHoverDelay
        clickAction = try c.decodeIfPresent(ClickAction.self, forKey: .clickAction) ?? d.clickAction
        bounceOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .bounceOnLaunch) ?? d.bounceOnLaunch
        bounceOnAttention = try c.decodeIfPresent(Bool.self, forKey: .bounceOnAttention) ?? d.bounceOnAttention
        showInAllSpaces = try c.decodeIfPresent(Bool.self, forKey: .showInAllSpaces) ?? d.showInAllSpaces
        keepAboveFullScreen = try c.decodeIfPresent(Bool.self, forKey: .keepAboveFullScreen) ?? d.keepAboveFullScreen
        reduceMotion = try c.decodeIfPresent(Bool.self, forKey: .reduceMotion) ?? d.reduceMotion
        edgeOffset = try c.decodeIfPresent(Double.self, forKey: .edgeOffset) ?? d.edgeOffset
        minimizeIntoIcon = try c.decodeIfPresent(Bool.self, forKey: .minimizeIntoIcon) ?? d.minimizeIntoIcon
        globalHotKeys = try c.decodeIfPresent(Bool.self, forKey: .globalHotKeys) ?? d.globalHotKeys
        widgetRowOnHover = try c.decodeIfPresent(Bool.self, forKey: .widgetRowOnHover) ?? d.widgetRowOnHover
        compactWidgets = try c.decodeIfPresent(Bool.self, forKey: .compactWidgets) ?? d.compactWidgets
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? d.showMenuBarIcon
    }
}
