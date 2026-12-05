// Draws Harbor's app icon (macOS icon grid, 1024 px). Regenerate the .icns with:
//   swiftc -o /tmp/make-icon scripts/make-icon.swift && /tmp/make-icon /tmp/icon-1024.png
//   then sips each size into Harbor.iconset/ and: iconutil -c icns Harbor.iconset -o Resources/AppIcon.icns
import AppKit
import CoreGraphics

// Harbor app icon, macOS grid: 1024 canvas, 824 body (inset 100), continuous corners.
let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.displayP3)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)        // top-left origin, y down

func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, a])!
}

/// Apple-style continuous-corner rounded rect (superellipse-like corners).
func squircle(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let k: CGFloat = 1.25    // continuous corners start a little earlier than a circular arc
    let rr = min(radius * k, min(r.width, r.height) / 2)
    let (x0, y0, x1, y1) = (r.minX, r.minY, r.maxX, r.maxY)
    let cpt = rr * 0.36
    p.move(to: CGPoint(x: x0 + rr, y: y0))
    p.addLine(to: CGPoint(x: x1 - rr, y: y0))
    p.addCurve(to: CGPoint(x: x1, y: y0 + rr), control1: CGPoint(x: x1 - cpt, y: y0), control2: CGPoint(x: x1, y: y0 + cpt))
    p.addLine(to: CGPoint(x: x1, y: y1 - rr))
    p.addCurve(to: CGPoint(x: x1 - rr, y: y1), control1: CGPoint(x: x1, y: y1 - cpt), control2: CGPoint(x: x1 - cpt, y: y1))
    p.addLine(to: CGPoint(x: x0 + rr, y: y1))
    p.addCurve(to: CGPoint(x: x0, y: y1 - rr), control1: CGPoint(x: x0 + cpt, y: y1), control2: CGPoint(x: x0, y: y1 - cpt))
    p.addLine(to: CGPoint(x: x0, y: y0 + rr))
    p.addCurve(to: CGPoint(x: x0 + rr, y: y0), control1: CGPoint(x: x0, y: y0 + cpt), control2: CGPoint(x: x0 + cpt, y: y0))
    p.closeSubpath()
    return p
}

func linear(_ path: CGPath, _ colors: [CGColor], _ locs: [CGFloat], from: CGPoint, to: CGPoint) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = squircle(body, 148)

// Drop shadow under the body (macOS icon shadow).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: c(0x000000, 0.35))
ctx.addPath(bodyPath); ctx.setFillColor(c(0x1A3E9E)); ctx.fillPath()
ctx.restoreGState()

// Sky to sea.
linear(bodyPath, [c(0x8FCBFF), c(0x4B8EF5), c(0x2457D6), c(0x13307F)], [0, 0.42, 0.7, 1],
       from: CGPoint(x: 512, y: 100), to: CGPoint(x: 512, y: 924))

ctx.saveGState(); ctx.addPath(bodyPath); ctx.clip()
// Soft evening glow, upper left.
let glow = CGGradient(colorsSpace: cs, colors: [c(0xFFF1CF, 0.42), c(0xFFF1CF, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 330, y: 250), startRadius: 0, endCenter: CGPoint(x: 330, y: 250), endRadius: 360, options: [])
// Horizon line where the sea starts.
ctx.setFillColor(c(0xFFFFFF, 0.10)); ctx.fill(CGRect(x: 100, y: 612, width: 824, height: 3))
// Waves: thin rounded lines on the water.
ctx.setLineCap(.round)
for (i, y) in [736.0, 790.0, 842.0].enumerated() {
    let inset = CGFloat(160 + i * 50)
    ctx.setStrokeColor(c(0xFFFFFF, 0.22 - CGFloat(i) * 0.05)); ctx.setLineWidth(10 - CGFloat(i) * 2)
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 100 + inset, y: y))
    let w = 824 - 2 * inset
    let steps = 4
    for s in 0..<steps {
        let x0 = 100 + inset + w * CGFloat(s) / CGFloat(steps)
        let x1 = 100 + inset + w * CGFloat(s + 1) / CGFloat(steps)
        path.addQuadCurve(to: CGPoint(x: x1, y: y), control: CGPoint(x: (x0 + x1) / 2, y: y + (s % 2 == 0 ? -12 : 12)))
    }
    ctx.addPath(path); ctx.strokePath()
}
ctx.restoreGState()

