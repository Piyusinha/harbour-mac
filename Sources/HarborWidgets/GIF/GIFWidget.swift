import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import HarborCore
import HarborSDK

/// Decoded animation frames with per-frame delays (from CGImageSource).
/// Immutable once decoded, so it can cross from the decoding task to the main actor.
struct DecodedAnimation: @unchecked Sendable {
    var frames: [CGImage]
    var delays: [TimeInterval]
    var totalDuration: TimeInterval { delays.reduce(0, +) }

    /// Redraw cadence matching the frames (≥ 1/30 s), computed once at decode time.
    var redrawInterval: TimeInterval = AnimationFramePlan.minimumFrameInterval

    /// Loads an animated GIF/PNG/WebP or a still image, downsampled to `maxPixelSize`
    /// (the largest widget is ~300 × 72 pt, so 512 px covers Retina aspect-fill).
    /// Frames are decoded within `AnimationFramePlan`'s memory budget (~40 MB): long
    /// or large animations drop frames evenly instead of decoding up to 300 full
    /// bitmaps (which could reach ~300 MB). Call off the main thread.
    static func load(url: URL, maxPixelSize: Int = 512) -> DecodedAnimation? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        // Size from the first frame's properties (no decode), then plan the frames.
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let w = props?[kCGImagePropertyPixelWidth as String] as? Int ?? maxPixelSize
        let h = props?[kCGImagePropertyPixelHeight as String] as? Int ?? maxPixelSize
        let fitted = AnimationFramePlan.fittedSize(width: w, height: h, maxPixelSize: maxPixelSize)
        let allDelays = (0..<count).map { frameDelay(source: source, index: $0) }
        let plan = AnimationFramePlan.make(delays: allDelays,
                                           frameBytes: AnimationFramePlan.bytesPerFrame(width: fitted.width, height: fitted.height))
        var frames: [CGImage] = []
        var delays: [TimeInterval] = []
        for (i, delay) in zip(plan.indices, plan.delays) {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, i, options as CFDictionary) else { continue }
            frames.append(image)
            delays.append(delay)
        }
        guard !frames.isEmpty else { return nil }
        var animation = DecodedAnimation(frames: frames, delays: delays)
        animation.redrawInterval = AnimationFramePlan(indices: Array(frames.indices), delays: delays).redrawInterval
        return animation
    }

    private static func frameDelay(source: CGImageSource, index: Int) -> TimeInterval {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any] else { return 0.1 }
        let containers: [(String, String, String)] = [
            (kCGImagePropertyGIFDictionary as String, kCGImagePropertyGIFUnclampedDelayTime as String, kCGImagePropertyGIFDelayTime as String),
            (kCGImagePropertyPNGDictionary as String, kCGImagePropertyAPNGUnclampedDelayTime as String, kCGImagePropertyAPNGDelayTime as String),
        ]
        for (dictKey, unclamped, clamped) in containers {
            if let dict = props[dictKey] as? [String: Any] {
                let d = (dict[unclamped] as? Double) ?? (dict[clamped] as? Double) ?? 0.1
                // Browsers treat very small delays as 0.1 s; do the same.
                return d < 0.02 ? 0.1 : d
            }
        }
        return 0.1
    }

    func frameIndex(at elapsed: TimeInterval) -> Int {
        guard frames.count > 1, totalDuration > 0 else { return 0 }
        var t = elapsed.truncatingRemainder(dividingBy: totalDuration)
        for (i, d) in delays.enumerated() {
            if t < d { return i }
            t -= d
        }
        return frames.count - 1
    }
}

@MainActor
final class GIFModel: ObservableObject {
    @Published private(set) var animation: DecodedAnimation?
    @Published private(set) var error: String?
    @Published private(set) var path: String?
    /// Animation clock origin, stable across view re-creation.
    let startDate = Date()
    private let storage: KeyValueStoring
    private let storageKey: String

    init(instanceID: UUID, configuredPath: String?, storage: KeyValueStoring) {
        self.storage = storage
        self.storageKey = "gif.\(instanceID.uuidString)"
        path = storage.value(forKey: storageKey)?.stringValue ?? configuredPath
        load()
    }

    /// The widget's configured GIF changed (style pop-over or extension default):
    /// it replaces the image picked with "Choose Image…", which is forgotten.
    func setConfiguredPath(_ newPath: String?) {
        guard newPath != path else { return }
        storage.set(nil, forKey: storageKey)
        path = newPath
        load()
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.gif, .png, .jpeg, .heic, .webP, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a GIF or image for this widget"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        path = url.path
        storage.set(.string(url.path), forKey: storageKey)
        load()
    }

