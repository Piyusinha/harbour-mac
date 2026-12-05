// STUB (Linux type-check only) for Apple's AppKit (macOS 14+ SDK shape). Never linked into Harbor.
// UI classes carry `@MainActor @preconcurrency`, which is how Swift imports AppKit's
// NS_SWIFT_UI_ACTOR annotations (enforced in Swift 6 mode / complete checking).
@_exported import Foundation
@_exported import ApplicationServices
@_exported import QuartzCore
import UniformTypeIdentifiers

public typealias NSRect = CGRect
public typealias NSPoint = CGPoint
public typealias NSSize = CGSize
public typealias NSRectPointer = UnsafeMutablePointer<NSRect>
public func NSMakeRect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x, y: y, width: w, height: h) }
public func NSMakePoint(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
public func NSMakeSize(_ w: CGFloat, _ h: CGFloat) -> NSSize { NSSize(width: w, height: h) }
public func NSPointInRect(_ aPoint: NSPoint, _ aRect: NSRect) -> Bool { aRect.contains(aPoint) }
public func NSStringFromClass(_ aClass: AnyClass) -> String { "" }
public func NSClassFromString(_ aClassName: String) -> AnyClass? { nil }
public func NSStringFromSelector(_ aSelector: Selector) -> String { "" }

public struct NSEdgeInsets: Sendable { public var top, left, bottom, right: CGFloat
    public init() { top = 0; left = 0; bottom = 0; right = 0 }
    public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) { self.top = top; self.left = left; self.bottom = bottom; self.right = right } }
public func NSEdgeInsetsMake(_ top: CGFloat, _ left: CGFloat, _ bottom: CGFloat, _ right: CGFloat) -> NSEdgeInsets { NSEdgeInsets(top: top, left: left, bottom: bottom, right: right) }

public struct NSDeviceDescriptionKey: RawRepresentable, Hashable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public static let resolution = NSDeviceDescriptionKey("NSDeviceResolution")
    public static let size = NSDeviceDescriptionKey("NSDeviceSize")
    public static let isScreen = NSDeviceDescriptionKey("NSDeviceIsScreen")
}

// MARK: Appearance / colour / image

open class NSAppearance: NSObject, NSSecureCoding, @unchecked Sendable {
    public struct Name: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public init(_ rawValue: String) { self.rawValue = rawValue }
        public static let aqua = Name("NSAppearanceNameAqua")
        public static let darkAqua = Name("NSAppearanceNameDarkAqua")
        public static let vibrantLight = Name("NSAppearanceNameVibrantLight")
        public static let vibrantDark = Name("NSAppearanceNameVibrantDark")
        public static let accessibilityHighContrastAqua = Name("NSAppearanceNameAccessibilityHighContrastAqua")
        public static let accessibilityHighContrastDarkAqua = Name("NSAppearanceNameAccessibilityHighContrastDarkAqua")
    }
    public init?(named name: NSAppearance.Name) {}
    public required init?(coder: NSCoder) {}
    public func encode(with coder: NSCoder) {}
    public static var supportsSecureCoding: Bool { true }
    open var name: NSAppearance.Name { .aqua }
    open func bestMatch(from appearances: [NSAppearance.Name]) -> NSAppearance.Name? { nil }
    open class var currentDrawing: NSAppearance { fatalError() }
    open func performAsCurrentDrawingAppearance(_ block: () -> Void) {}
    open var allowsVibrancy: Bool { false }
}
public protocol NSAppearanceCustomization: NSObjectProtocol {
    var appearance: NSAppearance? { get set }
    var effectiveAppearance: NSAppearance { get }
}

open class NSColorSpace: NSObject, @unchecked Sendable {
    open class var sRGB: NSColorSpace { NSColorSpace() }
    open class var deviceRGB: NSColorSpace { NSColorSpace() }
    open class var genericRGB: NSColorSpace { NSColorSpace() }
    open class var displayP3: NSColorSpace { NSColorSpace() }
    open class var extendedSRGB: NSColorSpace { NSColorSpace() }
    open var cgColorSpace: CGColorSpace? { nil }
}

open class NSColor: NSObject, NSCopying, NSSecureCoding, @unchecked Sendable {
    public override init() {}
    public required init?(coder: NSCoder) {}
    public func encode(with coder: NSCoder) {}
    public static var supportsSecureCoding: Bool { true }
    open func copy(with zone: NSZone? = nil) -> Any { self }
    public /*not inherited*/ init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
    public init(calibratedRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
    public init(deviceRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
    public init(displayP3Red red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
    public init(white: CGFloat, alpha: CGFloat) {}
    public init(calibratedWhite white: CGFloat, alpha: CGFloat) {}
    public init(hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat) {}
    public init?(cgColor: CGColor) {}
    public init?(named name: String) {}
    public init(name colorName: String?, dynamicProvider: @escaping (NSAppearance) -> NSColor) {}
    open var cgColor: CGColor { fatalError() }
    open func usingColorSpace(_ space: NSColorSpace) -> NSColor? { nil }
    open func withAlphaComponent(_ alpha: CGFloat) -> NSColor { self }
    open func blended(withFraction fraction: CGFloat, of color: NSColor) -> NSColor? { nil }
    open func highlight(withLevel val: CGFloat) -> NSColor? { nil }
    open func shadow(withLevel val: CGFloat) -> NSColor? { nil }
    open var redComponent: CGFloat { 0 }
    open var greenComponent: CGFloat { 0 }
    open var blueComponent: CGFloat { 0 }
    open var alphaComponent: CGFloat { 0 }
    open var hueComponent: CGFloat { 0 }
    open var saturationComponent: CGFloat { 0 }
    open var brightnessComponent: CGFloat { 0 }
    open var whiteComponent: CGFloat { 0 }
    open var numberOfComponents: Int { 4 }
    open var colorSpace: NSColorSpace { NSColorSpace() }
    open func getRed(_ red: UnsafeMutablePointer<CGFloat>?, green: UnsafeMutablePointer<CGFloat>?, blue: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) {}
    open func getHue(_ hue: UnsafeMutablePointer<CGFloat>?, saturation: UnsafeMutablePointer<CGFloat>?, brightness: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) {}
    open func getWhite(_ white: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) {}
    open func set() {}
    open func setFill() {}
    open func setStroke() {}
    open class var clear: NSColor { NSColor() }
    open class var black: NSColor { NSColor() }
    open class var white: NSColor { NSColor() }
    open class var gray: NSColor { NSColor() }
    open class var red: NSColor { NSColor() }
    open class var green: NSColor { NSColor() }
    open class var blue: NSColor { NSColor() }
    open class var yellow: NSColor { NSColor() }
    open class var orange: NSColor { NSColor() }
    open class var purple: NSColor { NSColor() }
    open class var brown: NSColor { NSColor() }
    open class var cyan: NSColor { NSColor() }
    open class var magenta: NSColor { NSColor() }
    open class var darkGray: NSColor { NSColor() }
    open class var lightGray: NSColor { NSColor() }
    open class var systemBlue: NSColor { NSColor() }
    open class var systemRed: NSColor { NSColor() }
    open class var systemGreen: NSColor { NSColor() }
    open class var systemOrange: NSColor { NSColor() }
    open class var systemYellow: NSColor { NSColor() }
    open class var systemPink: NSColor { NSColor() }
    open class var systemPurple: NSColor { NSColor() }
    open class var systemTeal: NSColor { NSColor() }
    open class var systemIndigo: NSColor { NSColor() }
    open class var systemBrown: NSColor { NSColor() }
    open class var systemMint: NSColor { NSColor() }
    open class var systemCyan: NSColor { NSColor() }
    open class var systemGray: NSColor { NSColor() }
    open class var labelColor: NSColor { NSColor() }
    open class var secondaryLabelColor: NSColor { NSColor() }
    open class var tertiaryLabelColor: NSColor { NSColor() }
    open class var quaternaryLabelColor: NSColor { NSColor() }
    open class var textColor: NSColor { NSColor() }
    open class var textBackgroundColor: NSColor { NSColor() }
    open class var windowBackgroundColor: NSColor { NSColor() }
    open class var controlBackgroundColor: NSColor { NSColor() }
    open class var controlAccentColor: NSColor { NSColor() }
    open class var separatorColor: NSColor { NSColor() }
    open class var selectedContentBackgroundColor: NSColor { NSColor() }
    open class var underPageBackgroundColor: NSColor { NSColor() }
    open class var shadowColor: NSColor { NSColor() }
}

open class NSImage: NSObject, NSCopying, NSSecureCoding, @unchecked Sendable {
    public struct Name: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public init(_ rawValue: String) { self.rawValue = rawValue }
        public init(stringLiteral value: String) { rawValue = value }
    }
    public static let trashEmptyName = Name("NSTrashEmpty")
    public static let trashFullName = Name("NSTrashFull")
    public static let folderName = Name("NSFolder")
    public static let applicationIconName = Name("NSApplicationIcon")
    public static let cautionName = Name("NSCaution")
    public static let computerName = Name("NSComputer")
    public static let networkName = Name("NSNetwork")
    public static let homeTemplateName = Name("NSHomeTemplate")
    public static let actionTemplateName = Name("NSActionTemplate")
    public static let addTemplateName = Name("NSAddTemplate")
    public static let removeTemplateName = Name("NSRemoveTemplate")

    public override init() {}
    public init(size: NSSize) {}
    public required init?(coder: NSCoder) {}
    public func encode(with coder: NSCoder) {}
    public static var supportsSecureCoding: Bool { true }
    public init?(named name: NSImage.Name) {}
    public init?(systemSymbolName name: String, accessibilityDescription description: String?) {}
    public init?(systemSymbolName name: String, variableValue value: Double, accessibilityDescription description: String?) {}
    public init?(contentsOf url: URL) {}
    public init?(contentsOfFile fileName: String) {}
    public init?(data: Data) {}
    public init(byReferencing url: URL) {}
    public init(byReferencingFile fileName: String) {}
    public init(cgImage: CGImage, size: NSSize) {}
    public convenience init(size: NSSize, flipped drawingHandlerShouldBeCalledWithFlippedContext: Bool, drawingHandler: @escaping (NSRect) -> Bool) { self.init(size: size) }
    open func copy(with zone: NSZone? = nil) -> Any { self }
    open var size: NSSize { get { .zero } set {} }
    open var isTemplate: Bool { get { false } set {} }
    open var name: NSImage.Name? { nil }
    open var accessibilityDescription: String? { get { nil } set {} }
    open var representations: [NSImageRep] { [] }
    open var isValid: Bool { true }
    open var tiffRepresentation: Data? { nil }
    open func tiffRepresentation(using comp: NSBitmapImageRep.TIFFCompression, factor: Float) -> Data? { nil }
    open func addRepresentation(_ imageRep: NSImageRep) {}
    open func cgImage(forProposedRect proposedDestRect: UnsafeMutablePointer<NSRect>?, context referenceContext: NSGraphicsContext?, hints: [NSImageRep.HintKey: Any]?) -> CGImage? { nil }
    open func lockFocus() {}
    open func unlockFocus() {}
    open func draw(in rect: NSRect) {}
    open func draw(in dstSpacePortionRect: NSRect, from srcSpacePortionRect: NSRect, operation op: NSCompositingOperation, fraction requestedAlpha: CGFloat) {}
    open func withSymbolConfiguration(_ configuration: NSImage.SymbolConfiguration) -> NSImage? { nil }
    open class SymbolConfiguration: NSObject, NSCopying, @unchecked Sendable {
        public init(pointSize: CGFloat, weight: NSFont.Weight) {}
        public init(pointSize: CGFloat, weight: NSFont.Weight, scale: NSImage.SymbolScale) {}
        public init(scale: NSImage.SymbolScale) {}
        public init(hierarchicalColor: NSColor) {}
        public init(paletteColors: [NSColor]) {}
        open func copy(with zone: NSZone? = nil) -> Any { self }
    }
    public enum SymbolScale: Int, Sendable { case small = 1, medium, large }
}

open class NSImageRep: NSObject, NSCopying, NSCoding {
    public struct HintKey: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue } }
    public override init() {}
    public required init?(coder: NSCoder) {}
    public func encode(with coder: NSCoder) {}
    open func copy(with zone: NSZone? = nil) -> Any { self }
    open var size: NSSize { get { .zero } set {} }
    open var pixelsWide: Int { get { 0 } set {} }
    open var pixelsHigh: Int { get { 0 } set {} }
    @discardableResult open func draw(in rect: NSRect) -> Bool { false }
}

