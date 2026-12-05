import SwiftUI
import HarborSDK

/// Who sits on the dock while you dictate (design canvas, board 12 "Dictation buddy").
public enum DictationBuddy: String, CaseIterable {
    case mochi = "Mochi", bolt = "Bolt", ace = "Ace", rex = "Rex"

    /// Settings value → buddy; "None" (or anything unknown) → nil.
    static func named(_ name: String?) -> DictationBuddy? { name.flatMap(DictationBuddy.init(rawValue:)) }
}

/// What the buddy is acting out.
enum BuddyMood: Equatable { case listening, writing, pasted, attention }

/// The buddy sitting on the dock's edge above the Dictation tile, with a speech
/// bubble. Drawn on a 64 × 76 pt grid (the canvas's units), scaled with the dock.
/// Pops up from behind the dock when dictation starts and leaves when it's done.
struct DictationBuddyTopper: View {
    @ObservedObject var controller: DictationController
    let buddy: () -> DictationBuddy?
    @Environment(\.harborTopperScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        if let who = buddy(), let mood = mood {
            // The figure alone decides the size and position, so he always sits centred
            // over the Dictation tile; the bubble hangs off to his right and grows that
            // way, never pushing him along (long live text used to shove him off the dock).
            BuddyFigure(buddy: who, mood: mood, reduceMotion: reduceMotion)
                .frame(width: 64, height: 76)
                .scaleEffect(scale, anchor: .bottomLeading)
                .frame(width: 64 * scale, height: 76 * scale, alignment: .bottomLeading)
                .overlay(alignment: .topLeading) {
                    BuddyBubble(text: bubble(mood), color: hue(mood), scale: scale)
                        .alignmentGuide(.leading) { _ in -60 * scale }
                        .alignmentGuide(.top) { _ in -2 * scale }
                }
            // Bottom of the figure (76) is below the seat (56): the legs hang over the glass.
            .offset(y: 20 * scale)
            // Pops up from behind the dock with a springy hop.
            .offset(y: shown || reduceMotion ? 0 : 36 * scale)
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { shown = true } }
            .onDisappear { shown = false }
            .id(who)
        }
    }

    private var mood: BuddyMood? {
        switch controller.phase {
        case .idle: return nil
        case .starting, .listening: return .listening
        case .transcribing: return .writing
        case .pasted: return .pasted
        case .attention: return .attention
        }
    }

    private func bubble(_ mood: BuddyMood) -> String {
        switch mood {
        case .listening:
            // The last few words only: the bubble stays small however long you talk.
            if let live = controller.liveText, !live.isEmpty { return "“…" + Self.lastWords(live, maxLength: 24) + "”" }
            return "I'm listening…"
        case .writing: return "Writing it down…"
        case .pasted: return "Pasted!"
        case .attention:
            if case .attention(let p) = controller.phase, p == .accessibility { return "Click me to allow the shortcut" }
            return "Hmm, I can't hear you"
        }
    }

    /// The tail of `text` cut at a word boundary, at most `maxLength` characters.
    static func lastWords(_ text: String, maxLength: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > maxLength else { return trimmed }
        let tail = String(trimmed.suffix(maxLength))
        if let space = tail.firstIndex(of: " ") { return String(tail[tail.index(after: space)...]) }
        return tail
    }

    private func hue(_ mood: BuddyMood) -> Color {
        switch mood {
        case .listening: return Color(hex: 0xD70015)
        case .writing: return Color(hex: 0x0058D0)
        case .pasted: return Color(hex: 0x248A3D)
        case .attention: return Color(hex: 0xC93400)
        }
    }
}

private struct BuddyBubble: View {
    let text: String
    let color: Color
    let scale: CGFloat
    var body: some View {
        Text(text)
            .font(.system(size: 11 * scale, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 8 * scale).padding(.vertical, 4 * scale)
            .background(UnevenRoundedRectangle(topLeadingRadius: 11 * scale, bottomLeadingRadius: 3 * scale,
                                               bottomTrailingRadius: 11 * scale, topTrailingRadius: 11 * scale, style: .continuous)
                .fill(Color.white.opacity(0.95))
                .shadow(color: .black.opacity(0.16), radius: 6 * scale, y: 3 * scale))
            .fixedSize()
    }
}

// MARK: - The figure

/// One character in one mood, animated from the clock (no stored animation state).
private struct BuddyFigure: View {
    let buddy: DictationBuddy
    let mood: BuddyMood
    let reduceMotion: Bool

