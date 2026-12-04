// STUB (Linux type-check only) for Apple's Carbon umbrella: the HIToolbox
// Carbon Event Manager hot-key API (CarbonEvents.h, Events.h) as Swift imports it.
// Enum constants from anonymous C enums import as `Int`; opaque refs as OpaquePointer.
@_exported import ApplicationServices
@_exported import CoreServices

public typealias EventRef = OpaquePointer
public typealias EventTargetRef = OpaquePointer
public typealias EventHandlerRef = OpaquePointer
public typealias EventHandlerCallRef = OpaquePointer
public typealias EventHotKeyRef = OpaquePointer
public typealias EventParamName = OSType
public typealias EventParamType = OSType
public typealias EventHandlerProcPtr = @convention(c) (EventHandlerCallRef?, EventRef?, UnsafeMutableRawPointer?) -> OSStatus
public typealias EventHandlerUPP = EventHandlerProcPtr

public struct EventHotKeyID {
    public var signature: OSType
    public var id: UInt32
    public init() { signature = 0; id = 0 }
    public init(signature: OSType, id: UInt32) { self.signature = signature; self.id = id }
}

public struct EventTypeSpec {
    public var eventClass: OSType
    public var eventKind: UInt32
    public init() { eventClass = 0; eventKind = 0 }
    public init(eventClass: OSType, eventKind: UInt32) { self.eventClass = eventClass; self.eventKind = eventKind }
}

public var kEventClassKeyboard: Int { 0x6B657962 } // 'keyb'
public var kEventHotKeyPressed: Int { 5 }
public var kEventHotKeyReleased: Int { 6 }
public var kEventParamDirectObject: Int { 0x2D2D2D2D } // '----'
public var typeEventHotKeyID: Int { 0x686B6964 } // 'hkid'
public var eventHotKeyExistsErr: Int { -9878 }
public var eventHotKeyInvalidErr: Int { -9879 }
public var eventNotHandledErr: Int { -9874 }

// Events.h modifier bits and virtual key codes.
public var cmdKey: Int { 0x0100 }
public var shiftKey: Int { 0x0200 }
public var optionKey: Int { 0x0800 }
public var controlKey: Int { 0x1000 }
public var kVK_ANSI_D: Int { 0x02 }

public func GetApplicationEventTarget() -> EventTargetRef! { nil }
public func GetEventDispatcherTarget() -> EventTargetRef! { nil }
public func RegisterEventHotKey(_ inHotKeyCode: UInt32, _ inHotKeyModifiers: UInt32, _ inHotKeyID: EventHotKeyID,
                                _ inTarget: EventTargetRef!, _ inOptions: OptionBits,
                                _ outRef: UnsafeMutablePointer<EventHotKeyRef?>!) -> OSStatus { 0 }
public func UnregisterEventHotKey(_ inHotKey: EventHotKeyRef!) -> OSStatus { 0 }
public func InstallEventHandler(_ inTarget: EventTargetRef!, _ inHandler: EventHandlerUPP!, _ inNumTypes: ItemCount,
                                _ inList: UnsafePointer<EventTypeSpec>!, _ inUserData: UnsafeMutableRawPointer!,
                                _ outRef: UnsafeMutablePointer<EventHandlerRef?>!) -> OSStatus { 0 }
public func RemoveEventHandler(_ inHandlerRef: EventHandlerRef!) -> OSStatus { 0 }
public func GetEventKind(_ inEvent: EventRef!) -> UInt32 { 0 }
public func GetEventClass(_ inEvent: EventRef!) -> OSType { 0 }
public func GetEventParameter(_ inEvent: EventRef!, _ inName: EventParamName, _ inDesiredType: EventParamType,
                              _ outActualType: UnsafeMutablePointer<EventParamType>!, _ inBufferSize: ByteCount,
                              _ outActualSize: UnsafeMutablePointer<ByteCount>!, _ outData: UnsafeMutableRawPointer!) -> OSStatus { 0 }
