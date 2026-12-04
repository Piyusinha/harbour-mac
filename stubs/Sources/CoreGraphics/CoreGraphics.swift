// STUB (Linux type-check only) for Apple's CoreGraphics (the parts beyond CGGeometry, which
// DarwinFoundationShim/Foundation already provide). macOS 14 SDK shape.
@_exported import Foundation

public typealias CGWindowID = UInt32
public typealias CGDirectDisplayID = UInt32
public typealias CGWindowLevel = Int32
/// CF_ENUM imported as a Swift enum (compare with `.success`, not `0`).
public enum CGError: Int32, Sendable {
    case success = 0, failure = 1000, illegalArgument = 1001, invalidConnection = 1002, invalidContext = 1003, cannotComplete = 1004
    case notImplemented = 1006, rangeCheck = 1007, typeCheck = 1008, invalidOperation = 1010, noneAvailable = 1011
}
public typealias CGGlyph = UInt16
public typealias CGKeyCode = UInt16
public typealias CGEventMask = UInt64
public typealias CGDisplayCount = UInt32
public let kCGNullWindowID: CGWindowID = 0
public let kCGNullDirectDisplay: CGDirectDisplayID = 0

public final class CGImage: Hashable, @unchecked Sendable {
    public init?(width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace, bitmapInfo: CGBitmapInfo, provider: CGDataProvider, decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool, intent: CGColorRenderingIntent) {}
    public var width: Int { 0 }
    public var height: Int { 0 }
    public var bitsPerComponent: Int { 8 }
    public var bitsPerPixel: Int { 32 }
    public var bytesPerRow: Int { 0 }
    public var colorSpace: CGColorSpace? { nil }
    public var alphaInfo: CGImageAlphaInfo { .premultipliedLast }
    public var bitmapInfo: CGBitmapInfo { [] }
    public var dataProvider: CGDataProvider? { nil }
    public func cropping(to rect: CGRect) -> CGImage? { nil }
    public func copy(colorSpace: CGColorSpace) -> CGImage? { nil }
    public static func == (a: CGImage, b: CGImage) -> Bool { a === b }
    public func hash(into hasher: inout Hasher) {}
}
public final class CGDataProvider { public init?(data: CFData) {} ; public var data: CFData? { nil } }
public final class CGColorSpace: @unchecked Sendable {
    public init?(name: CFString) {}
    public static let sRGB: CFString = "kCGColorSpaceSRGB"
    public static let displayP3: CFString = "kCGColorSpaceDisplayP3"
    public static let genericRGBLinear: CFString = "kCGColorSpaceGenericRGBLinear"
    public static let extendedSRGB: CFString = "kCGColorSpaceExtendedSRGB"
    public static let genericGrayGamma2_2: CFString = "kCGColorSpaceGenericGrayGamma2_2"
    public var name: CFString? { nil }
    public var numberOfComponents: Int { 3 }
}
public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { fatalError() }
public func CGColorSpaceCreateDeviceGray() -> CGColorSpace { fatalError() }

public final class CGColor: @unchecked Sendable {
    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
    public init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
    public init(gray: CGFloat, alpha: CGFloat) {}
    public init?(colorSpace: CGColorSpace, components: UnsafePointer<CGFloat>) {}
    public static let black = CGColor(gray: 0, alpha: 1)
    public static let white = CGColor(gray: 1, alpha: 1)
    public static let clear = CGColor(gray: 0, alpha: 0)
    public var components: [CGFloat]? { nil }
    public var numberOfComponents: Int { 4 }
    public var alpha: CGFloat { 1 }
    public var colorSpace: CGColorSpace? { nil }
    public func converted(to space: CGColorSpace, intent: CGColorRenderingIntent, options: CFDictionary?) -> CGColor? { nil }
    public func copy(alpha: CGFloat) -> CGColor? { nil }
}

public enum CGColorRenderingIntent: Int32, Sendable { case defaultIntent = 0, absoluteColorimetric, relativeColorimetric, perceptual, saturation }
public enum CGImageAlphaInfo: UInt32, Sendable { case none = 0, premultipliedLast, premultipliedFirst, last, first, noneSkipLast, noneSkipFirst, alphaOnly }
public struct CGBitmapInfo: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let alphaInfoMask = CGBitmapInfo(rawValue: 0x1F)
    public static let floatComponents = CGBitmapInfo(rawValue: 1 << 8)
    public static let byteOrder32Little = CGBitmapInfo(rawValue: 2 << 12)
    public static let byteOrder32Big = CGBitmapInfo(rawValue: 4 << 12)
    public static let byteOrderDefault = CGBitmapInfo([])
}
public enum CGInterpolationQuality: Int32, Sendable { case `default` = 0, none = 1, low = 2, medium = 4, high = 3 }
public enum CGBlendMode: Int32, Sendable { case normal = 0, multiply, screen, overlay, darken, lighten, colorDodge, colorBurn, softLight, hardLight, difference, exclusion, hue, saturation, color, luminosity, clear, copy, sourceIn, sourceOut, sourceAtop, destinationOver, destinationIn, destinationOut, destinationAtop, xor, plusDarker, plusLighter }
public enum CGLineCap: Int32, Sendable { case butt = 0, round, square }
public enum CGLineJoin: Int32, Sendable { case miter = 0, round, bevel }
public enum CGPathFillRule: Int, Sendable { case winding = 0, evenOdd }

