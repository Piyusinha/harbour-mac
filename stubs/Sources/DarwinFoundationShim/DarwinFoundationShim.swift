// STUB (Linux type-check only). What `import Foundation` gives you on macOS but
// swift-corelibs-foundation does not: CoreFoundation types, the CGGeometry/CGAffineTransform
// parts of CoreGraphics that Foundation re-exports, MacTypes, and the macOS-only Foundation
// classes Harbor uses. scripts/stub-typecheck.sh imports this module implicitly into every file
// (`-import-module`), like Foundation's implicit re-exports on macOS.
//
// CF types are modelled as typealiases of their toll-free-bridged NS classes so that
// `"x" as CFString`, `dict as CFDictionary` and `cf as String` type-check as on macOS.
@_exported import Foundation
@_exported import MacTypes
// On macOS URLSession & co. are in Foundation itself.
@_exported import FoundationNetworking
import Dispatch

// MARK: CoreFoundation

public typealias CFTypeRef = AnyObject
public typealias CFTypeID = UInt
public typealias CFIndex = Int
public typealias CFOptionFlags = UInt
public typealias CFHashCode = UInt
public typealias CFTimeInterval = Double
public typealias CFAbsoluteTime = CFTimeInterval
public typealias CFString = NSString
public typealias CFMutableString = NSMutableString
public typealias CFArray = NSArray
public typealias CFMutableArray = NSMutableArray
public typealias CFDictionary = NSDictionary
public typealias CFMutableDictionary = NSMutableDictionary
public typealias CFNumber = NSNumber
public typealias CFBoolean = NSNumber
public typealias CFURL = NSURL
public typealias CFData = NSData
public typealias CFDate = NSDate
public typealias CFError = NSError
public typealias CFPropertyList = CFTypeRef
public typealias CFRunLoop = RunLoop
public typealias CFStringEncoding = UInt32
public final class CFAllocator { public init() {} }
public final class CFUUID { public init() {} }
public final class CFBundle { public init() {} }
public final class CFRunLoopSource { public init() {} }
public final class CFMachPort { public init() {} }

public struct CFRange { public var location: CFIndex; public var length: CFIndex
    public init() { location = 0; length = 0 }
    public init(location: CFIndex, length: CFIndex) { self.location = location; self.length = length } }
public func CFRangeMake(_ loc: CFIndex, _ len: CFIndex) -> CFRange { CFRange(location: loc, length: len) }

public let kCFBooleanTrue: CFBoolean! = NSNumber(value: true)
public let kCFBooleanFalse: CFBoolean! = NSNumber(value: false)
public let kCFAllocatorDefault: CFAllocator! = CFAllocator()
public let kCFAllocatorSystemDefault: CFAllocator! = CFAllocator()
public let kCFAllocatorMalloc: CFAllocator! = CFAllocator()
public let kCFAllocatorNull: CFAllocator! = CFAllocator()
public let kCFNotFound: CFIndex = -1
public let kCFPreferencesCurrentApplication: CFString = "kCFPreferencesCurrentApplication"
public let kCFPreferencesAnyApplication: CFString = "kCFPreferencesAnyApplication"
public let kCFPreferencesCurrentUser: CFString = "kCFPreferencesCurrentUser"
public let kCFPreferencesAnyHost: CFString = "kCFPreferencesAnyHost"
public let kCFPreferencesCurrentHost: CFString = "kCFPreferencesCurrentHost"
public var kCFStringEncodingUTF8: CFStringEncoding { 0x08000100 }

