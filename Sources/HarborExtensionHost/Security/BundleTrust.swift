import Foundation
import Security
import HarborCore

/// Checks a native extension bundle before Harbor loads it into its own process.
///
/// Native code runs with Harbor's (= the user's) full rights and can't be sandboxed
/// or unloaded, so Harbor refuses bundles that:
/// - carry the `com.apple.quarantine` attribute (downloaded from the internet), until the
///   user explicitly allows that bundle (`removeQuarantine`), and
/// - have no valid code signature (an ad-hoc signature, `codesign -s -`, is enough; it
///   detects a bundle modified after it was built/signed).
enum BundleTrust {
    enum Problem: Equatable {
        case quarantined
        case unsigned
        case invalidSignature(OSStatus)
    }

    static func problem(with bundleURL: URL) -> Problem? {
        if isQuarantined(bundleURL) { return .quarantined }
        var code: SecStaticCode?
        let created = SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &code)
        guard created == errSecSuccess, let code else { return .invalidSignature(created) }
        let flags = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures) | UInt32(kSecCSStrictValidate) | UInt32(kSecCSCheckNestedCode))
        let status = SecStaticCodeCheckValidity(code, flags, nil)
        if status == errSecSuccess { return nil }
        return status == errSecCSUnsigned ? .unsigned : .invalidSignature(status)
    }

    static func message(_ problem: Problem, bundleURL: URL) -> String {
        let name = bundleURL.lastPathComponent
        switch problem {
        case .quarantined:
            return "\(name) was downloaded from the internet. Native extensions run with full access to your Mac, so Harbor "
                + "won't load it until you allow it (Allow Downloaded Bundle…, or `xattr -dr com.apple.quarantine` on the folder)."
        case .unsigned:
            return "\(name) isn't code-signed. Sign it (an ad-hoc signature is enough: codesign --force --sign - \(name))."
        case .invalidSignature(let status):
            return "\(name) has an invalid code signature (\(status)); it may have been modified after it was built."
        }
    }

    /// True if the bundle folder or its executable carries a quarantine attribute.
    static func isQuarantined(_ bundleURL: URL) -> Bool {
        var candidates = [bundleURL, bundleURL.deletingLastPathComponent()]
        if let exe = Bundle(url: bundleURL)?.executableURL { candidates.append(exe) }
        return candidates.contains { url in
            ((try? url.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties) != nil
        }
    }

    /// Removes the quarantine attribute from every file in `folder` (no symlinks are
    /// followed). Call only after the user explicitly agreed.
    static func removeQuarantine(in folder: URL) throws {
        var urls = [folder]
        if let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey]) {
            // Skip links: setting a resource value on one acts on its target, which may be
            // outside the folder (or missing, which would make the whole call throw).
            for case let url as URL in e where (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true {
                urls.append(url)
            }
        }
        for var url in urls {
            var values = URLResourceValues()
            values.quarantineProperties = nil
            try url.setResourceValues(values)
        }
    }
}
