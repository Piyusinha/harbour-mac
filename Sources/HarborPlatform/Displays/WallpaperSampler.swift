import AppKit
import ImageIO
import HarborCore

/// Reads a screen's desktop picture and turns it into a tint for Tinted glass
/// (`WallpaperTint` in HarborCore does the colour maths).
///
/// Cost: `sampleKey` is a URL lookup plus one `stat`; `sample` decodes a ≤ 64 px
/// thumbnail with ImageIO (JPEG/HEIC decoders subsample, so a 6K wallpaper never
/// decodes at full size) and draws it into a 48 × 48 RGBA bitmap. Run `sample` off
/// the main thread.
public enum WallpaperSampler {
    /// Side of the bitmap the histogram runs on.
    public static let sampleSide = 48

    /// The cheap "has it changed?" key: picture path and modification date.
    /// nil when macOS reports no picture (some dynamic/aerial wallpapers).
    @MainActor
    public static func sampleKey(for screen: NSScreen, screenID: String) -> WallpaperSampleKey? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        return WallpaperSampleKey(screenID: screenID, imagePath: url.path, modified: modified)
    }

    /// Decodes, downsamples and analyses the picture. nil if it can't be read
    /// (folder, video wallpaper, unreadable file) or has no usable colour.
    public static func sample(imageAt path: String, edge: DockPosition) -> RGBAColor? {
        guard let pixels = pixels(imageAt: path) else { return nil }
        return WallpaperTint.color(rgba: pixels, width: sampleSide, height: sampleSide, edge: edge)
    }

    /// RGBA bytes (top row first) of the picture squashed to `sampleSide`².
    public static func pixels(imageAt path: String) -> [UInt8]? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceShouldCache: false,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let side = sampleSide
        var buffer = [UInt8](repeating: 0, count: side * side * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let drawn: Bool = buffer.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? buffer : nil
    }
}