public func CFGetTypeID(_ cf: CFTypeRef!) -> CFTypeID { 0 }
public func CFStringGetTypeID() -> CFTypeID { 1 }
public func CFNumberGetTypeID() -> CFTypeID { 2 }
public func CFBooleanGetTypeID() -> CFTypeID { 3 }
public func CFArrayGetTypeID() -> CFTypeID { 4 }
public func CFDictionaryGetTypeID() -> CFTypeID { 5 }
public func CFRetain(_ cf: CFTypeRef!) -> CFTypeRef! { cf }
public func CFRelease(_ cf: CFTypeRef!) {}
public func CFEqual(_ cf1: CFTypeRef!, _ cf2: CFTypeRef!) -> Bool { false }
public func CFHash(_ cf: CFTypeRef!) -> CFHashCode { 0 }
public func CFCopyDescription(_ cf: CFTypeRef!) -> CFString! { "" }
public func CFUUIDCreate(_ alloc: CFAllocator!) -> CFUUID! { CFUUID() }
public func CFUUIDCreateString(_ alloc: CFAllocator!, _ uuid: CFUUID!) -> CFString! { "" }
public func CFPreferencesCopyAppValue(_ key: CFString, _ applicationID: CFString) -> CFPropertyList? { nil }
public func CFPreferencesSetAppValue(_ key: CFString, _ value: CFPropertyList?, _ applicationID: CFString) {}
public func CFPreferencesAppSynchronize(_ applicationID: CFString) -> Bool { true }
public func CFPreferencesGetAppBooleanValue(_ key: CFString, _ applicationID: CFString, _ keyExistsAndHasValidFormat: UnsafeMutablePointer<DarwinBoolean>?) -> Bool { false }
public func CFArrayGetCount(_ theArray: CFArray!) -> CFIndex { theArray.count }
public func CFArrayGetValueAtIndex(_ theArray: CFArray!, _ idx: CFIndex) -> UnsafeRawPointer! { nil }
public func CFStringCreateWithCString(_ alloc: CFAllocator!, _ cStr: UnsafePointer<CChar>!, _ encoding: CFStringEncoding) -> CFString! { "" }
public func CFRunLoopGetMain() -> CFRunLoop! { RunLoop.main }
public func CFRunLoopGetCurrent() -> CFRunLoop! { RunLoop.current }

/// Darwin's `DarwinBoolean` (Swift's import of MacTypes `Boolean` in some APIs).
public struct DarwinBoolean: ExpressibleByBooleanLiteral {
    public var boolValue: Bool
    public init(_ value: Bool) { boolValue = value }
    public init(booleanLiteral value: Bool) { boolValue = value }
}

// MARK: CoreGraphics geometry visible through Foundation (CGGeometry.h, CGAffineTransform.h)

public struct CGVector: Equatable, Hashable, Codable, Sendable {
    public var dx: CGFloat
    public var dy: CGFloat
    public init() { dx = 0; dy = 0 }
    public init(dx: CGFloat, dy: CGFloat) { self.dx = dx; self.dy = dy }
    public init(dx: Double, dy: Double) { self.dx = CGFloat(dx); self.dy = CGFloat(dy) }
    public init(dx: Int, dy: Int) { self.dx = CGFloat(dx); self.dy = CGFloat(dy) }
    public static var zero: CGVector { CGVector() }
}

public struct CGAffineTransform: Equatable, Sendable {
    public var a, b, c, d, tx, ty: CGFloat
    public init() { a = 1; b = 0; c = 0; d = 1; tx = 0; ty = 0 }
    public init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) { self.a = a; self.b = b; self.c = c; self.d = d; self.tx = tx; self.ty = ty }
    public init(translationX tx: CGFloat, y ty: CGFloat) { self.init(); self.tx = tx; self.ty = ty }
    public init(scaleX sx: CGFloat, y sy: CGFloat) { self.init(); a = sx; d = sy }
    public init(rotationAngle angle: CGFloat) { self.init() }
    public static var identity: CGAffineTransform { CGAffineTransform() }
    public var isIdentity: Bool { self == .identity }
    public func translatedBy(x tx: CGFloat, y ty: CGFloat) -> CGAffineTransform { self }
    public func scaledBy(x sx: CGFloat, y sy: CGFloat) -> CGAffineTransform { self }
    public func rotated(by angle: CGFloat) -> CGAffineTransform { self }
    public func inverted() -> CGAffineTransform { self }
    public func concatenating(_ t2: CGAffineTransform) -> CGAffineTransform { self }
}
extension CGPoint { public func applying(_ t: CGAffineTransform) -> CGPoint { self } }
extension CGSize { public func applying(_ t: CGAffineTransform) -> CGSize { self } }
extension CGRect {
    public func applying(_ t: CGAffineTransform) -> CGRect { self }
    public init?(dictionaryRepresentation dict: CFDictionary) { return nil }
    public var dictionaryRepresentation: CFDictionary { NSDictionary() }
}
extension CGPoint {
    public init?(dictionaryRepresentation dict: CFDictionary) { return nil }
    public var dictionaryRepresentation: CFDictionary { NSDictionary() }
}
extension CGSize {
    public init?(dictionaryRepresentation dict: CFDictionary) { return nil }
    public var dictionaryRepresentation: CFDictionary { NSDictionary() }
}

