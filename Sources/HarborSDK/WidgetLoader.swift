#if canImport(SwiftUI)
import SwiftUI
import HarborCore

/// The names used on the SDK design board. `TileSize` is the widget size class
/// (S/M/L = 1/2/3 dock cells); `TileState` is the lifecycle phase the host
/// renders (placeholder, loading, ready, empty, error).
public typealias TileSize = WidgetSize
public typealias TileState = WidgetPhase

/// What a `WidgetLoader` load returns: something to draw, or a reason there is nothing.
public enum WidgetLoadResult<Value> {
    case value(Value)
    case empty(String)
}

/// Runs an async load and reports the lifecycle to the host for you, the way
/// the SDK board describes `load() async throws -> TileState`:
/// placeholder until the load starts, loading while it runs, then ready,
/// empty (`.empty("…")`) or error (the thrown error's description). The host's
/// Retry button reloads the extension, which runs the load again.
///
/// ```swift
/// WidgetLoader(id: context.size, loadValue: { try await shelf.items() }) { items in
///     ShelfView(items: items)
/// }
/// ```
public struct WidgetLoader<Value, Content: View>: View {
    private let id: AnyHashable
    private let load: @MainActor () async throws -> WidgetLoadResult<Value>
    private let content: (Value) -> Content

    @State private var value: Value?
    @State private var phase: WidgetPhase = .placeholder

    /// - Parameters:
    ///   - id: the load re-runs when this changes (e.g. the size or a setting).
    ///   - load: produces the value, `.empty(message)`, or throws.
    public init(id: AnyHashable = 0,
                load: @escaping @MainActor () async throws -> WidgetLoadResult<Value>,
                @ViewBuilder content: @escaping (Value) -> Content) {
        self.id = id
        self.load = load
        self.content = content
    }

    /// Convenience for loads that never come back empty.
    public init(id: AnyHashable = 0,
                loadValue: @escaping @MainActor () async throws -> Value,
                @ViewBuilder content: @escaping (Value) -> Content) {
        self.init(id: id, load: { .value(try await loadValue()) }, content: content)
    }

    public var body: some View {
        Group {
            if let value {
                content(value)
            } else {
                Color.clear
            }
        }
        .widgetPhase(phase)
        .task(id: id) { await run() }
    }

    @MainActor private func run() async {
        phase = .loading
        do {
            let result = try await load()
            guard !Task.isCancelled else { return }
            switch result {
            case .value(let v):
                value = v
                phase = .ready
            case .empty(let message):
                value = nil
                phase = .empty(message)
            }
        } catch is CancellationError {
            return
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            phase = .error(message)
        }
    }
}
#endif
