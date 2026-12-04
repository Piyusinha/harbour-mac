import SwiftUI
import HarborCore
import HarborSDK

/// Analog clock face drawn from the canvas's 62 pt face, scaled by `d`.
struct AnalogClockFace: View {
    var hands: ClockHands
    var palette: WidgetPalette
    var showSeconds: Bool
    var d: DesignScale

    var body: some View {
        let face = d(62)
        ZStack {
            Circle().fill(palette.faceBackground)
            Circle().strokeBorder(palette.faceRim, lineWidth: d(1))
            ForEach(0..<12, id: \.self) { i in
                tick(major: i % 3 == 0)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            hand(width: 3, length: 16, angle: hands.hour, color: palette.faceHand)
            hand(width: 2, length: 24, angle: hands.minute, color: palette.faceHand)
            if showSeconds {
                // 30 pt long, pivots 25 pt from its tip (extends 5 pt past the centre).
                Rectangle()
                    .fill(WidgetPalette.orange)
                    .frame(width: d(1), height: d(30))
                    .offset(y: d(-10))
                    .rotationEffect(.degrees(hands.second))
            }
            Circle().fill(WidgetPalette.orange).frame(width: d(5), height: d(5))
        }
        .frame(width: face, height: face)
        .accessibilityHidden(true)
    }

    /// Ticks start 4 pt inside the rim: majors 2 × 6, minors 1.2 × 3.5.
    private func tick(major: Bool) -> some View {
        let w: CGFloat = major ? 2 : 1.2
        let h: CGFloat = major ? 6 : 3.5
        let centreOffset: CGFloat = -27 + h / 2
        return RoundedRectangle(cornerRadius: d(1), style: .continuous)
            .fill(palette.faceTick)
            .frame(width: d(w), height: d(h))
            .offset(y: d(centreOffset))
    }

    private func hand(width: CGFloat, length: CGFloat, angle: Double, color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(width: d(width), height: d(length))
            .offset(y: d(-length / 2))
            .rotationEffect(.degrees(angle))
    }
}

/// `clock.analog`: S = face, M = face + local time, L = + two world clocks.
struct AnalogClockWidget: View {
    let context: WidgetContext
    @Environment(\.harborWidget) private var info
    @ObservedObject private var activity = WidgetActivity.shared

    private var use24h: Bool { context.bool("use24HourClock") ?? false }
    private var cities: [WorldClockCity] {
        let list = WorldClockCity.parseList(context.string("worldClocks") ?? "")
        let chosen = list.isEmpty ? WorldClockCity.defaults : list
        return Array(chosen.prefix(WidgetDesign.maxWorldClocks))
    }

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        // Seconds hand: 1 Hz on the second, only while a dock is on screen. Otherwise
        // (Reduce Motion) on the minute. Paused while the dock is hidden or the user is away.
        TimelineView(AlignedTimelineSchedule(every: info.reduceMotion ? 60 : 1, paused: !activity.isDockOnScreen)) { timeline in
            let now = timeline.date
            let t = DigitalTime(date: now, use24Hour: use24h)
            WidgetCanvas { _ in
                HStack(spacing: d(12)) {
                    AnalogClockFace(hands: ClockHands(date: now), palette: palette, showSeconds: !info.reduceMotion, d: d)
                    if info.size != .small {
                        localTime(t, now: now, palette: palette, d: d)
                    }
                    if info.size == .large {
                        Spacer(minLength: 0)
                        worldClocks(now: now, palette: palette, d: d)
                    }
                }
                .padding(.horizontal, d(9))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
            }
            .widgetSummary(WidgetSpokenSummary.clock(
                time: t, dateText: now.formatted(.dateTime.weekday(.wide).month(.wide).day()),
                worldClocks: info.size == .large ? cities.map { city in
                    (city.name, DigitalTime(date: now, use24Hour: use24h, timeZone: city.timeZone ?? .current).hourMinute)
                } : []))
        }
        .widgetPhase(.ready)
    }