open class NSBitmapImageRep: NSImageRep, NSSecureCoding {
    public static var supportsSecureCoding: Bool { true }
    public enum FileType: UInt, Sendable { case tiff = 0, bmp, gif, jpeg, png, jpeg2000 }
    public enum TIFFCompression: UInt, Sendable { case none = 1, ccittfax3 = 3, ccittfax4 = 4, lzw = 5, jpeg = 6, next = 32766, packBits = 32773, oldJPEG = 32865 }
    public struct PropertyKey: RawRepresentable, Hashable, Sendable {
        public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
        public static let compressionFactor = PropertyKey(rawValue: "NSImageCompressionFactor")
        public static let interlaced = PropertyKey(rawValue: "NSImageInterlaced")
    }
    public init(cgImage: CGImage) { super.init() }
    public init?(data: Data) { super.init() }
    public required init?(coder: NSCoder) { super.init() }
    open var cgImage: CGImage? { nil }
    open func representation(using storageType: NSBitmapImageRep.FileType, properties: [NSBitmapImageRep.PropertyKey: Any]) -> Data? { nil }
}

public enum NSCompositingOperation: UInt, Sendable { case clear = 0, copy, sourceOver, sourceIn, sourceOut, sourceAtop, destinationOver, destinationIn, destinationOut, destinationAtop, xor, plusDarker, plusLighter }

@MainActor @preconcurrency
open class NSGraphicsContext: NSObject {
    open class var current: NSGraphicsContext? { get { nil } set {} }
    open var cgContext: CGContext { fatalError() }
    open class func saveGraphicsState() {}
    open class func restoreGraphicsState() {}
    open var imageInterpolation: NSImageInterpolation { get { .default } set {} }
    public init(cgContext graphicsPort: CGContext, flipped initialFlippedState: Bool) {}
}
public enum NSImageInterpolation: UInt, Sendable { case `default` = 0, none = 1, low = 2, medium = 4, high = 3 }

open class NSFont: NSObject, NSCopying, NSSecureCoding, @unchecked Sendable {
    public struct Weight: RawRepresentable, Hashable, Sendable {
        public var rawValue: CGFloat; public init(rawValue: CGFloat) { self.rawValue = rawValue }
        public init(_ rawValue: CGFloat) { self.rawValue = rawValue }
        public static let ultraLight = Weight(-0.8), thin = Weight(-0.6), light = Weight(-0.4), regular = Weight(0)
        public static let medium = Weight(0.23), semibold = Weight(0.3), bold = Weight(0.4), heavy = Weight(0.56), black = Weight(0.62)
    }
    public enum TextStyle: String, Sendable { case largeTitle, title1, title2, title3, headline, subheadline, body, callout, footnote, caption1, caption2 }
    public required init?(coder: NSCoder) {}
    public func encode(with coder: NSCoder) {}
    public static var supportsSecureCoding: Bool { true }
    open func copy(with zone: NSZone? = nil) -> Any { self }
    public init?(name fontName: String, size fontSize: CGFloat) {}
    open class func systemFont(ofSize fontSize: CGFloat) -> NSFont { fatalError() }
    open class func systemFont(ofSize fontSize: CGFloat, weight: NSFont.Weight) -> NSFont { fatalError() }
    open class func boldSystemFont(ofSize fontSize: CGFloat) -> NSFont { fatalError() }
    open class func monospacedDigitSystemFont(ofSize fontSize: CGFloat, weight: NSFont.Weight) -> NSFont { fatalError() }
    open class func monospacedSystemFont(ofSize fontSize: CGFloat, weight: NSFont.Weight) -> NSFont { fatalError() }
    public struct TextStyleOptionKey: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue } }
    open class func preferredFont(forTextStyle style: NSFont.TextStyle, options: [NSFont.TextStyleOptionKey: Any] = [:]) -> NSFont { fatalError() }
    open class var systemFontSize: CGFloat { 13 }
    open class var smallSystemFontSize: CGFloat { 11 }
    open var pointSize: CGFloat { 13 }
    open var fontName: String { "" }
}

// MARK: Responder / view / window / application

