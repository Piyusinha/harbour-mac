import SwiftUI
import HarborCore
import HarborSDK

/// Which metric a stats widget shows. `all` is the designed multi-metric layout.
enum StatsMetric: String, CaseIterable {
    case all, cpu, memory, disk, network, temperature

    init(variant: String?) { self = StatsMetric(rawValue: variant ?? "all") ?? .all }

    var label: String {
        switch self {
        case .all: return "STATS"; case .cpu: return "CPU"; case .memory: return "RAM"
        case .disk: return "DISK"; case .network: return "NET"; case .temperature: return "TEMP"
        }
    }

    var color: Color {
        switch self {
        case .all, .cpu: return WidgetPalette.blue
        case .memory: return WidgetPalette.green
        case .disk: return WidgetPalette.timerOrange
        case .network: return Color(red: 0.25, green: 0.78, blue: 0.88)
        case .temperature: return WidgetPalette.pink
        }
    }
}

/// `system.stats`: rings and sparklines for CPU, memory, disk, network, temperature.
struct SystemStatsWidget: View {
    let context: WidgetContext
    @ObservedObject var model: SystemStatsModel
    @Environment(\.harborWidget) private var info

    private var unit: TemperatureUnit { context.string("temperatureUnit") == "fahrenheit" ? .fahrenheit : .celsius }

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        Group {
            if !model.isAvailable {
                WidgetCanvas { _ in placeholder(palette, d: d) }
                    .widgetPhase(.error("Allow \"Read CPU, memory, disk and network usage\" for Harbor's built-in widgets."))
            } else if let s = model.snapshot {
                WidgetCanvas { _ in
                    layout(s, metric: StatsMetric(variant: context.variant), palette: palette, d: d)
                        .padding(.horizontal, d(9))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
                        .foregroundStyle(palette.fg)
                }
                .widgetPhase(.ready)
            } else {
                WidgetCanvas { _ in placeholder(palette, d: d) }.widgetPhase(.loading)
            }
        }
        .widgetSummary(model.isAvailable
            ? WidgetSpokenSummary.stats(model.snapshot, metric: StatsMetric(variant: context.variant).rawValue, unit: unit)
            : WidgetSpokenSummary(label: "System Stats", value: "needs permission"))
        .onAppear { model.addDemand() }
        .onDisappear { model.removeDemand() }
    }

    /// Empty CPU ring in the S/M position while the first sample arrives.
    private func placeholder(_ palette: WidgetPalette, d: DesignScale) -> some View {
        RingGauge(progress: 0, color: StatsMetric.cpu.color, track: palette.track, diameter: d(62))
            .padding(.horizontal, d(9))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
    }

    // MARK: Values

    private func fraction(_ m: StatsMetric, _ s: SystemSnapshot) -> Double {
        switch m {
        case .all, .cpu: return s.cpuUsage
        case .memory: return s.memoryUsage
        case .disk: return s.diskUsage
        case .network:
            let peak = max(model.netInHistory.peak, 1)
            return s.networkInBytesPerSec / peak
        case .temperature: return WidgetDesign.temperatureRingFraction(celsius: s.cpuTemperature)
        }
    }

    private func short(_ m: StatsMetric, _ s: SystemSnapshot) -> String {
        switch m {
        case .all, .cpu: return WidgetFormat.percent(s.cpuUsage)
        case .memory: return WidgetFormat.percent(s.memoryUsage)
        case .disk: return WidgetFormat.percent(s.diskUsage)
        case .network: return WidgetFormat.rate(s.networkInBytesPerSec)
        case .temperature: return s.cpuTemperature.map { WidgetFormat.temperature($0, unit: unit) } ?? "—"
        }
    }

    private func detail(_ m: StatsMetric, _ s: SystemSnapshot) -> String {
        switch m {
        case .all, .cpu: return "\(s.perCoreUsage.count) cores"
        case .memory: return "\(WidgetFormat.bytes(s.memoryUsed)) of \(WidgetFormat.bytes(s.memoryTotal))"
        case .disk: return "\(WidgetFormat.bytes(s.diskTotal > s.diskUsed ? s.diskTotal - s.diskUsed : 0)) free"
        case .network: return "↑ \(WidgetFormat.rate(s.networkOutBytesPerSec))"
        case .temperature: return s.cpuTemperature == nil ? "No sensor" : "CPU"
        }
    }

    private func history(_ m: StatsMetric) -> SampleHistory {
        switch m {
        case .all, .cpu: return model.cpuHistory
        case .memory: return model.memoryHistory
        case .disk: return model.memoryHistory
        case .network: return model.netInHistory
        case .temperature: return model.temperatureHistory
        }
    }

    // MARK: Layouts

    @ViewBuilder
    private func layout(_ s: SystemSnapshot, metric: StatsMetric, palette: WidgetPalette, d: DesignScale) -> some View {
        if metric == .all {
            designedLayout(s, palette: palette, d: d)
        } else {
            singleMetricLayout(s, metric: metric, palette: palette, d: d)
        }
    }

    /// Mirrors the canvas: S = CPU ring; M = CPU ring + memory bar, temp, net
    /// (10 pt gap); L = four 42 pt rings + network column (8 pt gaps).
    @ViewBuilder
    private func designedLayout(_ s: SystemSnapshot, palette: WidgetPalette, d: DesignScale) -> some View {
        switch info.size {
        case .small:
            bigRing(.cpu, s, palette, d: d)
        case .medium:
            HStack(spacing: d(10)) {
                bigRing(.cpu, s, palette, d: d)
                mediumRows(s, palette: palette, d: d)
            }
        case .large:
            HStack(spacing: d(8)) {
                ForEach([StatsMetric.cpu, .memory, .disk, .temperature], id: \.self) { m in
                    smallRing(m, s, palette, d: d)
                }
                networkColumn(s, palette: palette, d: d)
            }
        }
    }

    /// 10.5 pt rows 5 pt apart; memory has a 4 pt green bar 2 pt below.
    private func mediumRows(_ s: SystemSnapshot, palette: WidgetPalette, d: DesignScale) -> some View {
        let temp: String = s.cpuTemperature.map { WidgetFormat.temperature($0, unit: unit, showUnit: true) } ?? "\u{2014}"
        return VStack(alignment: .leading, spacing: d(5)) {
            VStack(spacing: d(2)) {
                row("Memory", WidgetFormat.bytes(s.memoryUsed), palette)
                BarGauge(progress: s.memoryUsage, color: StatsMetric.memory.color, track: palette.track, height: d(4))
            }
            row("Temp", temp, palette)
            row("Net", "\u{2193} " + WidgetFormat.rate(s.networkInBytesPerSec), palette)
        }
        .font(d.pro(10.5))
        .frame(maxWidth: .infinity)
    }

    /// 42 pt ring (stroke 4.5/40) with the value 10.5/700 inside and the label
    /// 8.5/700 +0.06em below, 3 pt apart.
    private func smallRing(_ m: StatsMetric, _ s: SystemSnapshot, _ palette: WidgetPalette, d: DesignScale) -> some View {
        let value: String
        if m == .temperature {
            value = s.cpuTemperature.map { WidgetFormat.temperature($0, unit: unit) } ?? "\u{2014}"
        } else {
            value = WidgetFormat.percent(fraction(m, s))
        }
        return VStack(spacing: d(3)) {
            ZStack {
                RingGauge(progress: fraction(m, s), color: m.color, track: palette.track, diameter: d(42), viewBoxStroke: 4.5)
                Text(value)
                    .font(d.pro(10.5, .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .padding(.horizontal, d(5))
            }
            .frame(width: d(42), height: d(42))
            Text(m.label)
                .font(d.pro(8.5, .bold))
                .tracking(d.tracking(0.06, size: 8.5))
                .foregroundStyle(palette.fg2)
                .lineLimit(1)
        }
        .frame(width: d(42))
    }

    private func networkColumn(_ s: SystemSnapshot, palette: WidgetPalette, d: DesignScale) -> some View {
        VStack(alignment: .leading, spacing: d(3)) {
            Text("\u{2193} " + WidgetFormat.rate(s.networkInBytesPerSec))
            Text("\u{2191} " + WidgetFormat.rate(s.networkOutBytesPerSec))
            Text("NET")
                .font(d.pro(8.5, .bold))
                .tracking(d.tracking(0.06, size: 8.5))
                .foregroundStyle(palette.fg2)
        }
        .font(d.pro(10.5, .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// Not on the canvas: a single metric keeps the 62 pt ring and adds a
    /// detail line and a sparkline in M/L.
    @ViewBuilder
    private func singleMetricLayout(_ s: SystemSnapshot, metric: StatsMetric, palette: WidgetPalette, d: DesignScale) -> some View {
        switch info.size {
        case .small:
            bigRing(metric, s, palette, d: d)
        case .medium, .large:
            HStack(spacing: d(10)) {
                bigRing(metric, s, palette, d: d)
                VStack(alignment: .leading, spacing: d(3)) {
                    Text(detail(metric, s)).font(d.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(1)
                    Sparkline(values: history(metric).values, color: metric.color, maxValue: metric == .cpu || metric == .memory ? 1 : nil)
                        .frame(height: d(info.size == .large ? 40 : 30))
                }
            }
        }
    }

    /// 62 pt ring (stroke 4/40), value 14/700 over a label 8.5/700 +0.06em.
    private func bigRing(_ m: StatsMetric, _ s: SystemSnapshot, _ palette: WidgetPalette, d: DesignScale) -> some View {
        ZStack {
            RingGauge(progress: fraction(m, s), color: m.color, track: palette.track, diameter: d(62))
            VStack(spacing: 0) {
                Text(short(m, s))
                    .font(d.pro(m == .network ? 10 : 14, .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(m == .all ? "CPU" : m.label)
                    .font(d.pro(8.5, .bold))
                    .tracking(d.tracking(0.06, size: 8.5))
                    .foregroundStyle(palette.fg2)
            }
            .padding(.horizontal, d(9))
        }
        .frame(width: d(62), height: d(62))
    }

    private func row(_ label: String, _ value: String, _ palette: WidgetPalette) -> some View {
        HStack {
            Text(label).foregroundStyle(palette.fg2)
            Spacer(minLength: 4)
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .lineLimit(1)
    }
}
