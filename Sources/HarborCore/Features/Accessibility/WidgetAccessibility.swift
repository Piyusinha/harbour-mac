import Foundation

/// What VoiceOver says for a built-in widget: a short, stable label (what the
/// widget is) and a value with the live content, so a ticking clock or a moving
/// track position doesn't re-announce the widget's name. The widget's buttons
/// stay separate, labelled elements; the same commands are also offered as
/// actions on the summary (`actions`), so the Small size, which hides most
/// buttons, can still be driven from VoiceOver.
public struct WidgetSpokenSummary: Equatable, Sendable {
    public var label: String
    public var value: String

    public init(label: String, value: String) { self.label = label; self.value = value }

    // MARK: Clock

    /// "9:41 AM, Thursday, December 4" (+ "; London 14:41, Tokyo 22:41").
    public static func clock(name: String = "Clock", time: DigitalTime, dateText: String? = nil,
                             worldClocks: [(city: String, time: String)] = []) -> WidgetSpokenSummary {
        var value = [time.hourMinute, time.period].compactMap { $0 }.joined(separator: " ")
        if let dateText, !dateText.isEmpty { value += ", " + dateText }
        if !worldClocks.isEmpty {
            value += "; " + worldClocks.map { "\($0.city) \($0.time)" }.joined(separator: ", ")
        }
        return WidgetSpokenSummary(label: name, value: value)
    }

    // MARK: Now Playing

    /// "Midnight City by M83, playing, 1 minute 23 seconds of 4 minutes 3 seconds".
    public static func nowPlaying(_ info: NowPlayingInfo?, at now: Date, isAvailable: Bool = true,
                                  isLoading: Bool = false) -> WidgetSpokenSummary {
        let label = "Now Playing"
        guard isAvailable else { return WidgetSpokenSummary(label: label, value: "needs permission") }
        guard let info else { return WidgetSpokenSummary(label: label, value: isLoading ? "loading" : "nothing playing") }
        var parts: [String] = []
        let by = info.artist.isEmpty ? info.album : info.artist
        parts.append(by.isEmpty ? info.title : "\(info.title) by \(by)")
        parts.append(info.isPlaying ? "playing" : "paused")
        if let elapsed = info.elapsed(at: now) {
            if let duration = info.duration, duration > 0 {
                parts.append("\(spokenDuration(elapsed)) of \(spokenDuration(duration))")
            } else {
                parts.append(spokenDuration(elapsed))
            }
        }
        return WidgetSpokenSummary(label: label, value: parts.joined(separator: ", "))
    }

    // MARK: Calendar

    /// "Thursday, December 4. Next: Standup, in 15 min" / "No more events today".
    public static func calendar(_ tile: CalendarTileModel, now: Date, canReadEvents: Bool,
                                locale: Locale = Locale(identifier: "en_US"), timeZone: TimeZone = .current,
                                use24Hour: Bool? = nil) -> WidgetSpokenSummary {
        var value = "\(tile.weekdayLong), \(tile.monthName) \(tile.dayNumber)"
        if !canReadEvents {
            value += ". Events need calendar access"
        } else if let next = tile.nextEvent {
            // With `use24Hour`, speak what the tile shows ("at 14:30"); else the older relative text.
            let when: String
            if let use24Hour {
                let t = CalendarTileModel.eventTimeText(for: next, now: now, use24Hour: use24Hour, locale: locale, timeZone: timeZone)
                when = t.first?.isNumber == true ? "at " + t : t
            } else {
                when = CalendarTileModel.relativeText(for: next, now: now, locale: locale, timeZone: timeZone)
            }
            value += ". Next: \(next.title), " + when
            if tile.upcoming.count > 1 {
                value += tile.upcoming.count == 2 ? ". 1 more event today" : ". \(tile.upcoming.count - 1) more events today"
            }
        } else {
            value += ". No more events today"
        }
        return WidgetSpokenSummary(label: "Calendar", value: value)
    }

    // MARK: Weather

    /// "San Francisco, 18°, Sunny, high 21°, low 12°" (+ ", next hours 19°, 17°…").
    public static func weather(_ report: WeatherReport?, errorMessage: String? = nil, hours: Int = 0) -> WidgetSpokenSummary {
        guard let r = report else {
            return WidgetSpokenSummary(label: "Weather", value: errorMessage ?? "loading")
        }
        var value = "\(r.locationName), \(WidgetFormat.degrees(r.temperature)), \(r.condition.displayName(isDaylight: r.isDaylight)), " +
            "high \(WidgetFormat.degrees(r.high)), low \(WidgetFormat.degrees(r.low))"
        let next = r.hourly.prefix(hours).dropFirst()
        if !next.isEmpty {
            value += ". Next hours: " + next.map { WidgetFormat.degrees($0.temperature) }.joined(separator: ", ")
        }
        return WidgetSpokenSummary(label: "Weather", value: value)
    }

    // MARK: System stats