@MainActor @preconcurrency
open class NSResponder: NSObject, NSCoding {
    public override init() {}
    public required init?(coder: NSCoder) {}
    nonisolated public func encode(with coder: NSCoder) {}
    open var nextResponder: NSResponder? { get { nil } set {} }
    open var acceptsFirstResponder: Bool { false }
    @discardableResult open func becomeFirstResponder() -> Bool { true }
    @discardableResult open func resignFirstResponder() -> Bool { true }
    open func mouseDown(with event: NSEvent) {}
    /// NSStandardKeyBindingResponding: Escape (and ⌘.) when nothing below handled it.
    open func cancelOperation(_ sender: Any?) {}
    open func mouseUp(with event: NSEvent) {}
    open func mouseDragged(with event: NSEvent) {}
    open func mouseMoved(with event: NSEvent) {}
    open func mouseEntered(with event: NSEvent) {}
    open func mouseExited(with event: NSEvent) {}
    open func rightMouseDown(with event: NSEvent) {}
    open func scrollWheel(with event: NSEvent) {}
    open func keyDown(with event: NSEvent) {}
    open func keyUp(with event: NSEvent) {}
    open func flagsChanged(with event: NSEvent) {}
    open func cursorUpdate(with event: NSEvent) {}
    open func noResponder(for eventSelector: Selector) {}
    @discardableResult open func presentError(_ error: Error) -> Bool { false }
    // NSAccessibility (informal protocol on NSResponder subclasses)
    open func setAccessibilityLabel(_ accessibilityLabel: String?) {}
    open func setAccessibilityRole(_ accessibilityRole: NSAccessibility.Role?) {}
    open func setAccessibilitySubrole(_ accessibilitySubrole: NSAccessibility.Subrole?) {}
    open func setAccessibilityElement(_ accessibilityElement: Bool) {}
    open func setAccessibilityHelp(_ accessibilityHelp: String?) {}
    open func setAccessibilityIdentifier(_ accessibilityIdentifier: String?) {}
    open func accessibilityLabel() -> String? { nil }
}

public enum NSAccessibility {
    public struct Role: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
        public static let button = Role(rawValue: "AXButton"), group = Role(rawValue: "AXGroup"), window = Role(rawValue: "AXWindow"), image = Role(rawValue: "AXImage"), list = Role(rawValue: "AXList"), toolbar = Role(rawValue: "AXToolbar") }
    public struct Subrole: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
        public static let floatingWindow = Subrole(rawValue: "AXFloatingWindow"), standardWindow = Subrole(rawValue: "AXStandardWindow"), dialog = Subrole(rawValue: "AXDialog"), systemFloatingWindow = Subrole(rawValue: "AXSystemFloatingWindow") }
    public struct Notification: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
        public static let announcementRequested = Notification(rawValue: "AXAnnouncementRequested"), layoutChanged = Notification(rawValue: "AXLayoutChanged") }
    public struct NotificationUserInfoKey: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
        public static let announcement = NotificationUserInfoKey(rawValue: "AXAnnouncementKey"), priority = NotificationUserInfoKey(rawValue: "AXPriorityKey") }
    public enum PriorityLevel: Int, Sendable { case low = 10, medium = 50, high = 90 }
    @MainActor public static func post(element: Any, notification: NSAccessibility.Notification, userInfo: [NSAccessibility.NotificationUserInfoKey: Any]? = nil) {}
}

public struct NSUserInterfaceItemIdentifier: RawRepresentable, Hashable, Sendable {
    public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public init(_ rawValue: String) { self.rawValue = rawValue }
}

@MainActor @preconcurrency
open class NSView: NSResponder, NSAppearanceCustomization {
    public init(frame frameRect: NSRect) { super.init() }
    public override convenience init() { self.init(frame: .zero) }
    public required init?(coder: NSCoder) { super.init() }
    public struct AutoresizingMask: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let width = AutoresizingMask(rawValue: 2), height = AutoresizingMask(rawValue: 16), minXMargin = AutoresizingMask(rawValue: 1), maxXMargin = AutoresizingMask(rawValue: 4), minYMargin = AutoresizingMask(rawValue: 8), maxYMargin = AutoresizingMask(rawValue: 32) }
    open var frame: NSRect { get { .zero } set {} }
    open var bounds: NSRect { get { .zero } set {} }
    open var window: NSWindow? { nil }
    open var superview: NSView? { nil }
    open var subviews: [NSView] { get { [] } set {} }
    open var isHidden: Bool { get { false } set {} }
    open var alphaValue: CGFloat { get { 1 } set {} }
    open var wantsLayer: Bool { get { false } set {} }
    open var layer: CALayer? { get { nil } set {} }
    open var isFlipped: Bool { false }
    open var needsDisplay: Bool { get { false } set {} }
    open var needsLayout: Bool { get { false } set {} }
    open var autoresizingMask: AutoresizingMask { get { [] } set {} }
    open var translatesAutoresizingMaskIntoConstraints: Bool { get { true } set {} }
    open var identifier: NSUserInterfaceItemIdentifier? { get { nil } set {} }
    open var toolTip: String? { get { nil } set {} }
    open var appearance: NSAppearance? { get { nil } set {} }
    open var effectiveAppearance: NSAppearance { fatalError() }
    open var intrinsicContentSize: NSSize { .zero }
    open var fittingSize: NSSize { .zero }
    open var trackingAreas: [NSTrackingArea] { [] }
    open func addSubview(_ view: NSView) {}
    open func removeFromSuperview() {}
    open func layout() {}
    open func draw(_ dirtyRect: NSRect) {}
    open func updateLayer() {}
    open func viewDidMoveToWindow() {}
    open func viewDidMoveToSuperview() {}
    open func viewDidChangeEffectiveAppearance() {}
    open func updateTrackingAreas() {}
    open func addTrackingArea(_ trackingArea: NSTrackingArea) {}
    open func removeTrackingArea(_ trackingArea: NSTrackingArea) {}
    open func convert(_ point: NSPoint, from view: NSView?) -> NSPoint { point }
    open func convert(_ point: NSPoint, to view: NSView?) -> NSPoint { point }
    open func convert(_ rect: NSRect, from view: NSView?) -> NSRect { rect }
    open func convert(_ rect: NSRect, to view: NSView?) -> NSRect { rect }
    open func hitTest(_ point: NSPoint) -> NSView? { nil }
    open func setFrameSize(_ newSize: NSSize) {}
    open func setFrameOrigin(_ newOrigin: NSPoint) {}
    open func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    open func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {}
    open func unregisterDraggedTypes() {}
    open func invalidateIntrinsicContentSize() {}
}

@MainActor @preconcurrency
open class NSTrackingArea: NSObject {
    public struct Options: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let mouseEnteredAndExited = Options(rawValue: 1), mouseMoved = Options(rawValue: 2), cursorUpdate = Options(rawValue: 4)
        public static let activeWhenFirstResponder = Options(rawValue: 0x10), activeInKeyWindow = Options(rawValue: 0x20), activeInActiveApp = Options(rawValue: 0x40), activeAlways = Options(rawValue: 0x80)
        public static let assumeInside = Options(rawValue: 0x100), inVisibleRect = Options(rawValue: 0x200), enabledDuringMouseDrag = Options(rawValue: 0x400) }
    public init(rect: NSRect, options: NSTrackingArea.Options, owner: Any?, userInfo: [AnyHashable: Any]? = nil) {}
}

@MainActor @preconcurrency
open class NSVisualEffectView: NSView {
    public enum Material: Int, Sendable {
        case titlebar = 3, selection = 4, menu = 5, popover = 6, sidebar = 7, headerView = 10, sheet = 11, windowBackground = 12, hudWindow = 13, fullScreenUI = 15, toolTip = 17, contentBackground = 18, underWindowBackground = 21, underPageBackground = 22
        @available(*, deprecated) case appearanceBased = 0
        @available(*, deprecated) case light = 1
        @available(*, deprecated) case dark = 2
        @available(*, deprecated) case mediumLight = 8
        @available(*, deprecated) case ultraDark = 9
    }
    public enum BlendingMode: Int, Sendable { case behindWindow = 0, withinWindow = 1 }
    public enum State: Int, Sendable { case followsWindowActiveState = 0, active = 1, inactive = 2 }
    open var material: Material { get { .hudWindow } set {} }
    open var blendingMode: BlendingMode { get { .behindWindow } set {} }
    open var state: State { get { .active } set {} }
    open var isEmphasized: Bool { get { false } set {} }
    open var maskImage: NSImage? { get { nil } set {} }
}