// The dock: a frosted glass slab on the water.
let slab = CGRect(x: 168, y: 540, width: 688, height: 168)
let slabPath = squircle(slab, 40)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 34, color: c(0x0A1A4A, 0.45))
ctx.addPath(slabPath); ctx.setFillColor(c(0xFFFFFF, 0.9)); ctx.fillPath()
ctx.restoreGState()
linear(slabPath, [c(0xFFFFFF, 0.96), c(0xE3EEFF, 0.9)], [0, 1], from: CGPoint(x: 512, y: slab.minY), to: CGPoint(x: 512, y: slab.maxY))
ctx.saveGState(); ctx.addPath(slabPath); ctx.setStrokeColor(c(0xFFFFFF, 0.9)); ctx.setLineWidth(3); ctx.strokePath(); ctx.restoreGState()

// App tiles: the second is lifted and larger, like magnification under the pointer.
struct Tile { var x: CGFloat; var size: CGFloat; var lift: CGFloat; var top: UInt32; var bottom: UInt32 }
let tileSize: CGFloat = 118, lifted: CGFloat = 158, gap: CGFloat = 30
let sizes: [CGFloat] = [tileSize, lifted, tileSize, tileSize]
let colors: [(UInt32, UInt32)] = [(0xFFA47A, 0xFF5E3A), (0x6BE891, 0x1FB862), (0xBFA2FF, 0x7652FF), (0x6FE0FF, 0x1E9BE6)]
let rowWidth = sizes.reduce(0, +) + gap * 3
var tx = slab.midX - rowWidth / 2
var tiles: [Tile] = []
for (n, size) in sizes.enumerated() {
    tiles.append(Tile(x: tx, size: size, lift: n == 1 ? 56 : 0, top: colors[n].0, bottom: colors[n].1))
    tx += size + gap
}
let baseline = slab.midY + 59
for t in tiles {
    let r = CGRect(x: t.x, y: baseline - t.size - t.lift, width: t.size, height: t.size)
    let p = squircle(r, t.size * 0.18)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: t.lift > 0 ? 16 : 6), blur: t.lift > 0 ? 26 : 12, color: c(0x0A1A4A, 0.32))
    ctx.addPath(p); ctx.setFillColor(c(t.bottom)); ctx.fillPath()
    ctx.restoreGState()
    linear(p, [c(t.top), c(t.bottom)], [0, 1], from: CGPoint(x: r.midX, y: r.minY), to: CGPoint(x: r.midX, y: r.maxY))
    // Glass sheen on the upper half.
    linear(p, [c(0xFFFFFF, 0.38), c(0xFFFFFF, 0)], [0, 0.55], from: CGPoint(x: r.midX, y: r.minY), to: CGPoint(x: r.midX, y: r.maxY))
}
// Running-app dot under the lifted tile.
ctx.setFillColor(c(0x2457D6, 0.85))
ctx.fillEllipse(in: CGRect(x: tiles[1].x + tiles[1].size / 2 - 9, y: slab.maxY - 28, width: 18, height: 18))

// Top highlight on the body edge.
ctx.saveGState(); ctx.addPath(bodyPath); ctx.clip()
ctx.addPath(squircle(body.insetBy(dx: 1.5, dy: 1.5), 147)); ctx.setStrokeColor(c(0xFFFFFF, 0.22)); ctx.setLineWidth(3); ctx.strokePath()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
