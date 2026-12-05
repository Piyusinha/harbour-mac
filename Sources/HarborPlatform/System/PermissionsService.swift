import AppKit
import ApplicationServices
import CoreLocation
import EventKit
import HarborCore

/// Reports and requests the macOS privacy permissions Harbor uses.
/// Every permission is optional: features degrade gracefully when denied.
public final class PermissionsService: NSObject, PermissionsProviding {
    private var locationManager: CLLocationManager?
    private var locationContinuation: CheckedContinuation<PermissionState, Never>?

    public override init() { super.init() }

    public func state(of permission: SystemPermission) -> PermissionState {
        switch permission {
        case .accessibility:
            return AXIsProcessTrusted() ? .granted : .notDetermined
        case .screenRecording:
            return CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
        case .calendar:
            return Self.map(EKEventStore.authorizationStatus(for: .event))
        case .location:
            return Self.map(CLLocationManager().authorizationStatus)
        case .automationMusic, .automationSpotify:
            guard let target = SystemSettingsLinks.automationTarget(for: permission) else { return .unknown }
            return Self.automationState(bundleID: target, ask: false)
        case .fullDiskAccess:
            // Heuristic used widely: TCC.db is only readable with Full Disk Access.
            let probe = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
            return FileManager.default.isReadableFile(atPath: probe) ? .granted : .denied
        }
    }

    public func request(_ permission: SystemPermission) async -> PermissionState {
        switch permission {
        case .accessibility:
            // The documented value of `kAXTrustedCheckOptionPrompt`. The constant is a non-audited
            // global `var` (imported as `Unmanaged<CFString>`, not concurrency-safe); the literal key
            // compiles the same whether or not an SDK audits it to `CFString`.
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options) ? .granted : .notDetermined
        case .screenRecording:
            return CGRequestScreenCaptureAccess() ? .granted : .denied
        case .calendar:
            do {
                let granted = try await EKEventStore().requestFullAccessToEvents()
                return granted ? .granted : .denied
            } catch {
                return .denied
            }
        case .location:
            return await requestLocation()
        case .automationMusic, .automationSpotify:
            guard let target = SystemSettingsLinks.automationTarget(for: permission) else { return .unknown }
            // AEDeterminePermissionToAutomateTarget blocks while the prompt is up: run off the main thread.
            return await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    cont.resume(returning: Self.automationState(bundleID: target, ask: true))
                }
            }
        case .fullDiskAccess:
            openSystemSettings(for: permission)
            return state(of: permission)
        }
    }

    public func openSystemSettings(for permission: SystemPermission) {
        guard let url = URL(string: SystemSettingsLinks.url(for: permission)) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Helpers

    static func map(_ status: EKAuthorizationStatus) -> PermissionState {
        switch status {
        case .fullAccess: return .granted   // `.authorized` (deprecated in 14) is an alias of `.fullAccess` (3)
        case .notDetermined: return .notDetermined
        case .denied, .restricted, .writeOnly: return .denied
        @unknown default: return .unknown
        }
    }

    static func map(_ status: CLAuthorizationStatus) -> PermissionState {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse: return .granted   // Harbor asks for when-in-use
        case .notDetermined: return .notDetermined
        case .denied, .restricted: return .denied
        @unknown default: return .unknown
        }
    }

    /// Apple Events permission for a target app. The target must be running to
    /// get a definite answer; otherwise `.unknown` (procNotFound, -600).
    static func automationState(bundleID: String, ask: Bool) -> PermissionState {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .unknown }
        let wildcard: AEEventClass = 0x2A2A_2A2A // '****' typeWildCard
        let status = AEDeterminePermissionToAutomateTarget(desc, wildcard, wildcard, ask)
        switch status {
        case 0: return .granted               // noErr
        case -1743: return .denied            // errAEEventNotPermitted
        case -1744: return .notDetermined     // errAEEventWouldRequireUserConsent
        default: return .unknown              // -600 procNotFound etc.
        }
    }

    private func requestLocation() async -> PermissionState {
        let current = state(of: .location)
        guard current == .notDetermined else { return current }
        return await withCheckedContinuation { cont in
            DispatchQueue.main.async {
                self.locationContinuation = cont
                let m = CLLocationManager()
                m.delegate = self
                self.locationManager = m
                m.requestWhenInUseAuthorization()
            }
        }
    }
}

extension PermissionsService: CLLocationManagerDelegate {
    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let state = Self.map(manager.authorizationStatus)
        guard state != .notDetermined, let cont = locationContinuation else { return }
        locationContinuation = nil
        cont.resume(returning: state)
    }
}