    var body: some View {
        if reduceMotion {
            figure(t: 0.3)
        } else {
            TimelineView(.animation) { context in
                figure(t: context.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private var look: BuddyLook { BuddyLook.of(buddy) }

    @ViewBuilder private func figure(t: Double) -> some View {
        let L = look
        let swing = sin(t * 2 * .pi / 1.1) * 22
        ZStack(alignment: .topLeading) {
            if buddy == .rex {
                Triangle(kind: .rightSlope).fill(Color(hex: 0x4FB860)).at(1, 38, 16, 12)
            }
            leg(L, swing: swing).at(22, 50, 6, 17, rotate: swing, anchor: UnitPoint(x: 0.5, y: 0.05))
            leg(L, swing: -swing).at(36, 50, 6, 17, rotate: -swing, anchor: UnitPoint(x: 0.5, y: 0.05))
            headwear(L, t: t)
            RoundedRectangle(cornerRadius: L.bodyRadius, style: .continuous)
                .fill(L.body)
                .overlay(RoundedRectangle(cornerRadius: L.bodyRadius, style: .continuous)
                    .fill(RadialGradient(colors: [.clear, L.shade.opacity(0.28)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 8, endRadius: 30)))
                .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
                .at(10, 14, 44, 42)
            face(L, t: t)
            moodParts(L, t: t)
        }
        .frame(width: 64, height: 76, alignment: .topLeading)
        .modifier(BodyMotion(mood: mood, t: t))
    }

    private func leg(_ L: BuddyLook, swing: Double) -> some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(L.limb).frame(width: 6, height: 13).frame(maxHeight: .infinity, alignment: .top)
            Capsule().fill(L.shoe)
                .overlay(alignment: .bottom) { if buddy == .ace { Rectangle().fill(Color(hex: 0xE53935)).frame(height: 1.5) } }
                .clipShape(Capsule())
                .frame(width: 10, height: 6)
        }
        .frame(width: 10, height: 17)
    }

    @ViewBuilder private func headwear(_ L: BuddyLook, t: Double) -> some View {
        switch buddy {
        case .mochi:
            ForEach([12.0, 40.0], id: \.self) { x in
                Circle().fill(RadialGradient(colors: [Color(hex: 0xFFF7F0), Color(hex: 0xF2CDB6)], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 7))
                    .overlay(Circle().fill(Color(hex: 0xFFC7D2)).padding(3))
                    .at(x, 11, 12, 12)
            }
            Capsule().fill(Color(hex: 0x6CBF6A)).at(31, 6, 2, 8)
            Ellipse().fill(Color(hex: 0x8FDB7E)).at(32, 2, 9, 6, rotate: -15)
        case .bolt:
            Rectangle().fill(Color(hex: 0x7D8DA6)).at(31, 5, 2, 10)
            Circle().fill(Color(hex: 0xFF4D57)).shadow(color: Color(hex: 0xFF4D57).opacity(0.8), radius: 2.5)
                .opacity(sin(t * 2 * .pi / 1.6) > 0 ? 1 : 0.35)
                .at(28.5, 1, 7, 7)
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x9AAAC2)).at(6, 28, 6, 9)
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x9AAAC2)).at(52, 28, 6, 9)
        case .rex:
            Triangle(kind: .peak).fill(Color(hex: 0xFFB547)).at(17, 8, 9, 9)
            Triangle(kind: .peak).fill(Color(hex: 0xFFB547)).at(27, 5, 10, 11)
            Triangle(kind: .peak).fill(Color(hex: 0xFFB547)).at(38, 8, 9, 9)
        case .ace:
            EmptyView()
        }
    }

