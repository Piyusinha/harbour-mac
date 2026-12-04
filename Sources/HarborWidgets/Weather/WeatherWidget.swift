import SwiftUI
import HarborCore
import HarborSDK

/// `weather.current`: S = city, icon, temp, hi/lo; M = + condition and big
/// icon; L = + hourly forecast. Always drawn on a sky gradient (day/night).
struct WeatherWidget: View {
    @ObservedObject var model: WeatherModel
    @Environment(\.harborWidget) private var info

    var body: some View {
        Group {
            if !model.isAvailable {
                sky(isDay: true) { message("Weather needs location and network access.") }
                    .widgetPhase(.error("Weather needs location and network access."))
            } else if let r = model.report {
                sky(isDay: r.isDaylight) { content(r) }.widgetPhase(.ready)
            } else if let error = model.errorMessage {
                sky(isDay: true) { message(error) }.widgetPhase(.error(error))
            } else {
                sky(isDay: true) { message("Loading…") }.widgetPhase(.loading)
            }
        }
        .onAppear { model.start() }
    }

    private func sky<C: View>(isDay: Bool, @ViewBuilder _ inner: @escaping () -> C) -> some View {
        WidgetCanvas { _ in
            ZStack {
                LinearGradient(colors: isDay ? [Color(red: 0.184, green: 0.549, blue: 1), Color(red: 0.525, green: 0.765, blue: 1)]
                                             : [Color(red: 0.055, green: 0.102, blue: 0.243), Color(red: 0.169, green: 0.247, blue: 0.494)],
                               startPoint: .top, endPoint: .bottom)
                inner().foregroundStyle(.white)
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.pro(10.5, .medium)).multilineTextAlignment(.center).lineLimit(3).padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func icon(_ c: WeatherCondition, day: Bool, size: CGFloat) -> some View {
        Image(systemName: c.symbolName(isDaylight: day))
            .symbolRenderingMode(.multicolor)
            .font(.system(size: size))
            .accessibilityHidden(true)
    }

    private func content(_ r: WeatherReport) -> some View {
        let isS = info.size == .small
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(isS ? Self.shortName(r.locationName) : r.locationName).font(.pro(11.5, .semibold)).lineLimit(1)
                    if isS { Spacer(minLength: 0); icon(r.condition, day: r.isDaylight, size: 15) }
                }
                Text(WidgetFormat.degrees(r.temperature)).font(.system(size: isS ? 30 : 34, weight: .light)).tracking(-0.5).lineLimit(1)
                Text(isS ? "H:\(WidgetFormat.degrees(r.high)) L:\(WidgetFormat.degrees(r.low))"
                         : "\(r.condition.displayName(isDaylight: r.isDaylight)) · H:\(WidgetFormat.degrees(r.high)) L:\(WidgetFormat.degrees(r.low))")
                    .font(.pro(10.5, .medium)).opacity(0.9).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: isS ? .infinity : nil, alignment: .leading)
            if info.size == .medium {
                Spacer(minLength: 0)
                icon(r.condition, day: r.isDaylight, size: 40)
            }
            if info.size == .large {
                HStack(spacing: 0) {
                    ForEach(Array(r.hourly.prefix(4).enumerated()), id: \.offset) { i, h in
                        VStack(spacing: 4) {
                            Text(i == 0 ? "Now" : h.date.formatted(.dateTime.hour())).font(.pro(10, .semibold)).opacity(0.85).lineLimit(1)
                            icon(h.condition, day: Self.isDaytime(h.date), size: 16).frame(height: 20)
                            Text(WidgetFormat.degrees(h.temperature)).font(.pro(12, .semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.leading, 8)
                .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1) }
            }
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Weather in \(r.locationName): \(WidgetFormat.degrees(r.temperature)), \(r.condition.displayName(isDaylight: r.isDaylight))"))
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
