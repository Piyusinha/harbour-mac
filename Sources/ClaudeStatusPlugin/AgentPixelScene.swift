import SwiftUI
import HarborCore
import HarborSDK

/// Pixel characters for the agents, drawn like Harbor's pixel pet.
/// Characters: `.` empty, `O` body, `D` eye, `-` closed eye, `W` white,
/// `K` screen black, `G` frame grey, `A` accent.
enum AgentSprites {
    static let width = 12

    // Claude Code: a little starburst with eyes (a nod to the Claude mark).
    static let claudeA = [
        ".....OO.....",
        "..O..OO..O..",
        "...OOOOOO...",
        "..OOOOOOOO..",
        "OOOODOODOOOO",
        "..OOOOOOOO..",
        "...OOOOOO...",
        "..O..OO..O..",
        ".....OO.....",
        "....O..O....",
        "....O..O....",
    ]
    /// Rays turned a little: alternating with A makes it twinkle.
    static let claudeB = [
        "....O..O....",
        ".O...OO...O.",
        "...OOOOOO...",
        "..OOOOOOOO..",
        ".OOODOODOOO.",
        "..OOOOOOOO..",
        "...OOOOOO...",
        ".O...OO...O.",
        "....O..O....",
        "....O..O....",
        "...O....O...",
    ]

    // Codex: a terminal robot with a ">_" face.
    static let codexA = [
        ".GGGGGGGGGG.",
        "GKKKKKKKKKKG",
        "GKWKKKKKKKKG",
        "GKKWKKKKKKKG",
        "GKWKKWWWKKKG",
        "GKKKKKKKKKKG",
        ".GGGGGGGGGG.",
        "....GGGG....",
        "...GGGGGG...",
        "....G..G....",
        "....G..G....",
    ]
    /// Cursor off: alternating with A blinks it.
    static let codexB = [
        ".GGGGGGGGGG.",
        "GKKKKKKKKKKG",
        "GKWKKKKKKKKG",
        "GKKWKKKKKKKG",
        "GKWKKKKKKKKG",
        "GKKKKKKKKKKG",
        ".GGGGGGGGGG.",
        "....GGGG....",
        "...GGGGGG...",
        "....G..G....",
        "...G....G...",
    ]

    static func grid(for agent: AgentKind, frame: Int, eyesClosed: Bool) -> [String] {
        let grid: [String]
        switch agent {
        case .codex: grid = frame % 2 == 0 ? codexA : codexB
        default: grid = frame % 2 == 0 ? claudeA : claudeB
        }
        return eyesClosed ? grid.map { $0.replacingOccurrences(of: "D", with: "-") } : grid
    }

    static func color(_ ch: Character, agent: AgentKind) -> Color? {
        switch ch {
        case "O": return agent == .claude || agent == .other ? Color(red: 0.85, green: 0.47, blue: 0.34) : Color(red: 0.26, green: 0.52, blue: 0.96)
        case "D", "-", "K": return Color(red: 0.08, green: 0.08, blue: 0.1)
        case "W": return Color(red: 0.92, green: 0.95, blue: 1)
        case "G": return Color(red: 0.72, green: 0.74, blue: 0.78)
        case "A": return Color.orange
        default: return nil
        }
    }
}

/// Draws one sprite grid with square pixels ("-" is a closed eye: a thin line).
struct AgentSpriteView: View {
    let agent: AgentKind
    let grid: [String]
    let pixel: CGFloat

    var body: some View {
        Canvas { ctx, _ in
            for (y, row) in grid.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard let color = AgentSprites.color(ch, agent: agent) else { continue }
                    let thin = ch == "-"
                    let rect = CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel + (thin ? pixel * 0.6 : 0),
                                      width: pixel, height: thin ? pixel * 0.4 : pixel)
                    ctx.fill(Path(rect), with: .color(color))
                }
            }
        }
        .frame(width: CGFloat(AgentSprites.width) * pixel, height: CGFloat(grid.count) * pixel)
    }
}

/// The animated agents scene: one character per active agent on a little desk
/// strip, acting out its most urgent session:
/// - working: hops and twinkles, sparkles rise;
/// - needs you: jumps, with a "!" bubble;
/// - done: stands and blinks, a green tick above;
/// - nothing running: dozes with floating z's.
struct AgentPixelScene: View {
    @ObservedObject var model: ClaudeSessionsModel
    let reduceMotion: Bool
    var floorColor: Color = Color(white: 0.28)
    /// The small per-agent session counts (off in the panel header).
    var showsCounts = true

    /// Each agent with sessions, and the state that matters most for it.
    private var actors: [(agent: AgentKind, state: ClaudeSessionState?, count: Int)] {
        let live = model.state.ordered.filter { $0.state != .ended }
        let agents = Array(Set(live.map(\.agent))).sorted { $0.rawValue < $1.rawValue }
        if agents.isEmpty { return [(.claude, nil, 0)] }
        return agents.prefix(2).map { a in
            let mine = live.filter { $0.agent == a }
            return (a, mine.min { $0.state.priority < $1.state.priority }?.state, mine.count)
        }
    }

