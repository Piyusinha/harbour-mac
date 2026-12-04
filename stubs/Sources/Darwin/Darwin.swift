// STUB (Linux type-check only) for Apple's Darwin module. On Linux, Foundation already re-exports
// Glibc (POSIX), so this module only adds the Mach / BSD pieces macOS has and Glibc lacks, plus a few
// adapters where Glibc's import differs from Darwin's (documented inline). It never shadows Glibc
// types (Swift reports such duplicates as ambiguous), so BSD-only struct *fields* come as extensions.
@_exported import Glibc

// MARK: Glibc vs Darwin import differences (adapters, not real APIs)

/// Darwin's `SOCK_STREAM` is an `Int32`; Glibc imports it as `__socket_type`.
public func socket(_ domain: Int32, _ type: __socket_type, _ proto: Int32) -> Int32 { -1 }
/// Darwin's `sa_family_t` is `UInt8`; Glibc's is `UInt16`. Lets `sa_family == UInt8(AF_LINK)` type-check.
public func == (lhs: sa_family_t, rhs: UInt8) -> Bool { false }
extension sockaddr_un {
    /// BSD length byte (Darwin only).
    public var sun_len: UInt8 { get { 0 } set {} }
}
extension sockaddr {
    public var sa_len: UInt8 { get { 0 } set {} }
}
public var AF_LINK: Int32 { 18 }

/// BSD `struct if_data` (net/if_var.h).
public struct if_data {
    public var ifi_type: UInt8 = 0, ifi_typelen: UInt8 = 0, ifi_physical: UInt8 = 0, ifi_addrlen: UInt8 = 0, ifi_hdrlen: UInt8 = 0, ifi_recvquota: UInt8 = 0, ifi_xmitquota: UInt8 = 0, ifi_unused1: UInt8 = 0
    public var ifi_mtu: UInt32 = 0, ifi_metric: UInt32 = 0, ifi_baudrate: UInt32 = 0
    public var ifi_ipackets: UInt32 = 0, ifi_ierrors: UInt32 = 0, ifi_opackets: UInt32 = 0, ifi_oerrors: UInt32 = 0, ifi_collisions: UInt32 = 0
    public var ifi_ibytes: UInt32 = 0, ifi_obytes: UInt32 = 0, ifi_imcasts: UInt32 = 0, ifi_omcasts: UInt32 = 0, ifi_iqdrops: UInt32 = 0, ifi_noproto: UInt32 = 0
    public var ifi_recvtiming: UInt32 = 0, ifi_xmittiming: UInt32 = 0
    public init() {}
}

@discardableResult
public func sysctlbyname(_ name: UnsafePointer<CChar>!, _ oldp: UnsafeMutableRawPointer!, _ oldlenp: UnsafeMutablePointer<Int>!, _ newp: UnsafeMutableRawPointer!, _ newlen: Int) -> Int32 { -1 }

// MARK: Mach

public typealias kern_return_t = Int32
public typealias natural_t = UInt32
public typealias integer_t = Int32
public typealias mach_port_t = UInt32
public typealias mach_port_name_t = natural_t
public typealias host_t = mach_port_t
public typealias host_name_port_t = mach_port_t
public typealias task_t = mach_port_t
public typealias vm_map_t = mach_port_t
public typealias mach_msg_type_number_t = natural_t
public typealias vm_address_t = UInt
public typealias vm_size_t = UInt
public typealias vm_offset_t = UInt
public typealias processor_flavor_t = Int32
public typealias processor_info_array_t = UnsafeMutablePointer<integer_t>
public typealias host_flavor_t = integer_t
public typealias host_info_t = UnsafeMutablePointer<integer_t>
public typealias host_info64_t = UnsafeMutablePointer<integer_t>
public typealias vm_statistics64_data_t = vm_statistics64
public typealias host_cpu_load_info_data_t = host_cpu_load_info

