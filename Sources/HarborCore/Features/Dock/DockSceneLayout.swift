import Foundation

/// Computes where every part of the dock is drawn inside its panel.
///
/// Coordinates are SwiftUI panel coordinates (origin top-left, y down).
/// The dock body hugs one screen edge (`DockPosition`); "main" is the axis
/// along that edge, "cross" the distance away from the edge. Rows are ordered
/// away from the edge in reverse: the last row is nearest the edge (apps on top,
/// widgets below, as designed). Pure and deterministic, so it is unit tested.
public struct DockSceneLayout: Equatable, Sendable {
    /// Hairline rim outside the padding (canvas: `border: 1px`), on every side.
    public static let rimWidth: Double = 1
    /// Extra padding on the screen-edge side, room for the running dots (canvas: `padB = pad + 2`).
    public static let edgeExtraPadding: Double = 2

    public struct Item: Equatable, Sendable {
        public var mainExtent: Double
        public var crossExtent: Double
        public var magnifiable: Bool
        public init(mainExtent: Double, crossExtent: Double, magnifiable: Bool) {
            self.mainExtent = mainExtent; self.crossExtent = crossExtent; self.magnifiable = magnifiable
        }
    }

    public struct Input: Equatable, Sendable {
        public var rows: [[Item]]
        public var position: DockPosition
        public var panelWidth: Double
        public var panelHeight: Double
        public var iconSize: Double
        public var amplitude: Double
        public var gap: Double
        public var padding: Double
        public var rowGap: Double
        public var edgeOffset: Double
        /// Pointer in panel coordinates, or nil when outside.
        public var pointer: (x: Double, y: Double)?
        /// How far the dock is slid towards the edge (0 = fully shown).
        public var hiddenOffset: Double

        public init(rows: [[Item]], position: DockPosition, panelWidth: Double, panelHeight: Double, iconSize: Double, amplitude: Double,
                    gap: Double, padding: Double, rowGap: Double, edgeOffset: Double, pointer: (x: Double, y: Double)? = nil, hiddenOffset: Double = 0) {
            self.rows = rows; self.position = position; self.panelWidth = panelWidth; self.panelHeight = panelHeight
            self.iconSize = iconSize; self.amplitude = amplitude; self.gap = gap; self.padding = padding
            self.rowGap = rowGap; self.edgeOffset = edgeOffset; self.pointer = pointer; self.hiddenOffset = hiddenOffset
        }

        public static func == (l: Input, r: Input) -> Bool {
            l.rows == r.rows && l.position == r.position && l.panelWidth == r.panelWidth && l.panelHeight == r.panelHeight &&
            l.iconSize == r.iconSize && l.amplitude == r.amplitude && l.gap == r.gap && l.padding == r.padding &&
            l.rowGap == r.rowGap && l.edgeOffset == r.edgeOffset && l.hiddenOffset == r.hiddenOffset &&
            l.pointer?.x == r.pointer?.x && l.pointer?.y == r.pointer?.y
        }
    }

    /// Dock body (the glass slab), including magnification growth.
    public var body: HarborRect
    /// Resting body, used for hit testing when not hovered.
    public var restingBody: HarborRect
    /// Frames of every item, per row.
    public var items: [[HarborRect]]
    /// Magnification scale per item (1 for non-magnifiable).
    public var scales: [[Double]]
    public var hoveredRow: Int?
    /// (row, index) of the item under the pointer.
    public var hoveredItem: (row: Int, index: Int)?
    /// Body plus the space magnified icons and labels grow into.
    public var interactiveRect: HarborRect
    /// Where the hovered dock takes the pointer and clicks: the body, plus each tile's
    /// actual (magnified) rect widened by half a gap so moving between icons doesn't
    /// drop out. Empty space above the dock isn't included, so a click there reaches
    /// the app underneath (it used to be swallowed by `interactiveRect`'s full band).
    public var hoverRegions: [HarborRect]

    public static func == (l: DockSceneLayout, r: DockSceneLayout) -> Bool {
        l.body == r.body && l.restingBody == r.restingBody && l.items == r.items && l.scales == r.scales &&
        l.hoveredRow == r.hoveredRow && l.hoveredItem?.row == r.hoveredItem?.row && l.hoveredItem?.index == r.hoveredItem?.index &&
        l.interactiveRect == r.interactiveRect
    }

