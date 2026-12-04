// STUB (Linux type-check only) for Apple's `IOKit.ps` submodule (IOPowerSources.h, IOPSKeys.h).
// scripts/stub-typecheck.sh rewrites `import IOKit.ps` to `import IOKit_ps` because SwiftPM cannot
// build clang-style submodules.
@_exported import IOKit

public func IOPSCopyPowerSourcesInfo() -> Unmanaged<CFTypeRef>! { nil }
public func IOPSCopyPowerSourcesList(_ blob: CFTypeRef!) -> Unmanaged<CFArray>! { nil }
public func IOPSGetPowerSourceDescription(_ blob: CFTypeRef!, _ ps: CFTypeRef!) -> Unmanaged<CFDictionary>! { nil }
public func IOPSGetProvidingPowerSourceType(_ snapshot: CFTypeRef!) -> Unmanaged<CFString>! { nil }
public func IOPSGetTimeRemainingEstimate() -> CFTimeInterval { -1 }
public var kIOPSCurrentCapacityKey: String { "Current Capacity" }
public var kIOPSMaxCapacityKey: String { "Max Capacity" }
public var kIOPSIsChargingKey: String { "Is Charging" }
public var kIOPSPowerSourceStateKey: String { "Power Source State" }
public var kIOPSACPowerValue: String { "AC Power" }
public var kIOPSBatteryPowerValue: String { "Battery Power" }
public var kIOPSTypeKey: String { "Type" }
public var kIOPSInternalBatteryType: String { "InternalBattery" }
public var kIOPSIsPresentKey: String { "Is Present" }
public var kIOPSTimeToEmptyKey: String { "Time to Empty" }
public var kIOPSTimeToFullChargeKey: String { "Time to Full Charge" }