@MainActor @preconcurrency
open class NSControl: NSView {
    open var target: AnyObject? { get { nil } set {} }
    open var action: Selector? { get { nil } set {} }
    open var isEnabled: Bool { get { true } set {} }
    open var stringValue: String { get { "" } set {} }
    open var doubleValue: Double { get { 0 } set {} }
    open var font: NSFont? { get { nil } set {} }
}
@MainActor @preconcurrency
open class NSButton: NSControl {
    open var title: String { get { "" } set {} }
    open var image: NSImage? { get { nil } set {} }
    open var imagePosition: NSControl.ImagePosition { get { .imageOnly } set {} }
    open var isBordered: Bool { get { true } set {} }
    open var state: NSControl.StateValue { get { .off } set {} }
    public convenience init(title: String, target: AnyObject?, action: Selector?) { self.init(frame: .zero) }
    public convenience init(checkboxWithTitle title: String, target: AnyObject?, action: Selector?) { self.init(frame: .zero) }
    public convenience init(image: NSImage, target: AnyObject?, action: Selector?) { self.init(frame: .zero) }
}
extension NSControl {
    public enum ImagePosition: UInt, Sendable { case noImage = 0, imageOnly, imageLeft, imageRight, imageBelow, imageAbove, imageOverlaps, imageLeading, imageTrailing }
    public struct StateValue: RawRepresentable, Hashable, Sendable { public var rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
        public static let on = StateValue(rawValue: 1), off = StateValue(rawValue: 0), mixed = StateValue(rawValue: -1) }
    public enum ControlSize: UInt, Sendable { case regular = 0, small, mini, large }
}
@MainActor @preconcurrency
open class NSStatusBarButton: NSButton {
    open var appearsDisabled: Bool { get { false } set {} }
}
@MainActor @preconcurrency
open class NSTextField: NSControl {
    public convenience init(labelWithString stringValue: String) { self.init(frame: .zero) }
    public convenience init(string stringValue: String) { self.init(frame: .zero) }
    open var placeholderString: String? { get { nil } set {} }
    open var textColor: NSColor? { get { nil } set {} }
    open var isEditable: Bool { get { true } set {} }
}

@MainActor @preconcurrency
open class NSViewController: NSResponder {
    public override init() { super.init() }
    public init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) { super.init() }
    public required init?(coder: NSCoder) { super.init() }
    open var view: NSView { get { fatalError() } set {} }
    open var title: String? { get { nil } set {} }
    open var preferredContentSize: NSSize { get { .zero } set {} }
    open func loadView() {}
    open func viewDidLoad() {}
    open func viewWillAppear() {}
    open func viewDidAppear() {}
    open func viewWillDisappear() {}
    open func viewDidDisappear() {}
    open func viewDidLayout() {}
}

@MainActor @preconcurrency
open class NSWindowController: NSResponder {
    public init(window: NSWindow?) { super.init() }
    public required init?(coder: NSCoder) { super.init() }
    open var window: NSWindow? { get { nil } set {} }
    open var contentViewController: NSViewController? { get { nil } set {} }
    open func showWindow(_ sender: Any?) {}
    open func close() {}
}

@MainActor @preconcurrency
open class NSWindow: NSResponder, NSAppearanceCustomization, NSUserInterfaceItemIdentification {
    public struct StyleMask: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let borderless = StyleMask([])
        public static let titled = StyleMask(rawValue: 1), closable = StyleMask(rawValue: 2), miniaturizable = StyleMask(rawValue: 4), resizable = StyleMask(rawValue: 8)
        public static let utilityWindow = StyleMask(rawValue: 16), docModalWindow = StyleMask(rawValue: 64), nonactivatingPanel = StyleMask(rawValue: 128)
        public static let unifiedTitleAndToolbar = StyleMask(rawValue: 4096), hudWindow = StyleMask(rawValue: 8192), fullScreen = StyleMask(rawValue: 16384), fullSizeContentView = StyleMask(rawValue: 32768) }
    public enum BackingStoreType: UInt, Sendable { case retained = 0, nonretained = 1, buffered = 2 }
    public struct Level: RawRepresentable, Hashable, Comparable, Sendable {
        public var rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public init(_ rawValue: Int) { self.rawValue = rawValue }
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
        public static let normal = Level(0), floating = Level(3), submenu = Level(3), tornOffMenu = Level(3), modalPanel = Level(8), mainMenu = Level(24), statusBar = Level(25), popUpMenu = Level(101), screenSaver = Level(1000)
    }
    public struct CollectionBehavior: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let `default` = CollectionBehavior([])
        public static let canJoinAllSpaces = CollectionBehavior(rawValue: 1 << 0), moveToActiveSpace = CollectionBehavior(rawValue: 1 << 1), managed = CollectionBehavior(rawValue: 1 << 2), transient = CollectionBehavior(rawValue: 1 << 3), stationary = CollectionBehavior(rawValue: 1 << 4)
        public static let participatesInCycle = CollectionBehavior(rawValue: 1 << 5), ignoresCycle = CollectionBehavior(rawValue: 1 << 6), fullScreenPrimary = CollectionBehavior(rawValue: 1 << 7), fullScreenAuxiliary = CollectionBehavior(rawValue: 1 << 8), fullScreenNone = CollectionBehavior(rawValue: 1 << 9)
        public static let fullScreenAllowsTiling = CollectionBehavior(rawValue: 1 << 11), fullScreenDisallowsTiling = CollectionBehavior(rawValue: 1 << 12), primary = CollectionBehavior(rawValue: 1 << 16), auxiliary = CollectionBehavior(rawValue: 1 << 17), canJoinAllApplications = CollectionBehavior(rawValue: 1 << 18) }
    public enum AnimationBehavior: Int, Sendable { case `default` = 0, none = 2, documentWindow = 3, utilityWindow = 4, alertPanel = 5 }
    public enum TitleVisibility: Int, Sendable { case visible = 0, hidden = 1 }
    public enum ButtonType: UInt, Sendable { case closeButton, miniaturizeButton, zoomButton, toolbarButton, documentIconButton, documentVersionsButton }
    public enum OrderingMode: Int, Sendable { case above = 1, below = -1, out = 0 }
    public enum ToolbarStyle: Int, Sendable { case automatic, expanded, preference, unified, unifiedCompact }

    nonisolated public static let didBecomeKeyNotification = Notification.Name("NSWindowDidBecomeKeyNotification")
    nonisolated public static let didResignKeyNotification = Notification.Name("NSWindowDidResignKeyNotification")
    nonisolated public static let willCloseNotification = Notification.Name("NSWindowWillCloseNotification")
    nonisolated public static let didMoveNotification = Notification.Name("NSWindowDidMoveNotification")
    nonisolated public static let didResizeNotification = Notification.Name("NSWindowDidResizeNotification")
    nonisolated public static let didChangeScreenNotification = Notification.Name("NSWindowDidChangeScreenNotification")
    nonisolated public static let didChangeOcclusionStateNotification = Notification.Name("NSWindowDidChangeOcclusionStateNotification")

    public init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) { super.init() }
    public init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool, screen: NSScreen?) { super.init() }
    public convenience init(contentViewController: NSViewController) { self.init(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false) }
    public required init?(coder: NSCoder) { super.init() }

    open var identifier: NSUserInterfaceItemIdentifier? { get { nil } set {} }
    open var title: String { get { "" } set {} }
    open var subtitle: String { get { "" } set {} }
    open var titleVisibility: TitleVisibility { get { .visible } set {} }
    open var titlebarAppearsTransparent: Bool { get { false } set {} }
    open var toolbarStyle: ToolbarStyle { get { .automatic } set {} }
    open var delegate: NSWindowDelegate? { get { nil } set {} }
    open var contentView: NSView? { get { nil } set {} }
    open var contentViewController: NSViewController? { get { nil } set {} }
    open var windowController: NSWindowController? { get { nil } set {} }
    open var styleMask: StyleMask { get { [] } set {} }
    open var frame: NSRect { .zero }
    open var level: Level { get { .normal } set {} }
    open var collectionBehavior: CollectionBehavior { get { [] } set {} }
    open var animationBehavior: AnimationBehavior { get { .default } set {} }
    open var isOpaque: Bool { get { true } set {} }
    open var backgroundColor: NSColor! { get { nil } set {} }
    open var hasShadow: Bool { get { true } set {} }
    open var alphaValue: CGFloat { get { 1 } set {} }
    open var ignoresMouseEvents: Bool { get { false } set {} }
    open var acceptsMouseMovedEvents: Bool { get { false } set {} }
    open var isMovable: Bool { get { true } set {} }
    open var isMovableByWindowBackground: Bool { get { false } set {} }
    open var isReleasedWhenClosed: Bool { get { true } set {} }
    open var hidesOnDeactivate: Bool { get { false } set {} }
    open var canHide: Bool { get { true } set {} }
    open var isExcludedFromWindowsMenu: Bool { get { false } set {} }
    open var minSize: NSSize { get { .zero } set {} }
    open var maxSize: NSSize { get { .zero } set {} }
    open var contentMinSize: NSSize { get { .zero } set {} }
    open var isVisible: Bool { false }
    open var isKeyWindow: Bool { false }
    open var isMainWindow: Bool { false }
    open var isMiniaturized: Bool { false }
    open var canBecomeKey: Bool { true }
    open var canBecomeMain: Bool { true }
    open var screen: NSScreen? { nil }
    open var backingScaleFactor: CGFloat { 2 }
    open var windowNumber: Int { 0 }
    open var occlusionState: NSWindow.OcclusionState { [] }
    open var appearance: NSAppearance? { get { nil } set {} }
    open var effectiveAppearance: NSAppearance { fatalError() }
    open var sheetParent: NSWindow? { nil }
    open var attachedSheet: NSWindow? { nil }
    open var parent: NSWindow? { get { nil } set {} }
    open var tabbingMode: NSWindow.TabbingMode { get { .automatic } set {} }
    public struct OcclusionState: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let visible = OcclusionState(rawValue: 2) }
    public enum TabbingMode: Int, Sendable { case automatic, preferred, disallowed }
    open func makeKeyAndOrderFront(_ sender: Any?) {}
    open func makeKey() {}
    open func makeMain() {}
    open func orderFront(_ sender: Any?) {}
    open func orderFrontRegardless() {}
    open func orderBack(_ sender: Any?) {}
    open func orderOut(_ sender: Any?) {}
    open func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {}
    open func close() {}
    open func performClose(_ sender: Any?) {}
    open func miniaturize(_ sender: Any?) {}
    open func deminiaturize(_ sender: Any?) {}
    open func center() {}
    open func setFrame(_ frameRect: NSRect, display flag: Bool) {}
    open func setFrame(_ frameRect: NSRect, display displayFlag: Bool, animate animateFlag: Bool) {}
    open func setFrameOrigin(_ point: NSPoint) {}
    open func setContentSize(_ size: NSSize) {}
    @discardableResult open func setFrameAutosaveName(_ name: String) -> Bool { true }
    open func contentRect(forFrameRect frameRect: NSRect) -> NSRect { frameRect }
    open func frameRect(forContentRect contentRect: NSRect) -> NSRect { contentRect }
    open func convertPoint(fromScreen point: NSPoint) -> NSPoint { point }
    open func convertPoint(toScreen point: NSPoint) -> NSPoint { point }
    open func convertToScreen(_ rect: NSRect) -> NSRect { rect }
    open func convertFromScreen(_ rect: NSRect) -> NSRect { rect }
    open func standardWindowButton(_ b: NSWindow.ButtonType) -> NSButton? { nil }
    open func addChildWindow(_ childWin: NSWindow, ordered place: NSWindow.OrderingMode) {}
    open func removeChildWindow(_ childWin: NSWindow) {}
    open func beginSheet(_ sheetWindow: NSWindow, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil) {}
    open func endSheet(_ sheetWindow: NSWindow) {}
    open func invalidateShadow() {}
    @discardableResult open func makeFirstResponder(_ responder: NSResponder?) -> Bool { true }
    open var firstResponder: NSResponder? { nil }
    open func setAccessibilityTitle(_ title: String?) {}
}
public protocol NSUserInterfaceItemIdentification: NSObjectProtocol { var identifier: NSUserInterfaceItemIdentifier? { get set } }

