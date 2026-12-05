import AppKit
import SwiftUI
import HarborCore
import HarborSDK

/// `music.nowPlaying`: artwork, title/artist, play/pause/skip, live progress.
struct NowPlayingWidget: View {
    @ObservedObject var model: NowPlayingModel
    @Environment(\.harborWidget) private var info
    @ObservedObject private var activity = WidgetActivity.shared

    /// Artwork placeholder from the canvas: a 135° #FF5E3A → #C1338F gradient
    /// with a warm highlight (28 %, 30 %; 42 %) and a violet glow (72 %, 72 %; 58 %).
    /// `side` is the tile side in points.
    static func placeholderArt(side: CGFloat) -> some View {
        let coral = Color(red: 1, green: 0.369, blue: 0.227)          // #FF5E3A
        let magenta = Color(red: 0.757, green: 0.2, blue: 0.561)      // #C1338F
        let sun = Color(red: 1, green: 0.827, blue: 0.431)            // #FFD36E
        let violet = Color(red: 0.478, green: 0.169, blue: 1)         // #7A2BFF
        // CSS "circle at x y" sizes stops by the farthest corner, about one side here.
        let warmRadius: CGFloat = side * 0.42
        let glowRadius: CGFloat = side * 0.58
        return ZStack {
            LinearGradient(colors: [coral, magenta], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [violet, violet.opacity(0)], center: UnitPoint(x: 0.72, y: 0.72),
                           startRadius: 0, endRadius: glowRadius)
            RadialGradient(colors: [sun, sun.opacity(0)], center: UnitPoint(x: 0.28, y: 0.3),
                           startRadius: 0, endRadius: warmRadius)
        }
    }

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        Group {
            if !model.isAvailable {
                emptyState(palette, d: d, icon: "lock.fill", subtitle: "Allow access")
                    .widgetPhase(.error("Allow \"See and control what's playing\" for Harbor's built-in widgets."))
            } else if let np = model.info {
                // Progress moves only while playing and visible; a paused track is static.
                TimelineView(AlignedTimelineSchedule(every: 1, paused: !np.isPlaying || !activity.isDockOnScreen)) { tl in
                    content(np, now: tl.date, palette: palette, d: d)
                }
                .widgetPhase(.ready)
            } else if !model.hasReceivedFirstValue {
                emptyState(palette, d: d, icon: "music.note", subtitle: "Music or Spotify").widgetPhase(.loading)
            } else {
                emptyState(palette, d: d, icon: "music.note", subtitle: "Music or Spotify").widgetPhase(.empty("Nothing playing"))
            }
        }
        .onAppear { model.start() }
    }

    /// Play/pause and skip as VoiceOver actions on the summary, so the Small
    /// size (play button only) and Medium (no skip buttons) can still skip.
    private func withTransportActions<V: View>(_ view: V, isPlaying: Bool) -> some View {
        view
            .accessibilityAction(named: Text(isPlaying ? "Pause" : "Play")) { model.send(.togglePlayPause) }
            .accessibilityAction(named: Text("Next track")) { model.send(.nextTrack) }
            .accessibilityAction(named: Text("Previous track")) { model.send(.previousTrack) }
    }

    @ViewBuilder
    private func artwork(width: CGFloat, height: CGFloat, corner: CGFloat) -> some View {
        Group {
            if let img = model.artworkImage {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else {
                Self.placeholderArt(side: max(width, height))
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    @ViewBuilder
    private func content(_ np: NowPlayingInfo, now: Date, palette: WidgetPalette, d: DesignScale) -> some View {
        let progress = np.progress(at: now) ?? 0
        let playIcon = np.isPlaying ? "pause.fill" : "play.fill"
        let playLabel = np.isPlaying ? "Pause" : "Play"
        let summary = WidgetSpokenSummary.nowPlaying(np, at: now)
        WidgetCanvas { size in
            switch info.size {
            case .small:
                smallLayout(size: size, np: np, summary: summary, progress: progress, playIcon: playIcon, playLabel: playLabel, d: d)
            case .large:
                controllerLayout(np, now: now, summary: summary, progress: progress, playIcon: playIcon, playLabel: playLabel,
                                 palette: palette, d: d)
            case .medium:
                HStack(spacing: d(10)) {
                    // The artwork speaks for the track (title, artist, state, time);
                    // the text beside it is hidden so it isn't read twice.
                    withTransportActions(artwork(width: d(62), height: d(62), corner: d(11))
                        .widgetSummary(summary), isPlaying: np.isPlaying)
                        .shadow(color: .black.opacity(0.2), radius: d(3), y: d(2))
                    details(np, now: now, progress: progress, playIcon: playIcon, playLabel: playLabel, palette: palette, d: d)
                }
                .padding(.horizontal, d(9))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .widgetContainer(summary)
    }

    /// S: full-bleed artwork, 28 pt frosted play button (right 8, bottom 15),
    /// 3 pt white progress bar 8 pt from the edges and 7 pt from the bottom.
    private func smallLayout(size: CGSize, np: NowPlayingInfo, summary: WidgetSpokenSummary, progress: Double,
                             playIcon: String, playLabel: String, d: DesignScale) -> some View {
        ZStack(alignment: .bottomTrailing) {
            withTransportActions(artwork(width: size.width, height: size.height, corner: 0).widgetSummary(summary),
                                 isPlaying: np.isPlaying)
            Button { model.send(.togglePlayPause) } label: {
                Image(systemName: playIcon)
                    .font(.system(size: d(11), weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: d(28), height: d(28))
                    .background(Circle().fill(.ultraThinMaterial))
                    .background(Circle().fill(Color.white.opacity(0.3)))
                    .environment(\.colorScheme, .light)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playLabel)
            .padding(.trailing, d(8))
            .padding(.bottom, d(15))
            BarGauge(progress: progress, color: .white, track: Color.white.opacity(0.35), height: d(3))
                .padding(.horizontal, d(8))
                .padding(.bottom, d(7))
                .accessibilityHidden(true) // in the summary's value
        }
        .frame(width: size.width, height: size.height)
    }

    /// Title 13.5/600, artist 11.5 fg2; L adds the 10 pt time row; M has a
    /// 22 pt play button beside the 4 pt progress bar.
    private func details(_ np: NowPlayingInfo, now: Date, progress: Double, playIcon: String, playLabel: String,
                         palette: WidgetPalette, d: DesignScale) -> some View {
        VStack(alignment: .leading, spacing: d(1)) {
            Group {
                Text(np.title).font(d.pro(13.5, .semibold)).foregroundStyle(palette.fg).lineLimit(1)
                Text(np.artist.isEmpty ? np.album : np.artist).font(d.pro(11.5)).foregroundStyle(palette.fg2).lineLimit(1)
                if info.size == .large {
                    HStack {
                        Text(WidgetFormat.duration(np.elapsed(at: now) ?? 0))
                        Spacer(minLength: 0)
                        Text(WidgetDesign.trackLength(np.duration))
                    }
                    .font(d.pro(10)).monospacedDigit().foregroundStyle(palette.fg2)
                    .padding(.top, d(5))
                }
            }
            .accessibilityHidden(true) // spoken by the artwork's summary
            HStack(spacing: d(6)) {
                if info.size == .medium {
                    WidgetIconButton(systemName: playIcon, label: playLabel, size: d(22), iconSize: d(8.5),
                                     foreground: palette.fg, background: palette.tile) { model.send(.togglePlayPause) }
                }
                progressBar(np, progress: progress, palette: palette, d: d)
            }
            .padding(.top, d(4))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// L, the music controller: artwork; a scrolling title, the artist, elapsed
    /// and total time over a seekable progress bar; then a 2 × 2 grid of round
    /// buttons (shuffle, play/pause / previous, next).
    private func controllerLayout(_ np: NowPlayingInfo, now: Date, summary: WidgetSpokenSummary, progress: Double,
                                  playIcon: String, playLabel: String, palette: WidgetPalette, d: DesignScale) -> some View {
        let button = d(27)
        return HStack(spacing: d(10)) {
            withTransportActions(artwork(width: d(60), height: d(60), corner: d(10)).widgetSummary(summary), isPlaying: np.isPlaying)
                .shadow(color: .black.opacity(0.25), radius: d(3), y: d(2))
            VStack(alignment: .leading, spacing: d(1)) {
                MarqueeText(text: np.title, font: d.pro(13, .semibold), color: palette.fg,
                            animates: np.isPlaying && activity.isDockOnScreen && !info.reduceMotion)
                Text(np.artist.isEmpty ? np.album : np.artist)
                    .font(d.pro(11.5)).foregroundStyle(palette.fg2).lineLimit(1)
                Spacer(minLength: d(2))
                HStack {
                    Text(WidgetFormat.duration(np.elapsed(at: now) ?? 0))
                    Spacer(minLength: 0)
                    Text(WidgetDesign.trackLength(np.duration))
                }
                .font(d.pro(10, .semibold)).monospacedDigit().foregroundStyle(palette.fg)
                .accessibilityHidden(true)
                progressBar(np, progress: progress, palette: palette, d: d)
            }
            .padding(.vertical, d(10))
            .frame(maxWidth: .infinity, alignment: .leading)
            Grid(horizontalSpacing: d(5), verticalSpacing: d(5)) {
                GridRow {
                    ControllerButton(systemName: "shuffle", label: "Shuffle", size: button, palette: palette,
                                     isOn: np.isShuffling ?? false, isEnabled: np.supports(.toggleShuffle)) { model.send(.toggleShuffle) }
                    ControllerButton(systemName: playIcon, label: playLabel, size: button, palette: palette) { model.send(.togglePlayPause) }
                }
                GridRow {
                    ControllerButton(systemName: "backward.fill", label: "Previous track", size: button, palette: palette,
                                     isEnabled: np.supports(.previousTrack)) { model.send(.previousTrack) }
                    ControllerButton(systemName: "forward.fill", label: "Next track", size: button, palette: palette,
                                     isEnabled: np.supports(.nextTrack)) { model.send(.nextTrack) }
                }
            }
        }
        .padding(.horizontal, d(9))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Progress bar; click to seek when the duration is known.
    private func progressBar(_ np: NowPlayingInfo, progress: Double, palette: WidgetPalette, d: DesignScale) -> some View {
        GeometryReader { geo in
            BarGauge(progress: progress, color: palette.fg, track: palette.track, height: d(4))
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { location in
                    guard let duration = np.duration, duration > 0, geo.size.width > 0 else { return }
                    model.seek(to: duration * Double(location.x / geo.size.width))
                }
        }
        .frame(height: d(10))
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(Text(np.duration.map { "\(WidgetSpokenSummary.spokenDuration(np.elapsed(at: Date()) ?? 0)) of \(WidgetSpokenSummary.spokenDuration($0))" }
                                 ?? WidgetFormat.percent(progress)))
        // VoiceOver's adjust gesture (and ↑/↓ while it's focused) seeks by 10 seconds.
        .accessibilityAdjustableAction { direction in
            guard let duration = np.duration, duration > 0 else { return }
            let elapsed = np.elapsed(at: Date()) ?? 0
            let step: TimeInterval = direction == .increment ? 10 : -10
            model.seek(to: min(max(0, elapsed + step), duration))
        }
    }

    /// Not designed on the canvas: keeps the M/L geometry (62 pt tile, title
    /// and subtitle type) so the tile doesn't jump when music starts.
    private func emptyState(_ palette: WidgetPalette, d: DesignScale, icon: String, subtitle: String) -> some View {
        WidgetCanvas { _ in
            HStack(spacing: d(10)) {
                RoundedRectangle(cornerRadius: d(11), style: .continuous).fill(palette.tile)
                    .frame(width: d(62), height: d(62))
                    .overlay(Image(systemName: icon).font(.system(size: d(22), weight: .semibold)).foregroundStyle(palette.fg2))
                if info.size != .small {
                    VStack(alignment: .leading, spacing: d(1)) {
                        Text("Not Playing").font(d.pro(13.5, .semibold)).foregroundStyle(palette.fg).lineLimit(1)
                        Text(subtitle).font(d.pro(11.5)).foregroundStyle(palette.fg2).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, d(9))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
        }
        .widgetSummary(WidgetSpokenSummary.nowPlaying(nil, at: Date(), isAvailable: model.isAvailable,
                                                      isLoading: !model.hasReceivedFirstValue))
    }
}
