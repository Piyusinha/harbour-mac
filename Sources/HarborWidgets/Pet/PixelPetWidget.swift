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
    }
}

/// `pet.pixel`: "Pinch" the pixel crab walks along the sand and reacts to your Mac.
/// Canvas: 17 pt sand strip; 39 × 27 sprite (3 pt pixels) 13 pt above the
/// bottom, bobbing 2 pt; S centres it, M parks it at x 14 with the name and
/// Feed at x 66, L walks it between x 12 and width − 59 with Feed top-right.
struct PixelPetWidget: View {
    @ObservedObject var model: PetModel
    @Environment(\.harborWidget) private var info

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        let state = model.brain.state
        let summary = WidgetSpokenSummary.pet(state)
        // Reduce Motion: one still frame, no bobbing, and the walk is parked in
        // the middle of the sand (it would otherwise jump across the tile).
        let frame = info.reduceMotion ? 0 : state.frame
        let grid = PetSprites.grid(activity: state.activity, frame: frame)
        WidgetCanvas { size in
            let spriteW: CGFloat = d(CGFloat(PetSprites.width) * 3)
            let spriteH: CGFloat = d(CGFloat(grid.count) * 3)
            let x = spriteX(size: size, spriteWidth: spriteW, walk: info.reduceMotion ? 0.5 : CGFloat(state.x), d: d)
            let bob: CGFloat = (state.frame == 1 && state.activity != .sleep && !info.reduceMotion) ? d(-2) : 0
            let spriteY: CGFloat = size.height - d(13) - spriteH + bob
            ZStack(alignment: .topLeading) {
                Rectangle().fill(palette.sand)
                    .frame(width: size.width, height: d(17))
                    .offset(y: size.height - d(17))
                // The sprite speaks for the pet (name, mood, snacks); Feed is a button.
                PixelSprite(grid: grid, pixel: d(3), bodyColor: WidgetPalette.crab, detailColor: palette.fg)
                    .scaleEffect(x: info.size == .large && !info.reduceMotion ? CGFloat(state.direction) : 1, y: 1)
                    .widgetSummary(summary)
                    .accessibilityAction(named: Text("Feed \(state.name)")) { model.feed() }
                    .offset(x: x, y: spriteY)
                    .animation(info.reduceMotion ? nil : .linear(duration: 0.9), value: state.x)
                decoration(state, frame: frame, palette: palette, d: d)
                    .offset(x: x + spriteW - d(4), y: spriteY - d(14))
                    .accessibilityHidden(true)
                if info.size != .small {
                    nameBlock(state, palette: palette, d: d)
                        .offset(x: d(info.size == .medium ? 66 : 12), y: d(10))
                        .accessibilityHidden(true)
                }
                if info.size == .medium {
                    feedButton(state, palette: palette, d: d)
                        .offset(x: d(66), y: d(42))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .overlay(alignment: .topTrailing) {
                if info.size == .large {
                    feedButton(state, palette: palette, d: d)
                        .padding(.top, d(10))
                        .padding(.trailing, d(9))
                }
            }
        }
        .widgetContainer(summary)
        .onAppear { model.appear() }
        .onDisappear { model.disappear() }
        .widgetPhase(.ready)
    }

    /// Canvas x of the sprite: S centred, M 14, L walks 12 ... width − 59.
    private func spriteX(size: CGSize, spriteWidth: CGFloat, walk: CGFloat, d: DesignScale) -> CGFloat {
        switch info.size {
        case .small:
            return (size.width - spriteWidth) / 2
        case .medium:
            return d(14)
        case .large:
            let minX: CGFloat = d(12)
            let maxX: CGFloat = max(minX, size.width - spriteWidth - d(20))
            let t: CGFloat = min(1, max(0, walk))
            return minX + (maxX - minX) * t
        }
    }

    /// Name 13/600, status 10.5 fg2, 1 pt apart.
    private func nameBlock(_ state: PetState, palette: WidgetPalette, d: DesignScale) -> some View {
        VStack(alignment: .leading, spacing: d(1)) {
            Text(state.name).font(d.pro(13, .semibold)).foregroundStyle(palette.fg).lineLimit(1)
            Text(state.statusText).font(d.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(1)
        }
        .fixedSize()
    }

    private func feedButton(_ state: PetState, palette: WidgetPalette, d: DesignScale) -> some View {
        WidgetPillButton(title: "Feed", foreground: palette.fg, background: palette.tile,
                         height: d(22), font: d.pro(10.5, .semibold), horizontalPadding: d(10)) { model.feed() }
            .accessibilityLabel("Feed \(state.name)")
    }

    @ViewBuilder
    private func decoration(_ s: PetState, frame: Int, palette: WidgetPalette, d: DesignScale) -> some View {
        switch s.activity {
        case .sleep:
            Text(frame == 0 ? "z" : "Z").font(d.rounded(10, .bold)).foregroundStyle(palette.fg2)
        case .dance:
            Image(systemName: "music.note").font(.system(size: d(10), weight: .bold)).foregroundStyle(palette.accent)
                .offset(y: frame == 0 ? 0 : d(-3))
        case .eat:
            RoundedRectangle(cornerRadius: d(1)).fill(WidgetPalette.timerOrange).frame(width: d(5), height: d(4)) // snack
        default:
            EmptyView()
        }
    }
}