// MARK: Foundation (macOS-only parts)

open class DistributedNotificationCenter: NotificationCenter, @unchecked Sendable {
    open class func `default`() -> DistributedNotificationCenter { DistributedNotificationCenter() }
    open func postNotificationName(_ name: NSNotification.Name, object: String?, userInfo: [AnyHashable: Any]? = nil, deliverImmediately: Bool) {}
    open func postNotificationName(_ name: NSNotification.Name, object: String?, userInfo: [AnyHashable: Any]? = nil, options: Options = []) {}
    public struct Options: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let deliverImmediately = Options(rawValue: 1); public static let postToAllSessions = Options(rawValue: 2) }
}

open class NSAppleEventDescriptor: NSObject, @unchecked Sendable {
    public override init() {}
    public convenience init(bundleIdentifier: String) { self.init() }
    public convenience init(processIdentifier: pid_t) { self.init() }
    public convenience init(string: String) { self.init() }
    public convenience init(boolean: Bool) { self.init() }
    public convenience init(int32: Int32) { self.init() }
    open class func null() -> NSAppleEventDescriptor { NSAppleEventDescriptor() }
    open var stringValue: String? { nil }
    open var booleanValue: Bool { false }
    open var int32Value: Int32 { 0 }
    open var doubleValue: Double { 0 }
    open var dateValue: Date? { nil }
    open var fileURLValue: URL? { nil }
    open var numberOfItems: Int { 0 }
    open var descriptorType: UInt32 { 0 }
    open var aeDesc: UnsafePointer<AEDesc>? { nil }
    open func atIndex(_ index: Int) -> NSAppleEventDescriptor? { nil }
    open func forKeyword(_ keyword: UInt32) -> NSAppleEventDescriptor? { nil }
}
public struct AEDesc { public var descriptorType: UInt32 = 0; public var dataHandle: OpaquePointer? = nil; public init() {} }

open class NSAppleScript: NSObject, NSCopying {
    public static let errorMessage = "NSAppleScriptErrorMessage"
    public static let errorNumber = "NSAppleScriptErrorNumber"
    public static let errorBriefMessage = "NSAppleScriptErrorBriefMessage"
    public static let errorAppName = "NSAppleScriptErrorAppName"
    public static let errorRange = "NSAppleScriptErrorRange"
    public init?(contentsOf url: URL, error errorInfo: AutoreleasingUnsafeMutablePointer<NSDictionary?>?) {}
    public init?(source: String) {}
    open var source: String? { nil }
    open var isCompiled: Bool { false }
    open func compileAndReturnError(_ errorInfo: AutoreleasingUnsafeMutablePointer<NSDictionary?>?) -> Bool { false }
    open func executeAndReturnError(_ errorInfo: AutoreleasingUnsafeMutablePointer<NSDictionary?>?) -> NSAppleEventDescriptor { NSAppleEventDescriptor() }
    open func executeAppleEvent(_ event: NSAppleEventDescriptor, error errorInfo: AutoreleasingUnsafeMutablePointer<NSDictionary?>?) -> NSAppleEventDescriptor { NSAppleEventDescriptor() }
    open func copy(with zone: NSZone? = nil) -> Any { self }
}

