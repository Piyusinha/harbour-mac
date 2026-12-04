// STUB (Linux type-check only) for Apple's IOKit (IOKitLib.h subset). Like the real framework it
// pulls in the Mach types. macOS 14 SDK shape.
@_exported import Foundation
@_exported import Darwin

public typealias io_object_t = mach_port_t
public typealias io_service_t = io_object_t
public typealias io_connect_t = io_object_t
public typealias io_iterator_t = io_object_t
public typealias io_registry_entry_t = io_object_t
public typealias task_port_t = mach_port_t
public typealias IOReturn = kern_return_t
public typealias IOByteCount32 = UInt32
public typealias IOByteCount = UInt
public typealias IOOptionBits = UInt32

public var kIOReturnSuccess: Int32 { 0 }
public var kIOReturnError: Int32 { -536870212 }
public var kIOReturnNotPrivileged: Int32 { -536870207 }
public var kIOReturnBadArgument: Int32 { -536870206 }
public let kIOMainPortDefault: mach_port_t = 0
@available(macOS, deprecated: 12.0, renamed: "kIOMainPortDefault")
public let kIOMasterPortDefault: mach_port_t = 0

public func IOServiceMatching(_ name: UnsafePointer<CChar>!) -> CFMutableDictionary! { nil }
public func IOServiceNameMatching(_ name: UnsafePointer<CChar>!) -> CFMutableDictionary! { nil }
public func IOServiceGetMatchingService(_ mainPort: mach_port_t, _ matching: CFDictionary!) -> io_service_t { 0 }
public func IOServiceGetMatchingServices(_ mainPort: mach_port_t, _ matching: CFDictionary!, _ existing: UnsafeMutablePointer<io_iterator_t>!) -> kern_return_t { 0 }
public func IOIteratorNext(_ iterator: io_iterator_t) -> io_object_t { 0 }
@discardableResult public func IOObjectRelease(_ object: io_object_t) -> kern_return_t { 0 }
@discardableResult public func IOObjectRetain(_ object: io_object_t) -> kern_return_t { 0 }
public func IOServiceOpen(_ service: io_service_t, _ owningTask: task_port_t, _ type: UInt32, _ connect: UnsafeMutablePointer<io_connect_t>!) -> kern_return_t { 0 }
@discardableResult public func IOServiceClose(_ connect: io_connect_t) -> kern_return_t { 0 }
public func IOConnectCallStructMethod(_ connection: mach_port_t, _ selector: UInt32, _ inputStruct: UnsafeRawPointer!, _ inputStructCnt: Int, _ outputStruct: UnsafeMutableRawPointer!, _ outputStructCnt: UnsafeMutablePointer<Int>!) -> kern_return_t { 0 }
public func IORegistryEntryCreateCFProperty(_ entry: io_registry_entry_t, _ key: CFString!, _ allocator: CFAllocator!, _ options: IOOptionBits) -> Unmanaged<CFTypeRef>! { nil }