public final class CGContext {
    public init?(data: UnsafeMutableRawPointer?, width: Int, height: Int, bitsPerComponent: Int, bytesPerRow: Int, space: CGColorSpace, bitmapInfo: UInt32) {}
    public var interpolationQuality: CGInterpolationQuality { get { .default } set {} }
    public func makeImage() -> CGImage? { nil }
    public func draw(_ image: CGImage, in rect: CGRect, byTiling: Bool = false) {}
    public func setFillColor(_ color: CGColor) {}
    public func setStrokeColor(_ color: CGColor) {}
    public func fill(_ rect: CGRect) {}
    public func saveGState() {}
    public func restoreGState() {}
    public func translateBy(x tx: CGFloat, y ty: CGFloat) {}
    public func scaleBy(x sx: CGFloat, y sy: CGFloat) {}
    public func setBlendMode(_ mode: CGBlendMode) {}
    public func clip(to rect: CGRect) {}
    public func addPath(_ path: CGPath) {}
    public func fillPath(using rule: CGPathFillRule = .winding) {}
    public var data: UnsafeMutableRawPointer? { nil }
    public var width: Int { 0 }
    public var height: Int { 0 }
}

public class CGPath: Equatable, @unchecked Sendable {
    public static func == (a: CGPath, b: CGPath) -> Bool { a === b }
    public init(rect: CGRect, transform: UnsafePointer<CGAffineTransform>?) {}
    public init(ellipseIn rect: CGRect, transform: UnsafePointer<CGAffineTransform>?) {}
    public init(roundedRect rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: UnsafePointer<CGAffineTransform>?) {}
    init() {}
    public var boundingBox: CGRect { .zero }
    public func contains(_ point: CGPoint, using rule: CGPathFillRule = .winding, transform: CGAffineTransform = .identity) -> Bool { false }
    public func copy() -> CGPath? { self }
    public func mutableCopy() -> CGMutablePath? { nil }
}
public final class CGMutablePath: CGPath, @unchecked Sendable {
    public override init() { super.init() }
    public func move(to point: CGPoint, transform: CGAffineTransform = .identity) {}
    public func addLine(to point: CGPoint, transform: CGAffineTransform = .identity) {}
    public func addRect(_ rect: CGRect, transform: CGAffineTransform = .identity) {}
    public func addEllipse(in rect: CGRect, transform: CGAffineTransform = .identity) {}
    public func addRoundedRect(in rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: CGAffineTransform = .identity) {}
    public func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool, transform: CGAffineTransform = .identity) {}
    public func addCurve(to end: CGPoint, control1: CGPoint, control2: CGPoint, transform: CGAffineTransform = .identity) {}
    public func addQuadCurve(to end: CGPoint, control: CGPoint, transform: CGAffineTransform = .identity) {}
    public func addPath(_ path: CGPath, transform: CGAffineTransform = .identity) {}
    public func closeSubpath() {}
}

// MARK: Window list / window server

public struct CGWindowListOption: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let optionAll = CGWindowListOption([])
    public static let optionOnScreenOnly = CGWindowListOption(rawValue: 1 << 0)
    public static let optionOnScreenAboveWindow = CGWindowListOption(rawValue: 1 << 1)
    public static let optionOnScreenBelowWindow = CGWindowListOption(rawValue: 1 << 2)
    public static let optionIncludingWindow = CGWindowListOption(rawValue: 1 << 3)
    public static let excludeDesktopElements = CGWindowListOption(rawValue: 1 << 4)
}
public struct CGWindowImageOption: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let boundsIgnoreFraming = CGWindowImageOption(rawValue: 1 << 0), shouldBeOpaque = CGWindowImageOption(rawValue: 1 << 1), onlyShadows = CGWindowImageOption(rawValue: 1 << 2), bestResolution = CGWindowImageOption(rawValue: 1 << 3), nominalResolution = CGWindowImageOption(rawValue: 1 << 4)
}
public func CGWindowListCopyWindowInfo(_ option: CGWindowListOption, _ relativeToWindow: CGWindowID) -> CFArray? { nil }
@available(macOS, deprecated: 14.0, message: "Please use ScreenCaptureKit instead.")
public func CGWindowListCreateImage(_ screenBounds: CGRect, _ listOption: CGWindowListOption, _ windowID: CGWindowID, _ imageOption: CGWindowImageOption) -> CGImage? { nil }
public let kCGWindowNumber: CFString = "kCGWindowNumber"
public let kCGWindowStoreType: CFString = "kCGWindowStoreType"
public let kCGWindowLayer: CFString = "kCGWindowLayer"
public let kCGWindowBounds: CFString = "kCGWindowBounds"
public let kCGWindowSharingState: CFString = "kCGWindowSharingState"
public let kCGWindowAlpha: CFString = "kCGWindowAlpha"
public let kCGWindowOwnerPID: CFString = "kCGWindowOwnerPID"
public let kCGWindowMemoryUsage: CFString = "kCGWindowMemoryUsage"
public let kCGWindowOwnerName: CFString = "kCGWindowOwnerName"
public let kCGWindowName: CFString = "kCGWindowName"
public let kCGWindowIsOnscreen: CFString = "kCGWindowIsOnscreen"
public let kCGWindowBackingLocationVideoMemory: CFString = "kCGWindowBackingLocationVideoMemory"