// Linux has no ObjC KVO. Model Foundation's Swift KVO overlay.
open class NSKeyValueObservation: NSObject, @unchecked Sendable {
    open func invalidate() {}
}
public struct NSKeyValueObservingOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let new = NSKeyValueObservingOptions(rawValue: 1)
    public static let old = NSKeyValueObservingOptions(rawValue: 2)
    public static let initial = NSKeyValueObservingOptions(rawValue: 4)
    public static let prior = NSKeyValueObservingOptions(rawValue: 8)
}
public struct NSKeyValueObservedChange<Value> {
    public let kind: Int
    public let newValue: Value?
    public let oldValue: Value?
    public let indexes: IndexSet?
    public let isPrior: Bool
}
public protocol _KeyValueCodingAndObserving {}
extension NSObject: _KeyValueCodingAndObserving {}
extension _KeyValueCodingAndObserving {
    public func observe<Value>(_ keyPath: KeyPath<Self, Value>, options: NSKeyValueObservingOptions = [],
                               changeHandler: @escaping (Self, NSKeyValueObservedChange<Value>) -> Void) -> NSKeyValueObservation {
        NSKeyValueObservation()
    }
}

extension FileManager {
    /// macOS-only on swift-corelibs-foundation.
    public func trashItem(at url: URL, resultingItemURL outResultingURL: AutoreleasingUnsafeMutablePointer<NSURL?>?) throws {}
}

open class NSUserScriptTask: NSObject {
    public init(url: URL) throws {}
    open var scriptURL: URL { URL(fileURLWithPath: "/") }
}

/// ObjC-runtime-only in the real stdlib; `&value` converts to it like to UnsafeMutablePointer.
public typealias AutoreleasingUnsafeMutablePointer<Pointee> = UnsafeMutablePointer<Pointee>

/// `NSItemProvider` lives in Foundation on macOS; swift-corelibs-foundation lacks it.
open class NSItemProvider: NSObject, NSCopying, @unchecked Sendable {
    public enum RepresentationVisibility: Int, Sendable { case all = 0, team = 1, group = 2, ownProcess = 3 }
    public typealias CompletionHandler = (NSSecureCoding?, Error?) -> Void
    public override init() {}
    public convenience init(object: NSItemProviderWriting) { self.init() }
    public convenience init(item: NSSecureCoding?, typeIdentifier: String?) { self.init() }
    public convenience init?(contentsOf fileURL: URL!) { self.init() }
    open func copy(with zone: NSZone? = nil) -> Any { self }
    open var registeredTypeIdentifiers: [String] { [] }
    open var suggestedName: String? { get { nil } set {} }
    open func hasItemConformingToTypeIdentifier(_ typeIdentifier: String) -> Bool { false }
    open func hasRepresentationConforming(toTypeIdentifier typeIdentifier: String, fileOptions: Int = 0) -> Bool { false }
    open func registerDataRepresentation(forTypeIdentifier typeIdentifier: String, visibility: NSItemProvider.RepresentationVisibility, loadHandler: @escaping @Sendable (@escaping (Data?, Error?) -> Void) -> Progress?) {}
    open func registerObject(_ object: NSItemProviderWriting, visibility: NSItemProvider.RepresentationVisibility) {}
    @discardableResult open func loadDataRepresentation(forTypeIdentifier typeIdentifier: String, completionHandler: @escaping @Sendable (Data?, Error?) -> Void) -> Progress { fatalError() }
    @discardableResult open func loadFileRepresentation(forTypeIdentifier typeIdentifier: String, completionHandler: @escaping @Sendable (URL?, Error?) -> Void) -> Progress { fatalError() }
    open func loadItem(forTypeIdentifier typeIdentifier: String, options: [AnyHashable: Any]? = nil, completionHandler: NSItemProvider.CompletionHandler? = nil) {}
    open func canLoadObject(ofClass aClass: NSItemProviderReading.Type) -> Bool { false }
    @discardableResult open func loadObject(ofClass aClass: NSItemProviderReading.Type, completionHandler: @escaping @Sendable (NSItemProviderReading?, Error?) -> Void) -> Progress { fatalError() }
    @discardableResult public func loadObject<T: _ObjectiveCBridgeable>(ofClass: T.Type, completionHandler: @escaping @Sendable (T?, Error?) -> Void) -> Progress where T._ObjectiveCType: NSItemProviderReading { fatalError() }
}
public protocol NSItemProviderWriting: NSObjectProtocol {}
public protocol NSItemProviderReading: NSObjectProtocol {}
extension NSString: NSItemProviderWriting, NSItemProviderReading {}
extension NSURL: NSItemProviderWriting, NSItemProviderReading {}

