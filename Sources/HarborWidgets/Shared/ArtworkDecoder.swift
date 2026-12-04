import AppKit
import ImageIO

/// Off-main-thread, downsampled image decoding for widget artwork.
enum ArtworkDecoder {
    /// Decodes `data` to a bitmap no larger than `maxPixelSize` on its longest side.
    /// The bitmap is decoded here (`ShouldCacheImmediately`), not lazily on the main
    /// thread at first draw. Returns nil for undecodable data.
    static func thumbnail(_ data: Data, maxPixelSize: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
