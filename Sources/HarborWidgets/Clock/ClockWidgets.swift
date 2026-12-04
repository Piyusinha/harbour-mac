import SwiftUI
import HarborCore
import HarborSDK

/// Analog clock face drawn to the design's 62 pt reference.
struct AnalogClockFace: View {
    var hands: ClockHands
    var palette: WidgetPalette
    var showSeconds: Bool

    var body: some View {
        ZStack {
            Circle().fill(palette.faceBackground)
            Circle().strokeBorder(palette.faceRim, lineWidth: 1)
            ForEach(0..<12, id: \.self) { i in
                let major = i % 3 == 0
                Capsule()
                    .fill(palette.faceTick)
                    .frame(width: major ? 2 : 1.2, height: major ? 6 : 3.5)
                    .offset(y: -27 + (major ? 3 : 1.75))
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            hand(width: 3, length: 16, angle: hands.hour, color: palette.faceHand)
            hand(width: 2, length: 24, angle: hands.minute, color: palette.faceHand)
            if showSeconds {
                // Seconds hand extends 5 pt past the centre, like Apple's.
                Rectangle()
                    .fill(WidgetPalette.orange)
                    .frame(width: 1, height: 30)
                    .offset(y: -10)
                    .rotationEffect(.degrees(hands.second))
            }
            Circle().fill(WidgetPalette.orange).frame(width: 5, height: 5)
        }
        .frame(width: 62, height: 62)
        .accessibilityHidden(true)
    }

    private func hand(width: CGFloat, length: CGFloat, angle: Double, color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: length)
            .offset(y: -length / 2)
            .rotationEffect(.degrees(angle))
    }
}

/// `clock.analog`: S = face, M = face + local time, L = + world clocks.
struct AnalogClockWidget: View {
    let context: WidgetContext
    @Environment(\.harborWidget) private var info

    private var use24h: Bool { context.bool("use24HourClock") ?? false }
    private var cities: [WorldClockCity] {
        let list = WorldClockCity.parseList(context.string("worldClocks") ?? "")
        return list.isEmpty ? WorldClockCity.defaults : list
    }

    var body: some View {
        let palette = WidgetPalette(info)
        TimelineView(.periodic(from: Date(), by: info.reduceMotion ? 60 : 1)) { timeline in
            let now = timeline.date
            WidgetCanvas { _ in
                HStack(spacing: 12) {
                    AnalogClockFace(hands: ClockHands(date: now), palette: palette, showSeconds: !info.reduceMotion)
                    if info.size != .small {
                        let t = DigitalTime(date: now, use24Hour: use24h)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("LOCAL").font(.pro(10, .semibold)).tracking(0.6).foregroundStyle(palette.fg2)
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(t.hourMinute).font(.rounded(24)).monospacedDigit()
                                if let p = t.period { Text(p).font(.pro(11)).foregroundStyle(palette.fg2) }
                            }
                            .lineLimit(1)
                            Text(now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                                .font(.pro(11)).foregroundStyle(palette.fg2).lineLimit(1)
                        }
                        .foregroundStyle(palette.fg)
                    }
                    if info.size == .large {
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 6) {
                            ForEach(cities.prefix(3), id: \.self) { city in
                                HStack(spacing: 10) {
                                    Text(city.name).foregroundStyle(palette.fg2)
                                    Spacer(minLength: 0)
                                    Text(DigitalTime(date: now, use24Hour: true, timeZone: city.timeZone ?? .current).hourMinute)
                                        .fontWeight(.semibold).monospacedDigit().foregroundStyle(palette.fg)
                                }
                                .font(.pro(12))
                                .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: 96)
                        .padding(.trailing, 3)
                    }
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Clock, \(DigitalTime(date: now, use24Hour: use24h).hourMinute)"))
        }
        .widgetPhase(.ready)
    }
}

/// `clock.digital`: S = big time, M = flip tiles, L = + weekday and seconds.
struct DigitalClockWidget: View {
    let context: WidgetContext
    @Environment(\.harborWidget) private var info

    private var use24h: Bool { context.bool("use24HourClock") ?? false }

    var body: some View {
        let palette = WidgetPalette(info)
        TimelineView(.periodic(from: Date(), by: 1)) { timeline in
            let now = timeline.date
            let t = DigitalTime(date: now, use24Hour: use24h)
            WidgetCanvas { _ in
                HStack(spacing: 6) {
                    if info.size == .small {
                        VStack(spacing: 3) {
                            Text(t.hourMinute).font(.rounded(28)).monospacedDigit().tracking(-0.5)
                                .minimumScaleFactor(0.7).lineLimit(1)
                            Text("\(t.period.map { "\($0) · " } ?? "")\(now.formatted(.dateTime.weekday(.abbreviated)).uppercased())")
                                .font(.pro(10, .semibold)).tracking(0.6).foregroundStyle(palette.fg2)
                        }
                    } else {
                        flipTile(t.hours.count == 1 ? "0" + t.hours : t.hours, period: t.period, palette: palette)
                        flipTile(t.minutes, period: nil, palette: palette)
                        if info.size == .large {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(now, format: .dateTime.weekday(.wide)).font(.pro(13, .semibold))
                                Text(now, format: .dateTime.month(.wide).day()).font(.pro(11)).foregroundStyle(palette.fg2)
                                Text(":" + t.seconds).font(.pro(18, .semibold)).monospacedDigit().foregroundStyle(WidgetPalette.orange)
                            }
                            .padding(.leading, 6)
                            .lineLimit(1)
                        }
                    }
                }
                .foregroundStyle(palette.fg)
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Time \(t.hourMinute) \(t.period ?? "")"))
        }
        .widgetPhase(.ready)
    }

    private func flipTile(_ text: String, period: String?, palette: WidgetPalette) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 11, style: .continuous).fill(palette.tile)
            Text(text).font(.rounded(44, .bold)).monospacedDigit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle().fill(palette.track).frame(height: 1).offset(y: 31)
            if let period {
                Text(period).font(.pro(9, .bold)).foregroundStyle(palette.fg2).padding(.leading, 6).padding(.top, 5)
            }
        }
        .frame(width: 73, height: 62)
    }
}
