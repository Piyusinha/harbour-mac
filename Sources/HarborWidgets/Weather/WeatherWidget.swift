import SwiftUI
import HarborCore
import HarborSDK

/// `weather.current`: S = short city, icon, temp, hi/lo; M = + condition and a
/// 48 pt icon; L = + four hourly columns. Always drawn on a sky gradient: the
/// canvas uses the night sky in the dark tone, and we also use it at night.
struct WeatherWidget: View {
    @ObservedObject var model: WeatherModel
    @Environment(\.harborWidget) private var info

    var body: some View {
        let d = DesignScale(info)
        Group {
            if !model.isAvailable {
                sky(isDaylight: true) { message("Weather needs location and network access.", d: d) }
                    .widgetPhase(.error("Weather needs location and network access."))
            } else if let r = model.report {
                sky(isDaylight: r.isDaylight) { content(r, d: d) }.widgetPhase(.ready)
            } else if let error = model.errorMessage {
                sky(isDaylight: true) { message(error, d: d) }.widgetPhase(.error(error))
            } else {
                sky(isDaylight: true) { loading(d: d) }.widgetPhase(.loading)
            }
        }
        .widgetSummary(WidgetSpokenSummary.weather(
            model.report,
            errorMessage: model.isAvailable ? model.errorMessage : "Weather needs location and network access.",
            hours: info.size == .large ? 4 : 0))
        .onAppear { model.start() }
    }

    /// Day sky, darkened just enough for the white text (`WidgetToneLegibility.weatherSky`).
    private static let daySky: (top: Color, bottom: Color) = {
        let s = WidgetToneLegibility.weatherSky(top: RGBAColor(red: 0.184, green: 0.549, blue: 1),
                                                bottom: RGBAColor(red: 0.525, green: 0.765, blue: 1))
        return (Color(rgba: s.top), Color(rgba: s.bottom))
    }()

    /// Day: #2F8CFF → #86C3FF (darkened for contrast, see `daySky`); night: #0E1A3E → #2B3F7E (top to bottom).
    private func sky<C: View>(isDaylight: Bool, @ViewBuilder _ inner: @escaping () -> C) -> some View {
        let night = WidgetDesign.weatherUsesNightSky(tone: info.tone, isDaylight: isDaylight)
        let dayColors = [Self.daySky.top, Self.daySky.bottom]
        let nightColors = [Color(red: 0.055, green: 0.102, blue: 0.243), Color(red: 0.169, green: 0.247, blue: 0.494)]
        return WidgetCanvas { _ in
            ZStack {
                LinearGradient(colors: night ? nightColors : dayColors, startPoint: .top, endPoint: .bottom)
                inner().foregroundStyle(Color.white)
            }
        }
    }

    private func message(_ text: String, d: DesignScale) -> some View {
        Text(text)
            .font(d.pro(10.5, .medium))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.8)
            .padding(d(8))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Same skeleton as the loaded state (city, temperature, line) with dashes.
    private func loading(d: DesignScale) -> some View {
        VStack(alignment: .leading, spacing: d(1)) {
            Text("Weather").font(d.pro(11.5, .semibold)).lineLimit(1)
            Text("--°").font(d.pro(info.size == .small ? 30 : 34, .light)).lineLimit(1)
            Text("Updating…").font(d.pro(10.5, .medium)).opacity(0.9).lineLimit(1)
        }
        .padding(.horizontal, d(11))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .redacted(reason: .placeholder)
    }

