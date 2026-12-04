import AppKit
import SwiftUI
import HarborCore
import HarborDesign

/// "Safe Mode — extensions paused" banner at the top of Settings › Extensions.
struct SafeModeBanner: View {
    let reason: SafeModeReason
    let onRestartNormally: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(SafeModePolicy.bannerTitle).font(.system(size: 14, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(SafeModePolicy.message(for: reason)).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(SafeModePolicy.restartTitle, action: onRestartNormally)
                .buttonStyle(CapsuleActionButtonStyle(tone: .prominent))
        }
        .padding(.vertical, 4)
        // Contain, not combine: the Restart button must stay its own control.
        .accessibilityElement(children: .contain)
    }
}

/// Developer log panel on an extension's detail page: the newest lines of its
/// ring buffer, with Copy and Clear.
public struct ExtensionLogPanel: View {
    @ObservedObject var diagnostics: ExtensionDiagnostics
    let extensionID: String

    public init(diagnostics: ExtensionDiagnostics, extensionID: String) {
        self.diagnostics = diagnostics
        self.extensionID = extensionID
    }

    private var buffer: ExtensionLogBuffer { diagnostics.log(extensionID) }

    public var body: some View {
        let entries = buffer.entries
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if entries.isEmpty {
                            Text("Nothing logged yet.").foregroundStyle(.secondary)
                        }
                        ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                            Text(ExtensionLogBuffer.line(entry))
                                .foregroundStyle(color(entry.level))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                }
                .frame(height: 180)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
                .onChange(of: entries.count) { _, count in
                    if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
                }
            }
            HStack {
                Text(buffer.droppedCount > 0 ? "\(entries.count) lines (older lines dropped)" : "\(entries.count) lines")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Copy") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(buffer.formatted(), forType: .string)
                }
                .disabled(entries.isEmpty)
                Button("Clear") { diagnostics.clear(extensionID) }
                    .disabled(entries.isEmpty)
            }
        }
    }

    private func color(_ level: LogLevel) -> Color {
        switch level {
        case .debug: return .secondary
        case .info: return .primary
        case .warning: return .orange
        case .error: return .red
        }
    }
}

/// The small glass HUD shown near the dock after a developer-mode reload
/// ("Reloaded World Clock in 0.9 s") or when Harbor stops an extension.
public struct ExtensionToastView: View {
    let toast: ExtensionToast
    @Environment(\.colorScheme) private var colorScheme

    public init(toast: ExtensionToast) { self.toast = toast }

    /// The size the hosting panel should have.
    public static func size(for toast: ExtensionToast) -> CGSize {
        CGSize(width: 340, height: toast.detail == nil ? 44 : 62)
    }

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(toast.isError ? Color.red : Color.green)
                .accessibilityLabel(toast.isError ? "Error" : "Done")
            VStack(alignment: .leading, spacing: 1) {
                Text(toast.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if let detail = toast.detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlassBackground(material: colorScheme == .dark ? .dark : .light, tint: .systemBlue, cornerRadius: 14, showsShadow: false))
        .accessibilityElement(children: .combine)
    }
}
