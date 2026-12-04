import SwiftUI
import HarborCore
import HarborSDK

/// Design tokens shared by every Harbor surface. Values follow the approved
/// design canvas (macOS 26 Tahoe, Liquid Glass) and Apple's HIG.
public enum DesignTokens {
    public enum Spacing {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32
    }

    public enum Radius {
        public static let tooltip: CGFloat = 8
        public static let menu: CGFloat = 12
        public static let thumbnail: CGFloat = 12
        public static let stackPopover: CGFloat = 24
        public static let folderPopover: CGFloat = 28
        public static let previewPopover: CGFloat = 26
        /// Live-progress status pill above the dock.
        public static let statusPill: CGFloat = 14
        /// Fan labels and fan thumbnails in an open stack.
        public static let fanLabel: CGFloat = 7
        /// Rows inside stack pop-ups and hover cells in folder pop-ups.
        public static let popupRow: CGFloat = 12
        /// Apple app-icon corner ratio (continuous) ≈ 22.37 % of the icon size.
        public static let iconRatio: CGFloat = 0.2237
    }

    public enum Motion {
        public static let hover = Animation.spring(response: 0.22, dampingFraction: 0.82)
        /// Canvas: magnification eases over 160 ms.
        public static let magnify = Animation.interactiveSpring(response: 0.16, dampingFraction: 0.86)
        /// Canvas: the hover label appears 80 ms after the pointer settles.
        public static let labelDelay: Double = 0.08
        public static let label = Animation.easeOut(duration: 0.12).delay(labelDelay)
        public static let popover = Animation.spring(response: 0.32, dampingFraction: 0.86)
        public static let reveal = Animation.spring(response: 0.36, dampingFraction: 0.9)
        public static let wiggleAngle: Double = 1.3
    }

    public enum Shadow {
        // CSS `0 24px 60px` → SwiftUI radius ≈ blur / 2.
        public static let dock = (color: Color.black.opacity(0.26), radius: CGFloat(30), y: CGFloat(24))
        public static let dockContact = (color: Color.black.opacity(0.12), radius: CGFloat(4), y: CGFloat(2))
        public static let popover = (color: Color.black.opacity(0.30), radius: CGFloat(30), y: CGFloat(24))
        public static let tooltip = (color: Color.black.opacity(0.18), radius: CGFloat(7), y: CGFloat(4))
        public static let removeButton = (color: Color.black.opacity(0.35), radius: CGFloat(1.5), y: CGFloat(1))
        public static let badge = (color: Color.black.opacity(0.30), radius: CGFloat(1.5), y: CGFloat(1))
    }

    public enum Typography {
        public static let tooltip = Font.system(size: 13, weight: .medium)
        public static let popoverTitle = Font.system(size: 15, weight: .semibold)
        public static let popoverMeta = Font.system(size: 12)
        public static let popoverItem = Font.system(size: 11, weight: .medium)
        public static let link = Font.system(size: 12.5, weight: .medium)
        public static let statusPill = Font.system(size: 12, weight: .semibold)
        public static let fanLabel = Font.system(size: 11.5, weight: .medium)
        public static let previewTitle = Font.system(size: 12.5, weight: .medium)
        /// Canvas: `round(size × 0.19)`, weight 600, SF Pro (not rounded).
        public static func badge(iconSize: CGFloat) -> Font {
            .system(size: max(9, CGFloat(DockIconDecorationMetrics(iconSize: Double(iconSize)).badgeFontSize)), weight: .semibold)
        }
    }

    public enum Colors {
        public static let accent = Color(rgba: .systemBlue)
        public static let destructive = Color(red: 0.84, green: 0, blue: 0.08)
        /// #E0241A: a touch deeper than the system Dock's #FF3B30 (3.6:1) so the
        /// white count reaches 4.5:1 (`GlassTextContrastTests`).
        public static let badge = Color(red: 224 / 255, green: 36 / 255, blue: 26 / 255)
        public static let attention = Color(rgba: .systemOrange)
        public static let removeButton = Color(red: 72 / 255, green: 72 / 255, blue: 74 / 255).opacity(0.92)
        /// Status pills (progress, build) and the stack fan's file labels.
        public static let statusPill = Color(red: 30 / 255, green: 30 / 255, blue: 34 / 255).opacity(0.7)
        public static let fanLabel = Color(red: 30 / 255, green: 30 / 255, blue: 34 / 255).opacity(0.72)
        public static let success = Color(rgba: .systemGreen)
        /// Ring around the selected window-preview card (3 pt #0A84FF).
        public static let previewSelection = Color(rgba: .systemBlue)
    }
}
