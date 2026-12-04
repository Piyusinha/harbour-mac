import AppKit
import HarborCore
import HarborPlatform

/// Indirection over HarborPlatform's IconProvider for onboarding thumbnails.
@MainActor
enum IconProviderBridge {
    static func icon(for app: AppReference, size: CGFloat = 64) -> NSImage {
        IconProvider.shared.icon(for: app, size: size)
    }
}
