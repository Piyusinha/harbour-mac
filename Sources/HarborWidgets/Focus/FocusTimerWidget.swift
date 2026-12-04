import SwiftUI
import HarborCore
import HarborSDK

/// `focus.timer`: ring with time left; M adds title, status and Start/Pause;
/// L adds session dots and Reset (Skip is an accessibility action, as the
/// canvas has no room for a second pill).
struct FocusTimerWidget: View {
    @ObservedObject var model: FocusTimerModel
    @Environment(\.harborWidget) private var info

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        let timer = model.timer
        let remaining = model.remaining
        let ringColor = timer.phase.isBreak ? WidgetPalette.green : WidgetPalette.timerOrange
        let summary = WidgetSpokenSummary.focusTimer(timer, now: model.now)
        WidgetCanvas { _ in
            HStack(spacing: d(10)) {
                // The ring is the timer's summary and its Start/Pause button.
                ring(timer, remaining: remaining, color: ringColor, palette: palette, d: d)
                    .accessibilityValue(Text(summary.value))
                if info.size != .small {
                    details(timer, remaining: remaining, color: ringColor, palette: palette, d: d)
                }
                if info.size == .large {
                    Spacer(minLength: 0)
                    sessions(timer, palette: palette, d: d)
                }
            }
            .foregroundStyle(palette.fg)
            .padding(.horizontal, d(9))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
        }
        .widgetContainer(summary)
        .accessibilityAction(named: Text("Skip to next phase")) { model.skip() }
        .accessibilityAction(named: Text("Reset focus timer")) { model.reset() }
        .widgetPhase(.ready)
    }

    /// 62 pt ring (stroke 4/40), time 14 rounded/700, "FOCUS" 8/700 +0.06em.
    private func ring(_ timer: FocusTimer, remaining: TimeInterval, color: Color, palette: WidgetPalette, d: DesignScale) -> some View {
        Button { model.toggle() } label: {
            ZStack {
                RingGauge(progress: model.fractionRemaining, color: color, track: palette.track, diameter: d(62))
                VStack(spacing: 0) {
                    Text(WidgetFormat.duration(remaining))
                        .accessibilityHidden(true)
                        .font(d.rounded(14, .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(timer.phase.isBreak ? "BREAK" : "FOCUS")
                        .font(d.pro(8, .bold))
                        .tracking(d.tracking(0.06, size: 8))
                        .foregroundStyle(palette.fg2)
                }
                .padding(.horizontal, d(9))
            }
            .frame(width: d(62), height: d(62))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(timer.isRunning ? "Pause focus timer" : "Start focus timer")
    }

    /// "Deep work" 13/600, status 10.5 fg2, then a 24 pt pill (12 pt padding,
    /// 11.5/600 #1C1C1E on the ring colour), 3 pt below.
    private func details(_ timer: FocusTimer, remaining: TimeInterval, color: Color, palette: WidgetPalette, d: DesignScale) -> some View {
        let buttonTitle: String
        if timer.isRunning {
            buttonTitle = "Pause"
        } else {
            buttonTitle = timer.remaining(at: model.now) < timer.phaseDuration ? "Resume" : "Start"
        }
        return VStack(alignment: .leading, spacing: d(3)) {
            Group {
                Text(timer.phase == .focus ? "Deep work" : timer.phase.title).font(d.pro(13, .semibold)).lineLimit(1)
                Text(subtitle(timer, remaining)).font(d.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(1)
            }
            .accessibilityHidden(true) // spoken by the ring's value
            WidgetPillButton(title: buttonTitle, foreground: Color(red: 0.11, green: 0.11, blue: 0.12), background: color,
                             height: d(24), font: d.pro(11.5, .semibold), horizontalPadding: d(12)) { model.toggle() }
                .accessibilityLabel("\(buttonTitle) focus timer")
                .padding(.top, d(3))
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// 8 pt dots 4 pt apart, "Session 3 of 4" 10 pt fg2, 22 pt Reset pill.
    private func sessions(_ timer: FocusTimer, palette: WidgetPalette, d: DesignScale) -> some View {
        let count = max(1, timer.configuration.sessionsBeforeLongBreak)
        return VStack(alignment: .trailing, spacing: d(6)) {
            Group {
                HStack(spacing: d(4)) {
                    ForEach(0..<count, id: \.self) { i in
                        sessionDot(index: i, timer: timer, palette: palette, d: d)
                    }
                }
                Text("Session \(timer.sessionNumber) of \(count)")
                    .font(d.pro(10)).foregroundStyle(palette.fg2).lineLimit(1)
            }
            .accessibilityHidden(true) // the session is in the ring's value
            WidgetPillButton(title: "Reset", foreground: palette.fg, background: palette.tile,
                             height: d(22), font: d.pro(10.5, .semibold), horizontalPadding: d(10)) { model.reset() }
                .accessibilityLabel("Reset focus timer")
        }
        .padding(.trailing, d(2))
        .fixedSize()
    }

    private func subtitle(_ t: FocusTimer, _ remaining: TimeInterval) -> String {
        if t.isRunning { return "Ends in \(Int((remaining / 60).rounded(.up))) min" }
        return "\(Int(t.phaseDuration / 60)) min \u{00B7} " + (remaining < t.phaseDuration ? "Paused" : "Ready")
    }

    /// Done: filled orange; current: track fill with a 1.5 pt orange ring.
    @ViewBuilder
    private func sessionDot(index i: Int, timer: FocusTimer, palette: WidgetPalette, d: DesignScale) -> some View {
        let done = i < timer.completedInCycle
        let current = i == timer.completedInCycle && timer.phase == .focus
        Circle()
            .fill(done ? WidgetPalette.timerOrange : palette.track)
            .overlay(Circle().strokeBorder(WidgetPalette.timerOrange, lineWidth: current ? d(1.5) : 0))
            .frame(width: d(8), height: d(8))
    }
}