    public init(_ input: Input) {
        let rows = input.rows
        let vertical = input.position.isVertical
        let mainLength = vertical ? input.panelHeight : input.panelWidth
        let pad = input.padding

        let restLengths = rows.map { row in row.isEmpty ? 0 : row.map(\.mainExtent).reduce(0, +) + input.gap * Double(row.count - 1) }
        let depths = rows.map { row in row.map(\.crossExtent).max() ?? input.iconSize }
        let maxRest = restLengths.max() ?? input.iconSize
        let rim = Self.rimWidth
        let bodyRestLength = maxRest + 2 * pad + 2 * rim
        let bodyRestStart = (mainLength - bodyRestLength) / 2
        let bodyDepth = (depths.isEmpty ? input.iconSize : depths.reduce(0, +)) + input.rowGap * Double(max(0, rows.count - 1))
            + 2 * pad + Self.edgeExtraPadding + 2 * rim
        let bodyNear = input.edgeOffset - input.hiddenOffset

        // Distance from the edge to each row's near side.
        var nears = [Double](repeating: 0, count: rows.count)
        var c = bodyNear + rim + pad + Self.edgeExtraPadding
        for r in stride(from: rows.count - 1, through: 0, by: -1) {
            nears[r] = c
            c += depths[r] + input.rowGap
        }
        let rowOrigins = restLengths.map { bodyRestStart + rim + pad + (maxRest - $0) / 2 }

        // Pointer in main/cross terms.
        var pm: Double?, pc: Double?
        if let p = input.pointer {
            switch input.position {
            case .bottom: pm = p.x; pc = input.panelHeight - p.y
            case .left: pm = p.y; pc = p.x
            case .right: pm = p.y; pc = input.panelWidth - p.x
            }
        }

        // Which row is hovered.
        var hovered: Int?
        if let pm, let pc, !rows.isEmpty,
           pm >= bodyRestStart - input.iconSize, pm <= bodyRestStart + bodyRestLength + input.iconSize {
            for r in 0..<rows.count {
                let isNearest = r == rows.count - 1
                let isFarthest = r == 0
                let low = isNearest ? -Double.infinity : nears[r] - input.rowGap / 2
                let high = isFarthest ? nears[r] + depths[r] * (1 + input.amplitude) + 8 : nears[r] + depths[r] + input.rowGap / 2
                if pc >= low && pc <= high { hovered = r; break }
            }
        }

        var itemRects: [[HarborRect]] = []
        var scales: [[Double]] = []
        var unionMin = bodyRestStart + rim + pad, unionMax = bodyRestStart + bodyRestLength - pad - rim
        var hoveredItem: (Int, Int)?
        var maxCross = bodyNear + bodyDepth

        for (r, row) in rows.enumerated() {
            let mag = Magnification(baseSize: input.iconSize, amplitude: input.amplitude)
            let pointerInRow: Double? = (hovered == r && pm != nil) ? pm! - rowOrigins[r] : nil
            let lay = mag.layout(widths: row.map(\.mainExtent), magnifiable: row.map(\.magnifiable), gap: input.gap, pointer: pointerInRow)
            var rects: [HarborRect] = []
            for (i, item) in row.enumerated() {
                let s = lay.scales[i]
                let m0 = rowOrigins[r] + lay.offsets[i]
                let ml = item.mainExtent * s
                let cl = item.crossExtent * s
                rects.append(Self.rect(main: m0, mainLength: ml, cross: nears[r], crossLength: cl, input: input))
                unionMin = min(unionMin, m0); unionMax = max(unionMax, m0 + ml)
                maxCross = max(maxCross, nears[r] + cl)
                if let pm, hovered == r, pm >= m0 - input.gap / 2, pm <= m0 + ml + input.gap / 2, hoveredItem == nil { hoveredItem = (r, i) }
            }
            itemRects.append(rects)
            scales.append(lay.scales)
        }

        let bodyStart = min(bodyRestStart, unionMin - pad - rim)
        let bodyEnd = max(bodyRestStart + bodyRestLength, unionMax + pad + rim)
        self.body = Self.rect(main: bodyStart, mainLength: bodyEnd - bodyStart, cross: bodyNear, crossLength: bodyDepth, input: input)
        self.restingBody = Self.rect(main: bodyRestStart, mainLength: bodyRestLength, cross: bodyNear, crossLength: bodyDepth, input: input)
        self.items = itemRects
        self.scales = scales
        self.hoveredRow = hovered
        self.hoveredItem = hoveredItem
        let headroom = input.iconSize * input.amplitude + 34
        let interactiveDepth = max(bodyDepth + headroom, maxCross - bodyNear + 34)
        self.interactiveRect = Self.rect(main: bodyStart, mainLength: bodyEnd - bodyStart, cross: bodyNear, crossLength: interactiveDepth, input: input)
        let half = input.gap / 2
        self.hoverRegions = [body] + itemRects.joined().map { r in
            vertical ? HarborRect(x: r.x, y: r.y - half, width: r.width, height: r.height + input.gap)
                     : HarborRect(x: r.x - half, y: r.y, width: r.width + input.gap, height: r.height)
        }
    }

    /// Maps (main, cross) to a panel rect.
    static func rect(main m0: Double, mainLength ml: Double, cross c0: Double, crossLength cl: Double, input: Input) -> HarborRect {
        switch input.position {
        case .bottom: return HarborRect(x: m0, y: input.panelHeight - c0 - cl, width: ml, height: cl)
        case .left: return HarborRect(x: c0, y: m0, width: cl, height: ml)
        case .right: return HarborRect(x: input.panelWidth - c0 - cl, y: m0, width: cl, height: ml)
        }
    }

    /// Insertion index for a drag along a row (pointer in panel coordinates),
    /// ignoring the dragged item itself.
    public func insertionIndex(row: Int, excluding dragged: Int, pointer: (x: Double, y: Double), position: DockPosition) -> Int {
        guard items.indices.contains(row) else { return 0 }
        let frames: [(minX: Double, width: Double)] = items[row].enumerated().compactMap { i, r in
            guard i != dragged else { return nil }
            return position.isVertical ? (r.minY, r.height) : (r.minX, r.width)
        }
        return DropIndexCalculator.insertionIndex(frames: frames, pointerX: position.isVertical ? pointer.y : pointer.x)
    }
}
