// STUB (Linux type-check only) for Apple's Security framework: the Keychain item API
// (SecItem*, kSec* attribute keys) and static code-signing checks (SecStaticCode*).
// Signatures follow the macOS 14 SDK: CFStringRef constants import as `let … : CFString`,
// CF_OPTIONS SecCSFlags as an OptionSet over UInt32, the anonymous validity-flag enum as UInt32.
@_exported import Foundation

// MARK: Keychain items (SecItem.h)
public let kSecClass: CFString = NSString(string: "class")
public let kSecClassGenericPassword: CFString = NSString(string: "genp")
public let kSecAttrService: CFString = NSString(string: "svce")
public let kSecAttrAccount: CFString = NSString(string: "acct")
public let kSecAttrLabel: CFString = NSString(string: "labl")
public let kSecAttrAccessible: CFString = NSString(string: "pdmn")
public let kSecAttrAccessibleAfterFirstUnlock: CFString = NSString(string: "ck")
public let kSecAttrAccessibleWhenUnlocked: CFString = NSString(string: "ak")
public let kSecValueData: CFString = NSString(string: "v_Data")
public let kSecReturnData: CFString = NSString(string: "r_Data")
public let kSecReturnAttributes: CFString = NSString(string: "r_Attributes")
public let kSecMatchLimit: CFString = NSString(string: "m_Limit")
public let kSecMatchLimitOne: CFString = NSString(string: "m_LimitOne")
public let kSecMatchLimitAll: CFString = NSString(string: "m_LimitAll")
public let kSecUseDataProtectionKeychain: CFString = NSString(string: "nleg")

public func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { 0 }
public func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { 0 }
public func SecItemUpdate(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus { 0 }
public func SecItemDelete(_ query: CFDictionary) -> OSStatus { 0 }
public func SecCopyErrorMessageString(_ status: OSStatus, _ reserved: UnsafeMutableRawPointer?) -> CFString? { nil }

// MARK: Result codes (SecBase.h, CSCommon.h)
public var errSecSuccess: OSStatus { 0 }
public var errSecItemNotFound: OSStatus { -25300 }
public var errSecDuplicateItem: OSStatus { -25299 }
public var errSecAuthFailed: OSStatus { -25293 }
public var errSecInteractionNotAllowed: OSStatus { -25308 }
public var errSecCSUnsigned: OSStatus { -67062 }
public var errSecCSSignatureFailed: OSStatus { -67061 }
public var errSecCSBadResource: OSStatus { -67054 }

// MARK: Static code (SecStaticCode.h, CSCommon.h)
public final class SecStaticCode {}
public final class SecRequirement {}

public struct SecCSFlags: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
}
// kSecCSDefaultFlags (= 0) is a member of the CF_OPTIONS SecCSFlags, not an Int global: pass `[]` instead.
public var kSecCSCheckAllArchitectures: UInt32 { 1 << 0 }
public var kSecCSDoNotValidateExecutable: UInt32 { 1 << 1 }
public var kSecCSDoNotValidateResources: UInt32 { 1 << 2 }
public var kSecCSCheckNestedCode: UInt32 { 1 << 3 }
public var kSecCSStrictValidate: UInt32 { 1 << 4 }

public func SecStaticCodeCreateWithPath(_ path: CFURL, _ flags: SecCSFlags, _ staticCode: UnsafeMutablePointer<SecStaticCode?>) -> OSStatus { 0 }
public func SecStaticCodeCheckValidity(_ staticCode: SecStaticCode, _ flags: SecCSFlags, _ requirement: SecRequirement?) -> OSStatus { 0 }