public enum CGWindowLevelKey: Int32, Sendable {
    case baseWindow = 0, minimumWindow, desktopWindow, backstopMenu, normalWindow, floatingWindow, tornOffMenuWindow, dockWindow, mainMenuWindow, statusWindow, modalPanelWindow, popUpMenuWindow, draggingWindow, screenSaverWindow, maximumWindow, overlayWindow, helpWindow, utilityWindow, desktopIconWindow, cursorWindow, assistiveTechHighWindow
}
public func CGWindowLevelForKey(_ key: CGWindowLevelKey) -> CGWindowLevel { 0 }

public func CGPreflightScreenCaptureAccess() -> Bool { false }
@discardableResult public func CGRequestScreenCaptureAccess() -> Bool { false }
public func CGMainDisplayID() -> CGDirectDisplayID { 0 }
public func CGDisplayBounds(_ display: CGDirectDisplayID) -> CGRect { .zero }
/// `boolean_t`: `Int32` on arm64 but `UInt32` on x86_64 -- compare with `!= 0` only.
public func CGDisplayIsBuiltin(_ display: CGDirectDisplayID) -> boolean_t { 0 }
public func CGDisplayPixelsWide(_ display: CGDirectDisplayID) -> Int { 0 }
public func CGDisplayPixelsHigh(_ display: CGDirectDisplayID) -> Int { 0 }
public func CGGetActiveDisplayList(_ maxDisplays: UInt32, _ activeDisplays: UnsafeMutablePointer<CGDirectDisplayID>?, _ displayCount: UnsafeMutablePointer<UInt32>?) -> CGError { .success }
public func CGWarpMouseCursorPosition(_ newCursorPosition: CGPoint) -> CGError { .success }

// MARK: Events

public final class CGEvent {
    public init?(source: CGEventSource?) {}
    public init?(keyboardEventSource source: CGEventSource?, virtualKey: CGKeyCode, keyDown: Bool) {}
    public init?(mouseEventSource source: CGEventSource?, mouseType: CGEventType, mouseCursorPosition: CGPoint, mouseButton: CGMouseButton) {}
    public var location: CGPoint { .zero }
    public var type: CGEventType { get { .null } set {} }
    public var flags: CGEventFlags { get { [] } set {} }
    public func post(tap: CGEventTapLocation) {}
    public func getIntegerValueField(_ field: CGEventField) -> Int64 { 0 }
    public func setIntegerValueField(_ field: CGEventField, value: Int64) {}
}
public final class CGEventSource {
    public init?(stateID: CGEventSourceStateID) {}
    public class func secondsSinceLastEventType(_ stateID: CGEventSourceStateID, eventType: CGEventType) -> CFTimeInterval { 0 }
    public class func keyState(_ stateID: CGEventSourceStateID, key: CGKeyCode) -> Bool { false }
    public class func buttonState(_ stateID: CGEventSourceStateID, button: CGMouseButton) -> Bool { false }
    public class func flagsState(_ stateID: CGEventSourceStateID) -> CGEventFlags { [] }
}
public enum CGEventSourceStateID: Int32, Sendable { case privateState = -1, combinedSessionState = 0, hidSystemState = 1 }
public enum CGEventTapLocation: UInt32, Sendable { case cghidEventTap = 0, cgSessionEventTap, cgAnnotatedSessionEventTap }
public enum CGMouseButton: UInt32, Sendable { case left = 0, right = 1, center = 2 }
public struct CGEventField: RawRepresentable, Sendable { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let mouseEventClickState = CGEventField(rawValue: 1), keyboardEventKeycode = CGEventField(rawValue: 9) }
public struct CGEventFlags: OptionSet, Sendable { public let rawValue: UInt64; public init(rawValue: UInt64) { self.rawValue = rawValue }
    public static let maskShift = CGEventFlags(rawValue: 0x20000), maskControl = CGEventFlags(rawValue: 0x40000), maskAlternate = CGEventFlags(rawValue: 0x80000), maskCommand = CGEventFlags(rawValue: 0x100000) }
public enum CGEventType: UInt32, Sendable {
    case null = 0, leftMouseDown = 1, leftMouseUp = 2, rightMouseDown = 3, rightMouseUp = 4, mouseMoved = 5, leftMouseDragged = 6, rightMouseDragged = 7
    case keyDown = 10, keyUp = 11, flagsChanged = 12, scrollWheel = 22, tabletPointer = 23, tabletProximity = 24, otherMouseDown = 25, otherMouseUp = 26, otherMouseDragged = 27
    case tapDisabledByTimeout = 0xFFFFFFFE, tapDisabledByUserInput = 0xFFFFFFFF
}
