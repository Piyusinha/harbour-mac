import SwiftUI
import HarborCore
import HarborSDK

/// `time.weather`: the time and the weather stacked in one icon-sized tile,
/// for docks that are short on room. Top: the time ("11:58", with a small
/// AM/PM); a hairline; bottom: the condition glyph and the temperature. Drawn
/// on the weather widget's sky (day or night) so it reads as weather at a glance.
struct TimeWeatherWidget: View {
    let context: WidgetContext
    @ObservedObject var model: WeatherModel
    @Environment(\.harborWidget) private var info
    @ObservedObject private var activity = WidgetActivity.shared

    private var use24h: Bool { context.builtinSettings.use24HourClock }

    var body: some View {
        // Redraws on the minute, and not at all while the dock is off screen.
        TimelineView(AlignedTimelineSchedule(every: 60, paused: !activity.isDockOnScreen)) { timeline in
            let t = DigitalTime(date: timeline.date, use24Hour: use24h)
            tile(time: t)
                .widgetSummary(summary(time: t))
        }
        .widgetPhase(model.report != nil || model.errorMessage == nil ? .ready : .error(model.errorMessage ?? ""))
        .onAppear { model.appear() }
        .onDisappear { model.disappear() }
    }

    private func tile(time t: DigitalTime) -> some View {
        let d = DesignScale(info)
        let report = model.report
        let night = WidgetDesign.weatherUsesNightSky(tone: info.tone, isDaylight: report?.isDaylight ?? true)
        let colors: [Color] = night
            ? [Color(red: 0.055, green: 0.102, blue: 0.243), Color(red: 0.169, green: 0.247, blue: 0.494)]
            : [Color(red: 0.15, green: 0.48, blue: 0.93), Color(red: 0.40, green: 0.67, blue: 0.95)]
        return WidgetCanvas { _ in
            ZStack {
                LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
                VStack(spacing: d(5)) {
                    // Time: "11:58" with the period tucked beside it in 12-hour mode.
                    HStack(alignment: .firstTextBaseline, spacing: d(1.5)) {
                        Text(t.hourMinute)
                            .font(d.rounded(25, .bold))
                            .monospacedDigit()
                            .tracking(d.tracking(-0.03, size: 25))
                        if let period = t.period {
                            Text(period).font(d.rounded(10, .bold)).opacity(0.8)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                    Rectangle().fill(Color.white.opacity(0.35)).frame(height: max(0.5, d(1)))
                        .padding(.horizontal, d(10))

                    // Weather: glyph + temperature, or a dash until the first report.
                    HStack(spacing: d(4)) {
                        if let r = report {
                            Image(systemName: r.condition.symbolName(isDaylight: r.isDaylight))
                                .symbolRenderingMode(.multicolor)
                                .resizable().aspectRatio(contentMode: .fit)
                                .frame(width: d(19), height: d(19))
                                .accessibilityHidden(true)
                            Text(WidgetFormat.degrees(r.temperature))
                                .font(d.rounded(19, .semibold))
                                .monospacedDigit()
                        } else {
                            Image(systemName: model.isAvailable && model.errorMessage == nil ? "cloud" : "location.slash")
                                .font(d.rounded(15, .semibold))
                                .opacity(0.8)
                            Text("--°").font(d.rounded(19, .semibold)).opacity(0.8)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
                .foregroundStyle(Color.white)
                .padding(d(6))
            }
        }
    }

    private func summary(time t: DigitalTime) -> WidgetSpokenSummary {
        let clock = WidgetSpokenSummary.clock(name: "Time and Weather", time: t)
        let weather = WidgetSpokenSummary.weather(model.report,
                                                  errorMessage: model.isAvailable ? model.errorMessage : "Weather needs location and network access.")
        return WidgetSpokenSummary(label: "Time and Weather", value: clock.value + ". " + weather.value)
    }
}