@MainActor @preconcurrency
open class NSPanel: NSWindow {
    open var isFloatingPanel: Bool { get { false } set {} }
    open var becomesKeyOnlyIfNeeded: Bool { get { false } set {} }
    open var worksWhenModal: Bool { get { false } set {} }
}

@MainActor @preconcurrency
public protocol NSWindowDelegate: NSObjectProtocol {
    func windowShouldClose(_ sender: NSWindow) -> Bool
    func windowWillClose(_ notification: Notification)
    func windowDidBecomeKey(_ notification: Notification)
    func windowDidResignKey(_ notification: Notification)
    func windowDidResize(_ notification: Notification)
    func windowDidMove(_ notification: Notification)
    func windowDidChangeScreen(_ notification: Notification)
    func windowDidChangeOcclusionState(_ notification: Notification)
}
extension NSWindowDelegate {
    public func windowShouldClose(_ sender: NSWindow) -> Bool { true }
    public func windowWillClose(_ notification: Notification) {}
    public func windowDidBecomeKey(_ notification: Notification) {}
    public func windowDidResignKey(_ notification: Notification) {}
    public func windowDidResize(_ notification: Notification) {}
    public func windowDidMove(_ notification: Notification) {}
    public func windowDidChangeScreen(_ notification: Notification) {}
    public func windowDidChangeOcclusionState(_ notification: Notification) {}
}

@MainActor @preconcurrency
open class NSScreen: NSObject {
    open class var screens: [NSScreen] { [] }
    open class var main: NSScreen? { nil }
    open class var deepest: NSScreen? { nil }
    open var frame: NSRect { .zero }
    open var visibleFrame: NSRect { .zero }
    open var backingScaleFactor: CGFloat { 2 }
    open var localizedName: String { "" }
    open var deviceDescription: [NSDeviceDescriptionKey: Any] { [:] }
    open var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }
    open var auxiliaryTopLeftArea: NSRect? { nil }
    open var auxiliaryTopRightArea: NSRect? { nil }
    open var maximumFramesPerSecond: Int { 60 }
    open class var screensHaveSeparateSpaces: Bool { true }
}

@MainActor @preconcurrency
open class NSApplication: NSResponder {
    public enum ActivationPolicy: Int, Sendable { case regular = 0, accessory = 1, prohibited = 2 }
    public struct ActivationOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let activateAllWindows = ActivationOptions(rawValue: 1)
        @available(macOS, deprecated: 14.0) public static let activateIgnoringOtherApps = ActivationOptions(rawValue: 2) }
    public struct ModalResponse: RawRepresentable, Hashable, Sendable { public var rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
        public static let OK = ModalResponse(rawValue: 1), cancel = ModalResponse(rawValue: 0), `continue` = ModalResponse(rawValue: -1002), stop = ModalResponse(rawValue: -1000), abort = ModalResponse(rawValue: -1001)
        public static let alertFirstButtonReturn = ModalResponse(rawValue: 1000), alertSecondButtonReturn = ModalResponse(rawValue: 1001), alertThirdButtonReturn = ModalResponse(rawValue: 1002) }
    public enum TerminateReply: UInt, Sendable { case terminateCancel = 0, terminateNow = 1, terminateLater = 2 }
    public struct PresentationOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let autoHideDock = PresentationOptions(rawValue: 1 << 0), hideDock = PresentationOptions(rawValue: 1 << 1), autoHideMenuBar = PresentationOptions(rawValue: 1 << 2), hideMenuBar = PresentationOptions(rawValue: 1 << 3), fullScreen = PresentationOptions(rawValue: 1 << 10) }

    nonisolated public static let didBecomeActiveNotification = Notification.Name("NSApplicationDidBecomeActiveNotification")
    nonisolated public static let didResignActiveNotification = Notification.Name("NSApplicationDidResignActiveNotification")
    nonisolated public static let didFinishLaunchingNotification = Notification.Name("NSApplicationDidFinishLaunchingNotification")
    nonisolated public static let willTerminateNotification = Notification.Name("NSApplicationWillTerminateNotification")
    nonisolated public static let didChangeScreenParametersNotification = Notification.Name("NSApplicationDidChangeScreenParametersNotification")
    nonisolated public static let didHideNotification = Notification.Name("NSApplicationDidHideNotification")
    nonisolated public static let didUnhideNotification = Notification.Name("NSApplicationDidUnhideNotification")

    open class var shared: NSApplication { fatalError() }
    open var delegate: NSApplicationDelegate? { get { nil } set {} }
    open var isActive: Bool { false }
    open var isHidden: Bool { false }
    open var windows: [NSWindow] { [] }
    open var keyWindow: NSWindow? { nil }
    open var mainWindow: NSWindow? { nil }
    open var mainMenu: NSMenu? { get { nil } set {} }
    open var appearance: NSAppearance? { get { nil } set {} }
    open var effectiveAppearance: NSAppearance { fatalError() }
    open var applicationIconImage: NSImage! { get { nil } set {} }
    open var presentationOptions: PresentationOptions { get { [] } set {} }
    open var currentEvent: NSEvent? { nil }
    open var dockTile: NSDockTile { fatalError() }
    open func run() {}
    open func stop(_ sender: Any?) {}
    open func terminate(_ sender: Any?) {}
    open func reply(toApplicationShouldTerminate shouldTerminate: Bool) {}
    open func activationPolicy() -> ActivationPolicy { .regular }
    @discardableResult open func setActivationPolicy(_ activationPolicy: ActivationPolicy) -> Bool { true }
    @available(macOS, deprecated: 14.0, message: "Use activate() instead")
    open func activate(ignoringOtherApps flag: Bool) {}
    open func activate() {}
    open func yieldActivation(to application: NSRunningApplication) {}
    open func hide(_ sender: Any?) {}
    open func unhide(_ sender: Any?) {}
    @discardableResult open func runModal(for window: NSWindow) -> ModalResponse { .OK }
    open func stopModal() {}
    open func abortModal() {}
    @discardableResult open func requestUserAttention(_ requestType: NSApplication.RequestUserAttentionType) -> Int { 0 }
    open func orderFrontStandardAboutPanel(_ sender: Any?) {}
    @discardableResult open func sendAction(_ action: Selector, to target: Any?, from sender: Any?) -> Bool { false }
    public enum RequestUserAttentionType: UInt, Sendable { case criticalRequest = 0, informationalRequest = 10 }
}
@MainActor @preconcurrency public var NSApp: NSApplication! { NSApplication.shared }

