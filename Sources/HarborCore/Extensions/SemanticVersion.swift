import Foundation

/// Semantic version (major.minor.patch[-prerelease]). Build metadata is ignored.
public struct SemanticVersion: Codable, Hashable, Comparable, CustomStringConvertible, Sendable {
    public var major: Int
    public var minor: Int
    public var patch: Int
    public var prerelease: String?

    public init(_ major: Int, _ minor: Int = 0, _ patch: Int = 0, prerelease: String? = nil) {
        self.major = major; self.minor = minor; self.patch = patch; self.prerelease = prerelease
    }

    public init?(_ string: String) {
        var s = string.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("v") { s.removeFirst() }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        var pre: String?
        if let dash = s.firstIndex(of: "-") { pre = String(s[s.index(after: dash)...]); s = String(s[..<dash]) }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var nums: [Int] = []
        for p in parts { guard let n = Int(p), n >= 0 else { return nil }; nums.append(n) }
        while nums.count < 3 { nums.append(0) }
        if let p = pre, p.isEmpty { return nil }
        self.init(nums[0], nums[1], nums[2], prerelease: pre)
    }

    public var description: String { "\(major).\(minor).\(patch)" + (prerelease.map { "-\($0)" } ?? "") }

    public static func < (l: SemanticVersion, r: SemanticVersion) -> Bool {
        if l.major != r.major { return l.major < r.major }
        if l.minor != r.minor { return l.minor < r.minor }
        if l.patch != r.patch { return l.patch < r.patch }
        switch (l.prerelease, r.prerelease) {
        case (nil, nil): return false
        case (nil, _): return false   // release > prerelease
        case (_, nil): return true
        case let (a?, b?): return a.compare(b, options: .numeric) == .orderedAscending
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let v = SemanticVersion(s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid semantic version '\(s)'")
        }
        self = v
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(description)
    }
}
