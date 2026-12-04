import SwiftUI
import HarborCore
import HarborSDK

/// `calendar.date`: date tile; M adds the next two events, L adds the week strip.
struct CalendarWidget: View {
    @ObservedObject var model: CalendarModel
    @Environment(\.harborWidget) private var info
    @ObservedObject private var activity = WidgetActivity.shared

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        TimelineView(AlignedTimelineSchedule(every: 60, paused: !activity.isDockOnScreen)) { tl in
            let now = tl.date
            let tile = CalendarTileModel(now: now, events: model.events, locale: Locale.current)
            let nextText: String = tile.nextEvent.map { ". Next: " + $0.title } ?? ""
            let a11yLabel: String = "\(tile.weekdayLong), \(tile.monthName) \(tile.dayNumber)" + nextText
            WidgetCanvas { _ in
                HStack(spacing: d(10)) {
                    dateTile(tile, palette: palette, d: d)
                    if info.size != .small {
                        Rectangle().fill(palette.track).frame(width: d(1)).padding(.vertical, d(12))
                        VStack(alignment: .leading, spacing: d(4)) {
                            if info.size == .large { weekStrip(tile, palette, d: d) }
                            agenda(tile, now: now, palette: palette, d: d)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, d(9))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(a11yLabel))
        }
        .onAppear { model.start() }
        .widgetPhase(model.isAvailable ? WidgetPhase.ready : WidgetPhase.error("Allow \"Read your calendars\" for Harbor's built-in widgets."))
    }

    /// 62 pt column with CSS line-height 1: "THU" 12/700 red +0.04em, day 38
    /// rounded/400 (2 pt above, 3 pt below), month 10 pt fg2. Each line is
    /// framed to its font size so the block is as compact as the canvas.
    private func dateTile(_ tile: CalendarTileModel, palette: WidgetPalette, d: DesignScale) -> some View {
        VStack(spacing: 0) {
            Text(tile.weekdayShort)
                .font(d.pro(12, .bold))
                .tracking(d.tracking(0.04, size: 12))
                .foregroundStyle(WidgetPalette.red)
                .frame(height: d(12))
            Text("\(tile.dayNumber)")
                .font(d.rounded(38, .regular))
                .foregroundStyle(palette.fg)
                .frame(height: d(38))
                .padding(.top, d(2))
                .padding(.bottom, d(3))
            Text(tile.monthName)
                .font(d.pro(10))
                .foregroundStyle(palette.fg2)
                .frame(height: d(10))
        }
        .lineLimit(1)
        .frame(width: d(62))
    }

    /// Seven 18 pt day circles, spread edge to edge (CSS space-between); today
    /// is white on red.
    private func weekStrip(_ tile: CalendarTileModel, _ palette: WidgetPalette, d: DesignScale) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(tile.week.enumerated()), id: \.offset) { index, day in
                if index > 0 { Spacer(minLength: 0) }
                Text("\(day.dayNumber)")
                    .font(d.pro(10.5, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(day.isToday ? Color.white : palette.fg2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: d(18), height: d(18))
                    .background(Circle().fill(day.isToday ? WidgetPalette.red : Color.clear))
            }
        }
        .padding(.bottom, d(1))
    }

    @ViewBuilder
    private func agenda(_ tile: CalendarTileModel, now: Date, palette: WidgetPalette, d: DesignScale) -> some View {
        if !model.isAvailable {
            notice("Calendar access off", detail: "Enable it in Harbor's extension settings", palette: palette, d: d)
        } else if model.authorization != .granted {
            VStack(alignment: .leading, spacing: d(4)) {
                Text("See your events").font(d.pro(11.5, .semibold)).foregroundStyle(palette.fg).lineLimit(1)
                if model.authorization == .denied {
                    Text("Allow Calendar in System Settings").font(d.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(2)
                } else {
                    WidgetPillButton(title: "Allow Access", foreground: palette.fg, background: palette.tile,
                                     height: d(22), font: d.pro(10.5, .semibold), horizontalPadding: d(10)) { model.requestAccess() }
                }
            }
        } else if tile.upcoming.isEmpty {
            notice("No more events", detail: "Enjoy the rest of today", palette: palette, d: d)
        } else {
            ForEach(tile.upcoming.prefix(2)) { event in
                eventRow(event, now: now, palette: palette, d: d)
            }
        }
    }

    /// Event: 3 pt colour bar (26 pt tall in M, 15 pt in L). M stacks title and
    /// time (1 pt apart); L puts them on one row, 6 pt apart.
    @ViewBuilder
    private func eventRow(_ event: CalendarEvent, now: Date, palette: WidgetPalette, d: DesignScale) -> some View {
        let isLarge = info.size == .large
        HStack(spacing: d(6)) {
            Capsule().fill(Color(rgba: event.calendarColor))
                .frame(width: d(3), height: d(isLarge ? 15 : 26))
            if isLarge {
                HStack(spacing: d(6)) {
                    title(event, palette, d: d)
                    Spacer(minLength: 0)
                    time(event, now: now, palette, d: d)
                }
            } else {
                VStack(alignment: .leading, spacing: d(1)) {
                    title(event, palette, d: d)
                    time(event, now: now, palette, d: d)
                }
            }
        }
    }

    private func notice(_ title: String, detail: String, palette: WidgetPalette, d: DesignScale) -> some View {
        VStack(alignment: .leading, spacing: d(1)) {
            Text(title).font(d.pro(11.5, .semibold)).foregroundStyle(palette.fg).lineLimit(1)
            Text(detail).font(d.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(2)
        }
    }

    private func title(_ e: CalendarEvent, _ palette: WidgetPalette, d: DesignScale) -> some View {
        Text(e.title).font(d.pro(11.5, .semibold)).foregroundStyle(palette.fg).lineLimit(1)
    }

    private func time(_ e: CalendarEvent, now: Date, _ palette: WidgetPalette, d: DesignScale) -> some View {
        Text(CalendarTileModel.relativeText(for: e, now: now, locale: Locale.current))
            .font(d.pro(10.5))
            .foregroundStyle(palette.fg2)
            .lineLimit(1)
            .fixedSize()
    }
}