@MainActor @preconcurrency
open class NSDockTile: NSObject {
    open var badgeLabel: String? { get { nil } set {} }
    open var contentView: NSView? { get { nil } set {} }
    open func display() {}
}

@MainActor @preconcurrency
public protocol NSApplicationDelegate: NSObjectProtocol {
    func applicationWillFinishLaunching(_ notification: Notification)
    func applicationDidFinishLaunching(_ notification: Notification)
    func applicationWillTerminate(_ notification: Notification)
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
    func applicationDidBecomeActive(_ notification: Notification)
    func applicationDidResignActive(_ notification: Notification)
    func applicationDidChangeScreenParameters(_ notification: Notification)
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool
    func application(_ application: NSApplication, open urls: [URL])
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu?
}
extension NSApplicationDelegate {
    public func applicationWillFinishLaunching(_ notification: Notification) {}
    public func applicationDidFinishLaunching(_ notification: Notification) {}
    public func applicationWillTerminate(_ notification: Notification) {}
    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { .terminateNow }
    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { true }
    public func applicationDidBecomeActive(_ notification: Notification) {}
    public func applicationDidResignActive(_ notification: Notification) {}
    public func applicationDidChangeScreenParameters(_ notification: Notification) {}
    public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { false }
    public func application(_ application: NSApplication, open urls: [URL]) {}
    public func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { nil }
}

// MARK: Events

open class NSEvent: NSObject, NSCopying, NSCoding, @unchecked Sendable {
    public enum EventType: UInt, Sendable {
        case leftMouseDown = 1, leftMouseUp = 2, rightMouseDown = 3, rightMouseUp = 4, mouseMoved = 5, leftMouseDragged = 6, rightMouseDragged = 7
        case mouseEntered = 8, mouseExited = 9, keyDown = 10, keyUp = 11, flagsChanged = 12, appKitDefined = 13, systemDefined = 14, applicationDefined = 15
        case periodic = 16, cursorUpdate = 17, scrollWheel = 22, tabletPoint = 23, tabletProximity = 24, otherMouseDown = 25, otherMouseUp = 26, otherMouseDragged = 27
        case gesture = 29, magnify = 30, swipe = 31, rotate = 18, beginGesture = 19, endGesture = 20, smartMagnify = 32, quickLook = 33, pressure = 34
    }
    public struct EventTypeMask: OptionSet, Sendable { public let rawValue: UInt64; public init(rawValue: UInt64) { self.rawValue = rawValue }
        public static let leftMouseDown = EventTypeMask(rawValue: 1 << 1), leftMouseUp = EventTypeMask(rawValue: 1 << 2), rightMouseDown = EventTypeMask(rawValue: 1 << 3), rightMouseUp = EventTypeMask(rawValue: 1 << 4)
        public static let mouseMoved = EventTypeMask(rawValue: 1 << 5), leftMouseDragged = EventTypeMask(rawValue: 1 << 6), rightMouseDragged = EventTypeMask(rawValue: 1 << 7)
        public static let mouseEntered = EventTypeMask(rawValue: 1 << 8), mouseExited = EventTypeMask(rawValue: 1 << 9), keyDown = EventTypeMask(rawValue: 1 << 10), keyUp = EventTypeMask(rawValue: 1 << 11), flagsChanged = EventTypeMask(rawValue: 1 << 12)
        public static let scrollWheel = EventTypeMask(rawValue: 1 << 22), otherMouseDown = EventTypeMask(rawValue: 1 << 25), otherMouseUp = EventTypeMask(rawValue: 1 << 26), otherMouseDragged = EventTypeMask(rawValue: 1 << 27)
        public static let any = EventTypeMask(rawValue: .max) }
    public struct ModifierFlags: OptionSet, Hashable, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let capsLock = ModifierFlags(rawValue: 1 << 16), shift = ModifierFlags(rawValue: 1 << 17), control = ModifierFlags(rawValue: 1 << 18), option = ModifierFlags(rawValue: 1 << 19)
        public static let command = ModifierFlags(rawValue: 1 << 20), numericPad = ModifierFlags(rawValue: 1 << 21), help = ModifierFlags(rawValue: 1 << 22), function = ModifierFlags(rawValue: 1 << 23)
        public static let deviceIndependentFlagsMask = ModifierFlags(rawValue: 0xffff0000) }
    public override init() {}
    public required init?(coder: NSCoder) {}
    public func encode(with coder: NSCoder) {}
    open func copy(with zone: NSZone? = nil) -> Any { self }
    open var type: EventType { .mouseMoved }
    open var modifierFlags: ModifierFlags { [] }
    open var timestamp: TimeInterval { 0 }
    open var window: NSWindow? { nil }
    open var windowNumber: Int { 0 }
    open var locationInWindow: NSPoint { .zero }
    open var clickCount: Int { 1 }
    open var buttonNumber: Int { 0 }
    open var keyCode: UInt16 { 0 }
    open var characters: String? { nil }
    open var charactersIgnoringModifiers: String? { nil }
    open var isARepeat: Bool { false }
    open var deltaX: CGFloat { 0 }
    open var deltaY: CGFloat { 0 }
    open var scrollingDeltaX: CGFloat { 0 }
    open var scrollingDeltaY: CGFloat { 0 }
    open var hasPreciseScrollingDeltas: Bool { false }
    open var cgEvent: CGEvent? { nil }
    open class var mouseLocation: NSPoint { .zero }
    open class var modifierFlags: ModifierFlags { [] }
    open class var pressedMouseButtons: Int { 0 }
    open class func addGlobalMonitorForEvents(matching mask: NSEvent.EventTypeMask, handler block: @escaping (NSEvent) -> Void) -> Any? { nil }
    open class func addLocalMonitorForEvents(matching mask: NSEvent.EventTypeMask, handler block: @escaping (NSEvent) -> NSEvent?) -> Any? { nil }
    open class func removeMonitor(_ eventMonitor: Any) {}
}

// MARK: Menus and status items

@MainActor @preconcurrency
open class NSMenu: NSObject, NSCopying, NSCoding {
    public static let didBeginTrackingNotification = Notification.Name("NSMenuDidBeginTrackingNotification")
    public static let didEndTrackingNotification = Notification.Name("NSMenuDidEndTrackingNotification")
    public init(title: String) {}
    public override convenience init() { self.init(title: "") }
    public required init(coder: NSCoder) {}
    nonisolated public func encode(with coder: NSCoder) {}
    nonisolated open func copy(with zone: NSZone? = nil) -> Any { self }
    open var title: String { get { "" } set {} }
    open var items: [NSMenuItem] { get { [] } set {} }
    open var numberOfItems: Int { 0 }
    open var delegate: NSMenuDelegate? { get { nil } set {} }
    open var autoenablesItems: Bool { get { true } set {} }
    open var minimumWidth: CGFloat { get { 0 } set {} }
    open func addItem(_ newItem: NSMenuItem) {}
    @discardableResult open func addItem(withTitle string: String, action selector: Selector?, keyEquivalent charCode: String) -> NSMenuItem { NSMenuItem() }
    open func insertItem(_ newItem: NSMenuItem, at index: Int) {}
    open func removeItem(_ item: NSMenuItem) {}
    open func removeItem(at index: Int) {}
    open func removeAllItems() {}
    open func item(withTitle title: String) -> NSMenuItem? { nil }
    open func item(at index: Int) -> NSMenuItem? { nil }
    @discardableResult open func popUp(positioning item: NSMenuItem?, at location: NSPoint, in view: NSView?) -> Bool { false }
    open func cancelTracking() {}
    open func update() {}
}

