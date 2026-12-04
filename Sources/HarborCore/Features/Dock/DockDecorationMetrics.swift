import Foundation

/// Sizes of everything drawn on or around a dock icon, as fractions of the
/// icon size, taken from the design canvas (AppIcon, Dock, States and
/// LiveDock boards). Pure, so the numbers are unit tested.
public struct DockIconDecorationMetrics: Equatable, Sendable {
    public var iconSize: Double
    public init(iconSize: Double) { self.iconSize = iconSize }

    // MARK: Icon

    /// Continuous corner radius of an icon tile (22.37 %).
    public var cornerRadius: Double { (iconSize * 0.2237 * 10).rounded() / 10 }
    /// Drop shadow under icon tiles (`0 0.04s 0.12s rgba(0,0,0,0.22)`); SwiftUI radius ≈ CSS blur / 2.
    public var shadowRadius: Double { iconSize * 0.06 }
    public var shadowY: Double { iconSize * 0.04 }
    public static let shadowOpacity: Double = 0.22

    // MARK: Badge

    /// Badge pill height and minimum width (32 %).
    public var badgeDiameter: Double { (iconSize * 0.32).rounded() }
    public var badgeFontSize: Double { (iconSize * 0.19).rounded() }
    public var badgeHorizontalPadding: Double { (iconSize * 0.07).rounded() }
    /// How far the badge pokes out past the icon's top and trailing edges.
    public var badgeOutset: Double { (iconSize * 0.06).rounded() }

    // MARK: Live progress (LiveDock board, 56 pt icon)

    /// Ring diameter (circle r = 15 of a 40-unit box drawn 30 pt wide → 22.5 pt).
    public var progressRingDiameter: Double { iconSize * 22.5 / 56 }
    /// Ring stroke (4 of 40 units at 30 pt → 3 pt).
    public var progressRingLineWidth: Double { iconSize * 3 / 56 }
    /// Bar inset from the icon's sides (7 pt) and bottom (5 pt).
    public var progressBarSideInset: Double { iconSize * 7 / 56 }
    public var progressBarBottomInset: Double { iconSize * 5 / 56 }
    public static let progressBarHeight: Double = 6
    public var progressBarWidth: Double { iconSize - 2 * progressBarSideInset }
    /// Build-status chip at the top-trailing corner (22 pt, 6 pt outside).
    public static let statusChipDiameter: Double = 22
    public static let statusChipOutset: Double = 6

    // MARK: Folder tile (3 × 3 mini icons on frosted glass)

    public var folderPadding: Double { (iconSize * 0.13).rounded() }
    public var folderGap: Double { max(1, (iconSize * 0.045).rounded()) }
    public var folderMiniRadius: Double { max(2, (iconSize * 0.05).rounded()) }
    public var folderCell: Double { max(0, (iconSize - 2 * folderPadding - 2 * folderGap) / 3) }

    // MARK: Chrome around the icon

    /// Running dot diameter.
    public static let indicatorDiameter: Double = 4
    /// Tooltip sits this far beyond the (magnified) icon.
    public static let tooltipGap: Double = 12
    /// Folder/stack pop-ups sit this far beyond the resting icon (`popB = size + 22`).
    public static let popupGap: Double = 22
    /// Edit-mode remove button: 20 pt circle, 7 pt outside the top-leading corner.
    public static let removeButtonDiameter: Double = 20
    public static let removeButtonOutset: Double = 7
    /// Edit-mode wiggle angle (degrees), alternating sign per item.
    public static let wiggleDegrees: Double = 1.3
    public static func wiggleSign(index: Int) -> Double { index % 2 == 0 ? -1 : 1 }
    /// Canvas tilt for the item at `index`: a fixed −1.3° / +1.3°, alternating.
    public static func wiggleTilt(index: Int) -> Double { wiggleSign(index: index) * wiggleDegrees }
    /// Amplitude of the optional "breathing" on top of the fixed tilt (degrees).
    public static let wiggleBreathDegrees: Double = 0.35
    /// Breathing period in seconds (slow, so it reads as alive rather than shaking).
    public static let wiggleBreathPeriod: Double = 1.6
    /// Angle at `time` (seconds). Without animation it is the fixed canvas tilt;
    /// with it, the tilt breathes by ±`wiggleBreathDegrees` (neighbours out of phase)
    /// and never crosses zero, so the alternation stays readable.
    public static func wiggleAngle(index: Int, time: Double, animated: Bool) -> Double {
        let tilt = wiggleTilt(index: index)
        guard animated else { return tilt }
        let phase = Double(index % 2) * Double.pi
        return tilt + wiggleSign(index: index) * wiggleBreathDegrees * sin(2 * Double.pi * time / wiggleBreathPeriod + phase)
    }
}

/// Badge text as the dock shows it: trimmed, empty hidden, counts capped at 99+.
public enum DockBadgeText {
    public static func display(_ raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if let n = Int(text), n > 99 { return "99+" }
        return text
    }
}

/// Classic stack fan (States board, "Stack open"): files rise in an arc beside
/// the stack, newest nearest, each tilted a little more and pushed a little
/// further out.
public enum StackFanGeometry {
    public struct Item: Equatable, Sendable {
        /// Clockwise tilt in degrees, about the item's trailing edge.
        public var rotationDegrees: Double
        /// Horizontal shift away from the stack's axis.
        public var shift: Double
        /// Distance above the first item.
        public var rise: Double
    }

    public static let thumbnailSize: Double = 34
    public static let thumbnailRadius: Double = 7
    public static let rowPitch: Double = 36

    /// Geometry of the `index`-th file (0 = newest, nearest the dock).
    public static func item(_ index: Int) -> Item {
        let i = Double(max(0, index))
        return Item(rotationDegrees: 3 * (i + 1), shift: i * i + 3 * i, rise: rowPitch * i)
    }
}
