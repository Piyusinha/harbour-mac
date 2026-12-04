// STUB (Linux type-check only): MacTypes.h as Swift sees it. On macOS every `import Foundation`
// brings these into scope, so a Harbor type with the same name (e.g. `Rect`, `Point`) becomes
// ambiguous in any module that imports both. Keep the names; the layouts are best effort.

public typealias SInt8 = Int8
public typealias SInt16 = Int16
public typealias SInt32 = Int32
public typealias SInt64 = Int64
public typealias Fixed = SInt32
public typealias Fract = SInt32
public typealias UnsignedFixed = UInt32
public typealias ShortFixed = SInt16
public typealias Float32 = Float
public typealias Float64 = Double
public typealias Ptr = UnsafeMutablePointer<Int8>
public typealias Handle = UnsafeMutablePointer<Ptr?>
public typealias Size = Int
public typealias OSErr = SInt16
public typealias OSStatus = SInt32
public typealias LogicalAddress = UnsafeMutableRawPointer
public typealias RegionCode = SInt16
public typealias LangCode = SInt16
public typealias ScriptCode = SInt16
public typealias FourCharCode = UInt32
public typealias OSType = FourCharCode
public typealias ResType = FourCharCode
public typealias Boolean = UInt8
public typealias ProcPtr = @convention(c) () -> Int
public typealias UniChar = UInt16
public typealias UniCharCount = UInt
public typealias Str255 = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
public typealias StringPtr = UnsafeMutablePointer<UInt8>
public typealias ConstStringPtr = UnsafePointer<UInt8>
public typealias ItemCount = UInt
public typealias ByteCount = UInt
public typealias ByteOffset = UInt
public typealias OptionBits = UInt32
public typealias UTF32Char = UInt32
public typealias UTF16Char = UInt16
public typealias UTF8Char = UInt8
public typealias TimeValue = SInt32
public typealias TimeScale = SInt32
public typealias TimeBase = OpaquePointer
public typealias VersRec = Int
public typealias Style = UInt8
public typealias StyleParameter = Int16
public typealias StyleField = Style
public typealias CharParameter = SInt16
public typealias Byte = UInt8
public typealias SignedByte = Int8

public let noErr: Int = 0
public let kNilOptions: Int = 0
public let kVariableLengthArray: Int = 1
public let kUnknownType: Int = 0x3F3F3F3F

/// QuickDraw point.
public struct Point {
    public var v: Int16
    public var h: Int16
    public init() { v = 0; h = 0 }
    public init(v: Int16, h: Int16) { self.v = v; self.h = h }
}

/// QuickDraw rectangle -- the source of the `Rect` clash fixed in HarborCore (now `HarborRect`).
public struct Rect {
    public var top: Int16
    public var left: Int16
    public var bottom: Int16
    public var right: Int16
    public init() { top = 0; left = 0; bottom = 0; right = 0 }
    public init(top: Int16, left: Int16, bottom: Int16, right: Int16) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}

public struct FixedPoint { public var x: Fixed; public var y: Fixed; public init() { x = 0; y = 0 } }
public struct FixedRect { public var left: Fixed; public var top: Fixed; public var right: Fixed; public var bottom: Fixed; public init() { left = 0; top = 0; right = 0; bottom = 0 } }

public struct ProcessSerialNumber {
    public var highLongOfPSN: UInt32
    public var lowLongOfPSN: UInt32
    public init() { highLongOfPSN = 0; lowLongOfPSN = 0 }
    public init(highLongOfPSN: UInt32, lowLongOfPSN: UInt32) { self.highLongOfPSN = highLongOfPSN; self.lowLongOfPSN = lowLongOfPSN }
}

public struct NumVersion {
    public var nonRelRev: UInt8; public var stage: UInt8; public var minorAndBugRev: UInt8; public var majorRev: UInt8
    public init() { nonRelRev = 0; stage = 0; minorAndBugRev = 0; majorRev = 0 }
}

public struct wide { public var lo: UInt32; public var hi: SInt32; public init() { lo = 0; hi = 0 } }
public struct UnsignedWide { public var lo: UInt32; public var hi: UInt32; public init() { lo = 0; hi = 0 } }
public struct Float32Point { public var x: Float32; public var y: Float32; public init() { x = 0; y = 0 } }

/// Mach `boolean_t` (visible through Foundation on macOS): `Int32` on arm64, `UInt32` on x86_64.
public typealias boolean_t = Int32
