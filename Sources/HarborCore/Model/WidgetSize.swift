import Foundation

/// WidgetKit-style size classes. In the dock a widget is always one row tall;
/// the size class sets its width in "cells" (S = 1, M = 2, L = 3), matching the
/// design canvas.
public enum WidgetSize: String, Codable, CaseIterable, Hashable, Sendable, Comparable {
    case small = "S"
    case medium = "M"
    case large = "L"

    public var cellSpan: Int {
        switch self { case .small: return 1; case .medium: return 2; case .large: return 3 }
    }

    public var displayName: String {
        switch self { case .small: return "Small"; case .medium: return "Medium"; case .large: return "Large" }
    }

    public static func < (l: WidgetSize, r: WidgetSize) -> Bool { l.cellSpan < r.cellSpan }
}

/// Geometry for a widget at a given dock unit (row height).
public struct WidgetMetrics: Hashable, Sendable {
    public var unit: Double
    public var size: WidgetSize
    public var gap: Double

    public init(unit: Double, size: WidgetSize, gap: Double) {
        self.unit = unit; self.size = size; self.gap = gap
    }

    public var height: Double { unit }
    /// Width = span × unit + the gaps that span swallows, so a Medium widget lines
    /// up with two Small widgets side by side.
    public var width: Double { Double(size.cellSpan) * unit + Double(size.cellSpan - 1) * gap }
    /// Apple widgets use ~20pt corners at 80pt height; scale proportionally.
    public var cornerRadius: Double { (20.0 * unit / 80.0).rounded() }
    /// Inner padding (WidgetKit uses 16pt at 170pt; we use ~14% of the unit, min 8).
    public var padding: Double { max(8, (unit * 0.14).rounded()) }
    /// Concentric radius for content inset by `padding`.
    public var innerCornerRadius: Double { max(4, cornerRadius - padding / 2) }
}
