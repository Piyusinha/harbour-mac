import AppKit
import Carbon
import HarborCore

/// System-wide shortcuts through Carbon's `RegisterEventHotKey`, which still
/// is the only public API for global hot keys that needs no Accessibility or
/// Input Monitoring permission.
///
/// Adapted from soffes/HotKey (`HotKeysController`, MIT, © 2017–2019 Sam Soffes)
/// and sindresorhus/KeyboardShortcuts (`HotKey.swift`, MIT, © Sindre Sorhus):
/// one shared Carbon event handler on the event dispatcher target routes
/// `kEventHotKeyPressed` to the registered handler by hot-key id.
///
/// Note: ⌥⌘D is also macOS's own "Turn Dock Hiding On/Off" shortcut. When the
/// system keeps it, registration still succeeds but the press goes to the
/// system; the user can turn the system shortcut off in System Settings →
/// Keyboard → Keyboard Shortcuts → Launchpad & Dock.
public final class CarbonHotKeyService: GlobalHotKeyRegistering {
    /// "HRBR"
    private static let signature: OSType = "HRBR".utf8.reduce(0) { ($0 << 8) + OSType($1) }

    private final class Entry {
        let ref: EventHotKeyRef
        let handler: () -> Void
        init(ref: EventHotKeyRef, handler: @escaping () -> Void) { self.ref = ref; self.handler = handler }
    }

    // Carbon calls back on the main thread; all state is main-thread only.
    private static var entries: [UInt32: Entry] = [:]
    private static var nextID: UInt32 = 0
    private static var eventHandler: EventHandlerRef?

    public init() {}

    public func register(_ combo: HotKeyCombo, handler: @escaping () -> Void) throws -> HarborSubscription {
        precondition(Thread.isMainThread, "Register hot keys on the main thread")
        Self.installHandlerIfNeeded()
        Self.nextID += 1
        let id = Self.nextID
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, EventHotKeyID(signature: Self.signature, id: id),
                                         GetEventDispatcherTarget(), 0, &ref)
        guard status == OSStatus(noErr), let ref else {
            if status == OSStatus(eventHotKeyExistsErr) { throw HotKeyError.alreadyTaken(combo.displayString) }
            throw HotKeyError.failed(combo.displayString, status: status)
        }
        Self.entries[id] = Entry(ref: ref, handler: handler)
        return HarborSubscription {
            let unregister = {
                guard let entry = Self.entries.removeValue(forKey: id) else { return }
                _ = UnregisterEventHotKey(entry.ref)
            }
            // Synchronously on the main thread: re-registering the same combination
            // right after cancelling (settings change) must not find it still taken.
            if Thread.isMainThread { unregister() } else { DispatchQueue.main.async(execute: unregister) }
        }
    }

    private static func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        var handlerRef: EventHandlerRef?
        let status = InstallEventHandler(GetEventDispatcherTarget(), carbonHotKeyHandler, ItemCount(1), &spec, nil, &handlerRef)
        if status == OSStatus(noErr) { eventHandler = handlerRef }
    }

    fileprivate static func handle(_ event: EventRef?) -> OSStatus {
        guard let event else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                       ByteCount(MemoryLayout<EventHotKeyID>.size), nil, &hotKeyID)
        guard status == OSStatus(noErr), hotKeyID.signature == signature, let entry = entries[hotKeyID.id] else {
            return OSStatus(eventNotHandledErr)
        }
        entry.handler()
        return OSStatus(noErr)
    }
}

private func carbonHotKeyHandler(_ call: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    CarbonHotKeyService.handle(event)
}
