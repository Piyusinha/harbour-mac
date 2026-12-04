import Foundation

/// Deep links into System Settings › Privacy & Security for each permission.
public enum SystemSettingsLinks {
    public static func url(for permission: SystemPermission) -> String {
        let base = "x-apple.systempreferences:com.apple.preference.security?"
        switch permission {
        case .accessibility: return base + "Privacy_Accessibility"
        case .screenRecording: return base + "Privacy_ScreenCapture"
        case .automationMusic, .automationSpotify: return base + "Privacy_Automation"
        case .calendar: return base + "Privacy_Calendars"
        case .location: return base + "Privacy_LocationServices"
        case .fullDiskAccess: return base + "Privacy_AllFiles"
        }
    }

    /// The bundle identifier an Automation permission targets.
    public static func automationTarget(for permission: SystemPermission) -> String? {
        switch permission {
        case .automationMusic: return "com.apple.Music"
        case .automationSpotify: return "com.spotify.client"
        default: return nil
        }
    }

    /// Why Harbor asks, shown in onboarding and Settings.
    public static func reason(for permission: SystemPermission) -> String {
        switch permission {
        case .accessibility: return "Read app badges from the system Dock and focus, minimise or close windows."
        case .screenRecording: return "Show live window previews when you hover an app."
        case .automationMusic: return "Show and control what's playing in Music."
        case .automationSpotify: return "Show and control what's playing in Spotify."
        case .calendar: return "Show your next event on the Calendar widget."
        case .location: return "Show local weather. Your location never leaves your Mac except to fetch the forecast."
        case .fullDiskAccess: return "Show the Trash contents and stacks for protected folders."
        }
    }
}
