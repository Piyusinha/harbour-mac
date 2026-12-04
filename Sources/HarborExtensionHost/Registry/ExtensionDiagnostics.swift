import Foundation
import Combine
import HarborCore

/// Per-extension log lines and the latest reload toast, for the developer
/// log panel (extension detail page) and the HUD near the dock.
@MainActor
public final class ExtensionDiagnostics: ObservableObject {
    @Published public private(set) var logs: [String: ExtensionLogBuffer] = [:]
    /// The most recent toast; a new value (new `id`) means "show it".
    @Published public private(set) var toast: ExtensionToast?

    private let capacity: Int

    public init(capacity: Int = ExtensionLogBuffer.defaultCapacity) {
        self.capacity = capacity
    }

    public func log(_ extensionID: String) -> ExtensionLogBuffer { logs[extensionID] ?? ExtensionLogBuffer(capacity: capacity) }

    public func append(_ extensionID: String, level: LogLevel, source: ExtensionLogSource, message: String, date: Date = Date()) {
        logs[extensionID, default: ExtensionLogBuffer(capacity: capacity)]
            .append(ExtensionLogEntry(date: date, level: level, source: source, message: message))
    }

    /// One entry per non-empty line (script stderr).
    public func appendLines(_ extensionID: String, _ text: String, level: LogLevel, source: ExtensionLogSource, date: Date = Date()) {
        guard !text.isEmpty else { return }
        logs[extensionID, default: ExtensionLogBuffer(capacity: capacity)].appendLines(text, date: date, level: level, source: source)
    }

    public func clear(_ extensionID: String) { logs[extensionID] = nil }

    public func show(_ toast: ExtensionToast) { self.toast = toast }

    public func dismissToast(_ id: UUID) { if toast?.id == id { toast = nil } }
}

/// What the registry hands a running script/web extension so it can report
/// failures and log output without going through the public SDK.
@MainActor
final class ExtensionMonitor {
    let extensionID: String
    private let onFailure: (ExtensionFailureKind, String) -> Void
    private weak var diagnostics: ExtensionDiagnostics?

    init(extensionID: String, diagnostics: ExtensionDiagnostics, onFailure: @escaping (ExtensionFailureKind, String) -> Void) {
        self.extensionID = extensionID
        self.diagnostics = diagnostics
        self.onFailure = onFailure
    }

    func failure(_ kind: ExtensionFailureKind, _ message: String) {
        diagnostics?.append(extensionID, level: .error, source: kind == .webContentTerminated ? .console : (kind == .activation ? .logger : .stderr),
                            message: "\(kind.title): \(message)")
        onFailure(kind, message)
    }

    func log(_ level: LogLevel, source: ExtensionLogSource, _ message: String) {
        diagnostics?.append(extensionID, level: level, source: source, message: message)
    }

    func logLines(_ text: String, level: LogLevel, source: ExtensionLogSource) {
        diagnostics?.appendLines(extensionID, text, level: level, source: source)
    }
}

/// Runtimes that report to an `ExtensionMonitor` (set by the registry after creating them).
@MainActor
protocol MonitoredExtension: AnyObject {
    var monitor: ExtensionMonitor? { get set }
}

/// Forwards an extension's logger output into `ExtensionDiagnostics` (from any thread).
final class ExtensionLogTap: @unchecked Sendable {
    private weak var diagnostics: ExtensionDiagnostics?
    init(diagnostics: ExtensionDiagnostics) { self.diagnostics = diagnostics }

    func record(_ extensionID: String, level: LogLevel, message: String) {
        let date = Date()
        let forward: @Sendable () -> Void = { [weak self] in
            MainActor.assumeIsolated {
                self?.diagnostics?.append(extensionID, level: level, source: .logger, message: message, date: date)
            }
        }
        if Thread.isMainThread { forward() } else { DispatchQueue.main.async { forward() } }
    }
}