    @ViewBuilder private func face(_ L: BuddyLook, t: Double) -> some View {
        let happy = mood == .pasted && buddy != .ace
        let pupilDX: CGFloat = mood == .listening ? CGFloat(2 + sin(t * 2 * .pi / 2.6)) : 0
        let pupilDY: CGFloat = mood == .writing ? 3 : (mood == .attention ? -1 : 0)
        switch buddy {
        case .rex:
            Ellipse().fill(Color(hex: 0xE6FFC8).opacity(0.55)).at(20, 41, 24, 14)
        case .ace:
            UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 5, bottomTrailingRadius: 5, topTrailingRadius: 21)
                .fill(RadialGradient(colors: [Color(hex: 0xFF8A80), Color(hex: 0xE53935), Color(hex: 0xB71C1C)], center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: 26))
                .at(11, 9, 42, 17)
            UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 1, topTrailingRadius: 1)
                .fill(Color(hex: 0xB71C1C)).at(3, 21, 16, 5)
            Capsule().fill(Color.white).at(30, 8, 4, 3)
        case .bolt:
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2A3347), Color(hex: 0x141A26)], startPoint: .top, endPoint: .bottom))
                .at(15, 23, 34, 24)
        case .mochi:
            EmptyView()
        }
        if happy {
            HappyArc().stroke(L.eyeInk, style: StrokeStyle(lineWidth: 2, lineCap: .round)).at(18, 31, 9, 6)
            HappyArc().stroke(L.eyeInk, style: StrokeStyle(lineWidth: 2, lineCap: .round)).at(37, 31, 9, 6)
        } else if buddy == .bolt {
            ForEach([21.0, 36.0], id: \.self) { x in
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x5CF2FF)).shadow(color: Color(hex: 0x5CF2FF), radius: 2.5)
                    .at(x + pupilDX * 0.5, 29 + pupilDY * 0.5, 7, 8)
            }
        } else if buddy != .ace {
            ForEach([19.0, 37.0], id: \.self) { x in
                Ellipse().fill(Color(hex: 0x2B2340)).at(x, 30, 8, 9)
                Circle().fill(Color.white).at(x + 1.5 + pupilDX * 0.5, 31.5 + pupilDY * 0.5, 3, 3)
            }
        }
        if buddy == .ace {
            ForEach([14.0, 35.0], id: \.self) { x in
                UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 7, bottomTrailingRadius: 7, topTrailingRadius: 3)
                    .fill(LinearGradient(colors: [Color(hex: 0x3A3A44), Color(hex: 0x0C0C10)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(alignment: .topLeading) {
                        Capsule().fill(Color.white.opacity(0.55)).frame(width: 6, height: 2).rotationEffect(.degrees(-15)).offset(x: 3, y: 2)
                    }
                    .at(x, 28, 15, 9)
            }
            Rectangle().fill(Color(hex: 0x0C0C10)).at(28, 30, 8, 2)
        }
        if L.cheeks {
            Ellipse().fill(Color(hex: 0xFF8CAA).opacity(0.55)).at(14, 40, 7, 4)
            Ellipse().fill(Color(hex: 0xFF8CAA).opacity(0.55)).at(43, 40, 7, 4)
        }
    }

    @ViewBuilder private func moodParts(_ L: BuddyLook, t: Double) -> some View {
        let m = L.mouthTop
        switch mood {
        case .listening:
            Circle().fill(L.mouth).at(30, m, 4, 4)
            Capsule().fill(L.limb).at(8, 42, 6, 10, rotate: 30)
            Capsule().fill(L.limb).at(50, 22, 6, 12, rotate: -25)
            Ellipse().fill(L.hand).shadow(color: .black.opacity(0.15), radius: 1, y: 1).at(51, 17, 8, 9)
            ForEach(0..<2, id: \.self) { i in
                let phase = (t / 1.2 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1)
                LeftArc().stroke(L.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .opacity(phase < 0.4 ? phase / 0.4 : (1 - phase) / 0.6)
                    .offset(x: CGFloat(5 - phase * 9))
                    .at(i == 0 ? 61 : 66, i == 0 ? 15 : 12, i == 0 ? 5 : 6, i == 0 ? 12 : 18)
            }
        case .writing:
            Capsule().fill(L.mouth).at(29, m, 6, 2)
            UnevenRoundedRectangle(bottomLeadingRadius: 2, bottomTrailingRadius: 2).fill(Color(hex: 0xFF8FA6)).at(32, m + 1, 3, 3)
            let grow = (t / 1.6).truncatingRemainder(dividingBy: 1)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 2).fill(Color.white).shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                Rectangle().fill(L.accent).frame(height: 3)
                Capsule().fill(Color(hex: 0x9A9AA8)).frame(width: 2 + 11 * grow, height: 1.5).offset(x: 3, y: 6)
                Capsule().fill(Color(hex: 0x9A9AA8)).frame(width: 2 + 11 * ((grow + 0.5).truncatingRemainder(dividingBy: 1)), height: 1.5).offset(x: 3, y: 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .at(18, 46, 20, 14, rotate: -5)
            let wiggle = sin(t * 2 * .pi / 0.9)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color(hex: 0xFFD43B)).frame(width: 3, height: 14).rotationEffect(.degrees(25), anchor: .bottom).offset(x: 6)
                Circle().fill(L.hand).frame(width: 7, height: 7).offset(x: 3, y: 9)
            }
            .offset(x: CGFloat(-1.5 + wiggle * 2.5), y: CGFloat(wiggle * -1))
            .at(36, 38, 16, 18)
        case .pasted:
            UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5).fill(L.mouth).at(27, m, 10, 5)
            Capsule().fill(L.limb).at(5, 16, 6, 12, rotate: -30)
            Capsule().fill(L.limb).at(53, 16, 6, 12, rotate: 30)
            let pulse = 0.5 + 0.65 * (0.5 + 0.5 * sin(t * 2 * .pi / 1.8))
            let pulse2 = 0.5 + 0.65 * (0.5 + 0.5 * sin(t * 2 * .pi / 1.8 + .pi))
            Sparkle().fill(Color(hex: 0xFFD43B)).scaleEffect(pulse).at(0, 2, 8, 8)
            Sparkle().fill(L.accent).scaleEffect(pulse2).rotationEffect(.degrees(pulse2 * 40)).at(56, 0, 9, 9)
            Sparkle().fill(Color(hex: 0x8FB5FF)).scaleEffect(pulse).at(58, 32, 6, 6)
        case .attention:
            Capsule().fill(L.mouth).at(28, m, 7, 2, rotate: -10)
            Capsule().fill(L.limb).at(8, 42, 6, 10, rotate: 30)
            ZStack(alignment: .topLeading) {
                Capsule().fill(L.limb).frame(width: 6, height: 14).rotationEffect(.degrees(-12)).offset(x: 4, y: 8)
                Circle().fill(L.hand).frame(width: 8, height: 8).offset(x: 2, y: 3)
            }
            .rotationEffect(.degrees(sin(t * 2 * .pi / 0.7) * 6), anchor: UnitPoint(x: 0.28, y: 0.92))
            .at(44, 6, 14, 24)
            let fall = (t / 1.4).truncatingRemainder(dividingBy: 1)
            Ellipse().fill(Color(hex: 0x9FD3FF))
                .opacity(fall < 0.3 ? fall / 0.3 : 1 - (fall - 0.3) / 0.7)
                .offset(y: CGFloat(-2 + fall * 10))
                .at(11, 16, 5, 7)
        }
    }
}

