// Draws the DMG window background (600 × 400 pt, @1x and @2x): Harbor's sky,
// "Drag Harbor to Applications", and an arrow from the app (x 150) to Applications (x 450).
// Usage: swiftc -o /tmp/dmgbg scripts/make-dmg-background.swift && /tmp/dmgbg Resources/dmg
import AppKit

func render(scale: CGFloat, to path: String) {
    let W: CGFloat = 600, H: CGFloat = 400
    let size = NSSize(width: W * scale, height: H * scale)
    let image = NSImage(size: size)
    image.lockFocus()
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: scale, y: scale)
    // Soft sky-to-sea gradient, light enough for Finder's dark icon labels.
    let g = NSGradient(colors: [NSColor(srgbRed: 0.93, green: 0.96, blue: 1, alpha: 1),
                                NSColor(srgbRed: 0.80, green: 0.88, blue: 1, alpha: 1)])!
    g.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)
    // Gentle waves along the bottom.
    for (i, y) in [46.0, 30.0].enumerated() {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 0, y: y))
        for s in 0..<6 {
            let x0 = CGFloat(s) * 100, x1 = x0 + 100
            p.curve(to: NSPoint(x: x1, y: y), controlPoint1: NSPoint(x: x0 + 33, y: y + 7), controlPoint2: NSPoint(x: x0 + 66, y: y - 7))
        }
        NSColor(srgbRed: 0.25, green: 0.45, blue: 0.9, alpha: 0.16 - CGFloat(i) * 0.05).setStroke()
        p.lineWidth = 2.5
        p.stroke()
    }
    // Title and hint (top; Finder draws the icons at y ≈ 190 from the top).
    let title = NSAttributedString(string: "Harbor", attributes: [
        .font: NSFont.systemFont(ofSize: 30, weight: .bold), .foregroundColor: NSColor(srgbRed: 0.08, green: 0.16, blue: 0.38, alpha: 1)])
    title.draw(at: NSPoint(x: (W - title.size().width) / 2, y: H - 70))
    let hint = NSAttributedString(string: "Drag Harbor to Applications to install", attributes: [
        .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor(srgbRed: 0.2, green: 0.3, blue: 0.5, alpha: 0.85)])
    hint.draw(at: NSPoint(x: (W - hint.size().width) / 2, y: H - 96))
    // Arrow between the two icons (centres at x 150 and 450, y 190 from the top).
    let y = H - 190
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 232, y: y)); arrow.line(to: NSPoint(x: 362, y: y))
    arrow.lineWidth = 5; arrow.lineCapStyle = .round
    NSColor(srgbRed: 0.24, green: 0.48, blue: 0.95, alpha: 0.9).setStroke(); arrow.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 350, y: y + 13)); head.line(to: NSPoint(x: 368, y: y)); head.line(to: NSPoint(x: 350, y: y - 13))
    head.lineWidth = 5; head.lineCapStyle = .round; head.lineJoinStyle = .round; head.stroke()
    image.unlockFocus()
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
render(scale: 1, to: dir + "/background.png")
render(scale: 2, to: dir + "/background@2x.png")
