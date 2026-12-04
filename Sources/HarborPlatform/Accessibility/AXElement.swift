import AppKit
import ApplicationServices

/// Maps an AX window element to its CGWindowID. Private but stable since
/// macOS 10.10 and used by most window managers and switchers.
@_silgen_name("_AXUIElementGetWindow") @discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Small, typed convenience layer over the AX C API.
public struct AXElement {
    public let raw: AXUIElement

    public init(_ raw: AXUIElement) { self.raw = raw }

    public static func application(pid: pid_t) -> AXElement { AXElement(AXUIElementCreateApplication(pid)) }

    /// Reads an attribute and casts it, returning nil on any AX error.
    public func attribute<T>(_ name: String, as type: T.Type = T.self) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(raw, name as CFString, &value) == .success, let value else { return nil }
        return value as? T
    }

    /// Reads several attributes in one AX round trip (one IPC message instead of one
    /// per attribute). Missing or failing attributes come back as nil.
    public func attributes(_ names: [String]) -> [Any?] {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(raw, names as CFArray, [], &values) == .success,
              let array = values as? [Any], array.count == names.count else {
            return Array(repeating: nil, count: names.count)
        }
        // Failed entries are AXValues of type .axError; callers' `as? T` casts drop them.
        return array.map { value -> Any? in
            let cf = value as CFTypeRef
            if CFGetTypeID(cf) == AXValueGetTypeID() && AXValueGetType(cf as! AXValue) == .axError { return nil }
            return value
        }
    }

    public var children: [AXElement] { (attribute(kAXChildrenAttribute, as: [AXUIElement].self) ?? []).map(AXElement.init) }
    public var windows: [AXElement] { (attribute(kAXWindowsAttribute, as: [AXUIElement].self) ?? []).map(AXElement.init) }
    public var role: String? { attribute(kAXRoleAttribute) }
    public var subrole: String? { attribute(kAXSubroleAttribute) }
    public var title: String? { attribute(kAXTitleAttribute) }
    public var isMinimized: Bool { attribute(kAXMinimizedAttribute, as: Bool.self) ?? false }

    public var url: URL? {
        if let u = attribute(kAXURLAttribute, as: URL.self) { return u }
        if let u = attribute(kAXURLAttribute, as: NSURL.self) { return u as URL }
        return nil
    }

    public var position: CGPoint? {
        guard let v: AXValue = axValue(kAXPositionAttribute) else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v, .cgPoint, &p) ? p : nil
    }

    public var size: CGSize? {
        guard let v: AXValue = axValue(kAXSizeAttribute) else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v, .cgSize, &s) ? s : nil
    }

    public var windowID: CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(raw, &id) == .success && id != 0 ? id : nil
    }

    private func axValue(_ name: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(raw, name as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue) // safe: type id checked above
    }

    @discardableResult
    public func set(_ name: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(raw, name as CFString, value) == .success
    }

    @discardableResult
    public func perform(_ action: String) -> Bool {
        AXUIElementPerformAction(raw, action as CFString) == .success
    }

    /// Limits how long AX calls to an unresponsive app may block (seconds).
    public func setMessagingTimeout(_ seconds: Float) { AXUIElementSetMessagingTimeout(raw, seconds) }
}
