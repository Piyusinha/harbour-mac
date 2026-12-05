import Foundation

/// Geometry of the dock window on a display, in AppKit screen coordinates
/// (origin bottom-left). Pure, so all positions are unit tested.
public enum DockGeometry {
    /// The panel spans the whole edge so pop-ups and magnification have room;
    /// clicks only reach it inside the interactive regions (see DockWindowController).
    /// - Parameters:
    ///   - screen: full display frame.
    ///   - thickness: panel depth perpendicular to the edge.
    public static func panelFrame(screen: HarborRect, position: DockPosition, thickness: Double) -> HarborRect {
        let t = min(thickness, position.isVertical ? screen.width : screen.height)
        switch position {
        case .bottom: return HarborRect(x: screen.minX, y: screen.minY, width: screen.width, height: t)
        case .left: return HarborRect(x: screen.minX, y: screen.minY, width: t, height: screen.height)
        case .right: return HarborRect(x: screen.maxX - t, y: screen.minY, width: t, height: screen.height)
        }
    }

    /// The thin strip at the edge that reveals a hidden dock.
    public static func revealZone(screen: HarborRect, position: DockPosition, depth: Double = 2) -> HarborRect {
        panelFrame(screen: screen, position: position, thickness: depth)
    }

    /// How far the dock content slides off screen when hidden.
    public static func hiddenOffset(dockDepth: Double, edgeOffset: Double) -> Double {
        dockDepth + edgeOffset + 12
    }

    /// Panel depth needed for a dock: body + magnification headroom + room for
    /// labels/pop-ups above it.
    public static func panelThickness(dockDepth: Double, iconSize: Double, magnification: MagnificationLevel, edgeOffset: Double, popupHeadroom: Double = 460) -> Double {
        let magnifyHeadroom = iconSize * magnification.amplitude + 40
        return edgeOffset + dockDepth + max(magnifyHeadroom, popupHeadroom)
    }

    /// Room the panel leaves beyond the dock for pop-ups, which are drawn inside
    /// the panel and clipped by it. Bottom docks: the tallest pop-up (a 10-file
    /// fan or a scrolling grid, ~430 pt with its gap). Side docks: pop-ups open
    /// sideways, and window previews are up to three cards wide (~712 pt).
    public static func popupHeadroom(for position: DockPosition) -> Double {
        position.isVertical ? 720 : 460
    }

    /// Centre of a pop-up along the dock's edge, moved so a pop-up `extent` long
    /// stays inside a panel `panelLength` long (with `margin` on both ends).
    public static func clampedPopupCenter(_ center: Double, extent: Double, panelLength: Double, margin: Double = 10) -> Double {
        let half = min(extent, panelLength) / 2
        return min(max(center, margin + half), max(margin + half, panelLength - margin - half))
    }

    /// Scales the icon size down so the dock fits the display (system Dock behaviour).
    /// - Parameters:
    ///   - requested: the user's icon size.
    ///   - contentLength: dock length along its edge at `requested` icon size (scales linearly with it).
    ///   - available: edge length available (screen width/height minus margins).
    ///   - minimum: never go below this size.
    public static func fittedIconSize(requested: Double, contentLength: Double, available: Double, minimum: Double = 24) -> Double {
        guard contentLength > available, contentLength > 0 else { return requested }
        return max(minimum, (requested * available / contentLength).rounded(.down))
    }

    /// Visual metrics for a dock at an icon size, mirroring the design canvas.
    public struct Metrics: Equatable, Sendable {
        public var iconSize: Double
        public var rowMode: RowMode
        /// Widget row height as a multiple of the icon size in two-row docks
        /// (`DockAppearance.widgetRowHeight`, canvas 1.2).
        public var widgetRowScale: Double
        public var cornerStyle: DockCornerStyle
        public init(iconSize: Double, rowMode: RowMode, widgetRowScale: Double = DockAppearance.defaultWidgetRowHeight,
                    cornerStyle: DockCornerStyle = .concentric) {
            self.iconSize = iconSize; self.rowMode = rowMode
            self.widgetRowScale = widgetRowScale.clamped(to: DockAppearance.widgetRowHeightRange)
            self.cornerStyle = cornerStyle
        }
        /// Metrics for an appearance (icon size, widget row height, corner style).
        public init(appearance: DockAppearance, iconSize: Double? = nil, rowMode: RowMode) {
            self.init(iconSize: iconSize ?? appearance.iconSize, rowMode: rowMode,
                      widgetRowScale: appearance.widgetRowHeight, cornerStyle: appearance.cornerStyle)
        }