    /// The metrics the widget shows, in its own order. `metric` is the
    /// widget's variant ("all", "cpu", "memory", "disk", "network", "temperature").
    public static func stats(_ s: SystemSnapshot?, metric: String = "all", unit: TemperatureUnit = .celsius) -> WidgetSpokenSummary {
        guard let s else { return WidgetSpokenSummary(label: "System Stats", value: "loading") }
        let cpu = "CPU \(WidgetFormat.percent(s.cpuUsage))"
        let memory = "memory \(WidgetFormat.percent(s.memoryUsage)), \(WidgetFormat.bytes(s.memoryUsed)) of \(WidgetFormat.bytes(s.memoryTotal))"
        let disk = "disk \(WidgetFormat.percent(s.diskUsage)) full"
        let temperature = "temperature " + (s.cpuTemperature.map { WidgetFormat.temperature($0, unit: unit, showUnit: true) } ?? "unavailable")
        let network = "network down \(WidgetFormat.rate(s.networkInBytesPerSec)), up \(WidgetFormat.rate(s.networkOutBytesPerSec))"
        let parts: [String]
        switch metric {
        case "cpu": parts = [cpu, "\(s.perCoreUsage.count) cores"]
        case "memory": parts = [memory]
        case "disk": parts = [disk]
        case "network": parts = [network]
        case "temperature": parts = [temperature]
        default: parts = [cpu, memory, disk, temperature, network]
        }
        return WidgetSpokenSummary(label: "System Stats", value: parts.joined(separator: ", "))
    }

    // MARK: Focus timer

    /// "Focus, running, 12 minutes 30 seconds left, session 2 of 4".
    public static func focusTimer(_ timer: FocusTimer, now: Date) -> WidgetSpokenSummary {
        let remaining = timer.remaining(at: now)
        let state: String
        if timer.isRunning { state = "running" }
        else if remaining < timer.phaseDuration { state = "paused" }
        else { state = "ready" }
        let value = "\(timer.phase.title), \(state), \(spokenDuration(remaining)) left, " +
            "session \(timer.sessionNumber) of \(timer.configuration.sessionsBeforeLongBreak)"
        return WidgetSpokenSummary(label: "Focus Timer", value: value)
    }

    // MARK: Pixel pet

    /// "Pinch, pixel pet" / "Happy, 3 snacks, walking".
    public static func pet(_ state: PetState) -> WidgetSpokenSummary {
        let doing: String?
        switch state.activity {
        case .walk: doing = "walking"
        case .dance: doing = "dancing to your music"
        case .sleep: doing = "asleep"
        case .eat: doing = "eating"
        case .sweat: doing = "sweating, your Mac is busy"
        case .idle: doing = nil
        }
        let snacks = state.snacks == 1 ? "1 snack" : "\(state.snacks) snacks"
        let hunger = state.hunger >= 0.7 ? "hungry" : nil
        // Mood and activity often say the same thing ("Dancing", "dancing to…").
        var parts = [state.mood.label]
        if let doing, !doing.lowercased().hasPrefix(state.mood.label.lowercased()) { parts.append(doing) }
        if let hunger, state.mood != .hungry { parts.append(hunger) }
        parts.append(snacks)
        return WidgetSpokenSummary(label: "\(state.name), pixel pet", value: parts.joined(separator: ", "))
    }

    // MARK: GIF / image

    /// "cat.gif, animation paused (Reduce Motion)" / "No image chosen".
    public static func image(fileName: String?, frameCount: Int, isAnimating: Bool, reduceMotion: Bool,
                             error: String? = nil) -> WidgetSpokenSummary {
        if let error { return WidgetSpokenSummary(label: "GIF", value: error) }
        guard let fileName, !fileName.isEmpty else { return WidgetSpokenSummary(label: "GIF", value: "no image chosen") }
        let kind: String
        if frameCount < 2 { kind = "still image" }
        else if isAnimating { kind = "animated" }
        else { kind = reduceMotion ? "animation paused for Reduce Motion" : "animation paused" }
        return WidgetSpokenSummary(label: "GIF", value: "\(fileName), \(kind)")
    }

    // MARK: Helpers

    /// "1 hour 2 minutes", "12 minutes 30 seconds", "1 second", "0 seconds".
    /// VoiceOver reads "12:30" as a time of day, so durations are spelled out.
    public static func spokenDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0 seconds" }
        let s = Int(seconds.rounded(.down))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        func unit(_ n: Int, _ name: String) -> String { n == 1 ? "1 \(name)" : "\(n) \(name)s" }
        var parts: [String] = []
        if h > 0 { parts.append(unit(h, "hour")) }
        if m > 0 { parts.append(unit(m, "minute")) }
        // Seconds only matter under an hour.
        if sec > 0 && h == 0 { parts.append(unit(sec, "second")) }
        return parts.isEmpty ? "0 seconds" : parts.joined(separator: " ")
    }
}

// MARK: - Legible accent text on widget tones

