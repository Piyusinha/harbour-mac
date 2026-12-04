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
        Group {
            if !model.isAvailable {
                WidgetCanvas { _ in placeholder(palette) }
                    .widgetPhase(.error("Allow \"Read CPU, memory, disk and network usage\" for Harbor's built-in widgets."))
            } else if let s = model.snapshot {
                WidgetCanvas { _ in
                    layout(s, metric: StatsMetric(variant: context.variant), palette: palette)
                        .padding(.horizontal, 9)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
                        .foregroundStyle(palette.fg)
                }
                .widgetPhase(.ready)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("CPU \(WidgetFormat.percent(s.cpuUsage)), memory \(WidgetFormat.percent(s.memoryUsage))"))
            } else {
                WidgetCanvas { _ in placeholder(palette) }.widgetPhase(.loading)
            }
        }
        .onAppear { model.addDemand() }
        .onDisappear { model.removeDemand() }
    }

    private func placeholder(_ palette: WidgetPalette) -> some View {
        RingGauge(progress: 0, color: StatsMetric.cpu.color, track: palette.track, lineWidth: 6)
            .frame(width: 62, height: 62)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        case .temperature: return ((s.cpuTemperature ?? 0) / 100).clamped(to: 0...1)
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
    private func layout(_ s: SystemSnapshot, metric: StatsMetric, palette: WidgetPalette) -> some View {
        if metric == .all {
            designedLayout(s, palette: palette)
        } else {
            singleMetricLayout(s, metric: metric, palette: palette)
        }
    }

    /// Mirrors the design canvas.
    @ViewBuilder
    private func designedLayout(_ s: SystemSnapshot, palette: WidgetPalette) -> some View {
        switch info.size {
        case .small:
            bigRing(.cpu, s, palette)
        case .medium:
            HStack(spacing: 10) {
                bigRing(.cpu, s, palette)
                VStack(alignment: .leading, spacing: 5) {
                    VStack(spacing: 2) {
                        row("Memory", WidgetFormat.bytes(s.memoryUsed), palette)
                        BarGauge(progress: s.memoryUsage, color: StatsMetric.memory.color, track: palette.track)
                    }
                    row("Temp", short(.temperature, s), palette)
                    row("Net", "↓ " + WidgetFormat.rate(s.networkInBytesPerSec), palette)
                }
                .font(.pro(10.5))
            }
        case .large:
            HStack(spacing: 8) {
                ForEach([StatsMetric.cpu, .memory, .disk, .temperature], id: \.self) { m in
                    VStack(spacing: 3) {
                        ZStack {
                            RingGauge(progress: fraction(m, s), color: m.color, track: palette.track, lineWidth: 4.5)
                            Text(m == .temperature ? (s.cpuTemperature.map { WidgetFormat.temperature($0, unit: unit) } ?? "—") : WidgetFormat.percent(fraction(m, s)))
                                .font(.pro(10.5, .bold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                        }
                        .frame(width: 42, height: 42)
                        Text(m.label).font(.pro(8.5, .bold)).tracking(0.5).foregroundStyle(palette.fg2)
                    }
                    .frame(width: 42)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("↓ " + WidgetFormat.rate(s.networkInBytesPerSec))
                    Text("↑ " + WidgetFormat.rate(s.networkOutBytesPerSec))
                    Text("NET").font(.pro(8.5, .bold)).tracking(0.5).foregroundStyle(palette.fg2)
                }
                .font(.pro(10.5, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    @ViewBuilder
    private func singleMetricLayout(_ s: SystemSnapshot, metric: StatsMetric, palette: WidgetPalette) -> some View {
        switch info.size {
        case .small:
            bigRing(metric, s, palette)
        case .medium, .large:
            HStack(spacing: 10) {
                bigRing(metric, s, palette)
                VStack(alignment: .leading, spacing: 3) {
                    Text(detail(metric, s)).font(.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(1)
                    Sparkline(values: history(metric).values, color: metric.color, maxValue: metric == .cpu || metric == .memory ? 1 : nil)
                        .frame(height: info.size == .large ? 40 : 30)
                }
            }
        }
    }

    private func bigRing(_ m: StatsMetric, _ s: SystemSnapshot, _ palette: WidgetPalette) -> some View {
        ZStack {
            RingGauge(progress: fraction(m, s), color: m.color, track: palette.track, lineWidth: 6)
            VStack(spacing: 0) {
                Text(short(m, s)).font(.pro(m == .network ? 10 : 14, .bold)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                Text(m == .all ? "CPU" : m.label).font(.pro(8.5, .bold)).tracking(0.5).foregroundStyle(palette.fg2)
            }
            .padding(.horizontal, 8)
        }
        .frame(width: 62, height: 62)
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