        /// The same metrics at another icon size (used when fitting the dock to the display).
        public func withIconSize(_ size: Double) -> Metrics {
            var m = self; m.iconSize = size; return m
        }

        /// Widget row height ("unit"). Two-row docks use taller widgets
        /// (`widgetRowScale` × icon size); one-row docks match the icons.
        public var widgetUnit: Double { rowMode == .two ? (iconSize * widgetRowScale).rounded() : iconSize }
        public var itemGap: Double { (iconSize * 0.16).rounded() }
        public var padding: Double { (iconSize * 0.17).rounded() }
        public var rowGap: Double { (iconSize * 0.22).rounded() }
        public var widgetCornerRadius: Double { 20 * widgetUnit / 80 }
        /// Slab corner radius. Concentric (default): widget radius + `padding`, so
        /// the curves share a centre; uniform: same as widgets; compact: tight.
        public var cornerRadius: Double {
            switch cornerStyle {
            case .concentric: return (widgetCornerRadius + padding).rounded()
            case .uniform: return widgetCornerRadius.rounded()
            case .compact: return max(6, (iconSize * 0.16).rounded())
            }
        }
        public var dividerLength: Double { (iconSize * 0.7).rounded() }
        public var dividerMargin: Double { max(2, (iconSize * 0.04).rounded()) }
        public var indicatorOffset: Double { (iconSize * 0.12).rounded() }
        /// Hairline rim drawn outside the padding (canvas: `border: 1px`).
        public static let rimWidth: Double = DockSceneLayout.rimWidth
        /// Extra padding on the screen-edge side that leaves room for running dots (canvas: `padB = pad + 2`).
        public static let edgeExtraPadding: Double = DockSceneLayout.edgeExtraPadding
        /// Padding between the rim and the rows on the screen-edge side.
        public var edgePadding: Double { padding + Self.edgeExtraPadding }

        public func widgetMetrics(_ size: WidgetSize) -> WidgetMetrics {
            WidgetMetrics(unit: widgetUnit, size: size, gap: itemGap)
        }

        /// Resting extent of an item along the dock's main axis.
        public func extent(of content: DockItemContent) -> Double {
            switch content {
            case .divider: return 1 + 2 * dividerMargin
            case .spacer: return iconSize / 2
            case .widget(let w): return widgetMetrics(w.size).width
            case .app, .folder, .stack, .trash, .extensionItem, .minimizedWindow, .appOverflow: return iconSize
            }
        }

        /// Cross-axis extent of a row of items.
        public func rowDepth(_ contents: [DockItemContent]) -> Double {
            contents.contains { $0.isWidget } ? widgetUnit : iconSize
        }

        /// Resting length of a row.
        public func rowLength(_ contents: [DockItemContent]) -> Double {
            guard !contents.isEmpty else { return 0 }
            return contents.map(extent(of:)).reduce(0, +) + itemGap * Double(contents.count - 1)
        }

        /// Total dock body depth for the rows (padding included).
        public func bodyDepth(_ rows: [[DockItemContent]]) -> Double {
            let chrome = 2 * padding + Self.edgeExtraPadding + 2 * Self.rimWidth
            guard !rows.isEmpty else { return iconSize + chrome }
            return rows.map(rowDepth).reduce(0, +) + rowGap * Double(rows.count - 1) + chrome
        }

        public func bodyLength(_ rows: [[DockItemContent]]) -> Double {
            (rows.map(rowLength).max() ?? iconSize) + 2 * padding + 2 * Self.rimWidth
        }
    }
}

/// Which displays get a dock in each multi-display mode.
public enum DisplayPlacement {
    public static func displays(for mode: MultiDisplayMode, all: [DisplayInfo], pointer: (x: Double, y: Double)?) -> [DisplayInfo] {
        guard !all.isEmpty else { return [] }
        let main = all.first { $0.isMain } ?? all[0]
        switch mode {
        case .mainOnly: return [main]
        case .mirrored, .perDisplay: return all
        case .followPointer:
            guard let p = pointer, let hit = all.first(where: { $0.frame.contains(x: p.x, y: p.y) }) else { return [main] }
            return [hit]
        }
    }
}
