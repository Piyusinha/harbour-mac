import Foundation

/// Decides which frames of an animated image to decode so the decoded frames fit
/// a memory budget. Every decoded frame is a full RGBA bitmap, so a 300-frame
/// GIF at 512 px is ~300 MB; this keeps the GIF widget to a few tens of MB by
/// dropping frames evenly and folding the dropped frames' delays into the kept
/// ones (the loop keeps its real-time length).
public struct AnimationFramePlan: Equatable, Sendable {
    /// Source frame indices to decode, ascending.
    public var indices: [Int]
    /// Display duration of each kept frame (same count as `indices`).
    public var delays: [TimeInterval]

    /// Default budget for one GIF widget instance.
    public static let defaultMaxBytes = 40 * 1024 * 1024
    /// Hard cap on decoded frames regardless of size.
    public static let defaultMaxFrames = 150
    /// Never redraw faster than this (frames shorter than this are merged on screen anyway).
    public static let minimumFrameInterval: TimeInterval = 1.0 / 30

    public init(indices: [Int], delays: [TimeInterval]) {
        self.indices = indices; self.delays = delays
    }

    /// Bytes for one decoded RGBA frame.
    public static func bytesPerFrame(width: Int, height: Int) -> Int { max(1, width) * max(1, height) * 4 }

    /// Decoded size of a `width`×`height` image whose longest side is capped at `maxPixelSize`.
    public static func fittedSize(width: Int, height: Int, maxPixelSize: Int) -> (width: Int, height: Int) {
        let w = max(1, width), h = max(1, height)
        let longest = max(w, h)
        guard longest > maxPixelSize, maxPixelSize > 0 else { return (w, h) }
        let scale = Double(maxPixelSize) / Double(longest)
        return (max(1, Int((Double(w) * scale).rounded())), max(1, Int((Double(h) * scale).rounded())))
    }

    /// - Parameters:
    ///   - delays: per-source-frame delays (count = number of source frames).
    ///   - frameBytes: decoded bytes per frame.
    public static func make(delays: [TimeInterval], frameBytes: Int,
                            maxBytes: Int = defaultMaxBytes, maxFrames: Int = defaultMaxFrames) -> AnimationFramePlan {
        let count = delays.count
        guard count > 0 else { return AnimationFramePlan(indices: [], delays: []) }
        let byBudget = max(1, maxBytes / max(1, frameBytes))
        let allowed = max(1, min(count, maxFrames, byBudget))
        let stride = Int((Double(count) / Double(allowed)).rounded(.up))
        var indices: [Int] = []
        var kept: [TimeInterval] = []
        var i = 0
        while i < count {
            indices.append(i)
            let end = min(count, i + stride)
            kept.append(delays[i..<end].reduce(0, +))
            i = end
        }
        return AnimationFramePlan(indices: indices, delays: kept)
    }

    /// Redraw interval for a TimelineView: the shortest kept delay, but never faster
    /// than `minimumFrameInterval` and never slower than 1 s.
    public var redrawInterval: TimeInterval {
        let shortest = delays.filter { $0 > 0 }.min() ?? 0.1
        return min(1, max(Self.minimumFrameInterval, shortest))
    }
}