public let KERN_SUCCESS: Int32 = 0
public let PROCESSOR_CPU_LOAD_INFO: Int32 = 2
public let HOST_VM_INFO64: Int32 = 4
public let HOST_CPU_LOAD_INFO: Int32 = 3
public let HOST_VM_INFO64_COUNT: mach_msg_type_number_t = 38
public let HOST_CPU_LOAD_INFO_COUNT: mach_msg_type_number_t = 4
public var CPU_STATE_USER: Int32 { 0 }
public var CPU_STATE_SYSTEM: Int32 { 1 }
public var CPU_STATE_IDLE: Int32 { 2 }
public var CPU_STATE_NICE: Int32 { 3 }
public var CPU_STATE_MAX: Int32 { 4 }
public var mach_task_self_: mach_port_t = 0
public var vm_page_size: vm_size_t = 16384
public var vm_kernel_page_size: vm_size_t = 16384

public func mach_host_self() -> mach_port_t { 0 }
public func mach_task_self() -> mach_port_t { 0 }
public func host_processor_info(_ host: host_t, _ flavor: processor_flavor_t, _ out_processor_count: UnsafeMutablePointer<natural_t>!, _ out_processor_info: UnsafeMutablePointer<processor_info_array_t?>!, _ out_processor_infoCnt: UnsafeMutablePointer<mach_msg_type_number_t>!) -> kern_return_t { 0 }
public func host_statistics64(_ host_priv: host_t, _ flavor: host_flavor_t, _ host_info64_out: host_info64_t!, _ host_info64_outCnt: UnsafeMutablePointer<mach_msg_type_number_t>!) -> kern_return_t { 0 }
public func host_statistics(_ host_priv: host_t, _ flavor: host_flavor_t, _ host_info_out: host_info_t!, _ host_info_outCnt: UnsafeMutablePointer<mach_msg_type_number_t>!) -> kern_return_t { 0 }
@discardableResult public func vm_deallocate(_ target_task: vm_map_t, _ address: vm_address_t, _ size: vm_size_t) -> kern_return_t { 0 }
public func mach_absolute_time() -> UInt64 { 0 }
public func mach_error_string(_ error_value: Int32) -> UnsafeMutablePointer<CChar>! { nil }

public struct vm_statistics64 {
    public var free_count: natural_t = 0, active_count: natural_t = 0, inactive_count: natural_t = 0, wire_count: natural_t = 0
    public var zero_fill_count: UInt64 = 0, reactivations: UInt64 = 0, pageins: UInt64 = 0, pageouts: UInt64 = 0, faults: UInt64 = 0, cow_faults: UInt64 = 0, lookups: UInt64 = 0, hits: UInt64 = 0, purges: UInt64 = 0
    public var purgeable_count: natural_t = 0, speculative_count: natural_t = 0
    public var decompressions: UInt64 = 0, compressions: UInt64 = 0, swapins: UInt64 = 0, swapouts: UInt64 = 0
    public var compressor_page_count: natural_t = 0, throttled_count: natural_t = 0, external_page_count: natural_t = 0, internal_page_count: natural_t = 0
    public var total_uncompressed_pages_in_compressor: UInt64 = 0
    public init() {}
}
public struct host_cpu_load_info { public var cpu_ticks: (natural_t, natural_t, natural_t, natural_t) = (0, 0, 0, 0); public init() {} }

// MARK: libproc / misc BSD

public func proc_pidpath(_ pid: Int32, _ buffer: UnsafeMutableRawPointer!, _ buffersize: UInt32) -> Int32 { 0 }
public var PROC_PIDPATHINFO_MAXSIZE: Int32 { 4096 }
public var SO_NOSIGPIPE: Int32 { 0x1022 }
/// BSD `getpeereid(2)`: the effective user and group id of a Unix-domain socket's peer (not in Glibc).
public func getpeereid(_ socket: Int32, _ euid: UnsafeMutablePointer<uid_t>!, _ egid: UnsafeMutablePointer<gid_t>!) -> Int32 { -1 }