/// Bob while listening/writing, hop when pasted, tilt when something's wrong.
private struct BodyMotion: ViewModifier {
    let mood: BuddyMood
    let t: Double
    func body(content: Content) -> some View {
        let w = sin(t * 2 * .pi / 2.2)
        switch mood {
        case .listening, .writing:
            content.offset(y: CGFloat(-0.8 * (w + 1) / 2)).rotationEffect(.degrees(-2 * (w + 1) / 2), anchor: UnitPoint(x: 0.5, y: 0.76))
        case .pasted:
            let p = (t / 0.9).truncatingRemainder(dividingBy: 1)
            content.offset(y: CGFloat(-8 * sin(.pi * min(1, p / 0.6))))
        case .attention:
            content.rotationEffect(.degrees(-8 - 4 * (w + 1) / 2), anchor: UnitPoint(x: 0.5, y: 0.76))
        }
    }
}

// MARK: - Looks

private struct BuddyLook {
    var body: RadialGradient
    var shade: Color
    var bodyRadius: CGFloat
    var limb: Color
    var hand: Color
    var shoe: Color
    var mouth: Color
    var mouthTop: CGFloat
    var accent: Color
    var eyeInk: Color
    var cheeks: Bool

    static func of(_ b: DictationBuddy) -> BuddyLook {
        func radial(_ hexes: [UInt32]) -> RadialGradient {
            RadialGradient(colors: hexes.map { Color(hex: $0) }, center: UnitPoint(x: 0.36, y: 0.28), startRadius: 0, endRadius: 34)
        }
        switch b {
        case .mochi:
            return BuddyLook(body: radial([0xFFFFFF, 0xFFF3EA, 0xF7DCCB, 0xEBC3AE]), shade: Color(hex: 0xAA6E50), bodyRadius: 20,
                             limb: Color(hex: 0xF4D3BF), hand: Color(hex: 0xFBE3D4), shoe: Color(hex: 0x9C8CE8), mouth: Color(hex: 0x8A3B4B),
                             mouthTop: 42, accent: Color(hex: 0xFF6F8B), eyeInk: Color(hex: 0x2B2340), cheeks: true)
        case .bolt:
            return BuddyLook(body: radial([0xF1F5FA, 0xC9D4E3, 0x93A4BD]), shade: Color(hex: 0x3C506E), bodyRadius: 12,
                             limb: Color(hex: 0x9FB0C6), hand: Color(hex: 0xC9D4E3), shoe: Color(hex: 0x3D4A63), mouth: Color(hex: 0x5CF2FF),
                             mouthTop: 40, accent: Color(hex: 0x33D6F0), eyeInk: Color(hex: 0x5CF2FF), cheeks: false)
        case .ace:
            return BuddyLook(body: radial([0xFFE2C6, 0xF6C9A0, 0xE0A877]), shade: Color(hex: 0x965A28), bodyRadius: 20,
                             limb: Color(hex: 0x2F3B52), hand: Color(hex: 0xF6C9A0), shoe: Color.white, mouth: Color(hex: 0x7A3A2A),
                             mouthTop: 43, accent: Color(hex: 0xE53935), eyeInk: Color(hex: 0x0C0C10), cheeks: false)
        case .rex:
            return BuddyLook(body: radial([0xD2F7B8, 0x8FDC78, 0x4FB860, 0x3E9A4E]), shade: Color(hex: 0x1E5A28), bodyRadius: 20,
                             limb: Color(hex: 0x5DBE6A), hand: Color(hex: 0x8FDC78), shoe: Color(hex: 0x3E8E4A), mouth: Color(hex: 0x2F5E33),
                             mouthTop: 43, accent: Color(hex: 0xFFB547), eyeInk: Color(hex: 0x2B2340), cheeks: true)
        }
    }
}

