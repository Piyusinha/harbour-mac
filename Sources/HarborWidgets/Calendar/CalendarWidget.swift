import SwiftUI
import HarborCore
import HarborSDK

/// `calendar.date`: date tile; M/L add upcoming events (and a week strip at L).
struct CalendarWidget: View {
    @ObservedObject var model: CalendarModel
    @Environment(\.harborWidget) private var info

    var body: some View {
        let palette = WidgetPalette(info)
        TimelineView(.everyMinute) { tl in
            let now = tl.date
            let tile = CalendarTileModel(now: now, events: model.events, locale: Locale.current)
            let nextText: String = tile.nextEvent.map { ". Next: " + $0.title } ?? ""
            let a11yLabel: String = "\(tile.weekdayLong), \(tile.monthName) \(tile.dayNumber)" + nextText
            WidgetCanvas { _ in
                HStack(spacing: 10) {
                    VStack(spacing: 0) {
                        Text(tile.weekdayShort).font(.pro(12, .bold)).tracking(0.5).foregroundStyle(WidgetPalette.red)
                        Text("\(tile.dayNumber)").font(.rounded(38, .regular)).foregroundStyle(palette.fg)
                            .padding(.top, 2).padding(.bottom, 3)
                        Text(tile.monthName).font(.pro(10)).foregroundStyle(palette.fg2).lineLimit(1)
                    }
                    .frame(width: 62)
                    if info.size != .small {
                        Rectangle().fill(palette.track).frame(width: 1).padding(.vertical, 12)
                        VStack(alignment: .leading, spacing: 4) {
                            if info.size == .large { weekStrip(tile, palette) }
                            agenda(tile, now: now, palette: palette)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(a11yLabel))
        }
        .onAppear { model.start() }
        .widgetPhase(.ready)
    }

    private func weekStrip(_ tile: CalendarTileModel, _ palette: WidgetPalette) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(tile.week.enumerated()), id: \.offset) { _, d in
                Text("\(d.dayNumber)")
                    .font(.pro(10.5, .semibold))
                    .foregroundStyle(d.isToday ? Color.white : palette.fg2)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(d.isToday ? WidgetPalette.red : Color.clear))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.bottom, 1)
    }

    @ViewBuilder
    private func agenda(_ tile: CalendarTileModel, now: Date, palette: WidgetPalette) -> some View {
        let isLarge = info.size == .large
        if model.isAvailable && model.authorization != .granted {
            VStack(alignment: .leading, spacing: 4) {
                Text("See your events").font(.pro(11.5, .semibold)).foregroundStyle(palette.fg)
                if model.authorization == .denied {
                    Text("Allow Calendar in System Settings").font(.pro(10)).foregroundStyle(palette.fg2).lineLimit(2)
                } else {
                    WidgetPillButton(title: "Allow Access", foreground: palette.fg, background: palette.tile) { model.requestAccess() }
                }
            }
        } else if tile.upcoming.isEmpty {
            Text("No more events today").font(.pro(11.5, .medium)).foregroundStyle(palette.fg2).lineLimit(2)
        } else {
            ForEach(tile.upcoming.prefix(2)) { event in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color(rgba: event.calendarColor))
                        .frame(width: 3, height: isLarge ? 15 : 26)
                    Group {
                        if isLarge {
                            HStack(spacing: 6) { title(event, palette); Spacer(minLength: 0); time(event, now: now, palette) }
                        } else {
                            VStack(alignment: .leading, spacing: 1) { title(event, palette); time(event, now: now, palette) }
                        }
                    }
                }
            }
        }
    }

    private func title(_ e: CalendarEvent, _ palette: WidgetPalette) -> some View {
        Text(e.title).font(.pro(11.5, .semibold)).foregroundStyle(palette.fg).lineLimit(1)
    }

    private func time(_ e: CalendarEvent, now: Date, _ palette: WidgetPalette) -> some View {
        Text(CalendarTileModel.relativeText(for: e, now: now, locale: Locale.current)).font(.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(1)
    }
}
