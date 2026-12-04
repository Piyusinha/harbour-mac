#if os(macOS)
import Foundation
import IOKit
import HarborCore

// SMC access adapted from exelban/stats (MIT License, Copyright (c) 2019 Serhiy Mytrovtsiy),
// SMC/smc.swift. Simplified to read-only temperature keys.

/// Mirrors the kernel's `SMCKeyData_t` layout for `IOConnectCallStructMethod`.
struct SMCKeyData {
    typealias Bytes = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

    struct Version { var major: CUnsignedChar = 0; var minor: CUnsignedChar = 0; var build: CUnsignedChar = 0; var reserved: CUnsignedChar = 0; var release: CUnsignedShort = 0 }
    struct LimitData { var version: UInt16 = 0; var length: UInt16 = 0; var cpuPLimit: UInt32 = 0; var gpuPLimit: UInt32 = 0; var memPLimit: UInt32 = 0 }
    struct KeyInfo { var dataSize: IOByteCount32 = 0; var dataType: UInt32 = 0; var dataAttributes: UInt8 = 0 }

    var key: UInt32 = 0
    var vers = Version()
    var pLimitData = LimitData()
    var keyInfo = KeyInfo()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: Bytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

/// Read-only connection to the AppleSMC service. Not thread-safe: use from one queue.
final class SMCReader {
    private enum SMCSelector: UInt8 { case kernelIndex = 2, readBytes = 5, readKeyInfo = 9 }

    private var connection: io_connect_t = 0
    private var keyInfoCache: [UInt32: SMCKeyData.KeyInfo] = [:]
    /// Keys found to be missing on this machine, skipped afterwards.
    private var missingKeys = Set<String>()

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    /// Reads a numeric value for a four-character key, or nil if unavailable.
    func value(forKey key: String) -> Double? {
        guard key.utf8.count == 4, !missingKeys.contains(key) else { return nil }
        let code = SMCDecoding.fourCC(key)
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = code

        let info: SMCKeyData.KeyInfo
        if let cached = keyInfoCache[code] {
            info = cached
        } else {
            input.data8 = SMCSelector.readKeyInfo.rawValue
            guard call(&input, &output) == kIOReturnSuccess, output.result == 0, output.keyInfo.dataSize > 0 else {
                missingKeys.insert(key)
                return nil
            }
            info = output.keyInfo
            keyInfoCache[code] = info
        }

        input.keyInfo.dataSize = info.dataSize
        input.data8 = SMCSelector.readBytes.rawValue
        output = SMCKeyData()
        guard call(&input, &output) == kIOReturnSuccess, output.result == 0 else { return nil }

        let size = min(Int(info.dataSize), 32)
        let bytes: [UInt8] = withUnsafeBytes(of: output.bytes) { Array($0.prefix(size)) }
        guard bytes.contains(where: { $0 != 0 }) else { return nil }
        return SMCDecoding.decode(dataType: Self.typeString(info.dataType), bytes: bytes)
    }

    private func call(_ input: inout SMCKeyData, _ output: inout SMCKeyData) -> kern_return_t {
        let inSize = MemoryLayout<SMCKeyData>.stride
        var outSize = MemoryLayout<SMCKeyData>.stride
        return IOConnectCallStructMethod(connection, UInt32(SMCSelector.kernelIndex.rawValue), &input, inSize, &output, &outSize)
    }

    private static func typeString(_ code: UInt32) -> String {
        let chars = [24, 16, 8, 0].map { Character(UnicodeScalar(UInt8((code >> UInt32($0)) & 0xFF))) }
        return String(chars)
    }

    /// Average CPU temperature for the given platform, with Intel's single-key fallbacks first.
    func cpuTemperature(platform: SMCDecoding.Platform) -> Double? {
        for key in ["TC0D", "TC0E", "TC0F", "TC0P", "TC0H"] {
            if let v = value(forKey: key), v > 0, v < 110 { return v }
        }
        let readings = SMCDecoding.cpuTemperatureKeys(for: platform).compactMap { value(forKey: $0) }
        return SMCDecoding.averageTemperature(readings)
    }
}
#endif