@MainActor @preconcurrency
public protocol NSMenuDelegate: NSObjectProtocol {
    func menuNeedsUpdate(_ menu: NSMenu)
    func menuWillOpen(_ menu: NSMenu)
    func menuDidClose(_ menu: NSMenu)
}
extension NSMenuDelegate {
    public func menuNeedsUpdate(_ menu: NSMenu) {}
    public func menuWillOpen(_ menu: NSMenu) {}
    public func menuDidClose(_ menu: NSMenu) {}
}

@MainActor @preconcurrency
open class NSMenuItem: NSObject, NSCopying, NSCoding {
    public override init() {}
    public init(title string: String, action selector: Selector?, keyEquivalent charCode: String) {}
    public required init(coder: NSCoder) {}
    nonisolated public func encode(with coder: NSCoder) {}
    nonisolated open func copy(with zone: NSZone? = nil) -> Any { self }
    open class func separator() -> NSMenuItem { NSMenuItem() }
    open class func sectionHeader(title: String) -> NSMenuItem { NSMenuItem() }
    open var title: String { get { "" } set {} }
    open var attributedTitle: NSAttributedString? { get { nil } set {} }
    open var image: NSImage? { get { nil } set {} }
    open var target: AnyObject? { get { nil } set {} }
    open var action: Selector? { get { nil } set {} }
    open var tag: Int { get { 0 } set {} }
    open var state: NSControl.StateValue { get { .off } set {} }
    open var isEnabled: Bool { get { true } set {} }
    open var isHidden: Bool { get { false } set {} }
    open var isSeparatorItem: Bool { false }
    open var submenu: NSMenu? { get { nil } set {} }
    open var keyEquivalent: String { get { "" } set {} }
    open var keyEquivalentModifierMask: NSEvent.ModifierFlags { get { [] } set {} }
    open var representedObject: Any? { get { nil } set {} }
    open var toolTip: String? { get { nil } set {} }
    open var indentationLevel: Int { get { 0 } set {} }
    open var menu: NSMenu? { nil }
}

@MainActor @preconcurrency
open class NSStatusBar: NSObject {
    open class var system: NSStatusBar { NSStatusBar() }
    open func statusItem(withLength length: CGFloat) -> NSStatusItem { NSStatusItem() }
    open func removeStatusItem(_ item: NSStatusItem) {}
    open var thickness: CGFloat { 22 }
}
@MainActor @preconcurrency
open class NSStatusItem: NSObject {
    nonisolated public static let squareLength: CGFloat = -2
    nonisolated public static let variableLength: CGFloat = -1
    open var statusBar: NSStatusBar? { nil }
    open var length: CGFloat { get { 0 } set {} }
    open var menu: NSMenu? { get { nil } set {} }
    open var button: NSStatusBarButton? { nil }
    open var isVisible: Bool { get { true } set {} }
    open var autosaveName: String! { get { nil } set {} }
    public struct Behavior: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let removalAllowed = Behavior(rawValue: 2), terminationOnRemoval = Behavior(rawValue: 4) }
    open var behavior: Behavior { get { [] } set {} }
}

// MARK: Panels and alerts

@MainActor @preconcurrency
open class NSSavePanel: NSPanel {
    public convenience init() { self.init(contentRect: .zero, styleMask: [], backing: .buffered, defer: false) }
    open var url: URL? { nil }
    open var directoryURL: URL? { get { nil } set {} }
    open var allowedContentTypes: [UTType] { get { [] } set {} }
    @available(macOS, deprecated: 12.0) open var allowedFileTypes: [String]? { get { nil } set {} }
    open var allowsOtherFileTypes: Bool { get { false } set {} }
    open var nameFieldStringValue: String { get { "" } set {} }
    open var nameFieldLabel: String! { get { nil } set {} }
    open var message: String! { get { nil } set {} }
    open var prompt: String! { get { nil } set {} }
    open var canCreateDirectories: Bool { get { true } set {} }
    open var showsHiddenFiles: Bool { get { false } set {} }
    open var isExtensionHidden: Bool { get { false } set {} }
    open var canSelectHiddenExtension: Bool { get { false } set {} }
    @discardableResult open func runModal() -> NSApplication.ModalResponse { .OK }
    open func begin(completionHandler handler: @escaping (NSApplication.ModalResponse) -> Void) {}
    open func beginSheetModal(for window: NSWindow, completionHandler handler: @escaping (NSApplication.ModalResponse) -> Void) {}
}
@MainActor @preconcurrency
open class NSOpenPanel: NSSavePanel {
    open var urls: [URL] { [] }
    open var canChooseFiles: Bool { get { true } set {} }
    open var canChooseDirectories: Bool { get { false } set {} }
    open var allowsMultipleSelection: Bool { get { false } set {} }
    open var resolvesAliases: Bool { get { true } set {} }
    open var canDownloadUbiquitousContents: Bool { get { true } set {} }
    open var treatsFilePackagesAsDirectories: Bool { get { false } set {} }
}

@MainActor @preconcurrency
open class NSAlert: NSObject {
    public enum Style: UInt, Sendable { case warning = 0, informational = 1, critical = 2 }
    public override init() {}
    public convenience init(error: Error) { self.init() }
    open var messageText: String { get { "" } set {} }
    open var informativeText: String { get { "" } set {} }
    open var alertStyle: Style { get { .warning } set {} }
    open var icon: NSImage! { get { nil } set {} }
    open var buttons: [NSButton] { [] }
    open var showsSuppressionButton: Bool { get { false } set {} }
    open var suppressionButton: NSButton? { nil }
    open var accessoryView: NSView? { get { nil } set {} }
    open var window: NSWindow { fatalError() }
    @discardableResult open func addButton(withTitle title: String) -> NSButton { fatalError() }
    @discardableResult open func runModal() -> NSApplication.ModalResponse { .alertFirstButtonReturn }
    open func beginSheetModal(for sheetWindow: NSWindow, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil) {}
}

// MARK: Pasteboard

open class NSPasteboard: NSObject, @unchecked Sendable {
    public struct PasteboardType: RawRepresentable, Hashable, Sendable {
        public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public init(_ rawValue: String) { self.rawValue = rawValue }
        public static let string = PasteboardType("public.utf8-plain-text"), fileURL = PasteboardType("public.file-url"), URL = PasteboardType("public.url")
        public static let png = PasteboardType("public.png"), tiff = PasteboardType("public.tiff"), pdf = PasteboardType("com.adobe.pdf"), html = PasteboardType("public.html"), rtf = PasteboardType("public.rtf"), color = PasteboardType("com.apple.cocoa.pasteboard.color")
    }
    public struct Name: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
        public static let general = Name(rawValue: "Apple CFPasteboard general"), drag = Name(rawValue: "Apple CFPasteboard drag") }
    open class var general: NSPasteboard { NSPasteboard() }
    public init(name: NSPasteboard.Name) {}
    public override init() {}
    open var name: Name { .general }
    open var changeCount: Int { 0 }
    open var types: [PasteboardType]? { nil }
    open var pasteboardItems: [NSPasteboardItem]? { nil }
    @discardableResult open func clearContents() -> Int { 0 }
    @discardableResult open func setString(_ string: String, forType dataType: PasteboardType) -> Bool { true }
    @discardableResult open func setData(_ data: Data?, forType dataType: PasteboardType) -> Bool { true }
    @discardableResult open func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool { true }
    open func string(forType dataType: PasteboardType) -> String? { nil }
    open func data(forType dataType: PasteboardType) -> Data? { nil }
    open func readObjects(forClasses classArray: [AnyClass], options: [NSPasteboard.ReadingOptionKey: Any]? = nil) -> [Any]? { nil }
    public struct ReadingOptionKey: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
        public static let urlReadingFileURLsOnly = ReadingOptionKey(rawValue: "NSPasteboardURLReadingFileURLsOnlyKey") }
}
open class NSPasteboardItem: NSObject, NSPasteboardWriting, @unchecked Sendable {
    open var types: [NSPasteboard.PasteboardType] { [] }
    open func string(forType type: NSPasteboard.PasteboardType) -> String? { nil }
    open func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool { true }
}
public protocol NSPasteboardWriting: NSObjectProtocol {}
public protocol NSPasteboardReading: NSObjectProtocol {}
extension NSString: NSPasteboardWriting, NSPasteboardReading {}
extension NSURL: NSPasteboardWriting, NSPasteboardReading {}
extension NSImage: NSPasteboardWriting, NSPasteboardReading {}

