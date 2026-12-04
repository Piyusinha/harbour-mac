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

    /// Loads an animated GIF/PNG/WebP or a still image, downsampled to `maxPixelSize`.
    static func load(url: URL, maxPixelSize: Int = 512) -> DecodedAnimation? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = min(CGImageSourceGetCount(source), 300)
        guard count > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        var frames: [CGImage] = []
        var delays: [TimeInterval] = []
        for i in 0..<count {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, i, options as CFDictionary) else { continue }
            frames.append(image)
            delays.append(frameDelay(source: source, index: i))
        }
        return frames.isEmpty ? nil : DecodedAnimation(frames: frames, delays: delays)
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

    // GIFModel and ExtensionContext are main-actor isolated (explicit for pre-Xcode 16 SDKs,
    // where only `View.body` is main-actor).
    @MainActor init(context: WidgetContext) {
        _model = StateObject(wrappedValue: GIFModel(instanceID: context.instanceID,
                                                    configuredPath: context.string("gifPath"),
                                                    storage: context.extensionContext.storage))
    }

    var body: some View {
        let palette = WidgetPalette(info)
        let d = DesignScale(info)
        // Same frame as the pet: full-bleed in the host's rounded tile.
        WidgetCanvas { ref in
            if let anim = model.animation {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: info.reduceMotion || anim.frames.count < 2)) { tl in
                    let i = anim.frameIndex(at: tl.date.timeIntervalSince(model.startDate))
                    Image(decorative: anim.frames[i], scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: ref.width, height: ref.height)
                        .clipped()
                }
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
            }
        }
        .widgetPhase(model.error.map { WidgetPhase.error($0) } ?? WidgetPhase.ready)
    }
}