    private func load() {
        guard let path, !path.isEmpty else { animation = nil; error = nil; return }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        Task.detached(priority: .utility) { [weak self] in
            let decoded = DecodedAnimation.load(url: url)
            await MainActor.run {
                self?.animation = decoded
                self?.error = decoded == nil ? "Couldn't open \(url.lastPathComponent)" : nil
            }
        }
    }
}

/// `media.gif`: loops a user-picked GIF or image.
struct GIFWidget: View {
    @StateObject private var model: GIFModel
    @Environment(\.harborWidget) private var info
    @ObservedObject private var activity = WidgetActivity.shared
    /// Reduce Motion stops autoplay; a click (or the VoiceOver action) plays
    /// this widget's animation anyway until it is clicked again.
    @State private var playsDespiteReduceMotion = false

    // GIFModel and ExtensionContext are main-actor isolated (explicit for pre-Xcode 16 SDKs,
    // where only `View.body` is main-actor).
    /// This instance's GIF setting (its own, else the extension's default GIF).
    private let configuredPath: String?

    @MainActor init(context: WidgetContext) {
        let configured = context.builtinSettings.gifPath
        configuredPath = configured
        _model = StateObject(wrappedValue: GIFModel(instanceID: context.instanceID,
                                                    configuredPath: configured,
                                                    storage: context.extensionContext.storage))
    }

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        // Same frame as the pet: full-bleed in the host's rounded tile.
        WidgetCanvas { ref in
            if let anim = model.animation {
                let animated = anim.frames.count > 1
                let held = info.reduceMotion && !playsDespiteReduceMotion
                let playing = animated && !held && activity.isDockOnScreen
                // Redraw at the GIF's own frame rate (not a fixed 30 fps), and not at all
                // while the dock is hidden, the user is away, or for stills. Under
                // Reduce Motion it shows the first frame and doesn't autoplay.
                TimelineView(.animation(minimumInterval: anim.redrawInterval, paused: !playing)) { tl in
                    let i = held ? 0 : anim.frameIndex(at: tl.date.timeIntervalSince(model.startDate))
                    Image(decorative: anim.frames[i], scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: ref.width, height: ref.height)
                        .clipped()
                }
                .overlay(alignment: .bottomTrailing) {
                    if animated && info.reduceMotion {
                        // A still frame should look still on purpose: a play/pause hint.
                        Image(systemName: held ? "play.circle.fill" : "pause.circle.fill")
                            .font(.system(size: d(14), weight: .semibold))
                            .foregroundStyle(Color.white, Color.black.opacity(0.55))
                            .padding(d(6))
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { if animated && info.reduceMotion { playsDespiteReduceMotion.toggle() } }
                .widgetSummary(WidgetSpokenSummary.image(fileName: model.path.map { ($0 as NSString).lastPathComponent },
                                                         frameCount: anim.frames.count, isAnimating: animated && !held,
                                                         reduceMotion: info.reduceMotion))
                .accessibilityAction(named: Text("Choose Image…")) { model.choose() }
                .modifier(PlayAnimationAction(isOn: animated && info.reduceMotion, held: held) { playsDespiteReduceMotion.toggle() })
                .contextMenu { Button("Choose Image…") { model.choose() } }
            } else {
                Button { model.choose() } label: {
                    VStack(spacing: d(4)) {
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: d(20), weight: .semibold))
                        if info.size != .small {
                            Text(model.error ?? "Choose a GIF").font(d.pro(10.5, .semibold)).lineLimit(1).padding(.horizontal, d(9))
                        }
                    }
                    .foregroundStyle(palette.fg2)
                    .frame(width: ref.width, height: ref.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose a GIF or image")
                .accessibilityValue(Text(model.error ?? ""))
            }
        }
        .widgetPhase(model.error.map { WidgetPhase.error($0) } ?? WidgetPhase.ready)
        .onChange(of: configuredPath) { _, newPath in model.setConfiguredPath(newPath) }
    }
}

/// "Play Animation"/"Pause Animation" for VoiceOver, only while Reduce Motion
/// holds the GIF on its first frame (or the user started it anyway).
private struct PlayAnimationAction: ViewModifier {
    var isOn: Bool
    var held: Bool
    var toggle: () -> Void

    func body(content: Content) -> some View {
        if isOn {
            content.accessibilityAction(named: Text(held ? "Play Animation" : "Pause Animation"), toggle)
        } else {
            content
        }
    }
}