// MARK: Workspace and running applications

open class NSRunningApplication: NSObject, @unchecked Sendable {
    public convenience init?(processIdentifier pid: pid_t) { self.init() }
    open class var current: NSRunningApplication { NSRunningApplication() }
    open class func runningApplications(withBundleIdentifier bundleIdentifier: String) -> [NSRunningApplication] { [] }
    open var isTerminated: Bool { false }
    open var isFinishedLaunching: Bool { true }
    open var isHidden: Bool { false }
    open var isActive: Bool { false }
    open var ownsMenuBar: Bool { false }
    open var activationPolicy: NSApplication.ActivationPolicy { .regular }
    open var localizedName: String? { nil }
    open var bundleIdentifier: String? { nil }
    open var bundleURL: URL? { nil }
    open var executableURL: URL? { nil }
    open var processIdentifier: pid_t { 0 }
    open var launchDate: Date? { nil }
    open var icon: NSImage? { nil }
    open var executableArchitecture: Int { 0 }
    @discardableResult open func hide() -> Bool { true }
    @discardableResult open func unhide() -> Bool { true }
    @discardableResult open func activate(options: NSApplication.ActivationOptions = []) -> Bool { true }
    @discardableResult open func activate(from application: NSRunningApplication, options: NSApplication.ActivationOptions = []) -> Bool { true }
    @discardableResult open func terminate() -> Bool { true }
    @discardableResult open func forceTerminate() -> Bool { true }
}

open class NSWorkspace: NSObject, @unchecked Sendable {
    open class var shared: NSWorkspace { NSWorkspace() }
    open var notificationCenter: NotificationCenter { NotificationCenter.default }
    open var runningApplications: [NSRunningApplication] { [] }
    open var frontmostApplication: NSRunningApplication? { nil }
    open var menuBarOwningApplication: NSRunningApplication? { nil }
    open var accessibilityDisplayShouldReduceMotion: Bool { false }
    open var accessibilityDisplayShouldReduceTransparency: Bool { false }
    open var accessibilityDisplayShouldIncreaseContrast: Bool { false }

    @discardableResult open func open(_ url: URL) -> Bool { true }
    open func open(_ url: URL, configuration: NSWorkspace.OpenConfiguration, completionHandler: (@Sendable (NSRunningApplication?, Error?) -> Void)? = nil) {}
    open func open(_ urls: [URL], withApplicationAt applicationURL: URL, configuration: NSWorkspace.OpenConfiguration, completionHandler: (@Sendable (NSRunningApplication?, Error?) -> Void)? = nil) {}
    open func openApplication(at applicationURL: URL, configuration: NSWorkspace.OpenConfiguration, completionHandler: (@Sendable (NSRunningApplication?, Error?) -> Void)? = nil) {}
    open func open(_ url: URL, configuration: NSWorkspace.OpenConfiguration) async throws -> NSRunningApplication { fatalError() }
    open func open(_ urls: [URL], withApplicationAt applicationURL: URL, configuration: NSWorkspace.OpenConfiguration) async throws -> NSRunningApplication { fatalError() }
    open func openApplication(at applicationURL: URL, configuration: NSWorkspace.OpenConfiguration) async throws -> NSRunningApplication { fatalError() }
    open func activateFileViewerSelecting(_ fileURLs: [URL]) {}
    @discardableResult open func selectFile(_ fullPath: String?, inFileViewerRootedAtPath rootFullPath: String) -> Bool { true }
    open func urlForApplication(withBundleIdentifier bundleIdentifier: String) -> URL? { nil }
    open func urlForApplication(toOpen url: URL) -> URL? { nil }
    open func urlsForApplications(withBundleIdentifier bundleIdentifier: String) -> [URL] { [] }
    open func icon(forFile fullPath: String) -> NSImage { NSImage() }
    open func icon(for contentType: UTType) -> NSImage { NSImage() }
    open func icon(forFiles fullPaths: [String]) -> NSImage? { nil }
    open func isFilePackage(atPath fullPath: String) -> Bool { false }
    open func recycle(_ URLs: [URL], completionHandler handler: (@Sendable ([URL: URL], Error?) -> Void)? = nil) {}
    open func hideOtherApplications() {}
    open func desktopImageURL(for screen: NSScreen) -> URL? { nil }

    open class OpenConfiguration: NSObject, NSCopying, @unchecked Sendable {
        public override init() {}
        open func copy(with zone: NSZone? = nil) -> Any { self }
        open var promptsUserIfNeeded: Bool = true
        open var addsToRecentItems: Bool = true
        open var activates: Bool = true
        open var hides: Bool = false
        open var hidesOthers: Bool = false
        open var isForPrinting: Bool = false
        open var createsNewApplicationInstance: Bool = false
        open var allowsRunningApplicationSubstitution: Bool = true
        open var arguments: [String] = []
        open var environment: [String: String] = [:]
        open var appleEvent: NSAppleEventDescriptor? = nil
        open var requiresUniversalLinks: Bool = false
    }

    public static let willLaunchApplicationNotification = Notification.Name("NSWorkspaceWillLaunchApplicationNotification")
    public static let didLaunchApplicationNotification = Notification.Name("NSWorkspaceDidLaunchApplicationNotification")
    public static let didTerminateApplicationNotification = Notification.Name("NSWorkspaceDidTerminateApplicationNotification")
    public static let didActivateApplicationNotification = Notification.Name("NSWorkspaceDidActivateApplicationNotification")
    public static let didDeactivateApplicationNotification = Notification.Name("NSWorkspaceDidDeactivateApplicationNotification")
    public static let didHideApplicationNotification = Notification.Name("NSWorkspaceDidHideApplicationNotification")
    public static let didUnhideApplicationNotification = Notification.Name("NSWorkspaceDidUnhideApplicationNotification")
    public static let activeSpaceDidChangeNotification = Notification.Name("NSWorkspaceActiveSpaceDidChangeNotification")
    public static let didWakeNotification = Notification.Name("NSWorkspaceDidWakeNotification")
    public static let willSleepNotification = Notification.Name("NSWorkspaceWillSleepNotification")
    public static let screensDidSleepNotification = Notification.Name("NSWorkspaceScreensDidSleepNotification")
    public static let screensDidWakeNotification = Notification.Name("NSWorkspaceScreensDidWakeNotification")
    public static let sessionDidBecomeActiveNotification = Notification.Name("NSWorkspaceSessionDidBecomeActiveNotification")
    public static let sessionDidResignActiveNotification = Notification.Name("NSWorkspaceSessionDidResignActiveNotification")
    public static let applicationUserInfoKey = "NSWorkspaceApplicationKey"
    public static let accessibilityDisplayOptionsDidChangeNotification = Notification.Name("NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification")
}

// MARK: Misc

@MainActor @preconcurrency
open class NSCursor: NSObject {
    open class var arrow: NSCursor { NSCursor() }
    open class var pointingHand: NSCursor { NSCursor() }
    open class var openHand: NSCursor { NSCursor() }
    open class var closedHand: NSCursor { NSCursor() }
    open class var iBeam: NSCursor { NSCursor() }
    open class var operationNotAllowed: NSCursor { NSCursor() }
    open func push() {}
    open func pop() {}
    open class func pop() {}
    open func set() {}
    open class func hide() {}
    open class func unhide() {}
}

@MainActor @preconcurrency
open class NSHapticFeedbackManager: NSObject {
    open class var defaultPerformer: NSHapticFeedbackPerformer { fatalError() }
    public enum FeedbackPattern: Int, Sendable { case generic = 0, alignment = 1, levelChange = 2 }
    public enum PerformanceTime: UInt, Sendable { case `default` = 0, now = 1, drawCompleted = 2 }
}
@MainActor @preconcurrency
public protocol NSHapticFeedbackPerformer: NSObjectProtocol {
    func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern, performanceTime: NSHapticFeedbackManager.PerformanceTime)
}

public enum NSSound {}

extension NSImage: NSItemProviderWriting, NSItemProviderReading {}