    /// "LOCAL" 10/600 +0.06em, time 24 rounded/600 with an 11 pt period, date 11 pt.
    private func localTime(_ t: DigitalTime, now: Date, palette: WidgetPalette, d: DesignScale) -> some View {
        VStack(alignment: .leading, spacing: d(2)) {
            Text("LOCAL")
                .font(d.pro(10, .semibold))
                .tracking(d.tracking(0.06, size: 10))
                .foregroundStyle(palette.fg2)
            HStack(alignment: .firstTextBaseline, spacing: d(2)) {
                Text(t.hourMinute).font(d.rounded(24, .semibold)).monospacedDigit()
                if let p = t.period {
                    Text(p).font(d.rounded(11, .semibold)).foregroundStyle(palette.fg2)
                }
            }
            .lineLimit(1)
            Text(now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                .font(d.pro(11))
                .foregroundStyle(palette.fg2)
                .lineLimit(1)
        }
        .foregroundStyle(palette.fg)
        .fixedSize()
    }

    /// Two rows, 12 pt, 6 pt apart: city in fg2, 24-hour time semibold.
    private func worldClocks(now: Date, palette: WidgetPalette, d: DesignScale) -> some View {
        VStack(alignment: .trailing, spacing: d(6)) {
            ForEach(cities, id: \.self) { city in
                let time = DigitalTime(date: now, use24Hour: true, timeZone: city.timeZone ?? .current).hourMinute
                HStack(spacing: d(10)) {
                    Text(city.name).foregroundStyle(palette.fg2).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(time).fontWeight(.semibold).monospacedDigit().foregroundStyle(palette.fg).fixedSize()
                }
                .font(d.pro(12))
            }
        }
        .frame(maxWidth: d(100))
        .padding(.trailing, d(3))
    }
}

/// `clock.digital`: S = big time, M = flip tiles, L = + weekday, date and seconds.
struct DigitalClockWidget: View {
    let context: WidgetContext
    @Environment(\.harborWidget) private var info
    @ObservedObject private var activity = WidgetActivity.shared

    private var use24h: Bool { context.bool("use24HourClock") ?? false }

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        // Only Large shows seconds; Small/Medium redraw once a minute, on the minute.
        TimelineView(AlignedTimelineSchedule(every: info.size == .large ? 1 : 60, paused: !activity.isDockOnScreen)) { timeline in
            let now = timeline.date
            let t = DigitalTime(date: now, use24Hour: use24h)
            WidgetCanvas { _ in
                HStack(spacing: d(6)) {
                    if info.size == .small {
                        smallTime(t, now: now, palette: palette, d: d)
                    } else {
                        flipTile(t.hours.count == 1 ? "0" + t.hours : t.hours, period: t.period, palette: palette, d: d)
                        flipTile(t.minutes, period: nil, palette: palette, d: d)
                        if info.size == .large {
                            dayColumn(t, now: now, palette: palette, d: d)
                        }
                    }
                }
                .foregroundStyle(palette.fg)
                .padding(.horizontal, d(9))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
            }
            .widgetSummary(WidgetSpokenSummary.clock(name: "Digital Clock", time: t,
                                                     dateText: now.formatted(.dateTime.weekday(.wide).month(.wide).day())))
        }
        .widgetPhase(.ready)
    }

    /// 28 rounded/600 −0.02em; caption "PM · THU" 10/600 +0.06em (rounded).
    private func smallTime(_ t: DigitalTime, now: Date, palette: WidgetPalette, d: DesignScale) -> some View {
        let weekday = now.formatted(.dateTime.weekday(.abbreviated)).uppercased()
        let caption: String = t.period.map { $0 + " \u{00B7} " + weekday } ?? weekday
        return VStack(spacing: d(3)) {
            Text(t.hourMinute)
                .font(d.rounded(28, .semibold))
                .monospacedDigit()
                .tracking(d.tracking(-0.02, size: 28))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(caption)
                .font(d.rounded(10, .semibold))
                .tracking(d.tracking(0.06, size: 10))
                .foregroundStyle(palette.fg2)
                .lineLimit(1)
        }
    }

    /// Weekday 13/600, "December 4" 11 pt fg2, ":07" 18/600 orange (SF Pro).
    private func dayColumn(_ t: DigitalTime, now: Date, palette: WidgetPalette, d: DesignScale) -> some View {
        VStack(alignment: .leading, spacing: d(3)) {
            Text(now, format: .dateTime.weekday(.wide)).font(d.pro(13, .semibold))
            Text(now, format: .dateTime.month(.wide).day()).font(d.pro(11)).foregroundStyle(palette.fg2)
            Text(":" + t.seconds).font(d.pro(18, .semibold)).monospacedDigit()
                .foregroundStyle(WidgetPalette.legibleAccent(WidgetPalette.orangeRGBA, info))
        }
        .padding(.leading, d(6))
        .lineLimit(1)
    }

    /// 73 × 62 tile, 11 pt corners, 44 rounded/700 digits, hairline at 31 pt,
    /// period 9/700 at (6, 5).
    private func flipTile(_ text: String, period: String?, palette: WidgetPalette, d: DesignScale) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: d(11), style: .continuous).fill(palette.tile)
            Text(text)
                .font(d.rounded(44, .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle().fill(palette.track).frame(height: d(1)).offset(y: d(31))
            if let period {
                Text(period)
                    .font(d.rounded(9, .bold))
                    .foregroundStyle(palette.fg2)
                    .padding(.leading, d(6))
                    .padding(.top, d(5))
            }
        }
        .frame(width: d(73), height: d(62))
    }
}
