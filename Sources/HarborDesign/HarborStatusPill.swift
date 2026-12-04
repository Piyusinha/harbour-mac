import SwiftUI
import HarborCore

/// A status pill ("Allowed", "Error", "Update"…) with a symbol and text in the
/// pill's hue made legible on it (`StatusPillStyle`), so the state is told by
/// word and shape, not colour alone, in light, dark and Increase Contrast.
public struct HarborStatusPill: View {
    public var text: String
    public var style: StatusPillStyle
    public var font: Font

    public init(_ text: String, style: StatusPillStyle, font: Font = .caption.weight(.semibold)) {
        self.text = text; self.style = style; self.font = font
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.harborAccessibility) private var options

    public var body: some View {
        let more = contrast == .increased || options.increaseContrast
        let c = style.colors(dark: colorScheme == .dark, increaseContrast: more)
        HStack(spacing: 3) {
            Image(systemName: style.symbolName).imageScale(.small).accessibilityHidden(true)
            Text(text)
        }
        .font(font)
        .lineLimit(1)
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(rgba: c.fill)))
        .overlay {
            if more { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(rgba: c.text), lineWidth: 1) }
        }
        .foregroundStyle(Color(rgba: c.text))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Status: \(text)"))
    }
}

/// A caption-sized warning or error line: symbol + text in a hue made legible
/// on the window (plain `.orange`/`.red` captions are under 3:1 on white).
public struct HarborStatusLabel: View {
    public var text: String
    public var style: StatusPillStyle
    public var symbolName: String?
    public var font: Font

    public init(_ text: String, style: StatusPillStyle = .warning, symbolName: String? = nil, font: Font = .caption) {
        self.text = text; self.style = style; self.symbolName = symbolName; self.font = font
    }

    @Environment(\.colorScheme) private var colorScheme

    public var body: some View {
        let surfaces = StatusPillStyle.surfaces(dark: colorScheme == .dark).map { [$0] }
        Label(text, systemImage: symbolName ?? style.symbolName)
            .font(font)
            .foregroundStyle(Color(rgba: ContrastMath.legibleText(style.hue, on: surfaces)))
    }
}
