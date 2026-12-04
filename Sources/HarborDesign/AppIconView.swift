import SwiftUI
import AppKit

/// Draws an app icon image at a size. Real macOS icons already carry their
/// squircle mask and shadow, so the image is drawn unclipped; only images that
/// are not icons (e.g. file thumbnails) should use `masked: true`.
public struct AppIconView: View {
    public var image: NSImage
    public var size: CGFloat
    public var masked: Bool

    public init(image: NSImage, size: CGFloat, masked: Bool = false) {
        self.image = image; self.size = size; self.masked = masked
    }

    public var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(masked ? AnyShape(SquircleShape()) : AnyShape(Rectangle()))
            .accessibilityHidden(true)
    }
}

/// A generic squircle icon drawn from an SF Symbol on a gradient, used for
/// folders, extension dock items and placeholders while real icons load.
public struct SymbolIconView: View {
    public var symbolName: String
    public var colors: [Color]
    public var size: CGFloat
    public var symbolColor: Color

    public init(symbolName: String, colors: [Color], size: CGFloat, symbolColor: Color = .white) {
        self.symbolName = symbolName; self.colors = colors; self.size = size; self.symbolColor = symbolColor
    }

    public var body: some View {
        ZStack {
            SquircleShape().fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
            SquircleShape().strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
            Image(systemName: symbolName)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(symbolColor)
        }
        .frame(width: size * 0.84, height: size * 0.84)
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.18), radius: size * 0.04, x: 0, y: size * 0.02)
        .accessibilityHidden(true)
    }
}