    /// Two-tone icon like the canvas (yellow sun or moon, white cloud).
    private func icon(_ c: WeatherCondition, day: Bool, box: CGFloat) -> some View {
        Image(systemName: c.symbolName(isDaylight: day))
            .symbolRenderingMode(.multicolor)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: box, height: box)
            .accessibilityHidden(true)
    }

    private func content(_ r: WeatherReport, d: DesignScale) -> some View {
        let isS = info.size == .small
        return HStack(spacing: d(8)) {
            summary(r, d: d)
                .frame(maxWidth: isS ? .infinity : nil, alignment: .leading)
            if info.size == .medium {
                Spacer(minLength: 0)
                // 48 pt box; the canvas glyph fills about 80 % of its viewBox.
                icon(r.condition, day: r.isDaylight, box: d(40)).frame(width: d(48), height: d(48))
            }
            if info.size == .large {
                hourly(r, d: d)
            }
        }
        .padding(.horizontal, d(11))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// City 11.5/600 (S: initials + 18 pt icon), temperature 30 (S) or 34 light
    /// −0.02em, line 10.5/500 at 90 %.
    private func summary(_ r: WeatherReport, d: DesignScale) -> some View {
        let isS = info.size == .small
        let tempSize: CGFloat = isS ? 30 : 34
        let condition = r.condition.displayName(isDaylight: r.isDaylight)
        return VStack(alignment: .leading, spacing: d(1)) {
            HStack(spacing: d(4)) {
                Text(isS ? Self.shortName(r.locationName) : r.locationName)
                    .font(d.pro(11.5, .semibold))
                    .lineLimit(1)
                if isS {
                    Spacer(minLength: 0)
                    icon(r.condition, day: r.isDaylight, box: d(15)).frame(width: d(18), height: d(18))
                }
            }
            Text(WidgetFormat.degrees(r.temperature))
                .font(d.pro(tempSize, .light))
                .tracking(d.tracking(-0.02, size: tempSize))
                .lineLimit(1)
                .frame(height: d(tempSize * 1.05))
            Group {
                if isS {
                    Text(WidgetDesign.weatherLine(condition: condition, high: r.high, low: r.low, compact: true))
                } else {
                    // "Clear · H:21° L:12°" when it fits, else just "Mostly Sunny".
                    ViewThatFits(in: .horizontal) {
                        Text(WidgetDesign.weatherLine(condition: condition, high: r.high, low: r.low, compact: false))
                        Text(condition)
                    }
                }
            }
            .font(d.pro(10.5, .medium))
            .opacity(0.9)
            .lineLimit(1)
        }
    }

    /// Four columns spread edge to edge after a 25 % white hairline: time
    /// 10/600 at 85 %, 20 pt icon, temperature 12/600.
    private func hourly(_ r: WeatherReport, d: DesignScale) -> some View {
        let hours = Array(r.hourly.prefix(4).enumerated())
        return HStack(spacing: 0) {
            ForEach(hours, id: \.offset) { pair in
                if pair.offset > 0 { Spacer(minLength: 0) }
                hourColumn(pair.element, isNow: pair.offset == 0, d: d)
            }
        }
        .padding(.leading, d(8))
        .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.25)).frame(width: d(1)) }
        .frame(maxWidth: .infinity)
    }

    private func hourColumn(_ h: WeatherReport.Hour, isNow: Bool, d: DesignScale) -> some View {
        let hourText: String = isNow ? "Now" : WidgetDesign.compactHourLabel(h.date.formatted(.dateTime.hour()))
        return VStack(spacing: d(4)) {
            Text(hourText).font(d.pro(10, .semibold)).opacity(0.85).lineLimit(1)
            icon(h.condition, day: Self.isDaytime(h.date), box: d(17)).frame(width: d(20), height: d(20))
            Text(WidgetFormat.degrees(h.temperature)).font(d.pro(12, .semibold)).lineLimit(1)
        }
        .fixedSize()
    }

    /// "San Francisco" → "SF", "London" → "London".
    static func shortName(_ name: String) -> String {
        let words = name.split(separator: " ")
        guard words.count > 1 else { return name }
        return words.compactMap(\.first).map(String.init).joined().uppercased()
    }

    /// Hourly entries don't carry is_day; approximate with local hours 6–18.
    static func isDaytime(_ date: Date) -> Bool { (6..<18).contains(Calendar.current.component(.hour, from: date)) }
}
