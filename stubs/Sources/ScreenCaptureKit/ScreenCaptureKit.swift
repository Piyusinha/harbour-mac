// STUB (Linux type-check only) for Apple's ScreenCaptureKit (macOS 14 SDK shape).
@_exported import Foundation
@_exported import CoreGraphics
import AppKit

open class SCRunningApplication: NSObject, @unchecked Sendable {
    open var bundleIdentifier: String { "" }
    open var applicationName: String { "" }
    open var processID: pid_t { 0 }
}
open class SCWindow: NSObject, @unchecked Sendable {
    open var windowID: CGWindowID { 0 }
    open var frame: CGRect { .zero }
    open var title: String? { nil }
    open var windowLayer: Int { 0 }
    open var owningApplication: SCRunningApplication? { nil }
    open var isOnScreen: Bool { false }
    open var isActive: Bool { false }
}
open class SCDisplay: NSObject, @unchecked Sendable {
    open var displayID: CGDirectDisplayID { 0 }
    open var width: Int { 0 }
    open var height: Int { 0 }
    open var frame: CGRect { .zero }
}
open class SCShareableContent: NSObject, @unchecked Sendable {
    open var windows: [SCWindow] { [] }
    open var displays: [SCDisplay] { [] }
    open var applications: [SCRunningApplication] { [] }
    open class func getWithCompletionHandler(_ completionHandler: @escaping @Sendable (SCShareableContent?, Error?) -> Void) {}
    open class var current: SCShareableContent { get async throws { fatalError() } }
    open class func getExcludingDesktopWindows(_ excludeDesktopWindows: Bool, onScreenWindowsOnly: Bool, completionHandler: @escaping @Sendable (SCShareableContent?, Error?) -> Void) {}
    open class func excludingDesktopWindows(_ excludeDesktopWindows: Bool, onScreenWindowsOnly: Bool) async throws -> SCShareableContent { fatalError() }
    open class func excludingDesktopWindows(_ excludeDesktopWindows: Bool, onScreenWindowsOnlyBelow window: SCWindow) async throws -> SCShareableContent { fatalError() }
}
open class SCContentFilter: NSObject, @unchecked Sendable {
    public init(desktopIndependentWindow window: SCWindow) {}
    public init(display: SCDisplay, excludingWindows excluded: [SCWindow]) {}
    public init(display: SCDisplay, including includedWindows: [SCWindow]) {}
    open var contentRect: CGRect { .zero }
    open var pointPixelScale: Float { 2 }
}
open class SCStreamConfiguration: NSObject, @unchecked Sendable {
    public override init() {}
    open var width: Int = 0
    open var height: Int = 0
    open var showsCursor: Bool = true
    open var scalesToFit: Bool = false
    open var ignoreShadowsSingleWindow: Bool = false
    open var ignoreShadowsDisplay: Bool = false
    open var shouldBeOpaque: Bool = false
    open var capturesShadowsOnly: Bool = false
    open var backgroundColor: CGColor = .clear
    open var pixelFormat: UInt32 = 0
    open var captureResolution: SCCaptureResolutionType = .automatic
}
public enum SCCaptureResolutionType: Int, Sendable { case automatic = 0, best = 1, nominal = 2 }
open class SCScreenshotManager: NSObject {
    open class func captureImage(contentFilter: SCContentFilter, configuration config: SCStreamConfiguration, completionHandler: (@Sendable (CGImage?, Error?) -> Void)? = nil) {}
    open class func captureImage(contentFilter: SCContentFilter, configuration config: SCStreamConfiguration) async throws -> CGImage { fatalError() }
}