// MARK: Objective-C runtime pieces (Linux has no ObjC interop)

/// ObjC selector. On Linux `#selector` and `@objc` are unavailable, so scripts/stub-typecheck.sh
/// rewrites `#selector(expr)` to `Selector(_stubSelectorCheck { _ = expr })`, which still checks that
/// the referenced method exists, and drops `@objc` attributes.
public struct Selector: Hashable, ExpressibleByStringLiteral, Sendable {
    public init(_ name: String) {}
    public init(stringLiteral value: String) {}
}
public func _stubSelectorCheck(_ reference: () -> Void) -> String { "" }
public func NSSelectorFromString(_ aSelectorName: String) -> Selector { Selector(aSelectorName) }

// MARK: Dispatch / BSD bits Foundation re-exports on macOS but Linux lacks

public var O_EVTONLY: Int32 { 0x8000 }

public protocol DispatchSourceFileSystemObject: DispatchSourceProtocol {
    var handle: Int32 { get }
    var data: DispatchSource.FileSystemEvent { get }
    var mask: DispatchSource.FileSystemEvent { get }
}
extension DispatchSource {
    public class func makeFileSystemObjectSource(fileDescriptor: Int32, eventMask: DispatchSource.FileSystemEvent, queue: DispatchQueue? = nil) -> any DispatchSourceFileSystemObject { fatalError() }
}

// MARK: Foundation API present on macOS but missing from swift-corelibs-foundation
extension URLResourceKey {
    public static let volumeAvailableCapacityForImportantUsageKey = URLResourceKey(rawValue: "NSURLVolumeAvailableCapacityForImportantUsageKey")
    public static let volumeAvailableCapacityForOpportunisticUsageKey = URLResourceKey(rawValue: "NSURLVolumeAvailableCapacityForOpportunisticUsageKey")
}
extension URLResourceValues {
    public var volumeAvailableCapacityForImportantUsage: Int64? { nil }
    public var volumeAvailableCapacityForOpportunisticUsage: Int64? { nil }
}

open class UndoManager: NSObject, @unchecked Sendable {
    public override init() {}
    open var canUndo: Bool { false }
    open var canRedo: Bool { false }
    open func undo() {}
    open func redo() {}
    open func registerUndo<TargetType: AnyObject>(withTarget target: TargetType, handler: @escaping (TargetType) -> Void) {}
    open func setActionName(_ actionName: String) {}
    open func removeAllActions() {}
}

/// Missing from swift-corelibs-foundation.
open class RelativeDateTimeFormatter: Formatter, @unchecked Sendable {
    public enum DateTimeStyle: Int, Sendable { case numeric = 0, named = 1 }
    public enum UnitsStyle: Int, Sendable { case full = 0, spellOut, short, abbreviated }
    public override init() { super.init() }
    public required init?(coder: NSCoder) { super.init(coder: coder) }
    open var dateTimeStyle: DateTimeStyle = .numeric
    open var unitsStyle: UnitsStyle = .full
    open var formattingContext: Formatter.Context = .unknown
    open var calendar: Calendar! = .current
    open var locale: Locale! = .current
    open func localizedString(from dateComponents: DateComponents) -> String { "" }
    open func localizedString(fromTimeInterval timeInterval: TimeInterval) -> String { "" }
    open func localizedString(for date: Date, relativeTo referenceDate: Date) -> String { "" }
}
extension NSObject {
    /// Key-value coding (ObjC runtime) -- absent on Linux.
    public func setValue(_ value: Any?, forKey key: String) {}
    public func value(forKey key: String) -> Any? { nil }
}
extension NSString {
    /// NSPathUtilities (macOS only in this form).
    public var abbreviatingWithTildeInPath: String { "" }
}