public extension ContrastMath {
    /// `text` mixed toward black or white (whichever needs less) until it
    /// reaches `target` on every candidate background (each a layer stack,
    /// bottom first, checked over the backdrop sweep). Returns `text` unchanged
    /// when it already passes; the closest of black and white when nothing does.
    static func legibleText(_ text: RGBAColor, on backgrounds: [[RGBAColor]],
                            target: Double = minimumTextContrast) -> RGBAColor {
        func passes(_ c: RGBAColor) -> Bool {
            backgrounds.allSatisfy { worstCaseRatio(text: c, layers: $0) >= target }
        }
        if passes(text) { return text }
        func solve(toward end: RGBAColor) -> Double? {
            guard passes(text.mixed(with: end, amount: 1).withAlpha(text.alpha)) else { return nil }
            var lo = 0.0, hi = 1.0
            for _ in 0..<24 {
                let mid = (lo + hi) / 2
                if passes(text.mixed(with: end, amount: mid).withAlpha(text.alpha)) { hi = mid } else { lo = mid }
            }
            return (hi * 1000).rounded(.up) / 1000
        }
        let candidates = [(RGBAColor.black, solve(toward: .black)), (RGBAColor.white, solve(toward: .white))]
            .compactMap { end, t in t.map { (end, $0) } }
        guard let best = candidates.min(by: { $0.1 < $1.1 }) else {
            let b = backgrounds.first ?? []
            return worstCaseRatio(text: .black, layers: b) >= worstCaseRatio(text: .white, layers: b) ? .black : .white
        }
        return text.mixed(with: best.0, amount: best.1).withAlpha(text.alpha)
    }
}

public extension WidgetToneLegibility {
    /// The surfaces widget text sits on in `tone` (each a layer stack, bottom
    /// first), mirroring `WidgetToneBackground`: both gradient stops of the
    /// Light, Dark and Colourful tones, and the smoked glass.
    static func backgrounds(tone: WidgetTone, accent: RGBAColor) -> [[RGBAColor]] {
        switch tone {
        case .light, .automatic:
            return [[.white], [lightToneBottom]]
        case .dark:
            return [[RGBAColor(red: 0.17, green: 0.17, blue: 0.19)], [RGBAColor(red: 0.11, green: 0.11, blue: 0.12)]]
        case .glass:
            return [glassLayers + [RGBAColor.black.withAlpha(glassScrimOpacity)],
                    [RGBAColor(red: 0.17, green: 0.17, blue: 0.19)]] // Reduce Transparency
        case .colorful:
            let stops = colorfulStops(accent: accent)
            return [[stops.top], [stops.bottom]]
        }
    }

    /// The Light tone's lower gradient stop. Both stops are opaque: at the
    /// 92 % the design first used, a dark dock showing through dropped the
    /// grey secondary text to 3.9:1.
    static let lightToneBottom = RGBAColor(red: 0.95, green: 0.95, blue: 0.97)

    /// Secondary (and primary) widget text colours per tone, as drawn by
    /// `WidgetPalette` (HarborWidgets) and `WidgetRenderInfo.secondary` (SDK).
    static func texts(tone: WidgetTone) -> [RGBAColor] {
        switch tone {
        case .light, .automatic:
            return [RGBAColor(red: 0.11, green: 0.11, blue: 0.12), RGBAColor(red: 0.424, green: 0.424, blue: 0.44),
                    RGBAColor(red: 0.24, green: 0.24, blue: 0.26, alpha: 0.75)]
        case .dark:
            return [.white, RGBAColor(red: 235.0 / 255, green: 235.0 / 255, blue: 245.0 / 255, alpha: 0.64),
                    RGBAColor(red: 0.92, green: 0.92, blue: 0.96, alpha: 0.6)]
        case .glass, .colorful:
            return glassTexts
        }
    }

    /// A coloured label (the calendar's red weekday, the clock's orange seconds)
    /// adjusted just enough to read at `target` on every surface of `tone`.
    static func accentText(_ color: RGBAColor, tone: WidgetTone, accent: RGBAColor,
                           target: Double = ContrastMath.minimumTextContrast) -> RGBAColor {
        ContrastMath.legibleText(color, on: backgrounds(tone: tone, accent: accent), target: target)
    }

    /// The weather widget's sky stops (top, bottom) darkened together so its
    /// white text, down to the 85 % hour labels, stays at 4.5:1. The night sky
    /// already passes and is returned unchanged.
    static func weatherSky(top: RGBAColor, bottom: RGBAColor) -> (top: RGBAColor, bottom: RGBAColor) {
        let texts = [RGBAColor.white, RGBAColor.white.withAlpha(0.85)]
        let t = texts.flatMap { text in [top, bottom].map { ContrastMath.darkening(of: $0, forText: text) } }.max() ?? 0
        guard t > 0 else { return (top, bottom) }
        return (top.mixed(with: .black, amount: t), bottom.mixed(with: .black, amount: t))
    }
}
