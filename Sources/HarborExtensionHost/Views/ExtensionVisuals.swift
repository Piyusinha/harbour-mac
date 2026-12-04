import SwiftUI
import HarborCore
import HarborSDK

/// Rounded-square icon for an extension, coloured from its id so each one is
/// recognisable even without custom artwork.
struct ExtensionIcon: View {
    let manifest: ExtensionManifest
    var size: CGFloat = 36

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
            .fill(LinearGradient(colors: [color.mixedColor(0.15, toward: .white), Color(rgba: color)], startPoint: .top, endPoint: .bottom))
            .overlay(
                Image(systemName: manifest.symbolName ?? defaultSymbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .overlay(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private var defaultSymbol: String {
        switch manifest.runtime {
        case .script: return "terminal"
        case .web: return "globe"
        case .native: return "swift"
        case .builtin: return "puzzlepiece.extension"
        }
    }

    private var color: RGBAColor {
        let palette = RGBAColor.tintSwatches
        var h: UInt64 = 1469598103934665603
        for b in manifest.id.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return palette[Int(h % UInt64(palette.count))]
    }
}

private extension RGBAColor {
    func mixedColor(_ amount: Double, toward other: RGBAColor) -> Color { Color(rgba: mixed(with: other, amount: amount)) }
}

/// The small status capsule shown next to an extension's name.
struct StatusPill: View {
    let status: ExtensionStatus

    var body: some View {
        Text(status.label.uppercased())
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(colors.bg))
            .foregroundStyle(colors.fg)
            .accessibilityLabel(Text("Status: \(status.label)"))
    }

    private var colors: (bg: Color, fg: Color) {
        switch status {
        case .enabled: return (Color.green.opacity(0.18), Color(red: 0.1, green: 0.5, blue: 0.2))
        case .disabled: return (Color.secondary.opacity(0.15), .secondary)
        case .needsPermission: return (Color.orange.opacity(0.2), Color(red: 0.7, green: 0.4, blue: 0))
        case .updateAvailable: return (Color.blue.opacity(0.16), Color.blue)
        case .incompatible, .error: return (Color.red.opacity(0.16), Color.red)
        }
    }
}

extension ExtensionPermission.Risk {
    var color: Color {
        switch self {
        case .low: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .medium: return Color(red: 0.04, green: 0.52, blue: 1)
        case .high: return Color(red: 1, green: 0.58, blue: 0.0)
        }
    }

    var label: String {
        switch self { case .low: return "Low risk"; case .medium: return "Personal data"; case .high: return "Powerful" }
    }
}

extension ExtensionPermission {
    /// One sentence on why an extension would need this, for the permission sheet.
    var explanation: String {
        switch self {
        case .network(let hosts): return hosts.isEmpty ? "Can send and receive data from any website." : "Can talk only to the listed servers."
        case .calendar: return "Can read event titles, times and locations."
        case .reminders: return "Can read your reminders."
        case .location: return "Gets your approximate location, e.g. for weather."
        case .mediaControl: return "Sees the current song and can play, pause and skip."
        case .systemStats: return "Reads usage numbers and the list of running apps."
        case .notifications: return "Can show banners in Notification Center."
        case .clipboard: return "Can read what you copy and replace it."
        case .runScript: return "Runs its script with your user's rights. Only allow extensions you trust."
        case .fileRead: return "Can read the files in these folders."
        case .automation: return "Can send commands to this app (macOS will also ask)."
        case .localSocket: return "Receives events from tools on this Mac through a private socket."
        case .accessibility: return "Can see, activate, hide and quit apps and windows."
        case .screenRecording: return "Can capture images of windows."
        }
    }
}
