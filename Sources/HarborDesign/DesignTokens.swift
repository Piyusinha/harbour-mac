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
        /// Apple app-icon corner ratio (continuous) ≈ 22.37 % of the icon size.
        public static let iconRatio: CGFloat = 0.2237
    }

    public enum Motion {
        public static let hover = Animation.spring(response: 0.22, dampingFraction: 0.82)
        public static let magnify = Animation.interactiveSpring(response: 0.18, dampingFraction: 0.86)
        public static let popover = Animation.spring(response: 0.32, dampingFraction: 0.86)
        public static let reveal = Animation.spring(response: 0.36, dampingFraction: 0.9)
        public static let wiggleAngle: Double = 1.3
    }

    public enum Shadow {
        public static let dock = (color: Color.black.opacity(0.26), radius: CGFloat(30), y: CGFloat(12))
        public static let popover = (color: Color.black.opacity(0.30), radius: CGFloat(30), y: CGFloat(12))
        public static let badge = (color: Color.black.opacity(0.30), radius: CGFloat(1.5), y: CGFloat(1))
    }

    public enum Typography {
        public static let tooltip = Font.system(size: 13, weight: .medium)
        public static let popoverTitle = Font.system(size: 15, weight: .semibold)
        public static let popoverMeta = Font.system(size: 12)
        public static let popoverItem = Font.system(size: 11, weight: .medium)
        public static let link = Font.system(size: 12.5, weight: .medium)
        public static func badge(iconSize: CGFloat) -> Font { .system(size: max(10, iconSize * 0.2), weight: .semibold, design: .rounded) }
    }

    public enum Colors {
        public static let accent = Color(rgba: .systemBlue)
        public static let destructive = Color(red: 0.84, green: 0, blue: 0.08)
        public static let badge = Color(red: 1, green: 0.23, blue: 0.19)
        public static let attention = Color(rgba: .systemOrange)
        public static let removeButton = Color(red: 72 / 255, green: 72 / 255, blue: 74 / 255).opacity(0.92)
    }
}
