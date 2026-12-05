// Adapted from Speak (https://github.com/mugoosse/speak), Sources/speak/AppDelegate.swift
// (installHotkey, handleFlags, handleKeyDown, paste). Copyright (C) 2026 Maxime Goossens.
// Licensed under the GNU Affero General Public License v3.0; see LICENSES/AGPL-3.0.txt and
// THIRD_PARTY_NOTICES.md. Modified for Harbor on 2026-12-06: a standalone class with
// callbacks, shortcut presets from HarborCore, and no shortcut recorder.

import AppKit
import ApplicationServices
import HarborCore

/// Watches the keyboard for the dictation shortcut.
///
/// A `CGEventTap`, not an `NSEvent` global monitor: on Apple silicon the fn (Globe)
/// key is consumed before it reaches `NSEvent`, so a monitor sees the ⇧ half of
/// fn + ⇧ and never the fn half. The tap sees fn as `maskSecondaryFn`. macOS only
/// allows the tap for apps trusted in Accessibility, which Harbor already is.
@MainActor
final class DictationHotKey {
    var shortcut: DictationShortcut = .default
    /// The shortcut was pressed.
    var onPress: (() -> Void)?
    /// Escape was pressed; return true to swallow it (only while recording).
    var onEscape: (() -> Bool)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var latch = DictationChordLatch()

    var isInstalled: Bool { tap != nil }
    /// True when the tap only listens (Input Monitoring without Accessibility):
    /// modifier chords work, but a key chord's key can't be swallowed.
    private(set) var isListenOnly = false

    /// Installs the tap. Returns false when macOS refuses it (Accessibility not granted).
    @discardableResult
    func install() -> Bool {
        guard tap == nil else { return true }
        // Without either access macOS still creates a tap, but disabled: it hears nothing.
        guard AXIsProcessTrusted() || CGPreflightListenEventAccess() else { return false }
        // Preferably not listen-only: a key chord's key (and Escape while recording) is
        // swallowed, so ⌥ Space doesn't also type a space. That needs Accessibility; with
        // only Input Monitoring, fall back to listening.
        if let t = makeTap(options: .defaultTap) { attach(t); isListenOnly = false; return true }
        if let t = makeTap(options: .listenOnly) { attach(t); isListenOnly = true; return true }
        return false
    }

    private func makeTap(options: CGEventTapOptions) -> CFMachPort? {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue) | CGEventMask(1 << CGEventType.keyDown.rawValue)
        return CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: options,
                                 eventsOfInterest: mask, callback: { _, type, event, ctx in
            guard let ctx else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<DictationHotKey>.fromOpaque(ctx).takeUnretainedValue()
            // The tap runs on the main run loop, so this is the main thread, in order.
            var swallow = false
            MainActor.assumeIsolated {
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    me.reenable()
                } else if type == .keyDown {
                    swallow = me.keyDown(Int(event.getIntegerValueField(.keyboardEventKeycode)), flags: event.flags.rawValue)
                } else if type == .flagsChanged {
                    me.flagsChanged(event.flags.rawValue)
                }
            }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    }

    private func attach(_ tap: CFMachPort) {
        self.tap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        source = src
    }

    /// Asks macOS for the access the shortcut needs: adds Harbor to Accessibility
    /// (with the system prompt) and Input Monitoring, which is how the right lists
    /// get an entry for this exact build.
    static func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        _ = CGRequestListenEventAccess()
        _ = CGRequestPostEventAccess()
    }

    func uninstall() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        latch = DictationChordLatch()
    }

    /// macOS turns off a tap whose callback ever runs long; turn it back on.
    private func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    private func flagsChanged(_ flags: UInt64) {
        guard !shortcut.usesKey else { return }
        if latch.flagsChanged(flags, shortcut: shortcut) { onPress?() }
    }

    /// True to swallow the key.
    private func keyDown(_ code: Int, flags: UInt64) -> Bool {
        if code == DictationShortcut.escapeKeyCode { return onEscape?() ?? false }
        guard shortcut.matchesKey(code: code, flags: flags) else { return false }
        onPress?()
        return true
    }

    /// ⌘V into whatever is focused.
    static func paste() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let v = CGKeyCode(9) // kVK_ANSI_V
        let down = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
