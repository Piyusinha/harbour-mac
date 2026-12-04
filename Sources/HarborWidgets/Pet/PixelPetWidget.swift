import SwiftUI
import HarborCore
import HarborSDK

/// Draws a `PetSprites` grid with square pixels.
struct PixelSprite: View {
    var grid: [String]
    var pixel: CGFloat
    var bodyColor: Color
    var detailColor: Color

    var body: some View {
        Canvas { ctx, _ in
            for (y, row) in grid.enumerated() {
                for (x, ch) in row.enumerated() {
                    let color: Color
                    switch ch {
                    case "R": color = bodyColor
                    case "K", "-": color = detailColor
                    case "S": color = Color(red: 0.45, green: 0.78, blue: 1)
                    default: continue
                    }
                    // "-" is a closed (sleeping) eye: a thin line.
                    let thin = ch == "-"
                    let rect = CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel + (thin ? pixel * 0.6 : 0),
                                      width: pixel, height: thin ? pixel * 0.4 : pixel)
                    ctx.fill(Path(rect), with: .color(color))
                }
            }
        }
        .frame(width: CGFloat(PetSprites.width) * pixel, height: CGFloat(grid.count) * pixel)
        .accessibilityHidden(true)
    }
}

/// `pet.pixel`: "Pinch" the pixel crab walks along the sand and reacts to your Mac.
struct PixelPetWidget: View {
    @ObservedObject var model: PetModel
    @Environment(\.harborWidget) private var info

    var body: some View {
        let palette = WidgetPalette(info)
        let state = model.brain.state
        let grid = PetSprites.grid(activity: state.activity, frame: info.reduceMotion ? 0 : state.frame)
        WidgetCanvas { ref in
            let spriteW: CGFloat = 39
            let minX: CGFloat = 12, maxX = max(minX, ref.width - spriteW - 12)
            let x: CGFloat = {
                switch info.size {
                case .small: return (ref.width - spriteW) / 2
                case .medium: return 14
                case .large: return minX + (maxX - minX) * CGFloat(state.x)
                }
            }()
            // Sprite top: 13 pt above the bottom plus the 27 pt sprite; bob 2 pt on frame 1.
            let spriteY: CGFloat = ref.height - 40 + ((state.frame == 1 && state.activity != .sleep) ? -2 : 0)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(palette.sand).frame(height: 17).frame(maxHeight: .infinity, alignment: .bottom)
                PixelSprite(grid: grid, pixel: 3, bodyColor: WidgetPalette.crab, detailColor: palette.fg)
                    .scaleEffect(x: info.size == .large ? CGFloat(state.direction) : 1, y: 1)
                    .offset(x: x, y: spriteY)
                    .animation(info.reduceMotion ? nil : .linear(duration: 0.9), value: state.x)
                decoration(state, palette: palette)
                    .offset(x: x + spriteW - 4, y: ref.height - 54)
                if info.size != .small {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.name).font(.pro(13, .semibold)).foregroundStyle(palette.fg)
                        Text(state.statusText).font(.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(1)
                    }
                    .offset(x: info.size == .medium ? 66 : 12, y: 10)
                    WidgetPillButton(title: "Feed", foreground: palette.fg, background: palette.tile) { model.feed() }
                        .offset(x: info.size == .medium ? 66 : ref.width - 9 - 52, y: info.size == .medium ? 42 : 10)
                        .accessibilityLabel("Feed \(state.name)")
                }
            }
            .frame(width: ref.width, height: ref.height, alignment: .topLeading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("\(state.name), \(state.statusText)"))
        .onAppear { model.appear() }
        .onDisappear { model.disappear() }
        .widgetPhase(.ready)
    }

    @ViewBuilder
    private func decoration(_ s: PetState, palette: WidgetPalette) -> some View {
        switch s.activity {
        case .sleep:
            Text(s.frame == 0 ? "z" : "Z").font(.rounded(10, .bold)).foregroundStyle(palette.fg2)
        case .dance:
            Image(systemName: "music.note").font(.system(size: 10, weight: .bold)).foregroundStyle(palette.accent)
                .offset(y: s.frame == 0 ? 0 : -3)
        case .eat:
            RoundedRectangle(cornerRadius: 1).fill(WidgetPalette.timerOrange).frame(width: 5, height: 4) // snack
        default:
            EmptyView()
        }
    }
}