    var body: some View {
        let moving = !reduceMotion && model.isDockOnScreen
        TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !moving)) { tl in
            let t = moving ? tl.date.timeIntervalSinceReferenceDate : 0
            GeometryReader { geo in
                let cast = actors
                let side = min(geo.size.width, geo.size.height)
                // Half-point pixels stay crisp on Retina and let the sprite fill the tile.
                let pixel = max(1, ((side * (cast.count > 1 ? 0.44 : 0.72) / CGFloat(AgentSprites.width)) * 2).rounded(.down) / 2)
                let floorH = side * 0.16
                ZStack(alignment: .bottom) {
                    Rectangle().fill(floorColor).frame(height: floorH)
                    HStack(alignment: .bottom, spacing: pixel * 2) {
                        ForEach(Array(cast.enumerated()), id: \.offset) { i, actor in
                            character(actor.agent, state: actor.state, count: actor.count, pixel: pixel, t: t + Double(i) * 0.37)
                        }
                    }
                    .padding(.bottom, floorH * 0.55)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                .clipped()
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Agents")
        .accessibilityValue(Text(summary))
    }

    private var summary: String {
        let w = model.state.waitingCount, k = model.state.workingCount
        if w > 0 { return "\(w) waiting for you" }
        if k > 0 { return "\(k) working" }
        return model.state.sessions.isEmpty ? "No sessions" : "All done"
    }

    @ViewBuilder
    private func character(_ agent: AgentKind, state: ClaudeSessionState?, count: Int, pixel: CGFloat, t: Double) -> some View {
        let spriteH = CGFloat(11) * pixel
        let pose = Self.pose(state, pixel: pixel, t: t)
        let frame = pose.frame, hop = pose.hop, eyesClosed = pose.eyesClosed
        AgentSpriteView(agent: agent, grid: AgentSprites.grid(for: agent, frame: frame, eyesClosed: eyesClosed), pixel: pixel)
            .offset(y: hop)
            .overlay(alignment: .top) {
                decoration(state, pixel: pixel, t: t)
                    .offset(y: -pixel * 5 + hop)
            }
            .overlay(alignment: .bottomTrailing) {
                if count > 1 && showsCounts {
                    Text("\(count)")
                        .font(.system(size: max(7, pixel * 3.2), weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, pixel * 0.8)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .offset(x: pixel * 2, y: pixel)
                }
            }
            .frame(height: spriteH)
    }

    /// Sprite frame, vertical hop and eyes for a state at time `t`.
    static func pose(_ state: ClaudeSessionState?, pixel: CGFloat, t: Double) -> (frame: Int, hop: CGFloat, eyesClosed: Bool) {
        switch state {
        case .working?:
            return (Int(t * 6) % 2, -abs(CGFloat(sin(t * 6))) * pixel * 2, false)
        case .waitingForInput?:
            return (Int(t * 4) % 2, -abs(CGFloat(sin(t * 3.2))) * pixel * 4, false)
        case .idle?, .ended?:
            // A blink every few seconds.
            return (0, 0, t.truncatingRemainder(dividingBy: 3.2) < 0.16)
        case nil:
            // Asleep, breathing.
            return (0, CGFloat(sin(t * 1.4)) * pixel * 0.4, true)
        }
    }

    @ViewBuilder
    private func decoration(_ state: ClaudeSessionState?, pixel: CGFloat, t: Double) -> some View {
        switch state {
        case .waitingForInput?:
            // A pixel speech bubble with "!".
            let blink = Int(t * 3) % 2 == 0
            Text("!")
                .font(.system(size: pixel * 4, weight: .black, design: .monospaced))
                .foregroundStyle(.white)
                .frame(width: pixel * 5, height: pixel * 5)
                .background(RoundedRectangle(cornerRadius: pixel).fill(blink ? Color.orange : Color(red: 1, green: 0.42, blue: 0)))
        case .working?:
            // Sparkles drifting up.
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    let phase = (t * 0.9 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    Rectangle().fill(Color(red: 1, green: 0.85, blue: 0.4))
                        .frame(width: pixel, height: pixel)
                        .offset(x: CGFloat(i - 1) * pixel * 4, y: -CGFloat(phase) * pixel * 6)
                        .opacity(1 - phase)
                }
            }
            .frame(width: pixel * 12, height: pixel * 4)
        case .idle?:
            Image(systemName: "checkmark")
                .font(.system(size: pixel * 3.4, weight: .black))
                .foregroundStyle(Color(red: 0.3, green: 0.85, blue: 0.4))
        case nil:
            let phase = t.truncatingRemainder(dividingBy: 2.4) / 2.4
            Text(phase < 0.5 ? "z" : "Z")
                .font(.system(size: pixel * 3.6, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.75))
                .offset(x: pixel * 5, y: -CGFloat(phase) * pixel * 3)
        default:
            EmptyView()
        }
    }
}
