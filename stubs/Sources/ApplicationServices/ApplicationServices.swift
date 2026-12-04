// STUB (Linux type-check only) for Apple's ApplicationServices umbrella: HIServices
// (Accessibility AX* API, process trust) and the ColorSync display UUID helper. Re-exports
// CoreGraphics and CoreServices like the real umbrella. macOS 14 SDK shape.
@_exported import CoreGraphics
@_exported import CoreServices

public final class AXUIElement: Hashable, @unchecked Sendable {
    public static func == (a: AXUIElement, b: AXUIElement) -> Bool { a === b }
    public func hash(into hasher: inout Hasher) {}
}
public final class AXValue: @unchecked Sendable {}
public final class AXObserver: @unchecked Sendable {}
public typealias AXObserverCallback = @convention(c) (OpaquePointer, OpaquePointer, OpaquePointer, UnsafeMutableRawPointer?) -> Void // real: (AXObserver, AXUIElement, CFString, UnsafeMutableRawPointer?); CF classes are not C-representable on Linux

public enum AXError: Int32, Sendable {
    case success = 0, failure = -25200, illegalArgument = -25201, invalidUIElement = -25202, invalidUIElementObserver = -25203
    case cannotComplete = -25204, attributeUnsupported = -25205, actionUnsupported = -25206, notificationUnsupported = -25207
    case notImplemented = -25208, notificationAlreadyRegistered = -25209, notificationNotRegistered = -25210, apiDisabled = -25211
    case noValue = -25212, parameterizedAttributeUnsupported = -25213, notEnoughPrecision = -25214
}
public enum AXValueType: UInt32, Sendable { case cgPoint = 1, cgSize = 2, cgRect = 3, cfRange = 4, axError = 5, illegal = 0 }

@discardableResult public func AXUIElementCopyAttributeValue(_ element: AXUIElement, _ attribute: CFString, _ value: UnsafeMutablePointer<CFTypeRef?>) -> AXError { .failure }
@discardableResult public func AXUIElementCopyAttributeValues(_ element: AXUIElement, _ attribute: CFString, _ index: CFIndex, _ maxValues: CFIndex, _ values: UnsafeMutablePointer<CFArray?>) -> AXError { .failure }
public struct AXCopyMultipleAttributeOptions: OptionSet, Sendable {
    public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let stopOnError = AXCopyMultipleAttributeOptions(rawValue: 1)
}
@discardableResult public func AXUIElementCopyMultipleAttributeValues(_ element: AXUIElement, _ attributes: CFArray, _ options: AXCopyMultipleAttributeOptions, _ values: UnsafeMutablePointer<CFArray?>) -> AXError { .failure }
@discardableResult public func AXUIElementCopyAttributeNames(_ element: AXUIElement, _ names: UnsafeMutablePointer<CFArray?>) -> AXError { .failure }
@discardableResult public func AXUIElementGetAttributeValueCount(_ element: AXUIElement, _ attribute: CFString, _ count: UnsafeMutablePointer<CFIndex>) -> AXError { .failure }
@discardableResult public func AXUIElementSetAttributeValue(_ element: AXUIElement, _ attribute: CFString, _ value: CFTypeRef) -> AXError { .failure }
@discardableResult public func AXUIElementIsAttributeSettable(_ element: AXUIElement, _ attribute: CFString, _ settable: UnsafeMutablePointer<DarwinBoolean>) -> AXError { .failure }
@discardableResult public func AXUIElementPerformAction(_ element: AXUIElement, _ action: CFString) -> AXError { .failure }
@discardableResult public func AXUIElementSetMessagingTimeout(_ element: AXUIElement, _ timeoutInSeconds: Float) -> AXError { .failure }
@discardableResult public func AXUIElementGetPid(_ element: AXUIElement, _ pid: UnsafeMutablePointer<pid_t>) -> AXError { .failure }
public func AXUIElementCreateApplication(_ pid: pid_t) -> AXUIElement { AXUIElement() }
public func AXUIElementCreateSystemWide() -> AXUIElement { AXUIElement() }
public func AXUIElementGetTypeID() -> CFTypeID { 100 }
public func AXValueGetTypeID() -> CFTypeID { 101 }
public func AXValueGetType(_ value: AXValue) -> AXValueType { .illegal }
public func AXValueGetValue(_ value: AXValue, _ theType: AXValueType, _ valuePtr: UnsafeMutableRawPointer) -> Bool { false }
public func AXValueCreate(_ theType: AXValueType, _ valuePtr: UnsafeRawPointer) -> AXValue? { nil }
public func AXIsProcessTrusted() -> Bool { false }
public func AXIsProcessTrustedWithOptions(_ options: CFDictionary?) -> Bool { false }
public func AXObserverCreate(_ application: pid_t, _ callback: AXObserverCallback, _ outObserver: UnsafeMutablePointer<AXObserver?>) -> AXError { .failure }
public func AXObserverAddNotification(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) -> AXError { .failure }
public func AXObserverRemoveNotification(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString) -> AXError { .failure }
public func AXObserverGetRunLoopSource(_ observer: AXObserver) -> CFRunLoopSource { CFRunLoopSource() }

