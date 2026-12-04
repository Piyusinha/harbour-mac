import AppKit
import SwiftUI
import HarborCore
import HarborSDK

/// `music.nowPlaying`: artwork, title/artist, play/pause/skip, live progress.
struct NowPlayingWidget: View {
    @ObservedObject var model: NowPlayingModel
    @Environment(\.harborWidget) private var info

    /// Artwork placeholder gradient from the design canvas.
    static var placeholderArt: some View {
        ZStack {
        LinearGradient(colors: [Color(red: 1, green: 0.37, blue: 0.23), Color(red: 0.76, green: 0.2, blue: 0.56)], startPoint: .topLeading, endPoint: .bottomTrailing)
        RadialGradient(colors: [Color(red: 1, green: 0.83, blue: 0.43), .clear], center: UnitPoint(x: 0.28, y: 0.3), startRadius: 0, endRadius: 30)
        RadialGradient(colors: [Color(red: 0.48, green: 0.17, blue: 1), .clear], center: UnitPoint(x: 0.72, y: 0.72), startRadius: 0, endRadius: 40)
        }
    }

    var body: some View {
        let palette = WidgetPalette(info)
        Group {
            if !model.isAvailable {
                emptyState(palette, icon: "lock.fill")
                    .widgetPhase(.error("Allow \"See and control what's playing\" for Harbor's built-in widgets."))
            } else if let np = model.info {
                TimelineView(.periodic(from: Date(), by: np.isPlaying ? 1 : 60)) { tl in
                    content(np, now: tl.date, palette: palette)
                }
                .widgetPhase(.ready)
            } else if !model.hasReceivedFirstValue {
                emptyState(palette, icon: "music.note").widgetPhase(.loading)
            } else {
                emptyState(palette, icon: "music.note").widgetPhase(.empty("Nothing playing"))
            }
        }
        .onAppear { model.start() }
    }

    @ViewBuilder
    private func artwork(_ size: CGFloat?, corner: CGFloat) -> some View {
        Group {
            if let img = model.artworkImage {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else {
                Self.placeholderArt
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    @ViewBuilder
    private func content(_ np: NowPlayingInfo, now: Date, palette: WidgetPalette) -> some View {
        let progress = np.progress(at: now) ?? 0
        let playIcon = np.isPlaying ? "pause.fill" : "play.fill"
        let playLabel = np.isPlaying ? "Pause" : "Play"
        WidgetCanvas { ref in
            switch info.size {
            case .small:
                ZStack(alignment: .bottomTrailing) {
                    artwork(nil, corner: 0).frame(width: ref.width, height: ref.height)
                    WidgetIconButton(systemName: playIcon, label: playLabel, size: 28, iconSize: 12, foreground: .white,
                                     background: Color.white.opacity(0.3)) { model.send(.togglePlayPause) }
                        .padding(.trailing, 8).padding(.bottom, 15)
                    BarGauge(progress: progress, color: .white, track: Color.white.opacity(0.35), height: 3)
                        .padding(.horizontal, 8).padding(.bottom, 7)
                }
            case .medium, .large:
                HStack(spacing: 10) {
                    artwork(62, corner: 11).shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(np.title).font(.pro(13.5, .semibold)).foregroundStyle(palette.fg).lineLimit(1)
                        Text(np.artist.isEmpty ? np.album : np.artist).font(.pro(11.5)).foregroundStyle(palette.fg2).lineLimit(1)
                        if info.size == .large {
                            HStack {
                                Text(WidgetFormat.duration(np.elapsed(at: now) ?? 0))
                                Spacer()
                                Text(WidgetFormat.duration(np.duration ?? 0))
                            }
                            .font(.pro(10)).monospacedDigit().foregroundStyle(palette.fg2).padding(.top, 5)
                        }
                        HStack(spacing: 6) {
                            if info.size == .medium {
                                WidgetIconButton(systemName: playIcon, label: playLabel, size: 22, iconSize: 9, foreground: palette.fg,
                                                 background: palette.tile) { model.send(.togglePlayPause) }
                            }
                            progressBar(np, progress: progress, palette: palette)
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if info.size == .large {
                        VStack(spacing: 4) {
                            WidgetIconButton(systemName: playIcon, label: playLabel, size: 32, iconSize: 13, foreground: palette.fg,
                                             background: palette.tile) { model.send(.togglePlayPause) }
                            HStack(spacing: 4) {
                                skipButton("backward.fill", "Previous track", palette) { model.send(.previousTrack) }
                                skipButton("forward.fill", "Next track", palette) { model.send(.nextTrack) }
                            }
                        }
                        .frame(width: 62)
                    }
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Now playing: \(np.title) by \(np.artist)"))
    }

    /// Progress bar; click to seek when the duration is known.
    private func progressBar(_ np: NowPlayingInfo, progress: Double, palette: WidgetPalette) -> some View {
        GeometryReader { geo in
            BarGauge(progress: progress, color: palette.fg, track: palette.track, height: 4)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { location in
                    guard let d = np.duration, d > 0, geo.size.width > 0 else { return }
                    model.seek(to: d * Double(location.x / geo.size.width))
                }
        }
        .frame(height: 10)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(WidgetFormat.percent(progress))
    }

    private func skipButton(_ symbol: String, _ label: String, _ palette: WidgetPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(palette.fg)
                .frame(width: 28, height: 26)
                .background(Capsule().fill(palette.tile))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func emptyState(_ palette: WidgetPalette, icon: String) -> some View {
        WidgetCanvas { _ in
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(palette.tile)
                    .frame(width: 62, height: 62)
                    .overlay(Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(palette.fg2))
                if info.size != .small {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Not Playing").font(.pro(13.5, .semibold)).foregroundStyle(palette.fg)
                        Text("Music or Spotify").font(.pro(11.5)).foregroundStyle(palette.fg2)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
        }
    }
}