// MARK: - Shapes and helpers

private struct Triangle: Shape {
    enum Kind { case peak, rightSlope }
    let kind: Kind
    func path(in r: CGRect) -> Path {
        var p = Path()
        switch kind {
        case .peak: p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        case .rightSlope: p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        }
        p.closeSubpath()
        return p
    }
}

/// The top half of an oval: closed happy eyes.
private struct HappyArc: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.6))
        return p
    }
}

/// A "(" sound wave travelling into the ear.
private struct LeftArc: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.minX - r.width * 0.6, y: r.midY))
        return p
    }
}

/// A four-pointed sparkle.
private struct Sparkle: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), w = r.width / 2, h = r.height / 2, k: CGFloat = 0.24
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - h))
        p.addLine(to: CGPoint(x: c.x + w * k, y: c.y - h * k))
        p.addLine(to: CGPoint(x: c.x + w, y: c.y))
        p.addLine(to: CGPoint(x: c.x + w * k, y: c.y + h * k))
        p.addLine(to: CGPoint(x: c.x, y: c.y + h))
        p.addLine(to: CGPoint(x: c.x - w * k, y: c.y + h * k))
        p.addLine(to: CGPoint(x: c.x - w, y: c.y))
        p.addLine(to: CGPoint(x: c.x - w * k, y: c.y - h * k))
        p.closeSubpath()
        return p
    }
}

private extension View {
    /// Places a part on the buddy's 64 × 76 grid: top-left corner, size, optional rotation.
    func at(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, rotate: Double = 0, anchor: UnitPoint = .center) -> some View {
        frame(width: w, height: h)
            .rotationEffect(.degrees(rotate), anchor: anchor)
            .position(x: x + w / 2, y: y + h / 2)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