/// Not CF-audited: imported as Unmanaged.
public var kAXTrustedCheckOptionPrompt: Unmanaged<CFString> { Unmanaged.passUnretained("AXTrustedCheckOptionPrompt" as CFString) }

// CFSTR() macros are imported as Swift `String`.
public var kAXRoleAttribute: String { "AXRole" }
public var kAXSubroleAttribute: String { "AXSubrole" }
public var kAXRoleDescriptionAttribute: String { "AXRoleDescription" }
public var kAXTitleAttribute: String { "AXTitle" }
public var kAXDescriptionAttribute: String { "AXDescription" }
public var kAXHelpAttribute: String { "AXHelp" }
public var kAXValueAttribute: String { "AXValue" }
public var kAXChildrenAttribute: String { "AXChildren" }
public var kAXParentAttribute: String { "AXParent" }
public var kAXWindowsAttribute: String { "AXWindows" }
public var kAXWindowAttribute: String { "AXWindow" }
public var kAXMainWindowAttribute: String { "AXMainWindow" }
public var kAXFocusedWindowAttribute: String { "AXFocusedWindow" }
public var kAXFocusedUIElementAttribute: String { "AXFocusedUIElement" }
public var kAXFocusedApplicationAttribute: String { "AXFocusedApplication" }
public var kAXMainAttribute: String { "AXMain" }
public var kAXFocusedAttribute: String { "AXFocused" }
public var kAXMinimizedAttribute: String { "AXMinimized" }
public var kAXHiddenAttribute: String { "AXHidden" }
public var kAXFrontmostAttribute: String { "AXFrontmost" }
public var kAXPositionAttribute: String { "AXPosition" }
public var kAXSizeAttribute: String { "AXSize" }
public var kAXURLAttribute: String { "AXURL" }
public var kAXEnabledAttribute: String { "AXEnabled" }
public var kAXMenuBarAttribute: String { "AXMenuBar" }
public var kAXMenuItemCmdCharAttribute: String { "AXMenuItemCmdChar" }
public var kAXMenuItemCmdModifiersAttribute: String { "AXMenuItemCmdModifiers" }
public var kAXIdentifierAttribute: String { "AXIdentifier" }
public var kAXCloseButtonAttribute: String { "AXCloseButton" }
public var kAXMinimizeButtonAttribute: String { "AXMinimizeButton" }
public var kAXZoomButtonAttribute: String { "AXZoomButton" }
public var kAXFullScreenButtonAttribute: String { "AXFullScreenButton" }
public var kAXRaiseAction: String { "AXRaise" }
public var kAXPressAction: String { "AXPress" }
public var kAXShowMenuAction: String { "AXShowMenu" }
public var kAXCancelAction: String { "AXCancel" }
public var kAXWindowRole: String { "AXWindow" }
public var kAXApplicationRole: String { "AXApplication" }
public var kAXListRole: String { "AXList" }
public var kAXButtonRole: String { "AXButton" }
public var kAXStandardWindowSubrole: String { "AXStandardWindow" }
public var kAXDialogSubrole: String { "AXDialog" }
public var kAXWindowCreatedNotification: String { "AXWindowCreated" }
public var kAXUIElementDestroyedNotification: String { "AXUIElementDestroyed" }
public var kAXFocusedWindowChangedNotification: String { "AXFocusedWindowChanged" }
public var kAXWindowMiniaturizedNotification: String { "AXWindowMiniaturized" }
public var kAXWindowDeminiaturizedNotification: String { "AXWindowDeminiaturized" }
public var kAXTitleChangedNotification: String { "AXTitleChanged" }

// MARK: ColorSync (ColorSyncDevice.h), not CF-audited
public func CGDisplayCreateUUIDFromDisplayID(_ displayID: UInt32) -> Unmanaged<CFUUID>! { nil }
public func CGDisplayGetDisplayIDFromUUID(_ uuid: CFUUID!) -> UInt32 { 0 }

// MARK: Process Manager leftovers
public func GetCurrentProcess(_ PSN: UnsafeMutablePointer<ProcessSerialNumber>!) -> OSErr { 0 }
public func TransformProcessType(_ psn: UnsafePointer<ProcessSerialNumber>!, _ transformState: UInt32) -> OSStatus { 0 }
