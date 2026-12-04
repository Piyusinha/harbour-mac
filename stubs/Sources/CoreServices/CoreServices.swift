// STUB (Linux type-check only) for Apple's CoreServices umbrella: FSEvents, Apple Events (AE),
// and a little LaunchServices. macOS 14 SDK shape (C APIs as Swift imports them).
@_exported import Foundation

// MARK: FSEvents
public typealias FSEventStreamRef = OpaquePointer
public typealias ConstFSEventStreamRef = OpaquePointer
public typealias FSEventStreamEventId = UInt64
public typealias FSEventStreamCreateFlags = UInt32
public typealias FSEventStreamEventFlags = UInt32
public typealias CFAllocatorRetainCallBack = @convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?
public typealias CFAllocatorReleaseCallBack = @convention(c) (UnsafeRawPointer?) -> Void
public typealias CFAllocatorCopyDescriptionCallBack = @convention(c) (UnsafeRawPointer?) -> OpaquePointer? // real: Unmanaged<CFString>?
public typealias FSEventStreamCallback = @convention(c) (ConstFSEventStreamRef, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer, UnsafePointer<FSEventStreamEventFlags>, UnsafePointer<FSEventStreamEventId>) -> Void

public struct FSEventStreamContext {
    public var version: CFIndex
    public var info: UnsafeMutableRawPointer?
    public var retain: CFAllocatorRetainCallBack?
    public var release: CFAllocatorReleaseCallBack?
    public var copyDescription: CFAllocatorCopyDescriptionCallBack?
    public init() { version = 0 }
    public init(version: CFIndex, info: UnsafeMutableRawPointer?, retain: CFAllocatorRetainCallBack?, release: CFAllocatorReleaseCallBack?, copyDescription: CFAllocatorCopyDescriptionCallBack?) {
        self.version = version; self.info = info; self.retain = retain; self.release = release; self.copyDescription = copyDescription
    }
}

public var kFSEventStreamEventIdSinceNow: UInt64 { 0xFFFFFFFFFFFFFFFF }
public var kFSEventStreamCreateFlagNone: Int { 0 }
public var kFSEventStreamCreateFlagUseCFTypes: Int { 1 }
public var kFSEventStreamCreateFlagNoDefer: Int { 2 }
public var kFSEventStreamCreateFlagWatchRoot: Int { 4 }
public var kFSEventStreamCreateFlagIgnoreSelf: Int { 8 }
public var kFSEventStreamCreateFlagFileEvents: Int { 16 }
public var kFSEventStreamCreateFlagMarkSelf: Int { 32 }
public var kFSEventStreamCreateFlagUseExtendedData: Int { 64 }
public var kFSEventStreamEventFlagItemCreated: Int { 0x100 }
public var kFSEventStreamEventFlagItemRemoved: Int { 0x200 }
public var kFSEventStreamEventFlagItemRenamed: Int { 0x800 }
public var kFSEventStreamEventFlagItemModified: Int { 0x1000 }
public var kFSEventStreamEventFlagItemIsFile: Int { 0x10000 }
public var kFSEventStreamEventFlagItemIsDir: Int { 0x20000 }

public func FSEventStreamCreate(_ allocator: CFAllocator?, _ callback: FSEventStreamCallback, _ context: UnsafeMutablePointer<FSEventStreamContext>?, _ pathsToWatch: CFArray, _ sinceWhen: FSEventStreamEventId, _ latency: CFTimeInterval, _ flags: FSEventStreamCreateFlags) -> FSEventStreamRef? { nil }
public func FSEventStreamSetDispatchQueue(_ streamRef: FSEventStreamRef, _ q: DispatchQueue?) {}
@discardableResult public func FSEventStreamStart(_ streamRef: FSEventStreamRef) -> Bool { true }
public func FSEventStreamStop(_ streamRef: FSEventStreamRef) {}
public func FSEventStreamInvalidate(_ streamRef: FSEventStreamRef) {}
public func FSEventStreamRelease(_ streamRef: FSEventStreamRef) {}
public func FSEventStreamFlushSync(_ streamRef: FSEventStreamRef) {}

// MARK: Apple Events (AE)
public typealias AEEventClass = FourCharCode
public typealias AEEventID = FourCharCode
public typealias AEKeyword = FourCharCode
public typealias DescType = ResType
public typealias AEAddressDesc = AEDesc
public let errAEEventNotPermitted: OSStatus = -1743
public let errAEEventWouldRequireUserConsent: OSStatus = -1744
public let procNotFound: OSErr = -600
public let typeWildCard: DescType = 0x2A2A2A2A
public func AEDeterminePermissionToAutomateTarget(_ target: UnsafePointer<AEAddressDesc>!, _ theAEEventClass: AEEventClass, _ theAEEventID: AEEventID, _ askUserIfNeeded: Bool) -> OSStatus { 0 }

// MARK: LaunchServices (small subset)
public struct LSLaunchFlags: OptionSet, Sendable { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public func LSCopyDefaultApplicationURLForURL(_ inURL: CFURL, _ inRoleMask: UInt32, _ outError: UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>? { nil }
